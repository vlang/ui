module formula

import x.json2

const not_ready = 'formula: Sheet must be created with new_sheet'
const syntax_err = 'formula: syntax error at byte '
const sheet_full = 'formula: sheet is full'
const too_long = 'formula: longer than max_formula_bytes'
const no_equals = "formula: a formula starts with '='"
const too_deep = 'formula: nested deeper than max_expr_depth'
const too_wide = 'formula: ranges over max_range_cells cells'
const too_big = 'formula: number larger than max_i64'
const bad_name = 'formula: invalid cell reference'
const bad_cfg = 'formula: max_cells out of range'
const scratch = CellRef{
	row: max_rows - 1
	col: max_cols - 1
}

fn cell(name string) CellRef {
	return parse_ref(name) or { panic('${name}: ${err}') }
}

fn at(row int, col int) CellRef {
	return CellRef{
		row: row
		col: col
	}
}

fn mk(limit int) Sheet {
	return new_sheet(max_cells: limit) or { panic(err) }
}

fn good(v i64) CellValue {
	return CellValue{
		status:   .ok
		value:    v
		has_cell: true
	}
}

fn bad(st EvalStatus) CellValue {
	return CellValue{
		status:   st
		has_cell: true
	}
}

fn put(mut s Sheet, name string, v i64) {
	s.set_number(cell(name), v) or { panic(err) }
}

fn put_f(mut s Sheet, name string, src string) {
	s.set_formula(cell(name), src) or { panic('${src}: ${err}') }
}

fn value_of(s Sheet, name string) CellValue {
	return s.evaluate(cell(name)) or { panic(err) }
}

// calc evaluates src in the last cell of a copy, so base never changes.
fn calc(base Sheet, src string) CellValue {
	mut s := base
	s.set_formula(scratch, src) or { panic('${src}: ${err}') }
	return s.evaluate(scratch) or { panic(err) }
}

fn formula_err(mut s Sheet, ref CellRef, src string) string {
	s.set_formula(ref, src) or { return err.msg() }
	return ''
}

fn number_err(mut s Sheet, ref CellRef, v i64) string {
	s.set_number(ref, v) or { return err.msg() }
	return ''
}

// query_errs runs every call that takes a CellRef and returns an error, and collects the errors.
fn query_errs(mut s Sheet, ref CellRef) []string {
	mut out := []string{}
	s.set_number(ref, 1) or { out << err.msg() }
	s.set_formula(ref, '=1') or { out << err.msg() }
	_ = s.clear_cell(ref) or {
		out << err.msg()
		false
	}
	_ = s.evaluate(ref) or {
		out << err.msg()
		CellValue{}
	}
	_ = s.precedents(ref) or {
		out << err.msg()
		[]CellRef{}
	}
	_ = s.dependents(ref) or {
		out << err.msg()
		[]CellRef{}
	}
	return out
}

fn snap(s Sheet) string {
	return '${s.initialized}|${s.max_cells}|' +
		s.cells.map('${it.key}:${it.src}:${it.value}:${it.prec}').join(';')
}

fn names(refs []CellRef) []string {
	return refs.map(it.str())
}

fn deps(s Sheet, name string) []string {
	return names(s.dependents(cell(name)) or { panic(err) })
}

fn precs(s Sheet, name string) []string {
	return names(s.precedents(cell(name)) or { panic(err) })
}

fn test_readme_example() {
	mut sheet := new_sheet()!
	a1 := parse_ref('A1')!
	sheet.set_number(a1, 40)!
	sheet.set_number(parse_ref('A2')!, 2)!
	sheet.set_formula(parse_ref('B1')!, '=SUM(A1:A2) * 2 - avg(a1, A2)')!
	assert sheet.evaluate(parse_ref('B1')!)!.value == 63
	assert sheet.dependents(a1)!.map(it.str()) == ['B1']
	sheet.set_formula(a1, '=B1 + 1')!
	assert sheet.evaluate(a1)!.status == .err_cycle
}

fn test_new_sheet_checks_max_cells() {
	for n in [0, -1, min_i32, max_cells_limit + 1, max_i32] {
		if _ := new_sheet(max_cells: n) {
			assert false, '${n}'
		} else {
			assert err.msg() == bad_cfg
		}
	}
	for n in [1, 2, default_max_cells, max_cells_limit] {
		s := new_sheet(max_cells: n)!
		assert s.is_initialized() && s.len() == 0 && s.max_cells == n
	}
	assert new_sheet()!.max_cells == 512
	assert default_max_cells == 512 && max_cells_limit == 4096 && max_formula_bytes == 256
	assert max_expr_depth == 32 && max_range_cells == 256 && max_cols == 702 && max_rows == 999
}

fn test_parse_ref_and_str() {
	inputs := ['A1', 'a1', 'Z1', 'AA1', 'aA1', 'AZ1', 'BA1', 'ZY1', 'ZZ1', 'zz999', 'A999', 'B10',
		'C100']
	want := [at(0, 0), at(0, 0), at(0, 25), at(0, 26), at(0, 26), at(0, 51), at(0, 52), at(0, 700),
		at(0, 701), at(998, 701), at(998, 0), at(9, 1), at(99, 2)]
	canonical := ['A1', 'A1', 'Z1', 'AA1', 'AA1', 'AZ1', 'BA1', 'ZY1', 'ZZ1', 'ZZ999', 'A999',
		'B10', 'C100']
	for i, input in inputs {
		got := parse_ref(input)!
		assert got == want[i], input
		assert got.str() == canonical[i], input
	}
	refused := ['', 'A', '1', 'A0', 'A01', 'A001', 'A1000', 'AAA1', 'ZZZ1', ' A1', 'A1 ', 'A 1',
		'A-1', 'A1B', 'A1:B2', '1A', r'$A$1', 'A1.', 'A1(', '\u00c91', 'A\u202e1', 'A1\x00', '\x00',
		'A\t1', 'a1a']
	for input in refused {
		if got := parse_ref(input) {
			assert false, 'accepted ${got}'
		} else {
			assert err.msg() == bad_name
		}
	}
	for c in [at(-1, 0), at(0, -1), at(max_rows, 0), at(0, max_cols), at(min_i32, min_i32)] {
		assert c.str() == ''
	}
}

fn test_every_column_round_trips() {
	mut seen := map[string]bool{}
	for col in 0 .. max_cols {
		for row in [0, 1, 9, 99, 998] {
			c := at(row, col)
			assert parse_ref(c.str())! == c, c.str()
			assert parse_ref(c.str().to_lower())! == c, c.str()
		}
		seen[at(0, col).str()] = true
	}
	assert seen.len == max_cols && 'ZZ1' in seen && 'AAA1' !in seen
}

