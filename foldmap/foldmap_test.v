module foldmap

import x.json2

const not_init = 'foldmap: not initialized'
const bad_region = 'foldmap: region out of range'
const bad_edit_pos = 'foldmap: edit position out of range'
const bad_line = 'foldmap: line out of range'

fn rg(s int, e int) Region {
	return Region{
		start_line: s
		end_line:   e
	}
}

fn mk(lines int, regs []Region) FoldMap {
	mut m := new(lines, Options{}) or { panic('new failed') }
	m.set_regions(regs) or { panic('set_regions failed') }
	return m
}

// Error-message probes: they never sit inside an assert, and they return ''
// when the call unexpectedly succeeds.
fn e_set(mut m FoldMap, regs []Region) string {
	m.set_regions(regs) or { return err.msg() }
	return ''
}

fn e_fold(mut m FoldMap, l int) string {
	m.fold(l) or { return err.msg() }
	return ''
}

fn e_unfold(mut m FoldMap, l int) string {
	m.unfold(l) or { return err.msg() }
	return ''
}

fn e_toggle(mut m FoldMap, l int) string {
	m.toggle(l) or { return err.msg() }
	return ''
}

fn e_fold_all(mut m FoldMap) string {
	m.fold_all() or { return err.msg() }
	return ''
}

fn e_unfold_all(mut m FoldMap) string {
	m.unfold_all() or { return err.msg() }
	return ''
}

fn e_level(mut m FoldMap, d int) string {
	m.fold_to_level(d) or { return err.msg() }
	return ''
}

fn e_reveal(mut m FoldMap, l int) string {
	m.reveal_line(l) or { return err.msg() }
	return ''
}

fn e_edit(mut m FoldMap, at int, del int, ins int) string {
	m.apply_edit(at, del, ins) or { return err.msg() }
	return ''
}

fn e_hidden(m &FoldMap, l int) string {
	m.is_line_hidden(l) or { return err.msg() }
	return ''
}

fn e_d2v(m &FoldMap, l int) string {
	m.doc_to_visual(l) or { return err.msg() }
	return ''
}

fn e_v2d(m &FoldMap, r int) string {
	m.visual_to_doc(r) or { return err.msg() }
	return ''
}

fn e_slice(m &FoldMap, first int, limit int) string {
	m.visible_slice(first, limit) or { return err.msg() }
	return ''
}

fn spans(m &FoldMap) []Region {
	return m.regions().map(rg(it.start_line, it.end_line))
}

fn folded_starts(m &FoldMap) []int {
	return m.regions().filter(it.folded).map(it.start_line)
}

fn rows(m &FoldMap) []int {
	return m.visible_slice(0, 4096) or { panic('slice failed') }
}

fn snap(m &FoldMap) string {
	return '${m.line_count()}|${m.regions()}|${rows(m)}'
}

// closed_zero is true when every fallible method rejects the value and every
// reader reports empty.
fn closed_zero(mut m FoldMap) bool {
	errors := [
		e_set(mut m, [rg(0, 1)]),
		e_fold(mut m, 0),
		e_unfold(mut m, 0),
		e_toggle(mut m, 0),
		e_fold_all(mut m),
		e_unfold_all(mut m),
		e_level(mut m, 0),
		e_level(mut m, -1),
		e_level(mut m, max_depth_limit + 1),
		e_reveal(mut m, 0),
		e_edit(mut m, 0, 0, 0),
		e_hidden(m, 0),
		e_d2v(m, 0),
		e_v2d(m, 0),
		e_slice(m, 0, 1),
	]
	return errors.all(it == not_init) && m.line_count() == 0 && m.visible_line_count() == 0
		&& m.region_count() == 0 && m.regions().len == 0
}

fn test_new_bounds() {
	empty := new(0, Options{}) or { panic('0 lines') }
	full := new(max_lines, Options{}) or { panic('max lines') }
	assert empty.line_count() == 0
	assert full.line_count() == max_lines
	for bad in [-1, max_lines + 1, max_int, min_int] {
		mut msg := ''
		new(bad, Options{}) or { msg = err.msg() }
		assert msg == 'foldmap: line_count out of range'
	}
	for good in [1, 4096, max_regions_limit] {
		_ := new(10, Options{ max_regions: good }) or { panic('max_regions ${good}') }
	}
	for bad in [0, -1, max_regions_limit + 1, max_int, min_int] {
		mut msg := ''
		new(10, Options{ max_regions: bad }) or { msg = err.msg() }
		assert msg == 'foldmap: max_regions out of range'
	}
	assert Options{}.max_regions == default_max_regions
	assert max_lines == 1000000 && max_regions_limit == 16384 && max_depth_limit == 64
}

fn test_zero_value_fails_closed() {
	mut m := FoldMap{}
	closed := closed_zero(mut m)
	assert closed
	m1 := e_set(mut m, []Region{})
	assert m1 == not_init
	m2 := e_level(mut m, -1)
	assert m2 == not_init
}

