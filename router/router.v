// Module router provides declarative URL/view route matching with named path
// parameters, wildcard catch-alls, RFC 3986 percent-decoding, reverse path
// building, and a bounded copy-on-write navigation history stack.
module router

pub const max_routes = 1024
pub const max_path_bytes = 4096
pub const max_segments = 64
pub const max_query_params = 128
pub const default_max_history = 256

const hex_digits = '0123456789ABCDEF'

enum SegKind {
	static_seg
	param
	wildcard
}

struct RouteSeg {
	kind SegKind
	text string
}

struct CompiledRoute {
	name    string
	pattern string
	segs    []RouteSeg
}

// RouteDef declares a named route pattern such as '/users/:id' or '/files/*path'.
pub struct RouteDef {
pub:
	name    string
	pattern string
}

// RouteMatch is the resolved outcome of matching a URL against a Router.
// path is the normalized path; raw_url is the normalized path plus original query/fragment.
pub struct RouteMatch {
pub:
	name     string
	pattern  string
	path     string
	raw_url  string
	params   map[string]string
	query    map[string]string
	fragment string
}

// Router holds compiled route definitions and matches or formats application paths.
// The zero value is a valid empty Router.
pub struct Router {
mut:
	routes []CompiledRoute
}

// Navigator tracks a bounded back/forward history of matched routes against a Router.
pub struct Navigator {
mut:
	router      Router
	entries     []RouteMatch
	cursor      int
	max_history int
}

// new_router returns an empty Router.
pub fn new_router() Router {
	return Router{}
}

// len returns the number of registered routes.
pub fn (r &Router) len() int {
	return r.routes.len
}

// add validates and registers one route; duplicate route names fail closed.
pub fn (mut r Router) add(name string, pattern string) ! {
	compiled := compile_route(name, pattern)!
	for existing in r.routes {
		if existing.name == compiled.name {
			return error('router: duplicate route name "${name}"')
		}
	}
	if r.routes.len >= max_routes {
		return error('router: exceeds ${max_routes} routes')
	}
	mut out := r.routes.clone()
	out << compiled
	r.routes = out
}

// add_all atomically registers all routes; on any error the router is unchanged.
pub fn (mut r Router) add_all(defs []RouteDef) ! {
	want := r.routes.len + defs.len
	init_cap := if want > max_routes { max_routes } else { want }
	mut next := []CompiledRoute{cap: init_cap}
	mut seen := map[string]bool{}
	for existing in r.routes {
		seen[existing.name] = true
		next << existing
	}
	for def in defs {
		compiled := compile_route(def.name, def.pattern)!
		if compiled.name in seen {
			return error('router: duplicate route name "${def.name}"')
		}
		if next.len >= max_routes {
			return error('router: exceeds ${max_routes} routes')
		}
		seen[compiled.name] = true
		next << compiled
	}
	r.routes = next
}

// match_url matches raw_url (path with optional ?query and #fragment) against registered
// routes, selecting the highest-priority match (static > param > wildcard left-to-right).
pub fn (r &Router) match_url(raw_url string) !RouteMatch {
	parsed := parse_url(raw_url)!
	mut found := false
	mut best_route := CompiledRoute{}
	mut best_params := map[string]string{}
	for route in r.routes {
		params := match_segments(route.segs, parsed.segs) or { continue }
		if !found || route_outranks(route.segs, best_route.segs) {
			found = true
			best_route = route
			best_params = params.clone()
		}
	}
	if !found {
		return error('router: no route matches "${parsed.path}"')
	}
	return RouteMatch{
		name:     best_route.name
		pattern:  best_route.pattern
		path:     parsed.path
		raw_url:  parsed.raw_url
		params:   best_params
		query:    parsed.query
		fragment: parsed.fragment
	}
}

// build_path constructs a normalized, RFC 3986 percent-encoded path for route name
// using params. Missing or invalid parameters fail closed.
pub fn (r &Router) build_path(name string, params map[string]string) !string {
	mut target := CompiledRoute{}
	mut found := false
	for route in r.routes {
		if route.name == name {
			target = route
			found = true
			break
		}
	}
	if !found {
		return error('router: unknown route "${name}"')
	}
	if target.segs.len == 0 {
		return '/'
	}
	mut parts := []string{cap: target.segs.len}
	for seg in target.segs {
		match seg.kind {
			.static_seg {
				parts << percent_encode_segment(seg.text)
			}
			.param {
				val := params[seg.text] or {
					return error('router: missing param "${seg.text}" for route "${name}"')
				}
				if val == '' || val == '.' || val == '..' || !utf8_no_ctrl(val, true) {
					return error('router: param "${seg.text}" must be non-empty valid UTF-8 (not "." or "..") without controls')
				}
				parts << percent_encode_segment(val)
			}
			.wildcard {
				val := params[seg.text] or {
					return error('router: missing param "${seg.text}" for route "${name}"')
				}
				if val != '' {
					if !utf8_no_ctrl(val, true) {
						return error('router: wildcard "${seg.text}" contains invalid UTF-8 or controls')
					}
					for sub in val.split('/') {
						if sub == '' || sub == '.' || sub == '..' {
							return error('router: wildcard "${seg.text}" contains empty or dot segment')
						}
						parts << percent_encode_segment(sub)
					}
				}
			}
		}
	}
	if parts.len > max_segments {
		return error('router: built path exceeds ${max_segments} segments')
	}
	path := if parts.len == 0 { '/' } else { '/' + parts.join('/') }
	if path.len > max_path_bytes {
		return error('router: built path exceeds ${max_path_bytes} bytes')
	}
	return path
}