fn test_operators_and_precedence() {
	s := mk(4)
	cases := {
		'=1+2*3':      i64(7)
		'=(1+2)*3':    9
		'=10-3-2':     5
		'=20/4/2':     2
		'=8/2*3':      12
		'=2*3/4':      1
		'=2*3-4*5':    -14
		'=100-10*2+3': 83
		'=1-2-3-4':    -8
		'=7/2':        3
		'=-7/2':       -3
		'=7/-2':       -3
		'=-7/-2':      3
		'=--5':        5
		'=+-+5':       -5
		'=-(2-5)':     3
		'=2--3':       5
		'=2-+3':       -1
		'=-2*3':       -6
		'=007':        7
		'=0':          0
		'=((((1))))':  1
	}
	for src, want in cases {
		assert calc(s, src) == good(want), src
	}
}

fn test_spaces_and_tabs_only() {
	mut s := mk(4)
	cases := {
		'= 1 + 2 ':            i64(3)
		'=\t1\t*\t2':          2
		'=  -  3':             -3
		'=( 1 + 2 ) * 3':      9
		'=SUM( 1 , 2 )':       3
		'=sum(\tA1:A2\t) + 4': 4
	}
	for src, want in cases {
		assert calc(s, src) == good(want), src
	}
	before := snap(s)
	for src in ['=1 \n+ 2', '=1\r', '=SUM (1)', '=SUM\t(1)', '=SUM(A1 :A1)', '=SUM(A1\t:A1)',
		'=SUM(A1: A1)', '=SUM(A1:\tA1)', '=A 1', '=1\x0b', '=1\x0c', '=\u00a01', '=1\u3000'] {
		assert formula_err(mut s, cell('A1'), src).starts_with(syntax_err), src
	}
	assert snap(s) == before
}

fn test_integer_limits_and_overflow() {
	mut s := mk(8)
	put(mut s, 'A1', min_i64)
	put(mut s, 'B1', max_i64)
	oks := {
		'=9223372036854775807':         max_i64
		'=-9223372036854775807-1':      min_i64
		'=0-9223372036854775807-1':     min_i64
		'=-9223372036854775807+-1':     min_i64
		'=(-9223372036854775807-1)*1':  min_i64
		'=3037000499*3037000499':       i64(9223372030926249001)
		'=-4611686018427387904*2':      min_i64
		'=2*-4611686018427387904':      min_i64
		'=-2*-4611686018427387903':     i64(9223372036854775806)
		'=0*-9223372036854775807':      0
		'=A1+0':                        min_i64
		'=A1/1':                        min_i64
		'=-B1':                         -max_i64
		'=-B1-1':                       min_i64
		'=(-9223372036854775807-1)/2':  i64(-4611686018427387904)
		'=(-9223372036854775807-1)/-2': i64(4611686018427387904)
		'=-1*9223372036854775807':      -max_i64
		'=9223372036854775807*-1':      -max_i64
		'=-9223372036854775807*(0-1)':  max_i64
	}
	for src, want in oks {
		assert calc(s, src) == good(want), src
	}
	overflows := ['=-9223372036854775807-2', '=9223372036854775807+1', '=-(-9223372036854775807-1)',
		'=(-9223372036854775807-1)/-1', '=(-9223372036854775807-1)*-1', '=-1*(-9223372036854775807-1)',
		'=3037000500*3037000500', '=4611686018427387904*2', '=2*-4611686018427387905',
		'=-2*-4611686018427387904', '=9223372036854775807-(-1)', '=(-9223372036854775807-1)-1',
		'=(-9223372036854775807-1)+(-1)', '=A1/-1', '=-A1', '=A1-1', '=A1*-1', '=-A1-1', '=B1+1',
		'=B1*2', '=A1*2', '=A1*A1', '=B1*B1', '=A1+A1', '=B1-A1', '=A1-B1-2']
	for src in overflows {
		assert calc(s, src) == bad(.err_overflow), src
	}
	before := snap(s)
	for src in ['=9223372036854775808', '=99999999999999999999', '=-9223372036854775808',
		'=1+92233720368547758070'] {
		assert formula_err(mut s, cell('C1'), src) == too_big, src
	}
	assert snap(s) == before
}

fn test_division() {
	s := mk(4)
	for src in ['=1/0', '=0/0', '=1/(2-2)', '=(-9223372036854775807-1)/0', '=5/A9', '=-A9/A9'] {
		assert calc(s, src) == bad(.err_div_zero), src
	}
	cases := {
		'=7/7':   i64(1)
		'=-1/2':  0
		'=1/-2':  0
		'=-9/4':  -2
		'=9/-4':  -2
		'=-9/-4': 2
		'=0/5':   0
		'=A9/5':  0
	}
	for src, want in cases {
		assert calc(s, src) == good(want), src
	}
}

fn test_first_error_from_the_left() {
	mut s := mk(8)
	put_f(mut s, 'A1', '=1/0')
	put_f(mut s, 'B1', '=MAX(Z1:Z1)')
	put_f(mut s, 'A2', '=9223372036854775807+1')
	cases := {
		'=1/0+(9223372036854775807+1)':             EvalStatus.err_div_zero
		'=(9223372036854775807+1)+1/0':             .err_overflow
		'=1/0*0':                                   .err_div_zero
		'=0*(1/0)':                                 .err_div_zero
		'=SUM(1/0, 9223372036854775807+1)':         .err_div_zero
		'=SUM(9223372036854775807+1, 1/0)':         .err_overflow
		'=MIN(1/0, MAX(Z1:Z2))':                    .err_div_zero
		'=MIN(MAX(Z1:Z2), 1/0)':                    .err_empty_agg
		'=SUM(A1:B2)':                              .err_div_zero
		'=SUM(B2:A1)':                              .err_div_zero
		'=SUM(B1:B1, A1:A1)':                       .err_empty_agg
		'=SUM(B1:B2, A1)':                          .err_empty_agg
		'=COUNT(A2:B2)':                            .err_overflow
		'=A2 + A1':                                 .err_overflow
		'=A1 + A2':                                 .err_div_zero
		'=B1 * A1':                                 .err_empty_agg
		'=-B1':                                     .err_empty_agg
		'=COUNT(A1:A2)':                            .err_div_zero
		'=SUM(9223372036854775807, 1, A1)':         .err_div_zero
		'=AVG(9223372036854775807, 1, MIN(Z1:Z1))': .err_empty_agg
	}
	for src, want in cases {
		assert calc(s, src) == bad(want), src
	}
}

