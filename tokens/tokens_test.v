module tokens

import math

const sample = r'{
  "$schema": "https://www.designtokens.org/schemas/2025.10/format.json",
  "color": {
    "$type": "color",
    "$description": "Palette",
    "base": {"$value": "#336699", "$description": "Brand blue"},
    "text": {"$value": "{color.base}"},
    "danger": {"$value": "red", "$deprecated": true, "$extensions": {"x.y": {"a": [1, {"b": null}]}}}
  },
  "size": {
    "$type": "dimension",
    "$deprecated": false,
    "$extensions": {"org.example": {"scale": [1, 2]}},
    "gap": {"$value": {"value": 8, "unit": "px"}},
    "radius": {"$value": {"value": 0.5, "unit": "rem"}, "$deprecated": "use gap"}
  },
  "motion": {
    "fast": {"$type": "duration", "$value": {"value": 120, "unit": "ms"}},
    "ease": {"$type": "cubicBezier", "$value": [0.2, 0, 0, 1]}
  },
  "font": {"body": {"$type": "fontFamily", "$value": ["Inter", "Helvetica Neue", "sans-serif"]}},
  "opacity": {"disabled": {"$type": "number", "$value": 0.5}},
  "flag": {"$type": "boolean", "$value": true}
}'

fn parse_err(doc string) string {
	_ := parse_json(doc) or { return err.msg() }
	return ''
}

fn set_err(mut s TokenSet, layer Layer, tok Token) string {
	s.set(layer, tok) or { return err.msg() }
	return ''
}

fn merge_err(mut s TokenSet, layer Layer, doc string) string {
	s.merge_json(layer, doc) or { return err.msg() }
	return ''
}

fn resolve_err(s TokenSet, path string) string {
	_ := s.resolve(path) or { return err.msg() }
	return ''
}

fn vss_err(s TokenSet) string {
	_ := s.to_vss() or { return err.msg() }
	return ''
}

fn export_err(s TokenSet) string {
	_ := s.export_json() or { return err.msg() }
	return ''
}

fn vss_value_err(value string) string {
	check_vss_value(value) or { return err.msg() }
	return ''
}

fn raw_of(doc string, path string) string {
	s := parse_json(doc) or { panic(err) }
	return s.get_raw(path) or { panic('missing ${path}') }
}

fn token(path string, raw string) Token {
	return Token{
		path: path
		raw:  raw
	}
}

fn nested(depth int) string {
	return '{"g":'.repeat(depth - 1) + '{"\$value":1}' + '}'.repeat(depth - 1)
}

fn test_layers_ascend_in_priority() {
	assert int(Layer.system) == 0
	assert int(Layer.platform) == 1
	assert int(Layer.brand) == 2
	assert int(Layer.component) == 3
	assert int(Layer.state) == 4
	assert int(Layer.motion) == 5
	assert int(Layer.accessibility) == 6
}

fn test_empty_and_zero_value_sets() {
	for s in [new_set(), TokenSet{}] {
		assert s.paths().len == 0
		assert !s.has('a')
		assert s.get_raw('a') == none
		assert s.resolve_all()!.len == 0
		assert s.to_vss()! == ''
		assert s.export_json()! == '{}\n'
		assert resolve_err(s, 'a') == 'tokens: unknown token "a"'
	}
	assert parse_json('{}')!.paths().len == 0
	assert parse_json(' \n\t{ }\r\n')!.paths().len == 0
}

fn test_parse_sample_reads_every_value_form() {
	s := parse_json(sample)!
	assert s.paths() == ['color.base', 'color.danger', 'color.text', 'flag', 'font.body', 'motion.ease',
		'motion.fast', 'opacity.disabled', 'size.gap', 'size.radius']
	assert s.get_raw('color.base')? == '#336699'
	assert s.get_raw('color.text')? == '{color.base}'
	assert s.get_raw('size.gap')? == '8px'
	assert s.get_raw('size.radius')? == '0.5rem'
	assert s.get_raw('motion.fast')? == '120ms'
	assert s.get_raw('motion.ease')? == 'cubic-bezier(0.2, 0, 0, 1)'
	assert s.get_raw('font.body')? == 'Inter, "Helvetica Neue", sans-serif'
	assert s.get_raw('opacity.disabled')? == '0.5'
	assert s.get_raw('flag')? == 'true'
	assert s.lookup('color.base')? == Token{
		path:        'color.base'
		token_type:  'color'
		raw:         '#336699'
		description: 'Brand blue'
	}
	// A group description describes the group, not its tokens.
	assert s.lookup('color.text')?.description == ''
	assert s.lookup('size.gap')?.token_type == 'dimension'
	assert s.lookup('flag')?.token_type == 'boolean'
	assert s.has('color.base') && !s.has('color') && !s.has('color.bas')
}