fn test_forged_json_fails_closed() {
	objects := [
		'{"initialized":true}',
		'{}',
		'{"initialized":true,"lines":9,"max_regions":4}',
		'{"initialized":true,"lines":9,"recs":[{"start":0,"end":3}],"cum":[0]}',
		'{"max_regions":8,"hs":[1],"he":[3]}',
	]
	mut decoded := 0
	for src in objects {
		mut m := json2.decode[FoldMap](src) or { panic('object rejected') }
		closed := closed_zero(mut m)
		assert closed
		decoded++
	}
	assert decoded == objects.len
	// Non-objects may be rejected or decode to a zero value; neither may open a map.
	mut opened := 0
	for src in ['[1,2]', 'null', '7'] {
		mut m := json2.decode[FoldMap](src) or { continue }
		if !closed_zero(mut m) {
			opened++
		}
	}
	assert opened == 0
	// A live map must also not survive a JSON round trip as initialized.
	live := mk(10, [rg(1, 4)])
	mut back := json2.decode[FoldMap](json2.encode(live)) or { panic('round trip') }
	closed := closed_zero(mut back)
	assert closed
}

fn test_set_regions_count_limit() {
	mut m := new(20, Options{ max_regions: 2 })!
	m2 := e_set(mut m, [rg(0, 1), rg(2, 3), rg(4, 5)])
	assert m2 == 'foldmap: too many regions'
	assert m.region_count() == 0
	m.set_regions([rg(0, 1), rg(2, 3)])!
	assert m.region_count() == 2
	mut big := new(40000, Options{ max_regions: max_regions_limit })!
	mut regs := []Region{}
	for i in 0 .. max_regions_limit {
		regs << rg(2 * i, 2 * i + 1)
	}
	big.set_regions(regs)!
	assert big.region_count() == max_regions_limit
	regs << rg(2 * max_regions_limit, 2 * max_regions_limit + 1)
	m3 := e_set(mut big, regs)
	assert m3 == 'foldmap: too many regions'
	assert big.region_count() == max_regions_limit
}

fn test_set_regions_range_rules() {
	mut m := new(10, Options{})!
	m4 := e_set(mut m, [rg(-1, 5)])
	assert m4 == bad_region
	m5 := e_set(mut m, [rg(3, 3)])
	assert m5 == bad_region
	m6 := e_set(mut m, [rg(5, 3)])
	assert m6 == bad_region
	m7 := e_set(mut m, [rg(2, 10)])
	assert m7 == bad_region
	m8 := e_set(mut m, [rg(2, 11)])
	assert m8 == bad_region
	m9 := e_set(mut m, [rg(min_int, 5)])
	assert m9 == bad_region
	m10 := e_set(mut m, [rg(2, max_int)])
	assert m10 == bad_region
	m11 := e_set(mut m, [rg(0, 1), rg(4, 4)])
	assert m11 == bad_region
	assert m.region_count() == 0
	m.set_regions([rg(0, 1), rg(8, 9)])!
	assert spans(&m) == [rg(0, 1), rg(8, 9)]
	mut tiny := new(1, Options{})!
	m12 := e_set(mut tiny, [rg(0, 1)])
	assert m12 == bad_region
	mut empty := new(0, Options{})!
	m13 := e_set(mut empty, [rg(0, 1)])
	assert m13 == bad_region
	empty.set_regions([]Region{})!
}

fn test_set_regions_duplicate_and_overlap() {
	mut m := new(20, Options{})!
	m14 := e_set(mut m, [rg(2, 5), rg(2, 8)])
	assert m14 == 'foldmap: duplicate region start'
	m15 := e_set(mut m, [rg(2, 8), rg(2, 5)])
	assert m15 == 'foldmap: duplicate region start'
	m16 := e_set(mut m, [rg(2, 5), rg(2, 5)])
	assert m16 == 'foldmap: duplicate region start'
	overlap := 'foldmap: regions partially overlap'
	m17 := e_set(mut m, [rg(0, 5), rg(3, 8)])
	assert m17 == overlap
	m18 := e_set(mut m, [rg(3, 8), rg(0, 5)])
	assert m18 == overlap
	m19 := e_set(mut m, [rg(0, 5), rg(5, 8)])
	assert m19 == overlap
	m20 := e_set(mut m, [rg(0, 9), rg(2, 5), rg(4, 12)])
	assert m20 == overlap
	assert m.region_count() == 0
	m.set_regions([rg(0, 5), rg(6, 8)])!
	assert m.region_count() == 2
	m.set_regions([rg(0, 5), rg(3, 5), rg(4, 5)])!
	assert m.regions().map(it.depth) == [0, 1, 2]
	m.set_regions([rg(0, 9), rg(2, 5), rg(3, 4), rg(6, 8)])!
	assert m.regions().map(it.depth) == [0, 1, 2, 1]
}

fn chain(n int) []Region {
	mut out := []Region{}
	for i in 0 .. n {
		out << rg(i, 199 - i)
	}
	return out
}

fn test_set_regions_depth_limit() {
	mut m := new(200, Options{})!
	m.set_regions(chain(max_depth_limit + 1))!
	depths := m.regions().map(it.depth)
	assert depths.len == 65 && depths[0] == 0 && depths[64] == 64
	m21 := e_set(mut m, chain(max_depth_limit + 2))
	assert m21 == 'foldmap: nesting too deep'
	assert m.region_count() == 65
}

fn test_deepest_level_folds_and_unfolds() {
	mut m := mk(200, chain(max_depth_limit + 1))
	folded := m.fold_all()!
	assert folded == 65
	assert m.visible_line_count() == 1
	unfolded := m.unfold_all()!
	assert unfolded == 65
	assert m.visible_line_count() == 200
	deepest := m.fold_to_level(max_depth_limit)!
	assert deepest == 1
	assert folded_starts(&m) == [max_depth_limit]
}