fn test_cell_references() {
	mut s := mk(8)
	put(mut s, 'A1', 40)
	put(mut s, 'b2', 2)
	cases := {
		'=A1+B2':    i64(42)
		'=a1*b2':    80
		'=Z9':       0
		'=Z9+1':     1
		'=ZZ998':    0
		'=A1-a1':    0
		'=-A1':      -40
		'=(A1)/B2':  20
		'=B2*B2*B2': 8
	}
	for src, want in cases {
		assert calc(s, src) == good(want), src
	}
	assert value_of(s, 'Z9') == CellValue{
		status: .ok
	}
	assert value_of(s, 'A1') == good(40) && value_of(s, 'B2') == good(2)
	put_f(mut s, 'C1', '=A1*2')
	put_f(mut s, 'D1', '=C1+C1')
	assert value_of(s, 'D1') == good(160)
	put(mut s, 'A1', 1)
	assert value_of(s, 'D1') == good(4)
	put(mut s, 'C1', 5)
	assert value_of(s, 'D1') == good(10) && s.raw_formula(cell('C1')) == ''
	put_f(mut s, 'B2', '=D1')
	assert value_of(s, 'B2') == good(10) && s.len() == 4
}

fn test_functions_and_ranges() {
	mut s := mk(16)
	put(mut s, 'A1', 1)
	put(mut s, 'B1', 2)
	put(mut s, 'A2', 3)
	put(mut s, 'B2', 4)
	put(mut s, 'B3', -5)
	cases := {
		'=SUM(A1:B2)':                          i64(10)
		'=SUM(B2:A1)':                          10
		'=SUM(A2:B1)':                          10
		'=SUM(B1:A2)':                          10
		'=SUM(A1:B3)':                          5
		'=COUNT(A1:B3)':                        5
		'=MIN(A1:B3)':                          -5
		'=MAX(A1:B3)':                          4
		'=AVG(A1:B3)':                          1
		'=AVG(A1:A3)':                          2
		'=AVG(B1, B3)':                         -1
		'=AVG(A1:A1)':                          1
		'=SUM(A1:A1)':                          1
		'=MIN(5, 3)':                           3
		'=MAX(5, 3, 9)':                        9
		'=SUM(MAX(A1:B2), MIN(A1:B2), 10)':     15
		'=sum(a1:b2)':                          10
		'=Avg(A1:B2)':                          2
		'=cOuNt(A1:B2)':                        4
		'=SUM(A1:B1, A2:B2) * 2 - 1':           19
		'=SUM(A1:B1, A1:A1)':                   4
		'=COUNT(A1:B1, A1:A1)':                 3
		'=SUM(A1+B1, A2*B2)':                   15
		'=MAX(-3)':                             -3
		'=AVG(7)':                              7
		'=AVG(-7, 2)':                          -2
		'=COUNT(A1:B3, 1, Z9)':                 7
		'=MIN(A3:A3, 4)':                       4
		'=MAX(A3:B3)':                          -5
		'=COUNT(Z9)':                           1
		'=COUNT(Z9:Z9)':                        0
		'=COUNT(Z9, Z9:Z9)':                    1
		'=SUM(Z9)':                             0
		'=MIN(Z9)':                             0
		'=AVG(Z9, Z8:Z8)':                      0
		'=SUM(A1:B2) - COUNT(A1:B2) * MAX(Z9)': 10
	}
	for src, want in cases {
		assert calc(s, src) == good(want), src
	}
	put_f(mut s, 'C1', '=SUM(A1:B2)')
	put_f(mut s, 'D1', '=SUM(C1:C1)*2')
	assert value_of(s, 'C1') == good(10) && value_of(s, 'D1') == good(20)
	assert calc(s, '=SUM(C1:D1)') == good(30)
	assert calc(s, '=MIN(Z1:Z9)') == bad(.err_empty_agg)
}

fn test_aggregates_over_nothing_and_checked_sums() {
	s := mk(4)
	assert calc(s, '=SUM(A1:B2)') == good(0) && calc(s, '=COUNT(A1:B2)') == good(0)
	for name in ['MIN', 'MAX', 'AVG', 'min'] {
		assert calc(s, '=${name}(A1:B2)') == bad(.err_empty_agg), name
	}
	cases := {
		'=SUM(-1, 9223372036854775807, 1)':                 max_i64
		'=COUNT(9223372036854775807, 9223372036854775807)': 2
		'=MAX(9223372036854775807, 9223372036854775807)':   max_i64
		'=MIN(-9223372036854775807-1, 0)':                  min_i64
		'=AVG(-9223372036854775807-1, 1)':                  i64(-4611686018427387903)
		'=MIN(9223372036854775807, 9223372036854775807)':   max_i64
	}
	for src, want in cases {
		assert calc(s, src) == good(want), src
	}
	for src in ['=SUM(9223372036854775807, 1)', '=SUM(9223372036854775807, 1, -1)',
		'=AVG(9223372036854775807, 9223372036854775807)', '=AVG(9223372036854775807, 1, -1)',
		'=SUM(-9223372036854775807-1, -1)'] {
		assert calc(s, src) == bad(.err_overflow), src
	}
	mut t := mk(4)
	put(mut t, 'A1', max_i64)
	put(mut t, 'A2', 1)
	assert calc(t, '=SUM(A1:A2)') == bad(.err_overflow)
	assert calc(t, '=COUNT(A1:A2)') == good(2) && calc(t, '=MAX(A1:A2)') == good(max_i64)
}