// new_navigator creates a Navigator initialized at initial_url with bounded history depth.
// It borrows r and keeps its own copy of the routes, so callers built with -ownership can
// keep using r afterward (for example to build_path the URLs they push).
pub fn new_navigator(r &Router, initial_url string, max_history int) !Navigator {
	if max_history <= 0 {
		return error('router: max_history must be positive')
	}
	first := r.match_url(initial_url)!
	return Navigator{
		router:      Router{
			routes: r.routes.clone()
		}
		entries:     [first]
		cursor:      0
		max_history: max_history
	}
}

// current returns a copy of the active RouteMatch, or an empty RouteMatch on zero-value Navigator{}.
pub fn (n &Navigator) current() RouteMatch {
	if n.entries.len == 0 {
		return RouteMatch{}
	}
	return clone_match(n.entries[n.cursor])
}

// history_len returns the number of entries retained in the navigation history.
pub fn (n &Navigator) history_len() int {
	return n.entries.len
}

// cursor returns the zero-based index of the current history entry.
pub fn (n &Navigator) cursor() int {
	return n.cursor
}

// can_back reports whether back() can step to a previous entry.
pub fn (n &Navigator) can_back() bool {
	return n.entries.len > 0 && n.cursor > 0
}

// can_forward reports whether forward() can step to a forward entry.
pub fn (n &Navigator) can_forward() bool {
	return n.entries.len > 0 && n.cursor + 1 < n.entries.len
}

// push resolves raw_url, discards any forward history, evicts the oldest entry if
// exceeding max_history, and advances to the new match. On error, state is unchanged.
pub fn (mut n Navigator) push(raw_url string) !RouteMatch {
	if n.entries.len == 0 {
		return error('router: navigator must be created with new_navigator')
	}
	matched := n.router.match_url(raw_url)!
	keep := n.cursor + 1
	start := if keep >= n.max_history { keep - n.max_history + 1 } else { 0 }
	mut out := n.entries[start..keep].clone()
	out << clone_match(matched)
	n.cursor = out.len - 1
	n.entries = out
	return matched
}

// replace resolves raw_url and replaces the current history entry in place without
// disturbing back or forward entries. On error, state is unchanged.
pub fn (mut n Navigator) replace(raw_url string) !RouteMatch {
	if n.entries.len == 0 {
		return error('router: navigator must be created with new_navigator')
	}
	matched := n.router.match_url(raw_url)!
	mut out := n.entries.clone()
	out[n.cursor] = clone_match(matched)
	n.entries = out
	return matched
}

// back steps one entry backward in history and returns the active RouteMatch.
pub fn (mut n Navigator) back() !RouteMatch {
	if !n.can_back() {
		return error('router: cannot navigate back')
	}
	n.cursor--
	return clone_match(n.entries[n.cursor])
}

// forward steps one entry forward in history and returns the active RouteMatch.
pub fn (mut n Navigator) forward() !RouteMatch {
	if !n.can_forward() {
		return error('router: cannot navigate forward')
	}
	n.cursor++
	return clone_match(n.entries[n.cursor])
}

// clone_match borrows m so push and replace can store a clone and still return m.
fn clone_match(m &RouteMatch) RouteMatch {
	return RouteMatch{
		...*m
		params: m.params.clone()
		query:  m.query.clone()
	}
}

struct ParsedUrl {
	path     string
	raw_url  string
	segs     []string
	query    map[string]string
	fragment string
}

