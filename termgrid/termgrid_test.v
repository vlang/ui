module termgrid

import x.json2

const not_ready = 'grid is not initialized'

fn mk(cols int, rows int) Grid {
	return new(Options{ cols: cols, rows: rows }) or { panic('mk failed') }
}

// Each e_* helper returns the error text of one call, or '' on success, so
// that tests never call a mutator inside an assert.
fn e_new(cols int, rows int) string {
	new(Options{ cols: cols, rows: rows }) or { return err.msg() }
	return ''
}

fn e_put(mut g Grid, col int, row int, ch i64) string {
	g.put_cell(col, row, rune(ch), 1, 2, 3) or { return err.msg() }
	return ''
}

fn e_wide(mut g Grid, col int, row int, ch i64) string {
	g.put_wide(col, row, rune(ch), 1, 2, 3) or { return err.msg() }
	return ''
}

fn e_clear(mut g Grid, col int, row int, w int, h int) string {
	g.clear_rect(Rect{ col: col, row: row, width: w, height: h }) or { return err.msg() }
	return ''
}

fn e_region(mut g Grid, top int, bottom int) string {
	g.set_scroll_region(top, bottom) or { return err.msg() }
	return ''
}

fn e_up(mut g Grid, n int) string {
	g.scroll_up(n) or { return err.msg() }
	return ''
}

fn e_down(mut g Grid, n int) string {
	g.scroll_down(n) or { return err.msg() }
	return ''
}

fn e_cell(g Grid, col int, row int) string {
	g.cell_at(col, row) or { return err.msg() }
	return ''
}

fn e_diff(g Grid, prev Grid) string {
	g.diff_from(prev) or { return err.msg() }
	return ''
}

fn e_clean(mut g Grid) string {
	g.clear_dirty() or { return err.msg() }
	return ''
}

fn e_spans(g Grid) string {
	g.dirty_spans() or { return err.msg() }
	return ''
}

fn must_spans(g Grid) []DirtySpan {
	return g.dirty_spans() or { panic('spans failed') }
}

fn must_diff(g Grid, prev Grid) []DirtySpan {
	return g.diff_from(prev) or { panic('diff failed') }
}

fn must_cell(g Grid, col int, row int) Cell {
	return g.cell_at(col, row) or { panic('cell failed') }
}

fn sp(row int, a int, b int) DirtySpan {
	return DirtySpan{
		row:       row
		start_col: a
		end_col:   b
	}
}

// view flattens every observable bit, so before/after equality is a full check.
fn view(g Grid) string {
	ncols := g.ncols
	nrows := g.nrows
	mut s := '${ncols}x${nrows} r${g.top}-${g.bottom} '
	for row in 0 .. nrows {
		for col in 0 .. ncols {
			c := must_cell(g, col, row)
			s += '${u32(c.ch)}/${c.fg}/${c.bg}/${c.attrs}/${int(c.kind)} '
		}
	}
	for d in must_spans(g) {
		s += '[${d.row},${d.start_col},${d.end_col}]'
	}
	return s
}

fn is_blank(c Cell) bool {
	return c.ch == ` ` && c.fg == 0 && c.bg == 0 && c.attrs == 0 && c.kind == .normal
}

fn test_limits_are_exact() {
	assert max_cols_limit == 512
	assert max_rows_limit == 256
	assert max_cells_limit == 65536
}

fn test_new_bounds_each_rule_isolated() {
	// cols rule only (rows valid, product small)
	for c in [0, -1, min_int, 513, max_int] {
		m := e_new(c, 1)
		assert m == 'cols out of range'
	}
	// rows rule only (cols valid, product small)
	for r in [0, -1, min_int, 257, max_int] {
		m := e_new(1, r)
		assert m == 'rows out of range'
	}
	// cell-count rule only: both factors individually valid
	for pair in [[512, 129], [257, 256], [512, 256]] {
		m := e_new(pair[0], pair[1])
		assert m == 'too many cells'
	}
	// inclusive boundaries all succeed
	for pair in [[1, 1], [512, 1], [1, 256], [512, 128], [256, 256], [255, 256]] {
		m := e_new(pair[0], pair[1])
		assert m == ''
	}
}

fn test_new_state_is_blank_clean_and_full_region() {
	g := mk(5, 3)
	assert g.cols() == 5
	assert g.rows() == 3
	assert g.top == 0
	assert g.bottom == 2
	h1 := must_spans(g)
	assert h1.len == 0
	for row in 0 .. 3 {
		for col in 0 .. 5 {
			h2 := must_cell(g, col, row)
			assert is_blank(h2)
		}
	}
}

fn closed_msgs(mut g Grid) []string {
	return [
		e_put(mut g, 0, 0, `a`),
		e_wide(mut g, 0, 0, `a`),
		e_clear(mut g, 0, 0, 1, 1),
		e_region(mut g, 0, 0),
		e_up(mut g, 1),
		e_down(mut g, 1),
		e_cell(g, 0, 0),
		e_diff(g, g),
		e_clean(mut g),
		e_spans(g),
	]
}

fn test_zero_value_fails_closed() {
	mut g := Grid{}
	assert g.cols() == 0
	assert g.rows() == 0
	msgs := closed_msgs(mut g)
	assert msgs.len == 10
	for m in msgs {
		assert m == not_ready
	}
	live := mk(2, 2)
	m := e_diff(live, g)
	assert m == 'previous grid is not initialized'
}

