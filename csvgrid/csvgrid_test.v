module csvgrid

import x.json2

struct Rng {
mut:
	s u64
}

fn (mut r Rng) below(n int) int {
	r.s = r.s * 6364136223846793005 + 1442695040888963407
	return int((r.s >> 33) % u64(n))
}

fn enc(cp int) string {
	if cp < 0x80 {
		return [u8(cp)].bytestr()
	}
	if cp < 0x800 {
		return [u8(0xc0 | (cp >> 6)), u8(0x80 | (cp & 0x3f))].bytestr()
	}
	if cp < 0x10000 {
		return [u8(0xe0 | (cp >> 12)), u8(0x80 | ((cp >> 6) & 0x3f)), u8(0x80 | (cp & 0x3f))].bytestr()
	}
	return [u8(0xf0 | (cp >> 18)), u8(0x80 | ((cp >> 12) & 0x3f)), u8(0x80 | ((cp >> 6) & 0x3f)),
		u8(0x80 | (cp & 0x3f))].bytestr()
}

fn pg(s string, o Options) Grid {
	return parse(s, o) or { panic('unexpected parse failure') }
}

fn bad(s string, o Options) bool {
	_ := parse(s, o) or { return true }
	return false
}

fn tbl(g Grid) [][]string {
	mut out := [][]string{}
	for i in 0 .. g.row_count() {
		out << g.row(i) or { panic('row') }
	}
	return out
}

fn keep() Options {
	return Options{
		ragged: .keep_ragged
	}
}

fn bad_cell(g Grid, r int, c int) bool {
	_ := g.cell(r, c) or { return true }
	return false
}

fn test_constants_and_defaults() {
	assert max_rows_limit == 16384
	assert default_max_rows == 4096
	assert max_cols_limit == 256
	assert default_max_cols == 64
	assert max_cell_bytes_limit == 16384
	assert default_max_cell_bytes == 4096
	assert max_total_bytes_limit == 16777216
	assert default_max_total_bytes == 4194304
	o := Options{}
	assert o.delimiter == .comma
	assert o.ragged == .reject
	assert o.allow_multiline_cells
	assert o.max_rows == default_max_rows && o.max_cols == default_max_cols
	assert o.max_cell_bytes == default_max_cell_bytes
	assert o.max_total_bytes == default_max_total_bytes
	assert FormatOptions{}.line_ending == .lf
	assert int(RaggedPolicy.reject) == 0
}

fn test_new_validates_options() {
	g := new(Options{}) or { panic('new') }
	assert g.row_count() == 0 && g.col_count() == 0
	_ := new(Options{
		max_rows:        max_rows_limit
		max_cols:        max_cols_limit
		max_cell_bytes:  max_cell_bytes_limit
		max_total_bytes: max_total_bytes_limit
	}) or { panic('limits must pass') }
	_ := new(Options{
		max_rows:        1
		max_cols:        1
		max_cell_bytes:  1
		max_total_bytes: 1
	}) or { panic('minimums must pass') }
	ck1 := bad_opts(Options{ max_rows: 0 })
	assert ck1
	ck2 := bad_opts(Options{ max_rows: max_rows_limit + 1 })
	assert ck2
	ck3 := bad_opts(Options{ max_cols: 0 })
	assert ck3
	ck4 := bad_opts(Options{ max_cols: max_cols_limit + 1 })
	assert ck4
	ck5 := bad_opts(Options{ max_cell_bytes: 0 })
	assert ck5
	ck6 := bad_opts(Options{ max_cell_bytes: max_cell_bytes_limit + 1 })
	assert ck6
	ck7 := bad_opts(Options{ max_total_bytes: 0 })
	assert ck7
	ck8 := bad_opts(Options{ max_total_bytes: max_total_bytes_limit + 1 })
	assert ck8
	ck9 := bad_opts(Options{ max_rows: -1 })
	assert ck9
	nums := [42, -1, 4, 3]
	unsafe {
		ck10 := bad_opts(Options{ delimiter: Delimiter(nums[0]) })
		assert ck10
		ck11 := bad_opts(Options{ delimiter: Delimiter(nums[1]) })
		assert ck11
		ck12 := bad_opts(Options{ delimiter: Delimiter(nums[2]) })
		assert ck12
		ck13 := bad_opts(Options{ ragged: RaggedPolicy(nums[0]) })
		assert ck13
		ck14 := bad_opts(Options{ ragged: RaggedPolicy(nums[1]) })
		assert ck14
		ck15 := bad_opts(Options{ ragged: RaggedPolicy(nums[3]) })
		assert ck15
	}
	ck16 := bad('a\n', Options{ max_rows: 0 })
	assert ck16
}

fn bad_opts(o Options) bool {
	_ := new(o) or { return true }
	return false
}

