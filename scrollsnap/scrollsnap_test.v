module scrollsnap

import x.json2

const m_uninit = 'scrollsnap: track not initialized'
const m_strict = 'scrollsnap: invalid strictness'
const m_viewport = 'scrollsnap: viewport_size out of range'
const m_content = 'scrollsnap: content_size out of range'
const m_negpad = 'scrollsnap: negative padding'
const m_nosnapport = 'scrollsnap: padding leaves no snapport'
const m_prox = 'scrollsnap: proximity_px out of range'
const m_maxitems = 'scrollsnap: max_items out of range'
const m_toomany = 'scrollsnap: too many items'
const m_align = 'scrollsnap: invalid item align'
const m_offneg = 'scrollsnap: item offset negative'
const m_size = 'scrollsnap: item size below 1'
const m_exceeds = 'scrollsnap: item exceeds content'
const m_dupid = 'scrollsnap: duplicate item id'
const m_decrease = 'scrollsnap: item offsets decrease'

// ---------- helpers: every error-returning call lives outside assert ----------

fn base_opts() Options {
	return Options{
		viewport_size: 100
		content_size:  1000
		pad_start:     10
		pad_end:       20
		proximity_px:  5
		max_items:     16
	}
}

// Targets with base_opts: [0, 190, 275, 420, 900, 900], max_scroll 900.
fn base_items() []Item {
	return [
		Item{
			id:     1
			offset: 0
			size:   50
		},
		Item{
			id:     2
			offset: 200
			size:   40
		},
		Item{
			id:     3
			offset: 300
			size:   41
			align:  .center
		},
		Item{
			id:     4
			offset: 400
			size:   100
			align:  .end
		},
		Item{
			id:     5
			offset: 950
			size:   50
			align:  .end
		},
		Item{
			id:     6
			offset: 950
			size:   30
		},
	]
}

fn one(id int, off i64, size i64) Item {
	return Item{
		id:     id
		offset: off
		size:   size
	}
}

fn with_stops(items []Item, ids []int) []Item {
	mut out := []Item{}
	for it in items {
		out << Item{
			...it
			always_stop: it.id in ids
		}
	}
	return out
}

fn base_track(strictness Strictness) !Track {
	mut t := new(Options{
		...base_opts()
		strictness: strictness
	})!
	t.set_items(base_items())!
	return t
}

fn new_msg(o Options) string {
	new(o) or { return err.msg() }
	return ''
}

fn items_msg(mut t Track, items []Item) string {
	t.set_items(items) or { return err.msg() }
	return ''
}

fn viewport_msg(mut t Track, viewport i64, content i64) string {
	t.set_viewport(viewport, content) or { return err.msg() }
	return ''
}

fn clear_msg(mut t Track) string {
	t.clear() or { return err.msg() }
	return ''
}

// Messages of the four read operations that must fail on an uninitialized Track.
fn query_msgs(t Track) []string {
	mut out := []string{}
	_ = t.snap_nearest(0) or {
		out << err.msg()
		SnapResult{}
	}
	_ = t.snap_fling(0, 1) or {
		out << err.msg()
		SnapResult{}
	}
	_ = t.step_next(0) or {
		out << err.msg()
		SnapResult{}
	}
	_ = t.step_prev(0) or {
		out << err.msg()
		SnapResult{}
	}
	return out
}

fn expect(r SnapResult, snapped bool, pos i64, idx int, id int, what string) {
	assert r.snapped == snapped, what
	assert r.target_pos == pos, what
	assert r.item_index == idx, what
	assert r.item_id == id, what
}

fn expect_unsnapped(r SnapResult, pos i64, what string) {
	expect(r, false, pos, -1, -1, what)
}

struct OptCase {
	what string
	o    Options
	want string
}

fn bad_strictness(n int) Strictness {
	return unsafe { Strictness(n) }
}

fn bad_align(n int) Align {
	return unsafe { Align(n) }
}

// ---------- constants, defaults, construction ----------

fn test_constants_and_defaults() {
	assert max_items_limit == 8192
	assert default_max_items == 1024
	assert max_coord == i64(1_000_000_000_000)
	assert max_viewport == i64(1_000_000_000)
	o := Options{}
	assert o.max_items == default_max_items
	r := SnapResult{}
	assert !r.snapped
	assert r.item_index == -1
	assert r.item_id == -1
	assert r.target_pos == 0
}

fn test_new_accepts_inclusive_bounds() {
	ok := [
		Options{
			viewport_size: 1
		},
		Options{
			viewport_size: max_viewport
			content_size:  max_coord
		},
		Options{
			viewport_size: 100
			content_size:  0
		},
		Options{
			viewport_size: 100
			pad_start:     99
		},
		Options{
			viewport_size: 100
			pad_end:       99
		},
		Options{
			viewport_size: 100
			pad_start:     60
			pad_end:       39
		},
		Options{
			viewport_size: 100
			proximity_px:  0
		},
		Options{
			viewport_size: 100
			proximity_px:  max_viewport
		},
		Options{
			viewport_size: 100
			max_items:     1
		},
		Options{
			viewport_size: 100
			max_items:     max_items_limit
		},
		Options{
			strictness:    .proximity
			viewport_size: 100
		},
	]
	for o in ok {
		msg := new_msg(o)
		assert msg == ''
	}
	t := new(Options{
		viewport_size: max_viewport
		content_size:  max_coord
	})!
	assert t.max_scroll() == max_coord - max_viewport
	assert t.len() == 0
}

