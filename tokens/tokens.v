// Module tokens reads W3C Design Tokens Community Group (DTCG) JSON into a
// seven-layer cascade and exports it as ui stylesheet variables or DTCG-layout JSON.
module tokens

import math
import strconv
import x.json2

// Limits on input size, JSON nesting, tokens per document and alias hops, so
// oversized input fails with an error instead of exhausting memory or the stack.
pub const max_json_bytes = 2 * 1024 * 1024
pub const max_json_depth = 64
pub const max_tokens = 16384
pub const max_alias_depth = 64

// rem_px is the root font size to_vss converts rem lengths with, because ui
// stylesheets reject font-relative units.
pub const rem_px = 16

// The DTCG color spaces that color() takes, and those with their own function.
const color_fn_spaces = ['srgb', 'srgb-linear', 'display-p3', 'a98-rgb', 'prophoto-rgb', 'rec2020',
	'xyz-d65', 'xyz-d50']!
const color_functions = ['hsl', 'hwb', 'lab', 'lch', 'oklab', 'oklch']!

// Any other `$` key fails, so a feature such as `$extends` is never ignored.
const known_keys = ['\$value', '\$type', '\$description', '\$extensions', '\$deprecated', '\$schema']!

// Layer orders token sources by priority; a higher layer overrides a lower one.
pub enum Layer {
	system
	platform
	brand
	component
	state
	motion
	accessibility
}

// Token is one design token. raw is a literal or a `{group.token}` alias. The
// attributes make json2.encode write a token as its DTCG object.
pub struct Token {
pub:
	path        string @[json: '-']
	token_type  string @[json: '\$type'; omitempty]
	raw         string @[json: '\$value']
	description string @[json: '\$description'; omitempty]
}

// TokenSet holds one token map per Layer. The zero value is an empty set.
pub struct TokenSet {
mut:
	// A const size here leaves the maps uninitialized under V 0.5.2.
	layers [7]map[string]Token
}

// new_set returns an empty TokenSet.
pub fn new_set() TokenSet {
	return TokenSet{}
}

// parse_json reads a DTCG document into the `.system` layer of a new set.
pub fn parse_json(raw_json string) !TokenSet {
	mut s := TokenSet{}
	s.merge_json(.system, raw_json)!
	return s
}

// set stores tok in layer; DTCG cannot nest it with another token of that layer.
pub fn (mut s TokenSet) set(layer Layer, tok Token) ! {
	check_token(tok)!
	// Not a `{tok.path: tok}` literal: V 0.5.3 `-ownership` frees the literal's
	// key temporary, which shares tok.path with the caller, even in this
	// value_semantics module.
	mut added := map[string]Token{}
	added[tok.path] = tok
	check_prefixes(s.layers[int(layer)], added)!
	s.layers[int(layer)][tok.path] = tok
}

// merge_json reads a DTCG document into layer, or on any error changes nothing.
pub fn (mut s TokenSet) merge_json(layer Layer, raw_json string) ! {
	prescan(raw_json)!
	root := json2.decode[json2.Any](raw_json) or {
		return error('tokens: invalid JSON: ${err.msg().trim_space().all_before('\n')}')
	}
	mut incoming := map[string]Token{}
	walk(root.as_map(), '', '', mut incoming)!
	check_prefixes(s.layers[int(layer)], incoming)!
	for path, tok in incoming {
		s.layers[int(layer)][path] = tok
	}
}

// clear_layer removes every token from layer.
pub fn (mut s TokenSet) clear_layer(layer Layer) {
	s.layers[int(layer)] = map[string]Token{}
}

// get_raw returns the unresolved value of the highest-priority token at path.
pub fn (s TokenSet) get_raw(path string) ?string {
	return s.lookup(path)?.raw
}

// has reports whether any layer defines path.
pub fn (s TokenSet) has(path string) bool {
	return s.layers.any(path in it)
}

// paths returns every path defined in any layer, sorted.
pub fn (s TokenSet) paths() []string {
	mut seen := map[string]bool{}
	for layer in s.layers {
		for path, _ in layer {
			seen[path] = true
		}
	}
	mut out := seen.keys()
	out.sort()
	return out
}