fn test_forged_json_fails_closed() {
	forged := [
		'{"initialized":true}',
		'{}',
		'{"cols":4,"rows":4}',
		'{"initialized":true,"ncols":3,"nrows":2,"top":0,"bottom":1}',
		'{"initialized":true,"ncols":3,"nrows":2,"cells":[],"dirty":[],"top":0,"bottom":1}',
		'{"initialized":true,"ncols":1,"nrows":1,"cells":[{"ch":65,"kind":1}],"dirty":[true],"top":0,"bottom":0}',
		'{"initialized":true,"ncols":2147483647,"nrows":2147483647,"top":-1,"bottom":2147483647}',
		'{"initialized":false,"unknown":[1,2,3],"nested":{"a":null}}',
	]
	mut decoded := 0
	for src in forged {
		mut g := json2.decode[Grid](src) or { continue }
		decoded++
		assert g.cols() == 0
		assert g.rows() == 0
		msgs := closed_msgs(mut g)
		assert msgs.len == 10
		for m in msgs {
			assert m == not_ready
		}
	}
	assert decoded == 8
}

fn test_json_array_input_is_error_or_closed() {
	mut g := json2.decode[Grid]('[1,2]') or { Grid{} }
	assert g.cols() == 0
	msgs := closed_msgs(mut g)
	assert msgs[0] == not_ready
}

fn test_json_encode_leaks_no_private_state() {
	mut g := mk(3, 2)
	g.put_cell(0, 0, `a`, 1, 2, 3)!
	enc := json2.encode(g)
	assert !enc.contains('cells')
	assert !enc.contains('ncols')
	back := json2.decode[Grid](enc) or { Grid{} }
	assert back.cols() == 0
}

fn test_put_cell_validation_each_rule_isolated() {
	mut g := mk(4, 3)
	g.put_cell(1, 1, `z`, 5, 6, 7)!
	before := view(g)
	for c in [-1, 4, min_int, max_int] {
		m := e_put(mut g, c, 0, `a`)
		assert m == 'column out of range'
	}
	for r in [-1, 3, min_int, max_int] {
		m := e_put(mut g, 0, r, `a`)
		assert m == 'row out of range'
	}
	m := e_put(mut g, 0, 0, 0)
	assert m == 'invalid character'
	h3 := view(g)
	assert h3 == before
	// corners are valid
	h4 := e_put(mut g, 0, 0, `a`)
	assert h4 == ''
	h5 := e_put(mut g, 3, 2, `b`)
	assert h5 == ''
	h6 := must_cell(g, 3, 2)
	assert h6.ch == `b`
}

fn test_put_cell_stores_every_field_and_marks_dirty() {
	mut g := mk(4, 3)
	g.put_cell(2, 1, `Q`, max_u32, u32(1) << 31, max_u16)!
	c := must_cell(g, 2, 1)
	assert c.ch == `Q`
	assert c.fg == max_u32
	assert c.bg == u32(1) << 31
	assert c.attrs == max_u16
	assert c.kind == .normal
	h7 := must_spans(g)
	assert h7 == [sp(1, 2, 3)]
	// rewriting an identical value still dirties the cell
	g.clear_dirty()!
	g.put_cell(2, 1, `Q`, max_u32, u32(1) << 31, max_u16)!
	h8 := must_spans(g)
	assert h8 == [sp(1, 2, 3)]
}

fn test_glyph_validation_boundaries() {
	good := [i64(0x20), 0x7e, 0xa0, 0xd7ff, 0xe000, 0x10ffff, 0x61b, 0x61d, 0x200d, 0x2010, 0x2029,
		0x202f, 0x2065, 0x206a, 0x4e2d, 0x1f600]
	for ch in good {
		mut g := mk(4, 1)
		mut h := mk(4, 1)
		h9 := e_put(mut g, 0, 0, ch)
		assert h9 == ''
		h10 := e_wide(mut h, 0, 0, ch)
		assert h10 == ''
	}
	bad := [i64(0), 1, 0x1f, 0x7f, 0x80, 0x9f, 0xd800, 0xdbff, 0xdc00, 0xdfff, 0x110000, i64(max_u32)]
	for ch in bad {
		mut g := mk(4, 1)
		mut h := mk(4, 1)
		m := e_put(mut g, 0, 0, ch)
		w := e_wide(mut h, 0, 0, ch)
		assert m == 'invalid character'
		assert w == 'invalid character'
		h11 := must_cell(g, 0, 0)
		assert is_blank(h11)
		h12 := must_cell(h, 1, 0)
		assert is_blank(h12)
	}
	// the 12 bidirectional controls
	bidi := [i64(0x61c), 0x200e, 0x200f, 0x202a, 0x202b, 0x202c, 0x202d, 0x202e, 0x2066, 0x2067,
		0x2068, 0x2069]
	assert bidi.len == 12
	for ch in bidi {
		mut g := mk(4, 1)
		mut h := mk(4, 1)
		m := e_put(mut g, 0, 0, ch)
		w := e_wide(mut h, 0, 0, ch)
		assert m == 'invalid character'
		assert w == 'invalid character'
	}
}