// Each case breaks exactly one rule. A viewport below 1 can never leave room
// for padding, so the earlier viewport rule is the one that must report it.
fn test_new_rejects_one_rule_at_a_time() {
	b := base_opts()
	cases := [
		OptCase{'strictness -1', Options{
			...b
			strictness: bad_strictness(-1)
		}, m_strict},
		OptCase{'strictness 2', Options{
			...b
			strictness: bad_strictness(2)
		}, m_strict},
		OptCase{'strictness -2147483647', Options{
			...b
			strictness: bad_strictness(-2147483647)
		}, m_strict},
		OptCase{'strictness 2147483647', Options{
			...b
			strictness: bad_strictness(2147483647)
		}, m_strict},
		OptCase{'viewport 0', Options{
			...b
			viewport_size: 0
		}, m_viewport},
		OptCase{'viewport -1', Options{
			...b
			viewport_size: -1
		}, m_viewport},
		OptCase{'viewport min_i64', Options{
			...b
			viewport_size: min_i64
		}, m_viewport},
		OptCase{'viewport max+1', Options{
			...b
			viewport_size: max_viewport + 1
		}, m_viewport},
		OptCase{'viewport max_i64', Options{
			...b
			viewport_size: max_i64
		}, m_viewport},
		OptCase{'content -1', Options{
			...b
			content_size: -1
		}, m_content},
		OptCase{'content min_i64', Options{
			...b
			content_size: min_i64
		}, m_content},
		OptCase{'content max+1', Options{
			...b
			content_size: max_coord + 1
		}, m_content},
		OptCase{'content max_i64', Options{
			...b
			content_size: max_i64
		}, m_content},
		OptCase{'pad_start -1', Options{
			...b
			pad_start: -1
			pad_end:   0
		}, m_negpad},
		OptCase{'pad_end -1', Options{
			...b
			pad_start: 0
			pad_end:   -1
		}, m_negpad},
		OptCase{'pad_start min_i64', Options{
			...b
			pad_start: min_i64
			pad_end:   0
		}, m_negpad},
		OptCase{'pad_end min_i64', Options{
			...b
			pad_start: 0
			pad_end:   min_i64
		}, m_negpad},
		OptCase{'pad_start == viewport', Options{
			...b
			pad_start: 100
			pad_end:   0
		}, m_nosnapport},
		OptCase{'pad_end == viewport', Options{
			...b
			pad_start: 0
			pad_end:   100
		}, m_nosnapport},
		OptCase{'pads sum == viewport', Options{
			...b
			pad_start: 50
			pad_end:   50
		}, m_nosnapport},
		OptCase{'pads sum viewport+1', Options{
			...b
			pad_start: 51
			pad_end:   50
		}, m_nosnapport},
		OptCase{'pad_start max_i64', Options{
			...b
			pad_start: max_i64
			pad_end:   0
		}, m_nosnapport},
		OptCase{'pad_end max_i64', Options{
			...b
			pad_start: 0
			pad_end:   max_i64
		}, m_nosnapport},
		OptCase{'both pads max_i64 (sum overflows)', Options{
			...b
			pad_start: max_i64
			pad_end:   max_i64
		}, m_nosnapport},
		OptCase{'proximity -1', Options{
			...b
			proximity_px: -1
		}, m_prox},
		OptCase{'proximity min_i64', Options{
			...b
			proximity_px: min_i64
		}, m_prox},
		OptCase{'proximity max+1', Options{
			...b
			proximity_px: max_viewport + 1
		}, m_prox},
		OptCase{'proximity max_i64', Options{
			...b
			proximity_px: max_i64
		}, m_prox},
		OptCase{'max_items 0', Options{
			...b
			max_items: 0
		}, m_maxitems},
		OptCase{'max_items -1', Options{
			...b
			max_items: -1
		}, m_maxitems},
		OptCase{'max_items min_int', Options{
			...b
			max_items: min_int
		}, m_maxitems},
		OptCase{'max_items limit+1', Options{
			...b
			max_items: max_items_limit + 1
		}, m_maxitems},
		OptCase{'max_items max_int', Options{
			...b
			max_items: max_int
		}, m_maxitems},
	]
	for c in cases {
		msg := new_msg(c.o)
		assert msg == c.want, c.what
	}
	zero := new_msg(Options{})
	assert zero == m_viewport
}

fn test_error_text_never_echoes_input() {
	a := new_msg(Options{
		...base_opts()
		viewport_size: i64(123456789012)
	})
	b := new_msg(Options{
		...base_opts()
		viewport_size: -987654321
	})
	assert a == b
	assert !a.contains('1234')
	assert !b.contains('9876')
	mut t := new(base_opts())!
	c := items_msg(mut t, [
		Item{
			id:     424242
			offset: 5555555
			size:   1
		},
	])
	assert c == m_exceeds
	assert !c.contains('4242')
	assert !c.contains('5555')
}

// ---------- exact snap-point math ----------

fn test_snap_target_math() {
	t := base_track(.mandatory)!
	assert t.snap_positions() == [i64(0), 190, 275, 420, 900, 900]
	assert t.max_scroll() == 900
	assert t.len() == 6
}

fn test_center_uses_truncating_halves() {
	// eff 8 (even), size 5 (odd): 10 + 2 - 4
	mut t := new(Options{
		viewport_size: 8
		content_size:  100
	})!
	t.set_items([
		Item{
			id:     1
			offset: 10
			size:   5
			align:  .center
		},
	])!
	assert t.snap_positions() == [i64(8)]
	// eff 7 (odd), size 6 (even): 10 + 3 - 3
	mut u := new(Options{
		viewport_size: 7
		content_size:  100
	})!
	u.set_items([
		Item{
			id:     1
			offset: 10
			size:   6
			align:  .center
		},
	])!
	assert u.snap_positions() == [i64(10)]
	// asymmetric padding: eff 37 -> 18; 100 + 10 - 3 - 18
	mut v := new(Options{
		viewport_size: 50
		content_size:  500
		pad_start:     3
		pad_end:       10
	})!
	v.set_items([
		Item{
			id:     1
			offset: 100
			size:   21
			align:  .center
		},
	])!
	assert v.snap_positions() == [i64(89)]
}

fn test_start_and_end_use_their_own_pad() {
	mut t := new(Options{
		viewport_size: 50
		content_size:  500
		pad_start:     3
		pad_end:       7
	})!
	t.set_items([
		Item{
			id:     1
			offset: 100
			size:   30
		},
		Item{
			id:     2
			offset: 100
			size:   30
			align:  .end
		},
	])!
	assert t.snap_positions() == [i64(97), 87]
}

fn test_targets_clamp_into_scroll_range() {
	mut t := new(Options{
		viewport_size: 100
		content_size:  300
	})!
	t.set_items([
		Item{
			id:     1
			offset: 0
			size:   10
			align:  .end
		},
		Item{
			id:     2
			offset: 290
			size:   10
			align:  .start
		},
	])!
	assert t.max_scroll() == 200
	assert t.snap_positions() == [i64(0), 200]
	// content smaller than viewport: nothing can scroll
	mut s := new(Options{
		viewport_size: 100
		content_size:  50
	})!
	s.set_items([
		Item{
			id:     1
			offset: 20
			size:   30
			align:  .start
		},
	])!
	assert s.max_scroll() == 0
	assert s.snap_positions() == [i64(0)]
	// content equal to viewport
	e := new(Options{
		viewport_size: 100
		content_size:  100
	})!
	assert e.max_scroll() == 0
}

// ---------- items validation ----------