fn test_type_inherits_from_the_nearest_group() {
	doc := r'{"$type": "color", "a": {"$value": "#fff"}, "g": {"$type": "dimension",
		"b": {"$value": "1px"}, "c": {"$type": "number", "$value": 2},
		"h": {"d": {"$value": "3px"}}}, "e": {"$type": "custom", "$value": "x"}}'
	s := parse_json(doc)!
	assert s.lookup('a')?.token_type == 'color'
	assert s.lookup('g.b')?.token_type == 'dimension'
	assert s.lookup('g.c')?.token_type == 'number'
	assert s.lookup('g.h.d')?.token_type == 'dimension'
	assert s.lookup('e')?.token_type == 'custom'
	assert parse_json(r'{"a": {"$value": "x"}}')!.lookup('a')?.token_type == ''
}

fn test_numbers_are_formatted_cleanly() {
	for literal, want in {
		'16':                  '16'
		'16.0':                '16'
		'-0':                  '0'
		'-0.0':                '0'
		'0.5':                 '0.5'
		'-2.25':               '-2.25'
		'1E2':                 '100'
		'1e-7':                '1e-7'
		'0.000001':            '0.000001'
		'123456789.123':       '123456789.123'
		'9007199254740993':    '9007199254740992'
		'0.30000000000000004': '0.30000000000000004'
	} {
		assert raw_of('{"n": {"\$value": ${literal}}}', 'n') == want, literal
	}
	assert format_number(1e21)! == '1e+21'
	assert format_number(-0.0)! == '0'
	for bad in [math.nan(), math.inf(1), math.inf(-1)] {
		_ := format_number(bad) or {
			assert err.msg() == 'tokens: numbers must be finite'
			continue
		}
		assert false, 'accepted ${bad}'
	}
	assert parse_err('{"n": {"\$value": 1e309}}').starts_with('tokens: invalid JSON')
	assert parse_err('{"n": {"\$value": -1e309}}').starts_with('tokens: invalid JSON')
	assert raw_of(r'{"b": {"$value": false}}', 'b') == 'false'
	assert raw_of(r'{"s": {"$value": ""}}', 's') == ''
}

fn test_measure_objects() {
	assert raw_of(r'{"d": {"$type": "dimension", "$value": {"unit": "rem", "value": -1.5}}}',
		'd') == '-1.5rem'
	assert raw_of(r'{"d": {"$type": "duration", "$value": {"value": 0, "unit": "s"}}}', 'd') == '0s'
	want := 'object \$value must be a dimension (px/rem) or duration (ms/s)'
	for value in [
		r'{"value": 8}',
		r'{"unit": "px"}',
		r'{"value": "8", "unit": "px"}',
		r'{"value": 8, "unit": ""}',
		r'{"value": 8, "unit": "  "}',
		r'{"value": 8, "unit": "p x"}',
		r'{"value": 8, "unit": "px\t"}',
		r'{"value": 8, "unit": "0px"}',
		r'{"value": 8, "unit": "e2px"}',
		r'{"value": 8, "unit": ".5px"}',
		r'{"value": 8, "unit": "ms"}',
		r'{"value": 8, "unit": "nonsense"}',
		r'{"value": 8, "unit": 4}',
		r'{"value": 8, "unit": "px", "extra": 1}',
		r'{"value": null, "unit": "px"}',
		r'{"value": [8], "unit": "px"}',
		r'{}',
	] {
		assert parse_err('{"d": {"\$type": "dimension", "\$value": ${value}}}').contains(want), value
	}
	assert parse_err(r'{"d": {"$type": "duration", "$value": {"value": 1, "unit": "px"}}}').contains(want)
	assert parse_err(r'{"d": {"$type": "duration", "$value": {"value": 1, "unit": "0s"}}}').contains(want)
	// Composite values (shadow, border, typography) are out of scope.
	for typ in ['', 'shadow', 'border', 'typography'] {
		doc := '{"d": {"\$type": "${typ}", "\$value": {"value": 8, "unit": "px"}}}'
		if typ == '' {
			assert parse_err(doc).contains('\$type of "d" must be a string')
		} else {
			assert parse_err(doc).contains(want), typ
		}
	}
	assert parse_err(r'{"d": {"$value": {"value": 8, "unit": "px"}}}').contains(want)
}

fn color_doc(value string) string {
	return '{"c": {"\$type": "color", "\$value": ${value}}}'
}

