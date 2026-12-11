module dashgrid

import x.json2

// ---------------------------------------------------------------- helpers

const e_init = 'dashgrid: grid not initialized'
const e_id = 'dashgrid: invalid id'
const e_locked_hit = 'dashgrid: blocked by locked item'
const e_past_rows = 'dashgrid: pushed past max_rows'

fn mk(cols int, rows int, cap int) Grid {
	return new(Options{ cols: cols, max_rows: rows, max_items: cap }) or { panic('new failed') }
}

fn sp(id string, col int, row int, cs int, rs int) ItemSpec {
	return ItemSpec{ id: id, col: col, row: row, col_span: cs, row_span: rs }
}

fn spl(id string, col int, row int, cs int, rs int) ItemSpec {
	return ItemSpec{ id: id, col: col, row: row, col_span: cs, row_span: rs, locked: true }
}

// The e_* helpers return the error text, or '' on success, so asserts never
// contain a mutating or error-returning call.
fn e_add(mut g Grid, s ItemSpec) string {
	g.add(s) or { return err.msg() }
	return ''
}

fn e_auto(mut g Grid, id string, cs int, rs int, locked bool) (Item, string) {
	it := g.place_auto(id, cs, rs, locked) or { return Item{}, err.msg() }
	return it, ''
}

fn e_move(mut g Grid, id string, col int, row int) string {
	g.move(id, col, row) or { return err.msg() }
	return ''
}

fn e_resize(mut g Grid, id string, cs int, rs int) string {
	g.resize(id, cs, rs) or { return err.msg() }
	return ''
}

fn e_lock(mut g Grid, id string, locked bool) string {
	g.set_locked(id, locked) or { return err.msg() }
	return ''
}

fn e_remove(mut g Grid, id string) (bool, string) {
	existed := g.remove(id) or { return false, err.msg() }
	return existed, ''
}

fn auto_msg(mut g Grid, id string) string {
	_, msg := e_auto(mut g, id, 1, 1, false)
	return msg
}

fn remove_msg(mut g Grid, id string) string {
	_, msg := e_remove(mut g, id)
	return msg
}

fn e_compact(mut g Grid) string {
	g.compact() or { return err.msg() }
	return ''
}

fn e_clear(mut g Grid) string {
	g.clear() or { return err.msg() }
	return ''
}

fn e_item(g Grid, id string) string {
	g.item_by_id(id) or { return err.msg() }
	return ''
}

fn e_layout(g Grid, m Metrics) string {
	g.layout(m) or { return err.msg() }
	return ''
}

fn e_cell(g Grid, m Metrics, x int, y int) string {
	g.pixel_to_cell(m, x, y) or { return err.msg() }
	return ''
}

fn show(items []Item) string {
	mut parts := []string{}
	for it in items {
		mark := if it.locked { 'L' } else { '' }
		parts << '${it.id}@${it.col},${it.row}+${it.col_span}x${it.row_span}${mark}'
	}
	return parts.join(' ')
}

fn hit_id(items []LayoutItem, x int, y int) string {
	return hit_test(items, x, y) or { '' }
}

fn cell_at(g Grid, m Metrics, x int, y int) CellPos {
	return g.pixel_to_cell(m, x, y) or { panic('metrics must be valid') }
}

// expect keeps error-returning and mutating calls out of assert expressions.
fn expect(got string, want string) {
	assert got == want
}

fn cp_str(cp int) string {
	return rune(cp).str()
}

// ------------------------------------------------------------- construction

fn test_options_defaults_and_bounds() {
	d := Options{}
	assert d.cols == default_cols
	assert d.max_rows == default_max_rows
	assert d.max_items == default_max_items
	g := new(Options{}) or { panic('defaults must be valid') }
	assert g.len() == 0
	lo := new(Options{ cols: 1, max_rows: 1, max_items: 1 }) or { panic('minimums must be valid') }
	assert lo.len() == 0
	hi := new(Options{
		cols:      max_cols_limit
		max_rows:  max_rows_limit
		max_items: max_items_limit
	}) or { panic('maximums must be valid') }
	assert hi.len() == 0
}

fn test_options_each_rule_alone() {
	mut msgs := []string{}
	for bad in [0, -1, 65, min_int, max_int] {
		new(Options{ cols: bad }) or { msgs << err.msg() }
	}
	for bad in [0, -1, 1025, min_int, max_int] {
		new(Options{ max_rows: bad }) or { msgs << err.msg() }
	}
	for bad in [0, -1, 257, min_int, max_int] {
		new(Options{ max_items: bad }) or { msgs << err.msg() }
	}
	assert msgs.len == 15
	for i in 0 .. 5 {
		assert msgs[i] == 'dashgrid: cols out of range'
		assert msgs[5 + i] == 'dashgrid: max_rows out of range'
		assert msgs[10 + i] == 'dashgrid: max_items out of range'
	}
}

fn test_zero_value_fails_closed() {
	mut g := Grid{}
	m := Metrics{
		total_width: 100
		row_height:  10
	}
	expect(e_add(mut g, sp('a', 0, 0, 1, 1)), e_init)
	it, msg := e_auto(mut g, 'a', 1, 1, false)
	assert it.id == '' && msg == e_init
	expect(e_move(mut g, 'a', 0, 0), e_init)
	expect(e_resize(mut g, 'a', 1, 1), e_init)
	expect(e_lock(mut g, 'a', true), e_init)
	existed, rmsg := e_remove(mut g, 'a')
	assert !existed && rmsg == e_init
	expect(e_compact(mut g), e_init)
	expect(e_clear(mut g), e_init)
	expect(e_item(g, 'a'), e_init)
	expect(e_layout(g, m), e_init)
	expect(e_cell(g, m, 0, 0), e_init)
	assert g.len() == 0
	assert g.used_rows() == 0
	assert g.items().len == 0
}

fn test_forged_json_fails_closed() {
	inputs := ['{"initialized":true}', '{}', '{"cols":12,"max_rows":8,"max_items":4,"data":[]}',
		'{"initialized":true,"cols":12,"max_rows":8,"max_items":4}', '[1,2]']
	mut decoded := 0
	mut rejected := 0
	for s in inputs {
		mut g := json2.decode[Grid](s) or {
			rejected++
			continue
		}
		decoded++
		assert !g.initialized
		expect(e_add(mut g, sp('a', 0, 0, 1, 1)), e_init)
		expect(e_clear(mut g), e_init)
		assert g.len() == 0
	}
	assert decoded == 4
	assert rejected == 1
	live := mk(4, 4, 4)
	back := json2.decode[Grid](json2.encode(live)) or { panic('encoded grid must decode') }
	assert !back.initialized
}

// --------------------------------------------------------------------- ids