fn test_put_wide_layout_and_dirty() {
	mut g := mk(6, 2)
	g.put_wide(1, 0, `中`, 7, 8, 9)!
	lead := must_cell(g, 1, 0)
	cont := must_cell(g, 2, 0)
	assert lead.ch == `中`
	assert lead.kind == .wide_lead
	assert cont.ch == 0
	assert cont.kind == .wide_cont
	assert cont.fg == 7
	assert cont.bg == 8
	assert cont.attrs == 9
	h13 := must_cell(g, 0, 0)
	assert is_blank(h13)
	h14 := must_cell(g, 3, 0)
	assert is_blank(h14)
	h15 := must_spans(g)
	assert h15 == [sp(0, 1, 3)]
}

fn test_put_wide_validation_each_rule_isolated() {
	mut g := mk(6, 2)
	before := view(g)
	// col + 1 == cols is the only violated rule
	m := e_wide(mut g, 5, 0, `中`)
	assert m == 'wide glyph does not fit'
	for c in [-1, 6, min_int, max_int] {
		w := e_wide(mut g, c, 0, `中`)
		assert w == 'column out of range'
	}
	for r in [-1, 2, min_int, max_int] {
		w := e_wide(mut g, 0, r, `中`)
		assert w == 'row out of range'
	}
	bad := e_wide(mut g, 0, 0, 0)
	assert bad == 'invalid character'
	h16 := view(g)
	assert h16 == before
	h17 := e_wide(mut g, 4, 1, `中`)
	assert h17 == ''
	h18 := must_cell(g, 5, 1)
	assert h18.kind == .wide_cont
}

fn test_one_column_grid_rejects_every_wide_write() {
	mut g := mk(1, 2)
	h19 := e_wide(mut g, 0, 0, `中`)
	assert h19 == 'wide glyph does not fit'
	h20 := e_put(mut g, 0, 0, `a`)
	assert h20 == ''
}

fn test_put_cell_heals_wide_halves() {
	mut g := mk(6, 2)
	g.put_wide(1, 0, `中`, 7, 8, 9)!
	g.clear_dirty()!
	// overwrite the lead: the cont partner must be blanked and dirtied
	g.put_cell(1, 0, `a`, 0, 0, 0)!
	h21 := must_cell(g, 1, 0)
	assert h21.kind == .normal
	h22 := must_cell(g, 2, 0)
	assert is_blank(h22)
	h23 := must_spans(g)
	assert h23 == [sp(0, 1, 3)]
	// overwrite the cont: the lead partner must be blanked and dirtied
	g.put_wide(3, 0, `中`, 7, 8, 9)!
	g.clear_dirty()!
	g.put_cell(4, 0, `b`, 0, 0, 0)!
	h24 := must_cell(g, 3, 0)
	assert is_blank(h24)
	h25 := must_cell(g, 4, 0)
	assert h25.ch == `b`
	h26 := must_spans(g)
	assert h26 == [sp(0, 3, 5)]
}

fn test_put_wide_heals_overlapped_wide_glyphs() {
	mut g := mk(8, 1)
	g.put_wide(2, 0, `中`, 1, 1, 1)!
	g.clear_dirty()!
	// shifted right by one: the old lead at 2 loses its cont to the new lead at 3
	g.put_wide(3, 0, `文`, 2, 2, 2)!
	h27 := must_cell(g, 2, 0)
	assert is_blank(h27)
	h28 := must_cell(g, 3, 0)
	assert h28.kind == .wide_lead
	h29 := must_cell(g, 4, 0)
	assert h29.kind == .wide_cont
	h30 := must_spans(g)
	assert h30 == [sp(0, 2, 5)]
	// shifted left by one: old cont at 4 is orphaned and must be blanked
	g.clear_dirty()!
	g.put_wide(2, 0, `字`, 3, 3, 3)!
	h31 := must_cell(g, 2, 0)
	assert h31.kind == .wide_lead
	h32 := must_cell(g, 3, 0)
	assert h32.kind == .wide_cont
	h33 := must_cell(g, 4, 0)
	assert is_blank(h33)
	h34 := must_spans(g)
	assert h34 == [sp(0, 2, 5)]
	// a new wide glyph over the right half of one and left half of another
	g.put_wide(5, 0, `日`, 4, 4, 4)!
	g.clear_dirty()!
	g.put_wide(4, 0, `本`, 5, 5, 5)!
	h35 := must_cell(g, 2, 0)
	assert h35.kind == .wide_lead
	h36 := must_cell(g, 3, 0)
	assert h36.kind == .wide_cont
	h37 := must_cell(g, 4, 0)
	assert h37.kind == .wide_lead
	h38 := must_cell(g, 5, 0)
	assert h38.kind == .wide_cont
	h39 := must_cell(g, 6, 0)
	assert is_blank(h39)
}

fn test_put_wide_over_same_position_and_other_rows_untouched() {
	mut g := mk(4, 2)
	g.put_wide(0, 0, `中`, 1, 1, 1)!
	g.put_wide(0, 1, `文`, 1, 1, 1)!
	g.put_wide(0, 0, `字`, 2, 2, 2)!
	h40 := must_cell(g, 0, 0)
	assert h40.ch == `字`
	h41 := must_cell(g, 1, 0)
	assert h41.kind == .wide_cont
	h42 := must_cell(g, 0, 1)
	assert h42.ch == `文`
	h43 := must_cell(g, 1, 1)
	assert h43.kind == .wide_cont
}