fn test_set_regions_sorts_and_is_atomic() {
	mut m := new(30, Options{})!
	input := [rg(20, 25), rg(0, 10), rg(3, 4)]
	m.set_regions(input)!
	assert input == [rg(20, 25), rg(0, 10), rg(3, 4)]
	assert spans(&m) == [rg(0, 10), rg(3, 4), rg(20, 25)]
	m.fold(3)!
	before := snap(&m)
	m22 := e_set(mut m, [rg(1, 2), rg(0, 40)])
	assert m22 == bad_region
	m23 := e_set(mut m, [rg(1, 5), rg(3, 8)])
	assert m23 == 'foldmap: regions partially overlap'
	assert snap(&m) == before
	assert folded_starts(&m) == [3]
}

fn test_set_regions_preserves_exact_folds() {
	mut m := mk(30, [rg(0, 10), rg(2, 5), rg(20, 25)])
	m.fold(0)!
	m.fold(2)!
	m.set_regions([rg(20, 25), rg(2, 5), rg(0, 11), rg(12, 15)])!
	assert spans(&m) == [rg(0, 11), rg(2, 5), rg(12, 15), rg(20, 25)]
	assert folded_starts(&m) == [2]
	m.set_regions([rg(2, 5)])!
	assert folded_starts(&m) == [2]
	m.set_regions([]Region{})!
	m.set_regions([rg(2, 5)])!
	assert folded_starts(&m) == []int{}
}

fn test_fold_unfold_toggle() {
	mut m := mk(20, [rg(2, 10), rg(4, 6), rg(12, 15)])
	g1 := m.fold(4)!
	assert g1 == true
	g2 := m.fold(4)!
	assert g2 == false
	assert m.visible_line_count() == 18
	g3 := m.unfold(4)!
	assert g3 == true
	g4 := m.unfold(4)!
	assert g4 == false
	assert m.visible_line_count() == 20
	g5 := m.toggle(12)!
	assert g5 == true
	g6 := m.toggle(12)!
	assert g6 == false
	assert folded_starts(&m) == []int{}
	nr := 'foldmap: no region at line'
	m24 := e_fold(mut m, 3)
	assert m24 == nr
	m25 := e_unfold(mut m, 5)
	assert m25 == nr
	m26 := e_toggle(mut m, -1)
	assert m26 == nr
	m27 := e_fold(mut m, 20)
	assert m27 == nr
	m28 := e_fold(mut m, min_int)
	assert m28 == nr
	m29 := e_toggle(mut m, max_int)
	assert m29 == nr
	assert m.visible_line_count() == 20
}

fn test_fold_all_and_unfold_all() {
	mut m := mk(20, [rg(2, 10), rg(4, 6), rg(12, 15)])
	g7 := m.fold_all()!
	assert g7 == 3
	g8 := m.fold_all()!
	assert g8 == 0
	assert m.visible_line_count() == 20 - 8 - 3
	m.unfold(4)!
	g9 := m.unfold_all()!
	assert g9 == 2
	g10 := m.unfold_all()!
	assert g10 == 0
	assert m.visible_line_count() == 20
	mut blank := new(5, Options{})!
	assert_zero_changes(mut blank)
}

fn test_fold_to_level() {
	mut m := mk(40, [rg(0, 30), rg(2, 20), rg(4, 10), rg(32, 35)])
	m30 := e_level(mut m, -1)
	assert m30 == 'foldmap: level out of range'
	m31 := e_level(mut m, max_depth_limit + 1)
	assert m31 == 'foldmap: level out of range'
	m32 := e_level(mut m, min_int)
	assert m32 == 'foldmap: level out of range'
	m33 := e_level(mut m, max_int)
	assert m33 == 'foldmap: level out of range'
	assert folded_starts(&m) == []int{}
	g11 := m.fold_to_level(1)!
	assert g11 == 2
	assert folded_starts(&m) == [2, 4]
	g12 := m.fold_to_level(1)!
	assert g12 == 0
	g13 := m.fold_to_level(2)!
	assert g13 == 1
	assert folded_starts(&m) == [4]
	g14 := m.fold_to_level(0)!
	assert g14 == 3
	assert folded_starts(&m) == [0, 2, 4, 32]
	g15 := m.fold_to_level(3)!
	assert g15 == 4
	assert folded_starts(&m) == []int{}
	g16 := m.fold_to_level(max_depth_limit)!
	assert g16 == 0
	g17 := m.fold_to_level(0)!
	assert g17 == 4
}

fn test_reveal_line() {
	mut m := mk(30, [rg(0, 20), rg(5, 10), rg(7, 8), rg(22, 25)])
	m.fold_all()!
	m34 := e_reveal(mut m, -1)
	assert m34 == bad_line
	m35 := e_reveal(mut m, 30)
	assert m35 == bad_line
	m36 := e_reveal(mut m, min_int)
	assert m36 == bad_line
	m37 := e_reveal(mut m, max_int)
	assert m37 == bad_line
	assert folded_starts(&m) == [0, 5, 7, 22]
	g18 := m.reveal_line(0)!
	assert g18 == 0
	g19 := m.reveal_line(29)!
	assert g19 == 0
	g20 := m.reveal_line(22)!
	assert g20 == 0
	g21 := m.reveal_line(25)!
	assert g21 == 1
	g22 := m.reveal_line(8)!
	assert g22 == 3
	assert folded_starts(&m) == []int{}
	g23 := m.reveal_line(20)!
	assert g23 == 0
	m.fold_all()!
	g24 := m.reveal_line(20)!
	assert g24 == 1
	assert folded_starts(&m) == [5, 7, 22]
	g25 := m.reveal_line(7)!
	assert g25 == 1
	assert folded_starts(&m) == [7, 22]
	g26 := m.reveal_line(10)!
	assert g26 == 0
	g27 := m.reveal_line(0)!
	assert g27 == 0
	g28 := m.is_line_hidden(8)!
	assert g28 == true
	g29 := m.is_line_hidden(10)!
	assert g29 == false
}