fn test_id_length_rule_alone() {
	mut g := mk(4, 4, 8)
	expect(e_add(mut g, sp('x'.repeat(max_id_bytes), 0, 0, 1, 1)), '')
	expect(e_add(mut g, sp('x'.repeat(max_id_bytes + 1), 1, 0, 1, 1)), e_id)
	expect(e_add(mut g, sp('', 1, 0, 1, 1)), e_id)
	expect(e_add(mut g, sp(cp_str(0xe9).repeat(32), 1, 0, 1, 1)), '')
	expect(e_add(mut g, sp(cp_str(0xe9).repeat(33), 2, 0, 1, 1)), e_id)
	assert g.len() == 2
}

fn test_id_banned_code_points() {
	mut banned_cps := [0x00, 0x09, 0x0a, 0x0d, 0x1f, 0x20, 0x7f, 0x80, 0x85, 0x9f, 0xa0, 0x1680]
	for cp in 0x2000 .. 0x200b {
		banned_cps << cp
	}
	banned_cps << [0x2028, 0x2029, 0x202f, 0x205f, 0x3000, 0x061c, 0x200e, 0x200f]
	for cp in 0x202a .. 0x202f {
		banned_cps << cp
	}
	for cp in 0x2066 .. 0x206a {
		banned_cps << cp
	}
	mut g := mk(8, 8, 64)
	for cp in banned_cps {
		expect(e_add(mut g, sp('a' + cp_str(cp) + 'b', 0, 0, 1, 1)), e_id)
		expect(e_add(mut g, sp(cp_str(cp), 0, 0, 1, 1)), e_id)
	}
	assert g.len() == 0
	allowed := [0x21, 0x7e, 0xa1, 0x061b, 0x061d, 0x167f, 0x1681, 0x200b, 0x200c, 0x200d, 0x2010,
		0x2030, 0x205e, 0x2060, 0x2065, 0x206a, 0x3001, 0xe000, 0xd7ff, 0xfffe, 0x1f600, 0x10ffff]
	for i, cp in allowed {
		expect(e_add(mut g, sp('a' + cp_str(cp), i % 8, i / 8, 1, 1)), '')
	}
	assert g.len() == allowed.len
}

fn test_id_malformed_utf8() {
	bad := [[u8(0xff)], [u8(0xc0), 0x80], [u8(0xc1), 0xbf], [u8(0x80)], [u8(0xbf)], [u8(0xc3),
		0x28], [u8(0xc3)], [u8(0xe0), 0x80, 0x80], [u8(0xe0), 0x9f, 0xbf], [u8(0xe2), 0x82],
		[u8(0xe2), 0x28, 0xa1], [u8(0xed), 0xa0, 0x80], [u8(0xed), 0xbf, 0xbf],
		[u8(0xf0), 0x80, 0x80, 0x80], [u8(0xf0), 0x8f, 0xbf, 0xbf], [u8(0xf0), 0x9f, 0x98],
		[u8(0xf4), 0x90, 0x80, 0x80], [u8(0xf5), 0x80, 0x80, 0x80], [u8(0xf8), 0x88, 0x80, 0x80,
			0x80]]
	mut g := mk(4, 4, 8)
	for b in bad {
		expect(e_add(mut g, sp(b.bytestr(), 0, 0, 1, 1)), e_id)
		expect(e_add(mut g, sp('a' + b.bytestr(), 0, 0, 1, 1)), e_id)
	}
	assert g.len() == 0
	good := [[u8(0xc2), 0xa1], [u8(0xdf), 0xbf], [u8(0xe0), 0xa0, 0x80], [u8(0xed), 0x9f, 0xbf],
		[u8(0xee), 0x80, 0x80], [u8(0xf0), 0x90, 0x80, 0x80], [u8(0xf4), 0x8f, 0xbf, 0xbf]]
	for i, b in good {
		expect(e_add(mut g, sp(b.bytestr(), i % 4, i / 4, 1, 1)), '')
	}
	assert g.len() == good.len
}

fn test_every_id_taking_call_validates_before_lookup() {
	mut g := mk(4, 4, 8)
	expect(e_add(mut g, sp('a', 0, 0, 1, 1)), '')
	expect(e_move(mut g, '', 0, 0), e_id)
	expect(e_move(mut g, 'a b', 0, 0), e_id)
	expect(e_resize(mut g, 'a' + cp_str(0x2067), 1, 1), e_id)
	expect(e_lock(mut g, '\u0085', true), e_id)
	existed, msg := e_remove(mut g, 'a\tb')
	assert !existed && msg == e_id
	expect(e_item(g, ''), e_id)
	it, amsg := e_auto(mut g, 'a b', 1, 1, false)
	assert it.id == '' && amsg == e_id
	missing, mmsg := e_remove(mut g, 'zz')
	assert !missing && mmsg == ''
	assert g.len() == 1
}

// ------------------------------------------------------------------ bounds

fn test_rect_rules_each_alone() {
	mut g := mk(6, 10, 4)
	for c in [[-1, 0, 1, 1], [6, 0, 1, 1], [8, 0, 1, 1]] {
		expect(e_add(mut g, sp('a', c[0], c[1], c[2], c[3])), 'dashgrid: col out of range')
	}
	for c in [[0, -1, 1, 1], [0, 10, 1, 1], [0, 12, 1, 1]] {
		expect(e_add(mut g, sp('a', c[0], c[1], c[2], c[3])), 'dashgrid: row out of range')
	}
	for c in [[0, 0, 0, 1], [0, 0, -1, 1], [0, 0, 7, 1], [1, 0, 6, 1], [5, 0, 2, 1],
		[0, 0, min_int, 1], [0, 0, max_int, 1], [5, 0, max_int, 1]] {
		expect(e_add(mut g, sp('a', c[0], c[1], c[2], c[3])), 'dashgrid: col_span out of range')
	}
	for c in [[0, 0, 1, 0], [0, 0, 1, -1], [0, 0, 1, 11], [0, 1, 1, 10], [0, 9, 1, 2],
		[0, 0, 1, min_int], [0, 0, 1, max_int], [0, 9, 1, max_int]] {
		expect(e_add(mut g, sp('a', c[0], c[1], c[2], c[3])), 'dashgrid: row_span out of range')
	}
	assert g.len() == 0
	expect(e_add(mut g, sp('a', 5, 9, 1, 1)), '')
	expect(e_add(mut g, sp('b', 0, 0, 6, 9)), '')
	expect(e_add(mut g, sp('c', 0, 9, 5, 1)), '')
	assert g.len() == 3
}