fn test_clear_rect_validation_each_rule_isolated() {
	mut g := mk(5, 4)
	g.put_cell(2, 2, `x`, 0, 0, 0)!
	before := view(g)
	for c in [-1, 5, min_int, max_int] {
		m := e_clear(mut g, c, 0, 1, 1)
		assert m == 'column out of range'
	}
	for r in [-1, 4, min_int, max_int] {
		m := e_clear(mut g, 0, r, 1, 1)
		assert m == 'row out of range'
	}
	for w in [0, -1, min_int] {
		m := e_clear(mut g, 0, 0, w, 1)
		assert m == 'width below minimum'
	}
	for h in [0, -1, min_int] {
		m := e_clear(mut g, 0, 0, 1, h)
		assert m == 'height below minimum'
	}
	// extent rules: only the extent is wrong, origin and other extent valid
	for w in [6, max_int] {
		m := e_clear(mut g, 0, 0, w, 1)
		assert m == 'width exceeds grid'
	}
	m1 := e_clear(mut g, 4, 0, 2, 1)
	assert m1 == 'width exceeds grid'
	for h in [5, max_int] {
		m := e_clear(mut g, 0, 0, 1, h)
		assert m == 'height exceeds grid'
	}
	m2 := e_clear(mut g, 0, 3, 1, 2)
	assert m2 == 'height exceeds grid'
	h44 := view(g)
	assert h44 == before
	// exact fits succeed
	h45 := e_clear(mut g, 0, 0, 5, 4)
	assert h45 == ''
	h46 := e_clear(mut g, 4, 3, 1, 1)
	assert h46 == ''
}

fn test_clear_rect_blanks_and_dirties_exactly_the_rect() {
	mut g := mk(5, 4)
	for row in 0 .. 4 {
		for col in 0 .. 5 {
			g.put_cell(col, row, `k`, 1, 1, 1)!
		}
	}
	g.clear_dirty()!
	g.clear_rect(Rect{ col: 1, row: 1, width: 3, height: 2 })!
	for row in 0 .. 4 {
		for col in 0 .. 5 {
			inside := col >= 1 && col < 4 && row >= 1 && row < 3
			h47 := must_cell(g, col, row)
			assert is_blank(h47) == inside
		}
	}
	h48 := must_spans(g)
	assert h48 == [sp(1, 1, 4), sp(2, 1, 4)]
}

fn test_clear_rect_heals_wide_glyphs_cut_by_edges() {
	mut g := mk(6, 1)
	g.put_wide(1, 0, `中`, 1, 1, 1)!
	g.put_wide(4, 0, `文`, 1, 1, 1)!
	g.clear_dirty()!
	// left edge at col 2 cuts the glyph at 1..2; right edge ends at 4 cutting nothing
	g.clear_rect(Rect{ col: 2, row: 0, width: 2, height: 1 })!
	h49 := must_cell(g, 1, 0)
	assert is_blank(h49)
	h50 := must_cell(g, 4, 0)
	assert h50.kind == .wide_lead
	h51 := must_spans(g)
	assert h51 == [sp(0, 1, 4)]
	// right edge cuts the glyph at 4..5 from its lead side
	g.clear_dirty()!
	g.clear_rect(Rect{ col: 3, row: 0, width: 2, height: 1 })!
	h52 := must_cell(g, 5, 0)
	assert is_blank(h52)
	h53 := must_spans(g)
	assert h53 == [sp(0, 3, 6)]
}

fn test_scroll_region_validation_each_rule_isolated() {
	mut g := mk(3, 5)
	// top rule only: bottom in range and not below top
	for t in [-1, min_int] {
		m := e_region(mut g, t, 2)
		assert m == 'scroll top out of range'
	}
	// bottom rule only: top in range and not above bottom
	for b in [5, max_int] {
		m := e_region(mut g, 1, b)
		assert m == 'scroll bottom out of range'
	}
	// inversion rule only: both ends in range
	m_inv := e_region(mut g, 3, 2)
	assert m_inv == 'scroll region inverted'
	assert g.top == 0
	assert g.bottom == 4
	h54 := e_region(mut g, 2, 2)
	assert h54 == ''
	assert g.top == 2
	assert g.bottom == 2
	h55 := e_region(mut g, 0, 4)
	assert h55 == ''
	h56 := must_spans(g)
	assert h56.len == 0
}

fn fill_rows(mut g Grid, cols int, rows int) {
	for row in 0 .. rows {
		for col in 0 .. cols {
			g.put_cell(col, row, rune(0x41 + row), u32(col), 0, 0) or { panic('fill failed') }
		}
	}
}

fn test_scroll_up_moves_region_only() {
	mut g := mk(4, 5)
	fill_rows(mut g, 4, 5)
	g.put_wide(2, 2, `中`, 1, 1, 1)!
	g.set_scroll_region(1, 3)!
	g.clear_dirty()!
	g.scroll_up(1)!
	h57 := must_cell(g, 0, 0)
	assert h57.ch == `A`
	h58 := must_cell(g, 0, 1)
	assert h58.ch == `C`
	h59 := must_cell(g, 2, 1)
	assert h59.kind == .wide_lead
	h60 := must_cell(g, 3, 1)
	assert h60.kind == .wide_cont
	h61 := must_cell(g, 0, 2)
	assert h61.ch == `D`
	h62 := must_cell(g, 0, 3)
	assert is_blank(h62)
	h63 := must_cell(g, 0, 4)
	assert h63.ch == `E`
	h64 := must_spans(g)
	assert h64 == [sp(1, 0, 4), sp(2, 0, 4), sp(3, 0, 4)]
}