fn test_color_objects() {
	for value, want in {
		r'{"colorSpace":"srgb","components":[1,0,0.5],"alpha":1,"hex":"#ff0080"}':   'color(srgb 1 0 0.5)'
		r'{"colorSpace":"display-p3","components":[1,"none",1e-7],"alpha":0.5}':     'color(display-p3 1 0 0.000000 / 0.5)'
		r'{"colorSpace":"hsl","components":[330,100,50]}':                           'hsl(330 100 50)'
		r'{"colorSpace":"oklch","components":[0.7,0.1,200],"alpha":0}':              'oklch(0.7 0.1 200 / 0)'
		r'{"colorSpace":"future","components":[1,2,3],"hex":"#ff0080"}':             '#ff0080'
		r'{"colorSpace":"future","components":[1,2,3],"alpha":0.5,"hex":"#ff0080"}': '#ff008080'
	} {
		assert raw_of(color_doc(value), 'c') == want, value
	}
	for value in [
		r'{}',
		r'{"components":[1,0,0]}',
		r'{"colorSpace":4,"components":[1,0,0]}',
		r'{"colorSpace":"srgb"}',
		r'{"colorSpace":"srgb","components":[1,0]}',
		r'{"colorSpace":"srgb","components":[1,0,0,1]}',
		r'{"colorSpace":"srgb","components":[1,0,"0"]}',
		r'{"colorSpace":"srgb","components":[1,0,null]}',
		r'{"colorSpace":"srgb","components":[1,0,0],"alpha":1.1}',
		r'{"colorSpace":"srgb","components":[1,0,0],"alpha":-0.1}',
		r'{"colorSpace":"srgb","components":[1,0,0],"alpha":"1"}',
		r'{"colorSpace":"srgb","components":[1,0,0],"hex":"#f00"}',
		r'{"colorSpace":"srgb","components":[1,0,0],"hex":4}',
		r'{"colorSpace":"srgb","components":[1,0,0],"extra":1}',
		r'{"value":8,"unit":"px"}',
	] {
		assert parse_err(color_doc(value)).starts_with('tokens: "c" color \$value must be'), value
	}
	assert parse_err(color_doc(r'{"colorSpace":"future","components":[1,2,3]}')) == 'tokens: "c" has unsupported colorSpace "future" and no hex fallback'
}

fn test_cubic_bezier_arrays() {
	assert raw_of(r'{"e": {"$type": "cubicBezier", "$value": [0, -0.5, 1, 1.5]}}', 'e') == 'cubic-bezier(0, -0.5, 1, 1.5)'
	assert raw_of(r'{"e": {"$type": "cubicBezier", "$value": [1, 0, 0, 1]}}', 'e') == 'cubic-bezier(1, 0, 0, 1)'
	for value in ['[0, 0, 1]', '[0, 0, 1, 1, 1]', '[]', '[0, "0", 1, 1]', '[0, null, 1, 1]',
		'[1.5, 0, 0, 1]', '[-0.1, 0, 0, 1]', '[0, 0, 1.01, 1]', '[0, 0, -1, 1]', '[[0], 0, 1, 1]'] {
		got := parse_err('{"e": {"\$type": "cubicBezier", "\$value": ${value}}}')
		assert got.contains('cubicBezier \$value must be [x1, y1, x2, y2]'), value
	}
	assert parse_err(r'{"e": {"$value": [0, 0, 1, 1]}}').contains('unsupported array \$value')
	assert parse_err(r'{"e": {"$type": "number", "$value": [0, 0, 1, 1]}}').contains('unsupported array')
}

fn test_font_family_arrays() {
	doc := r'{"f": {"$type": "fontFamily", "$value": [" Inter ", "Helvetica Neue", "sans-serif",
		"a,b", "O\"Brien", "back\\slash", "9to5", "-x", "_x", "École", "system-ui"]}}'
	assert raw_of(doc, 'f') == 'Inter, "Helvetica Neue", sans-serif, "a,b", "O\\"Brien", "back\\\\slash", "9to5", "-x", "_x", "École", system-ui'
	assert font_name('serif') == 'serif'
	assert font_name("it's") == '"it\'s"'
	assert raw_of(r'{"f": {"$type": "fontFamily", "$value": "Inter, serif"}}', 'f') == 'Inter, serif'
	for value in ['[]', '[""]', '["  "]', '["Inter", ""]', '["Inter", 4]', '[null]', '[["Inter"]]'] {
		got := parse_err('{"f": {"\$type": "fontFamily", "\$value": ${value}}}')
		assert got.contains('fontFamily \$value must list non-empty strings'), value
	}
}

fn test_rejects_null_and_unsupported_values() {
	assert parse_err(r'{"a": {"$value": null}}') == 'tokens: "a" has a null or unsupported \$value'
	assert parse_err(r'{"g": {"a": {"$type": "shadow", "$value": {"color": "#000"}}}}').contains('"g.a" object \$value')
}

fn test_key_rules() {
	for key in ['', 'a.b', 'a{', '}a', '{a}', '\$x', '\$extends', '\$ref', '\$root'] {
		doc := '{"g": {"${key}": {"\$value": 1}}}'
		assert parse_err(doc) == 'tokens: bad or unsupported key "${key}" in "g"', key
	}
	assert parse_err(r'{"a.b": {"$value": 1}}') == 'tokens: bad or unsupported key "a.b" in the root object'
	// Escapes decode before the check, so they cannot smuggle a dot in.
	assert parse_err(r'{"a\u002eb": {"$value": 1}}').contains('bad or unsupported key "a.b"')
	assert parse_err(r'{"g": {"$extends": "{other}", "a": {"$value": 1}}}').contains('"\$extends"')
	assert parse_err(r'{"a": {"$value": 1, "$unknown": 2}}').contains('"\$unknown" in "a"')
	// Names may hold spaces, dashes and non-ASCII text.
	s := parse_json(r'{"a b": {"c-d": {"é": {"$value": 1}}}}')!
	assert s.paths() == ['a b.c-d.é']
}

