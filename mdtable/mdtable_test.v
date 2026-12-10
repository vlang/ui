module mdtable

import x.json2

const e_init = 'mdtable: table not initialized'
const e_opts = 'mdtable: invalid options'
const e_big = 'mdtable: input too large'
const e_text = 'mdtable: invalid text'
const e_head = 'mdtable: missing header'
const e_delim = 'mdtable: invalid delimiter row'
const e_cols = 'mdtable: invalid column count'
const e_acount = 'mdtable: align count mismatch'
const e_align = 'mdtable: invalid alignment'
const e_cell_big = 'mdtable: cell too large'
const e_cell = 'mdtable: invalid cell text'
const e_width = 'mdtable: invalid row width'
const e_rows = 'mdtable: too many rows'
const e_after = 'mdtable: text after table'
const e_index = 'mdtable: index out of range'
const e_fmt = 'mdtable: formatted table too large'
const all_ok = 'ok'
const base_src = '| a | b |\n| --- | :-: |\n| 1 | 2 |\n'

// ---------- helpers: every fallible call is made outside of asserts ----------

fn perr(src string, opts Options) string {
	parse(src, opts) or { return err.msg() }
	return all_ok
}

fn nerr(headers []string, aligns []Align, opts Options) string {
	new(headers, aligns, opts) or { return err.msg() }
	return all_ok
}

fn try_append(mut t Table, cells []string) string {
	t.append_row(cells) or { return err.msg() }
	return all_ok
}

fn try_set(mut t Table, row int, col int, value string) string {
	t.set_cell(row, col, value) or { return err.msg() }
	return all_ok
}

fn try_align(mut t Table, col int, a Align) string {
	t.set_align(col, a) or { return err.msg() }
	return all_ok
}

fn try_remove(mut t Table, row int) string {
	t.remove_row(row) or { return err.msg() }
	return all_ok
}

fn expect(got string, exp string) {
	assert got == exp
}

fn expect_at(got string, exp string, label string) {
	assert got == exp, label
}

fn good(src string) Table {
	return parse(src, Options{}) or { panic('fixture failed to parse') }
}

fn mk(headers []string, aligns []Align) Table {
	return new(headers, aligns, Options{}) or { panic('fixture failed to build') }
}

fn flat(t Table) string {
	return '${t.headers()}|${t.aligns()}|${t.rows}|${t.max_rows}|${t.max_cols}'
}

fn src_with(header_cell string) string {
	return '| ${header_cell} | b |\n| --- | --- |\n| 1 | 2 |\n'
}

fn forged(raw int) Align {
	return unsafe { Align(raw) }
}

fn assert_closed(t Table) {
	assert t.row_count() == 0
	assert t.col_count() == 0
	assert t.headers().len == 0
	assert t.aligns().len == 0
	mut m := t
	f := t.format() or { err.msg() }
	r := t.row(0) or { [err.msg()] }
	c := t.cell(0, 0) or { err.msg() }
	a := try_append(mut m, ['x'])
	s := try_set(mut m, 0, 0, 'x')
	g := try_align(mut m, 0, Align.left)
	d := try_remove(mut m, 0)
	assert f == e_init
	assert r == [e_init]
	assert c == e_init
	assert a == e_init
	assert s == e_init
	assert g == e_init
	assert d == e_init
	assert m.row_count() == 0
	assert m.col_count() == 0
}

// ---------- zero value and decoded values ----------

fn test_constants_and_defaults() {
	assert max_input_bytes == 65_536
	assert max_rows_limit == 1_024
	assert max_cols_limit == 64
	assert max_cell_bytes == 512
	o := Options{}
	assert o.max_rows == 1_024
	assert o.max_cols == 64
	assert o.pad_ragged == true
	assert int(Align.none_align) == 0
	zeros := []Align{len: 1}
	assert zeros[0] == Align.none_align
}

fn test_zero_value_fails_closed() {
	assert_closed(Table{})
}

fn test_forged_json_fails_closed() {
	inputs := [
		'{"initialized":true}',
		'{}',
		'{"headers":["a"],"aligns":[0],"rows":[["x"]]}',
		'{"initialized":true,"headers":["a"],"aligns":[0],"rows":[["x"]],"max_rows":5,"max_cols":5}',
		'{"max_rows":1024,"max_cols":64,"initialized":true}',
		'{"rows":[["a","b"]],"initialized":true}',
		'{"Table":{"initialized":true}}',
		'{"unknown":[1,2,3],"initialized":true}',
	]
	mut decoded := 0
	for s in inputs {
		t := json2.decode[Table](s) or { continue }
		decoded++
		assert_closed(t)
	}
	assert decoded == 8
}

fn test_forged_json_array_fails_closed() {
	// Never truncated text such as '[1,2': that hangs some V builds.
	t := json2.decode[Table]('[1,2]') or { Table{} }
	assert_closed(t)
}

// ---------- parse: grammar ----------

fn test_parse_basic_and_variants() {
	t := good(base_src)
	assert t.headers() == ['a', 'b']
	assert t.aligns() == [Align.none_align, Align.center]
	assert t.rows == [['1', '2']]
	want := flat(t)
	variants := [
		'a | b\n--- | :-:\n1 | 2',
		'| a | b\n| --- | :-:\n| 1 | 2',
		'a | b |\n--- | :-: |\n1 | 2 |',
		'|a|b|\n|-|:-:|\n|1|2|',
		'| a | b |\r\n| --- | :-: |\r\n| 1 | 2 |\r\n',
		'\n  \n| a | b |\n| --- | :-: |\n| 1 | 2 |\n \t \n\n',
		'\t| a\t|\tb |\t\n\t| --- |\t:-: |\n  | 1 | 2 |  \n',
		'| a | b |\n| --- | :-: |\n| 1 | 2 | \n',
	]
	for v in variants {
		u := good(v)
		assert flat(u) == want
	}
}

fn test_parse_delimiter_alignments() {
	cases := ['-', ':-', '-:', ':-:', '---', ':---', '---:', ':-----:', ' \t:--- ']
	want := [Align.none_align, Align.left, Align.right, Align.center, Align.none_align, Align.left,
		Align.right, Align.center, Align.left]
	for i, c in cases {
		t := good('| h |\n| ${c} |\n')
		assert t.aligns() == [want[i]]
		assert t.row_count() == 0
	}
}