// Extreme ints break more than one relative rule at once, so these only pin
// the first failing rule and prove nothing overflows on either int width.
fn test_extreme_ints_stop_at_the_first_rule() {
	mut g := mk(6, 10, 4)
	expect(e_add(mut g, sp('a', min_int, 0, 1, 1)), 'dashgrid: col out of range')
	expect(e_add(mut g, sp('a', max_int, 0, 1, 1)), 'dashgrid: col out of range')
	expect(e_add(mut g, sp('a', 0, min_int, 1, 1)), 'dashgrid: row out of range')
	expect(e_add(mut g, sp('a', 0, max_int, 1, 1)), 'dashgrid: row out of range')
	expect(e_add(mut g, sp('a', min_int, min_int, min_int, min_int)), 'dashgrid: col out of range')
	expect(e_add(mut g, sp('a', 0, 0, max_int, max_int)), 'dashgrid: col_span out of range')
	expect(e_add(mut g, sp('a', 0, 0, 1, min_int)), 'dashgrid: row_span out of range')
	expect(e_move(mut g, 'a', 0, 0), 'dashgrid: unknown id')
	assert g.len() == 0
	expect(e_add(mut g, sp('a', 0, 0, 1, 1)), '')
	expect(e_move(mut g, 'a', max_int, max_int), 'dashgrid: col out of range')
	expect(e_move(mut g, 'a', min_int, 0), 'dashgrid: col out of range')
	expect(e_resize(mut g, 'a', max_int, max_int), 'dashgrid: col_span out of range')
	expect(e_resize(mut g, 'a', min_int, 1), 'dashgrid: col_span out of range')
	expect(e_resize(mut g, 'a', 1, max_int), 'dashgrid: row_span out of range')
	_, msg := e_auto(mut g, 'b', max_int, min_int, false)
	assert msg == 'dashgrid: col_span out of range'
	assert show(g.items()) == 'a@0,0+1x1'
	m := Metrics{
		total_width: 100
		row_height:  10
	}
	expect(e_layout(g, Metrics{ ...m, origin_x: min_int }), 'dashgrid: origin out of range')
	expect(e_layout(g, Metrics{ ...m, origin_y: max_int }), 'dashgrid: origin out of range')
	expect(e_layout(g, Metrics{ ...m, total_width: min_int }), 'dashgrid: total_width out of range')
	expect(e_layout(g, Metrics{ ...m, total_width: max_int }), 'dashgrid: total_width out of range')
	expect(e_layout(g, Metrics{ ...m, row_height: min_int }), 'dashgrid: row_height out of range')
	expect(e_layout(g, Metrics{ ...m, row_height: max_int }), 'dashgrid: row_height out of range')
	expect(e_layout(g, Metrics{ ...m, gap_x: max_int }), 'dashgrid: gap out of range')
	expect(e_layout(g, Metrics{ ...m, gap_y: min_int }), 'dashgrid: gap out of range')
	expect(e_cell(g, Metrics{ ...m, gap_x: max_int }, 0, 0), 'dashgrid: gap out of range')
}

fn test_duplicate_and_capacity_alone() {
	mut g := mk(4, 4, 2)
	expect(e_add(mut g, sp('a', 0, 0, 1, 1)), '')
	expect(e_add(mut g, sp('a', 1, 0, 1, 1)), 'dashgrid: duplicate id')
	expect(e_add(mut g, sp('b', 1, 0, 1, 1)), '')
	expect(e_add(mut g, sp('c', 2, 0, 1, 1)), 'dashgrid: grid is full')
	_, amsg := e_auto(mut g, 'c', 1, 1, false)
	assert amsg == 'dashgrid: grid is full'
	_, dmsg := e_auto(mut g, 'b', 1, 1, false)
	assert dmsg == 'dashgrid: duplicate id'
	assert g.len() == 2
}

fn test_limits_at_their_exact_upper_bound() {
	mut g := mk(max_cols_limit, max_rows_limit, max_items_limit)
	for i in 0 .. max_items_limit {
		expect(auto_msg(mut g, 'i${i}'), '')
	}
	assert g.len() == max_items_limit
	expect(auto_msg(mut g, 'extra'), 'dashgrid: grid is full')
	existed, msg := e_remove(mut g, 'i0')
	assert existed && msg == ''
	expect(e_add(mut g, sp('corner', max_cols_limit - 1, max_rows_limit - 1, 1, 1)), '')
	m := Metrics{
		total_width: max_px_coord
		row_height:  4096
		gap_y:       256
	}
	lay := g.layout(m) or { panic('layout of the largest grid') }
	corner := lay.filter(it.id == 'corner')[0]
	assert corner.rect.y == (max_rows_limit - 1) * (4096 + 256)
	assert corner.rect.x + corner.rect.width == max_px_coord
}

// ----------------------------------------------------------------- push down

fn test_push_down_simple_and_cascade() {
	mut g := mk(4, 12, 8)
	expect(e_add(mut g, sp('a', 0, 0, 2, 2)), '')
	expect(e_add(mut g, sp('b', 0, 2, 2, 2)), '')
	expect(e_add(mut g, sp('c', 0, 4, 2, 2)), '')
	expect(e_add(mut g, sp('d', 2, 0, 2, 1)), '')
	expect(e_add(mut g, sp('x', 0, 0, 2, 2)), '')
	assert show(g.items()) == 'x@0,0+2x2 d@2,0+2x1 a@0,2+2x2 b@0,4+2x2 c@0,6+2x2'
	assert g.used_rows() == 8
}

fn test_push_down_tie_break_is_canonical_order() {
	mut g := mk(4, 12, 8)
	expect(e_add(mut g, sp('j2', 0, 2, 2, 2)), '')
	expect(e_add(mut g, sp('j1', 0, 0, 2, 2)), '')
	expect(e_add(mut g, sp('m', 0, 1, 2, 2)), '')
	assert show(g.items()) == 'm@0,1+2x2 j1@0,3+2x2 j2@0,5+2x2'
}

fn test_push_down_refusals_are_atomic() {
	mut g := mk(4, 6, 8)
	expect(e_add(mut g, sp('a', 0, 0, 2, 2)), '')
	expect(e_add(mut g, sp('b', 0, 2, 2, 2)), '')
	expect(e_add(mut g, sp('c', 0, 4, 2, 2)), '')
	before := show(g.items())
	expect(e_add(mut g, sp('x', 0, 0, 2, 2)), e_past_rows)
	assert show(g.items()) == before
	expect(e_move(mut g, 'c', 0, 1), e_past_rows)
	expect(e_resize(mut g, 'a', 2, 3), e_past_rows)
	assert show(g.items()) == before

	mut h := mk(4, 12, 8)
	expect(e_add(mut h, sp('a', 0, 0, 2, 2)), '')
	expect(e_add(mut h, spl('l', 0, 2, 2, 2)), '')
	hb := show(h.items())
	expect(e_add(mut h, sp('x', 0, 0, 2, 2)), e_locked_hit)
	expect(e_add(mut h, sp('y', 1, 2, 2, 1)), e_locked_hit)
	expect(e_move(mut h, 'a', 0, 1), e_locked_hit)
	expect(e_resize(mut h, 'a', 2, 3), e_locked_hit)
	assert show(h.items()) == hb
	expect(e_add(mut h, spl('z', 0, 0, 2, 2)), e_locked_hit)
	assert show(h.items()) == hb
}

