module cellmerge

import x.json2

const want_uninit = 'cellmerge: sheet is not initialized'
const want_span_rows = 'cellmerge: span rows are invalid'
const want_span_cols = 'cellmerge: span cols are invalid'
const want_single = 'cellmerge: span covers a single cell'
const want_full = 'cellmerge: merge limit reached'
const want_overlap = 'cellmerge: span overlaps an existing merge'
const want_cell = 'cellmerge: cell is out of bounds'
const want_at = 'cellmerge: position is out of bounds'
const want_negative = 'cellmerge: count must not be negative'
const want_grow = 'cellmerge: insertion exceeds the size limit'
const want_shrink = 'cellmerge: deletion exceeds the available lines'
const want_empty = 'cellmerge: deletion would empty the sheet'
const want_dir = 'cellmerge: direction is invalid'

fn sp(top int, left int, bottom int, right int) Span {
	return Span{
		top:    top
		left:   left
		bottom: bottom
		right:  right
	}
}

fn new_sheet(rows int, cols int, max int) !Sheet {
	return new(rows: rows, cols: cols, max_merges: max)!
}

fn spans_eq(a []Span, b []Span) bool {
	if a.len != b.len {
		return false
	}
	n := a.len
	for i in 0 .. n {
		if a[i] != b[i] {
			return false
		}
	}
	return true
}

// The *_msg helpers keep error-returning calls out of assert expressions.
fn merge_msg(mut s Sheet, span Span) string {
	s.merge(span) or { return err.msg() }
	return ''
}

fn unmerge_msg(mut s Sheet, row int, col int) string {
	s.unmerge_at(row, col) or { return err.msg() }
	return ''
}

// edit_msg runs op 0 insert_rows, 1 delete_rows, 2 insert_cols, 3 delete_cols.
fn edit_msg(mut s Sheet, op int, at int, count int) string {
	match op {
		0 { s.insert_rows(at, count) or { return err.msg() } }
		1 { s.delete_rows(at, count) or { return err.msg() } }
		2 { s.insert_cols(at, count) or { return err.msg() } }
		else { s.delete_cols(at, count) or { return err.msg() } }
	}
	return ''
}

fn cell_msg(s Sheet, row int, col int) string {
	s.cell_info(row, col) or { return err.msg() }
	return ''
}

fn step_msg(s Sheet, row int, col int, dir Dir) string {
	s.step(row, col, dir) or { return err.msg() }
	return ''
}

fn bad_dir(v int) Dir {
	vals := [v]
	return unsafe { Dir(vals[0]) }
}

// closed_report is '' when every fallible method refuses the sheet.
fn closed_report(mut s Sheet) string {
	mut bad := ''
	if merge_msg(mut s, sp(0, 0, 1, 1)) != want_uninit {
		bad += 'merge '
	}
	if unmerge_msg(mut s, 0, 0) != want_uninit {
		bad += 'unmerge '
	}
	for op in 0 .. 4 {
		if edit_msg(mut s, op, 0, 1) != want_uninit {
			bad += 'edit${op} '
		}
	}
	s.clear() or {
		if err.msg() != want_uninit {
			bad += 'clear '
		}
		if cell_msg(s, 0, 0) != want_uninit {
			bad += 'cell '
		}
		if step_msg(s, 0, 0, .down) != want_uninit {
			bad += 'step '
		}
		if s.rows() != 0 || s.cols() != 0 || s.merge_count() != 0 || s.merges().len != 0 {
			bad += 'readers '
		}
		return bad
	}
	return bad + 'clear-accepted'
}

fn test_new_rejects_one_option_at_a_time() ! {
	mut msg := ''
	new(rows: 0, cols: 4, max_merges: 4) or { msg = err.msg() }
	assert msg == 'cellmerge: rows must be 1 through 65536'
	for r in [-1, min_int, max_rows_limit + 1, max_int] {
		msg = ''
		new(rows: r, cols: 4, max_merges: 4) or { msg = err.msg() }
		assert msg == 'cellmerge: rows must be 1 through 65536'
	}
	for c in [0, -1, min_int, max_cols_limit + 1, max_int] {
		msg = ''
		new(rows: 4, cols: c, max_merges: 4) or { msg = err.msg() }
		assert msg == 'cellmerge: cols must be 1 through 1024'
	}
	for m in [0, -1, min_int, max_merges_limit + 1, max_int] {
		msg = ''
		new(rows: 4, cols: 4, max_merges: m) or { msg = err.msg() }
		assert msg == 'cellmerge: max_merges must be 1 through 4096'
	}
	// Both ends are included and the limits are independent of each other.
	big := new_sheet(max_rows_limit, 1, 1)!
	assert big.rows() == max_rows_limit && big.cols() == 1
	wide := new_sheet(1, max_cols_limit, max_merges_limit)!
	assert wide.rows() == 1 && wide.cols() == max_cols_limit
	dflt := new(rows: 2, cols: 2)!
	assert default_max_merges == 512
	assert dflt.limit == default_max_merges
	assert dflt.merge_count() == 0
}

fn test_zero_value_fails_closed() {
	mut s := Sheet{}
	report := closed_report(mut s)
	assert report == ''
	mut again := Sheet{}
	again.clear() or { assert err.msg() == want_uninit }
}