// resolve returns the value of path with aliases followed.
pub fn (s TokenSet) resolve(path string) !string {
	return s.resolve_token(path)!.raw
}

// resolve_token follows the alias chain at path, reading every hop from the top
// layer. An empty token_type takes the first type found along the chain.
pub fn (s TokenSet) resolve_token(path string) !Token {
	start := s.lookup(path) or { return error('tokens: unknown token "${path}"') }
	mut cur := start
	mut token_type := start.token_type
	mut chain := [path]
	for is_alias(cur.raw) {
		target := cur.raw[1..cur.raw.len - 1]
		if target in chain {
			return error('tokens: alias cycle ${chain.join(' -> ')} -> ${target}')
		}
		if chain.len > max_alias_depth {
			return error('tokens: alias chain from "${path}" exceeds ${max_alias_depth} hops')
		}
		cur = s.lookup(target) or { return error('tokens: missing alias target "${target}"') }
		chain << target
		token_type = if token_type == '' { cur.token_type } else { token_type }
	}
	return Token{
		...start
		token_type: token_type
		raw:        cur.raw
	}
}

// resolve_all resolves every defined path, in path order.
pub fn (s TokenSet) resolve_all() ![]Token {
	return s.paths().map(s.resolve_token(it)!)
}

// to_vss renders each token as `--<path, dots as dashes>: <resolved value>;`
// and fails on a value ui.parse_stylesheet would read differently. A rem length
// becomes px (see rem_px), and a fontFamily list is cut to its first family,
// because ui's font-family takes a single name.
pub fn (s TokenSet) to_vss() !string {
	mut owners := map[string]string{}
	mut out := []string{}
	for tok in s.resolve_all()! {
		ident := tok.path.replace('.', '-')
		if !ident.bytes().all(it.is_alnum() || it == `_` || it == `-`) {
			return error('tokens: "${tok.path}" is not a valid stylesheet name')
		}
		if ident in owners {
			return error('tokens: "${owners[ident]}" and "${tok.path}" both map to --${ident}')
		}
		owners[ident] = tok.path
		value := vss_value(tok)!
		check_vss_value(value) or { return error('tokens: "${tok.path}" ${err.msg()}') }
		out << '--${ident}: ${value};\n'
	}
	return out.join('')
}

// export_json writes the effective tokens in DTCG's group/token JSON layout so
// parse_json reads them back unchanged; every `$value` is written as a string.
pub fn (s TokenSet) export_json() !string {
	paths := s.paths()
	mut effective := map[string]Token{}
	for path in paths {
		effective[path] = s.lookup(path) or { continue }
	}
	// `a` and `a.b` may sit in different layers, but one document cannot hold both.
	check_prefixes(effective, effective)!
	mut out := ['{']
	mut open := []string{}
	// Sorted paths keep each group together, so no group opens twice.
	for path in paths {
		segs := path.split('.')
		for open.len > 0 && (open.len >= segs.len || open != segs[..open.len]) {
			open.pop()
			out << '\n' + '  '.repeat(open.len + 1) + '}'
		}
		for open.len < segs.len {
			sep := if out.last().ends_with('{') { '\n' } else { ',\n' }
			key := sep + '  '.repeat(open.len + 1) + json2.encode(segs[open.len]) + ': '
			out << key + (if open.len + 1 < segs.len { '{' } else { json2.encode(effective[path]) })
			open << segs[open.len]
		}
		open.pop()
	}
	out << []string{len: open.len, init: '\n' + '  '.repeat(open.len - index) + '}'}
	out << if out.len == 1 { '}\n' } else { '\n}\n' }
	return out.join('')
}

// is_alias reports whether raw is exactly one `{group.token}` reference.
pub fn is_alias(raw string) bool {
	return raw.len >= 3 && raw[0] == `{` && raw[raw.len - 1] == `}`
		&& valid_path(raw[1..raw.len - 1])
}

fn (s TokenSet) lookup(path string) ?Token {
	for i := s.layers.len - 1; i >= 0; i-- {
		return s.layers[i][path] or { continue }
	}
	return none
}

fn require(ok bool, msg string) ! {
	if !ok {
		return error(msg)
	}
}

// valid_path applies the DTCG name rules; braces in a name would read as an alias.
fn valid_path(path string) bool {
	return utf8_ok(path)
		&& path.split('.').all(it != '' && !it.starts_with('\$') && !it.contains_any('{}'))
}