fn test_cascade_meets_colliders_in_canonical_order() {
	// w1 and w4 both land on row 7; in storage order w4 would be checked before the locked w2.
	mut g := mk(2, 9, 8)
	expect(e_add(mut g, sp('w0', 1, 0, 1, 1)), '')
	expect(e_add(mut g, sp('w1', 0, 3, 2, 2)), '')
	expect(e_add(mut g, sp('w4', 1, 5, 1, 1)), '')
	expect(e_add(mut g, spl('w2', 0, 7, 2, 2)), '')
	before := show(g.items())
	expect(e_add(mut g, sp('n', 0, 4, 2, 3)), e_locked_hit)
	assert show(g.items()) == before
}

fn test_requeued_item_uses_current_row() {
	// a pushes c onto the locked item at row 3; b pushes c on to row 4 before c's turn.
	mut g := mk(2, 6, 8)
	expect(e_add(mut g, sp('a', 0, 0, 1, 1)), '')
	expect(e_add(mut g, sp('b', 1, 0, 1, 2)), '')
	expect(e_add(mut g, sp('c', 0, 2, 2, 1)), '')
	expect(e_add(mut g, spl('lock', 0, 3, 1, 1)), '')
	expect(e_add(mut g, sp('m', 0, 0, 2, 2)), '')
	assert show(g.items()) == 'm@0,0+2x2 a@0,2+1x1 b@1,2+1x2 lock@0,3+1x1L c@0,4+2x1'
}

fn test_locked_mover_pushes_unlocked_items() {
	mut g := mk(4, 12, 8)
	expect(e_add(mut g, sp('a', 0, 0, 2, 2)), '')
	expect(e_add(mut g, spl('l', 1, 1, 2, 2)), '')
	assert show(g.items()) == 'l@1,1+2x2L a@0,3+2x2'
}

fn test_move_resize_lock_rules() {
	mut g := mk(4, 6, 8)
	expect(e_add(mut g, sp('a', 0, 0, 2, 2)), '')
	expect(e_add(mut g, sp('b', 2, 0, 2, 2)), '')
	expect(e_move(mut g, 'a', 1, 0), '')
	assert show(g.items()) == 'a@1,0+2x2 b@2,2+2x2'
	expect(e_resize(mut g, 'a', 3, 1), '')
	assert show(g.items()) == 'a@1,0+3x1 b@2,2+2x2'
	expect(e_move(mut g, 'a', 2, 0), 'dashgrid: col_span out of range')
	expect(e_move(mut g, 'a', 0, 6), 'dashgrid: row out of range')
	expect(e_resize(mut g, 'a', 0, 1), 'dashgrid: col_span out of range')
	expect(e_resize(mut g, 'a', 1, 0), 'dashgrid: row_span out of range')
	expect(e_move(mut g, 'nope', 0, 0), 'dashgrid: unknown id')
	expect(e_resize(mut g, 'nope', 1, 1), 'dashgrid: unknown id')
	expect(e_lock(mut g, 'nope', true), 'dashgrid: unknown id')
	expect(e_lock(mut g, 'a', true), '')
	before := show(g.items())
	expect(e_move(mut g, 'a', 0, 3), 'dashgrid: item is locked')
	expect(e_resize(mut g, 'a', 1, 1), 'dashgrid: item is locked')
	assert show(g.items()) == before
	expect(e_lock(mut g, 'a', false), '')
	expect(e_move(mut g, 'a', 0, 3), '')
	got := g.item_by_id('a') or { panic('a must exist') }
	assert got.col == 0 && got.row == 3 && !got.locked
	expect(e_item(g, 'zz'), 'dashgrid: unknown id')
}

fn test_place_auto_first_fit() {
	mut g := mk(4, 4, 8)
	a, e1 := e_auto(mut g, 'a', 2, 2, false)
	assert e1 == '' && a.col == 0 && a.row == 0
	b, e2 := e_auto(mut g, 'b', 2, 2, true)
	assert e2 == '' && b.col == 2 && b.row == 0 && b.locked
	c, e3 := e_auto(mut g, 'c', 4, 1, false)
	assert e3 == '' && c.col == 0 && c.row == 2
	d, e4 := e_auto(mut g, 'd', 1, 1, false)
	assert e4 == '' && d.col == 0 && d.row == 3
	f, e5 := e_auto(mut g, 'f', 2, 1, false)
	assert e5 == '' && f.col == 1 && f.row == 3
	_, e6 := e_auto(mut g, 'g', 4, 2, false)
	assert e6 == 'dashgrid: no free slot'
	_, e7 := e_auto(mut g, 'g', 5, 1, false)
	assert e7 == 'dashgrid: col_span out of range'
	_, e8 := e_auto(mut g, 'g', 1, 5, false)
	assert e8 == 'dashgrid: row_span out of range'
	assert show(g.items()) == 'a@0,0+2x2 b@2,0+2x2L c@0,2+4x1 d@0,3+1x1 f@1,3+2x1'
	assert g.len() == 5
}

fn test_compact_and_remove_clear() {
	mut g := mk(4, 10, 8)
	expect(e_add(mut g, sp('a', 0, 0, 2, 2)), '')
	expect(e_add(mut g, sp('b', 0, 4, 2, 2)), '')
	expect(e_add(mut g, sp('c', 2, 3, 2, 2)), '')
	expect(e_add(mut g, spl('l', 2, 6, 2, 1)), '')
	expect(e_compact(mut g), '')
	assert show(g.items()) == 'a@0,0+2x2 c@2,0+2x2 b@0,2+2x2 l@2,6+2x1L'
	before := show(g.items())
	expect(e_compact(mut g), '')
	assert show(g.items()) == before
	assert g.used_rows() == 7
	gone, e1 := e_remove(mut g, 'c')
	assert gone && e1 == ''
	assert g.len() == 3
	again, e2 := e_remove(mut g, 'c')
	assert !again && e2 == ''
	expect(e_clear(mut g), '')
	assert g.len() == 0 && g.used_rows() == 0
	expect(e_add(mut g, sp('a', 0, 0, 1, 1)), '')
}

fn test_items_are_copies() {
	mut g := mk(4, 4, 4)
	expect(e_add(mut g, sp('a', 0, 0, 1, 1)), '')
	expect(e_add(mut g, sp('b', 1, 0, 1, 1)), '')
	mut snapshot := g.items()
	snapshot[0] = Item{
		id:       'zz'
		col:      3
		row:      3
		col_span: 1
		row_span: 1
	}
	snapshot.clear()
	assert show(g.items()) == 'a@0,0+1x1 b@1,0+1x1'
}

// ------------------------------------------------------------- copy on write

fn test_storage_has_no_spare_capacity() {
	// a spare slot would be shared by struct copies and handed out by items().
	mut g := mk(4, 20, 64)
	for i in 0 .. 5 {
		expect(e_add(mut g, sp('a${i}', i % 4, 10 + i, 1, 1)), '')
		assert g.data.cap == g.data.len
	}
	expect(auto_msg(mut g, 'q'), '')
	assert g.data.cap == g.data.len
	expect(e_move(mut g, 'a0', 1, 2), '')
	assert g.data.cap == g.data.len
	expect(e_resize(mut g, 'a0', 2, 2), '')
	assert g.data.cap == g.data.len
	expect(e_lock(mut g, 'a0', true), '')
	assert g.data.cap == g.data.len
	for i in 0 .. 4 {
		existed, msg := e_remove(mut g, 'a${i}')
		assert existed && msg == ''
		assert g.data.cap == g.data.len
	}
	expect(e_compact(mut g), '')
	assert g.data.cap == g.data.len && g.items().cap == 2
}