fn test_forged_json_fails_closed() {
	inputs := ['{"initialized":true}', '{}',
		'{"initialized":true,"nrows":3,"ncols":3,"limit":4,"list":[]}', '{"rows":4,"cols":4}',
		'{"initialized":true,"list":[{"top":0,"left":0,"bottom":1,"right":1}]}', '[1,2]', '"x"',
		'7']
	mut decoded := 0
	mut rejected := 0
	mut reports := ''
	for input in inputs {
		mut s := json2.decode[Sheet](input) or {
			rejected++
			continue
		}
		decoded++
		reports += closed_report(mut s)
	}
	assert decoded == 5
	assert rejected == 3
	assert reports == ''
}

fn test_encoded_sheet_does_not_round_trip_into_a_live_sheet() ! {
	mut live := new_sheet(4, 4, 4)!
	live.merge(sp(0, 0, 1, 1))!
	text := json2.encode(live)
	assert text == '{}'
	mut back := json2.decode[Sheet](text)!
	report := closed_report(mut back)
	assert report == ''
}

fn check_merge(rows int, cols int, span Span, want string) ! {
	mut s := new_sheet(rows, cols, 4)!
	got := merge_msg(mut s, span)
	assert got == want
	if want == '' {
		assert s.merges().len == 1
	} else {
		assert s.merge_count() == 0
	}
}

fn test_merge_bounds_each_violate_one_rule() ! {
	// Sheet A is taller than wide (8x5) and sheet B is wider than tall (5x8),
	// so a swapped rows/cols limit makes some case below disagree.
	a_rows := [sp(-1, 0, 1, 1), sp(min_int, 0, 1, 1), sp(0, 0, 8, 1), sp(0, 0, max_int, 1),
		sp(3, 0, 2, 1)]
	for c in a_rows {
		check_merge(8, 5, c, want_span_rows)!
	}
	a_cols := [sp(0, -1, 1, 1), sp(0, min_int, 1, 1), sp(0, 0, 1, 5), sp(0, 0, 1, max_int),
		sp(0, 3, 1, 2)]
	for c in a_cols {
		check_merge(8, 5, c, want_span_cols)!
	}
	check_merge(5, 8, sp(0, 0, 5, 1), want_span_rows)!
	check_merge(5, 8, sp(0, 0, 1, 8), want_span_cols)!
	check_merge(8, 5, sp(3, 3, 3, 3), want_single)!
	check_merge(8, 5, sp(7, 4, 7, 4), want_single)!
	// Edges and degenerate-but-legal shapes are accepted.
	for c in [sp(0, 0, 7, 4), sp(7, 3, 7, 4), sp(6, 4, 7, 4), sp(0, 0, 0, 1)] {
		check_merge(8, 5, c, '')!
	}
	for c in [sp(0, 0, 4, 7), sp(4, 6, 4, 7), sp(3, 7, 4, 7)] {
		check_merge(5, 8, c, '')!
	}
}

fn test_merge_limit_is_its_own_rule() ! {
	mut s := new_sheet(8, 5, 2)!
	res1 := merge_msg(mut s, sp(0, 0, 0, 1))
	assert res1 == ''
	res2 := merge_msg(mut s, sp(1, 0, 1, 1))
	assert res2 == ''
	third := merge_msg(mut s, sp(2, 0, 2, 1))
	assert third == want_full
	assert s.merge_count() == 2
	was := s.unmerge_at(0, 0)!
	assert was
	again := merge_msg(mut s, sp(2, 0, 2, 1))
	assert again == ''
	assert s.merge_count() == 2
	// The default limit is 512 and the hard ceiling is 4096, both included.
	mut d := new_sheet(2, max_cols_limit, default_max_merges)!
	for i in 0 .. default_max_merges {
		d.merge(sp(0, 2 * i, 0, 2 * i + 1))!
	}
	over := merge_msg(mut d, sp(1, 0, 1, 1))
	assert over == want_full
	mut h := new_sheet(9, max_cols_limit, max_merges_limit)!
	for i in 0 .. max_merges_limit {
		h.merge(sp(i / 512, 2 * (i % 512), i / 512, 2 * (i % 512) + 1))!
	}
	assert h.merge_count() == max_merges_limit
	last := merge_msg(mut h, sp(8, 0, 8, 1))
	assert last == want_full
}

fn test_merge_overlap_is_its_own_rule() ! {
	hits := [sp(4, 4, 6, 6), sp(0, 0, 2, 2), sp(0, 4, 2, 6), sp(4, 0, 6, 2), sp(3, 3, 4, 4),
		sp(1, 1, 5, 5), sp(1, 3, 5, 3), sp(3, 1, 3, 5), sp(2, 2, 4, 4), sp(0, 2, 2, 2), sp(4, 3, 5, 3),
		sp(3, 4, 3, 5), sp(3, 1, 3, 2)]
	for h in hits {
		mut s := new_sheet(8, 8, 4)!
		s.merge(sp(2, 2, 4, 4))!
		got := merge_msg(mut s, h)
		assert got == want_overlap
		assert spans_eq(s.merges(), [sp(2, 2, 4, 4)])
	}
	misses := [sp(0, 2, 1, 4), sp(5, 2, 6, 4), sp(2, 0, 4, 1), sp(2, 5, 4, 6), sp(0, 0, 1, 1),
		sp(5, 5, 6, 6), sp(0, 0, 1, 7), sp(0, 0, 7, 1), sp(5, 0, 7, 7), sp(0, 5, 7, 7)]
	for m in misses {
		mut s := new_sheet(8, 8, 4)!
		s.merge(sp(2, 2, 4, 4))!
		got := merge_msg(mut s, m)
		assert got == ''
		assert s.merge_count() == 2
	}
}