fn test_syntax_errors_change_nothing() {
	mut s := mk(4)
	put(mut s, 'A1', 1)
	put_f(mut s, 'B1', '=A1+1')
	before := snap(s)
	exact := {
		'=':      syntax_err + '1'
		'=1+':    syntax_err + '3'
		'=(1':    syntax_err + '3'
		'=1)':    syntax_err + '2'
		'==1':    syntax_err + '1'
		'=1 2':   syntax_err + '3'
		'=SUM()': syntax_err + '5'
		'':       no_equals
		'1+2':    no_equals
		' =1':    no_equals
		'A1':     no_equals
	}
	for src, want in exact {
		for target in ['B1', 'C1'] {
			assert formula_err(mut s, cell(target), src) == want, src
		}
	}
	broken := ['=1+*2', '=A', '=A1B2', '=1e5', '=1.5', '=1,2', '=(1))', '=()', '=A1 1', r'=$A$1',
		'=A1!', '=1 % 2', '=1^2', '=SUMA1', '=SU(1)', '=SUMM(1)', '= ', '=-', '=+', '=1--', '=MIN',
		'=MIN(', '=SUM(1,)', '=SUM(,1)', '=SUM (1)', '=SUM(1', '=FOO(1)', '=SUM(A1:B2+1)', '=A1:B2',
		'=1+A1:B2', '=SUM(A1 :B2)', '=SUM(A1: B2)', '=SUM(A1:)', '=SUM(A1:B)', '=SUM(:B2)',
		'=SUM(A1:B2:C3)', '=A0', '=A01', '=AAA1', '=ZZ1000', '=1 + (2', '=SUM(1)(2)', '=-(', '=a',
		'=sum', '=A1A1', '=SUM(A1;B2)', '=SUM[1]', '=1=1', '=1<2', '="1"', "='1'", '=A1:', '=:A1']
	for src in broken {
		for target in ['B1', 'C1'] {
			assert formula_err(mut s, cell(target), src).starts_with(syntax_err), src
		}
	}
	assert snap(s) == before && value_of(s, 'B1') == good(2)
}

fn test_only_ascii_tokens_spaces_and_tabs_are_accepted() {
	mut s := mk(4)
	before := snap(s)
	for b in 0 .. 256 {
		if b == 0x09 || b == 0x20 || (b >= 0x30 && b <= 0x39) {
			continue
		}
		ch := u8(b).ascii_str()
		assert formula_err(mut s, cell('A1'), '=1' + ch).starts_with(syntax_err), '${b}'
		if b < 0x20 || b >= 0x7f {
			for src in ['=' + ch + '1', '=1' + ch + '+2', '=A' + ch + '1', '=SUM(A1' + ch + ')'] {
				assert formula_err(mut s, cell('A1'), src).starts_with(syntax_err), '${b}'
			}
		}
	}
	others := ['\u00a0', '\u0085', '\u1680', '\u2000', '\u200b', '\u2028', '\u2029', '\u202e',
		'\u2066', '\u2069', '\u061c', '\u200e', '\u3000', '\ufeff', '\uff11', '\xc0\xaf', '\xed\xa0\x80',
		'\xf4\x90\x80\x80', '\xe2\x80']
	for seq in others {
		for src in ['=' + seq + '1', '=1' + seq, '=1+' + seq + '2', '=A' + seq + '1',
			'=1' + seq + '\xc2'] {
			assert formula_err(mut s, cell('A1'), src).starts_with(syntax_err), src.bytes().str()
		}
	}
	assert formula_err(mut s, cell('A1'), '=1\xc2').starts_with(syntax_err)
	msg := formula_err(mut s, cell('A1'), '=SECRET+\u202e1')
	assert msg == syntax_err + '1' && !msg.contains('SECRET') && !msg.contains('\u202e')
	assert snap(s) == before
}

fn test_formula_length_limit() {
	mut s := mk(4)
	src := '=1' + '+1'.repeat(127)
	assert src.len == max_formula_bytes
	s.set_formula(cell('A1'), src)!
	assert value_of(s, 'A1') == good(128) && s.raw_formula(cell('A1')) == src
	before := snap(s)
	assert formula_err(mut s, cell('A2'), src + ' ') == too_long
	assert formula_err(mut s, cell('A1'), 'x'.repeat(257)) == too_long
	assert formula_err(mut s, cell('A1'), '=' + '1'.repeat(300)) == too_long
	assert snap(s) == before
}

fn test_nesting_depth_limit() {
	mut s := mk(8)
	s.set_formula(cell('A1'), '=' + '('.repeat(31) + '1' + ')'.repeat(31))!
	s.set_formula(cell('A2'), '=' + '-'.repeat(31) + '5')!
	s.set_formula(cell('A3'), '=' + 'SUM('.repeat(31) + '7' + ')'.repeat(31))!
	s.set_formula(cell('A4'), '=' + '-('.repeat(15) + '1' + ')'.repeat(15))!
	s.set_formula(cell('A5'), '=' + '+'.repeat(31) + '6')!
	assert value_of(s, 'A1') == good(1) && value_of(s, 'A2') == good(-5)
	assert value_of(s, 'A3') == good(7) && value_of(s, 'A4') == good(-1)
	assert value_of(s, 'A5') == good(6)
	before := snap(s)
	for src in ['=' + '('.repeat(32) + '1' + ')'.repeat(32), '=' + '-'.repeat(32) + '5',
		'=' + '+'.repeat(32) + '5', '=' + 'SUM('.repeat(32) + '7' + ')'.repeat(32),
		'=' + '-('.repeat(16) + '1' + ')'.repeat(16), '=' + 'MIN(-'.repeat(16) + '1' + ')'.repeat(16)] {
		assert formula_err(mut s, cell('B1'), src) == too_deep, src
	}
	assert snap(s) == before
}

fn test_range_arguments_have_the_same_depth_limit() {
	mut s := mk(8)
	put(mut s, 'A1', 7)
	for arg in ['A1', 'A1:A1'] {
		s.set_formula(cell('B1'), '=' + 'SUM('.repeat(31) + arg + ')'.repeat(31))!
		assert value_of(s, 'B1') == good(7), arg
		s.set_formula(cell('B2'), '=' + '-('.repeat(15) + 'SUM(${arg})' + ')'.repeat(15))!
		assert value_of(s, 'B2') == good(-7), arg
		before := snap(s)
		for src in ['=' + 'SUM('.repeat(32) + arg + ')'.repeat(32),
			'=' + '-('.repeat(15) + '-SUM(${arg})' + ')'.repeat(15),
			'=' + '('.repeat(31) + 'SUM(${arg})' + ')'.repeat(31)] {
			for target in ['B1', 'C1'] {
				assert formula_err(mut s, cell(target), src) == too_deep, src
			}
		}
		assert snap(s) == before
	}
}

fn test_range_cell_limit() {
	mut s := mk(8)
	for src in ['=SUM(A1:P16)', '=SUM(P16:A1)', '=SUM(A1:A256)', '=COUNT(A1:A128, B1:B128)',
		'=SUM(A1:A255) + COUNT(B1:B1)'] {
		s.set_formula(cell('ZZ1'), src)!
	}
	assert s.precedents(cell('ZZ1'))!.len == 256 && value_of(s, 'ZZ1') == good(0)
	before := snap(s)
	for src in ['=SUM(A1:Q16)', '=SUM(A1:A257)', '=COUNT(A1:A128, B1:B129)', '=SUM(A1:A200, A1:A57)',
		'=SUM(A1:A256) + COUNT(B1:B1)', '=SUM(A1:ZZ999)', '=MAX(ZZ999:A1)'] {
		assert formula_err(mut s, cell('ZZ2'), src) == too_wide, src
	}
	assert snap(s) == before
}