fn test_apply_edit_bounds() {
	mut m := mk(10, [rg(1, 4), rg(6, 8)])
	m.fold(1)!
	before := snap(&m)
	m38 := e_edit(mut m, -1, 0, 0)
	assert m38 == bad_edit_pos
	m39 := e_edit(mut m, 11, 0, 0)
	assert m39 == bad_edit_pos
	m40 := e_edit(mut m, max_int, 0, 0)
	assert m40 == bad_edit_pos
	m41 := e_edit(mut m, min_int, 0, 0)
	assert m41 == bad_edit_pos
	m42 := e_edit(mut m, 0, -1, 0)
	assert m42 == 'foldmap: negative edit count'
	m43 := e_edit(mut m, 0, 0, -1)
	assert m43 == 'foldmap: negative edit count'
	m44 := e_edit(mut m, 0, min_int, 0)
	assert m44 == 'foldmap: negative edit count'
	m45 := e_edit(mut m, 0, 0, min_int)
	assert m45 == 'foldmap: negative edit count'
	over := 'foldmap: edit exceeds document'
	m46 := e_edit(mut m, 5, 6, 0)
	assert m46 == over
	m47 := e_edit(mut m, 10, 1, 0)
	assert m47 == over
	m48 := e_edit(mut m, 0, 11, 0)
	assert m48 == over
	m49 := e_edit(mut m, 0, max_int, 0)
	assert m49 == over
	m50 := e_edit(mut m, 10, max_int, 0)
	assert m50 == over
	m51 := e_edit(mut m, 1, max_int, 0)
	assert m51 == over
	assert snap(&m) == before
	m52 := e_edit(mut m, 10, 0, 0)
	assert m52 == ''
	m53 := e_edit(mut m, 5, 5, 0)
	assert m53 == ''
	assert m.line_count() == 5
	m54 := e_edit(mut m, 0, 5, 0)
	assert m54 == ''
	assert m.line_count() == 0
	m55 := e_edit(mut m, 0, 0, 0)
	assert m55 == ''
}

fn test_apply_edit_document_size_bound() {
	mut m := new(max_lines, Options{})!
	too_big := 'foldmap: document too large'
	m56 := e_edit(mut m, 0, 0, 1)
	assert m56 == too_big
	m57 := e_edit(mut m, max_lines, 0, 1)
	assert m57 == too_big
	m58 := e_edit(mut m, 0, 1, 2)
	assert m58 == too_big
	m59 := e_edit(mut m, 0, 0, max_int)
	assert m59 == too_big
	m60 := e_edit(mut m, 0, max_lines, max_int)
	assert m60 == too_big
	m61 := e_edit(mut m, 7, 0, max_lines + 1)
	assert m61 == too_big
	assert m.line_count() == max_lines
	m62 := e_edit(mut m, 0, 0, 0)
	assert m62 == ''
	m63 := e_edit(mut m, 0, 1, 1)
	assert m63 == ''
	m64 := e_edit(mut m, 5, 10, 10)
	assert m64 == ''
	assert m.line_count() == max_lines
	m65 := e_edit(mut m, 0, max_lines, max_lines)
	assert m65 == ''
	assert m.line_count() == max_lines
	m66 := e_edit(mut m, max_lines, 0, 0)
	assert m66 == ''
	m.apply_edit(0, max_lines, 0)!
	assert m.line_count() == 0
	m.apply_edit(0, 0, max_lines)!
	assert m.line_count() == max_lines
	mut small := new(10, Options{})!
	small.apply_edit(10, 0, max_lines - 10)!
	assert small.line_count() == max_lines
}

fn test_apply_edit_rules() {
	base := [rg(2, 20), rg(5, 8), rg(10, 12), rg(22, 25), rg(18, 20)]
	sorted_base := [rg(2, 20), rg(5, 8), rg(10, 12), rg(18, 20), rg(22, 25)]
	// at, deleted, inserted, resulting line count, resulting regions
	cases := [
		[0, 0, 3, 33],
		[30, 0, 2, 32],
		[2, 0, 1, 31],
		[3, 0, 2, 32],
		[21, 0, 2, 32],
		[20, 0, 2, 32],
		[6, 1, 0, 29],
		[5, 1, 0, 29],
		[8, 1, 0, 29],
		[5, 4, 0, 26],
		[4, 10, 1, 21],
		[0, 30, 0, 0],
		[19, 3, 0, 27],
		[2, 1, 1, 30],
		[9, 0, 0, 30],
	]
	want := [
		[rg(5, 23), rg(8, 11), rg(13, 15), rg(21, 23), rg(25, 28)],
		sorted_base,
		[rg(3, 21), rg(6, 9), rg(11, 13), rg(19, 21), rg(23, 26)],
		[rg(2, 22), rg(7, 10), rg(12, 14), rg(20, 22), rg(24, 27)],
		[rg(2, 20), rg(5, 8), rg(10, 12), rg(18, 20), rg(24, 27)],
		[rg(2, 22), rg(5, 8), rg(10, 12), rg(18, 22), rg(24, 27)],
		[rg(2, 19), rg(5, 7), rg(9, 11), rg(17, 19), rg(21, 24)],
		[rg(2, 19), rg(9, 11), rg(17, 19), rg(21, 24)],
		[rg(2, 19), rg(9, 11), rg(17, 19), rg(21, 24)],
		[rg(2, 16), rg(6, 8), rg(14, 16), rg(18, 21)],
		[rg(2, 11), rg(9, 11), rg(13, 16)],
		[]Region{},
		[rg(5, 8), rg(10, 12), rg(19, 22)],
		[rg(5, 8), rg(10, 12), rg(18, 20), rg(22, 25)],
		sorted_base,
	]
	for i, c in cases {
		mut m := mk(30, base)
		m.apply_edit(c[0], c[1], c[2])!
		assert m.line_count() == c[3], 'case ${i}'
		assert spans(&m) == want[i], 'case ${i}'
	}
	// Dropping the enclosing region promotes its children to depth 0.
	mut m := mk(30, base)
	m.apply_edit(2, 1, 1)!
	assert m.regions().map(it.depth) == [0, 0, 0, 0]
}