fn test_parse_records_and_terminators() {
	ck17 := tbl(pg('', Options{})) == [][]string{}
	assert ck17
	ck18 := tbl(pg('a,b', Options{})) == [['a', 'b']]
	assert ck18
	ck19 := tbl(pg('a,b\n', Options{})) == [['a', 'b']]
	assert ck19
	ck20 := tbl(pg('a,b\r\n', Options{})) == [['a', 'b']]
	assert ck20
	ck21 := tbl(pg('a,b\r\nc,d\ne,f', Options{})) == [['a', 'b'], ['c', 'd'], ['e', 'f']]
	assert ck21
	ck22 := tbl(pg('\n', Options{})) == [['']]
	assert ck22
	ck23 := tbl(pg('a,\n', Options{})) == [['a', '']]
	assert ck23
	ck24 := tbl(pg('a,', Options{})) == [['a', '']]
	assert ck24
	ck25 := tbl(pg(',', Options{})) == [['', '']]
	assert ck25
	ck26 := tbl(pg('"a",b', Options{})) == [['a', 'b']]
	assert ck26
	ck27 := tbl(pg(' a , b ', Options{})) == [[' a ', ' b ']]
	assert ck27
	ck28 := tbl(pg('a,b\n\n', keep())) == [['a', 'b'], ['']]
	assert ck28
	ck29 := tbl(pg('a,b\n\n', Options{ ragged: .pad_empty })) == [['a', 'b'], ['', '']]
	assert ck29
	ck30 := bad('a,b\n\n', Options{})
	assert ck30
	ck31 := pg('', Options{}).col_count() == 0
	assert ck31
	ck32 := pg('a,b\nc,d\n', Options{}).row_len(1) == 2
	assert ck32
}

fn test_quoting() {
	ck33 := tbl(pg('"he said ""hi"""', Options{})) == [['he said "hi"']]
	assert ck33
	ck34 := tbl(pg('""""', Options{})) == [['"']]
	assert ck34
	ck35 := tbl(pg('""', Options{})) == [['']]
	assert ck35
	ck36 := tbl(pg('"a,b",c', Options{})) == [['a,b', 'c']]
	assert ck36
	ck37 := tbl(pg('"a\nb",c', Options{})) == [['a\nb', 'c']]
	assert ck37
	ck38 := tbl(pg('"a\r\nb",c\r\n', Options{})) == [['a\r\nb', 'c']]
	assert ck38
	ck39 := tbl(pg('"a\rb"', Options{})) == [['a\rb']]
	assert ck39
	ck40 := tbl(pg('"a""b",c', Options{})) == [['a"b', 'c']]
	assert ck40
	ck41 := tbl(pg('"",""', Options{})) == [['', '']]
	assert ck41
	ck42 := tbl(pg('"a"\n"b"\n', Options{})) == [['a'], ['b']]
	assert ck42
	ck43 := tbl(pg('"a"\r\n"b"', Options{})) == [['a'], ['b']]
	assert ck43
}

fn test_malformed_records() {
	ck44 := bad('"abc', Options{})
	assert ck44
	ck45 := bad('"abc""', Options{})
	assert ck45
	ck46 := bad('a,"b', Options{})
	assert ck46
	ck47 := bad('"', Options{})
	assert ck47
	ck48 := bad('ab"c', Options{})
	assert ck48
	ck49 := bad('a,b"c"', Options{})
	assert ck49
	ck50 := bad(' "a"', Options{})
	assert ck50
	ck51 := bad('"a"b', Options{})
	assert ck51
	ck52 := bad('"a" ', Options{})
	assert ck52
	ck53 := bad('"a""b"c', Options{})
	assert ck53
	ck54 := bad('a\rb', Options{})
	assert ck54
	ck55 := bad('a,b\r', Options{})
	assert ck55
	ck56 := bad('a\r\r\n', Options{})
	assert ck56
	ck57 := bad('"a"\rb', Options{})
	assert ck57
	ck58 := bad('"a"\r', Options{})
	assert ck58
}

fn test_all_delimiters() {
	for d in [Delimiter.comma, .tab, .semicolon, .pipe] {
		sep := [delim_byte(d)].bytestr()
		g := pg('a' + sep + 'b' + sep + 'c\n"x' + sep + 'y"' + sep + 'z' + sep + '\n', Options{ delimiter: d })
		ck59 := tbl(g) == [['a', 'b', 'c'], ['x' + sep + 'y', 'z', '']]
		assert ck59
	}
	ck60 := tbl(pg('a;b,c', Options{ delimiter: .semicolon })) == [['a', 'b,c']]
	assert ck60
	ck61 := tbl(pg('a|b;c', Options{ delimiter: .pipe })) == [['a', 'b;c']]
	assert ck61
	ck62 := tbl(pg('a\tb,c', Options{ delimiter: .tab })) == [['a', 'b,c']]
	assert ck62
	ck63 := tbl(pg('a,b\tc', Options{})) == [['a', 'b\tc']]
	assert ck63
}