fn test_parse_escapes_exact() {
	t := good('| a\\|b | c\\\\|d | \\|\n| --- | --- | --- |\n| \\| | x\\ | tab\there |\n| \\|\\| | é日😀 | \u00a0n\u00a0 |\n')
	assert t.headers() == ['a|b', 'c\\|d', '|']
	assert t.rows == [['|', 'x\\', 'tab\there'], ['||', 'é日😀', '\u00a0n\u00a0']]
	// A trailing escaped pipe is content, not an outer pipe.
	u := good('a\\|\n---\n')
	assert u.headers() == ['a|']
	assert u.col_count() == 1
	// An empty body cell between pipes and an empty last cell are kept.
	w := good('| a | b |\n|---|---|\n||x|\n|x||\n')
	assert w.rows == [['', 'x'], ['x', '']]
}

fn test_parse_blank_lines_and_trailing_text() {
	ok1 := perr(base_src + '\n\n', Options{})
	ok2 := perr(base_src + '   \n\t\n', Options{})
	e1 := perr(base_src + '\ntext', Options{})
	e2 := perr(base_src + '\n\n| 3 | 4 |\n', Options{})
	assert ok1 == all_ok
	assert ok2 == all_ok
	assert e1 == e_after
	assert e2 == e_after
	// Without a blank line a non-pipe line is one more body row (GFM).
	t := good('| a |\n| - |\ntext\n')
	assert t.rows == [['text']]
}

fn test_parse_header_errors() {
	for s in ['', '\n\n', '   \n\t\n', 'a\n---\n', 'no pipes\n| --- |\n'] {
		e := perr(s, Options{})
		assert e == e_head
	}
	// Zero columns: header and delimiter are both a lone pipe.
	e0 := perr('|\n|\n', Options{})
	assert e0 == e_cols
}

fn test_parse_delimiter_errors() {
	bad := ['| --- |', '| --- | --- | --- |', '| --- | -x- |', '| --- | : |', '| --- | :: |',
		'| --- | |', '| --- | - - |', '| --- | ---:: |', '| --- | ::--- |', '| --- | --:- |',
		'| --- | ==== |', '| --- | ---+ |', '', '| 1 | 2 |']
	for i, b in bad {
		e := perr('| a | b |\n${b}\n| 1 | 2 |\n', Options{})
		assert e == e_delim, 'case ${i}'
	}
	e1 := perr('| a | b |', Options{})
	e2 := perr('| a | b |\n', Options{})
	e3 := perr('| a | b |\n\n| --- | --- |\n', Options{})
	assert e1 == e_delim
	assert e2 == e_delim
	assert e3 == e_delim
}

fn test_parse_ragged_rows() {
	head := '| a | b | c |\n| --- | --- | --- |\n'
	t := good(head + '| 1 |\n| 1 | 2 | 3 |\nx\n| | |\n')
	assert t.rows == [['1', '', ''], ['1', '2', '3'], ['x', '', ''], ['', '', '']]
	strict := Options{
		pad_ragged: false
	}
	short := perr(head + '| 1 | 2 |\n', strict)
	exact := perr(head + '| 1 | 2 | 3 |\n', strict)
	extra_pad := perr(head + '| 1 | 2 | 3 | 4 |\n', Options{})
	extra_strict := perr(head + '| 1 | 2 | 3 | 4 |\n', strict)
	extra_empty := perr(head + '| 1 | 2 | 3 | |\n', Options{})
	assert short == e_width
	assert exact == all_ok
	assert extra_pad == e_width
	assert extra_strict == e_width
	assert extra_empty == e_width
	nopipe := perr('| a |\n| - |\ntext\n', strict)
	assert nopipe == all_ok
}

fn test_parse_row_and_column_limits() {
	head := '| a |\n| - |\n'
	rows_ok := perr(head + '| x |\n'.repeat(1024), Options{})
	rows_over := perr(head + '| x |\n'.repeat(1025), Options{})
	assert rows_ok == all_ok
	assert rows_over == e_rows
	small := Options{
		max_rows: 2
	}
	two := perr(head + '| x |\n| y |\n', small)
	three := perr(head + '| x |\n| y |\n| z |\n', small)
	assert two == all_ok
	assert three == e_rows
	one := Options{
		max_rows: 1
	}
	expect(perr(head, one), all_ok)
	cols64 := '|' + ' h |'.repeat(64) + '\n|' + ' - |'.repeat(64) + '\n'
	cols65 := '|' + ' h |'.repeat(65) + '\n|' + ' - |'.repeat(65) + '\n'
	c64 := perr(cols64, Options{})
	c65 := perr(cols65, Options{})
	assert c64 == all_ok
	assert c65 == e_cols
	three_cols := '| a | b | c |\n| - | - | - |\n'
	narrow := Options{
		max_cols: 2
	}
	three_ok := Options{
		max_cols: 3
	}
	n1 := perr(three_cols, narrow)
	n2 := perr(three_cols, three_ok)
	assert n1 == e_cols
	assert n2 == all_ok
}

fn test_parse_input_size_boundary() {
	head := '| h |\n| - |\n'
	exact := head + '\n'.repeat(max_input_bytes - head.len)
	over := exact + '\n'
	assert exact.len == max_input_bytes
	e1 := perr(exact, Options{})
	e2 := perr(over, Options{})
	assert e1 == all_ok
	assert e2 == e_big
}

// ---------- options ----------

fn test_options_validation_isolated() {
	one := '| a |\n| - |\n| 1 |\n'
	for v in [1, 2, 1023, 1024] {
		o := Options{
			max_rows: v
		}
		expect_at(perr(one, o), all_ok, 'rows ${v}')
		expect_at(nerr(['a'], [Align.none_align], o), all_ok, 'new rows ${v}')
	}
	for v in [1, 2, 63, 64] {
		o := Options{
			max_cols: v
		}
		expect_at(perr(one, o), all_ok, 'cols ${v}')
		expect_at(nerr(['a'], [Align.none_align], o), all_ok, 'new cols ${v}')
	}
	for v in [0, -1, 1025, 2048, min_int, max_int] {
		o := Options{
			max_rows: v
		}
		expect_at(perr(one, o), e_opts, 'rows ${v}')
		expect_at(nerr(['a'], [Align.none_align], o), e_opts, 'new rows ${v}')
	}
	for v in [0, -1, 65, 128, min_int, max_int] {
		o := Options{
			max_cols: v
		}
		expect_at(perr(one, o), e_opts, 'cols ${v}')
		expect_at(nerr(['a'], [Align.none_align], o), e_opts, 'new cols ${v}')
	}
	// Options are checked before the input, so a bad input cannot hide them.
	bad_rows := Options{
		max_rows: 0
	}
	expect(perr('', bad_rows), e_opts)
}