fn cow_base() Grid {
	mut g := mk(4, 12, 8)
	expect(e_add(mut g, sp('a', 0, 0, 2, 2)), '')
	expect(e_add(mut g, sp('b', 0, 4, 2, 2)), '')
	expect(e_add(mut g, sp('c', 2, 3, 2, 2)), '')
	return g
}

fn cow_apply(mut g Grid, op int) string {
	return match op {
		0 { e_add(mut g, sp('n', 2, 0, 1, 1)) }
		1 { auto_msg(mut g, 'n') }
		2 { e_move(mut g, 'b', 2, 8) }
		3 { e_resize(mut g, 'a', 4, 1) }
		4 { e_lock(mut g, 'c', true) }
		5 { remove_msg(mut g, 'a') }
		6 { e_compact(mut g) }
		else { e_clear(mut g) }
	}
}

fn test_copy_on_write_isolation_from_both_sides() {
	for op in 0 .. 8 {
		// editing the original leaves the copy unchanged ...
		mut a := cow_base()
		mut b := a
		before := show(a.items())
		assert a.len() == 3
		expect(cow_apply(mut a, op), '')
		assert show(a.items()) != before
		assert show(b.items()) == before
		// ... and editing the copy then leaves the original unchanged.
		after_a := show(a.items())
		expect(cow_apply(mut b, 7 - op), '')
		assert show(a.items()) == after_a
		// the other direction on a fresh pair: only the copy is edited first.
		mut c := cow_base()
		mut d := c
		expect(cow_apply(mut d, op), '')
		assert show(c.items()) == before
		assert show(d.items()) != before
	}
}

// ----------------------------------------------------------------- geometry

fn demo_metrics() Metrics {
	return Metrics{
		origin_x:    -5
		origin_y:    7
		total_width: 103
		row_height:  10
		gap_x:       3
		gap_y:       2
	}
}

fn test_layout_exact_formula() {
	mut g := mk(4, 10, 8)
	expect(e_add(mut g, sp('a', 0, 0, 2, 1)), '')
	expect(e_add(mut g, sp('b', 2, 1, 2, 2)), '')
	lay := g.layout(demo_metrics()) or { panic('layout must work') }
	assert lay.len == 2
	assert lay[0].id == 'a' && lay[1].id == 'b'
	assert lay[0].rect == Rect{
		x:      -5
		y:      7
		width:  51
		height: 10
	}
	assert lay[1].rect == Rect{
		x:      49
		y:      19
		width:  49
		height: 22
	}
	assert lay[1].col == 2 && lay[1].row == 1 && lay[1].col_span == 2 && lay[1].row_span == 2
	assert !lay[0].locked
	assert hit_id(lay, -5, 7) == 'a'
	assert hit_id(lay, 45, 16) == 'a'
	assert hit_id(lay, 46, 16) == ''
	assert hit_id(lay, 49, 19) == 'b'
	assert hit_id(lay, 97, 40) == 'b'
	assert hit_id(lay, 98, 40) == ''
	assert hit_id(lay, 97, 41) == ''
}

fn test_layout_zero_width_columns_never_hit() {
	mut g := mk(4, 4, 4)
	expect(e_add(mut g, sp('a', 1, 0, 1, 1)), '')
	expect(e_add(mut g, sp('b', 0, 1, 1, 1)), '')
	m := Metrics{
		total_width: 31
		row_height:  4
		gap_x:       10
	}
	lay := g.layout(m) or { panic('layout must work') }
	assert lay[0].id == 'a' && lay[0].rect.x == 11 && lay[0].rect.width == 0
	assert lay[1].id == 'b' && lay[1].rect.x == 0 && lay[1].rect.width == 1
	assert hit_id(lay, 11, 0) == ''
	assert hit_id(lay, 0, 3) == ''
	assert hit_id(lay, 0, 4) == 'b'
	assert hit_id(lay, 1, 4) == ''
}

fn test_metrics_rules_each_alone() {
	g := mk(4, 4, 4)
	ok := Metrics{
		total_width: 100
		row_height:  10
		gap_x:       3
		gap_y:       3
	}
	expect(e_layout(g, ok), '')
	o := 'dashgrid: origin out of range'
	expect(e_layout(g, Metrics{ ...ok, origin_x: 1_000_001 }), o)
	expect(e_layout(g, Metrics{ ...ok, origin_x: -1_000_001 }), o)
	expect(e_layout(g, Metrics{ ...ok, origin_y: 1_000_001 }), o)
	expect(e_layout(g, Metrics{ ...ok, origin_y: -1_000_001 }), o)
	expect(e_layout(g, Metrics{ ...ok, origin_x: 1_000_000, origin_y: -1_000_000 }), '')
	expect(e_layout(g, Metrics{ ...ok, origin_x: -1_000_000, origin_y: 1_000_000 }), '')
	w := 'dashgrid: total_width out of range'
	expect(e_layout(g, Metrics{ ...ok, total_width: 1, gap_x: 0 }), w)
	expect(e_layout(g, Metrics{ ...ok, total_width: 3, gap_x: 0 }), w)
	expect(e_layout(g, Metrics{ ...ok, total_width: 1_000_001 }), w)
	expect(e_layout(g, Metrics{ ...ok, total_width: 4, gap_x: 0 }), '')
	expect(e_layout(g, Metrics{ ...ok, total_width: 1_000_000 }), '')
	h := 'dashgrid: row_height out of range'
	expect(e_layout(g, Metrics{ ...ok, row_height: 0 }), h)
	expect(e_layout(g, Metrics{ ...ok, row_height: -1 }), h)
	expect(e_layout(g, Metrics{ ...ok, row_height: 4097 }), h)
	expect(e_layout(g, Metrics{ ...ok, row_height: 1 }), '')
	expect(e_layout(g, Metrics{ ...ok, row_height: 4096 }), '')
	gp := 'dashgrid: gap out of range'
	expect(e_layout(g, Metrics{ ...ok, gap_x: -1 }), gp)
	expect(e_layout(g, Metrics{ ...ok, gap_x: 257, total_width: 10_000 }), gp)
	expect(e_layout(g, Metrics{ ...ok, gap_y: -1 }), gp)
	expect(e_layout(g, Metrics{ ...ok, gap_y: 257 }), gp)
	expect(e_layout(g, Metrics{ ...ok, gap_x: 256, total_width: 1000 }), '')
	expect(e_layout(g, Metrics{ ...ok, gap_x: 0, gap_y: 0 }), '')
	expect(e_layout(g, Metrics{ ...ok, gap_y: 256 }), '')
	s := 'dashgrid: gaps exceed total_width'
	expect(e_layout(g, Metrics{ ...ok, gap_x: 10, total_width: 30 }), s)
	expect(e_layout(g, Metrics{ ...ok, gap_x: 10, total_width: 31 }), '')
	wide := mk(64, 4, 4)
	expect(e_layout(wide, Metrics{ ...ok, gap_x: 256, total_width: 16128 }), s)
	expect(e_layout(wide, Metrics{ ...ok, gap_x: 256, total_width: 16129 }), '')
	expect(e_cell(g, Metrics{ ...ok, gap_x: 10, total_width: 30 }, 0, 0), s)
}