fn test_ragged_policies() {
	ck64 := bad('a,b\nc\n', Options{})
	assert ck64
	ck65 := bad('a\nb,c\n', Options{})
	assert ck65
	ck66 := tbl(pg('a,b\nc,d\n', Options{})) == [['a', 'b'], ['c', 'd']]
	assert ck66
	ck67 := tbl(pg('a\nb,c,d\n', Options{ ragged: .pad_empty })) == [['a', '', ''], ['b', 'c',
		'd']]
	assert ck67
	ck68 := tbl(pg('a,b,c\nd\n', Options{ ragged: .pad_empty })) == [['a', 'b', 'c'], ['d', '',
		'']]
	assert ck68
	g := pg('a\nb,c,d\n\n', keep())
	ck69 := tbl(g) == [['a'], ['b', 'c', 'd'], ['']]
	assert ck69
	assert g.col_count() == 3 && g.row_len(0) == 1 && g.row_len(1) == 3
	ck70 := bad('a\nb,c,d\n', Options{ ragged: .pad_empty, max_cols: 2 })
	assert ck70
	ck71 := tbl(pg('a\nb,c\n', Options{ ragged: .pad_empty, max_cols: 2 })) == [
		['a', ''],
		['b', 'c'],
	]
	assert ck71
}

fn test_multiline_switch() {
	o := Options{
		allow_multiline_cells: false
	}
	ck72 := bad('"a\nb"', o)
	assert ck72
	ck73 := bad('"a\rb"', o)
	assert ck73
	ck74 := bad('"a\r\nb"', o)
	assert ck74
	ck75 := tbl(pg('"a,b"\r\nc\n', o)) == [['a,b'], ['c']]
	assert ck75
	ck76 := bad('a' + enc(0x2028), o)
	assert ck76
	ck77 := bad('a' + enc(0x2029), o)
	assert ck77
	ck78 := tbl(pg('a' + enc(0x2028), Options{})) == [['a' + enc(0x2028)]]
	assert ck78
	ck79 := tbl(pg('a' + enc(0x2029), Options{})) == [['a' + enc(0x2029)]]
	assert ck79
	mut g := new(o) or { panic('new') }
	ck80 := bad_set(mut g, 'a\nb')
	assert ck80
	ck81 := bad_set(mut g, 'a\rb')
	assert ck81
	ck82 := bad_set(mut g, 'a' + enc(0x2028))
	assert ck82
	mut h := new(Options{}) or { panic('new') }
	h.append_row(['a\nb', 'c\rd']) or { panic('multiline must pass') }
	ck83 := h.cell(0, 0)! == 'a\nb'
	assert ck83
}

fn bad_set(mut g Grid, v string) bool {
	if g.row_count() == 0 {
		g.append_row(['x']) or { panic('seed') }
	}
	g.set_cell(0, 0, v) or { return true }
	return false
}

fn test_utf8_validation() {
	good := ['', 'plain', 'caf\xc3\xa9', '\xc2\xa0', '\xc2\xa1', '\xdf\xbf', '\xe0\xa0\x80', '\xed\x9f\xbf',
		'\xee\x80\x80', '\xef\xbf\xbf', '\xf0\x90\x80\x80', '\xf4\x8f\xbf\xbf', '\t', ' ~']
	for s in good {
		assert text_ok(s, true, true)
		if s.len > 0 {
			ck84 := tbl(pg(s, Options{})) == [[s]]
			assert ck84
		}
	}
	rejects := ['\x80', '\xbf', '\xc0\x80', '\xc1\x81', '\xc2', 'id\xc2', '\xc3\xc3', '\xc3(',
		'\xe0\x80\x80', '\xe0\x9f\xbf', '\xe0\xa0', '\xe2\x82', '\xed\xa0\x80', '\xed\xbf\xbf',
		'\xf0\x80\x80\x80', '\xf0\x8f\xbf\xbf', '\xf0\x90\x80', '\xf4\x90\x80\x80', '\xf5\x80\x80\x80',
		'\xf8\x88\x80\x80\x80', '\xff', '\xfe', 'a\x80', '\xe2\x82\xe2\x82\xac']
	for s in rejects {
		assert !text_ok(s, true, true)
		ck85 := bad(s, Options{})
		assert ck85
		ck86 := bad('x,"' + s + '"\n', Options{ ragged: .keep_ragged })
		assert ck86
	}
	assert !text_ok('\xc2', true, true)
	assert !text_ok('ab\xe2\x82', true, true)
	assert !text_ok('\xf0\x90\x80', true, true)
}

