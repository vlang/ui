// Module formula evaluates exact integer spreadsheet formulas in A1 notation. It draws nothing.
module formula

pub const max_cols = 702 // Columns A to ZZ.
pub const max_rows = 999 // Rows 1 to 999.
pub const default_max_cells = 512 // Default Config.max_cells.
pub const max_cells_limit = 4096 // Highest Config.max_cells.
pub const max_formula_bytes = 256 // Bytes in a formula, including the leading '='.
pub const max_expr_depth = 32 // Nesting levels in a formula.
pub const max_range_cells = 256 // Cells covered by all the ranges of one formula.
const func_names = ['SUM', 'MIN', 'MAX', 'COUNT', 'AVG']!
const ovf = CellValue{ status: .err_overflow }
const bad_ref = 'formula: cell reference out of range'

// CellRef names a cell by 0-based row and column, so A1 is row 0, col 0.
pub struct CellRef {
pub:
	row int
	col int
}

// EvalStatus is the outcome of evaluating a cell. The zero value is an error, never .ok.
pub enum EvalStatus {
	err_cycle     // The cell is in a reference cycle or reads one.
	err_div_zero  // A division by zero.
	err_overflow  // A result outside i64.
	err_empty_agg // MIN, MAX or AVG over no values.
	ok
}

// CellValue is the value of a cell; value is 0 unless status is .ok.
pub struct CellValue {
pub:
	status   EvalStatus
	value    i64
	has_cell bool // False for a cell that was never set or was cleared.
}

// Config sets the limits of a sheet.
@[params]
pub struct Config {
pub:
	max_cells int = default_max_cells // Cells set at once, 1 to max_cells_limit.
}

// Sheet holds numbers and formulas. Sheet{} and a Sheet decoded from JSON fail closed.
pub struct Sheet {
mut:
	initialized bool   @[skip]
	max_cells   int    @[skip]
	cells       []Cell @[skip] // Sorted by key; V 0.5.2 JSON decodes only string-keyed maps.
}

struct Cell {
	key   int    // row * max_cols + col, so sorting keys sorts cells by row, then column.
	src   string // Empty for a number.
	value i64
	prec  []int // Sorted keys of every cell the formula reads.
}

// Parser checks a formula, then evaluates it with vals, the precomputed cells it reads.
struct Parser {
	src  string
	vals map[int]CellValue
mut:
	pos   int
	cells int
	refs  map[int]bool
}

// new_sheet checks cfg and returns an empty sheet.
pub fn new_sheet(cfg Config) !Sheet {
	n := cfg.max_cells
	if n < 1 || n > max_cells_limit { return error('formula: max_cells out of range') }
	return Sheet{ initialized: true, max_cells: n }
}

// parse_ref reads a reference such as A1 or zz999: letters in either case, no leading zero.
pub fn parse_ref(s string) !CellRef {
	k, end := scan_ref(s, 0)
	if k < 0 || end != s.len { return error('formula: invalid cell reference') }
	return ref_of(k)
}

// str returns the reference in uppercase A1 form, or '' when it is outside the sheet.
pub fn (c CellRef) str() string {
	_ = key_of(c) or { return '' }
	head := if c.col < 26 { '' } else { u8(c.col / 26 + 64).ascii_str() }
	return head + u8(c.col % 26 + 65).ascii_str() + (c.row + 1).str()
}

// set_number stores a number in a cell.
pub fn (mut s Sheet) set_number(ref CellRef, val i64) ! {
	s.store(Cell{ key: s.slot(ref)!, value: val })!
}

// set_formula checks and stores a formula, even one that closes a reference cycle.
pub fn (mut s Sheet) set_formula(ref CellRef, src string) ! {
	k := s.slot(ref)!
	if src.len > max_formula_bytes { return error('formula: longer than max_formula_bytes') }
	if !src.starts_with('=') { return error("formula: a formula starts with '='") }
	mut p := Parser{ src: src, pos: 1 }
	_ = p.binary(1, '+-')!
	if p.peek() != 0 || p.pos != src.len { return p.fail() }
	s.store(Cell{ key: k, src: src, prec: p.refs.keys().sorted() })!
}

// clear_cell removes a cell and returns true, or returns false when the cell is not set.
pub fn (mut s Sheet) clear_cell(ref CellRef) !bool {
	k := s.slot(ref)!
	n := s.cells.len
	s.cells = s.cells.filter(it.key != k)
	return s.cells.len != n
}

// evaluate returns the value of one cell. An unset cell is .ok with value 0.
pub fn (s &Sheet) evaluate(ref CellRef) !CellValue {
	k := s.slot(ref)!
	mut memo := map[int]CellValue{}
	s.walk(k, mut memo)
	return s.look(k, memo)
}

// evaluate_all returns the value of every set cell, keyed by its A1 name.
pub fn (s &Sheet) evaluate_all() !map[string]CellValue {
	_ = s.slot(CellRef{})!
	mut memo := map[int]CellValue{}
	mut out := map[string]CellValue{}
	for c in s.cells {
		s.walk(c.key, mut memo)
		out[ref_of(c.key).str()] = s.look(c.key, memo)
	}
	return out
}