fn test_hit_test_extremes_and_forged_rects() {
	mk_item := fn (id string, x int, y int, w int, h int) LayoutItem {
		return LayoutItem{
			id:   id
			rect: Rect{
				x:      x
				y:      y
				width:  w
				height: h
			}
		}
	}
	items := [
		mk_item('first', 10, 10, 5, 5),
		mk_item('second', 12, 12, 5, 5),
		mk_item('top', max_int, max_int, 1, 1),
		mk_item('low', min_int, min_int, 1, 1),
		mk_item('huge', min_int, min_int, max_int, max_int),
		mk_item('zero', 100, 100, 0, 5),
		mk_item('neg', 200, 200, -5, -5),
		mk_item('negw', 300, 300, min_int, 5),
	]
	assert hit_id(items, 10, 10) == 'first'
	assert hit_id(items, 12, 12) == 'first'
	assert hit_id(items, 16, 16) == 'second'
	assert hit_id(items, 17, 16) == ''
	assert hit_id(items, 9, 10) == ''
	assert hit_id(items, 10, 15) == ''
	assert hit_id(items, max_int, max_int) == 'top'
	assert hit_id(items, max_int - 1, max_int) == ''
	assert hit_id(items, min_int, min_int) == 'low'
	assert hit_id(items, min_int, max_int) == ''
	assert hit_id(items, max_int, min_int) == ''
	assert hit_id(items, 100, 100) == ''
	assert hit_id(items, 200, 200) == ''
	assert hit_id(items, 300, 300) == ''
	assert hit_id(items, -2, -2) == 'huge'
	assert hit_id(items, -1, -1) == ''
	assert hit_id([]LayoutItem{}, 0, 0) == ''
	// a forged rect at the top of the range must not match a point that wraps around.
	wrap := [mk_item('wrap', max_int, max_int, 2, 2)]
	assert hit_id(wrap, min_int, min_int) == ''
	assert hit_id(wrap, min_int, max_int) == ''
	assert hit_id(wrap, max_int, min_int) == ''
	none_hit := hit_test(wrap, min_int, min_int)
	assert none_hit == none
}

fn test_pixel_to_cell_slots_and_extremes() {
	g := mk(4, 10, 4)
	m := demo_metrics()
	for x, want in {
		-5: 0
		21: 0
		22: 1
		-6: -1
		23: 1
		48: 1
		49: 2
		73: 2
		74: 2
		75: 3
		97: 3
		98: -1
	} {
		got := cell_at(g, m, x, 7)
		if want < 0 {
			assert !got.in_bounds && got.col == 0 && got.row == 0
		} else {
			assert got.in_bounds && got.col == want && got.row == 0
		}
	}
	assert cell_at(g, m, 0, 18).row == 0
	assert cell_at(g, m, 0, 19).row == 1
	assert cell_at(g, m, 0, 7 + 9 * 12 + 9).row == 9
	assert !cell_at(g, m, 0, 7 + 9 * 12 + 10).in_bounds
	assert !cell_at(g, m, 0, 6).in_bounds
	assert !cell_at(g, m, min_int, 10).in_bounds
	assert !cell_at(g, m, max_int, 10).in_bounds
	assert !cell_at(g, m, 0, min_int).in_bounds
	assert !cell_at(g, m, 0, max_int).in_bounds
	edge := Metrics{
		origin_x:    1_000_000
		origin_y:    -1_000_000
		total_width: 10
		row_height:  3
	}
	e1 := g.pixel_to_cell(edge, min_int, min_int) or { panic('valid') }
	e2 := g.pixel_to_cell(edge, max_int, max_int) or { panic('valid') }
	e3 := g.pixel_to_cell(edge, 1_000_000, -1_000_000) or { panic('valid') }
	assert !e1.in_bounds && !e2.in_bounds && e3.in_bounds
}

// ------------------------------------------------------------ random oracle

struct Rng {
mut:
	s u64
}

fn (mut r Rng) next(n int) int {
	r.s ^= r.s << 13
	r.s ^= r.s >> 7
	r.s ^= r.s << 17
	return int(r.s % u64(n))
}

fn cells_overlap(a Item, b Item) bool {
	for r in a.row .. a.row + a.row_span {
		for c in a.col .. a.col + a.col_span {
			if r >= b.row && r < b.row + b.row_span && c >= b.col && c < b.col + b.col_span {
				return true
			}
		}
	}
	return false
}

fn ref_less(a Item, b Item) bool {
	if a.row != b.row {
		return a.row < b.row
	}
	if a.col != b.col {
		return a.col < b.col
	}
	return a.id < b.id
}

fn ref_sort(mut v []Item) {
	n := v.len
	for i in 0 .. n {
		for j in 0 .. n - 1 - i {
			if ref_less(v[j + 1], v[j]) {
				v[j], v[j + 1] = v[j + 1], v[j]
			}
		}
	}
}

fn ref_find(v []Item, id string) int {
	for i, it in v {
		if it.id == id {
			return i
		}
	}
	return -1
}

fn ref_push(mut v []Item, mover string, rows int) string {
	mut queue := [mover]
	mut head := 0
	for head < queue.len {
		mi := ref_find(v, queue[head])
		head++
		m := v[mi]
		mut hits := []Item{}
		for j in 0 .. v.len {
			if j != mi && cells_overlap(m, v[j]) {
				hits << v[j]
			}
		}
		ref_sort(mut hits)
		for h in hits {
			if h.locked {
				return e_locked_hit
			}
			if m.row + m.row_span + h.row_span > rows {
				return e_past_rows
			}
			j := ref_find(v, h.id)
			v[j] = Item{ ...h, row: m.row + m.row_span }
			queue << h.id
		}
	}
	return ''
}

fn ref_rect_err(cols int, rows int, col int, row int, cs int, rs int) string {
	if col < 0 || col >= cols {
		return 'dashgrid: col out of range'
	}
	if row < 0 || row >= rows {
		return 'dashgrid: row out of range'
	}
	if cs < 1 || i64(cs) > i64(cols) - i64(col) {
		return 'dashgrid: col_span out of range'
	}
	if rs < 1 || i64(rs) > i64(rows) - i64(row) {
		return 'dashgrid: row_span out of range'
	}
	return ''
}