fn test_control_characters() {
	for cp in [0, 1, 7, 8, 11, 12, 14, 27, 31, 0x7f, 0x80, 0x85, 0x9f] {
		s := 'a' + enc(cp) + 'b'
		ck87 := bad(s, Options{})
		assert ck87
		ck88 := bad('"' + s + '"', Options{})
		assert ck88
		assert !text_ok(s, true, true)
	}
	for cp in [9, 0x20, 0x7e, 0xa0, 0xa1, 0xad] {
		s := 'a' + enc(cp) + 'b'
		ck89 := tbl(pg(s, Options{})) == [[s]]
		assert ck89
	}
	ck90 := tbl(pg('a\tb', Options{})) == [['a\tb']]
	assert ck90
	assert !text_ok('\n', false, true)
	assert !text_ok('\r', false, true)
	assert text_ok('\n\r', true, false)
}

fn test_bidi_controls_and_neighbors() {
	blocked := [0x061c, 0x200e, 0x200f, 0x202a, 0x202b, 0x202c, 0x202d, 0x202e, 0x2066, 0x2067,
		0x2068, 0x2069]
	assert blocked.len == 12
	mut g := new(Options{}) or { panic('new') }
	g.append_row(['seed']) or { panic('seed') }
	for cp in blocked {
		s := 'a' + enc(cp) + 'b'
		ck91 := bad(s, Options{})
		assert ck91
		ck92 := bad('"' + s + '"', Options{})
		assert ck92
		ck93 := bad_set(mut g, s)
		assert ck93
		assert !text_ok(s, true, true)
		ck94 := g.cell(0, 0)! == 'seed'
		assert ck94
	}
	for cp in [0x061b, 0x061d, 0x200b, 0x200c, 0x200d, 0x2010, 0x2027, 0x202f, 0x2060, 0x2065,
		0x206a, 0x2070, 0xfeff, 0x1f600, 0x10ffff, 0x3001] {
		s := 'a' + enc(cp) + 'b'
		ck95 := tbl(pg(s, Options{})) == [[s]]
		assert ck95
		g.set_cell(0, 0, s) or { panic('neighbor must pass') }
		ck96 := g.cell(0, 0)! == s
		assert ck96
	}
}

fn test_byte_order_mark_is_kept_as_data() {
	bom := '\xef\xbb\xbf'
	plain := tbl(pg(bom + 'a,b', Options{}))
	assert plain == [[bom + 'a', 'b']]
	msg := perr(bom + '"a",b', Options{})
	assert msg == 'csvgrid: stray quote'
}

fn test_row_and_column_bounds_are_exact() {
	mut rows := ''
	for _ in 0 .. 5 {
		rows += 'a\n'
	}
	ck97 := pg(rows, Options{ max_rows: 5 }).row_count() == 5
	assert ck97
	ck98 := bad(rows, Options{ max_rows: 4 })
	assert ck98
	ck99 := bad(rows + 'a', Options{ max_rows: 5 })
	assert ck99
	ck100 := pg('a,b,c', Options{ max_cols: 3 }).col_count() == 3
	assert ck100
	ck101 := bad('a,b,c,d', Options{ max_cols: 3 })
	assert ck101
	ck102 := bad('a,b,c,', Options{ max_cols: 3 })
	assert ck102
	ck103 := pg('a,b,c\n', Options{ max_cols: 3 }).col_count() == 3
	assert ck103
	ck104 := pg('"abcd"', Options{ max_cell_bytes: 4 }).row_count() == 1
	assert ck104
	ck105 := pg('abcd', Options{ max_cell_bytes: 4 }).row_count() == 1
	assert ck105
	ck106 := bad('abcde', Options{ max_cell_bytes: 4 })
	assert ck106
	ck107 := bad('"abcde"', Options{ max_cell_bytes: 4 })
	assert ck107
	ck108 := bad('a,abcde', Options{ max_cell_bytes: 4 })
	assert ck108
	ck109 := pg('"ab""d"', Options{ max_cell_bytes: 4 }).row_count() == 1
	assert ck109
	ck110 := pg('abc,de\n', Options{ max_total_bytes: 7 }).row_count() == 1
	assert ck110
	ck111 := bad('abc,de\n', Options{ max_total_bytes: 6 })
	assert ck111
	big := 'x'.repeat(max_cell_bytes_limit)
	ck112 := pg(big, Options{ max_cell_bytes: max_cell_bytes_limit }).row_count() == 1
	assert ck112
	ck113 := bad(big + 'x', Options{ max_cell_bytes: max_cell_bytes_limit })
	assert ck113
}