// ---------- text hygiene ----------

fn test_text_banned_code_points() {
	mut points := [0, 1, 8, 0x0B, 0x0C, 0x0E, 0x1F, 0x7F, 0x80, 0x85, 0x9F, 0x2028, 0x2029, 0x061C,
		0x200E, 0x200F]
	for p in 0x202A .. 0x202F {
		points << p
	}
	for p in 0x2066 .. 0x206A {
		points << p
	}
	assert points.len == 16 + 5 + 4
	for p in points {
		s := rune(p).str()
		e := perr(src_with('x${s}y'), Options{})
		assert e == e_text, 'parse U+${p:04X}'
		n := nerr(['x${s}y'], [Align.none_align], Options{})
		assert n == e_cell, 'new U+${p:04X}'
	}
}

fn test_text_allowed_code_points() {
	for p in [0x20, 0x7E, 0xA0, 0xAD, 0x61B, 0x61D, 0x7FF, 0x800, 0x200B, 0x200D, 0x2027, 0x202F,
		0x2065, 0x206A, 0xD7FF, 0xE000, 0xFFFD, 0xFFFF, 0x10000, 0x10FFFF] {
		s := 'x' + rune(p).str() + 'y'
		e := perr(src_with(s), Options{})
		n := nerr([s], [Align.none_align], Options{})
		assert e == all_ok, 'parse U+${p:04X}'
		assert n == all_ok, 'new U+${p:04X}'
	}
	t := good('| a\tb | b |\n| --- | --- |\n')
	assert t.headers() == ['a\tb', 'b']
}

fn test_text_invalid_utf8() {
	seqs := [[u8(0x80)], [u8(0xBF)], [u8(0xC0), 0x80], [u8(0xC1), 0xBF], [u8(0xC1), 0x81], [u8(0xC2)],
		[u8(0xC2), 0xC0], [u8(0xE2), 0x82, 0xC0], [u8(0xC2), 0x20], [u8(0xE0), 0x80, 0x80],
		[u8(0xE0), 0x9F, 0xBF], [u8(0xE2), 0x82], [u8(0xE2), 0x82, 0x20], [u8(0xED), 0xA0, 0x80],
		[u8(0xED), 0xBF, 0xBF], [u8(0xF0), 0x80, 0x80, 0x80], [u8(0xF0), 0x8F, 0xBF, 0xBF],
		[u8(0xF0), 0x9F, 0x98], [u8(0xF4), 0x90, 0x80, 0x80], [u8(0xF5), 0x80, 0x80, 0x80], [u8(0xF8),
			0x88, 0x80, 0x80, 0x80], [u8(0xFE)], [u8(0xFF)]]
	for i, q in seqs {
		s := q.bytestr()
		e := perr(src_with('x${s}y'), Options{})
		assert e == e_text, 'mid ${i}'
		// The same bytes at the very end of the input must not read past it.
		tail := perr(base_src + s, Options{})
		assert tail == e_text, 'tail ${i}'
		n := nerr(['x${s}y'], [Align.none_align], Options{})
		assert n == e_cell, 'new ${i}'
	}
}

fn test_text_carriage_returns() {
	mid := perr('| a | b |\r| --- | --- |\n', Options{})
	end := perr(base_src + '\r', Options{})
	dbl := perr('| a | b |\r\r\n| --- | --- |\n', Options{})
	inside := perr('| a\rb | b |\n| --- | --- |\n', Options{})
	ok := perr(base_src.replace('\n', '\r\n'), Options{})
	assert mid == e_text
	assert end == e_text
	assert dbl == e_text
	assert inside == e_text
	assert ok == all_ok
}

// ---------- cell validation at every entry point ----------

fn test_cell_size_boundary() {
	max_cell := 'x'.repeat(512)
	over := 'x'.repeat(513)
	wide := 'é'.repeat(256)
	wide_over := wide + 'a'
	for c in [max_cell, wide] {
		expect(perr(src_with(c), Options{}), all_ok)
		expect(nerr([c], [Align.none_align], Options{}), all_ok)
		mut t := mk(['h'], [Align.none_align])
		expect(try_append(mut t, [c]), all_ok)
		expect(try_set(mut t, 0, 0, c), all_ok)
	}
	for c in [over, wide_over] {
		body := perr('| a |\n| - |\n| ${c} |\n', Options{})
		expect(perr(src_with(c), Options{}), e_cell_big)
		assert body == e_cell_big
		expect(nerr([c], [Align.none_align], Options{}), e_cell_big)
		mut t := mk(['h'], [Align.none_align])
		expect(try_append(mut t, [c]), e_cell_big)
		assert t.row_count() == 0
		t.append_row(['ok']) or { panic('append') }
		expect(try_set(mut t, 0, 0, c), e_cell_big)
		kept := t.cell(0, 0) or { '' }
		assert kept == 'ok'
	}
}

fn test_cell_text_rules_for_stored_cells() {
	for c in [' x', 'x ', '\tx', 'x\t', ' ', '\t', 'a\nb', 'a\rb', '\n', 'a\r\nb'] {
		mut t := mk(['h'], [Align.none_align])
		t.append_row(['ok']) or { panic('append') }
		expect(nerr([c], [Align.none_align], Options{}), e_cell)
		expect(try_append(mut t, [c]), e_cell)
		expect(try_set(mut t, 0, 0, c), e_cell)
		assert t.row_count() == 1
		kept := t.cell(0, 0) or { '' }
		assert kept == 'ok'
	}
	for c in ['', 'a b', 'a\tb', '\u00a0', 'a|b', 'a\\', '\\|', ':---:'] {
		mut t := mk(['h'], [Align.none_align])
		expect(try_append(mut t, [c]), all_ok)
		expect(try_set(mut t, 0, 0, c), all_ok)
	}
}

// ---------- new ----------