fn test_items_rejected_one_rule_at_a_time() {
	mut t := new(base_opts())!
	cases := [
		[Item{
			id:     1
			offset: 0
			size:   1
			align:  bad_align(-1)
		}],
		[Item{
			id:     1
			offset: 0
			size:   1
			align:  bad_align(3)
		}],
		[Item{
			id:     1
			offset: 0
			size:   1
			align:  bad_align(-2147483647)
		}],
		[Item{
			id:     1
			offset: 0
			size:   1
			align:  bad_align(2147483647)
		}],
		[one(1, -1, 1)],
		[one(1, min_i64, 1)],
		[one(1, 0, 0)],
		[one(1, 0, -1)],
		[one(1, 0, min_i64)],
		[one(1, 0, 1001)],
		[one(1, 999, 2)],
		[one(1, 1000, 1)],
		[one(1, max_i64, 1)],
		[one(1, 0, max_i64)],
		[one(1, 10, 10), one(2, 9, 1)],
		[one(1, 10, 1), one(2, 20, 1), one(3, 19, 1)],
		[one(7, 0, 1), one(8, 1, 1), one(7, 2, 1)],
		[one(7, 0, 1), one(7, 1, 1)],
		[one(min_int, 0, 1), one(min_int, 1, 1)],
	]
	wants := [m_align, m_align, m_align, m_align, m_offneg, m_offneg, m_size, m_size, m_size,
		m_exceeds, m_exceeds, m_exceeds, m_exceeds, m_exceeds, m_decrease, m_decrease, m_dupid,
		m_dupid, m_dupid]
	assert cases.len == wants.len
	for i in 0 .. cases.len {
		msg := items_msg(mut t, cases[i])
		assert msg == wants[i], 'case ${i}'
	}
	assert t.len() == 0
}

// Each case breaks two neighboring rules, and the earlier rule's error wins.
fn test_item_rules_report_the_first_broken_rule() {
	mut t := new(Options{
		...base_opts()
		max_items: 3
	})!
	cases := [
		[Item{
			id:     1
			offset: 0
			size:   1
			align:  bad_align(3)
		}, one(2, 0, 1), one(3, 0, 1), one(4, 0, 1)],
		[Item{
			id:     1
			offset: -1
			size:   1
			align:  bad_align(3)
		}],
		[one(1, -1, 0)],
		[one(1, 1001, 0)],
		[one(1, 10, 1), one(2, 5, 996)],
		[one(9, 2, 1), one(9, 1, 1)],
	]
	wants := [m_toomany, m_align, m_offneg, m_size, m_exceeds, m_decrease]
	assert cases.len == wants.len
	for i in 0 .. cases.len {
		msg := items_msg(mut t, cases[i])
		assert msg == wants[i], 'case ${i}'
	}
	assert t.len() == 0
}

fn test_items_accept_edges() {
	mut t := new(base_opts())!
	// exact fit at the end, equal offsets, overlapping items, extreme ids
	msg := items_msg(mut t, [one(min_int, 0, 1000), one(max_int, 0, 1), one(0, 0, 1), one(-1, 999, 1),
		one(5, 999, 1)])
	assert msg == ''
	assert t.len() == 5
	msg2 := items_msg(mut t, []Item{})
	assert msg2 == ''
	assert t.len() == 0
}

fn test_max_items_boundary_is_per_track() {
	mut small := new(Options{
		...base_opts()
		max_items: 4
	})!
	mut four := []Item{}
	for i in 0 .. 4 {
		four << one(i, i, 1)
	}
	four_msg := items_msg(mut small, four)
	assert four_msg == ''
	four << one(4, 4, 1)
	five_msg := items_msg(mut small, four)
	assert five_msg == m_toomany
	assert small.len() == 4

	mut dflt := new(Options{
		viewport_size: 10
		content_size:  5000
	})!
	mut many := []Item{}
	for i in 0 .. default_max_items {
		many << one(i, i, 1)
	}
	ok_msg := items_msg(mut dflt, many)
	assert ok_msg == ''
	many << one(default_max_items, default_max_items, 1)
	over_msg := items_msg(mut dflt, many)
	assert over_msg == m_toomany

	mut big := new(Options{
		viewport_size: 10
		content_size:  20000
		max_items:     max_items_limit
	})!
	mut all := []Item{}
	for i in 0 .. max_items_limit {
		all << one(i, i, 1)
	}
	all_msg := items_msg(mut big, all)
	assert all_msg == ''
	assert big.len() == max_items_limit
	all << one(max_items_limit, max_items_limit, 1)
	over_all := items_msg(mut big, all)
	assert over_all == m_toomany
	assert big.len() == max_items_limit
}

fn test_failed_set_items_is_atomic() {
	mut t := base_track(.mandatory)!
	before := t.snap_positions()
	mut hits := []SnapResult{}
	for p in before {
		hits << t.snap_nearest(p)!
	}
	msg := items_msg(mut t, [
		Item{
			id:     1
			offset: 0
			size:   10
		},
		Item{
			id:     2
			offset: 5
			size:   10
		},
		Item{
			id:     2
			offset: 6
			size:   10
		},
	])
	assert msg == m_dupid
	assert t.len() == 6
	assert t.snap_positions() == before
	// the stored items too: ids and indexes reached at every target are unchanged
	for i, p in before {
		got := t.snap_nearest(p)!
		assert got == hits[i], 'target ${p}'
	}
}

fn test_set_items_copies_caller_slice() {
	mut src := base_items()
	mut t := new(base_opts())!
	t.set_items(src)!
	src[0] = Item{
		id:     99
		offset: 500
		size:   5
	}
	src[1] = Item{
		id:     98
		offset: 600
		size:   5
	}
	assert t.snap_positions() == [i64(0), 190, 275, 420, 900, 900]
	r := t.snap_nearest(0)!
	expect(r, true, 0, 0, 1, 'caller edit leaked')
}

fn test_snap_positions_returns_copy() {
	t := base_track(.mandatory)!
	mut p := t.snap_positions()
	p[0] = 777
	p << 5
	assert t.snap_positions() == [i64(0), 190, 275, 420, 900, 900]
}

// Stored and returned slices hold exactly their items, so an append to any of
// them reallocates instead of writing into storage that a copy still shares.
fn test_storage_is_exact_length() {
	mut t := new(base_opts())!
	assert t.items.cap == 0
	assert t.targets.cap == 0
	mut src := []Item{cap: 64}
	src << base_items()
	t.set_items(src)!
	assert t.items.len == 6
	assert t.items.cap == 6
	assert t.targets.len == 6
	assert t.targets.cap == 6
	p := t.snap_positions()
	assert p.len == 6
	assert p.cap == 6
	t.set_viewport(200, 1000)!
	assert t.targets.len == 6
	assert t.targets.cap == 6
	t.clear()!
	assert t.items.cap == 0
	assert t.targets.cap == 0
	assert t.snap_positions().cap == 0
}

// ---------- snap_nearest ----------