fn test_mutator_limits_are_atomic() {
	mut g := new(Options{
		ragged:          .keep_ragged
		max_rows:        3
		max_cols:        3
		max_cell_bytes:  4
		max_total_bytes: 12
	}) or { panic('new') }
	g.append_row(['abcd', 'abcd', 'abcd']) or { panic('exact bytes must pass') }
	ck114 := bad_append(mut g, ['x'])
	assert ck114
	ck115 := tbl(g) == [['abcd', 'abcd', 'abcd']]
	assert ck115
	g.set_cell(0, 0, 'ab') or { panic('shrink') }
	g.set_cell(0, 0, 'abcd') or { panic('regrow to exact budget') }
	g.set_cell(0, 1, '') or { panic('empty') }
	g.append_row(['abcd', '']) or { panic('freed bytes reusable') }
	ck117 := bad_append(mut g, ['x'])
	assert ck117
	assert g.row_count() == 2
	g.remove_row(1) or { panic('remove') }
	// From 8 of 12 bytes on, each refused call breaks exactly one rule, so no other check can hide it.
	ck116 := bad_set_cell(mut g, 0, 0, 'abcde')
	assert ck116
	ck118 := bad_append(mut g, ['abcd', 'a'])
	assert ck118
	ck119 := bad_append(mut g, [])
	assert ck119
	g.set_cell(0, 0, '') or { panic('room for five bytes') }
	ck120 := bad_append(mut g, ['abcde'])
	assert ck120
	g.set_cell(0, 0, 'abcd') or { panic('back to 8 bytes') }
	ck121 := bad_append(mut g, ['', '', '', ''])
	assert ck121
	ck122 := bad_append(mut g, ['', '', 'bad\x01'])
	assert ck122
	g.append_row(['abcd', '', '']) or { panic('total 12 after removal must pass') }
	ck123 := bad_append(mut g, ['a'])
	assert ck123
	g.append_row(['']) or { panic('third row, zero bytes') }
	ck124 := bad_append(mut g, [''])
	assert ck124
	ck125 := tbl(g) == [['abcd', '', 'abcd'], ['abcd', '', ''], ['']]
	assert ck125
	ck126 := bad_set_cell(mut g, 0, 1, 'a')
	assert ck126
	ck127 := bad_set_cell(mut g, 0, 0, 'x\xc3')
	assert ck127
	ck128 := tbl(g) == [['abcd', '', 'abcd'], ['abcd', '', ''], ['']]
	assert ck128
}

fn bad_append(mut g Grid, cells []string) bool {
	g.append_row(cells) or { return true }
	return false
}

fn bad_set_cell(mut g Grid, r int, c int, v string) bool {
	g.set_cell(r, c, v) or { return true }
	return false
}

fn test_parse_total_accounting_feeds_mutators() {
	mut g := pg('ab,cd\n', Options{
		ragged:          .keep_ragged
		max_total_bytes: 8
	})
	g.append_row(['wxyz']) or { panic('4 bytes of headroom') }
	ck129 := bad_append(mut g, ['x'])
	assert ck129
	mut p := pg('ab,\n', Options{
		ragged:          .keep_ragged
		max_total_bytes: 4
	})
	ck130 := bad_set_cell(mut p, 0, 1, 'xyz')
	assert ck130
	p.set_cell(0, 1, 'xy') or { panic('exact budget') }
	ck131 := p.cell(0, 1)! == 'xy'
	assert ck131
}

fn test_accessors() {
	g := pg('a,b\nc,d\n', Options{})
	assert g.row_count() == 2 && g.col_count() == 2
	assert g.row_len(0) == 2 && g.row_len(2) == -1 && g.row_len(-1) == -1
	ck132 := g.cell(0, 1)! == 'b' && g.cell(1, 0)! == 'c'
	assert ck132
	ck133 := bad_cell(g, 2, 0) && bad_cell(g, -1, 0) && bad_cell(g, 0, 2) && bad_cell(g, 0, -1)
	assert ck133
	ck134 := g.row(1)! == ['c', 'd']
	assert ck134
	mut r := g.row(0)!
	r[0] = 'changed'
	ck135 := g.cell(0, 0)! == 'a'
	assert ck135
	mut failed := false
	_ := g.row(-1) or {
		failed = true
		[]string{}
	}
	assert failed
	failed = false
	_ := g.row(2) or {
		failed = true
		[]string{}
	}
	assert failed
	assert g.row_len(1) == 2
}