fn test_scroll_down_moves_region_only() {
	mut g := mk(4, 5)
	fill_rows(mut g, 4, 5)
	g.put_wide(2, 2, `中`, 1, 1, 1)!
	g.set_scroll_region(1, 3)!
	g.clear_dirty()!
	g.scroll_down(1)!
	h65 := must_cell(g, 0, 0)
	assert h65.ch == `A`
	h66 := must_cell(g, 0, 1)
	assert is_blank(h66)
	h67 := must_cell(g, 0, 2)
	assert h67.ch == `B`
	h68 := must_cell(g, 0, 3)
	assert h68.ch == `C`
	h69 := must_cell(g, 2, 3)
	assert h69.kind == .wide_lead
	h70 := must_cell(g, 3, 3)
	assert h70.kind == .wide_cont
	h71 := must_cell(g, 0, 4)
	assert h71.ch == `E`
	h72 := must_spans(g)
	assert h72 == [sp(1, 0, 4), sp(2, 0, 4), sp(3, 0, 4)]
}

fn test_scroll_by_multiple_and_full_region() {
	mut g := mk(2, 5)
	fill_rows(mut g, 2, 5)
	g.scroll_up(2)!
	h73 := must_cell(g, 0, 0)
	assert h73.ch == `C`
	h74 := must_cell(g, 0, 2)
	assert h74.ch == `E`
	h75 := must_cell(g, 0, 3)
	assert is_blank(h75)
	h76 := must_cell(g, 1, 4)
	assert is_blank(h76)
	fill_rows(mut g, 2, 5)
	g.scroll_down(3)!
	h77 := must_cell(g, 0, 0)
	assert is_blank(h77)
	h78 := must_cell(g, 0, 2)
	assert is_blank(h78)
	h79 := must_cell(g, 0, 3)
	assert h79.ch == `A`
	h80 := must_cell(g, 0, 4)
	assert h80.ch == `B`
	// lines equal to the region height blanks the whole region
	g.scroll_up(5)!
	for row in 0 .. 5 {
		h81 := must_cell(g, 0, row)
		assert is_blank(h81)
	}
}

fn test_scroll_validation_each_rule_isolated() {
	mut g := mk(3, 5)
	g.set_scroll_region(1, 3)!
	g.put_cell(0, 1, `a`, 0, 0, 0)!
	before := view(g)
	for n in [0, -1, min_int] {
		u := e_up(mut g, n)
		d := e_down(mut g, n)
		assert u == 'scroll lines below minimum'
		assert d == 'scroll lines below minimum'
	}
	// region height is 3, so 4 exceeds it while 5 (grid height) is also rejected
	for n in [4, 5, max_int] {
		u := e_up(mut g, n)
		d := e_down(mut g, n)
		assert u == 'scroll lines exceed region'
		assert d == 'scroll lines exceed region'
	}
	h82 := view(g)
	assert h82 == before
	h83 := e_up(mut g, 3)
	assert h83 == ''
	h84 := e_down(mut g, 1)
	assert h84 == ''
	// a one-row region accepts exactly one line
	g.set_scroll_region(2, 2)!
	m := e_up(mut g, 2)
	assert m == 'scroll lines exceed region'
	h85 := e_up(mut g, 1)
	assert h85 == ''
}

fn test_dirty_spans_order_and_coalescing() {
	mut g := mk(5, 3)
	g.put_cell(4, 2, `a`, 0, 0, 0)!
	g.put_cell(3, 0, `a`, 0, 0, 0)!
	g.put_cell(0, 0, `a`, 0, 0, 0)!
	g.put_cell(1, 0, `a`, 0, 0, 0)!
	g.put_cell(4, 0, `a`, 0, 0, 0)!
	g.put_cell(0, 1, `a`, 0, 0, 0)!
	// (3,0) and (4,0) coalesce; (4,0) and (0,1) do not cross the row break
	h86 := must_spans(g)
	assert h86 == [sp(0, 0, 2), sp(0, 3, 5), sp(1, 0, 1), sp(2, 4, 5)]
	g.clear_dirty()!
	h87 := must_spans(g)
	assert h87.len == 0
}

fn test_diff_from_reports_each_field_separately() {
	base := mk(6, 2)
	// ch only
	mut a := base
	a.put_cell(1, 0, `x`, 0, 0, 0)!
	h88 := must_diff(a, base)
	assert h88 == [sp(0, 1, 2)]
	// fg only
	mut b := base
	b.put_cell(2, 1, ` `, 9, 0, 0)!
	h89 := must_diff(b, base)
	assert h89 == [sp(1, 2, 3)]
	// bg only
	mut c := base
	c.put_cell(3, 1, ` `, 0, 9, 0)!
	h90 := must_diff(c, base)
	assert h90 == [sp(1, 3, 4)]
	// attrs only
	mut d := base
	d.put_cell(4, 0, ` `, 0, 0, 9)!
	h91 := must_diff(d, base)
	assert h91 == [sp(0, 4, 5)]
	// kind only at col 0: the narrow glyph and the wide lead share ch/fg/bg/attrs
	mut e := base
	e.put_cell(0, 0, `W`, 0, 0, 0)!
	mut f := e
	f.put_wide(0, 0, `W`, 0, 0, 0)!
	h92 := must_diff(f, e)
	assert h92 == [sp(0, 0, 2)]
}