fn ref_occupancy(v []Item, cols int, rows int, skip string) [][]bool {
	mut occ := [][]bool{len: rows, init: []bool{len: cols}}
	for it in v {
		if it.id == skip {
			continue
		}
		for r in it.row .. it.row + it.row_span {
			for c in it.col .. it.col + it.col_span {
				assert !occ[r][c]
				occ[r][c] = true
			}
		}
	}
	return occ
}

fn ref_free(occ [][]bool, col int, row int, cs int, rs int) bool {
	for r in row .. row + rs {
		for c in col .. col + cs {
			if occ[r][c] {
				return false
			}
		}
	}
	return true
}

fn ref_compact(v []Item, cols int, rows int) []Item {
	mut sorted := v.clone()
	ref_sort(mut sorted)
	mut occ := [][]bool{len: rows, init: []bool{len: cols}}
	for it in sorted {
		if it.locked {
			for r in it.row .. it.row + it.row_span {
				for c in it.col .. it.col + it.col_span {
					occ[r][c] = true
				}
			}
		}
	}
	mut out := []Item{}
	for it in sorted {
		if it.locked {
			out << it
			continue
		}
		mut row := 0
		for !ref_free(occ, it.col, row, it.col_span, it.row_span) {
			row++
		}
		for r in row .. row + it.row_span {
			for c in it.col .. it.col + it.col_span {
				occ[r][c] = true
			}
		}
		out << Item{ ...it, row: row }
	}
	ref_sort(mut out)
	return out
}

// pick_span and pick_pos are mostly valid, with a few off-by-one and extreme ints.
fn pick_span(mut rng Rng, limit int) int {
	k := rng.next(30)
	top := if limit < 3 { limit } else { 3 }
	return match k {
		0 { 0 }
		1 { limit + 1 }
		2 { min_int }
		3 { max_int }
		4 { -1 }
		else { 1 + rng.next(top) }
	}
}

fn pick_pos(mut rng Rng, limit int) int {
	k := rng.next(30)
	return match k {
		0 { -1 }
		1 { limit }
		2 { min_int }
		3 { max_int }
		else { rng.next(limit) }
	}
}

// check_geometry compares layout, hit_test and pixel_to_cell with brute force.
fn check_geometry(g Grid, mut rng Rng, cols int, rows int) {
	gap_x := rng.next(5)
	m := Metrics{
		origin_x:    rng.next(41) - 20
		origin_y:    rng.next(41) - 20
		total_width: (cols - 1) * gap_x + cols + rng.next(60)
		row_height:  1 + rng.next(9)
		gap_x:       gap_x
		gap_y:       rng.next(4)
	}
	lay := g.layout(m) or { panic('layout must work') }
	items := g.items()
	assert lay.len == items.len
	avail := m.total_width - (cols - 1) * m.gap_x
	mut widths := []int{}
	mut starts := []int{}
	mut at := 0
	for c in 0 .. cols {
		widths << avail / cols + if c < avail % cols { 1 } else { 0 }
		starts << at
		at += widths[c] + m.gap_x
	}
	pitch := m.row_height + m.gap_y
	for i, it in items {
		l := lay[i]
		mut w := (it.col_span - 1) * m.gap_x
		for c in it.col .. it.col + it.col_span {
			w += widths[c]
		}
		assert l.id == it.id && l.col == it.col && l.row == it.row && l.locked == it.locked
		assert l.col_span == it.col_span && l.row_span == it.row_span
		assert l.rect.x == m.origin_x + starts[it.col] && l.rect.width == w
		assert l.rect.y == m.origin_y + it.row * pitch
		assert l.rect.height == it.row_span * m.row_height + (it.row_span - 1) * m.gap_y
		if w > 0 {
			corner := hit_test(lay, l.rect.x, l.rect.y) or { '' }
			assert corner == it.id
			far := hit_test(lay, l.rect.x + w - 1, l.rect.y + l.rect.height - 1) or { '' }
			assert far == it.id
			assert hit_id(lay, l.rect.x + w, l.rect.y) != it.id
			assert hit_id(lay, l.rect.x - 1, l.rect.y) != it.id
			assert hit_id(lay, l.rect.x, l.rect.y + l.rect.height) != it.id
			cell := g.pixel_to_cell(m, l.rect.x + w / 2, l.rect.y + l.rect.height / 2) or {
				panic('metrics valid')
			}
			assert cell.in_bounds
			assert cell.col >= it.col && cell.col < it.col + it.col_span
			assert cell.row >= it.row && cell.row < it.row + it.row_span
		}
	}
	for _ in 0 .. 12 {
		x := m.origin_x - 3 + rng.next(m.total_width + 6)
		y := m.origin_y - 3 + rng.next(rows * pitch + 6)
		mut want := ''
		for l in lay {
			if x >= l.rect.x && x < l.rect.x + l.rect.width && y >= l.rect.y
				&& y < l.rect.y + l.rect.height {
				want = l.id
				break
			}
		}
		assert hit_id(lay, x, y) == want
		cell := g.pixel_to_cell(m, x, y) or { panic('metrics valid') }
		dx := x - m.origin_x
		dy := y - m.origin_y
		inside := dx >= 0 && dx < m.total_width && dy >= 0 && dy < rows * pitch - m.gap_y
		assert cell.in_bounds == inside
		if inside {
			mut col := 0
			for c in 0 .. cols {
				if dx >= starts[c] {
					col = c
				}
			}
			assert cell.col == col && cell.row == dy / pitch
			if want != '' {
				hit := g.item_by_id(want) or { panic('known id') }
				assert cell.col >= hit.col && cell.col < hit.col + hit.col_span
				assert cell.row >= hit.row && cell.row < hit.row + hit.row_span
			}
		} else {
			assert cell.col == 0 && cell.row == 0
		}
	}
}

// check_state asserts the grid equals the reference model and never overlaps.
fn check_state(g Grid, model []Item, cols int, rows int, cap int) {
	assert show(g.items()) == show(model)
	assert g.len() == model.len
	assert g.len() <= cap
	mut used := 0
	for it in model {
		assert it.col >= 0 && it.col + it.col_span <= cols
		assert it.row >= 0 && it.row + it.row_span <= rows
		used = if it.row + it.row_span > used { it.row + it.row_span } else { used }
		same := g.item_by_id(it.id) or { panic('model id must exist') }
		assert show([same]) == show([it])
	}
	assert g.used_rows() == used
	// zero overlaps: every cell is claimed at most once (asserted inside).
	ref_occupancy(model, cols, rows, '')
	for i in 0 .. model.len {
		for j in i + 1 .. model.len {
			assert !cells_overlap(model[i], model[j])
		}
	}
}

struct Stats {
mut:
	steps    int
	ok       map[string]int
	refusals map[string]int
	pushed   int
	rose     int
}

