module mcp

fn rejects(src string, limits JsonLimits, reason string) {
	validate_json_object(src, limits) or {
		assert err.msg().contains(reason), '${src}: ${err.msg()}'
		return
	}
	assert false, 'accepted ${src}'
}

fn accepts(src string, limits JsonLimits) bool {
	validate_json_object(src, limits) or { return false }
	return true
}

fn nest(depth int) string {
	// One root object plus depth - 1 arrays.
	return '{"a":' + '['.repeat(depth - 1) + ']'.repeat(depth - 1) + '}'
}

fn test_accepts_strict_json_objects() {
	for src in [
		'{}',
		' \t\r\n{ } \n',
		'{"a":[1,2,{"b":null}],"c":true,"d":false,"e":"x"}',
		'{"n":[0,-0,0.5,-1.25e+10,1E-3,0e5,12345678901234567890,1e400]}',
		'{"s":"\\"\\\\\\/\\b\\f\\n\\r\\t\\u00e9\\uD83D\\uDE00 \u007f café"}',
		'{"a":{"a":{"a":1}},"b":[{"a":1},{"a":2}]}',
		'{"":1}',
	] {
		assert accepts(src), src
	}
}

fn test_byte_limit_and_utf8() {
	assert accepts('{"a":1}', max_bytes: 7)
	rejects('{"a":1}', JsonLimits{ max_bytes: 6 }, 'too large')
	rejects('{}', JsonLimits{ max_bytes: -1 }, 'too large')
	rejects('{"a":"' + [u8(0xff)].bytestr() + '"}', JsonLimits{}, 'UTF-8')
	rejects('{"a":"' + [u8(0xed), 0xa0, 0x80].bytestr() + '"}', JsonLimits{}, 'UTF-8')
}

fn test_root_must_be_a_single_object() {
	for src in ['', '   ', '[1,', '[] x'] {
		rejects(src, JsonLimits{}, if src.starts_with('[]') {
			'after the root'
		} else {
			'unexpected'
		})
	}
	// A root that is not an object is refused only once it has proved to be
	// valid JSON, and its limits still apply.
	for src in ['[]', '1', '"x"', 'null', 'true', ' [1, {"a": 2}] '] {
		rejects(src, JsonLimits{}, 'root must be an object')
	}
	rejects('['.repeat(65) + ']'.repeat(65), JsonLimits{}, 'nests too deeply')
	for src in ['{} {}', '{}x', '{},', '{}]', '{}' + [u8(0)].bytestr()] {
		rejects(src, JsonLimits{}, 'after the root object')
	}
}

fn test_depth_and_value_limits() {
	assert accepts(nest(64))
	rejects(nest(65), JsonLimits{}, 'nests too deeply')
	assert accepts(nest(1000), max_depth: 1000)
	rejects('{}', JsonLimits{ max_depth: 0 }, 'nests too deeply')
	// root, array, and two numbers are four values
	assert accepts('{"a":[1,2]}', max_values: 4)
	rejects('{"a":[1,2]}', JsonLimits{ max_values: 3 }, 'too many values')
	rejects('{"a":[' + '0,'.repeat(100_000) + '0]}', JsonLimits{}, 'too many values')
}

fn test_duplicate_keys_at_every_level() {
	rejects('{"a":1,"a":2}', JsonLimits{}, 'duplicate object key')
	rejects('{"x":{"a":1,"a":2}}', JsonLimits{}, 'duplicate object key')
	rejects('{"x":[{"k":1,"k":1}]}', JsonLimits{}, 'duplicate object key')
	// Escaped and literal spellings name the same key.
	rejects('{"a":1,"\\u0061":2}', JsonLimits{}, 'duplicate object key')
	rejects('{"\\ud83d\\ude00":1,"😀":2}', JsonLimits{}, 'duplicate object key')
	// A NUL escape must not collapse into a shorter key.
	assert accepts('{"a":1,"a\\u0000":2}')
}