fn test_new_validation_isolated() {
	two := [Align.none_align, Align.left]
	expect(nerr(['a', 'b'], two, Options{}), all_ok)
	expect(nerr([]string{}, []Align{}, Options{}), e_cols)
	too_many := []string{len: 3, init: 'h'}
	three_aligns := []Align{len: 3}
	expect(nerr(too_many, three_aligns, Options{ max_cols: 2 }), e_cols)
	expect(nerr(too_many, three_aligns, Options{ max_cols: 3 }), all_ok)
	expect(nerr(['a', 'b'], [Align.left], Options{}), e_acount)
	expect(nerr(['a'], two, Options{}), e_acount)
	expect(nerr(['a'], []Align{}, Options{}), e_acount)
	for raw in [-1, 4, 5, min_i32, max_i32] {
		bad := forged(raw)
		first := nerr(['a', 'b'], [bad, Align.left], Options{})
		last := nerr(['a', 'b'], [Align.left, bad], Options{})
		assert first == e_align, 'first ${raw}'
		assert last == e_align, 'last ${raw}'
	}
	for raw in [0, 1, 2, 3] {
		good_align := forged(raw)
		e := nerr(['a'], [good_align], Options{})
		assert e == all_ok
	}
	too_long := 'x'.repeat(513)
	expect(nerr(['a', too_long], two, Options{}), e_cell_big)
	// 64 columns are accepted with defaults, 65 are not.
	h64 := []string{len: 64, init: 'h'}
	h65 := []string{len: 65, init: 'h'}
	expect(nerr(h64, []Align{len: 64}, Options{}), all_ok)
	expect(nerr(h65, []Align{len: 65}, Options{}), e_cols)
}

fn test_new_copies_caller_slices() {
	mut h := ['a', 'b']
	mut al := [Align.left, Align.right]
	t := mk(h, al)
	h[0] = 'z'
	al[0] = Align.center
	assert t.headers() == ['a', 'b']
	assert t.aligns() == [Align.left, Align.right]
	mut cells := ['1', '2']
	mut u := t
	u.append_row(cells) or { panic('append') }
	cells[0] = 'q'
	stored := u.row(0) or { []string{} }
	assert stored == ['1', '2']
}

// ---------- mutators and readers ----------

fn filled() Table {
	mut t := mk(['a', 'b'], [Align.left, Align.right])
	t.append_row(['1', '2']) or { panic('append') }
	t.append_row(['3', '4']) or { panic('append') }
	return t
}

fn test_mutator_errors_leave_table_unchanged() {
	mut t := filled()
	before := flat(t)
	rows := t.row_count()
	expect(try_append(mut t, ['x']), e_width)
	expect(try_append(mut t, ['x', 'y', 'z']), e_width)
	expect(try_append(mut t, []string{}), e_width)
	expect(try_append(mut t, ['x', ' y']), e_cell)
	for r in [-1, rows, rows + 1, min_int, max_int] {
		expect_at(try_remove(mut t, r), e_index, 'remove ${r}')
		expect_at(try_set(mut t, r, 0, 'v'), e_index, 'set row ${r}')
		g := t.row(r) or { [err.msg()] }
		assert g == [e_index]
		c := t.cell(r, 0) or { err.msg() }
		assert c == e_index
	}
	for c in [-1, 2, 3, min_int, max_int] {
		expect_at(try_set(mut t, 0, c, 'v'), e_index, 'set col ${c}')
		expect_at(try_align(mut t, c, Align.center), e_index, 'align col ${c}')
		g := t.cell(0, c) or { err.msg() }
		assert g == e_index
	}
	expect(try_set(mut t, 0, 0, ' v'), e_cell)
	for raw in [-1, 4, min_i32, max_i32] {
		expect_at(try_align(mut t, 0, forged(raw)), e_align, 'align ${raw}')
	}
	assert flat(t) == before
}

fn test_row_limit_for_append() {
	mut t := new(['a'], [Align.none_align], Options{
		max_rows: 2
	}) or { panic('new') }
	expect(try_append(mut t, ['1']), all_ok)
	expect(try_append(mut t, ['2']), all_ok)
	expect(try_append(mut t, ['3']), e_rows)
	assert t.row_count() == 2
	expect(try_remove(mut t, 0), all_ok)
	expect(try_append(mut t, ['3']), all_ok)
	assert t.row_count() == 2
	mut full := mk(['a'], [Align.none_align])
	for i in 0 .. 1024 {
		expect(try_append(mut full, ['${i}']), all_ok)
	}
	expect(try_append(mut full, ['x']), e_rows)
	assert full.row_count() == 1024
}

fn test_mutator_success_results() {
	mut t := filled()
	expect(try_set(mut t, 1, 0, 'three'), all_ok)
	expect(try_align(mut t, 1, Align.center), all_ok)
	expect(try_append(mut t, ['5', '6']), all_ok)
	expect(try_remove(mut t, 0), all_ok)
	assert t.rows == [['three', '4'], ['5', '6']]
	assert t.aligns() == [Align.left, Align.center]
	last := t.cell(1, 1) or { '' }
	first := t.row(0) or { []string{} }
	assert last == '6'
	assert first == ['three', '4']
	expect(try_remove(mut t, 1), all_ok)
	expect(try_remove(mut t, 0), all_ok)
	assert t.row_count() == 0
	assert t.col_count() == 2
}

fn test_readers_return_copies() {
	t := filled()
	mut h := t.headers()
	h[0] = 'z'
	mut a := t.aligns()
	a[0] = Align.center
	mut r := t.row(0) or { []string{} }
	r[0] = 'z'
	assert t.headers() == ['a', 'b']
	assert t.aligns() == [Align.left, Align.right]
	first := t.cell(0, 0) or { '' }
	assert first == '1'
}

// ---------- copy-on-write ----------

fn partial() Table {
	mut rows := [][]string{cap: 16}
	rows << ['a', 'b']
	rows << ['c', 'd']
	mut aligns := []Align{cap: 8}
	aligns << Align.left
	aligns << Align.right
	return Table{
		initialized: true
		headers:     ['h1', 'h2']
		aligns:      aligns
		rows:        rows
		max_rows:    8
		max_cols:    4
	}
}

fn op_append(mut t Table) {
	t.append_row(['x', 'y']) or { panic('append') }
}

fn op_set(mut t Table) {
	t.set_cell(1, 1, 'changed') or { panic('set') }
}

fn op_align(mut t Table) {
	t.set_align(0, Align.center) or { panic('align') }
}