fn test_snap_nearest_mandatory() {
	t := base_track(.mandatory)!
	expect(t.snap_nearest(0)!, true, 0, 0, 1, 'at 0')
	expect(t.snap_nearest(94)!, true, 0, 0, 1, '94')
	expect(t.snap_nearest(95)!, true, 0, 0, 1, 'tie goes to smaller target')
	expect(t.snap_nearest(96)!, true, 190, 1, 2, '96')
	expect(t.snap_nearest(232)!, true, 190, 1, 2, '232')
	expect(t.snap_nearest(233)!, true, 275, 2, 3, '233')
	expect(t.snap_nearest(700)!, true, 900, 4, 5, 'equal targets: lower index')
	expect(t.snap_nearest(-5)!, true, 0, 0, 1, 'below zero')
	expect(t.snap_nearest(min_i64)!, true, 0, 0, 1, 'min_i64')
	expect(t.snap_nearest(5000)!, true, 900, 4, 5, 'above max_scroll')
	expect(t.snap_nearest(max_i64)!, true, 900, 4, 5, 'max_i64')
}

fn test_snap_nearest_tie_prefers_smaller_target_over_lower_index() {
	mut t := new(Options{
		viewport_size: 100
		content_size:  1000
	})!
	t.set_items([
		Item{
			id:     1
			offset: 0
			size:   300
			align:  .end
		},
		Item{
			id:     2
			offset: 10
			size:   5
		},
	])!
	assert t.snap_positions() == [i64(200), 10]
	expect(t.snap_nearest(105)!, true, 10, 1, 2, 'tie across unsorted targets')
}

fn test_snap_nearest_proximity_boundary() {
	t := base_track(.proximity)!
	expect(t.snap_nearest(3)!, true, 0, 0, 1, 'within')
	expect(t.snap_nearest(5)!, true, 0, 0, 1, 'gap == proximity_px snaps')
	expect_unsnapped(t.snap_nearest(6)!, 6, 'gap == proximity_px + 1')
	expect(t.snap_nearest(195)!, true, 190, 1, 2, 'upper side, gap 5')
	expect_unsnapped(t.snap_nearest(196)!, 196, 'upper side, gap 6')
	expect(t.snap_nearest(2000)!, true, 900, 4, 5, 'clamped onto last target')
	expect(t.snap_nearest(min_i64 + 100)!, true, 0, 0, 1, 'far below clamps onto target 0')
}

fn test_snap_nearest_proximity_zero_needs_exact_hit() {
	mut t := new(Options{
		...base_opts()
		strictness:   .proximity
		proximity_px: 0
	})!
	t.set_items(base_items())!
	expect(t.snap_nearest(190)!, true, 190, 1, 2, 'exact')
	expect_unsnapped(t.snap_nearest(191)!, 191, 'one off')
	expect_unsnapped(t.snap_nearest(189)!, 189, 'one off below')
}

fn test_snap_nearest_proximity_max_px_always_snaps() {
	mut t := new(Options{
		...base_opts()
		strictness:   .proximity
		proximity_px: max_viewport
	})!
	t.set_items(base_items())!
	expect(t.snap_nearest(600)!, true, 420, 3, 4, 'huge proximity behaves mandatory')
}

fn test_snap_nearest_without_items_never_snaps() {
	for s in [Strictness.mandatory, Strictness.proximity] {
		t := new(Options{
			...base_opts()
			strictness: s
		})!
		expect_unsnapped(t.snap_nearest(40)!, 40, 'empty')
		expect_unsnapped(t.snap_nearest(max_i64)!, 900, 'empty max')
		expect_unsnapped(t.snap_nearest(min_i64)!, 0, 'empty min')
		expect_unsnapped(t.snap_fling(0, 500)!, 500, 'empty fling')
		expect_unsnapped(t.step_next(10)!, 10, 'empty next')
		expect_unsnapped(t.step_prev(10)!, 10, 'empty prev')
		assert t.snap_positions().len == 0
	}
}

// ---------- snap_fling ----------

fn test_fling_stops_at_first_always_stop_forward() {
	items := with_stops(base_items(), [2, 4, 6])
	mut t := new(base_opts())!
	t.set_items(items)!
	expect(t.snap_fling(0, 400)!, true, 190, 1, 2, 'barrier before nearest 420')
	expect(t.snap_fling(0, 600)!, true, 190, 1, 2, 'first of two barriers')
	expect(t.snap_fling(190, 400)!, true, 420, 3, 4, 'start target is not strictly between')
	expect(t.snap_fling(300, 120)!, true, 420, 3, 4, 'end target is not strictly between')
	expect(t.snap_fling(191, 100)!, true, 275, 2, 3, 'no barrier: nearest to 291')
	expect(t.snap_fling(420, 480)!, true, 900, 4, 5, 'nearest at end, lower index')
}

fn test_fling_stops_at_first_always_stop_backward() {
	items := with_stops(base_items(), [2, 4, 6])
	mut t := new(base_opts())!
	t.set_items(items)!
	expect(t.snap_fling(900, -900)!, true, 420, 3, 4, 'first barrier going back')
	expect(t.snap_fling(420, -300)!, true, 190, 1, 2, 'start barrier excluded')
	expect(t.snap_fling(500, -60)!, true, 420, 3, 4, 'nearest to 440, no barrier between')
	expect(t.snap_fling(250, -250)!, true, 190, 1, 2, 'barrier above end 0')
}

fn test_fling_non_stop_items_are_not_barriers() {
	t := base_track(.mandatory)!
	expect(t.snap_fling(0, 450)!, true, 420, 3, 4, 'no always_stop items')
	expect(t.snap_fling(0, 0)!, true, 0, 0, 1, 'zero delta')
	expect(t.snap_fling(200, 0)!, true, 190, 1, 2, 'zero delta nearest')
}

fn test_fling_barrier_beats_proximity() {
	mut t := new(Options{
		...base_opts()
		strictness: .proximity
	})!
	t.set_items(with_stops(base_items(), [2]))!
	expect(t.snap_fling(0, 400)!, true, 190, 1, 2, 'barrier snaps regardless of strictness')
	// without barrier the proximity rule applies at the projected end
	u := base_track(.proximity)!
	expect_unsnapped(u.snap_fling(0, 250)!, 250, 'end too far from any target')
	expect(u.snap_fling(0, 273)!, true, 275, 2, 3, 'end within proximity')
}

fn test_fling_barrier_tie_takes_lower_index() {
	mut t := new(base_opts())!
	mut items := [one(10, 600, 50), one(11, 600, 50), one(12, 700, 10)]
	items = with_stops(items, [10, 11])
	t.set_items(items)!
	assert t.snap_positions() == [i64(590), 590, 690]
	expect(t.snap_fling(0, 800)!, true, 590, 0, 10, 'forward equal barrier targets')
	expect(t.snap_fling(900, -900)!, true, 590, 0, 10, 'backward equal barrier targets')
}