fn test_max_cells() {
	mut s := mk(2)
	put(mut s, 'A1', 1)
	put_f(mut s, 'B1', '=A1+1')
	before := snap(s)
	assert number_err(mut s, cell('C1'), 3) == sheet_full
	assert formula_err(mut s, cell('C1'), '=1') == sheet_full
	assert formula_err(mut s, cell('C1'), '=1+').starts_with(syntax_err)
	assert number_err(mut s, at(-1, 0), 3) == bad_ref
	assert snap(s) == before
	s.set_formula(cell('A1'), '=7')!
	s.set_number(cell('B1'), 8)!
	assert s.len() == 2 && value_of(s, 'A1') == good(7)
	cleared := s.clear_cell(cell('B1'))!
	assert cleared
	s.set_number(cell('C1'), 3)!
	assert s.len() == 2 && value_of(s, 'C1') == good(3)
}

fn chain_ref(i int) CellRef {
	return at(i % max_rows, i / max_rows)
}

fn test_the_largest_sheet_and_a_long_chain() {
	mut s := mk(max_cells_limit)
	s.set_number(chain_ref(0), 1)!
	for i in 1 .. max_cells_limit {
		s.set_formula(chain_ref(i), '=' + chain_ref(i - 1).str() + '+1')!
	}
	assert s.len() == max_cells_limit
	last := chain_ref(max_cells_limit - 1)
	assert s.evaluate(last)! == good(4096)
	before := snap(s)
	assert number_err(mut s, at(0, 100), 1) == sheet_full
	assert formula_err(mut s, at(0, 100), '=1') == sheet_full
	assert snap(s) == before
	all := s.evaluate_all()!
	assert all.len == max_cells_limit && all[last.str()] == good(4096) && all['A1'] == good(1)
	mid := chain_ref(2000)
	assert names(s.precedents(mid)!) == [chain_ref(1999).str()]
	assert names(s.dependents(mid)!) == [chain_ref(2001).str()]
	// Closing the chain makes one cycle of 4096 cells.
	s.set_formula(chain_ref(0), '=' + last.str() + '+1')!
	assert s.evaluate(mid)! == bad(.err_cycle)
	assert s.evaluate_all()!.values().all(it == bad(.err_cycle))
}

fn test_cycles_are_accepted_and_evaluate_to_err_cycle() {
	mut s := mk(32)
	put_f(mut s, 'A1', '=A1')
	put_f(mut s, 'B1', '=C1')
	put_f(mut s, 'C1', '=D1')
	put_f(mut s, 'D1', '=B1')
	put_f(mut s, 'E1', '=B1+1')
	put_f(mut s, 'F1', '=5')
	put_f(mut s, 'G1', '=F1*2')
	put_f(mut s, 'A2', '=SUM(A2:A3)')
	put_f(mut s, 'B2', '=COUNT(C2:C3)')
	put_f(mut s, 'C2', '=B2')
	for name in ['A1', 'B1', 'C1', 'D1', 'E1', 'A2', 'B2', 'C2'] {
		assert value_of(s, name) == bad(.err_cycle), name
	}
	assert value_of(s, 'F1') == good(5) && value_of(s, 'G1') == good(10)
	assert precs(s, 'B1') == ['C1'] && deps(s, 'B1') == ['D1', 'E1']
	put(mut s, 'D1', 7)
	fixed := {
		'B1': i64(7)
		'C1': 7
		'D1': 7
		'E1': 8
	}
	for name, want in fixed {
		assert value_of(s, name) == good(want), name
	}
	assert value_of(s, 'A1') == bad(.err_cycle)
}

fn test_a_cycle_beats_other_errors_in_any_order() {
	mut s := mk(8)
	put_f(mut s, 'A1', '=1/0 + B1')
	put_f(mut s, 'B1', '=A1')
	put_f(mut s, 'C1', '=9223372036854775807 + 1 + B1')
	put_f(mut s, 'D1', '=1/0')
	put_f(mut s, 'E1', '=D1 + C1')
	put(mut s, 'F1', 3)
	cyclic := ['A1', 'B1', 'C1', 'E1']
	for name in cyclic {
		assert value_of(s, name) == bad(.err_cycle), name
	}
	assert value_of(s, 'D1') == bad(.err_div_zero) && value_of(s, 'F1') == good(3)
	all := s.evaluate_all()!
	for name in ['A1', 'B1', 'C1', 'D1', 'E1', 'F1'] {
		assert all[name] == value_of(s, name), name
	}
	// The same cells, stored in the reverse order, give the same values.
	mut t := mk(8)
	put(mut t, 'F1', 3)
	put_f(mut t, 'E1', '=D1 + C1')
	put_f(mut t, 'D1', '=1/0')
	put_f(mut t, 'C1', '=9223372036854775807 + 1 + B1')
	put_f(mut t, 'B1', '=A1')
	put_f(mut t, 'A1', '=1/0 + B1')
	assert t.evaluate_all()! == all
}

fn test_errors_propagate_downstream() {
	mut s := mk(16)
	put_f(mut s, 'A1', '=1/0')
	put_f(mut s, 'B1', '=A1+1')
	put_f(mut s, 'C1', '=B1*0')
	put_f(mut s, 'D1', '=MIN(B1, 5)')
	put_f(mut s, 'E1', '=COUNT(A1:B1)')
	put_f(mut s, 'F1', '=-A1')
	put_f(mut s, 'A2', '=9223372036854775807+1')
	put_f(mut s, 'B2', '=A2-A2')
	put_f(mut s, 'A3', '=MAX(Z1:Z2)')
	put_f(mut s, 'B3', '=A3+1')
	put_f(mut s, 'C3', '=COUNT(A3:A3)')
	for name in ['A1', 'B1', 'C1', 'D1', 'E1', 'F1'] {
		assert value_of(s, name) == bad(.err_div_zero), name
	}
	assert value_of(s, 'A2') == bad(.err_overflow) && value_of(s, 'B2') == bad(.err_overflow)
	for name in ['A3', 'B3', 'C3'] {
		assert value_of(s, name) == bad(.err_empty_agg), name
	}
	put(mut s, 'A1', 4)
	fixed := {
		'B1': i64(5)
		'C1': 0
		'D1': 5
		'E1': 2
		'F1': -4
	}
	for name, want in fixed {
		assert value_of(s, name) == good(want), name
	}
}