fn test_apply_edit_keeps_fold_state_and_mapping() {
	mut m := mk(30, [rg(2, 20), rg(5, 8), rg(22, 25)])
	m.fold(5)!
	m.fold(22)!
	m.apply_edit(0, 0, 4)!
	assert folded_starts(&m) == [9, 26]
	g30 := m.is_line_hidden(10)!
	assert g30 == true
	g31 := m.is_line_hidden(9)!
	assert g31 == false
	assert m.visible_line_count() == 34 - 3 - 3
	m.apply_edit(30, 2, 0)!
	assert m.line_count() == 32
	g32 := m.is_line_hidden(27)!
	assert g32 == true
	m67 := e_hidden(&m, 32)
	assert m67 == bad_line
}

fn test_reader_bounds() {
	mut m := mk(10, [rg(2, 5)])
	m.fold(2)!
	assert m.visible_line_count() == 7
	for bad in [-1, 10, max_int, min_int] {
		m68 := e_hidden(&m, bad)
		assert m68 == bad_line
		m69 := e_d2v(&m, bad)
		assert m69 == bad_line
	}
	for bad in [-1, 7, 10, max_int, min_int] {
		m70 := e_v2d(&m, bad)
		assert m70 == 'foldmap: visual row out of range'
	}
	m71 := e_v2d(&m, 6)
	assert m71 == ''
	m72 := e_slice(&m, -1, 1)
	assert m72 == 'foldmap: negative first row'
	m73 := e_slice(&m, min_int, 1)
	assert m73 == 'foldmap: negative first row'
	m74 := e_slice(&m, 0, -1)
	assert m74 == 'foldmap: slice limit out of range'
	m75 := e_slice(&m, 0, 4097)
	assert m75 == 'foldmap: slice limit out of range'
	m76 := e_slice(&m, 0, max_int)
	assert m76 == 'foldmap: slice limit out of range'
	m77 := e_slice(&m, 0, min_int)
	assert m77 == 'foldmap: slice limit out of range'
	m78 := e_slice(&m, 0, 4096)
	assert m78 == ''
	m79 := e_slice(&m, 0, 0)
	assert m79 == ''
}

fn test_mapping_nested_example() {
	mut m := mk(20, [rg(2, 10), rg(4, 6), rg(8, 9), rg(12, 15), rg(14, 15)])
	assert rows(&m) == []int{len: 20, init: index}
	m.fold(4)!
	g33 := m.doc_to_visual(5)!
	assert g33 == VisualPos{
		visual_row: 4
		doc_line:   4
		hidden:     true
		folded_by:  4
	}
	g34 := m.doc_to_visual(7)!
	assert g34 == VisualPos{
		visual_row: 5
		doc_line:   7
		folded_by:  -1
	}
	m.fold(2)!
	assert m.visible_line_count() == 12
	g35 := m.doc_to_visual(5)!
	assert g35 == VisualPos{
		visual_row: 2
		doc_line:   2
		hidden:     true
		folded_by:  2
	}
	g36 := m.doc_to_visual(10)!
	assert g36.folded_by == 2
	g37 := m.doc_to_visual(3)!
	assert g37.hidden == true
	g38 := m.doc_to_visual(2)!
	assert g38.hidden == false
	g39 := m.doc_to_visual(11)!
	assert g39.visual_row == 3
	g40 := m.visual_to_doc(3)!
	assert g40 == 11
	g41 := m.visual_to_doc(11)!
	assert g41 == 19
	g42 := m.visible_slice(1, 4)!
	assert g42 == [1, 2, 11, 12]
	m.fold(14)!
	g43 := m.doc_to_visual(15)!
	assert g43.folded_by == 14
	g44 := m.doc_to_visual(16)!
	assert g44.visual_row == 7
	g45 := m.visual_to_doc(7)!
	assert g45 == 16
	m.fold(12)!
	g46 := m.doc_to_visual(15)!
	assert g46.folded_by == 12
	g47 := m.doc_to_visual(13)!
	assert g47.visual_row == 4
	assert rows(&m) == [0, 1, 2, 11, 12, 16, 17, 18, 19]
	m.unfold(2)!
	assert rows(&m) == [0, 1, 2, 3, 4, 7, 8, 9, 10, 11, 12, 16, 17, 18, 19]
	g48 := m.is_line_hidden(5)!
	assert g48 == true
	g49 := m.is_line_hidden(7)!
	assert g49 == false
	// An enclosing fold hides the header of a folded region inside it.
	mut outer := mk(6, [rg(0, 5), rg(2, 4)])
	outer.fold_all()!
	g80 := outer.doc_to_visual(2)!
	assert g80 == VisualPos{
		visual_row: 0
		doc_line:   0
		hidden:     true
		folded_by:  0
	}
}