fn test_merge_errors_follow_the_contract_order() ! {
	// Each span breaks the rules noted beside it, the expected one first. For
	// every pair of rules some span breaks both with the earlier one first, so
	// checking any rule ahead of an earlier one changes at least one message.
	mut s := new_sheet(4, 4, 1)!
	s.merge(sp(0, 0, 1, 1))!
	got1 := merge_msg(mut s, sp(-1, -1, 0, 0)) // rows, cols, full, overlap
	assert got1 == want_span_rows
	got2 := merge_msg(mut s, sp(-1, -1, -1, -1)) // rows, cols, single, full
	assert got2 == want_span_rows
	got3 := merge_msg(mut s, sp(0, 5, 0, 5)) // cols, single, full
	assert got3 == want_span_cols
	got4 := merge_msg(mut s, sp(0, -1, 1, 1)) // cols, full, overlap
	assert got4 == want_span_cols
	got5 := merge_msg(mut s, sp(1, 1, 1, 1)) // single, full, overlap
	assert got5 == want_single
	got6 := merge_msg(mut s, sp(1, 1, 2, 2)) // full, overlap
	assert got6 == want_full
	assert spans_eq(s.merges(), [sp(0, 0, 1, 1)])
}

fn test_merges_are_sorted_copies() ! {
	mut s := new_sheet(8, 8, 8)!
	s.merge(sp(5, 0, 6, 1))!
	s.merge(sp(0, 4, 1, 5))!
	s.merge(sp(0, 1, 1, 2))!
	s.merge(sp(3, 3, 4, 4))!
	want := [sp(0, 1, 1, 2), sp(0, 4, 1, 5), sp(3, 3, 4, 4), sp(5, 0, 6, 1)]
	assert spans_eq(s.merges(), want)
	mut out := s.merges()
	out[0] = sp(7, 7, 7, 7)
	out << sp(1, 1, 1, 1)
	assert spans_eq(s.merges(), want)
	assert s.merge_count() == 4
}

fn test_unmerge_at() ! {
	mut s := new_sheet(8, 5, 4)!
	s.merge(sp(1, 1, 3, 2))!
	s.merge(sp(6, 3, 7, 4))!
	for rc in [[-1, 0], [min_int, 0], [8, 0], [max_int, 0], [0, -1], [0, min_int], [0, 5],
		[0, max_int]] {
		got := unmerge_msg(mut s, rc[0], rc[1])
		assert got == want_cell
	}
	assert s.merge_count() == 2
	free := s.unmerge_at(0, 0)!
	assert !free
	assert s.merge_count() == 2
	// Every covered cell, not just the anchor, removes the region.
	hit := s.unmerge_at(3, 2)!
	assert hit
	assert spans_eq(s.merges(), [sp(6, 3, 7, 4)])
	again := s.unmerge_at(3, 2)!
	assert !again
	last := s.unmerge_at(7, 4)!
	assert last
	assert s.merge_count() == 0
}

fn test_edit_arguments_each_violate_one_rule() ! {
	for op in 0 .. 4 {
		mut s := new_sheet(6, 4, 4)!
		size := if op < 2 { 6 } else { 4 }
		for at in [-1, min_int, size + 1, max_int] {
			got := edit_msg(mut s, op, at, 1)
			assert got == want_at
		}
		for n in [-1, min_int] {
			got := edit_msg(mut s, op, 1, n)
			assert got == want_negative
		}
		assert s.rows() == 6 && s.cols() == 4
	}
	for op in [1, 3] {
		mut s := new_sheet(6, 4, 4)!
		size := if op == 1 { 6 } else { 4 }
		over := edit_msg(mut s, op, size - 2, 3)
		assert over == want_shrink
		past := edit_msg(mut s, op, size, 1)
		assert past == want_shrink
		huge := edit_msg(mut s, op, 0, max_int)
		assert huge == want_shrink
		all := edit_msg(mut s, op, 0, size)
		assert all == want_empty
		assert s.rows() == 6 && s.cols() == 4
		// One short of everything is fine, and so is deleting the last line.
		most := edit_msg(mut s, op, 0, size - 1)
		assert most == ''
	}
	mut one := new_sheet(1, 1, 1)!
	res3 := edit_msg(mut one, 1, 0, 1)
	assert res3 == want_empty
	res4 := edit_msg(mut one, 3, 0, 1)
	assert res4 == want_empty
	assert one.rows() == 1 && one.cols() == 1
}