fn test_fling_is_overflow_free_at_extremes() {
	t := base_track(.mandatory)!
	// max_i64 + max_i64 would wrap negative: must clamp to max_scroll
	expect(t.snap_fling(max_i64, max_i64)!, true, 900, 4, 5, 'positive overflow')
	// min_i64 - 2 would wrap positive: must clamp to 0
	expect(t.snap_fling(min_i64, -2)!, true, 0, 0, 1, 'negative overflow')
	expect(t.snap_fling(min_i64, min_i64)!, true, 0, 0, 1, 'both min')
	expect(t.snap_fling(max_i64, min_i64)!, true, 0, 0, 1, 'sum -1 clamps to 0')
	expect(t.snap_fling(min_i64, max_i64)!, true, 0, 0, 1, 'sum -1 clamps to 0 (other order)')
	expect(t.snap_fling(0, max_i64)!, true, 900, 4, 5, 'huge forward')
	expect(t.snap_fling(900, min_i64)!, true, 0, 0, 1, 'huge backward')
	expect(t.snap_fling(max_i64, -1)!, true, 900, 4, 5, 'start above range stays clamped')
	// a stop barrier is still honored from an out-of-range start
	mut s := new(base_opts())!
	s.set_items(with_stops(base_items(), [4]))!
	expect(s.snap_fling(max_i64, min_i64)!, true, 420, 3, 4, 'backward from clamped start')
	expect(s.snap_fling(min_i64, max_i64)!, true, 0, 0, 1, 'start clamps to 0, end clamps to 0')
}

// ---------- step_next / step_prev ----------

fn test_step_next_and_prev() {
	t := base_track(.mandatory)!
	expect(t.step_next(0)!, true, 190, 1, 2, 'next from 0')
	expect(t.step_next(190)!, true, 275, 2, 3, 'strictly greater')
	expect(t.step_next(191)!, true, 275, 2, 3, 'next from 191')
	expect(t.step_next(420)!, true, 900, 4, 5, 'lowest index among equal targets')
	expect(t.step_next(900)!, true, 900, 4, 5, 'nothing above: nearest')
	expect(t.step_next(min_i64)!, true, 190, 1, 2, 'min_i64 clamps to 0')
	expect(t.step_next(max_i64)!, true, 900, 4, 5, 'max_i64 clamps to max_scroll')
	expect(t.step_prev(900)!, true, 420, 3, 4, 'prev from 900')
	expect(t.step_prev(420)!, true, 275, 2, 3, 'strictly smaller')
	expect(t.step_prev(191)!, true, 190, 1, 2, 'prev from 191')
	expect(t.step_prev(190)!, true, 0, 0, 1, 'prev from 190')
	expect(t.step_prev(0)!, true, 0, 0, 1, 'nothing below: nearest')
	expect(t.step_prev(max_i64)!, true, 420, 3, 4, 'max_i64 clamps')
	expect(t.step_prev(min_i64)!, true, 0, 0, 1, 'min_i64 clamps')
}

fn test_step_fallback_and_strictness() {
	mut t := new(Options{
		...base_opts()
		strictness: .proximity
	})!
	t.set_items([
		Item{
			id:     1
			offset: 0
			size:   50
		},
		Item{
			id:     2
			offset: 200
			size:   40
		},
	])!
	// explicit steps ignore proximity when a target exists in that direction
	expect(t.step_next(0)!, true, 190, 1, 2, 'far target still stepped to')
	expect(t.step_prev(800)!, true, 190, 1, 2, 'prev ignores proximity')
	// fallback uses the nearest rule, which does honor proximity
	expect_unsnapped(t.step_next(500)!, 500, 'too far from last target')
	expect(t.step_next(193)!, true, 190, 1, 2, 'close enough: nearest')
	m := base_track(.mandatory)!
	expect(m.step_next(5)!, true, 190, 1, 2, 'mandatory')
}

fn test_step_scans_unsorted_targets() {
	mut t := new(Options{
		viewport_size: 100
		content_size:  1000
	})!
	t.set_items([
		Item{
			id:     1
			offset: 0
			size:   300
			align:  .end
		},
		Item{
			id:     2
			offset: 10
			size:   5
		},
		Item{
			id:     3
			offset: 20
			size:   5
		},
	])!
	assert t.snap_positions() == [i64(200), 10, 20]
	expect(t.step_next(0)!, true, 10, 1, 2, 'smallest above, not first in order')
	expect(t.step_next(10)!, true, 20, 2, 3, 'next above 10')
	expect(t.step_prev(300)!, true, 200, 0, 1, 'largest below')
	expect(t.step_prev(200)!, true, 20, 2, 3, 'largest below 200')
}

// ---------- set_viewport / clear ----------

fn test_set_viewport_recomputes_targets() {
	mut t := base_track(.mandatory)!
	msg := viewport_msg(mut t, 200, 1000)
	assert msg == ''
	assert t.max_scroll() == 800
	assert t.snap_positions() == [i64(0), 190, 225, 320, 800, 800]
	expect(t.snap_nearest(10_000)!, true, 800, 4, 5, 'new clamp')
	msg2 := viewport_msg(mut t, 100, 5000)
	assert msg2 == ''
	assert t.max_scroll() == 4900
	assert t.snap_positions() == [i64(0), 190, 275, 420, 920, 940]
}

fn test_set_viewport_rejects_one_rule_at_a_time() {
	mut t := base_track(.mandatory)!
	before := t.snap_positions()
	cases := [
		[max_viewport + 1, i64(1000)],
		[i64(-1), 1000],
		[i64(30), 1000], // pad_start 10 + pad_end 20 == viewport
		[i64(100), -1],
		[i64(100), max_coord + 1],
		[i64(100), 999], // last item ends at 1000
		[i64(100), 949], // both trailing items end past content
	]
	wants := [m_viewport, m_viewport, m_nosnapport, m_content, m_content, m_exceeds, m_exceeds]
	assert cases.len == wants.len
	for i in 0 .. cases.len {
		msg := viewport_msg(mut t, cases[i][0], cases[i][1])
		assert msg == wants[i], 'case ${i}'
		assert t.snap_positions() == before, 'state changed in case ${i}'
		assert t.max_scroll() == 900
	}
	ok := viewport_msg(mut t, 31, 1000)
	assert ok == ''
	ok2 := viewport_msg(mut t, 1000, max_coord)
	assert ok2 == ''
}

fn test_set_viewport_boundaries() {
	mut t := new(Options{
		viewport_size: 100
		content_size:  100
	})!
	for c in [[max_viewport, max_coord], [i64(1), 0], [i64(1), 1], [i64(1), 2]] {
		msg := viewport_msg(mut t, c[0], c[1])
		assert msg == ''
		want := if c[1] > c[0] { c[1] - c[0] } else { i64(0) }
		assert t.max_scroll() == want
	}
}