fn test_visible_slice_paging() {
	mut m := new(5000, Options{})!
	m.set_regions([rg(10, 20), rg(30, 40)])!
	m.fold_all()!
	assert m.visible_line_count() == 5000 - 10 - 10
	all := rows(&m)
	assert all.len == 4096
	assert all[10] == 10 && all[11] == 21 && all[20] == 30 && all[21] == 41
	g50 := m.visible_slice(0, 0)!
	assert g50.len == 0
	g51 := m.visible_slice(10, 2)!
	assert g51 == [10, 21]
	g52 := m.visible_slice(4980 - 1, 4096)!
	assert g52 == [4999]
	g53 := m.visible_slice(4980, 4096)!
	assert g53.len == 0
	g54 := m.visible_slice(max_int, 4096)!
	assert g54.len == 0
	g55 := m.visible_slice(4970, 4096)!
	assert g55.len == 10
	g56 := m.visible_slice(11, 1)!
	assert g56 == [21]
}

fn test_max_size_document() {
	mut m := new(max_lines, Options{})!
	m.set_regions([rg(0, max_lines - 1), rg(5, 10)])!
	m.fold(5)!
	assert m.visible_line_count() == max_lines - 5
	g57 := m.doc_to_visual(max_lines - 1)!
	assert g57.visual_row == max_lines - 6
	m.fold(0)!
	assert m.visible_line_count() == 1
	g58 := m.visual_to_doc(0)!
	assert g58 == 0
	g59 := m.doc_to_visual(max_lines - 1)!
	assert g59.folded_by == 0
	g60 := m.reveal_line(max_lines - 1)!
	assert g60 == 1
	assert m.visible_line_count() == max_lines - 5
}

fn test_regions_returns_a_copy() {
	mut m := mk(10, [rg(1, 4)])
	mut got := m.regions()
	got << RegionState{
		start_line: 0
		end_line:   9
	}
	got[0] = RegionState{
		start_line: 3
		end_line:   4
		folded:     true
	}
	assert spans(&m) == [rg(1, 4)]
	assert m.regions()[0].folded == false
}

// Operations used by the copy-on-write test. Each one changes `fresh()`.
fn fresh() FoldMap {
	mut m := new(100, Options{ max_regions: 8 }) or { panic('new failed') }
	m.set_regions([rg(0, 40), rg(5, 10), rg(12, 20), rg(50, 60), rg(52, 55)]) or { panic('set') }
	m.fold(12) or { panic('fold') }
	return m
}

fn apply_op(mut m FoldMap, op int) {
	match op {
		0 { m.fold(0) or { panic('op') } }
		1 { m.unfold(12) or { panic('op') } }
		2 { m.toggle(5) or { panic('op') } }
		3 { m.fold_all() or { panic('op') } }
		4 { m.unfold_all() or { panic('op') } }
		5 { m.fold_to_level(1) or { panic('op') } }
		6 { m.reveal_line(15) or { panic('op') } }
		7 { m.set_regions([rg(0, 40), rg(60, 70)]) or { panic('op') } }
		8 { m.apply_edit(30, 5, 0) or { panic('op') } }
		else { m.apply_edit(0, 0, 3) or { panic('op') } }
	}
}

fn test_copy_on_write_both_sides() {
	for op in 0 .. 10 {
		// Edit the copy; the original must not move.
		mut a := fresh()
		mut b := a
		before := snap(&a)
		apply_op(mut b, op)
		assert snap(&a) == before, 'copy edit leaked into original, op ${op}'
		assert snap(&b) != before, 'op ${op} changed nothing'
		// Edit the original; the copy must not move.
		mut c := fresh()
		mut d := c
		before_d := snap(&d)
		apply_op(mut c, op)
		assert snap(&d) == before_d, 'original edit leaked into copy, op ${op}'
		assert snap(&c) != before_d, 'op ${op} changed nothing'
		// Edit both with a different op; each keeps only its own change.
		mut e := fresh()
		mut f := e
		apply_op(mut f, op)
		after_f := snap(&f)
		apply_op(mut e, (op + 1) % 10)
		assert snap(&f) == after_f, 'second edit leaked, op ${op}'
		// Shared storage would carry the first edit into the second side too.
		mut g := fresh()
		apply_op(mut g, (op + 1) % 10)
		assert snap(&e) == snap(&g), 'first edit leaked, op ${op}'
	}
}

fn test_copy_on_write_unchanged_requests_keep_copy_equal() {
	mut a := fresh()
	mut b := a
	g61 := a.fold(12)!
	assert g61 == false
	g62 := a.unfold(0)!
	assert g62 == false
	g63 := a.reveal_line(1)!
	assert g63 == 0
	assert snap(&a) == snap(&b)
	g64 := a.unfold_all()!
	assert g64 == 1
	assert snap(&a) != snap(&b)
	assert folded_starts(&b) == [12]
}

// Independent brute-force reference model: one bool per document line.
struct MReg {
mut:
	s      int
	e      int
	folded bool
}

struct Model {
mut:
	lines int
	maxr  int
	regs  []MReg
}

struct Rng {
mut:
	st u32
}

fn (mut r Rng) next(n int) int {
	r.st = r.st * 1664525 + 1013904223
	return int((r.st >> 8) % u32(n))
}