fn test_insert_size_limits_are_per_axis() ! {
	mut s := new_sheet(100, 1000, 4)!
	// The merge shows that a refused insert leaves the merges alone too.
	s.merge(sp(0, 0, 1, 1))!
	res5 := edit_msg(mut s, 0, 100, max_rows_limit - 100)
	assert res5 == ''
	assert s.rows() == max_rows_limit
	res6 := edit_msg(mut s, 0, 0, 1)
	assert res6 == want_grow
	res7 := edit_msg(mut s, 0, 0, max_int)
	assert res7 == want_grow
	res8 := edit_msg(mut s, 0, 0, 0)
	assert res8 == ''
	res9 := edit_msg(mut s, 2, 0, max_cols_limit - 1000)
	assert res9 == ''
	assert s.cols() == max_cols_limit && spans_eq(s.merges(), [sp(0, 24, 1, 25)])
	res10 := edit_msg(mut s, 2, 0, 1)
	assert res10 == want_grow
	res11 := edit_msg(mut s, 2, 0, max_int)
	assert res11 == want_grow && spans_eq(s.merges(), [sp(0, 24, 1, 25)])
	// Rows may exceed the column ceiling and columns may not exceed it.
	mut t := new_sheet(max_cols_limit, 1, 1)!
	res12 := edit_msg(mut t, 0, 0, 1)
	assert res12 == ''
	res13 := edit_msg(mut t, 2, 0, max_cols_limit - 1)
	assert res13 == ''
	assert t.rows() == max_cols_limit + 1 && t.cols() == max_cols_limit
}

struct EditCase {
	op    int
	at    int
	count int
	want  []Span
	rows  int
	cols  int
}

fn run_edit_case(c EditCase, base []Span) ! {
	mut s := new_sheet(10, 6, 8)!
	for b in base {
		s.merge(b)!
	}
	got := edit_msg(mut s, c.op, c.at, c.count)
	assert got == ''
	assert spans_eq(s.merges(), c.want)
	assert s.merge_count() == c.want.len
	assert s.rows() == c.rows && s.cols() == c.cols
}

fn test_insert_adjusts_merges() ! {
	base := [sp(2, 1, 5, 3)]
	cases := [
		EditCase{0, 0, 2, [sp(4, 1, 7, 3)], 12, 6},
		EditCase{0, 2, 2, [sp(4, 1, 7, 3)], 12, 6},
		EditCase{0, 3, 2, [sp(2, 1, 7, 3)], 12, 6},
		EditCase{0, 5, 2, [sp(2, 1, 7, 3)], 12, 6},
		EditCase{0, 6, 2, [sp(2, 1, 5, 3)], 12, 6},
		EditCase{0, 10, 2, [sp(2, 1, 5, 3)], 12, 6},
		EditCase{0, 3, 0, [sp(2, 1, 5, 3)], 10, 6},
		EditCase{2, 0, 2, [sp(2, 3, 5, 5)], 10, 8},
		EditCase{2, 1, 2, [sp(2, 3, 5, 5)], 10, 8},
		EditCase{2, 2, 2, [sp(2, 1, 5, 5)], 10, 8},
		EditCase{2, 3, 2, [sp(2, 1, 5, 5)], 10, 8},
		EditCase{2, 4, 2, [sp(2, 1, 5, 3)], 10, 8},
		EditCase{2, 6, 2, [sp(2, 1, 5, 3)], 10, 8},
	]
	for c in cases {
		run_edit_case(c, base)!
	}
}

fn test_delete_trims_shifts_and_drops_merges() ! {
	base := [sp(2, 1, 5, 3)]
	cases := [
		EditCase{1, 0, 2, [sp(0, 1, 3, 3)], 8, 6},
		EditCase{1, 0, 3, [sp(0, 1, 2, 3)], 7, 6},
		EditCase{1, 3, 2, [sp(2, 1, 3, 3)], 8, 6},
		EditCase{1, 4, 2, [sp(2, 1, 3, 3)], 8, 6},
		EditCase{1, 2, 4, []Span{}, 6, 6},
		EditCase{1, 1, 5, []Span{}, 5, 6},
		EditCase{1, 5, 1, [sp(2, 1, 4, 3)], 9, 6},
		EditCase{1, 6, 2, [sp(2, 1, 5, 3)], 8, 6},
		EditCase{1, 8, 2, [sp(2, 1, 5, 3)], 8, 6},
		EditCase{1, 3, 1, [sp(2, 1, 4, 3)], 9, 6},
		EditCase{1, 0, 4, [sp(0, 1, 1, 3)], 6, 6},
		EditCase{1, 2, 3, [sp(2, 1, 2, 3)], 7, 6},
		EditCase{1, 3, 0, [sp(2, 1, 5, 3)], 10, 6},
		EditCase{3, 0, 1, [sp(2, 0, 5, 2)], 10, 5},
		EditCase{3, 1, 1, [sp(2, 1, 5, 2)], 10, 5},
		EditCase{3, 1, 3, []Span{}, 10, 3},
		EditCase{3, 1, 2, [sp(2, 1, 5, 1)], 10, 4},
		EditCase{3, 3, 1, [sp(2, 1, 5, 2)], 10, 5},
		EditCase{3, 4, 2, [sp(2, 1, 5, 3)], 10, 4},
	]
	for c in cases {
		run_edit_case(c, base)!
	}
	// A merge shrunk to one cell vanishes, one shrunk to 1xN or Nx1 stays.
	thin := [sp(2, 1, 3, 1)]
	run_edit_case(EditCase{1, 2, 1, []Span{}, 9, 6}, thin)!
	run_edit_case(EditCase{1, 3, 1, []Span{}, 9, 6}, thin)!
	run_edit_case(EditCase{1, 0, 1, [sp(1, 1, 2, 1)], 9, 6}, thin)!
	flat := [sp(2, 1, 3, 2)]
	run_edit_case(EditCase{1, 2, 1, [sp(2, 1, 2, 2)], 9, 6}, flat)!
	run_edit_case(EditCase{3, 1, 1, [sp(2, 1, 3, 1)], 10, 5}, flat)!
	run_edit_case(EditCase{3, 2, 1, [sp(2, 1, 3, 1)], 10, 5}, flat)!
	// Other merges keep their order and positions around the removed lines.
	two := [sp(0, 0, 1, 1), sp(7, 4, 8, 5)]
	run_edit_case(EditCase{1, 3, 2, [sp(0, 0, 1, 1), sp(5, 4, 6, 5)], 8, 6}, two)!
	run_edit_case(EditCase{3, 2, 2, [sp(0, 0, 1, 1), sp(7, 2, 8, 3)], 10, 4}, two)!
}