fn test_diff_from_ignores_dirty_flags_and_rewrites() {
	mut a := mk(4, 2)
	a.put_cell(0, 0, `a`, 0, 0, 0)!
	mut b := a
	b.clear_dirty()!
	h93 := must_diff(b, a)
	assert h93.len == 0
	b.put_cell(0, 0, `a`, 0, 0, 0)!
	h94 := must_diff(b, a)
	assert h94.len == 0
	b.put_cell(1, 0, `b`, 0, 0, 0)!
	b.put_cell(2, 0, `c`, 0, 0, 0)!
	b.put_cell(3, 1, `d`, 0, 0, 0)!
	h95 := must_diff(b, a)
	assert h95 == [sp(0, 1, 3), sp(1, 3, 4)]
	h96 := must_diff(a, b)
	assert h96 == [sp(0, 1, 3), sp(1, 3, 4)]
}

fn test_diff_from_validation_each_rule_isolated() {
	live := mk(3, 2)
	zero := Grid{}
	m1 := e_diff(zero, live)
	assert m1 == not_ready
	m2 := e_diff(live, zero)
	assert m2 == 'previous grid is not initialized'
	m3 := e_diff(live, mk(4, 2))
	assert m3 == 'grid size mismatch'
	m4 := e_diff(live, mk(3, 3))
	assert m4 == 'grid size mismatch'
	m5 := e_diff(live, mk(3, 2))
	assert m5 == ''
}

fn test_reads_reject_out_of_range() {
	g := mk(3, 2)
	for c in [-1, 3, min_int, max_int] {
		m := e_cell(g, c, 0)
		assert m == 'column out of range'
	}
	for r in [-1, 2, min_int, max_int] {
		m := e_cell(g, 0, r)
		assert m == 'row out of range'
	}
	h97 := e_cell(g, 2, 1)
	assert h97 == ''
}

fn spare(g Grid) Grid {
	mut h := g
	mut cs := []Cell{cap: g.cells.len + 16}
	for c in g.cells {
		cs << c
	}
	mut ds := []bool{cap: g.dirty.len + 16}
	for d in g.dirty {
		ds << d
	}
	h.cells = cs
	h.dirty = ds
	return h
}

fn edit(mut g Grid, which int) {
	match which {
		0 { g.put_cell(0, 0, `Z`, 9, 9, 9) or { panic('edit') } }
		1 { g.put_wide(3, 1, `文`, 9, 9, 9) or { panic('edit') } }
		2 { g.clear_rect(Rect{ col: 0, row: 0, width: 6, height: 3 }) or { panic('edit') } }
		3 { g.scroll_up(1) or { panic('edit') } }
		4 { g.scroll_down(1) or { panic('edit') } }
		5 { g.clear_dirty() or { panic('edit') } }
		else { g.set_scroll_region(1, 2) or { panic('edit') } }
	}
}

fn partial_grid(with_spare bool) Grid {
	mut g := mk(6, 4)
	g.put_cell(0, 0, `a`, 1, 1, 1) or { panic('partial') }
	g.put_wide(2, 1, `中`, 2, 2, 2) or { panic('partial') }
	g.put_cell(5, 3, `b`, 3, 3, 3) or { panic('partial') }
	if with_spare {
		return spare(g)
	}
	return g
}

fn test_copy_on_write_isolation_from_both_sides() {
	for with_spare in [false, true] {
		for which in 0 .. 7 {
			// editing the copy leaves the original unchanged
			a := partial_grid(with_spare)
			before_a := view(a)
			mut b := a
			edit(mut b, which)
			h98 := view(a)
			assert h98 == before_a
			h99 := view(b)
			assert h99 != before_a
			// editing the original leaves the copy unchanged
			mut c := partial_grid(with_spare)
			d := c
			before_d := view(d)
			edit(mut c, which)
			h100 := view(d)
			assert h100 == before_d
		}
	}
}

// ---- seeded oracle: an independent matrix model of the whole grid ----

struct Rng {
mut:
	s u64
}

fn (mut r Rng) below(n int) int {
	r.s ^= r.s << 13
	r.s ^= r.s >> 7
	r.s ^= r.s << 17
	return int((r.s >> 11) % u64(n))
}

struct RCell {
mut:
	ch    i64
	fg    u32
	bg    u32
	attrs u16
	kind  int
}

struct Ref {
mut:
	cols   int
	rows   int
	m      [][]RCell
	d      [][]bool
	top    int
	bottom int
}

fn rblank() RCell {
	return RCell{
		ch: 0x20
	}
}

fn ref_new(cols int, rows int) Ref {
	mut m := [][]RCell{}
	mut d := [][]bool{}
	for _ in 0 .. rows {
		m << []RCell{len: cols, init: rblank()}
		d << []bool{len: cols}
	}
	return Ref{
		cols:   cols
		rows:   rows
		m:      m
		d:      d
		bottom: rows - 1
	}
}

fn (r Ref) copy() Ref {
	mut m := [][]RCell{}
	mut d := [][]bool{}
	for row in 0 .. r.rows {
		m << r.m[row].clone()
		d << r.d[row].clone()
	}
	return Ref{
		cols:   r.cols
		rows:   r.rows
		m:      m
		d:      d
		top:    r.top
		bottom: r.bottom
	}
}