fn test_strings() {
	for c in [u8(0x00), 0x01, 0x09, 0x0a, 0x0d, 0x1f] {
		rejects('{"a":"x' + [c].bytestr() + '"}', JsonLimits{}, 'raw control character')
	}
	rejects('{"a\nb":1}', JsonLimits{}, 'raw control character')
	for esc in ['\\x', "\\'", '\\U0041', '\\ '] {
		rejects('{"a":"${esc}"}', JsonLimits{}, 'escape')
	}
	rejects('{"a":"\\u12"}', JsonLimits{}, 'invalid unicode escape')
	rejects('{"a":"\\uZZZZ"}', JsonLimits{}, 'invalid unicode escape')
	rejects('{"a":"\\ud800"}', JsonLimits{}, 'unpaired high surrogate')
	rejects('{"a":"\\ud800x"}', JsonLimits{}, 'unpaired high surrogate')
	rejects('{"a":"\\ud800\\n"}', JsonLimits{}, 'unpaired high surrogate')
	rejects('{"a":"\\ud800\\u0041"}', JsonLimits{}, 'unpaired high surrogate')
	rejects('{"a":"\\ud800\\ud800"}', JsonLimits{}, 'unpaired high surrogate')
	rejects('{"a":"\\udc00"}', JsonLimits{}, 'unpaired low surrogate')
	rejects('{"a":"\\ude00\\ud83d"}', JsonLimits{}, 'unpaired low surrogate')
	rejects('{"a":"open', JsonLimits{}, 'unterminated string')
	rejects('{"a', JsonLimits{}, 'unterminated string')
}

fn test_numbers() {
	for n in ['01', '-01', '00', '-00.5'] {
		rejects('{"n":${n}}', JsonLimits{}, 'leading zero')
	}
	for n in ['-', '-a', '--1'] {
		rejects('{"n":${n}}', JsonLimits{}, 'missing integer digits')
	}
	for n in ['1.', '1.e5', '-0.'] {
		rejects('{"n":${n}}', JsonLimits{}, 'missing fraction digits')
	}
	for n in ['1e', '1E+', '1e-', '0e+x'] {
		rejects('{"n":${n}}', JsonLimits{}, 'missing exponent digits')
	}
	for n in ['+1', '.5', 'NaN', 'Infinity', '0x10'] {
		rejects('{"n":${n}}', JsonLimits{}, '')
	}
}

fn test_literals_and_structure() {
	for src in ['{"a":tru}', '{"a":nul}', '{"a":True}', '{"a":undefined}', '{"a":}'] {
		rejects(src, JsonLimits{}, 'unexpected character')
	}
	rejects('{"a":1,}', JsonLimits{}, 'expected an object key')
	rejects('{a:1}', JsonLimits{}, 'expected an object key')
	rejects('{"a" 1}', JsonLimits{}, 'expected a colon')
	rejects('{"a":[1,]}', JsonLimits{}, 'unexpected character')
	for src in ['{"a":1 "b":2}', '{"a":[1,2}', '{"a":[}', '{"a":{]}', '{"a":1', '{"a":[1'] {
		rejects(src, JsonLimits{}, '')
	}
	// Only the four JSON whitespace bytes may separate tokens.
	rejects('{' + [u8(0x0c)].bytestr() + '}', JsonLimits{}, 'expected an object key')
	rejects('{"a":' + [u8(0x0b)].bytestr() + '1}', JsonLimits{}, 'unexpected character')
}

fn test_root_member_spans_are_byte_exact() {
	src := '{ "id" : 12345678901234567890 , "x":{"id":1}, "s": "a\\"b" , "o":{"k":[1]} }'
	spans, unchanged := scan_json_object(src, JsonLimits{}) or { panic(err) }
	assert unchanged == src
	assert src[spans['id'].start..spans['id'].end] == '12345678901234567890'
	assert src[spans['s'].start..spans['s'].end] == '"a\\"b"'
	assert src[spans['o'].start..spans['o'].end] == '{"k":[1]}'
	escaped := '{"\\u0069d":"x"}'
	esc_spans, _ := scan_json_object(escaped, JsonLimits{}) or { panic(err) }
	assert escaped[esc_spans['id'].start..esc_spans['id'].end] == '"x"'
}

fn test_decoder_bounds_only_numeric_exponents_and_keeps_offsets() {
	src := '{"a":[1e-002147483639,0E+2147483639,"1e2147483639"],"id":1e000000002,"b":1e12345678,"c":-1E-0123456789}'
	spans, bounded := scan_json_object(src, JsonLimits{})!
	assert bounded == '{"a":[1e-0021474836  ,0E+21474836  ,"1e2147483639"],"id":1e000000002,"b":1e12345678,"c":-1E-012345678 }'
	assert src[spans['id'].start..spans['id'].end] == '1e000000002'
	assert src.contains('0E+2147483639')
}