fn test_precedents_and_dependents() {
	mut s := mk(16)
	put_f(mut s, 'A1', '=B2+SUM(C1:D2)+b2*0')
	put_f(mut s, 'A2', '=B2+SUM(D2:C1)')
	put_f(mut s, 'E5', '=A1+A1')
	assert precs(s, 'A1') == ['C1', 'D1', 'B2', 'C2', 'D2']
	assert precs(s, 'A2') == ['C1', 'D1', 'B2', 'C2', 'D2']
	assert precs(s, 'E5') == ['A1']
	assert precs(s, 'B2') == []string{} && precs(s, 'Z9') == []string{}
	put(mut s, 'B2', 3)
	assert precs(s, 'B2') == []string{}
	assert deps(s, 'B2') == ['A1', 'A2'] && deps(s, 'C1') == ['A1', 'A2']
	assert deps(s, 'A1') == ['E5'] && deps(s, 'Z9') == []string{} && deps(s, 'E5') == []string{}
	put_f(mut s, 'F1', '=SUM(A1:B2)')
	assert deps(s, 'A1') == ['F1', 'E5'] && deps(s, 'B2') == ['A1', 'F1', 'A2']
	cleared := s.clear_cell(cell('A1'))!
	assert cleared && deps(s, 'B2') == ['F1', 'A2'] && deps(s, 'A1') == ['F1', 'E5']
}

fn test_clear_cell() {
	mut s := mk(4)
	put(mut s, 'A1', 2)
	put_f(mut s, 'B1', '=A1*3')
	first := s.clear_cell(cell('A1'))!
	second := s.clear_cell(cell('A1'))!
	assert first && !second
	assert value_of(s, 'A1') == CellValue{
		status: .ok
	}
	assert value_of(s, 'B1') == good(0) && s.len() == 1
	assert precs(s, 'B1') == ['A1'] && deps(s, 'A1') == ['B1']
	third := s.clear_cell(cell('B1'))!
	assert third && s.len() == 0 && deps(s, 'A1') == []string{} && s.raw_formula(cell('B1')) == ''
	assert s.evaluate_all()!.len == 0
}

fn test_references_outside_the_sheet_fail() {
	mut s := mk(4)
	put(mut s, 'A1', 1)
	before := snap(s)
	for c in [at(-1, 0), at(0, -1), at(max_rows, 0), at(0, max_cols), at(min_i32, 0), at(0, max_i32)] {
		assert query_errs(mut s, c) == [bad_ref].repeat(6), '${c.row} ${c.col}'
		assert s.raw_formula(c) == '' && c.str() == ''
	}
	assert snap(s) == before
}

fn check_unusable(mut s Sheet) {
	before := snap(s)
	for c in [cell('A1'), at(-1, 0)] {
		assert query_errs(mut s, c) == [not_ready].repeat(6)
	}
	if _ := s.evaluate_all() {
		assert false
	} else {
		assert err.msg() == not_ready
	}
	assert !s.is_initialized() && s.len() == 0 && s.raw_formula(cell('A1')) == ''
	assert snap(s) == before
}

fn test_zero_value_fails_closed() {
	mut z := Sheet{}
	check_unusable(mut z)
}

fn test_json_decoding_cannot_fill_in_a_sheet() {
	cells := '"cells":[{"key":0,"src":"=1","value":3,"prec":[]}]'
	mut d := json2.decode[Sheet]('{"initialized":true,"max_cells":9,${cells}}')!
	assert d.cells.len == 0 && d.max_cells == 0 && !d.initialized
	check_unusable(mut d)
}

fn test_every_change_leaves_a_copy_alone() {
	mut base := mk(8)
	put(mut base, 'A1', 1)
	put_f(mut base, 'B1', '=A1+1')
	want := snap(base)
	mut c1 := base
	c1.set_number(cell('A1'), 5)!
	assert snap(base) == want && value_of(base, 'B1') == good(2) && value_of(c1, 'B1') == good(6)
	mut c2 := base
	c2.set_number(cell('C1'), 3)!
	assert snap(base) == want && base.len() == 2 && c2.len() == 3
	mut c3 := base
	c3.set_formula(cell('A1'), '=B1')!
	assert snap(base) == want && value_of(c3, 'B1') == bad(.err_cycle)
	mut c4 := base
	c4.set_formula(cell('D1'), '=B1*10')!
	assert snap(base) == want && value_of(c4, 'D1') == good(20) && base.len() == 2
	mut c5 := base
	cleared := c5.clear_cell(cell('A1'))!
	assert cleared && snap(base) == want && value_of(c5, 'B1') == good(1)
	// Each copy keeps its own cells when the original changes next.
	kept := [snap(c1), snap(c2), snap(c3), snap(c4), snap(c5)]
	base.set_number(cell('A1'), 100)!
	base.set_formula(cell('E1'), '=A1')!
	cleared_b := base.clear_cell(cell('B1'))!
	assert cleared_b && [snap(c1), snap(c2), snap(c3), snap(c4), snap(c5)] == kept
	assert value_of(c1, 'A1') == good(5) && value_of(c2, 'B1') == good(2)
}

fn test_returned_values_are_copies() {
	mut s := mk(8)
	put_f(mut s, 'A1', '=SUM(B1:C1)')
	mut p := s.precedents(cell('A1'))!
	p[0] = at(5, 5)
	p << at(6, 6)
	assert precs(s, 'A1') == ['B1', 'C1']
	mut d := s.dependents(cell('B1'))!
	d.clear()
	assert deps(s, 'B1') == ['A1']
	mut all := s.evaluate_all()!
	all['A1'] = good(9)
	all['Z1'] = good(1)
	again := s.evaluate_all()!
	assert again.len == 1 && again['A1'] == good(0)
}

fn test_raw_formula() {
	mut s := mk(4)
	put_f(mut s, 'A1', '= sum( c1:b2 )\t')
	put(mut s, 'B1', 4)
	assert s.raw_formula(cell('A1')) == '= sum( c1:b2 )\t'
	assert s.raw_formula(cell('B1')) == '' && s.raw_formula(cell('C9')) == ''
	assert s.raw_formula(at(-1, 0)) == '' && value_of(s, 'A1') == good(4)
}

fn test_evaluate_all_matches_evaluate() {
	mut s := mk(16)
	assert s.evaluate_all()!.len == 0
	put(mut s, 'B2', 3)
	put_f(mut s, 'A1', '=B2*2')
	put_f(mut s, 'zz999', '=A1+1')
	put_f(mut s, 'C3', '=1/0')
	put_f(mut s, 'D4', '=D4')
	all := s.evaluate_all()!
	mut keys := all.keys()
	keys.sort()
	assert keys == ['A1', 'B2', 'C3', 'D4', 'ZZ999']
	for k, v in all {
		assert v == s.evaluate(parse_ref(k)!)!, k
	}
	assert all['ZZ999'] == good(7) && all['C3'] == bad(.err_div_zero) && all['D4'] == bad(.err_cycle)
}