fn test_token_structure_rules() {
	assert parse_err(r'{"$value": 1}') == 'tokens: the root object cannot be a token'
	assert parse_err(r'{"a": {"$value": 1, "b": {"$value": 2}}}') == 'tokens: token "a" cannot also hold "b"'
	assert parse_err(r'{"a": 1}') == 'tokens: "a" must be a group or token'
	assert parse_err(r'{"g": {"a": "x"}}') == 'tokens: "g.a" must be a group or token'
	assert parse_err(r'{"g": {"a": [1]}}') == 'tokens: "g.a" must be a group or token'
	assert parse_err(r'{"g": {"a": null}}') == 'tokens: "g.a" must be a group or token'
	assert parse_err(r'{"a": {"$type": 5, "$value": 1}}').contains('\$type of "a" must be a string')
	assert parse_err(r'{"a": {"$type": "", "$value": 1}}').contains('\$type must not be empty')
	assert parse_err(r'{"a": {"$type": " ", "$value": 1}}').contains('\$type must not be empty')
	assert parse_err(r'{"$type": ["color"]}').contains('\$type of the root object')
	assert parse_err(r'{"a": {"$description": 5, "$value": 1}}').contains('\$description of "a" must be a string')
	assert parse_err(r'{"g": {"$description": {}}}').contains('\$description of "g"')
	assert parse_json(r'{"a": {"$description": "", "$value": 1}}')!.has('a')
	// An empty group contributes nothing.
	assert parse_json(r'{"g": {"$description": "x", "h": {}}}')!.paths().len == 0
	// Escaped NUL is rejected in tokens, keys, empty groups, metadata, and duplicate keys.
	nul_err := 'tokens: JSON is not valid UTF-8 or contains a NUL byte'
	assert parse_err(r'{"a": {"$value": "x\u0000"}}') == nul_err
	assert parse_err(r'{"a\u0000": {"$value": 1}}') == nul_err
	assert parse_err(r'{"g\u0000": {}}') == nul_err
	assert parse_err(r'{"g": {"$description": "\u0000"}}') == nul_err
	assert parse_err(r'{"g":{"$extensions":{"note":"\u0000"}},"x":{"$value":"one"}}') == nul_err
	assert parse_err(r'{"x":{"$value":"\u0000","$value":"one"}}') == nul_err
	// An escaped backslash followed by literal u0000 is not a NUL escape.
	assert raw_of(r'{"a": {"$value": "\\u0000"}}', 'a') == r'\u0000'
}

fn test_prescan_bounds_and_structure() {
	pad := '{}' + ' '.repeat(max_json_bytes - 2)
	prescan(pad)!
	assert parse_err(pad + ' ') == 'tokens: JSON is larger than ${max_json_bytes} bytes'
	head, tail := '{"a": {"\$value": "', '"}}'
	fill := max_json_bytes - head.len - tail.len
	big := head + 'x'.repeat(fill) + tail
	assert big.len == max_json_bytes
	assert parse_json(big)!.get_raw('a')?.len == fill
	assert parse_json(nested(max_json_depth))!.has('g.'.repeat(max_json_depth - 2) + 'g')
	assert parse_err(nested(max_json_depth + 1)) == 'tokens: JSON nests deeper than 64 levels'
	assert parse_err('{"a":' + '['.repeat(100000)) == 'tokens: JSON nests deeper than 64 levels'
	assert parse_err('{"a":{"\$type":"fontFamily","\$value":' + '['.repeat(63) + ']'.repeat(63) +
		'}}') == 'tokens: JSON nests deeper than 64 levels'
	for doc in ['', ' ', '[]', '[{}]', '"x"', '1', 'null', 'true', '\xef\xbb\xbf{}'] {
		assert parse_err(doc) == 'tokens: JSON root must be an object', doc
	}
	for doc in ['{}}', '{} {}', '{}x', '{"a":{"\$value":1}}}', '{"a":{"\$value":1}}]', '{} 1'] {
		assert parse_err(doc) == 'tokens: data after the JSON root object', doc
	}
	for doc in ['{', '{"a":', '{"a":{"\$value":"x', '{"a":"\\', '{"a":{"\$value":"x"}'] {
		assert parse_err(doc) == 'tokens: JSON document is incomplete', doc
	}
	for doc in ['{"a":[}', '{"a":{]}', '{]'] {
		assert parse_err(doc) == 'tokens: JSON has mismatched brackets', doc
	}
	assert parse_err('{"a":{"\$value":"x\ny"}}') == 'tokens: JSON string holds an unescaped control character'
	assert parse_err('{"a":{"\$value":"x\ty"}}') == 'tokens: JSON string holds an unescaped control character'
	assert parse_err('{"a":{"\$value":"x\x00"}}') == 'tokens: JSON is not valid UTF-8 or contains a NUL byte'
	assert parse_err('{"a":{"\$value":"\xff"}}') == 'tokens: JSON is not valid UTF-8 or contains a NUL byte'
	// Brackets and quotes inside strings are data, not structure.
	s := parse_json(r'{"a": {"$value": "}]\"{[", "$description": "[{\\"}}')!
	assert s.get_raw('a')? == '}]"{['
	assert s.lookup('a')?.description == '[{\\'
	// Grammar errors that pass the structural scan still fail in x.json2.
	for doc in ['{"a" 1}', '{"a":01}', '{"a":{"\$value":1},}', '{"a":[1,]}', '{"a":tru}',
		'{"a":{"\$value":"\\x"}}', '{a:1}'] {
		assert parse_err(doc).starts_with('tokens: invalid JSON: '), doc
	}
}