fn test_delete_resorts_merges_that_share_a_top_row() ! {
	// Before: a at (2,4) sorts before b at (3,0). Deleting rows 2 and 3 pulls
	// both to row 2, and the left-most one must now come first.
	run_edit_case(EditCase{1, 2, 2, [sp(2, 0, 3, 1), sp(2, 4, 2, 5)], 8, 6},
		[sp(2, 4, 4, 5), sp(3, 0, 5, 1)])!
}

fn test_cell_info() ! {
	mut s := new_sheet(8, 5, 4)!
	s.merge(sp(1, 1, 3, 2))!
	free := s.cell_info(0, 4)!
	assert free == CellInfo{
		row:       0
		col:       4
		merged:    false
		is_anchor: true
		span:      sp(0, 4, 0, 4)
	}
	anchor := s.cell_info(1, 1)!
	assert anchor == CellInfo{
		row:       1
		col:       1
		merged:    true
		is_anchor: true
		span:      sp(1, 1, 3, 2)
	}
	for rc in [[1, 2], [2, 1], [3, 2], [2, 2]] {
		inner := s.cell_info(rc[0], rc[1])!
		assert inner.merged && !inner.is_anchor
		assert inner.row == rc[0] && inner.col == rc[1]
		assert inner.span == sp(1, 1, 3, 2)
	}
	for rc in [[0, 1], [4, 1], [1, 0], [1, 3], [3, 3], [4, 2]] {
		out := s.cell_info(rc[0], rc[1])!
		assert !out.merged && out.is_anchor
	}
	for rc in [[-1, 0], [min_int, 0], [8, 0], [max_int, 0], [0, -1], [0, min_int], [0, 5],
		[0, max_int]] {
		got := cell_msg(s, rc[0], rc[1])
		assert got == want_cell
	}
}

fn test_step() ! {
	mut s := new_sheet(6, 8, 4)!
	s.merge(sp(1, 1, 2, 3))!
	s.merge(sp(4, 6, 5, 7))!
	// row, col, dir, expected row, expected col
	steps := [
		[0, 2, 1, 1, 1],
		[0, 0, 1, 1, 0],
		[1, 2, 0, 0, 2],
		[2, 3, 1, 3, 3],
		[1, 1, 3, 1, 4],
		[2, 2, 2, 2, 0],
		[1, 0, 3, 1, 1],
		[2, 0, 3, 1, 1],
		[0, 0, 0, 0, 0],
		[0, 0, 2, 0, 0],
		[5, 0, 1, 5, 0],
		[5, 7, 1, 4, 6],
		[4, 7, 3, 4, 6],
		[3, 7, 1, 4, 6],
		[4, 6, 0, 3, 6],
		[5, 6, 2, 5, 5],
		[1, 3, 0, 0, 3],
		[1, 2, 2, 1, 0],
		[1, 2, 3, 1, 4],
		[5, 5, 3, 4, 6],
		[0, 7, 3, 0, 7],
		[3, 1, 0, 1, 1],
		[2, 3, 0, 0, 3],
		[1, 3, 1, 3, 3],
	]
	dirs := [Dir.up, .down, .left, .right]
	for st in steps {
		got := s.step(st[0], st[1], dirs[st[2]])!
		assert got == Pos{
			row: st[3]
			col: st[4]
		}
	}
	for rc in [[-1, 0], [min_int, 0], [6, 0], [max_int, 0], [0, -1], [0, min_int], [0, 8],
		[0, max_int]] {
		got := step_msg(s, rc[0], rc[1], .down)
		assert got == want_cell
	}
	// With a 64-bit int, a Dir kept in 32 bits would read min_int as .up.
	for v in [-1, min_int, 4, max_int] {
		got := step_msg(s, 0, 0, bad_dir(v))
		assert got == want_dir
	}
}