fn op_remove(mut t Table) {
	t.remove_row(0) or { panic('remove') }
}

fn test_copy_on_write_from_both_sides() {
	base := flat(partial())
	ops := [op_append, op_set, op_align, op_remove]
	for i, op in ops {
		a := partial()
		mut b := a
		op(mut b)
		assert flat(a) == base, 'editing b changed a, op ${i}'
		assert flat(b) != base, 'op ${i} did nothing'
		mut c := partial()
		d := c
		op(mut c)
		assert flat(d) == base, 'editing a changed b, op ${i}'
		assert flat(c) != base, 'op ${i} did nothing'
	}
}

fn test_copy_on_write_spare_capacity_interleaved() {
	mut a := partial()
	mut b := a
	// Both sides append into what used to be shared spare capacity.
	a.append_row(['a2', 'a3']) or { panic('append') }
	b.append_row(['b2', 'b3']) or { panic('append') }
	assert a.rows == [['a', 'b'], ['c', 'd'], ['a2', 'a3']]
	assert b.rows == [['a', 'b'], ['c', 'd'], ['b2', 'b3']]
	mut c := b
	c.remove_row(0) or { panic('remove') }
	b.set_cell(0, 0, 'B') or { panic('set') }
	c.append_row(['c2', 'c3']) or { panic('append') }
	b.set_align(1, Align.center) or { panic('align') }
	assert b.rows == [['B', 'b'], ['c', 'd'], ['b2', 'b3']]
	assert c.rows == [['c', 'd'], ['b2', 'b3'], ['c2', 'c3']]
	assert a.rows == [['a', 'b'], ['c', 'd'], ['a2', 'a3']]
	assert a.aligns() == [Align.left, Align.right]
	assert b.aligns() == [Align.left, Align.center]
	assert c.aligns() == [Align.left, Align.right]
	mut e := a
	e.set_align(0, Align.none_align) or { panic('align') }
	a.set_align(1, Align.left) or { panic('align') }
	assert e.aligns() == [Align.none_align, Align.right]
	assert a.aligns() == [Align.left, Align.left]
}

// ---------- storage capacity ----------

fn no_spare(t Table) bool {
	if t.headers.cap != t.headers.len || t.aligns.cap != t.aligns.len || t.rows.cap != t.rows.len {
		return false
	}
	for r in t.rows {
		if r.cap != r.len {
			return false
		}
	}
	return t.headers().cap == t.headers.len && t.aligns().cap == t.aligns.len
}

fn test_storage_has_no_spare_capacity() {
	// clone() keeps the capacity of its source, so a caller's slice with
	// spare capacity must not be stored as it is.
	h := []string{len: 2, cap: 64, init: 'h'}
	al := []Align{len: 2, cap: 64}
	mut t := mk(h, al)
	assert t.headers.cap == 2
	assert t.aligns.cap == 2
	assert no_spare(t)
	for i in 0 .. 5 {
		cells := []string{len: 2, cap: 32, init: 'c'}
		t.append_row(cells) or { panic('append') }
		assert t.rows.cap == i + 1
		assert t.rows[i].cap == 2
		assert no_spare(t)
	}
	// delete leaves the freed slot behind as spare capacity.
	t.remove_row(1) or { panic('remove') }
	assert t.rows.len == 4
	assert t.rows.cap == 4
	t.set_cell(0, 1, 'v') or { panic('set') }
	t.set_align(1, Align.right) or { panic('align') }
	assert no_spare(t)
	got := t.row(0) or { panic('row') }
	assert got.cap == 2
	// A padded row grows by <<, and so does the list of parsed rows.
	p := good('| a | b | c |\n| - | - | - |\n| 1 |\n| 1 | 2 |\n| 1 | 2 | 3 |\n| x |\n| y |\n')
	assert p.rows.len == 5
	assert p.rows.cap == 5
	assert p.rows[0].cap == 3
	assert no_spare(p)
}

// ---------- format ----------

fn test_format_exact_layout() {
	mut t := mk(['h1', 'h2'], [Align.none_align, Align.center])
	t.append_row(['c1', 'c2']) or { panic('append') }
	f1 := t.format() or { err.msg() }
	assert f1 == '| h1  |  h2   |\n| --- | :---: |\n| c1  |  c2   |\n'
	mut u := mk(['日本'], [Align.right])
	u.append_row(['a|b']) or { panic('append') }
	u.append_row(['語']) or { panic('append') }
	f2 := u.format() or { err.msg() }
	assert f2 == '|   日本 |\n| ---: |\n| a\\|b |\n|    語 |\n'
	v := mk(['x'], [Align.left])
	f3 := v.format() or { err.msg() }
	assert f3 == '| x    |\n| :--- |\n'
	mut w := mk(['', 'abcdef'], [Align.none_align, Align.center])
	w.append_row(['', 'ab']) or { panic('append') }
	w.append_row(['', 'abcd']) or { panic('append') }
	f4 := w.format() or { err.msg() }
	assert f4 == '|     | abcdef |\n| --- | :----: |\n|     |   ab   |\n|     |  abcd  |\n'
	mut x := mk(['l', 'r', 'c', 'n'], [Align.left, Align.right, Align.center, Align.none_align])
	x.append_row(['1', '2', '3', '4']) or { panic('append') }
	f5 := x.format() or { err.msg() }
	assert f5 == '| l    |    r |   c   | n   |\n| :--- | ---: | :---: | --- |\n| 1    |    2 |   3   | 4   |\n'
}

fn test_format_round_trip_edge_cells() {
	cells := ['', 'a', '|', '||', '\\', 'a\\', '\\|', '\\\\|', '|\\', ':---:', '---', ':', 'a\tb',
		'\u00a0', 'é日😀', 'x y', '`|`', '\\\\', '|a|']
	mut t := mk(['h'].repeat(4), [Align.none_align, Align.left, Align.center, Align.right])
	mut i := 0
	n := cells.len
	for i < n {
		row := [cells[i], cells[(i + 1) % n], cells[(i + 2) % n], cells[(i + 3) % n]]
		t.append_row(row) or { panic('append') }
		i++
	}
	f := t.format() or { panic('format') }
	back := parse(f, Options{
		pad_ragged: false
	}) or { panic('reparse') }
	assert flat(back) == flat(t)
	again := back.format() or { panic('format again') }
	assert again == f
}