fn test_utf8_validation() {
	for good in ['', 'ascii', 'é', '€', '\xf0\x9f\x98\x80', '\xf4\x8f\xbf\xbf', '\xed\x9f\xbf',
		'\xee\x80\x80'] {
		assert utf8_ok(good), good
	}
	for bad in ['\x00', 'a\x00b', '\x80', '\xbf', '\xc0\x80', '\xc1\xbf', '\xc2', '\xc2A', '\xe2\x82',
		'\xe0\x80\x80', '\xe0\x9f\xbf', '\xed\xa0\x80', '\xed\xbf\xbf', '\xf0\x80\x80\x80', '\xf0\x8f\xbf\xbf',
		'\xf4\x90\x80\x80', '\xf5\x80\x80\x80', '\xff', '\xe2\x28\xa1'] {
		assert !utf8_ok(bad), bad.bytes().hex()
	}
	assert parse_json('{"\xc3\xa9": {"\$value": "\xf0\x9f\x98\x80"}}')!.get_raw('é')? == '\xf0\x9f\x98\x80'
	assert parse_err('{"a": {"\$value": "\xed\xa0\x80"}}').contains('not valid UTF-8')
	// Older x.json2 rejects a lone surrogate escape; V 0.5.3 decodes it to the
	// invalid UTF-8 bytes ED A0 80, so check_token and valid_path must refuse it.
	bad_utf8 := 'tokens: "a" holds invalid UTF-8 or a NUL byte'
	for doc, want in {
		r'{"a": {"$value": "\ud800"}}':                      bad_utf8
		r'{"a": {"$value": "x\udfffy"}}':                    bad_utf8
		r'{"a": {"$value": "x", "$description": "\udc00"}}': bad_utf8
		r'{"a": {"$type": "\ud800", "$value": "x"}}':        bad_utf8
		r'{"g": {"\ud800": {"$value": 1}}}':                 'tokens: bad or unsupported key "\xed\xa0\x80" in "g"'
	} {
		got := parse_err(doc)
		assert got == want || got.starts_with('tokens: invalid JSON: '), doc
	}
	assert raw_of(r'{"a": {"$value": "\ud83d\ude00"}}', 'a') == '\xf0\x9f\x98\x80'
}

fn test_max_tokens_per_document() {
	mut items := []string{}
	for i in 0 .. max_tokens {
		items << '"t${i}":{"\$value":1}'
	}
	assert parse_json('{' + items.join(',') + '}')!.paths().len == max_tokens
	items << '"over":{"\$value":1}'
	assert parse_err('{' + items.join(',') + '}') == 'tokens: document defines more than 16384 tokens'
	assert parse_err('{"g":{' + items.join(',') + '}}') == 'tokens: document defines more than 16384 tokens'
}

fn test_set_validates_paths_and_text() {
	mut s := new_set()
	for path in ['', '.', 'a.', '.a', 'a..b', '\$a', 'a.\$b', '{a}', 'a.b}', 'a{b'] {
		assert set_err(mut s, .system, token(path, 'x')) == 'tokens: invalid token path "${path}"'
	}
	assert set_err(mut s, .system, token('a', 'x\xff')) == 'tokens: "a" holds invalid UTF-8 or a NUL byte'
	assert set_err(mut s, .system, token('a', 'x\x00')).contains('NUL')
	assert set_err(mut s, .system, Token{ path: 'a', raw: 'x', token_type: '\xc3' }).contains('UTF-8')
	assert set_err(mut s, .system, Token{ path: 'a', raw: 'x', description: '\x80' }).contains('UTF-8')
	assert set_err(mut s, .system, Token{ path: 'a', raw: 'x', token_type: '   ' }) == 'tokens: "a" has whitespace-only token_type'
	assert set_err(mut s, .system, token('a\xff', 'x')).contains('UTF-8')
	assert s.paths().len == 0
	s.set(.system, token('a b.é', ''))!
	assert s.get_raw('a b.é')? == ''
}