fn ref_valid(ch i64) bool {
	// pairs of inclusive invalid ranges, written independently of the module
	bad := [i64(0), 0x1f, 0x7f, 0x9f, 0xd800, 0xdfff, 0x110000, i64(max_u32), 0x61c, 0x61c, 0x200e,
		0x200f, 0x202a, 0x202e, 0x2066, 0x2069]
	n := bad.len / 2
	for i in 0 .. n {
		if ch >= bad[2 * i] && ch <= bad[2 * i + 1] {
			return false
		}
	}
	return true
}

// repair blanks every half glyph whose partner is missing, which is the
// declarative form of "heal the partner of anything overwritten".
fn (mut r Ref) repair(row int) {
	cols := r.cols
	for col in 0 .. cols {
		k := r.m[row][col].kind
		orphan_lead := k == 1 && (col + 1 >= cols || r.m[row][col + 1].kind != 2)
		orphan_cont := k == 2 && (col == 0 || r.m[row][col - 1].kind != 1)
		if orphan_lead || orphan_cont {
			r.m[row][col] = rblank()
			r.d[row][col] = true
		}
	}
}

fn (mut r Ref) put(col int, row int, ch i64, fg u32, bg u32, attrs u16, wide bool) bool {
	if col < 0 || col >= r.cols || row < 0 || row >= r.rows || !ref_valid(ch) {
		return false
	}
	if wide && col + 1 >= r.cols {
		return false
	}
	r.m[row][col] = RCell{
		ch:    ch
		fg:    fg
		bg:    bg
		attrs: attrs
		kind:  if wide { 1 } else { 0 }
	}
	r.d[row][col] = true
	if wide {
		r.m[row][col + 1] = RCell{
			fg:    fg
			bg:    bg
			attrs: attrs
			kind:  2
		}
		r.d[row][col + 1] = true
	}
	r.repair(row)
	return true
}

fn (mut r Ref) clear(col int, row int, w int, h int) bool {
	if col < 0 || col >= r.cols || row < 0 || row >= r.rows || w < 1 || h < 1 || col + w > r.cols
		|| row + h > r.rows {
		return false
	}
	for y in row .. row + h {
		for x in col .. col + w {
			r.m[y][x] = rblank()
			r.d[y][x] = true
		}
		r.repair(y)
	}
	return true
}

fn (mut r Ref) region(top int, bottom int) bool {
	if top < 0 || bottom >= r.rows || top > bottom {
		return false
	}
	r.top = top
	r.bottom = bottom
	return true
}

// scroll builds a fresh matrix: dir -1 scrolls up, +1 scrolls down.
fn (mut r Ref) scroll(lines int, dir int) bool {
	if lines < 1 || lines > r.bottom - r.top + 1 {
		return false
	}
	old := r.copy()
	for y in r.top .. r.bottom + 1 {
		src := y - dir * lines
		if src >= r.top && src <= r.bottom {
			r.m[y] = old.m[src].clone()
		} else {
			r.m[y] = []RCell{len: r.cols, init: rblank()}
		}
		r.d[y] = []bool{len: r.cols, init: true}
	}
	return true
}

fn (mut r Ref) clean() {
	for y in 0 .. r.rows {
		r.d[y] = []bool{len: r.cols}
	}
}

fn ref_spans(mask [][]bool) []DirtySpan {
	mut out := []DirtySpan{}
	nrows := mask.len
	for y in 0 .. nrows {
		ncols := mask[y].len
		mut x := 0
		for x < ncols {
			if !mask[y][x] {
				x++
				continue
			}
			mut e := x + 1
			for e < ncols && mask[y][e] {
				e++
			}
			out << sp(y, x, e)
			x = e
		}
	}
	return out
}

fn (r Ref) diff(p Ref) []DirtySpan {
	mut mask := [][]bool{}
	for y in 0 .. r.rows {
		mut line := []bool{}
		for x in 0 .. r.cols {
			a := r.m[y][x]
			b := p.m[y][x]
			line << (a.ch != b.ch || a.fg != b.fg || a.bg != b.bg || a.attrs != b.attrs
				|| a.kind != b.kind)
		}
		mask << line
	}
	return ref_spans(mask)
}

fn same_cells(g Grid, r Ref, step int) {
	for y in 0 .. r.rows {
		for x in 0 .. r.cols {
			c := must_cell(g, x, y)
			e := r.m[y][x]
			assert i64(u32(c.ch)) == e.ch, 'ch step ${step} ${x},${y}'
			assert c.fg == e.fg, 'fg step ${step}'
			assert c.bg == e.bg, 'bg step ${step}'
			assert c.attrs == e.attrs, 'attrs step ${step}'
			assert int(c.kind) == e.kind, 'kind step ${step} ${x},${y}'
		}
	}
}

// pairing checks the wide invariant straight from the public reader.
fn pairing(g Grid, step int) {
	cols := g.cols()
	rows := g.rows()
	for y in 0 .. rows {
		for x in 0 .. cols {
			k := must_cell(g, x, y).kind
			if k == .wide_lead {
				assert x + 1 < cols, 'lead at edge step ${step}'
				h101 := must_cell(g, x + 1, y)
				assert h101.kind == .wide_cont, 'lead w/o cont step ${step}'
			} else if k == .wide_cont {
				assert x > 0, 'cont at col 0 step ${step}'
				h102 := must_cell(g, x - 1, y)
				assert h102.kind == .wide_lead, 'cont w/o lead step ${step}'
				h103 := must_cell(g, x, y)
				assert h103.ch == 0, 'cont ch step ${step}'
			}
		}
	}
}