fn test_format_size_boundary() {
	cell := 'x'.repeat(59)
	mut t := mk([cell], [Align.none_align])
	for _ in 0 .. 1022 {
		t.append_row([cell]) or { panic('append') }
	}
	f := t.format() or { err.msg() }
	assert f.len == max_input_bytes
	back := parse(f, Options{
		pad_ragged: false
	}) or { panic('reparse') }
	assert flat(back) == flat(t)
	t.append_row([cell]) or { panic('append') }
	e := t.format() or { err.msg() }
	assert e == e_fmt
	// A header alone can be too large: 64 columns of escaped pipes.
	wide := []string{len: 64, init: '|'.repeat(512)}
	h := mk(wide, []Align{len: 64})
	e2 := h.format() or { err.msg() }
	assert e2 == e_fmt
}

// ---------- independent reference model ----------

struct Rng {
mut:
	s u32
}

fn (mut r Rng) below(n int) int {
	mut x := r.s
	x ^= x << 13
	x ^= x >> 17
	x ^= x << 5
	r.s = x
	return int(x >> 4) % n
}

struct Ref {
	ok      bool
	headers []string
	aligns  []Align
	rows    [][]string
}

const ref_bad_points = [0x2028, 0x2029, 0x061C, 0x200E, 0x200F, 0x202A, 0x202B, 0x202C, 0x202D,
	0x202E, 0x2066, 0x2067, 0x2068, 0x2069]!

fn ref_text_ok(src string) bool {
	b := src.bytes()
	n := b.len
	mut i := 0
	for i < n {
		c := b[i]
		mut width := 1
		mut lo := u8(0x80)
		mut hi := u8(0xBF)
		if c < 0x80 {
			width = 1
		} else if c >= 0xC2 && c <= 0xDF {
			width = 2
		} else if c == 0xE0 {
			width = 3
			lo = 0xA0
		} else if c == 0xED {
			width = 3
			hi = 0x9F
		} else if c >= 0xE1 && c <= 0xEF {
			width = 3
		} else if c == 0xF0 {
			width = 4
			lo = 0x90
		} else if c == 0xF4 {
			width = 4
			hi = 0x8F
		} else if c >= 0xF1 && c <= 0xF3 {
			width = 4
		} else {
			return false
		}
		if width > 1 {
			if i + width > n || b[i + 1] < lo || b[i + 1] > hi {
				return false
			}
			for k in 2 .. width {
				if b[i + k] < 0x80 || b[i + k] > 0xBF {
					return false
				}
			}
		}
		i += width
	}
	rs := src.runes()
	rn := rs.len
	for j in 0 .. rn {
		r := int(rs[j])
		if (r < 32 && r != 9 && r != 10 && r != 13) || r == 127 || (r >= 128 && r <= 159) {
			return false
		}
		if r in ref_bad_points {
			return false
		}
		if r == 13 && (j + 1 >= rn || rs[j + 1] != `\n`) {
			return false
		}
	}
	return true
}

fn ref_blank(line string) bool {
	for r in line.runes() {
		if r != ` ` && r != `\t` {
			return false
		}
	}
	return true
}

fn ref_trim(rs []rune) string {
	mut a := 0
	mut b := rs.len
	for a < b && (rs[a] == ` ` || rs[a] == `\t`) {
		a++
	}
	for b > a && (rs[b - 1] == ` ` || rs[b - 1] == `\t`) {
		b--
	}
	mut out := ''
	for k in a .. b {
		out += rs[k].str()
	}
	return out
}

fn ref_split(line string) []string {
	rs := line.runes()
	mut a := 0
	mut b := rs.len
	for a < b && (rs[a] == ` ` || rs[a] == `\t`) {
		a++
	}
	for b > a && (rs[b - 1] == ` ` || rs[b - 1] == `\t`) {
		b--
	}
	mut cells := []string{}
	if a == b {
		return cells
	}
	mut cur := []rune{}
	mut ended_with_pipe := false
	mut k := a
	for k < b {
		c := rs[k]
		ended_with_pipe = false
		if c == `\\` && k + 1 < b && rs[k + 1] == `|` {
			cur << `|`
			k += 2
			continue
		}
		if c == `|` {
			if k != a {
				cells << ref_trim(cur)
			}
			cur = []rune{}
			ended_with_pipe = true
		} else {
			cur << c
		}
		k++
	}
	if !ended_with_pipe {
		cells << ref_trim(cur)
	}
	return cells
}

fn ref_align(cell string) ?Align {
	rs := cell.runes()
	mut a := 0
	mut b := rs.len
	mut lead := false
	mut trail := false
	if b > 0 && rs[0] == `:` {
		lead = true
		a = 1
	}
	if b > a && rs[b - 1] == `:` {
		trail = true
		b--
	}
	if b <= a {
		return none
	}
	for k in a .. b {
		if rs[k] != `-` {
			return none
		}
	}
	if lead && trail {
		return Align.center
	}
	if lead {
		return Align.left
	}
	if trail {
		return Align.right
	}
	return Align.none_align
}

fn ref_parse(src string, max_rows int, max_cols int, pad bool) Ref {
	bad := Ref{}
	if max_rows < 1 || max_rows > 1024 || max_cols < 1 || max_cols > 64 {
		return bad
	}
	if src.len > 65536 || !ref_text_ok(src) {
		return bad
	}
	mut lines := []string{}
	mut cur := []u8{}
	for c in src.bytes() {
		if c == `\n` {
			if cur.len > 0 && cur.last() == `\r` {
				cur.delete_last()
			}
			lines << cur.bytestr()
			cur = []u8{}
		} else {
			cur << c
		}
	}
	lines << cur.bytestr()
	n := lines.len
	mut i := 0
	for i < n && ref_blank(lines[i]) {
		i++
	}
	if i >= n || !lines[i].contains('|') || i + 1 >= n {
		return bad
	}
	headers := ref_split(lines[i])
	marks := ref_split(lines[i + 1])
	i += 2
	if headers.len < 1 || headers.len > max_cols || marks.len != headers.len {
		return bad
	}
	mut aligns := []Align{}
	for m in marks {
		a := ref_align(m) or { return bad }
		aligns << a
	}
	for h in headers {
		if h.len > 512 {
			return bad
		}
	}
	mut rows := [][]string{}
	for i < n && !ref_blank(lines[i]) {
		mut cells := ref_split(lines[i])
		if rows.len >= max_rows || cells.len > headers.len || (!pad && cells.len != headers.len) {
			return bad
		}
		for cells.len < headers.len {
			cells << ''
		}
		for c in cells {
			if c.len > 512 {
				return bad
			}
		}
		rows << cells
		i++
	}
	for i < n {
		if !ref_blank(lines[i]) {
			return bad
		}
		i++
	}
	return Ref{
		ok:      true
		headers: headers
		aligns:  aligns
		rows:    rows
	}
}