fn check_token(tok Token) ! {
	if !utf8_ok(tok.path) || !utf8_ok(tok.token_type) || !utf8_ok(tok.raw)
		|| !utf8_ok(tok.description) {
		return error('tokens: "${tok.path}" holds invalid UTF-8 or a NUL byte')
	}
	if !valid_path(tok.path) {
		return error('tokens: invalid token path "${tok.path}"')
	}
	if tok.token_type != '' && tok.token_type.trim_space() == '' {
		return error('tokens: "${tok.path}" has whitespace-only token_type')
	}
}

// check_prefixes fails if a token in one map is a group of a path in the other.
// It makes two calls rather than looping over `[[a, b], [b, a]]`: V 0.5.3
// `-ownership` frees that temporary array together with the caller's maps.
fn check_prefixes(a map[string]Token, b map[string]Token) ! {
	check_groups(a, b)!
	check_groups(b, a)!
}

// check_groups fails if a token in outer is the group of a path in inner.
fn check_groups(inner map[string]Token, outer map[string]Token) ! {
	for path, _ in inner {
		for i in 0 .. path.len {
			if path[i] == `.` && path[..i] in outer {
				return error('tokens: "${path[..i]}" cannot be both a token and the group of "${path}"')
			}
		}
	}
}

// vss_value returns the resolved value of tok in the form ui stylesheets accept.
fn vss_value(tok Token) !string {
	value := tok.raw.trim(' ')
	if tok.token_type == 'fontFamily' {
		return first_family(value)
	}
	if value.ends_with('rem') {
		number := strconv.atof64(value[..value.len - 3]) or { return value }
		return format_number(number * rem_px)! + 'px'
	}
	return value
}

// first_family returns the part of a font list before its first unquoted comma.
fn first_family(list string) string {
	mut quote := u8(0)
	mut escaped := false
	for i, c in list {
		if quote != 0 {
			quote = if !escaped && c == quote { u8(0) } else { quote }
			escaped = !escaped && c == `\\`
		} else if c == `"` || c == `'` {
			quote = c
		} else if c == `,` {
			return list[..i].trim_space()
		}
	}
	return list
}

// check_vss_value refuses C0/C1 controls (U+0080..U+009F), DEL, and parse_raw_value breakers.
fn check_vss_value(value string) ! {
	require(value != '', 'resolves to an empty value')!
	require(!value.contains('/*') && !value.contains('*/'), 'contains a comment marker')!
	mut quote := u8(0)
	mut escaped := false
	mut depth := 0
	for i, c in value {
		c1_ctrl := c == 0xc2 && i + 1 < value.len && value[i + 1] >= 0x80 && value[i + 1] <= 0x9f
		require(c >= 0x20 && c != 0x7f && !c1_ctrl && c !in [`;`, `{`, `}`], 'contains a control character, `;`, `{` or `}`')!
		if quote != 0 {
			quote = if !escaped && c == quote { u8(0) } else { quote }
			escaped = !escaped && c == `\\`
		} else if c == `"` || c == `'` {
			quote = c
		} else if c == `(` || c == `)` {
			depth += if c == `(` { 1 } else { -1 }
			require(depth >= 0, 'has an unbalanced `)`')!
		}
	}
	require(quote == 0 && depth == 0, 'has an unclosed quote or `(`')!
}

// prescan rejects what x.json2 accepts: invalid UTF-8, raw control characters
// in strings, data after the root. It also bounds size and nesting.
fn prescan(src string) ! {
	require(src.len <= max_json_bytes, 'tokens: JSON is larger than ${max_json_bytes} bytes')!
	require(utf8_ok(src), 'tokens: JSON is not valid UTF-8 or contains a NUL byte')!
	body := src.trim(' \t\n\r')
	require(body.starts_with('{'), 'tokens: JSON root must be an object')!
	mut closers := []u8{}
	mut in_string := false
	for i := 0; i < body.len; i++ {
		c := body[i]
		if in_string {
			if c < 0x20 {
				return error('tokens: JSON string holds an unescaped control character')
			}
			if c == `\\` && i + 5 < body.len && body[i + 1..i + 6] == 'u0000' {
				return error('tokens: JSON is not valid UTF-8 or contains a NUL byte')
			}
			in_string = c != `"`
			i += if c == `\\` { 1 } else { 0 }
		} else if c == `{` || c == `[` {
			closers << c + 2 // each ASCII closing bracket sits two past its opener
			if closers.len > max_json_depth {
				return error('tokens: JSON nests deeper than ${max_json_depth} levels')
			}
		} else if c == `}` || c == `]` {
			if closers.pop() != c {
				return error('tokens: JSON has mismatched brackets')
			}
			if closers.len == 0 && i != body.len - 1 {
				return error('tokens: data after the JSON root object')
			}
		} else {
			in_string = c == `"`
		}
	}
	require(closers.len == 0, 'tokens: JSON document is incomplete')!
}