fn same_spans(got []DirtySpan, want []DirtySpan, step int) {
	assert got.len == want.len, 'span count step ${step}'
	n := got.len
	for i in 0 .. n {
		assert got[i] == want[i], 'span ${i} step ${step}'
	}
}

fn pick_ch(mut rng Rng) i64 {
	pool := [i64(0x61), 0xe9, 0x4e2d, 0x1f600, 0x20, 0x41, 0x42, 0x43, 0, 0x1f, 0x7f, 0x85, 0xd800,
		0x110000, 0x202e, 0x61c, i64(max_u32)]
	return pool[rng.below(pool.len)]
}

fn run_oracle(seed u64, cols int, rows int, steps int) []int {
	mut rng := Rng{
		s: seed
	}
	mut g := mk(cols, rows)
	mut r := ref_new(cols, rows)
	mut snap := g
	mut rsnap := r.copy()
	mut ok_counts := []int{len: 9}
	col_n := cols + 3
	row_n := rows + 3
	ext_n := cols + 2
	hgt_n := rows + 2
	for step in 0 .. steps {
		op := rng.below(100)
		if op < 45 {
			wide := op >= 25
			col := rng.below(col_n) - 1
			row := rng.below(row_n) - 1
			ch := pick_ch(mut rng)
			fg := u32(rng.below(3))
			bg := u32(rng.below(3))
			attrs := u16(rng.below(3))
			want := r.put(col, row, ch, fg, bg, attrs, wide)
			mut ok := true
			if wide {
				g.put_wide(col, row, rune(ch), fg, bg, attrs) or { ok = false }
			} else {
				g.put_cell(col, row, rune(ch), fg, bg, attrs) or { ok = false }
			}
			assert ok == want, 'put ok step ${step}'
			if ok {
				idx := if wide { 1 } else { 0 }
				ok_counts[idx]++
			}
		} else if op < 62 {
			col := rng.below(col_n) - 1
			row := rng.below(row_n) - 1
			w := rng.below(ext_n)
			h := rng.below(hgt_n)
			want := r.clear(col, row, w, h)
			mut ok := true
			g.clear_rect(Rect{ col: col, row: row, width: w, height: h }) or { ok = false }
			assert ok == want, 'clear ok step ${step}'
			if ok {
				ok_counts[2]++
			}
		} else if op < 70 {
			top := rng.below(row_n) - 1
			bottom := rng.below(row_n) - 1
			want := r.region(top, bottom)
			mut ok := true
			g.set_scroll_region(top, bottom) or { ok = false }
			assert ok == want, 'region ok step ${step}'
			if ok {
				ok_counts[3]++
			}
		} else if op < 86 {
			up := op < 78
			lines := rng.below(hgt_n)
			want := r.scroll(lines, if up { -1 } else { 1 })
			mut ok := true
			if up {
				g.scroll_up(lines) or { ok = false }
			} else {
				g.scroll_down(lines) or { ok = false }
			}
			assert ok == want, 'scroll ok step ${step}'
			if ok {
				idx := if up { 4 } else { 5 }
				ok_counts[idx]++
			}
		} else if op < 90 {
			g.clear_dirty() or { panic('clear_dirty failed') }
			r.clean()
			ok_counts[6]++
		} else if op < 94 {
			snap = g
			rsnap = r.copy()
			ok_counts[7]++
		} else {
			same_spans(must_diff(g, snap), r.diff(rsnap), step)
			same_cells(snap, rsnap, step)
			ok_counts[8]++
		}
		same_cells(g, r, step)
		pairing(g, step)
		same_spans(must_spans(g), ref_spans(r.d), step)
		assert g.top == r.top && g.bottom == r.bottom, 'region step ${step}'
	}
	return ok_counts
}

fn test_random_oracle_matches_matrix_model() {
	counts := run_oracle(88172645, 9, 6, 4000)
	for i in 0 .. 9 {
		assert counts[i] >= 25, 'op ${i} coverage ${counts[i]}'
	}
}

fn test_random_oracle_narrow_grids() {
	// a 1-column grid can never hold a wide glyph; a 2-column grid barely can
	one := run_oracle(2463534242, 1, 4, 3000)
	assert one[1] == 0
	two := run_oracle(1234567891, 2, 3, 3000)
	assert two[1] >= 20
	assert two[2] >= 10
	assert two[4] >= 20
}

fn test_wide_overwrites_two_pairs_at_grid_limit() {
	mut g := mk(512, 128)
	g.put_wide(508, 127, `中`, 1, 2, 3)!
	g.put_wide(510, 127, `文`, 4, 5, 6)!
	g.clear_dirty()!
	before := g
	g.put_wide(509, 127, `字`, 7, 8, 9)!
	assert is_blank(must_cell(g, 508, 127))
	assert is_blank(must_cell(g, 511, 127))
	lead := must_cell(g, 509, 127)
	cont := must_cell(g, 510, 127)
	assert lead.kind == .wide_lead && lead.ch == `字`
	assert cont.kind == .wide_cont && cont.ch == 0
	assert cont.fg == 7 && cont.bg == 8 && cont.attrs == 9
	assert must_spans(g) == [sp(127, 508, 512)]
	assert must_diff(g, before) == [sp(127, 508, 512)]
	assert must_spans(before).len == 0
}