fn test_clear_keeps_shape_and_limit() ! {
	mut s := new_sheet(8, 5, 2)!
	s.merge(sp(0, 0, 1, 1))!
	s.merge(sp(3, 0, 4, 1))!
	s.clear()!
	assert s.merge_count() == 0
	assert s.merges().len == 0
	assert s.rows() == 8 && s.cols() == 5
	res14 := merge_msg(mut s, sp(0, 0, 1, 1))
	assert res14 == ''
	res15 := merge_msg(mut s, sp(3, 0, 4, 1))
	assert res15 == ''
	res16 := merge_msg(mut s, sp(6, 0, 7, 1))
	assert res16 == want_full
}

fn snapshot_ok(s Sheet, want []Span, rows int, cols int) bool {
	return spans_eq(s.merges(), want) && s.merge_count() == want.len && s.rows() == rows
		&& s.cols() == cols
}

// apply_op runs one valid mutation of each kind on a sheet with 3 merges.
fn apply_op(mut s Sheet, op int) ! {
	match op {
		0 { s.merge(sp(6, 0, 7, 1))! }
		1 { s.unmerge_at(0, 0)! }
		2 { s.insert_rows(1, 2)! }
		3 { s.delete_rows(0, 3)! }
		4 { s.insert_cols(1, 2)! }
		5 { s.delete_cols(0, 2)! }
		else { s.clear()! }
	}
}

fn test_copy_on_write_isolates_both_sides() ! {
	for op in 0 .. 7 {
		for side in 0 .. 2 {
			mut a := new_sheet(8, 6, 8)!
			a.merge(sp(0, 0, 1, 1))!
			a.merge(sp(2, 3, 3, 4))!
			a.merge(sp(4, 0, 4, 2))!
			// Exact storage: no copy has a spare slot that the other could
			// also append into.
			assert a.list.cap == a.list.len
			mut b := a
			before := a.merges()
			if side == 0 {
				apply_op(mut a, op)!
				assert snapshot_ok(b, before, 8, 6)
			} else {
				apply_op(mut b, op)!
				assert snapshot_ok(a, before, 8, 6)
			}
		}
	}
	// Both copies merge a different region that sorts to the same index.
	mut a := new_sheet(8, 6, 8)!
	a.merge(sp(0, 0, 1, 1))!
	a.merge(sp(2, 3, 3, 4))!
	a.merge(sp(4, 0, 4, 2))!
	mut b := a
	a.merge(sp(6, 0, 7, 1))!
	b.merge(sp(6, 4, 7, 5))!
	assert a.merges()[3] == sp(6, 0, 7, 1)
	assert b.merges()[3] == sp(6, 4, 7, 5)
	assert a.merge_count() == 4 && b.merge_count() == 4
	// Copies stay independent through a second round of edits.
	a.delete_rows(0, 2)!
	b.insert_cols(0, 1)!
	assert spans_eq(a.merges(), [sp(0, 3, 1, 4), sp(2, 0, 2, 2), sp(4, 0, 5, 1)])
	assert spans_eq(b.merges(), [sp(0, 1, 1, 2), sp(2, 4, 3, 5), sp(4, 1, 4, 3), sp(6, 5, 7, 6)])
}

// exact_ok is true when the stored slice and a returned copy have no spare
// capacity and the stored one stays within the merge limit.
fn exact_ok(s Sheet) bool {
	got := s.merges()
	return s.list.cap == s.list.len && got.cap == got.len && s.list.len <= s.limit
}

fn test_slices_have_exact_capacity() ! {
	mut s := new_sheet(8, 6, 4)!
	assert exact_ok(s)
	s.merge(sp(0, 0, 1, 1))!
	assert exact_ok(s)
	s.merge(sp(2, 3, 3, 4))!
	s.merge(sp(4, 0, 4, 2))!
	s.merge(sp(6, 0, 7, 1))!
	assert s.merge_count() == 4
	assert exact_ok(s)
	hit := s.unmerge_at(3, 4)!
	assert hit
	assert s.merge_count() == 3
	assert exact_ok(s)
	s.insert_rows(1, 2)!
	assert s.rows() == 10
	assert exact_ok(s)
	// Row 6 holds only the flat merge, so the delete drops it and leaves a
	// slot of the slice built for three merges unused.
	s.delete_rows(6, 1)!
	assert spans_eq(s.merges(), [sp(0, 0, 3, 1), sp(7, 0, 8, 1)])
	assert exact_ok(s)
	s.insert_cols(0, 1)!
	s.delete_cols(1, 1)!
	assert spans_eq(s.merges(), [sp(0, 1, 3, 1), sp(7, 1, 8, 1)])
	assert exact_ok(s)
	s.clear()!
	assert exact_ok(s)
	assert s.list.cap == 0
}

// Model is a naive reference: a rows x cols grid of merge ids, 0 meaning free.
struct Model {
mut:
	rows  int
	cols  int
	limit int
	next  int
	grid  [][]int
}

fn new_model(rows int, cols int, limit int) Model {
	mut g := [][]int{}
	for _ in 0 .. rows {
		g << []int{len: cols}
	}
	return Model{
		rows:  rows
		cols:  cols
		limit: limit
		next:  1
		grid:  g
	}
}

fn (m Model) in_grid(r int, c int) bool {
	return r >= 0 && r < m.rows && c >= 0 && c < m.cols
}