fn ref_esc(s string) string {
	mut out := ''
	for r in s.runes() {
		if r == `|` {
			out += '\\'
		}
		out += r.str()
	}
	return out
}

fn ref_format(headers []string, aligns []Align, rows [][]string) string {
	cols := headers.len
	mut widths := []int{}
	for c in 0 .. cols {
		mut w := match aligns[c] {
			.none_align { 3 }
			.left { 4 }
			.center { 5 }
			.right { 4 }
		}
		n1 := ref_esc(headers[c]).runes().len
		if n1 > w {
			w = n1
		}
		for row in rows {
			n2 := ref_esc(row[c]).runes().len
			if n2 > w {
				w = n2
			}
		}
		widths << w
	}
	mut out := ref_line(headers, aligns, widths)
	mut delim := '|'
	for c in 0 .. cols {
		w := widths[c]
		delim += ' ' + match aligns[c] {
			.none_align { '-'.repeat(w) }
			.left { ':' + '-'.repeat(w - 1) }
			.center { ':' + '-'.repeat(w - 2) + ':' }
			.right { '-'.repeat(w - 1) + ':' }
		} + ' |'
	}
	out += delim + '\n'
	for row in rows {
		out += ref_line(row, aligns, widths)
	}
	return out
}

fn ref_line(cells []string, aligns []Align, widths []int) string {
	mut line := '|'
	count := cells.len
	for c in 0 .. count {
		text := ref_esc(cells[c])
		gap := widths[c] - text.runes().len
		mut left_pad := 0
		if aligns[c] == Align.right {
			left_pad = gap
		} else if aligns[c] == Align.center {
			left_pad = gap / 2
		}
		line += ' ' + ' '.repeat(left_pad) + text + ' '.repeat(gap - left_pad) + ' |'
	}
	return line + '\n'
}

// ---------- oracle 1: random sources against the reference parser ----------

const cell_pool = ['a', 'b', 'x y', '日本', 'é', '|', '\\', 'a|b', '\\|', '', 'ta\tb', ':',
	'-', '---', '😀', '\u00a0', 'a\\', '|a|', ':-:', '0']!

fn pick(mut r Rng, pool []string) string {
	k := r.below(pool.len)
	return pool[k]
}

fn rand_ws(mut r Rng) string {
	n := r.below(3)
	mut s := ''
	for _ in 0 .. n {
		k := r.below(4)
		s += if k == 0 { '\t' } else { ' ' }
	}
	return s
}

fn render_line(mut r Rng, cells []string, escape bool) string {
	lead := r.below(2) == 0
	trail := r.below(2) == 0
	mut s := if lead { '|' } else { '' }
	n := cells.len
	for i in 0 .. n {
		w1 := rand_ws(mut r)
		w2 := rand_ws(mut r)
		body := if escape { cells[i].replace('|', '\\|') } else { cells[i] }
		s += w1 + body + w2
		if i + 1 < n || trail {
			s += '|'
		}
	}
	return s
}

fn render_delim(mut r Rng, aligns []Align) []string {
	mut cells := []string{}
	for a in aligns {
		dashes := 1 + r.below(5)
		d := '-'.repeat(dashes)
		cells << match a {
			.none_align { d }
			.left { ':' + d }
			.right { d + ':' }
			.center { ':' + d + ':' }
		}
	}
	return cells
}

fn random_source(mut r Rng) string {
	cols := 1 + r.below(4)
	nrows := r.below(5)
	mut aligns := []Align{}
	mut headers := []string{}
	for _ in 0 .. cols {
		raw := r.below(4)
		aligns << forged(raw)
		headers << pick(mut r, cell_pool[..])
	}
	eol := if r.below(2) == 0 { '\n' } else { '\r\n' }
	mut s := ''
	lead_blank := r.below(3)
	for _ in 0 .. lead_blank {
		s += rand_ws(mut r) + eol
	}
	s += render_line(mut r, headers, true) + eol
	marks := render_delim(mut r, aligns)
	s += render_line(mut r, marks, false) + eol
	for _ in 0 .. nrows {
		mut cells := []string{}
		for _ in 0 .. cols {
			cells << pick(mut r, cell_pool[..])
		}
		shape := r.below(8)
		if shape == 0 && cells.len > 0 {
			cells.delete_last()
		} else if shape == 1 {
			cells << pick(mut r, cell_pool[..])
		}
		s += render_line(mut r, cells, true) + eol
	}
	tail := r.below(8)
	if tail == 0 {
		s += eol + 'tail' + eol
	} else if tail == 1 {
		s += eol + ' \t' + eol
	} else if tail == 2 {
		s = s.trim_right('\r\n')
	}
	return s
}

fn damage(mut r Rng, src string) string {
	if src == '' || r.below(3) != 0 {
		return src
	}
	hits := [u8(0x7C), 0x5C, 0x3A, 0x2D, 0x0A, 0x0D, 0, 0xC3, 0xE2, 0x80, 0x20, 0x09, 0x61, 0x7F,
		0xFF]
	mut b := src.bytes()
	pos := r.below(b.len)
	which := r.below(hits.len)
	b[pos] = hits[which]
	return b.bytestr()
}