fn compile_route(name string, pattern string) !CompiledRoute {
	if name == '' || !utf8_no_ctrl(name, false) {
		return error('router: route name must be non-empty valid UTF-8 without whitespace or controls')
	}
	if pattern == '' || pattern.len > max_path_bytes || pattern[0] != `/`
		|| !utf8_no_ctrl(pattern, false) || pattern.contains_any('?#') {
		return error('router: pattern "${pattern}" must start with "/" and contain no query, fragment, whitespace, or controls')
	}
	if pattern == '/' {
		return CompiledRoute{
			name:    name
			pattern: '/'
			segs:    []
		}
	}
	if pattern.ends_with('/') {
		return error('router: non-root pattern "${pattern}" must not end with "/"')
	}
	raw_segs := pattern[1..].split('/')
	if raw_segs.len > max_segments {
		return error('router: pattern "${pattern}" exceeds ${max_segments} segments')
	}
	mut segs := []RouteSeg{cap: raw_segs.len}
	mut param_names := map[string]bool{}
	for idx, raw in raw_segs {
		if raw == '' || raw == '.' || raw == '..' {
			return error('router: pattern "${pattern}" contains empty or dot segment')
		}
		if raw[0] == `:` || raw[0] == `*` {
			is_wild := raw[0] == `*`
			if is_wild && idx != raw_segs.len - 1 {
				return error('router: wildcard segment "${raw}" must be last in "${pattern}"')
			}
			pname := raw[1..]
			if !valid_ident(pname) {
				return error('router: invalid parameter name "${pname}" in "${pattern}"')
			}
			if pname in param_names {
				return error('router: duplicate parameter name "${pname}" in "${pattern}"')
			}
			param_names[pname] = true
			segs << RouteSeg{
				kind: if is_wild { .wildcard } else { .param }
				text: pname
			}
		} else {
			if raw.contains('%') {
				return error('router: static segment "${raw}" must not contain "%"')
			}
			segs << RouteSeg{
				kind: .static_seg
				text: raw
			}
		}
	}
	return CompiledRoute{
		name:    name
		pattern: pattern
		segs:    segs
	}
}

fn parse_url(raw_url string) !ParsedUrl {
	if raw_url == '' || raw_url.len > max_path_bytes || !utf8_no_ctrl(raw_url, false) {
		return error('router: URL must be 1..${max_path_bytes} valid UTF-8 bytes without whitespace or controls')
	}
	mut rest := raw_url
	mut raw_frag := ''
	mut has_frag := false
	hash := rest.index_u8(`#`)
	if hash >= 0 {
		raw_frag = rest[hash + 1..]
		rest = rest[..hash]
		has_frag = true
	}
	mut raw_query := ''
	mut has_query := false
	q := rest.index_u8(`?`)
	if q >= 0 {
		raw_query = rest[q + 1..]
		rest = rest[..q]
		has_query = true
	}
	if rest == '' || rest[0] != `/` {
		return error('router: URL path must start with "/"')
	}
	if rest.contains('//') {
		return error('router: URL path "${rest}" contains empty segment')
	}
	norm_path := if rest.len > 1 && rest.ends_with('/') { rest[..rest.len - 1] } else { rest }
	mut segs := []string{}
	if norm_path != '/' {
		raw_segs := norm_path[1..].split('/')
		if raw_segs.len > max_segments {
			return error('router: URL path exceeds ${max_segments} segments')
		}
		for seg in raw_segs {
			decoded := percent_decode(seg)!
			if decoded == '.' || decoded == '..' {
				return error('router: URL path "${norm_path}" decodes to dot segment')
			}
			segs << decoded
		}
	}
	mut query := map[string]string{}
	if has_query && raw_query != '' {
		pairs := raw_query.split('&')
		if pairs.len > max_query_params {
			return error('router: URL exceeds ${max_query_params} query parameters')
		}
		for pair in pairs {
			if pair == '' {
				return error('router: URL contains empty query parameter')
			}
			eq := pair.index_u8(`=`)
			key_end := if eq >= 0 { eq } else { pair.len }
			k := percent_decode(pair[..key_end])!
			if k == '' {
				return error('router: URL contains empty query key')
			}
			query[k] = if eq >= 0 { percent_decode(pair[eq + 1..])! } else { '' }
		}
	}
	canonical_url := norm_path + if has_query { '?' + raw_query } else { '' } + if has_frag {
		'#' + raw_frag
	} else {
		''
	}
	fragment := if has_frag { percent_decode(raw_frag)! } else { '' }
	return ParsedUrl{
		path:     norm_path
		raw_url:  canonical_url
		segs:     segs
		query:    query
		fragment: fragment
	}
}

fn match_segments(route_segs []RouteSeg, url_segs []string) ?map[string]string {
	mut params := map[string]string{}
	for i, seg in route_segs {
		match seg.kind {
			.wildcard {
				if i < url_segs.len {
					for seg_val in url_segs[i..] {
						if seg_val.contains('/') {
							return none
						}
					}
					params[seg.text] = url_segs[i..].join('/')
				} else {
					params[seg.text] = ''
				}
				return params
			}
			.static_seg {
				if i >= url_segs.len || url_segs[i] != seg.text {
					return none
				}
			}
			.param {
				if i >= url_segs.len {
					return none
				}
				params[seg.text] = url_segs[i]
			}
		}
	}
	if route_segs.len != url_segs.len {
		return none
	}
	return params
}