fn test_clear_replaces_items_and_keeps_options() {
	mut t := base_track(.mandatory)!
	msg := clear_msg(mut t)
	assert msg == ''
	assert t.len() == 0
	assert t.max_scroll() == 900
	assert t.snap_positions().len == 0
	expect_unsnapped(t.snap_nearest(10)!, 10, 'cleared')
	msg2 := items_msg(mut t, base_items())
	assert msg2 == ''
	assert t.len() == 6
	msg3 := clear_msg(mut t)
	assert msg3 == ''
	msg4 := clear_msg(mut t)
	assert msg4 == ''
}

// ---------- zero value and forged values fail closed ----------

fn assert_fails_closed(t Track, what string) {
	mut m := t
	assert m.len() == 0, what
	assert m.max_scroll() == 0, what
	assert m.snap_positions().len == 0, what
	good := [
		Item{
			id:     1
			offset: 0
			size:   1
		},
	]
	items_err := items_msg(mut m, good)
	viewport_err := viewport_msg(mut m, 100, 1000)
	bad_viewport_err := viewport_msg(mut m, 0, -1)
	clear_err := clear_msg(mut m)
	assert items_err == m_uninit, what
	assert viewport_err == m_uninit, what
	assert bad_viewport_err == m_uninit, what
	assert clear_err == m_uninit, what
	msgs := query_msgs(m)
	assert msgs == [m_uninit, m_uninit, m_uninit, m_uninit], what
	assert m.len() == 0, what
}

fn test_zero_value_fails_closed() {
	assert_fails_closed(Track{}, 'zero value')
}

// fails_closed repeats the checks of assert_fails_closed without asserting, so
// a value that only some decoders produce adds one assert on every V version.
fn fails_closed(t Track) bool {
	mut m := t
	if m.len() != 0 || m.max_scroll() != 0 || m.snap_positions().len != 0 {
		return false
	}
	good := [Item{
		id:     1
		offset: 0
		size:   1
	}]
	if items_msg(mut m, good) != m_uninit {
		return false
	}
	if viewport_msg(mut m, 100, 1000) != m_uninit || viewport_msg(mut m, 0, -1) != m_uninit
		|| clear_msg(mut m) != m_uninit {
		return false
	}
	return query_msgs(m) == [m_uninit, m_uninit, m_uninit, m_uninit] && m.len() == 0
}

fn test_forged_json_fails_closed() {
	forged := [
		'{}',
		'{"initialized":true}',
		'{"initialized":true,"items":[],"targets":[]}',
		'{"initialized":true,"items":[{"id":1,"offset":0,"size":5}],"targets":[0]}',
		'{"initialized":true,"opts":{"viewport_size":100,"content_size":1000,"max_items":8}}',
		'{"opts":{"viewport_size":100,"content_size":1000,"max_items":8},"items":[{"id":1,"offset":0,"size":5}],"targets":[0],"initialized":true}',
		'{"Initialized":true,"targets":[7,8,9]}',
		'{"unknown":{"nested":[1,2,3]}}',
	]
	mut decoded := 0
	for src in forged {
		t := json2.decode[Track](src) or { continue }
		decoded++
		assert_fails_closed(t, src)
	}
	assert decoded == 8
	// A JSON array may be rejected or decoded depending on the V version; either
	// way a decoded value must still fail closed.
	arr_closed := if arr := json2.decode[Track]('[1,2]') { fails_closed(arr) } else { true }
	assert arr_closed
	// Forged Options must also be rejected by new().
	bad_opts := [
		'{}',
		'{"viewport_size":100,"content_size":1000,"max_items":99999}',
		'{"viewport_size":100,"content_size":-1,"max_items":4}',
	]
	wants := [m_viewport, m_maxitems, m_content]
	mut decoded_opts := 0
	for i in 0 .. bad_opts.len {
		o := json2.decode[Options](bad_opts[i]) or { continue }
		decoded_opts++
		msg := new_msg(o)
		assert msg == wants[i], bad_opts[i]
	}
	assert decoded_opts == 3
	// Enum values forged through JSON: a decoder may refuse them, but one that
	// accepts them must leave them to the range checks.
	strict_src := '{"viewport_size":100,"content_size":1000,"strictness":7}'
	strict_closed := if o := json2.decode[Options](strict_src) {
		new_msg(o) == m_strict
	} else {
		true
	}
	assert strict_closed
	mut t := new(base_opts())!
	align_src := '{"id":1,"offset":0,"size":5,"align":9}'
	align_closed := if it := json2.decode[Item](align_src) {
		items_msg(mut t, [it]) == m_align
	} else {
		true
	}
	assert align_closed
	assert t.len() == 0
}

// ---------- copy-on-write ----------

fn partial_track() !Track {
	mut t := new(Options{
		viewport_size: 100
		content_size:  1000
		max_items:     8
	})!
	t.set_items([
		Item{
			id:     1
			offset: 0
			size:   100
		},
		Item{
			id:     2
			offset: 300
			size:   100
		},
		Item{
			id:     3
			offset: 600
			size:   100
		},
	])!
	return t
}

// A Track holding 3 items with room for 8, built with spare slice capacity so an
// in-place append or truncate-and-refill would write through shared storage.
fn spare_capacity_track() !Track {
	mut t := new(Options{
		viewport_size: 100
		content_size:  1000
		max_items:     8
	})!
	mut items := []Item{cap: 16}
	mut targets := []i64{cap: 16}
	for i in 0 .. 3 {
		items << Item{
			id:     i + 1
			offset: i64(i) * 300
			size:   100
		}
		targets << i64(i) * 300
	}
	t.items = items
	t.targets = targets
	return t
}

fn cow_mutate(mut t Track, kind int) {
	match kind {
		0 {
			// same count, different values
			msg := items_msg(mut t, [
				Item{
					id:     11
					offset: 50
					size:   10
				},
				Item{
					id:     12
					offset: 450
					size:   10
				},
				Item{
					id:     13
					offset: 750
					size:   10
				},
			])
			assert msg == ''
		}
		1 {
			msg := items_msg(mut t, [
				Item{
					id:     21
					offset: 200
					size:   10
				},
			])
			assert msg == ''
		}
		2 {
			mut more := []Item{}
			for i in 0 .. 8 {
				more << Item{
					id:     30 + i
					offset: i64(i) * 100
					size:   50
				}
			}
			msg := items_msg(mut t, more)
			assert msg == ''
		}
		3 {
			// 500 moves the last target from 600 to 500, so an in-place rewrite
			// of a shared targets slice shows up in the other copy.
			msg := viewport_msg(mut t, 500, 1000)
			assert msg == ''
		}
		else {
			msg := clear_msg(mut t)
			assert msg == ''
		}
	}
}