// extent scans the whole grid for the bounding box of the id at (r, c).
fn (m Model) extent(r int, c int) Span {
	id := m.grid[r][c]
	if id == 0 {
		return sp(r, c, r, c)
	}
	mut top := m.rows
	mut left := m.cols
	mut bottom := -1
	mut right := -1
	for y in 0 .. m.rows {
		for x in 0 .. m.cols {
			if m.grid[y][x] == id {
				top = if y < top { y } else { top }
				left = if x < left { x } else { left }
				bottom = if y > bottom { y } else { bottom }
				right = if x > right { x } else { right }
			}
		}
	}
	return sp(top, left, bottom, right)
}

// list reads the merges in row-major order of their first cell, which is
// exactly sorted by (top, left) for rectangles.
fn (m Model) list() []Span {
	mut seen := map[int]bool{}
	mut out := []Span{}
	for y in 0 .. m.rows {
		for x in 0 .. m.cols {
			id := m.grid[y][x]
			if id != 0 && id !in seen {
				seen[id] = true
				out << m.extent(y, x)
			}
		}
	}
	return out
}

fn (mut m Model) merge(span Span) bool {
	if !m.in_grid(span.top, span.left) || !m.in_grid(span.bottom, span.right) {
		return false
	}
	if span.top > span.bottom || span.left > span.right {
		return false
	}
	if span.top == span.bottom && span.left == span.right {
		return false
	}
	if m.list().len >= m.limit {
		return false
	}
	for y in span.top .. span.bottom + 1 {
		for x in span.left .. span.right + 1 {
			if m.grid[y][x] != 0 {
				return false
			}
		}
	}
	for y in span.top .. span.bottom + 1 {
		for x in span.left .. span.right + 1 {
			m.grid[y][x] = m.next
		}
	}
	m.next++
	return true
}

fn (mut m Model) unmerge_at(r int, c int) (bool, bool) {
	if !m.in_grid(r, c) {
		return false, false
	}
	id := m.grid[r][c]
	for y in 0 .. m.rows {
		for x in 0 .. m.cols {
			if id != 0 && m.grid[y][x] == id {
				m.grid[y][x] = 0
			}
		}
	}
	return true, id != 0
}

fn (mut m Model) insert_rows(at int, count int) bool {
	if at < 0 || at > m.rows || count < 0 {
		return false
	}
	mut g := [][]int{}
	for y in 0 .. m.rows + 1 {
		if y == at {
			for _ in 0 .. count {
				mut row := []int{len: m.cols}
				for x in 0 .. m.cols {
					if at > 0 && at < m.rows && m.grid[at - 1][x] == m.grid[at][x] {
						row[x] = m.grid[at][x]
					}
				}
				g << row
			}
		}
		if y < m.rows {
			g << m.grid[y].clone()
		}
	}
	m.grid = g
	m.rows += count
	return true
}

fn (mut m Model) delete_rows(at int, count int) bool {
	if at < 0 || at > m.rows || count < 0 || at + count > m.rows || count == m.rows {
		return false
	}
	mut g := [][]int{}
	for y in 0 .. m.rows {
		if y < at || y >= at + count {
			g << m.grid[y].clone()
		}
	}
	m.grid = g
	m.rows -= count
	mut cells := map[int]int{}
	for y in 0 .. m.rows {
		for x in 0 .. m.cols {
			cells[m.grid[y][x]]++
		}
	}
	for y in 0 .. m.rows {
		for x in 0 .. m.cols {
			if m.grid[y][x] != 0 && cells[m.grid[y][x]] < 2 {
				m.grid[y][x] = 0
			}
		}
	}
	return true
}

fn (mut m Model) transpose() {
	mut g := [][]int{}
	for x in 0 .. m.cols {
		mut row := []int{}
		for y in 0 .. m.rows {
			row << m.grid[y][x]
		}
		g << row
	}
	m.grid = g
	m.rows, m.cols = m.cols, m.rows
}

fn (mut m Model) insert_cols(at int, count int) bool {
	m.transpose()
	ok := m.insert_rows(at, count)
	m.transpose()
	return ok
}

fn (mut m Model) delete_cols(at int, count int) bool {
	m.transpose()
	ok := m.delete_rows(at, count)
	m.transpose()
	return ok
}

fn (m Model) step(r int, c int, dir int) Pos {
	cur := m.extent(r, c)
	mut tr := r
	mut tc := c
	match dir {
		0 { tr = cur.top - 1 }
		1 { tr = cur.bottom + 1 }
		2 { tc = cur.left - 1 }
		else { tc = cur.right + 1 }
	}
	if !m.in_grid(tr, tc) {
		return Pos{
			row: cur.top
			col: cur.left
		}
	}
	t := m.extent(tr, tc)
	return Pos{
		row: t.top
		col: t.left
	}
}

struct Rng {
mut:
	state u64
}

fn (mut r Rng) below(n int) int {
	r.state = r.state * u64(i64(6364136223846793005)) + u64(i64(1442695040888963407))
	return int((r.state >> 33) % u64(n))
}

// pick returns a value from -1 through limit + 1, so the values just past
// either end of a valid range are drawn too.
fn (mut r Rng) pick(limit int) int {
	return r.below(limit + 3) - 1
}