// Rng is xorshift64, so the random test repeats exactly.
struct Rng {
mut:
	state u64
}

fn (mut g Rng) n(k int) int {
	g.state ^= g.state << 13
	g.state ^= g.state >> 7
	g.state ^= g.state << 17
	return int(g.state % u64(k))
}

// key picks a cell in A1:D4, small enough for cycles and full sheets to happen often.
fn (mut g Rng) key() int {
	return g.n(4) * max_cols + g.n(4)
}

// Tree is a formula as the model sees it. kind is num, ref, neg, paren, op, call or range.
struct Tree {
	kind string
	val  i64
	a    int
	b    int
	op   u8
	name string
	kids []Tree
}

const model_funcs = ['SUM', 'MIN', 'MAX', 'COUNT', 'AVG']!

fn (mut g Rng) tree(depth int) Tree {
	k := g.n(if depth >= 3 { 2 } else { 7 })
	if k == 0 {
		numbers := [i64(0), 1, 2, 3, 7, 10, 3037000500, 4611686018427387904, max_i64]
		return Tree{
			kind: 'num'
			val:  numbers[g.n(numbers.len)]
		}
	}
	if k == 1 {
		return Tree{
			kind: 'ref'
			a:    g.key()
		}
	}
	if k == 2 {
		op := '+-*/'[g.n(4)]
		x := g.tree(depth + 1)
		y := g.tree(depth + 1)
		return Tree{
			kind: 'op'
			op:   op
			kids: [x, y]
		}
	}
	if k == 3 || k == 4 {
		x := g.tree(depth + 1)
		return Tree{
			kind: if k == 3 { 'neg' } else { 'paren' }
			kids: [x]
		}
	}
	mut kids := []Tree{}
	args := 1 + g.n(3) // Drawn once: V 0.5.2 evaluates a range bound again on every pass.
	for _ in 0 .. args {
		if g.n(2) == 0 {
			a := g.key()
			b := g.key()
			kids << Tree{
				kind: 'range'
				a:    a
				b:    b
			}
		} else {
			kids << g.tree(depth + 1)
		}
	}
	return Tree{
		kind: 'call'
		name: model_funcs[g.n(model_funcs.len)]
		kids: kids
	}
}

fn (mut g Rng) cell_name(k int) string {
	name := at(k / max_cols, k % max_cols).str()
	return if g.n(2) == 0 { name } else { name.to_lower() }
}

fn (mut g Rng) render(t Tree) string {
	sp := if g.n(5) == 0 { ' ' } else { '' }
	match t.kind {
		'num' {
			return t.val.str()
		}
		'ref' {
			return g.cell_name(t.a)
		}
		'range' {
			x := g.cell_name(t.a)
			return x + ':' + g.cell_name(t.b)
		}
		'neg' {
			return '-' + sp + g.render(t.kids[0])
		}
		'paren' {
			return '(' + sp + g.render(t.kids[0]) + ')'
		}
		'op' {
			x := g.render(t.kids[0])
			y := g.render(t.kids[1])
			return '(' + x + sp + t.op.ascii_str() + sp + y + ')'
		}
		else {}
	}
	mut args := []string{}
	for kid in t.kids {
		args << g.render(kid)
	}
	name := if g.n(2) == 0 { t.name } else { t.name.to_lower() }
	return name + '(' + args.join(',' + sp) + ')'
}

// rect lists the keys of a range row by row, written apart from the module's own loop.
fn rect(a int, b int) []int {
	top := if a / max_cols < b / max_cols { a / max_cols } else { b / max_cols }
	bottom := a / max_cols + b / max_cols - top
	left := if a % max_cols < b % max_cols { a % max_cols } else { b % max_cols }
	right := a % max_cols + b % max_cols - left
	mut keys := []int{}
	for row in top .. bottom + 1 {
		for col in left .. right + 1 {
			keys << row * max_cols + col
		}
	}
	return keys
}

fn tree_refs(t Tree, mut out map[int]bool) {
	if t.kind == 'ref' {
		out[t.a] = true
	}
	if t.kind == 'range' {
		for k in rect(t.a, t.b) {
			out[k] = true
		}
	}
	for kid in t.kids {
		tree_refs(kid, mut out)
	}
}

struct MCell {
	num  i64
	tree Tree
	src  string
	prec []int
}

struct Model {
mut:
	cells map[int]MCell
}

// MV is a value in the model. Its status defaults to .ok, unlike CellValue.
struct MV {
	status EvalStatus = .ok
	v      i64
}

fn (m &Model) prec(k int) []int {
	c := m.cells[k] or { return []int{} }
	return c.prec
}

fn (m &Model) reach(k int) map[int]bool {
	mut seen := map[int]bool{}
	mut todo := m.prec(k).clone() // The loop pops and appends, which must not reach the stored list.
	for todo.len > 0 {
		x := todo.pop()
		if x in seen {
			continue
		}
		seen[x] = true
		todo << m.prec(x)
	}
	return seen
}

// cyclic reports whether k reaches a cell that reaches itself, by search rather than walk order.
fn (m &Model) cyclic(k int) bool {
	for x, _ in m.reach(k) {
		if x in m.reach(x) {
			return true
		}
	}
	return false
}

// m_arith checks overflow with wrapping u64 arithmetic, unlike the module's checks before computing.
fn m_arith(op u8, x MV, y MV) MV {
	if x.status != .ok {
		return x
	}
	if y.status != .ok {
		return y
	}
	a, b := x.v, y.v
	if op == `+` || op == `-` {
		s := if op == `+` { i64(u64(a) + u64(b)) } else { i64(u64(a) - u64(b)) }
		same := if op == `+` { (a < 0) == (b < 0) } else { (a < 0) != (b < 0) }
		if same && (s < 0) != (a < 0) {
			return MV{
				status: .err_overflow
			}
		}
		return MV{
			v: s
		}
	}
	if op == `*` {
		if a == 0 || b == 0 {
			return MV{}
		}
		ua := if a < 0 { u64(0) - u64(a) } else { u64(a) }
		ub := if b < 0 { u64(0) - u64(b) } else { u64(b) }
		negative := (a < 0) != (b < 0)
		limit := if negative { u64(1) << 63 } else { u64(max_i64) }
		if ua > max_u64 / ub || ua * ub > limit {
			return MV{
				status: .err_overflow
			}
		}
		return MV{
			v: if negative { i64(u64(0) - ua * ub) } else { i64(ua * ub) }
		}
	}
	if b == 0 {
		return MV{
			status: .err_div_zero
		}
	}
	if a == min_i64 && b == -1 {
		return MV{
			status: .err_overflow
		}
	}
	return MV{
		v: a / b
	}
}