fn (md &Model) depth(i int) int {
	mut d := 0
	end1 := md.regs.len
	for j in 0 .. end1 {
		if md.regs[j].s < md.regs[i].s && md.regs[i].e <= md.regs[j].e {
			d++
		}
	}
	return d
}

fn (md &Model) hidden() []bool {
	mut h := []bool{len: md.lines}
	for r in md.regs {
		if r.folded {
			end2 := r.e + 1
			for l in r.s + 1 .. end2 {
				h[l] = true
			}
		}
	}
	return h
}

fn (md &Model) visible() []int {
	h := md.hidden()
	mut v := []int{}
	end3 := md.lines
	for l in 0 .. end3 {
		if !h[l] {
			v << l
		}
	}
	return v
}

fn (md &Model) index_of(start int) int {
	for i, r in md.regs {
		if r.s == start {
			return i
		}
	}
	return -1
}

fn naive_compatible(a Region, b Region) bool {
	if a.start_line == b.start_line {
		return false
	}
	if a.start_line < b.start_line && b.start_line <= a.end_line && a.end_line < b.end_line {
		return false
	}
	if b.start_line < a.start_line && a.start_line <= b.end_line && b.end_line < a.end_line {
		return false
	}
	return true
}

fn (md &Model) accepts(input []Region) bool {
	if input.len > md.maxr {
		return false
	}
	for r in input {
		if r.start_line < 0 || r.start_line >= r.end_line || r.end_line >= md.lines {
			return false
		}
	}
	end4 := input.len
	for i in 0 .. end4 {
		mut depth := 0
		end5 := input.len
		for j in 0 .. end5 {
			if i != j && !naive_compatible(input[i], input[j]) {
				return false
			}
			if input[j].start_line < input[i].start_line && input[i].end_line <= input[j].end_line {
				depth++
			}
		}
		if depth > max_depth_limit {
			return false
		}
	}
	return true
}

fn (mut md Model) set(input []Region) {
	mut next := []MReg{}
	for r in input {
		mut folded := false
		for o in md.regs {
			if o.s == r.start_line && o.e == r.end_line {
				folded = o.folded
			}
		}
		mut at := next.len
		for at > 0 && next[at - 1].s > r.start_line {
			at--
		}
		next.insert(at, MReg{ s: r.start_line, e: r.end_line, folded: folded })
	}
	md.regs = next
}

fn (mut md Model) edit(at int, del int, ins int) {
	mut mapped := []int{len: md.lines}
	end6 := md.lines
	for l in 0 .. end6 {
		mapped[l] = if l < at {
			l
		} else if l < at + del {
			-1
		} else {
			l - del + ins
		}
	}
	mut next := []MReg{}
	for r in md.regs {
		if mapped[r.s] >= 0 && mapped[r.e] >= 0 {
			next << MReg{ s: mapped[r.s], e: mapped[r.e], folded: r.folded }
		}
	}
	md.regs = next
	md.lines = md.lines - del + ins
}

fn gen_regions(mut rng Rng, md &Model) []Region {
	mut cand := []Region{}
	mode := rng.next(5)
	if mode == 0 {
		end7 := rng.next(10)
		for _ in 0 .. end7 {
			cand << rg(rng.next(md.lines + 3) - 1, rng.next(md.lines + 3) - 1)
		}
		return cand
	}
	if mode == 1 {
		for r in md.regs {
			cand << rg(r.s, r.e)
		}
	}
	if md.lines < 2 {
		return cand
	}
	end8 := rng.next(14)
	for _ in 0 .. end8 {
		s := rng.next(md.lines - 1)
		e := s + 1 + rng.next(16)
		if e >= md.lines {
			continue
		}
		next := rg(s, e)
		mut fits := true
		for c in cand {
			if !naive_compatible(c, next) {
				fits = false
			}
		}
		if fits {
			cand << next
		}
	}
	end9 := cand.len
	for i in 0 .. end9 {
		j := rng.next(cand.len)
		cand[i], cand[j] = cand[j], cand[i]
	}
	return cand
}

fn check_all(m &FoldMap, md &Model, rng Rng, step int) {
	vis := md.visible()
	hid := md.hidden()
	assert m.line_count() == md.lines, 'step ${step}'
	assert m.visible_line_count() == vis.len, 'step ${step}'
	assert m.region_count() == md.regs.len, 'step ${step}'
	got := m.regions()
	assert got.len == md.regs.len
	for i, r in md.regs {
		assert got[i] == RegionState{
			start_line: r.s
			end_line:   r.e
			depth:      md.depth(i)
			folded:     r.folded
		}, 'step ${step} region ${i}'
	}
	mut row_of := []int{len: md.lines}
	for row, l in vis {
		row_of[l] = row
	}
	end10 := md.lines
	for l in 0 .. end10 {
		is_hidden := m.is_line_hidden(l) or { panic('hidden') }
		assert is_hidden == hid[l], 'step ${step} line ${l}'
		pos := m.doc_to_visual(l) or { panic('d2v') }
		if hid[l] {
			mut outer := -1
			for r in md.regs {
				if r.folded && r.s < l && l <= r.e && (outer < 0 || r.s < outer) {
					outer = r.s
				}
			}
			want := VisualPos{
				visual_row: row_of[outer]
				doc_line:   outer
				hidden:     true
				folded_by:  outer
			}
			assert pos == want, 'step ${step} line ${l}'
		} else {
			want := VisualPos{
				visual_row: row_of[l]
				doc_line:   l
				folded_by:  -1
			}
			assert pos == want, 'step ${step} line ${l}'
		}
	}
	for row, l in vis {
		back := m.visual_to_doc(row) or { panic('v2d') }
		assert back == l, 'step ${step} row ${row}'
	}
	m80 := e_d2v(m, md.lines)
	assert m80 == bad_line
	m81 := e_v2d(m, vis.len)
	assert m81 == 'foldmap: visual row out of range'
	mut fr := Rng{
		st: rng.st
	}
	for _ in 0 .. 3 {
		first := fr.next(vis.len + 3)
		limit := fr.next(12)
		sl := m.visible_slice(first, limit) or { panic('slice') }
		mut want := []int{}
		end11 := vis.len
		for i in first .. end11 {
			if want.len < limit {
				want << vis[i]
			}
		}
		assert sl == want, 'step ${step} slice ${first} ${limit}'
	}
}