// utf8_ok accepts well-formed UTF-8 without NUL, which C code reads as the end.
fn utf8_ok(s string) bool {
	mut i := 0
	for i < s.len {
		c := s[i]
		n := if c < 0x80 { 0 } else { utf8_char_len(c) - 1 }
		b := if n > 0 && i + 1 < s.len { s[i + 1] } else { u8(0x80) }
		// Second-byte limits rule out overlong forms, surrogates and > U+10FFFF.
		if c == 0 || (c >= 0x80 && c < 0xc2) || c > 0xf4 || i + n >= s.len
			|| (c == 0xe0 && b < 0xa0) || (c == 0xed && b > 0x9f) || (c == 0xf0 && b < 0x90)
			|| (c == 0xf4 && b > 0x8f) || (n > 0 && s[i + 1..i + n + 1].bytes().any(it & 0xc0 != 0x80)) {
			return false
		}
		i += n + 1
	}
	return true
}

// walk reads one group or token object; `$type` flows down from groups.
fn walk(node map[string]json2.Any, path string, inherited string, mut out map[string]Token) ! {
	where := if path == '' { 'the root object' } else { '"${path}"' }
	own_type := meta_string(node, '\$type', where)!
	description := meta_string(node, '\$description', where)!
	token_type := if own_type == '' { inherited } else { own_type }
	is_token := '\$value' in node
	require(!is_token || path != '', 'tokens: the root object cannot be a token')!
	for key in node.keys().filter(it !in known_keys) {
		child := node[key] or { json2.null }
		child_path := if path == '' { key } else { '${path}.${key}' }
		if key.contains('.') || !valid_path(key) {
			return error('tokens: bad or unsupported key "${key}" in ${where}')
		}
		if is_token {
			return error('tokens: token ${where} cannot also hold "${key}"')
		}
		if child !is map[string]json2.Any {
			return error('tokens: "${child_path}" must be a group or token')
		}
		walk(child as map[string]json2.Any, child_path, token_type, mut out)!
	}
	if is_token {
		if out.len >= max_tokens {
			return error('tokens: document defines more than ${max_tokens} tokens')
		}
		tok := Token{
			path:        path
			token_type:  token_type
			raw:         value_raw(node['\$value'] or { json2.null }, token_type, path)!
			description: description
		}
		check_token(tok)!
		out[path] = tok
	}
}

fn meta_string(node map[string]json2.Any, key string, where string) !string {
	value := node[key] or { return '' }
	if value !is string || (key == '\$type' && (value as string).trim_space() == '') {
		return error('tokens: ${key} of ${where} must be a string, and \$type must not be empty')
	}
	return value as string
}

fn value_raw(value json2.Any, token_type string, path string) !string {
	return match value {
		string { value }
		bool { value.str() }
		f64 { format_number(value)! }
		map[string]json2.Any {
			if token_type == 'color' {
				color_raw(value, path)!
			} else {
				measure_raw(value, token_type, path)!
			}
		}
		[]json2.Any { array_raw(value, token_type, path)! }
		else { return error('tokens: "${path}" has a null or unsupported \$value') }
	}
}