fn run_oracle(seed i64, cols int, rows int, cap int, steps int) Stats {
	mut st := Stats{}
	mut g := mk(cols, rows, cap)
	mut rng := Rng{
		s: u64(seed)
	}
	mut model := []Item{}
	pool := cap + 4
	for _ in 0 .. steps {
		before := model.clone()
		op := rng.next(100)
		kind := if op < 35 {
			'add'
		} else if op < 47 {
			'auto'
		} else if op < 63 {
			'move'
		} else if op < 77 {
			'resize'
		} else if op < 83 {
			'lock'
		} else if op < 91 {
			'remove'
		} else if op < 99 {
			'compact'
		} else {
			'clear'
		}
		id := 'w${rng.next(pool)}'
		col := pick_pos(mut rng, cols)
		row := pick_pos(mut rng, rows)
		cs := pick_span(mut rng, cols)
		rs := pick_span(mut rng, rows)
		locked := rng.next(5) == 0
		mut want := ''
		mut got := ''
		mut moved := ''
		if kind == 'add' {
			got = e_add(mut g, ItemSpec{ id: id, col: col, row: row, col_span: cs, row_span: rs, locked: locked })
			want = ref_rect_err(cols, rows, col, row, cs, rs)
			if want == '' && ref_find(model, id) >= 0 {
				want = 'dashgrid: duplicate id'
			} else if want == '' && model.len >= cap {
				want = 'dashgrid: grid is full'
			}
			if want == '' {
				mut next := model.clone()
				next << Item{ id: id, col: col, row: row, col_span: cs, row_span: rs, locked: locked }
				want = ref_push(mut next, id, rows)
				if want == '' {
					ref_sort(mut next)
					model = next.clone()
					moved = id
				}
			}
		} else if kind == 'auto' {
			it, msg := e_auto(mut g, id, cs, rs, locked)
			got = msg
			want = ref_rect_err(cols, rows, 0, 0, cs, rs)
			if want == '' && ref_find(model, id) >= 0 {
				want = 'dashgrid: duplicate id'
			} else if want == '' && model.len >= cap {
				want = 'dashgrid: grid is full'
			}
			if want == '' {
				occ := ref_occupancy(model, cols, rows, '')
				want = 'dashgrid: no free slot'
				for r in 0 .. rows - rs + 1 {
					for c in 0 .. cols - cs + 1 {
						if want != '' && ref_free(occ, c, r, cs, rs) {
							want = ''
							model << Item{ id: id, col: c, row: r, col_span: cs, row_span: rs, locked: locked }
							assert it.col == c && it.row == r && it.col_span == cs
							assert it.row_span == rs && it.id == id && it.locked == locked
						}
					}
				}
				ref_sort(mut model)
			}
		} else if kind == 'move' || kind == 'resize' {
			got = if kind == 'move' {
				e_move(mut g, id, col, row)
			} else {
				e_resize(mut g, id, cs, rs)
			}
			idx := ref_find(model, id)
			if idx < 0 {
				want = 'dashgrid: unknown id'
			} else if model[idx].locked {
				want = 'dashgrid: item is locked'
			} else {
				cur := model[idx]
				nc, nr, ncs, nrs := if kind == 'move' {
					col, row, cur.col_span, cur.row_span
				} else {
					cur.col, cur.row, cs, rs
				}
				want = ref_rect_err(cols, rows, nc, nr, ncs, nrs)
				if want == '' {
					mut next := model.clone()
					next[idx] = Item{ ...cur, col: nc, row: nr, col_span: ncs, row_span: nrs }
					want = ref_push(mut next, id, rows)
					if want == '' {
						ref_sort(mut next)
						model = next.clone()
						moved = id
					}
				}
			}
		} else if kind == 'lock' {
			got = e_lock(mut g, id, locked)
			idx := ref_find(model, id)
			if idx < 0 {
				want = 'dashgrid: unknown id'
			} else {
				model[idx] = Item{ ...model[idx], locked: locked }
			}
		} else if kind == 'remove' {
			existed, msg := e_remove(mut g, id)
			got = msg
			idx := ref_find(model, id)
			assert existed == (idx >= 0)
			if idx >= 0 {
				model.delete(idx)
			}
		} else if kind == 'compact' {
			got = e_compact(mut g)
			model = ref_compact(model, cols, rows)
			// minimality: no unlocked item could sit one row lower in the order.
			for it in model {
				if it.locked {
					continue
				}
				occ := ref_occupancy(model, cols, rows, it.id)
				for r in 0 .. it.row {
					assert !ref_free(occ, it.col, r, it.col_span, it.row_span)
				}
			}
		} else {
			got = e_clear(mut g)
			model = []Item{}
		}
		assert got == want
		if want == '' {
			st.ok[kind]++
		} else {
			st.refusals[want]++
		}
		check_state(g, model, cols, rows, cap)
		// failures change nothing; locked items never move on any operation.
		if want != '' {
			assert show(before) == show(g.items())
		}
		for b in before {
			if !b.locked {
				continue
			}
			if kind in ['add', 'auto', 'move', 'resize', 'compact'] {
				now := g.item_by_id(b.id) or { panic('locked item vanished') }
				assert show([now]) == show([b])
			}
		}
		// pushes only move other unlocked items down; mover keeps its place.
		if moved != '' {
			for b in before {
				if b.id == moved {
					continue
				}
				now := g.item_by_id(b.id) or { panic('item vanished') }
				assert now.col == b.col && now.col_span == b.col_span && now.row_span == b.row_span
				assert now.row >= b.row && now.locked == b.locked
				if now.row > b.row {
					st.pushed++
				}
				assert !b.locked || now.row == b.row
			}
		}
		if kind == 'compact' && show(before) != show(model) {
			st.rose++
		}
		check_geometry(g, mut rng, cols, rows)
		st.steps++
	}
	return st
}

fn test_random_oracle_against_reference_model() {
	// asymmetric limits (cols != max_rows) so swapped fields cannot cancel out.
	first := run_oracle(i64(88172645463325252), 7, 11, 14, 3600)
	assert first.steps == 3600
	// the random mix must really exercise successes, pushes and refusals.
	assert first.ok['add'] >= 150 && first.ok['auto'] >= 100 && first.ok['move'] >= 40
	assert first.ok['resize'] >= 60 && first.ok['compact'] >= 100 && first.ok['remove'] >= 100
	assert first.ok['lock'] >= 30 && first.ok['clear'] >= 10
	assert first.refusals[e_locked_hit] >= 40 && first.refusals[e_past_rows] >= 10
	assert first.refusals['dashgrid: grid is full'] >= 3
	assert first.refusals['dashgrid: item is locked'] >= 40 && first.pushed >= 80 && first.rose >= 50
	more := run_oracle(i64(1234567890123), 3, 30, 12, 1200)
	assert more.steps == 1200 && more.pushed >= 30 && more.ok['move'] >= 10
	wide := run_oracle(i64(4242424242), 64, 5, 25, 600)
	assert wide.steps == 600 && wide.ok['add'] >= 30 && wide.ok['resize'] >= 5
	// this seed makes cascade colliders arrive out of canonical storage order.
	tight := run_oracle(i64(1000020), 4, 10, 10, 1500)
	assert tight.steps == 1500
}