fn cow_check_untouched(t Track, what string) {
	assert t.len() == 3, what
	assert t.max_scroll() == 900, what
	assert t.snap_positions() == [i64(0), 300, 600], what
	r := t.snap_nearest(310) or { panic('unexpected error') }
	expect(r, true, 300, 1, 2, what)
}

fn test_copy_on_write_from_both_sides_partial() {
	for use_spare in [false, true] {
		for kind in 0 .. 5 {
			// edit the original, the copy must keep the old state
			mut a := if use_spare { spare_capacity_track()! } else { partial_track()! }
			mut b := a
			cow_mutate(mut a, kind)
			cow_check_untouched(b, 'a edited, kind ${kind} spare ${use_spare}')
			// then edit the copy, the original keeps its (already edited) state
			after_a := a.snap_positions()
			len_a := a.len()
			ms_a := a.max_scroll()
			cow_mutate(mut b, (kind + 1) % 5)
			assert a.snap_positions() == after_a, 'b edited, kind ${kind}'
			assert a.len() == len_a
			assert a.max_scroll() == ms_a

			// edit the copy first, the original must keep the old state
			mut c := if use_spare { spare_capacity_track()! } else { partial_track()! }
			mut d := c
			cow_mutate(mut d, kind)
			cow_check_untouched(c, 'd edited, kind ${kind} spare ${use_spare}')
			after_d := d.snap_positions()
			cow_mutate(mut c, (kind + 2) % 5)
			assert d.snap_positions() == after_d, 'c edited, kind ${kind}'
		}
	}
}

fn test_copy_shares_state_until_mutated() {
	a := partial_track()!
	b := a
	assert a.snap_positions() == b.snap_positions()
	ra := a.snap_nearest(290)!
	rb := b.snap_nearest(290)!
	assert ra == rb
}

// ---------- seeded random oracle against a naive reference model ----------

struct Rng {
mut:
	s u64
}

fn (mut r Rng) next() u64 {
	r.s = r.s * u64(6364136223846793005) + u64(1442695040888963407)
	return r.s >> 33
}

fn (mut r Rng) below(n int) int {
	return int(r.next() % u64(n))
}

// Inclusive range; spans stay far below 2^62 so 62 random bits are plenty.
fn (mut r Rng) between(lo i64, hi i64) i64 {
	wide := (r.next() << 31) | r.next()
	return lo + i64(wide % (u64(hi - lo) + 1))
}

fn (mut r Rng) pos(ms i64) i64 {
	match r.below(10) {
		0 { return min_i64 }
		1 { return max_i64 }
		2 { return min_i64 + r.between(0, 3) }
		3 { return max_i64 - r.between(0, 3) }
		4 { return -r.between(0, 50) }
		5 { return ms + r.between(0, 50) }
		6 { return if r.below(2) == 0 { max_coord } else { -max_coord } }
		else { return r.between(0, ms) }
	}
}

fn (mut r Rng) delta() i64 {
	match r.below(8) {
		0 { return min_i64 }
		1 { return max_i64 }
		2 { return max_i64 - r.between(0, 3) }
		3 { return min_i64 + r.between(0, 3) }
		else { return r.between(-60, 60) }
	}
}

struct Ref {
mut:
	strict  Strictness
	vp      i64
	content i64
	pad_s   i64
	pad_e   i64
	prox    i64
	items   []Item
}

fn (m Ref) max_scroll() i64 {
	if m.content - m.vp > 0 {
		return m.content - m.vp
	}
	return 0
}

fn (m Ref) clamp(v i64) i64 {
	if v < 0 {
		return 0
	}
	if v > m.max_scroll() {
		return m.max_scroll()
	}
	return v
}

// Independent derivation: put the item anchor point on the matching snapport
// anchor point, both measured from their own origin, then clamp.
fn (m Ref) targets() []i64 {
	mut out := []i64{}
	port_lo := m.pad_s
	port_hi := m.vp - m.pad_e
	for it in m.items {
		mut anchor := it.offset
		mut port := port_lo
		if it.align == .center {
			anchor = it.offset + it.size / 2
			port = port_lo + (port_hi - port_lo) / 2
		} else if it.align == .end {
			anchor = it.offset + it.size
			port = port_hi
		}
		out << m.clamp(anchor - port)
	}
	return out
}

// start + delta clamped, derived by sign analysis instead of saturating math.
fn (m Ref) end_of(start i64, delta i64) i64 {
	ms := m.max_scroll()
	if delta == 0 || (start <= 0 && delta > 0) || (start >= 0 && delta < 0) {
		return m.clamp(start + delta)
	}
	if start < 0 {
		return 0
	}
	if start >= ms || delta >= ms {
		return ms
	}
	return m.clamp(start + delta)
}

fn ref_less(a1 i64, a2 i64, a3 int, b1 i64, b2 i64, b3 int) bool {
	if a1 != b1 {
		return a1 < b1
	}
	if a2 != b2 {
		return a2 < b2
	}
	return a3 < b3
}

fn (m Ref) hit(tg []i64, i int) SnapResult {
	return SnapResult{
		snapped:    true
		target_pos: tg[i]
		item_index: i
		item_id:    m.items[i].id
	}
}

fn (m Ref) nearest(pos i64) SnapResult {
	p := m.clamp(pos)
	tg := m.targets()
	mut best := -1
	mut best_gap := i64(0)
	for i in 0 .. tg.len {
		gap := if tg[i] > p { tg[i] - p } else { p - tg[i] }
		if best < 0 || ref_less(gap, tg[i], i, best_gap, tg[best], best) {
			best = i
			best_gap = gap
		}
	}
	if best < 0 || (m.strict == .proximity && best_gap > m.prox) {
		return SnapResult{
			target_pos: p
		}
	}
	return m.hit(tg, best)
}

fn (m Ref) fling(start i64, delta i64) SnapResult {
	origin := m.clamp(start)
	dest := m.end_of(start, delta)
	tg := m.targets()
	mut best := -1
	for i in 0 .. tg.len {
		if !m.items[i].always_stop {
			continue
		}
		fwd := dest > origin && tg[i] > origin && tg[i] < dest
		back := dest < origin && tg[i] < origin && tg[i] > dest
		if !fwd && !back {
			continue
		}
		key := if fwd { tg[i] } else { -tg[i] }
		best_key := if best < 0 {
			i64(0)
		} else if fwd {
			tg[best]
		} else {
			-tg[best]
		}
		if best < 0 || ref_less(key, 0, i, best_key, 0, best) {
			best = i
		}
	}
	if best >= 0 {
		return m.hit(tg, best)
	}
	return m.nearest(dest)
}