fn test_set_append_remove_basics() {
	mut g := new(Options{ ragged: .pad_empty }) or { panic('new') }
	g.append_row(['a']) or { panic('first') }
	g.append_row(['b', 'c', 'd']) or { panic('wider') }
	ck136 := tbl(g) == [['a', '', ''], ['b', 'c', 'd']]
	assert ck136
	g.append_row(['e']) or { panic('shorter') }
	ck137 := tbl(g) == [['a', '', ''], ['b', 'c', 'd'], ['e', '', '']]
	assert ck137
	g.set_cell(2, 2, 'z') or { panic('set') }
	ck138 := g.cell(2, 2)! == 'z'
	assert ck138
	ck139 := bad_set_cell(mut g, 3, 0, 'x') && bad_set_cell(mut g, 0, 3, 'x')
	assert ck139
	ck140 := bad_set_cell(mut g, -1, 0, 'x') && bad_set_cell(mut g, 0, -1, 'x')
	assert ck140
	g.remove_row(0) or { panic('remove') }
	ck141 := tbl(g) == [['b', 'c', 'd'], ['e', '', 'z']]
	assert ck141
	ck142 := bad_remove(mut g, 2) && bad_remove(mut g, -1)
	assert ck142
	g.remove_row(1) or { panic('remove') }
	g.remove_row(0) or { panic('remove') }
	assert g.row_count() == 0 && g.col_count() == 0
	mut s := new(Options{}) or { panic('new') }
	s.append_row(['a', 'b']) or { panic('first') }
	ck143 := bad_append(mut s, ['c'])
	assert ck143
	ck144 := bad_append(mut s, ['c', 'd', 'e'])
	assert ck144
	s.append_row(['c', 'd']) or { panic('same width') }
	mut k := new(Options{ ragged: .keep_ragged }) or { panic('new') }
	k.append_row(['a', 'b']) or { panic('first') }
	k.append_row(['c']) or { panic('ragged') }
	ck145 := tbl(k) == [['a', 'b'], ['c']]
	assert ck145
	src := ['m', 'n']
	k.append_row(src) or { panic('append') }
	assert k.row_len(2) == 2
}

fn bad_remove(mut g Grid, r int) bool {
	g.remove_row(r) or { return true }
	return false
}

fn test_copy_on_write_isolation() {
	a := pg('a,b\nc,d\ne,f\n', Options{ max_total_bytes: 64 })
	mut b := a
	b.set_cell(0, 0, 'X') or { panic('set') }
	ck146 := a.cell(0, 0)! == 'a' && b.cell(0, 0)! == 'X'
	assert ck146
	mut c := a
	c.append_row(['g', 'h']) or { panic('append') }
	assert a.row_count() == 3 && c.row_count() == 4
	mut d := a
	d.remove_row(0) or { panic('remove') }
	ck147 := tbl(a) == [['a', 'b'], ['c', 'd'], ['e', 'f']]
	assert ck147
	ck148 := tbl(d) == [['c', 'd'], ['e', 'f']]
	assert ck148
	mut e := a
	e.append_row(['1', '2']) or { panic('append') }
	mut f := a
	f.append_row(['3', '4']) or { panic('append') }
	ck149 := e.cell(3, 0)! == '1' && f.cell(3, 0)! == '3' && a.row_count() == 3
	assert ck149
	mut h := d
	h.remove_row(1) or { panic('remove') }
	h.set_cell(0, 1, 'Q') or { panic('set') }
	ck150 := tbl(d) == [['c', 'd'], ['e', 'f']]
	assert ck150
	ck151 := tbl(h) == [['c', 'Q']]
	assert ck151
	mut p := a
	p.set_cell(1, 1, 'ZZ') or { panic('set') }
	mut q := a
	q.append_row(['y', 'y']) or { panic('append') }
	ck152 := a.cell(1, 1)! == 'd'
	assert ck152
	mut cells := ['k', 'l']
	mut z := a
	z.append_row(cells) or { panic('append') }
	cells[0] = 'changed'
	ck153 := z.cell(3, 0)! == 'k'
	assert ck153
	mut n := new(Options{}) or { panic('new') }
	n.append_row(['a']) or { panic('append') }
	mut m := n
	m.append_row(['b']) or { panic('append') }
	n.append_row(['c']) or { panic('append') }
	ck154 := m.cell(1, 0)! == 'b' && n.cell(1, 0)! == 'c'
	assert ck154
	mut z1 := a
	z1.remove_row(2) or { panic('remove') }
	assert a.row_count() == 3 && z1.row_count() == 2
	mut z2 := a
	z2.remove_row(0) or { panic('remove') }
	z2.remove_row(0) or { panic('remove') }
	z2.remove_row(0) or { panic('remove') }
	assert a.row_count() == 3 && z2.row_count() == 0
	z2.append_row(['n', 'm']) or { panic('freed budget') }
	// A copy starts on the same row storage, so an edit on either side has to replace it first.
	mut left := pg('a,b\nc,d\n', Options{})
	mut right := left
	assert right.rows.data == left.rows.data
	right.set_cell(0, 0, 'R') or { panic('set') }
	assert right.rows.data != left.rows.data
	ck189 := tbl(left) == [['a', 'b'], ['c', 'd']]
	assert ck189
	mut other := left
	left.set_cell(1, 1, 'L') or { panic('set') }
	left.remove_row(0) or { panic('remove') }
	left.append_row(['e', 'f']) or { panic('append') }
	ck190 := tbl(left) == [['c', 'L'], ['e', 'f']]
	assert ck190
	ck191 := tbl(other) == [['a', 'b'], ['c', 'd']] && tbl(right) == [['R', 'b'], ['c', 'd']]
	assert ck191
}