// precedents returns the cells the formula in ref reads, ranges expanded, in row-major order.
pub fn (s &Sheet) precedents(ref CellRef) ![]CellRef {
	return s.get(s.slot(ref)!).prec.map(ref_of(it))
}

// dependents returns the set cells whose formulas read ref directly, in row-major order.
pub fn (s &Sheet) dependents(ref CellRef) ![]CellRef {
	k := s.slot(ref)!
	return s.cells.filter(k in it.prec).map(ref_of(it.key))
}

// is_initialized reports whether the sheet came from new_sheet.
pub fn (s &Sheet) is_initialized() bool { return s.initialized }

// len returns the number of set cells.
pub fn (s &Sheet) len() int { return s.cells.len }

// raw_formula returns the formula in ref as written, or '' for anything else.
pub fn (s &Sheet) raw_formula(ref CellRef) string { return s.get(key_of(ref) or { return '' }).src }

fn (s &Sheet) slot(ref CellRef) !int {
	if !s.initialized { return error('formula: Sheet must be created with new_sheet') }
	return key_of(ref)!
}

// store builds a new slice, so a copy made with `mut b := a` never sees the change.
fn (mut s Sheet) store(c Cell) ! {
	mut next := s.cells.filter(it.key != c.key)
	if next.len >= s.max_cells { return error('formula: sheet is full') }
	next.insert(next.filter(it.key < c.key).len, c)
	s.cells = next
}

fn (s &Sheet) get(k int) Cell {
	mut lo, mut hi := 0, s.cells.len
	for lo < hi {
		mid := (lo + hi) / 2
		if s.cells[mid].key < k { lo = mid + 1 } else { hi = mid }
	}
	return if lo < s.cells.len && s.cells[lo].key == k { s.cells[lo] } else { Cell{ key: -1 } }
}

// look reads a cell. For a formula still being walked memo gives the zero value, .err_cycle.
fn (s &Sheet) look(k int, memo map[int]CellValue) CellValue {
	c := s.get(k)
	if c.key < 0 { return ok(0) }
	if c.src == '' { return CellValue{ status: .ok, value: c.value, has_cell: true } }
	return memo[k]
}

// walk evaluates precedents first on a heap stack, so long chains cannot overflow the C stack.
fn (s &Sheet) walk(start int, mut memo map[int]CellValue) {
	if start in memo || s.get(start).src == '' { return }
	memo[start] = CellValue{}
	mut stack := [start, 0] // Pairs of a key and the index of the next precedent to visit.
	for stack.len > 0 {
		c := s.get(stack[stack.len - 2])
		if stack.last() < c.prec.len {
			p := c.prec[stack.last()]
			stack[stack.len - 1]++
			if p !in memo && s.get(p).src != '' {
				memo[p] = CellValue{}
				stack << [p, 0]
			}
			continue
		}
		mut vals := map[int]CellValue{}
		for p in c.prec { vals[p] = s.look(p, memo) }
		mut parser := Parser{ src: c.src, vals: vals, pos: 1 }
		// set_formula has parsed src, so the or-branch cannot run; it keeps the zero error.
		mut x := parser.binary(1, '+-') or { CellValue{} }
		if vals.values().any(it.status == .err_cycle) { x = CellValue{} }
		memo[c.key] = CellValue{ ...x, has_cell: true }
		stack.trim(stack.len - 2)
	}
}

fn ok(v i64) CellValue { return CellValue{ status: .ok, value: v } }

// arith keeps the first error from the left and checks first: C signed overflow is undefined.
fn arith(op u8, x CellValue, y CellValue) CellValue {
	if x.status != .ok { return x }
	if y.status != .ok { return y }
	a, b := x.value, y.value
	if op == `/` && b == 0 { return CellValue{ status: .err_div_zero } }
	if op == `+` && ((b > 0 && a > max_i64 - b) || (b < 0 && a < min_i64 - b)) { return ovf }
	if op == `-` && ((b < 0 && a > max_i64 + b) || (b > 0 && a < min_i64 + b)) { return ovf }
	if op == `*` && a > 0 && (if b > 0 { a > max_i64 / b } else { b < min_i64 / a }) { return ovf }
	if op == `*` && a < 0 && (if b > 0 { a < min_i64 / b } else { b < max_i64 / a }) { return ovf }
	if op == `/` && a == min_i64 && b == -1 { return ovf }
	if op == `+` { return ok(a + b) }
	if op == `-` { return ok(a - b) }
	return ok(if op == `*` { a * b } else { a / b })
}

fn key_of(c CellRef) !int {
	if c.row < 0 || c.row >= max_rows || c.col < 0 || c.col >= max_cols { return error(bad_ref) }
	return c.row * max_cols + c.col
}

fn ref_of(k int) CellRef { return CellRef{ row: k / max_cols, col: k % max_cols } }