fn (m &Model) value(k int, mut memo map[int]MV) MV {
	c := m.cells[k] or { return MV{} }
	if c.src == '' {
		return MV{
			v: c.num
		}
	}
	if k in memo {
		return memo[k]
	}
	v := if m.cyclic(k) {
		MV{
			status: .err_cycle
		}
	} else {
		m.eval(c.tree, mut memo)
	}
	memo[k] = v
	return v
}

fn (m &Model) eval(t Tree, mut memo map[int]MV) MV {
	match t.kind {
		'num' {
			return MV{
				v: t.val
			}
		}
		'ref' {
			return m.value(t.a, mut memo)
		}
		'neg' {
			return m_arith(`-`, MV{}, m.eval(t.kids[0], mut memo))
		}
		'paren' {
			return m.eval(t.kids[0], mut memo)
		}
		'op' {
			x := m.eval(t.kids[0], mut memo)
			y := m.eval(t.kids[1], mut memo)
			return m_arith(t.op, x, y)
		}
		else {}
	}
	mut vals := []MV{}
	for kid in t.kids {
		if kid.kind == 'range' {
			for key in rect(kid.a, kid.b) {
				if key in m.cells {
					vals << m.value(key, mut memo)
				}
			}
		} else {
			vals << m.eval(kid, mut memo)
		}
	}
	for x in vals {
		if x.status != .ok {
			return x
		}
	}
	if t.name == 'COUNT' {
		return MV{
			v: i64(vals.len)
		}
	}
	mut sum := MV{}
	for x in vals {
		sum = m_arith(`+`, sum, x)
	}
	if vals.len == 0 {
		return if t.name == 'SUM' {
			sum
		} else {
			MV{
				status: .err_empty_agg
			}
		}
	}
	mut lo, mut hi := vals[0].v, vals[0].v
	for x in vals {
		if x.v < lo {
			lo = x.v
		}
		if x.v > hi {
			hi = x.v
		}
	}
	if t.name == 'MIN' || t.name == 'MAX' {
		return MV{
			v: if t.name == 'MIN' { lo } else { hi }
		}
	}
	if t.name == 'SUM' || sum.status != .ok {
		return sum
	}
	return MV{
		v: sum.v / i64(vals.len)
	}
}

fn (m &Model) dependents(k int) []CellRef {
	mut keys := m.cells.keys().filter(k in m.prec(it))
	keys.sort()
	return keys.map(at(it / max_cols, it % max_cols))
}

fn (m &Model) src(k int) string {
	c := m.cells[k] or { return '' }
	return c.src
}

fn check(s Sheet, m Model, step int, mut seen map[string]int) {
	all := s.evaluate_all() or { panic(err) }
	assert all.len == m.cells.len, 'step ${step}'
	mut memo := map[int]MV{}
	for row in 0 .. 4 {
		for col in 0 .. 4 {
			k := row * max_cols + col
			ref := at(row, col)
			want := m.value(k, mut memo)
			got := s.evaluate(ref) or { panic(err) }
			assert got.status == want.status, 'step ${step} ${ref}'
			assert got.value == (if want.status == .ok { want.v } else { i64(0) }), 'step ${step} ${ref}'
			assert got.has_cell == (k in m.cells), 'step ${step} ${ref}'
			if k in m.cells {
				assert all[ref.str()] == got, 'step ${step} ${ref}'
			}
			p := s.precedents(ref) or { panic(err) }
			assert p == m.prec(k).map(at(it / max_cols, it % max_cols)), 'step ${step} ${ref}'
			d := s.dependents(ref) or { panic(err) }
			assert d == m.dependents(k), 'step ${step} ${ref}'
			assert s.raw_formula(ref) == m.src(k), 'step ${step} ${ref}'
			if m.src(k) != '' {
				seen[got.status.str()]++
			}
		}
	}
}

fn test_random_sheets_match_a_model() {
	mut g := Rng{
		state: 20261207
	}
	mut seen := map[string]int{}
	mut steps := 0
	for limit in [16, 10, 5] {
		mut s := mk(limit)
		mut m := Model{}
		for _ in 0 .. 700 {
			k := g.key()
			ref := at(k / max_cols, k % max_cols)
			before := snap(s)
			fits := k in m.cells || m.cells.len < limit
			action := g.n(10)
			mut want := ''
			if action < 3 {
				v := [i64(0), 1, -1, 2, -7, 9, max_i64, min_i64, i64(3037000500)][g.n(9)]
				want = if fits { '' } else { sheet_full }
				assert number_err(mut s, ref, v) == want, 'step ${steps}'
				if fits {
					m.cells[k] = MCell{
						num: v
					}
					seen['number stored']++
				}
			} else if action < 9 {
				t := g.tree(0)
				src := '=' + g.render(t)
				want = if fits { '' } else { sheet_full }
				assert formula_err(mut s, ref, src) == want, 'step ${steps} ${src}'
				if want == '' {
					mut refs := map[int]bool{}
					tree_refs(t, mut refs)
					mut prec := refs.keys()
					prec.sort()
					m.cells[k] = MCell{
						tree: t
						src:  src
						prec: prec
					}
					seen['formula stored']++
				}
			} else {
				cleared := s.clear_cell(ref) or { panic(err) }
				assert cleared == (k in m.cells), 'step ${steps}'
				seen[if cleared { 'cleared' } else { 'nothing to clear' }]++
				m.cells.delete(k)
			}
			if want != '' {
				assert snap(s) == before, 'step ${steps}'
				seen[want]++
			}
			check(s, m, steps, mut seen)
			steps++
		}
	}
	assert steps == 2100
	// Set just under the counts of this seed, so a generator that rarely reaches a case is caught.
	floors := {
		'number stored':    400
		'formula stored':   800
		'cleared':          120
		'nothing to clear': 65
		sheet_full:         600
		'ok':               6500
		'err_cycle':        6000
		'err_overflow':     230
		'err_div_zero':     160
		'err_empty_agg':    72
	}
	for name, floor in floors {
		assert seen[name] >= floor, '${name}: ${seen[name]}'
	}
}