fn test_format_basics() {
	g := pg('a,b\n"c,d","e""f"\n"g\nh",\n', Options{})
	ck155 := g.format(FormatOptions{})! == 'a,b\n"c,d","e""f"\n"g\nh",\n'
	assert ck155
	ck156 := g.format(FormatOptions{ line_ending: .crlf })! == 'a,b\r\n"c,d","e""f"\r\n"g\nh",\r\n'
	assert ck156
	ck157 := g.format(FormatOptions{ quote_all: true })! == '"a","b"\n"c,d","e""f"\n"g\nh",""\n'
	assert ck157
	ck158 := g.format(FormatOptions{ delimiter: .tab })! == 'a\tb\nc,d\te"f\n"g\nh"\t\n'.replace('e"f', '"e""f"')
	assert ck158
	ck159 := g.format(FormatOptions{ delimiter: .semicolon })! == 'a;b\nc,d;"e""f"\n"g\nh";\n'
	assert ck159
	ck160 := g.format(FormatOptions{ delimiter: .pipe })! == 'a|b\nc,d|"e""f"\n"g\nh"|\n'
	assert ck160
	e := new(Options{}) or { panic('new') }
	ck161 := e.format(FormatOptions{})! == ''
	assert ck161
	mut one := new(Options{}) or { panic('new') }
	one.append_row(['']) or { panic('append') }
	ck162 := one.format(FormatOptions{})! == '\n'
	assert ck162
	mut cr_cell := new(Options{}) or { panic('new') }
	cr_cell.append_row(['a\rb', ' p ', '\tq']) or { panic('append') }
	ck163 := cr_cell.format(FormatOptions{})! == '"a\rb", p ,\tq\n'
	assert ck163
	ck164 := cr_cell.format(FormatOptions{ delimiter: .tab })! == '"a\rb"\t p \t"\tq"\n'
	assert ck164
}

fn test_format_rejects_unnamed_enums() {
	g := pg('a\n', Options{})
	nums := [42, -1, 4, 2]
	unsafe {
		ck165 := bad_format(g, FormatOptions{ delimiter: Delimiter(nums[0]) })
		assert ck165
		ck166 := bad_format(g, FormatOptions{ delimiter: Delimiter(nums[1]) })
		assert ck166
		ck167 := bad_format(g, FormatOptions{ delimiter: Delimiter(nums[2]) })
		assert ck167
		ck168 := bad_format(g, FormatOptions{ line_ending: LineEnding(nums[0]) })
		assert ck168
		ck169 := bad_format(g, FormatOptions{ line_ending: LineEnding(nums[1]) })
		assert ck169
		ck170 := bad_format(g, FormatOptions{ line_ending: LineEnding(nums[3]) })
		assert ck170
	}
}

fn bad_format(g Grid, f FormatOptions) bool {
	_ := g.format(f) or { return true }
	return false
}

fn test_neutralize_formulas() {
	mut g := new(Options{ ragged: .keep_ragged }) or { panic('new') }
	g.append_row(['=1+1', '+2', '-3', '@sum', '\tx', '\rx', 'ok', '', 'a=b', ' =x', "'q"]) or {
		panic('append')
	}
	f := g.format(FormatOptions{ neutralize_formulas: true })!
	assert f == '\'=1+1,\'+2,\'-3,\'@sum,\'\tx,"\'\rx",ok,,a=b, =x,\'q\n'
	ck171 := g.format(FormatOptions{})! == '=1+1,+2,-3,@sum,\tx,"\rx",ok,,a=b, =x,\'q\n'
	assert ck171
	ck172 := g.cell(0, 0)! == '=1+1' && g.cell(0, 5)! == '\rx'
	assert ck172
	back := pg(f, keep())
	ck173 := back.cell(0, 0)! == "'=1+1" && back.cell(0, 6)! == 'ok' && back.cell(0, 7)! == ''
	assert ck173
	mut h := new(Options{}) or { panic('new') }
	h.append_row(['=a,b', '=']) or { panic('append') }
	ck174 := h.format(FormatOptions{ neutralize_formulas: true })! == '"\'=a,b",\'=\n'
	assert ck174
	ck175 := h.format(FormatOptions{ neutralize_formulas: true, quote_all: true })! == '"\'=a,b","\'="\n'
	assert ck175
	mut t := new(Options{ delimiter: .tab }) or { panic('new') }
	t.append_row(['\t1', '=2']) or { panic('append') }
	ck176 := t.format(FormatOptions{ delimiter: .tab, neutralize_formulas: true })! == '"\'\t1"\t\'=2\n'
	assert ck176
}