fn test_set_rejects_prefix_conflicts_within_a_layer() {
	mut s := new_set()
	s.set(.brand, token('a.b', '1'))!
	assert set_err(mut s, .brand, token('a', '2')) == 'tokens: "a" cannot be both a token and the group of "a.b"'
	assert set_err(mut s, .brand, token('a.b.c', '2')) == 'tokens: "a.b" cannot be both a token and the group of "a.b.c"'
	// Similar names are not prefixes.
	s.set(.brand, token('a.bc', '3'))!
	s.set(.brand, token('a-b', '4'))!
	s.set(.brand, token('a.b', '5'))!
	assert s.get_raw('a.b')? == '5'
	// Other layers are independent until export.
	s.set(.system, token('a', '6'))!
	s.set(.accessibility, token('a.b.c', '7'))!
	assert s.paths() == ['a', 'a-b', 'a.b', 'a.b.c', 'a.bc']
}

fn test_merge_json_is_atomic() {
	mut s := new_set()
	s.set(.brand, token('keep', 'k'))!
	s.set(.brand, token('a.b', '1'))!
	before := s.export_json()!
	for doc in [
		r'{"new": {"$value": 1}, "bad": {"$value": null}}',
		r'{"new": {"$value": 1}, "z": {"q": {"$value": "\u0000"}}}',
		r'{"new": {"$value": 1}, "a": {"$value": 2}}',
		r'{"new": {"$value": 1}, "a": {"b": {"c": {"$value": 2}}}}',
		r'{"new": {"$value": 1}} trailing',
		'{"new": {"\$value": "\xff"}}',
	] {
		assert merge_err(mut s, .brand, doc) != '', doc
		assert s.export_json()! == before, doc
		assert !s.has('new')
	}
	s.merge_json(.brand, r'{"a": {"b": {"$value": 2}, "c": {"$value": 3}}, "keep": {"$value": "k2"}}')!
	assert s.get_raw('a.b')? == '2'
	assert s.get_raw('a.c')? == '3'
	assert s.get_raw('keep')? == 'k2'
	// A conflict in another layer does not block a merge.
	s.merge_json(.state, r'{"a": {"$value": "flat"}}')!
	assert s.get_raw('a')? == 'flat'
}

fn test_cascade_priority_and_clear_layer() {
	mut s := new_set()
	layers := [Layer.system, .platform, .brand, .component, .state, .motion, .accessibility]
	for layer in layers {
		s.set(layer, token('x', layer.str()))!
	}
	for i := layers.len - 1; i >= 0; i-- {
		assert s.get_raw('x')? == layers[i].str()
		assert s.resolve('x')! == layers[i].str()
		assert s.has('x')
		s.clear_layer(layers[i])
	}
	assert !s.has('x')
	assert s.get_raw('x') == none
	s.set(.motion, token('y', '1'))!
	s.clear_layer(.system)
	assert s.get_raw('y')? == '1'
}

fn test_override_reaches_aliases_in_lower_layers() {
	mut s := parse_json(r'{"color": {"$type": "color", "base": {"$value": "#000"},
		"text": {"$value": "{color.base}"}, "link": {"$value": "{color.text}"}}}')!
	assert s.resolve('color.link')! == '#000'
	s.merge_json(.brand, r'{"color": {"base": {"$value": "#f00"}}}')!
	assert s.resolve('color.link')! == '#f00'
	assert s.get_raw('color.link')? == '{color.text}'
	s.set(.accessibility, token('color.text', '{contrast.high}'))!
	assert resolve_err(s, 'color.link') == 'tokens: missing alias target "contrast.high"'
	s.set(.platform, token('contrast.high', '#fff'))!
	assert s.resolve('color.link')! == '#fff'
	assert s.resolve('color.base')! == '#f00'
	s.clear_layer(.accessibility)
	assert s.resolve('color.link')! == '#f00'
}

fn test_is_alias_is_strict() {
	for raw in ['{a}', '{a.b}', '{a b.c-d}', '{é.x}', '{a.b.c.d}'] {
		assert is_alias(raw), raw
	}
	for raw in ['', '{', '}', '{}', '{{}}', '{a}.{b}', '{a}{b}', '{{a}}', '{a', 'a}', ' {a}', '{a} ',
		'x{a}', '{.a}', '{a.}', '{a..b}', '{\$a}', '{a.\$b}', '{a{b}', '1px {a}', '{\x00}', '{\xff}'] {
		assert !is_alias(raw), raw
	}
}