fn test_oracle_parse_and_format_against_reference() {
	mut r := Rng{
		s: u32(i64(0x9E3779B9))
	}
	iterations := 3000
	mut accepted := 0
	mut rejected := 0
	for iter in 0 .. iterations {
		fresh := random_source(mut r)
		src := damage(mut r, fresh)
		small := r.below(2) == 0
		mr := if small { 1 + r.below(6) } else { 1024 }
		mc := if small { 1 + r.below(6) } else { 64 }
		pad := r.below(2) == 0
		opts := Options{
			max_rows:   mr
			max_cols:   mc
			pad_ragged: pad
		}
		want := ref_parse(src, mr, mc, pad)
		mut ok := true
		got := parse(src, opts) or {
			ok = false
			Table{}
		}
		assert ok == want.ok, 'iteration ${iter}: ${src.bytes()}'
		if !ok {
			rejected++
			continue
		}
		accepted++
		assert got.headers() == want.headers, 'iteration ${iter} headers'
		assert got.aligns() == want.aligns, 'iteration ${iter} aligns'
		assert got.rows == want.rows, 'iteration ${iter} rows'
		text := got.format() or { panic('format failed') }
		assert text == ref_format(want.headers, want.aligns, want.rows), 'iteration ${iter} format'
		back := parse(text, Options{
			pad_ragged: false
		}) or { panic('round trip failed') }
		assert back.headers() == got.headers()
		assert back.aligns() == got.aligns()
		assert back.rows == got.rows
	}
	assert accepted > 500
	assert rejected > 500
	assert accepted + rejected == iterations
}

// ---------- oracle 2: random mutations against a naive model ----------

struct Model {
mut:
	headers  []string
	aligns   []Align
	rows     [][]string
	max_rows int
}

fn (m Model) copy() Model {
	mut rows := [][]string{}
	for row in m.rows {
		mut one := []string{}
		for c in row {
			one << c
		}
		rows << one
	}
	mut aligns := []Align{}
	for a in m.aligns {
		aligns << a
	}
	return Model{
		headers:  m.headers.clone()
		aligns:   aligns
		rows:     rows
		max_rows: m.max_rows
	}
}

fn same(t Table, m Model) bool {
	if t.col_count() != m.headers.len || t.row_count() != m.rows.len {
		return false
	}
	if t.headers() != m.headers || t.aligns() != m.aligns {
		return false
	}
	nrows := m.rows.len
	ncols := m.headers.len
	for i in 0 .. nrows {
		got := t.row(i) or { return false }
		if got != m.rows[i] {
			return false
		}
		for j in 0 .. ncols {
			c := t.cell(i, j) or { return false }
			if c != m.rows[i][j] {
				return false
			}
		}
	}
	return true
}

const bad_cells = [' x', 'x ', 'a\nb', '\t', 'a\rb']!

fn rand_cell(mut r Rng, bad bool) string {
	if bad {
		return pick(mut r, bad_cells[..])
	}
	return pick(mut r, cell_pool[..])
}

fn test_oracle_random_mutations_against_naive_model() {
	mut r := Rng{
		s: 0x1234ABCD
	}
	cols := 3
	mut tabs := []Table{}
	mut models := []Model{}
	mut start := new(['a', 'b', 'c'], [Align.none_align, Align.left, Align.right], Options{
		max_rows: 5
	}) or { panic('new') }
	start.append_row(['1', '2', '3']) or { panic('append') }
	tabs << start
	models << Model{
		headers:  ['a', 'b', 'c']
		aligns:   [Align.none_align, Align.left, Align.right]
		rows:     [['1', '2', '3']]
		max_rows: 5
	}
	steps := 3000
	mut successes := 0
	mut failures := 0
	for step in 0 .. steps {
		slot := r.below(tabs.len)
		kind := r.below(10)
		rows := models[slot].rows.len
		mut res := all_ok
		mut want := all_ok
		if kind <= 2 {
			wide := r.below(6) == 0
			n := if wide { cols + 1 - 2 * r.below(2) } else { cols }
			flag := r.below(6) == 0
			inject := flag && n >= 2
			mut cells := []string{}
			for _ in 0 .. n {
				cells << rand_cell(mut r, inject && cells.len == 1)
			}
			res = try_append(mut tabs[slot], cells)
			if n == cols && !inject && rows < models[slot].max_rows {
				models[slot].rows << cells.clone()
			} else {
				want = 'err'
			}
		} else if kind == 3 || kind == 4 {
			row := r.below(rows + 3) - 1
			col := r.below(cols + 2) - 1
			bad := r.below(6) == 0
			v := rand_cell(mut r, bad)
			res = try_set(mut tabs[slot], row, col, v)
			if row >= 0 && row < rows && col >= 0 && col < cols && !bad {
				models[slot].rows[row][col] = v
			} else {
				want = 'err'
			}
		} else if kind == 5 || kind == 6 {
			col := r.below(cols + 2) - 1
			raw := r.below(7) - 2
			res = try_align(mut tabs[slot], col, forged(raw))
			if col >= 0 && col < cols && raw >= 0 && raw <= 3 {
				models[slot].aligns[col] = forged(raw)
			} else {
				want = 'err'
			}
		} else if kind == 7 {
			row := r.below(rows + 3) - 1
			res = try_remove(mut tabs[slot], row)
			if row >= 0 && row < rows {
				mut kept := [][]string{}
				for i in 0 .. rows {
					if i != row {
						kept << models[slot].rows[i]
					}
				}
				models[slot].rows = kept
			} else {
				want = 'err'
			}
		} else if kind == 8 {
			if tabs.len < 6 {
				tabs << tabs[slot]
				models << models[slot].copy()
			}
		} else {
			other := r.below(tabs.len)
			tabs[slot] = tabs[other]
			models[slot] = models[other].copy()
		}
		if kind <= 7 {
			if want == all_ok {
				assert res == all_ok, 'step ${step} expected success'
				successes++
			} else {
				assert res != all_ok, 'step ${step} expected failure'
				failures++
			}
		}
		live := tabs.len
		for k in 0 .. live {
			ok := same(tabs[k], models[k])
			assert ok, 'step ${step} slot ${k} diverged'
		}
	}
	assert successes > 500
	assert failures > 200
}

fn test_format_one_byte_over_after_escaped_header() {
	header := '|'.repeat(507) + 'abcde'
	mut t := mk([header], [Align.none_align])
	for _ in 0 .. 62 {
		t.append_row(['x']) or { panic('append') }
	}
	exact := t.format() or { panic('format') }
	assert exact.len == 65_536
	back := parse(exact, Options{ pad_ragged: false }) or {
		panic('reparse')
	}
	assert flat(back) == flat(t)
	t.set_cell(61, 0, 'é') or { panic('set') }
	over := t.format() or { err.msg() }
	assert over == e_fmt
	t.set_cell(61, 0, 'x') or { panic('restore') }
	restored := t.format() or { panic('format restored') }
	assert restored == exact
}