// scan_ref returns the key, or -1, and the end. Its loops stop early, so nothing overflows.
fn scan_ref(s string, i int) (int, int) {
	mut j, mut col, mut row := i, 0, 0
	for j < s.len && s[j].is_letter() && j - i < 2 {
		col = col * 26 + int(s[j] | 0x20) - 0x60
		j++
	}
	d := j
	for j < s.len && s[j].is_digit() && j - d < 3 {
		row = row * 10 + int(s[j]) - 0x30
		j++
	}
	if d == i || j == d || s[d] == `0` || (j < s.len && s[j].is_alnum()) { return -1, j }
	return (row - 1) * max_cols + col - 1, j
}

// fail reports only a byte offset, so an error never repeats the formula.
fn (p &Parser) fail() IError { return error('formula: syntax error at byte ${p.pos}') }

// peek skips spaces and tabs only, so any other byte outside a token is a syntax error.
fn (mut p Parser) peek() u8 {
	for p.pos < p.src.len && (p.src[p.pos] == ` ` || p.src[p.pos] == `\t`) { p.pos++ }
	return if p.pos < p.src.len { p.src[p.pos] } else { u8(0) }
}

fn (mut p Parser) binary(d int, ops string) !CellValue {
	mut x := if ops == '+-' { p.binary(d, '*/')! } else { p.unary(d)! }
	for p.peek() == ops[0] || p.peek() == ops[1] {
		op := p.src[p.pos]
		p.pos++
		y := if ops == '+-' { p.binary(d, '*/')! } else { p.unary(d)! }
		x = arith(op, x, y)
	}
	return x
}

// unary bounds the recursion. A range argument never gets here, so call checks the depth too.
fn (mut p Parser) unary(d int) !CellValue {
	if d > max_expr_depth { return error('formula: nested deeper than max_expr_depth') }
	c := p.peek()
	if c != `+` && c != `-` { return p.primary(d)! }
	p.pos++
	x := p.unary(d + 1)!
	return if c == `-` { arith(`-`, ok(0), x) } else { x }
}

fn (mut p Parser) primary(d int) !CellValue {
	c := p.peek()
	if c == `(` {
		p.pos++
		x := p.binary(d + 1, '+-')!
		if p.peek() != `)` { return p.fail() }
		p.pos++
		return x
	}
	mut v := i64(0)
	for c.is_digit() && p.pos < p.src.len && p.src[p.pos].is_digit() {
		digit := i64(p.src[p.pos]) - 0x30
		if v > (max_i64 - digit) / 10 { return error('formula: number larger than max_i64') }
		v = v * 10 + digit
		p.pos++
	}
	if c.is_digit() { return ok(v) }
	start := p.pos
	for p.pos < p.src.len && p.src[p.pos].is_letter() { p.pos++ }
	is_call := p.pos < p.src.len && p.src[p.pos] == `(`
	for f, name in func_names {
		if is_call && name == p.src[start..p.pos].to_upper() { return p.call(f, d)! }
	}
	k, end := scan_ref(p.src, start)
	p.pos = if k < 0 { start } else { end }
	if k < 0 { return p.fail() }
	p.refs[k] = true
	return p.vals[k]
}

// call reads the arguments of func_names[f]. A range adds its set cells, an expression 1 value.
fn (mut p Parser) call(f int, d int) !CellValue {
	if d + 1 > max_expr_depth { return error('formula: nested deeper than max_expr_depth') }
	p.pos++
	mut xs := []CellValue{}
	for {
		if !p.range(mut xs)! { xs << p.binary(d + 1, '+-')! }
		c := p.peek()
		if c != `,` && c != `)` { return p.fail() }
		p.pos++
		if c == `)` { break }
	}
	mut sum, mut lo, mut hi := ok(0), max_i64, min_i64
	for x in xs {
		if x.status != .ok { return x }
		sum = arith(`+`, sum, x) // Checked at each step: SUM(max_i64, 1, -1) overflows.
		if x.value < lo { lo = x.value }
		if x.value > hi { hi = x.value }
	}
	if f == 3 { return ok(i64(xs.len)) }
	if f != 0 && xs.len == 0 { return CellValue{ status: .err_empty_agg } }
	if f == 1 || f == 2 { return ok(if f == 1 { lo } else { hi }) }
	return if f == 0 || sum.status != .ok { sum } else { ok(sum.value / i64(xs.len)) }
}

// range reads REF:REF, either corner first, row by row, which fixes the order errors come in.
fn (mut p Parser) range(mut xs []CellValue) !bool {
	_ = p.peek()
	a, colon := scan_ref(p.src, p.pos)
	if a < 0 || colon >= p.src.len || p.src[colon] != `:` { return false }
	p.pos = colon + 1
	b, end := scan_ref(p.src, p.pos)
	if b < 0 { return p.fail() }
	mut top, mut bottom, mut left, mut right := a / max_cols, b / max_cols, a % max_cols, b % max_cols
	if top > bottom { top, bottom = bottom, top }
	if left > right { left, right = right, left }
	p.cells += (bottom - top + 1) * (right - left + 1)
	if p.cells > max_range_cells { return error('formula: ranges over max_range_cells cells') }
	p.pos = end
	for r in top .. bottom + 1 {
		for col in left .. right + 1 {
			p.refs[r * max_cols + col] = true
			if p.vals[r * max_cols + col].has_cell { xs << p.vals[r * max_cols + col] }
		}
	}
	return true
}