fn test_random_oracle() {
	mut rng := Rng{
		st: 20260512
	}
	mut md := Model{
		lines: 30
		maxr:  8
	}
	mut m := new(md.lines, Options{ max_regions: md.maxr })!
	steps := 4000
	mut seen_set := 0
	mut seen_hidden := 0
	mut seen_nested := 0
	mut seen_edit := 0
	mut seen_changed := 0
	for step in 0 .. steps {
		op := rng.next(12)
		match op {
			0, 1 {
				input := gen_regions(mut rng, &md)
				ok := md.accepts(input)
				msg := e_set(mut m, input)
				assert (msg == '') == ok, 'step ${step} set ${input}'
				if ok {
					md.set(input)
					seen_set++
				}
			}
			2, 3, 4 {
				line := if md.regs.len > 0 && rng.next(10) < 8 {
					md.regs[rng.next(md.regs.len)].s
				} else {
					rng.next(md.lines + 2) - 1
				}
				idx := md.index_of(line)
				if idx < 0 {
					msg := match op {
						2 { e_fold(mut m, line) }
						3 { e_unfold(mut m, line) }
						else { e_toggle(mut m, line) }
					}
					assert msg == 'foldmap: no region at line', 'step ${step}'
				} else {
					was := md.regs[idx].folded
					want := if op == 2 {
						true
					} else if op == 3 {
						false
					} else {
						!was
					}
					got := match op {
						2 { m.fold(line) or { panic('fold') } }
						3 { m.unfold(line) or { panic('unfold') } }
						else { m.toggle(line) or { panic('toggle') } }
					}
					md.regs[idx].folded = want
					assert got == (if op == 4 { want } else { was != want }), 'step ${step}'
					if was != want {
						seen_changed++
					}
				}
			}
			5, 6 {
				want := if op == 5 { true } else { false }
				mut changed := 0
				for mut r in md.regs {
					if r.folded != want {
						r.folded = want
						changed++
					}
				}
				got := if op == 5 {
					m.fold_all() or { panic('fold_all') }
				} else {
					m.unfold_all() or { panic('unfold_all') }
				}
				assert got == changed, 'step ${step}'
			}
			7 {
				level := rng.next(6) - 1
				if level < 0 {
					m82 := e_level(mut m, level)
					assert m82 == 'foldmap: level out of range'
				} else {
					mut changed := 0
					end12 := md.regs.len
					for i in 0 .. end12 {
						want := md.depth(i) >= level
						if md.regs[i].folded != want {
							md.regs[i].folded = want
							changed++
						}
					}
					got := m.fold_to_level(level) or { panic('level') }
					assert got == changed, 'step ${step}'
				}
			}
			8 {
				line := rng.next(md.lines + 2) - 1
				if line < 0 || line >= md.lines {
					m83 := e_reveal(mut m, line)
					assert m83 == bad_line
				} else {
					mut changed := 0
					for mut r in md.regs {
						if r.folded && r.s < line && line <= r.e {
							r.folded = false
							changed++
						}
					}
					got := m.reveal_line(line) or { panic('reveal') }
					assert got == changed, 'step ${step}'
				}
			}
			else {
				at := rng.next(md.lines + 3) - 1
				mut del := rng.next(5) - if rng.next(10) == 0 { 1 } else { 0 }
				mut ins := rng.next(if md.lines < 12 { 7 } else { 4 })
				if rng.next(12) == 0 {
					del = rng.next(md.lines + 4)
				}
				if md.lines > 50 && rng.next(2) == 0 {
					ins = 0
					del += 3
				}
				valid := at >= 0 && at <= md.lines && del >= 0 && ins >= 0 && i64(at) + i64(del) <= i64(md.lines)
					&& i64(md.lines) - i64(del) + i64(ins) <= i64(max_lines)
				msg := e_edit(mut m, at, del, ins)
				assert (msg == '') == valid, 'step ${step} edit ${at} ${del} ${ins}'
				if valid {
					md.edit(at, del, ins)
					seen_edit++
				}
			}
		}
		check_all(&m, &md, rng, step)
		if md.visible().len < md.lines {
			seen_hidden++
		}
		end13 := md.regs.len
		for i in 0 .. end13 {
			if md.depth(i) > 0 {
				seen_nested++
				break
			}
		}
	}
	assert steps >= 3000
	assert seen_set > 200 && seen_edit > 300 && seen_changed > 300
	assert seen_hidden > 500 && seen_nested > 500
}

fn assert_zero_changes(mut m FoldMap) {
	folded := m.fold_all() or { panic('fold_all') }
	unfolded := m.unfold_all() or { panic('unfold_all') }
	assert folded == 0
	assert unfolded == 0
}