// span draws its numbers in separate statements: C leaves the order of the
// arguments of one call unspecified, and every draw advances the state. The
// near corner is -1 through the last line and the far one an extent of -1
// through half the sheet plus one, so about one span in five lies inside the
// sheet and covers two cells or more; the rest are reversed, single cells or
// past an edge.
fn (mut r Rng) span(rows int, cols int) Span {
	top := r.below(rows + 1) - 1
	left := r.below(cols + 1) - 1
	tall := r.below(rows / 2 + 3) - 1
	wide := r.below(cols / 2 + 3) - 1
	return sp(top, left, top + tall, left + wide)
}

fn compare_to_model(s Sheet, m Model, mut rng Rng) {
	assert s.rows() == m.rows
	assert s.cols() == m.cols
	want := m.list()
	assert spans_eq(s.merges(), want)
	assert s.merge_count() == want.len
	assert s.list.cap == s.list.len
	for _ in 0 .. 6 {
		r := rng.below(m.rows)
		c := rng.below(m.cols)
		info := s.cell_info(r, c) or { panic('cell_info refused a valid cell') }
		ext := m.extent(r, c)
		assert info.span == ext
		assert info.merged == (m.grid[r][c] != 0)
		assert info.is_anchor == (r == ext.top && c == ext.left)
		assert info.row == r && info.col == c
		for d in 0 .. 4 {
			got := s.step(r, c, unsafe { Dir(d) }) or { panic('step refused a valid cell') }
			assert got == m.step(r, c, d)
		}
	}
	for r in [-1, m.rows] {
		bad := cell_msg(s, r, 0)
		assert bad == want_cell
	}
	for c in [-1, m.cols] {
		bad := step_msg(s, 0, c, .up)
		assert bad == want_cell
	}
}

fn run_oracle(seed u64, rows int, cols int, limit int, steps int) int {
	mut rng := Rng{
		state: seed
	}
	mut s := new_sheet(rows, cols, limit) or { panic('oracle setup failed') }
	mut m := new_model(rows, cols, limit)
	mut old := s
	mut old_list := s.merges()
	for i in 0 .. steps {
		if i % 9 == 0 {
			// A copy edited on the side must never leak into the original, and
			// the original moving on must never leak into an older copy.
			mut side := s
			side.merge(rng.span(m.rows, m.cols)) or {}
			side.insert_rows(0, 1) or {}
			side.delete_cols(0, 1) or {}
			assert spans_eq(s.merges(), m.list())
			assert spans_eq(old.merges(), old_list)
			old = s
			old_list = s.merges()
		}
		op := rng.below(100)
		if op < 35 {
			span := rng.span(m.rows, m.cols)
			want := m.merge(span)
			got := merge_msg(mut s, span) == ''
			assert got == want
		} else if op < 47 {
			r := rng.pick(m.rows)
			c := rng.pick(m.cols)
			ok, hit := m.unmerge_at(r, c)
			mut removed := false
			mut failed := false
			removed = s.unmerge_at(r, c) or {
				failed = true
				false
			}
			assert failed == !ok
			if ok {
				assert removed == hit
			}
		} else if op < 94 {
			kind := rng.below(4)
			// Keep the sheet small: a long run of inserts would only slow the
			// naive model down without testing anything new.
			size := if kind < 2 { m.rows } else { m.cols }
			at := rng.pick(size)
			base := rng.below(3)
			extra := if kind % 2 == 1 && rng.below(4) == 0 { 2 } else { 0 }
			count := base + extra
			mut do := kind
			if kind % 2 == 0 && size > 12 {
				do = kind + 1
			}
			want := match do {
				0 { m.insert_rows(at, count) }
				1 { m.delete_rows(at, count) }
				2 { m.insert_cols(at, count) }
				else { m.delete_cols(at, count) }
			}
			got := edit_msg(mut s, do, at, count) == ''
			assert got == want
		} else if op < 97 {
			s.clear() or { panic('clear refused') }
			m = new_model(m.rows, m.cols, limit)
		}
		compare_to_model(s, m, mut rng)
	}
	return steps
}

fn test_random_oracle_matches_naive_model() {
	mut total := 0
	total += run_oracle(u64(i64(20260607)), 9, 6, 6, 1200)
	total += run_oracle(u64(i64(77)), 5, 11, 4, 1200)
	total += run_oracle(u64(i64(31337)), 3, 8, 9, 1000)
	total += run_oracle(u64(i64(424242)), 12, 3, 5, 800)
	assert total == 4200
	assert total >= 3000
}

fn test_step_preserves_column_after_large_gap_deletion() ! {
	mut s := new_sheet(65_536, 4, 3)!
	s.merge(sp(0, 0, 1, 3))!
	s.merge(sp(65_534, 0, 65_535, 1))!
	s.merge(sp(65_534, 2, 65_535, 3))!
	before := s.step(0, 3, .down)!
	assert before == Pos{ row: 2, col: 3 }
	s.delete_rows(2, 65_532)!
	assert s.rows() == 4
	assert spans_eq(s.merges(), [
		sp(0, 0, 1, 3),
		sp(2, 0, 3, 1),
		sp(2, 2, 3, 3),
	])
	left := s.step(0, 1, .down)!
	right := s.step(0, 3, .down)!
	edge := s.step(3, 3, .down)!
	assert left == Pos{ row: 2, col: 0 }
	assert right == Pos{ row: 2, col: 2 }
	assert edge == Pos{ row: 2, col: 2 }
}