fn test_resolve_follows_chains_and_inherits_types() {
	mut s := new_set()
	s.set(.system, Token{ path: 'base', token_type: 'color', raw: '#123', description: 'b' })!
	s.set(.system, Token{ path: 'mid', raw: '{base}', description: 'm' })!
	s.set(.system, Token{ path: 'top', raw: '{mid}' })!
	s.set(.system, Token{ path: 'typed', token_type: 'string', raw: '{base}' })!
	s.set(.system, Token{ path: 'dim', token_type: 'dimension', raw: '{top}' })!
	s.set(.system, token('partial', '{a}.{b}'))!
	assert s.resolve_token('top')! == Token{
		path:       'top'
		token_type: 'color'
		raw:        '#123'
	}
	assert s.resolve_token('mid')!.description == 'm'
	assert s.resolve_token('typed')!.token_type == 'string'
	assert s.resolve_token('dim')!.token_type == 'dimension'
	assert s.resolve('partial')! == '{a}.{b}'
	all := s.resolve_all()!
	assert all.map(it.path) == ['base', 'dim', 'mid', 'partial', 'top', 'typed']
	assert all.map(it.raw) == ['#123', '#123', '#123', '{a}.{b}', '#123', '#123']
	// The type of an intermediate alias wins over the target's.
	s.set(.brand, Token{ path: 'mid', token_type: 'other', raw: '{base}' })!
	assert s.resolve_token('top')!.token_type == 'other'
}

fn test_resolve_detects_cycles_and_missing_targets() {
	mut s := new_set()
	s.set(.system, token('self', '{self}'))!
	s.set(.system, token('a', '{b}'))!
	s.set(.system, token('b', '{c}'))!
	s.set(.brand, token('c', '{a}'))!
	s.set(.system, token('lead', '{a}'))!
	s.set(.system, token('gone', '{nowhere.at.all}'))!
	assert resolve_err(s, 'self') == 'tokens: alias cycle self -> self'
	assert resolve_err(s, 'a') == 'tokens: alias cycle a -> b -> c -> a'
	assert resolve_err(s, 'lead') == 'tokens: alias cycle lead -> a -> b -> c -> a'
	assert resolve_err(s, 'gone') == 'tokens: missing alias target "nowhere.at.all"'
	assert resolve_err(s, 'nope') == 'tokens: unknown token "nope"'
	_ := s.resolve_all() or {
		assert err.msg().contains('alias cycle')
		return
	}
	assert false, 'resolve_all accepted a cycle'
}

fn test_alias_depth_is_capped() {
	mut s := new_set()
	for i in 0 .. max_alias_depth {
		s.set(.system, token('t${i}', '{t${i + 1}}'))!
	}
	s.set(.system, token('t${max_alias_depth}', 'end'))!
	assert s.resolve('t0')! == 'end'
	s.set(.system, token('t${max_alias_depth}', '{t${max_alias_depth + 1}}'))!
	s.set(.system, token('t${max_alias_depth + 1}', 'end'))!
	assert s.resolve('t1')! == 'end'
	assert resolve_err(s, 't0') == 'tokens: alias chain from "t0" exceeds 64 hops'
}

fn test_to_vss_renders_resolved_custom_properties() {
	s := parse_json(sample)!
	assert s.to_vss()! == '--color-base: #336699;
--color-danger: red;
--color-text: #336699;
--flag: true;
--font-body: Inter;
--motion-ease: cubic-bezier(0.2, 0, 0, 1);
--motion-fast: 120ms;
--opacity-disabled: 0.5;
--size-gap: 8px;
--size-radius: 8px;
'
	mut t := new_set()
	t.set(.system, token('Pad_2.x-Y', '  calc(1px + 2px)  '))!
	t.set(.system, token('q', '"a,b(" \'c)\''))!
	assert t.to_vss()! == '--Pad_2-x-Y: calc(1px + 2px);\n--q: "a,b(" \'c)\';\n'
}

fn test_to_vss_adapts_rem_and_font_lists() {
	for raw, want in {
		'0.5rem':  '8px'
		'-1.5rem': '-24px'
		'1e-1rem': '1.6px'
		'rem':     'rem'
		'"1rem"':  '"1rem"'
	} {
		assert vss_value(token('v', raw))! == want, raw
	}
	for raw, want in {
		'"Helvetica Neue", sans-serif': '"Helvetica Neue"'
		'"a,b", serif':                 '"a,b"'
		'"a\\",b", serif':              '"a\\",b"'
		'Inter , serif':                'Inter'
		'Inter':                        'Inter'
	} {
		assert vss_value(Token{ path: 'f', token_type: 'fontFamily', raw: raw })! == want, raw
	}
	// Only to_vss adapts values; the set and its JSON export keep them whole.
	s := parse_json(sample)!
	exported := s.export_json()!
	assert exported.contains('"0.5rem"')
	assert parse_json(exported)!.get_raw('font.body')? == 'Inter, "Helvetica Neue", sans-serif'
}

fn test_to_vss_rejects_unsafe_names() {
	for path in ['a b', 'é', 'a/b', 'a:b', 'a;b', 'a@b', 'a*'] {
		mut s := new_set()
		s.set(.system, token(path, 'x'))!
		assert vss_err(s) == 'tokens: "${path}" is not a valid stylesheet name', path
	}
	mut s := new_set()
	s.set(.system, token('a.b', '1'))!
	s.set(.brand, token('a-b', '2'))!
	assert vss_err(s) == 'tokens: "a-b" and "a.b" both map to --a-b'
	mut t := new_set()
	t.set(.system, token('x', '{missing}'))!
	assert vss_err(t) == 'tokens: missing alias target "missing"'
}