// route_outranks reports whether a strictly outranks b among routes matching the same
// URL (static > param > wildcard left-to-right; exact match outranks an empty trailing wildcard).
fn route_outranks(a []RouteSeg, b []RouteSeg) bool {
	limit := if a.len < b.len { a.len } else { b.len }
	for i in 0 .. limit {
		ra := seg_rank(a[i].kind)
		rb := seg_rank(b[i].kind)
		if ra != rb {
			return ra > rb
		}
	}
	return a.len < b.len
}

fn seg_rank(k SegKind) int {
	return match k {
		.static_seg { 3 }
		.param { 2 }
		.wildcard { 1 }
	}
}

// valid_ident borrows its input because compile_route stores the name after validating it.
fn valid_ident(src &string) bool {
	s := *src
	if s == '' {
		return false
	}
	for i, c in s {
		ok := (c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`) || c == `_`
			|| (i > 0 && c >= `0` && c <= `9`)
		if !ok {
			return false
		}
	}
	return true
}

fn percent_decode(raw string) !string {
	mut out := []u8{cap: raw.len}
	mut i := 0
	for i < raw.len {
		if raw[i] == `%` {
			if i + 2 >= raw.len {
				return error('router: truncated percent-escape in "${raw}"')
			}
			hi := hex_nibble(raw[i + 1]) or {
				return error('router: invalid percent-escape in "${raw}"')
			}
			lo := hex_nibble(raw[i + 2]) or {
				return error('router: invalid percent-escape in "${raw}"')
			}
			out << u8((hi << 4) | lo)
			i += 3
		} else {
			out << raw[i]
			i++
		}
	}
	decoded := out.bytestr()
	if !utf8_no_ctrl(decoded, true) {
		return error('router: decoded URL component contains invalid UTF-8 or controls')
	}
	return decoded
}

fn percent_encode_segment(raw string) string {
	mut out := []u8{cap: raw.len}
	for c in raw {
		if (c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`) || (c >= `0` && c <= `9`)
			|| c in [u8(`-`), `.`, `_`, `~`] {
			out << c
		} else {
			out << `%`
			out << hex_digits[c >> 4]
			out << hex_digits[c & 0x0f]
		}
	}
	return out.bytestr()
}

fn hex_nibble(c u8) ?u8 {
	if c >= `0` && c <= `9` {
		return c - `0`
	}
	if c >= `a` && c <= `f` {
		return c - `a` + 10
	}
	if c >= `A` && c <= `F` {
		return c - `A` + 10
	}
	return none
}

// utf8_no_ctrl borrows its input because build_path encodes a parameter after validating it.
fn utf8_no_ctrl(src &string, allow_space bool) bool {
	s := *src
	mut i := 0
	for i < s.len {
		c := s[i]
		if c < 0x20 || c == 0x7f || (!allow_space && c == ` `) {
			return false
		}
		if c == 0xc2 && i + 1 < s.len && s[i + 1] >= 0x80 && s[i + 1] <= 0x9f {
			return false
		}
		n := if c < 0x80 { 0 } else { utf8_char_len(c) - 1 }
		b := if n > 0 && i + 1 < s.len { s[i + 1] } else { u8(0x80) }
		if (c >= 0x80 && c < 0xc2) || c > 0xf4 || i + n >= s.len || (c == 0xe0 && b < 0xa0)
			|| (c == 0xed && b > 0x9f) || (c == 0xf0 && b < 0x90) || (c == 0xf4 && b > 0x8f)
			|| (n > 0 && s[i + 1..i + n + 1].bytes().any(it & 0xc0 != 0x80)) {
			return false
		}
		if !allow_space && ((n == 1 && c == 0xc2 && b == 0xa0)
			|| (n == 2 && is_unicode_ws3(c, b, s[i + 2]))) {
			return false
		}
		i += n + 1
	}
	return true
}

fn is_unicode_ws3(c u8, b u8, b2 u8) bool {
	return (c == 0xe1 && b == 0x9a && b2 == 0x80) || (c == 0xe2 && b == 0x81 && b2 == 0x9f)
		|| (c == 0xe3 && b == 0x80 && b2 == 0x80)
		|| (c == 0xe2 && b == 0x80 && ((b2 >= 0x80 && b2 <= 0x8a) || b2 in [u8(0xa8), 0xa9, 0xaf]))
}