fn (m Ref) step(pos i64, forward bool) SnapResult {
	p := m.clamp(pos)
	tg := m.targets()
	mut best := -1
	for i in 0 .. tg.len {
		if (forward && tg[i] > p) || (!forward && tg[i] < p) {
			key := if forward { tg[i] } else { -tg[i] }
			best_key := if best < 0 {
				i64(0)
			} else if forward {
				tg[best]
			} else {
				-tg[best]
			}
			if best < 0 || ref_less(key, 0, i, best_key, 0, best) {
				best = i
			}
		}
	}
	if best < 0 {
		return m.nearest(p)
	}
	return m.hit(tg, best)
}

fn (m Ref) viewport_ok(vp i64, content i64) bool {
	if vp < 1 || vp > max_viewport || content < 0 || content > max_coord {
		return false
	}
	if m.pad_s + m.pad_e >= vp {
		return false
	}
	for it in m.items {
		if it.offset + it.size > content {
			return false
		}
	}
	return true
}

fn gen_items(mut r Rng, content i64) []Item {
	if content < 1 {
		return []Item{}
	}
	n := r.below(11)
	mut offs := []i64{}
	for _ in 0 .. n {
		offs << r.between(0, content - 1)
	}
	for i in 1 .. offs.len {
		mut j := i
		for j > 0 && offs[j - 1] > offs[j] {
			offs[j - 1], offs[j] = offs[j], offs[j - 1]
			j--
		}
	}
	mut out := []Item{}
	for i in 0 .. n {
		room := content - offs[i]
		limit := if room < 30 || r.below(8) == 0 { room } else { i64(30) }
		align := match r.below(3) {
			0 { Align.start }
			1 { Align.center }
			else { Align.end }
		}
		out << Item{
			id:          i * 13 + r.below(13) - 40
			offset:      offs[i]
			size:        r.between(1, limit)
			align:       align
			always_stop: r.below(3) == 0
		}
	}
	return out
}

fn gen_model(mut r Rng) Ref {
	big := r.below(8) == 0
	vp := if big { r.between(1, max_viewport) } else { r.between(1, 40) }
	content := if big { r.between(0, max_coord) } else { r.between(0, 120) }
	pad_s := r.between(0, vp - 1)
	pad_e := r.between(0, vp - 1 - pad_s)
	return Ref{
		strict:  if r.below(2) == 0 { Strictness.mandatory } else { Strictness.proximity }
		vp:      vp
		content: content
		pad_s:   pad_s
		pad_e:   pad_e
		prox:    if big { r.between(0, max_viewport) } else { r.between(0, 25) }
		items:   gen_items(mut r, content)
	}
}

fn check_equal(t Track, m Ref, mut r Rng, what string) {
	assert t.len() == m.items.len, what
	assert t.max_scroll() == m.max_scroll(), what
	assert t.snap_positions() == m.targets(), what
	ms := m.max_scroll()
	for _ in 0 .. 6 {
		p := r.pos(ms)
		got := t.snap_nearest(p) or { panic('nearest failed') }
		assert got == m.nearest(p), '${what} nearest ${p}'
		nx := t.step_next(p) or { panic('next failed') }
		assert nx == m.step(p, true), '${what} next ${p}'
		pv := t.step_prev(p) or { panic('prev failed') }
		assert pv == m.step(p, false), '${what} prev ${p}'
	}
	for _ in 0 .. 8 {
		p := r.pos(ms)
		d := r.delta()
		got := t.snap_fling(p, d) or { panic('fling failed') }
		assert got == m.fling(p, d), '${what} fling ${p} ${d}'
	}
}

// Applies one random mutation to both the Track and the model, expecting the
// Track to accept exactly what the model accepts.
fn mutate_both(mut t Track, mut m Ref, mut r Rng) {
	match r.below(3) {
		0 {
			items := gen_items(mut r, m.content)
			msg := items_msg(mut t, items)
			assert msg == ''
			m.items = items
		}
		1 {
			vp := r.between(-2, 60)
			content := r.between(-3, 130)
			want := m.viewport_ok(vp, content)
			msg := viewport_msg(mut t, vp, content)
			assert (msg == '') == want, 'viewport ${vp} ${content}'
			if want {
				m.vp = vp
				m.content = content
			}
		}
		else {
			msg := clear_msg(mut t)
			assert msg == ''
			m.items = []Item{}
		}
	}
}

fn test_random_oracle_matches_naive_model() {
	mut r := Rng{
		s: 20261209
	}
	mut steps := 0
	mut snapped := 0
	mut unsnapped := 0
	for _ in 0 .. 3200 {
		mut m := gen_model(mut r)
		mut t := new(Options{
			strictness:    m.strict
			viewport_size: m.vp
			content_size:  m.content
			pad_start:     m.pad_s
			pad_end:       m.pad_e
			proximity_px:  m.prox
			max_items:     16
		})!
		msg := items_msg(mut t, m.items)
		assert msg == ''
		check_equal(t, m, mut r, 'fresh')
		if steps % 3 == 0 {
			// copy-on-write: edit one side, the other must match its old model
			mut b := t
			mut m_b := m
			mutate_both(mut t, mut m, mut r)
			check_equal(t, m, mut r, 'a after edit')
			check_equal(b, m_b, mut r, 'b after a edit')
			mutate_both(mut b, mut m_b, mut r)
			check_equal(b, m_b, mut r, 'b after edit')
			check_equal(t, m, mut r, 'a after b edit')
		}
		pp := r.pos(m.max_scroll())
		probe := t.snap_nearest(pp)!
		assert probe == m.nearest(pp), 'probe ${pp}'
		if probe.snapped {
			snapped++
		} else {
			unsnapped++
		}
		steps++
	}
	assert steps == 3200
	// the generator must exercise both outcomes, or the oracle proves little
	assert snapped > 300
	assert unsnapped > 300
}

fn test_max_proximity_has_a_finite_boundary() ! {
	mut t := new(Options{
		strictness:    .proximity
		viewport_size: 1_000_000_000
		content_size:  1_000_000_000_000
		proximity_px:  1_000_000_000
	})!
	t.set_items([one(-1, 999_999_999_999, 1)])!
	assert t.max_scroll() == 999_000_000_000
	expect(t.snap_nearest(998_000_000_000)!, true, 999_000_000_000, 0, -1,
		'exact maximum proximity')
	expect_unsnapped(t.snap_nearest(997_999_999_999)!, 997_999_999_999,
		'one pixel beyond maximum proximity')
	expect(t.step_next(997_999_999_999)!, true, 999_000_000_000, 0, -1,
		'explicit step ignores proximity')
}