fn test_to_vss_rejects_unsafe_values() {
	cases := {
		'':           'resolves to an empty value'
		'   ':        'resolves to an empty value'
		' \t ':       'contains a control character, `;`, `{` or `}`'
		'\t1px\n':    'contains a control character, `;`, `{` or `}`'
		'a;b':        'contains a control character, `;`, `{` or `}`'
		'a{b':        'contains a control character, `;`, `{` or `}`'
		'a}b':        'contains a control character, `;`, `{` or `}`'
		'"a;b"':      'contains a control character, `;`, `{` or `}`'
		'a\tb':       'contains a control character, `;`, `{` or `}`'
		'a\nb':       'contains a control character, `;`, `{` or `}`'
		'a\x7fb':     'contains a control character, `;`, `{` or `}`'
		'a\x1bb':     'contains a control character, `;`, `{` or `}`'
		'a\xc2\x85b': 'contains a control character, `;`, `{` or `}`'
		'a\xc2\x80b': 'contains a control character, `;`, `{` or `}`'
		'a\xc2\x9fb': 'contains a control character, `;`, `{` or `}`'
		'a/*b':       'contains a comment marker'
		'a*/b':       'contains a comment marker'
		'"/*"':       'contains a comment marker'
		'"abc':       'has an unclosed quote or `(`'
		"'abc":       'has an unclosed quote or `(`'
		'"abc\\"':    'has an unclosed quote or `(`'
		'"a\'':       'has an unclosed quote or `(`'
		'calc(1px':   'has an unclosed quote or `(`'
		')(':         'has an unbalanced `)`'
		'a)':         'has an unbalanced `)`'
		'f(a))(':     'has an unbalanced `)`'
		'url("a)")(': 'has an unclosed quote or `(`'
	}
	for value, want in cases {
		assert vss_value_err(value.trim(' ')) == want, value
		mut s := new_set()
		s.set(.system, token('v', value))!
		assert vss_err(s) == 'tokens: "v" ${want}', value
	}
	for value in ['"a\\"b"', '\'a"b\'', 'url("a)")', '"(" ")"', 'f(g(h))', 'a/b*c', '#fff !important',
		'é\xf0\x9f\x98\x80', '"\\\\"', '1px solid rgb(0 0 0 / 50%)'] {
		assert vss_value_err(value) == '', value
	}
}

fn test_export_json_layout_and_escaping() {
	mut s := new_set()
	s.set(.system, Token{ path: 'a.b', token_type: 'number', raw: '1', description: 'd' })!
	s.set(.system, token('a.c', '{a.b}'))!
	s.set(.system, token('z', 'x'))!
	s.set(.brand, Token{ path: 'a.b', token_type: 'number', raw: '2' })!
	assert s.export_json()! == '{
  "a": {
    "b": {"\$type":"number","\$value":"2"},
    "c": {"\$value":"{a.b}"}
  },
  "z": {"\$value":"x"}
}
'
	mut e := new_set()
	e.set(.system, Token{ path: 'k', raw: 'q" b\\ \x08\x0c\n\r\t \x01\x1f\x7f é', description: '</x>' })!
	assert e.export_json()! == '{\n  "k": {"\$value":"q\\" b\\\\ \\b\\f\\n\\r\\t \\u0001\\u001f\x7f é","\$description":"</x>"}\n}\n'
}

fn test_export_json_rejects_cross_layer_prefix_conflicts() {
	mut s := new_set()
	s.set(.system, token('a', '1'))!
	s.set(.brand, token('a.b', '2'))!
	assert export_err(s) == 'tokens: "a" cannot be both a token and the group of "a.b"'
	s.clear_layer(.system)
	assert s.export_json()! == '{\n  "a": {\n    "b": {"\$value":"2"}\n  }\n}\n'
}

fn test_export_json_round_trips() {
	mut s := parse_json(sample)!
	s.merge_json(.brand, r'{"color": {"base": {"$value": "#f00", "$type": "color"}}}')!
	s.set(.state, Token{
		path:        'odd.q" b\\.\x02\t.é x'
		token_type:  't"\n'
		raw:         'v\x08\x0c\n\r\t\x01"\\€'
		description: 'line\nbreak'
	})!
	s.set(.motion, token('deep.a-c', '1'))!
	s.set(.motion, token('deep.a.b', '2'))!
	s.set(.motion, token('deep.a.d', '3'))!
	s.set(.motion, token('deep.a-c2.x', '4'))!
	s.set(.motion, token('deep.alias', '{deep.a-c2.x}'))!
	s.set(.accessibility, token('empty', ''))!
	exported := s.export_json()!
	back := parse_json(exported)!
	assert back.paths() == s.paths()
	for path in s.paths() {
		assert back.lookup(path)? == s.lookup(path)?, path
	}
	assert back.export_json()! == exported
	assert back.resolve_all()! == s.resolve_all()!
}