fn test_round_trip_random_grids() {
	mut r := Rng{
		s: 20240607
	}
	pieces := ['a', 'b', '', ' ', '"', ',', '\t', ';', '|', '\n', '\r', '\r\n', 'e\xcc\x81', '\xf0\x9f\x98\x80',
		'=', '-', 'x y', '""', '\xc2\xa0', '\xe2\x80\x8b']
	delims := [Delimiter.comma, .tab, .semicolon, .pipe]
	pols := [RaggedPolicy.reject, .pad_empty, .keep_ragged]
	ends := [LineEnding.lf, .crlf]
	for n in 0 .. 2000 {
		d := delims[n % 4]
		pol := pols[r.below(3)]
		nrows := r.below(6)
		width := 1 + r.below(5)
		mut g := new(Options{ delimiter: d, ragged: pol }) or { panic('new') }
		for _ in 0 .. nrows {
			w := if pol == .keep_ragged {
				1 + r.below(5)
			} else if pol == .pad_empty {
				1 + r.below(width)
			} else {
				width
			}
			mut cells := []string{}
			for _ in 0 .. w {
				cl := r.below(4)
				mut s := ''
				for _ in 0 .. cl {
					s += pieces[r.below(pieces.len)]
				}
				cells << s
			}
			g.append_row(cells) or { panic('append') }
		}
		fo := FormatOptions{
			delimiter:   d
			line_ending: ends[r.below(2)]
			quote_all:   r.below(4) == 0
		}
		text := g.format(fo)!
		back := parse(text, Options{ delimiter: d, ragged: pol })!
		ck177 := tbl(back) == tbl(g)
		assert ck177
		ck178 := back.format(fo)! == text
		assert ck178
		assert back.row_count() == g.row_count() && back.col_count() == g.col_count()
	}
}

fn test_zero_value_fails_closed() {
	mut z := Grid{}
	assert z.row_count() == 0 && z.col_count() == 0 && z.row_len(0) == -1
	ck179 := bad_cell(z, 0, 0)
	assert ck179
	ck180 := bad_format(z, FormatOptions{})
	assert ck180
	ck181 := bad_append(mut z, ['a'])
	assert ck181
	ck182 := bad_set_cell(mut z, 0, 0, 'a')
	assert ck182
	ck183 := bad_remove(mut z, 0)
	assert ck183
	mut failed := false
	_ := z.row(0) or {
		failed = true
		[]string{}
	}
	assert failed
	assert z.row_count() == 0 && !z.initialized
}

fn test_forged_json_fails_closed() {
	mut decoded := 0
	for src in ['{"initialized":true}', '{"initialized":true,"rows":[["a"]],"total_bytes":1}',
		'{}', '[1,2]'] {
		mut g := json2.decode[Grid](src) or { continue }
		decoded++
		assert !g.initialized
		assert g.row_count() == 0
		ck184 := bad_cell(g, 0, 0)
		assert ck184
		ck185 := bad_format(g, FormatOptions{})
		assert ck185
		ck186 := bad_append(mut g, ['a'])
		assert ck186
		ck187 := bad_set_cell(mut g, 0, 0, 'a')
		assert ck187
		ck188 := bad_remove(mut g, 0)
		assert ck188
	}
	// The three objects must decode, or the checks in the loop never ran on forged fields.
	assert decoded >= 3
	enc_text := json2.encode(Grid{})
	assert !enc_text.contains('initialized')
}

fn perr(s string, o Options) string {
	_ := parse(s, o) or { return err.msg() }
	return ''
}

fn test_errors_never_echo_input() {
	secret := 'TOPSECRETVALUE'
	mut msgs := []string{}
	msgs << perr('"' + secret, Options{})
	msgs << perr('a"' + secret, Options{})
	msgs << perr('"a"' + secret, Options{})
	msgs << perr(secret + '\x01', Options{})
	msgs << perr(secret + '\n' + secret + ',x', Options{})
	msgs << perr(secret, Options{ max_cell_bytes: 3 })
	msgs << perr(secret, Options{ max_total_bytes: 3 })
	mut g := new(Options{}) or { panic('new') }
	g.append_row(['x']) or { panic('append') }
	g.set_cell(0, 0, secret + '\xc3') or { msgs << err.msg() }
	g.append_row([secret, 'y']) or { msgs << err.msg() }
	g.append_row([secret + '\x7f']) or { msgs << err.msg() }
	for m in msgs {
		assert m.starts_with('csvgrid: ')
		assert !m.contains(secret)
	}
	assert msgs.len == 10
}