// measure_raw reads DTCG 2025.10 dimension (section 8.2: px/rem) and duration
// (section 8.5: ms/s) objects. Colors go to color_raw; other composite values are out of scope.
fn measure_raw(obj map[string]json2.Any, token_type string, path string) !string {
	number := obj['value'] or { json2.null }
	unit := obj['unit'] or { json2.null }
	u := if unit is string { unit } else { '' }
	unit_ok := (token_type == 'dimension' && u in ['px', 'rem'])
		|| (token_type == 'duration' && u in ['ms', 's'])
	if obj.len != 2 || number !is f64 || !unit_ok {
		return error('tokens: "${path}" object \$value must be a dimension (px/rem) or duration (ms/s) {"value": <number>, "unit": "<unit>"}')
	}
	return format_number(number as f64)! + u
}

// color_raw reads a DTCG 2025.10 color object into the matching CSS color
// function. `hex` is used only when colorSpace is not one ui can render.
fn color_raw(obj map[string]json2.Any, path string) !string {
	space_any := obj['colorSpace'] or { json2.null }
	components_any := obj['components'] or { json2.null }
	alpha_any := obj['alpha'] or { json2.Any(1.0) }
	hex_any := obj['hex'] or { json2.Any('') }
	space := if space_any is string { space_any } else { '' }
	components := if components_any is []json2.Any { components_any } else { []json2.Any{} }
	alpha := if alpha_any is f64 { alpha_any } else { -1.0 }
	hex := if hex_any is string { hex_any } else { '#' }
	require(space != '' && obj.keys().all(it in ['colorSpace', 'components', 'alpha', 'hex'])
		&& components.len == 3 && components.all(it is f64 || (it is string && it == 'none'))
		&& alpha >= 0 && alpha <= 1 && (hex == '' || is_hex_color(hex)),
		'tokens: "${path}" color \$value must be {"colorSpace": "<space>", "components": [<number or "none">, x3], "alpha": <0 to 1>, "hex": "#rrggbb"} with alpha and hex optional')!
	if space !in color_fn_spaces && space !in color_functions {
		require(hex != '', 'tokens: "${path}" has unsupported colorSpace "${space}" and no hex fallback')!
		return if alpha == 1 { hex } else { '${hex}${int(math.round(alpha * 255)):02x}' }
	}
	// ui has no `none` keyword; outside interpolation CSS reads it as 0.
	mut args := components.map(if it is f64 { color_number(it)! } else { '0' }).join(' ')
	if alpha != 1 {
		args += ' / ' + color_number(alpha)!
	}
	return if space in color_functions { '${space}(${args})' } else { 'color(${space} ${args})' }
}

fn is_hex_color(s string) bool {
	return s.len == 7 && s[0] == `#` && s[1..].bytes().all(it.is_hex_digit())
}

// color_number avoids exponents, which ui's color functions do not parse.
fn color_number(n f64) !string {
	text := format_number(n)!
	return if text.contains('e') { '${n:.6f}' } else { text }
}

fn array_raw(items []json2.Any, token_type string, path string) !string {
	if token_type == 'cubicBezier' {
		n := items.filter(it is f64).map(it as f64)
		// DTCG and ui both require x1 and x2 to stay within [0, 1].
		require(items.len == 4 && n.len == 4 && n[0] >= 0 && n[0] <= 1 && n[2] >= 0 && n[2] <= 1,
			'tokens: "${path}" cubicBezier \$value must be [x1, y1, x2, y2] with x1 and x2 in [0, 1]')!
		return 'cubic-bezier(${n.map(format_number(it)!).join(', ')})'
	}
	if token_type == 'fontFamily' {
		names := items.filter(it is string).map((it as string).trim_space())
		require(names.len > 0 && names.len == items.len && '' !in names, 'tokens: "${path}" fontFamily \$value must list non-empty strings')!
		return names.map(font_name(it)).join(', ')
	}
	return error('tokens: "${path}" has an unsupported array \$value')
}

// font_name leaves plain identifiers bare so generics like `serif` stay keywords.
fn font_name(name string) string {
	bare := name[0].is_letter() && name.bytes().all(it.is_alnum() || it == `_` || it == `-`)
	return if bare { name } else { '"' + name.replace('\\', '\\\\').replace('"', '\\"') + '"' }
}

fn format_number(n f64) !string {
	require(math.is_finite(n), 'tokens: numbers must be finite')!
	// json2 prints the shortest exact form with no `.0`; `-0` folds to `0`.
	return if n == 0 { '0' } else { json2.encode(n) }
}
