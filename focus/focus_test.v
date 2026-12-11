module focus

import math

fn test_spatial_navigation_grid_overlap_and_all_directions() {
	// 2x2 grid plus an off-axis sidebar item to verify overlap priority over slightly closer diagonal.
	items := [
		Item{
			id:     'a1'
			group:  'grid'
			bounds: Rect{0, 0, 100, 40}
		},
		Item{
			id:     'a2'
			group:  'grid'
			bounds: Rect{120, 0, 100, 40}
		},
		Item{
			id:     'b1'
			group:  'grid'
			bounds: Rect{0, 60, 100, 40}
		},
		Item{
			id:     'b2'
			group:  'grid'
			bounds: Rect{120, 60, 100, 40}
		},
		Item{
			id:     'diag'
			group:  'side'
			bounds: Rect{105, 50, 40, 40}
		},
	]

	// From a1 going right: a2 overlaps vertically (ogap=0) and beats diag (closer x, ogap=10).
	assert navigate(items, 'a1', .right, NavOptions{})? == 'a2'
	assert navigate(items, 'a2', .left, NavOptions{})? == 'a1'
	assert navigate(items, 'a1', .down, NavOptions{})? == 'b1'
	assert navigate(items, 'b1', .up, NavOptions{})? == 'a1'
	assert navigate(items, 'b1', .right, NavOptions{})? == 'diag'
	assert navigate(items, 'b1', .right, NavOptions{ group_only: true })? == 'b2'

	// Edge of grid without wrap returns none; with wrap wraps to farthest aligned target.
	assert navigate(items, 'a2', .right, NavOptions{}) == none
	assert navigate(items, 'a2', .right, NavOptions{ wrap: true })? == 'a1'
	assert navigate(items, 'a1', .left, NavOptions{ wrap: true })? == 'a2'
	assert navigate(items, 'b1', .down, NavOptions{ wrap: true })? == 'a1'
	assert navigate(items, 'a1', .up, NavOptions{ wrap: true })? == 'b1'

	// Group-only wrap stays inside 'grid'.
	assert navigate(items, 'b2', .right, NavOptions{ wrap: true, group_only: true })? == 'b1'

	// Three-item row wrap picks farthest opposite edge (w1 at x=0, not closer w2 at x=100).
	row3 := [
		Item{
			id:     'w1'
			bounds: Rect{0, 0, 40, 40}
		},
		Item{
			id:     'w2'
			bounds: Rect{100, 0, 40, 40}
		},
		Item{
			id:     'w3'
			bounds: Rect{200, 0, 40, 40}
		},
	]
	assert navigate(row3, 'w3', .right, NavOptions{ wrap: true })? == 'w1'
	assert navigate(row3, 'w1', .left, NavOptions{ wrap: true })? == 'w3'

	// Full-width field between narrow buttons must not be skipped (no ocenter penalty on overlap).
	form := [
		Item{
			id:     'top'
			bounds: Rect{0, 0, 80, 32}
		},
		Item{
			id:     'field'
			bounds: Rect{0, 44, 600, 32}
		},
		Item{
			id:     'bottom'
			bounds: Rect{0, 88, 80, 32}
		},
	]
	assert navigate(form, 'top', .down, NavOptions{})? == 'field'
	assert navigate(form, 'bottom', .up, NavOptions{})? == 'field'

	// Overlapping aligned target strictly beats slightly nearer non-overlapping diagonal.
	narrow_row := [
		Item{
			id:     'cur'
			bounds: Rect{0, 0, 10, 0.01}
		},
		Item{
			id:     'aligned'
			bounds: Rect{20, 0, 10, 0.01}
		},
		Item{
			id:     'diagonal'
			bounds: Rect{19.99, 0.01001, 10, 0.01}
		},
	]
	assert navigate(narrow_row, 'cur', .right, NavOptions{})? == 'aligned'

	// Overlapping targets rank by leading edge: a long row starting closer beats a short one
	// that ends sooner.
	lead := [
		Item{
			id:     'cur'
			bounds: Rect{0, 0, 10, 10}
		},
		Item{
			id:     'long'
			bounds: Rect{20, 0, 100, 10}
		},
		Item{
			id:     'short'
			bounds: Rect{30, 0, 10, 10}
		},
	]
	assert navigate(lead, 'cur', .right, NavOptions{})? == 'long'

	// The doubled cross-axis gap keeps a nearly level target ahead of a closer but steep one.
	slope := [
		Item{
			id:     'cur'
			bounds: Rect{0, 0, 10, 10}
		},
		Item{
			id:     'level'
			bounds: Rect{50, 12, 10, 10}
		},
		Item{
			id:     'steep'
			bounds: Rect{20, 30, 10, 10}
		},
	]
	assert navigate(slope, 'cur', .right, NavOptions{})? == 'level'

	// Items not strictly ahead (equal leading edge) are never selected.
	menu := [
		Item{
			id:     'short'
			bounds: Rect{0, 0, 60, 30}
		},
		Item{
			id:     'long'
			bounds: Rect{0, 30, 140, 30}
		},
	]
	assert navigate(menu, 'short', .right, NavOptions{}) == none
	assert navigate(menu, 'long', .left, NavOptions{}) == none
	top_row := [
		Item{
			id:     'cur'
			bounds: Rect{0, 0, 50, 20}
		},
		Item{
			id:     'tall'
			bounds: Rect{60, 0, 50, 40}
		},
		Item{
			id:     'below'
			bounds: Rect{0, 100, 50, 20}
		},
	]
	assert navigate(top_row, 'cur', .down, NavOptions{})? == 'below'

	// Each of the three strict-ahead guards isolated independently:
	// (a) equal leading edge with cross-axis overlap (bp0 > ap0);
	same_left := [
		Item{
			id:     'cur'
			bounds: Rect{0, 0, 60, 30}
		},
		Item{
			id:     'wide'
			bounds: Rect{0, 10, 140, 30}
		},
	]
	assert navigate(same_left, 'cur', .right, NavOptions{}) == none
	// (b) nested item whose far edge does not advance (bp1 > ap1), both strictly inside and flush;
	nested := [
		Item{
			id:     'cur'
			bounds: Rect{0, 0, 100, 40}
		},
		Item{
			id:     'inner'
			bounds: Rect{10, 10, 50, 20}
		},
		Item{
			id:     'flush'
			bounds: Rect{10, 10, 90, 20}
		},
	]
	assert navigate(nested, 'cur', .right, NavOptions{}) == none
	// (c) indented item advancing both edges but starting before cur's far edge with no cross-axis overlap.
	indented := [
		Item{
			id:     'short'
			bounds: Rect{0, 0, 60, 30}
		},
		Item{
			id:     'long'
			bounds: Rect{1, 30, 140, 30}
		},
	]
	assert navigate(indented, 'short', .right, NavOptions{}) == none

	// Mixed-height / slight-offset wrap chooses farthest opposite edge before ocenter; single column returns none.
	mixed_row := [
		Item{
			id:     'w1'
			bounds: Rect{0, 0, 40, 40}
		},
		Item{
			id:     'w2'
			bounds: Rect{100, 0, 40, 32}
		},
		Item{
			id:     'w3'
			bounds: Rect{200, 0, 40, 32}
		},
	]
	assert navigate(mixed_row, 'w3', .right, NavOptions{ wrap: true })? == 'w1'
	offset_row := [
		Item{
			id:     'current'
			bounds: Rect{100, 0, 10, 10}
		},
		Item{
			id:     'far'
			bounds: Rect{0, 1, 10, 10}
		},
		Item{
			id:     'middle'
			bounds: Rect{50, 0, 10, 10}
		},
	]
	assert navigate(offset_row, 'current', .right, NavOptions{ wrap: true })? == 'far'
	col := [
		Item{
			id:     'm1'
			bounds: Rect{0, 0, 100, 30}
		},
		Item{
			id:     'm2'
			bounds: Rect{0, 30, 100, 30}
		},
		Item{
			id:     'm3'
			bounds: Rect{0, 60, 100, 30}
		},
	]
	assert navigate(col, 'm1', .right, NavOptions{ wrap: true }) == none
}

fn test_spatial_tie_breaking_touching_tiles_and_extreme_coordinates() {
	// Symmetric equidistant candidates break ties deterministically by id regardless of slice order.
	sym := [
		Item{
			id:     'origin'
			bounds: Rect{0, 50, 40, 40}
		},
		Item{
			id:     'z_top'
			bounds: Rect{100, 0, 40, 40}
		},
		Item{
			id:     'a_bottom'
			bounds: Rect{100, 100, 40, 40}
		},
	]
	assert navigate(sym, 'origin', .right, NavOptions{})? == 'a_bottom'

	// Equal leading edges fall back to cross-axis center distance before id.
	centered := [
		Item{
			id:     'cur'
			bounds: Rect{0, 0, 100, 10}
		},
		Item{
			id:     'a_edge'
			bounds: Rect{0, 20, 10, 10}
		},
		Item{
			id:     'z_center'
			bounds: Rect{45, 20, 10, 10}
		},
	]
	assert navigate(centered, 'cur', .down, NavOptions{})? == 'z_center'

	// Touching tiles (zero gap: l2 == r1) advance cleanly.
	touching := [
		Item{
			id:     'left'
			bounds: Rect{0, 0, 50, 50}
		},
		Item{
			id:     'mid'
			bounds: Rect{50, 0, 50, 50}
		},
		Item{
			id:     'right'
			bounds: Rect{100, 0, 50, 50}
		},
	]
	assert navigate(touching, 'left', .right, NavOptions{})? == 'mid'
	assert navigate(touching, 'mid', .right, NavOptions{})? == 'right'
	assert navigate(touching, 'right', .left, NavOptions{})? == 'mid'

	// Large (2^52 + 1) and smallest-subnormal touching tiles advance without center-rounding aliasing.
	big_x := 4503599627370497.0
	big_tiles := [
		Item{
			id:     'current'
			bounds: Rect{big_x, 0, 1, 1}
		},
		Item{
			id:     'right'
			bounds: Rect{big_x + 1.0, 0, 1, 1}
		},
	]
	assert navigate(big_tiles, 'current', .right, NavOptions{})? == 'right'
	assert navigate(big_tiles, 'right', .left, NavOptions{})? == 'current'
	sub := math.f64_from_bits(1)
	sub_tiles := [
		Item{
			id:     'current'
			bounds: Rect{0, 0, sub, 1}
		},
		Item{
			id:     'right'
			bounds: Rect{sub, 0, sub, 1}
		},
	]
	assert navigate(sub_tiles, 'current', .right, NavOptions{})? == 'right'
	assert navigate(sub_tiles, 'right', .left, NavOptions{})? == 'current'
	// Three-tile subnormal forward & wrap ranking must never underflow distinct gaps to zero.
	sub3 := [
		Item{
			id:     'cur'
			bounds: Rect{0, 0, sub, 1}
		},
		Item{
			id:     'z_near'
			bounds: Rect{2.0 * sub, 0, sub, 1}
		},
		Item{
			id:     'a_far'
			bounds: Rect{3.0 * sub, 0, sub, 1}
		},
	]
	assert navigate(sub3, 'cur', .right, NavOptions{})? == 'z_near'
	sub_wrap := [
		Item{
			id:     'cur'
			bounds: Rect{0, 0, 1, sub}
		},
		Item{
			id:     'near'
			bounds: Rect{-2, 2.0 * sub, 1, sub}
		},
		Item{
			id:     'far'
			bounds: Rect{-4, 3.0 * sub, 1, sub}
		},
	]
	assert navigate(sub_wrap, 'cur', .right, NavOptions{ wrap: true })? == 'near'

	// Extreme finite coordinates across both axes near +-1.7e308 must not overflow f64 score arithmetic.
	huge := [
		Item{
			id:     'neg'
			bounds: Rect{-1.7e308, -1.7e308, 1e306, 1e306}
		},
		Item{
			id:     'far_diag'
			bounds: Rect{1.7e308, 1.7e308, 1e306, 1e306}
		},
		Item{
			id:     'near_diag'
			bounds: Rect{1.6e308, 1.6e308, 1e306, 1e306}
		},
	]
	assert navigate(huge, 'neg', .right, NavOptions{})? == 'near_diag'
	assert navigate(huge, 'far_diag', .left, NavOptions{})? == 'near_diag'
	assert navigate(huge, 'far_diag', .right, NavOptions{ wrap: true })? == 'near_diag'
	assert navigate(huge[..2], 'far_diag', .right, NavOptions{ wrap: true })? == 'neg'

	// Tall non-overlapping rects whose raw cross-axis center distance exceeds max_f64 while every
	// 0.125-scaled term stays finite: the nearer item must still win, in all four directions.
	tall_right := [
		Item{
			id:     'cur'
			bounds: Rect{0, -1.79e308, 1, 1.78e308}
		},
		Item{
			id:     'near'
			bounds: Rect{1, 1e306, 1, 1.78e308}
		},
		Item{
			id:     'far'
			bounds: Rect{1, 2e307, 1, 1e306}
		},
	]
	assert navigate(tall_right, 'cur', .right, NavOptions{})? == 'near'
	near_rank := score_candidate(tall_right[0].bounds, tall_right[1].bounds, 'near', .right)?
	far_rank := score_candidate(tall_right[0].bounds, tall_right[2].bounds, 'far', .right)?
	assert !near_rank.overlap && !far_rank.overlap
	assert math.is_finite(near_rank.score) && math.is_finite(far_rank.score)
	assert near_rank.score < far_rank.score && near_rank.score > 0.0
	tall_left := [
		tall_right[0],
		Item{
			id:     'near'
			bounds: Rect{-2, 1e306, 1, 1.78e308}
		},
		Item{
			id:     'far'
			bounds: Rect{-2, 2e307, 1, 1e306}
		},
	]
	assert navigate(tall_left, 'cur', .left, NavOptions{})? == 'near'
	wide := [
		Item{
			id:     'cur'
			bounds: Rect{-1.79e308, 0, 1.78e308, 1}
		},
		Item{
			id:     'near_down'
			bounds: Rect{1e306, 1, 1.78e308, 1}
		},
		Item{
			id:     'far_down'
			bounds: Rect{2e307, 1, 1e306, 1}
		},
		Item{
			id:     'near_up'
			bounds: Rect{1e306, -2, 1.78e308, 1}
		},
		Item{
			id:     'far_up'
			bounds: Rect{2e307, -2, 1e306, 1}
		},
	]
	assert navigate(wide, 'cur', .down, NavOptions{})? == 'near_down'
	assert navigate(wide, 'cur', .up, NavOptions{})? == 'near_up'
	// far touches cur on the cross axis but lies far along the primary axis; near touches on
	// neither axis and must still win.
	mixed := [
		Item{
			id:     'cur'
			bounds: Rect{0, -1.7e308, 1, 1.7e308}
		},
		Item{
			id:     'near'
			bounds: Rect{2, 1.5e307, 1, 1.63e308}
		},
		Item{
			id:     'far'
			bounds: Rect{1.2e308, 0, 1e306, 1e307}
		},
	]
	assert navigate(mixed, 'cur', .right, NavOptions{})? == 'near'
	// Both raw cross-axis wrap gaps overflow to +inf, so the scaled gap alone orders the candidates.
	wrap_inf := [
		Item{
			id:     'cur'
			bounds: Rect{0, 1.7e308, 1, 1e306}
		},
		Item{
			id:     'a_far_gap'
			bounds: Rect{-10, -1.7e308, 1, 1e306}
		},
		Item{
			id:     'z_near_gap'
			bounds: Rect{-5, -1.5e308, 1, 1e306}
		},
	]
	assert navigate(wrap_inf, 'cur', .right, NavOptions{ wrap: true })? == 'z_near_gap'

	// Single valid item never wraps onto itself; unknown current_id returns none.
	one := [Item{
		id:     'solo'
		bounds: Rect{0, 0, 10, 10}
	}]
	assert navigate(one, 'solo', .right, NavOptions{ wrap: true }) == none
	assert navigate(one, 'missing', .right, NavOptions{ wrap: true }) == none
}

fn test_filtering_invalid_disabled_hidden_duplicate_and_non_finite_rects() {
	items := [
		Item{
			id:     'start'
			bounds: Rect{0, 0, 40, 40}
		},
		Item{
			id:     ''
			bounds: Rect{50, 0, 40, 40}
		},
		Item{
			id:      'disabled'
			bounds:  Rect{50, 0, 40, 40}
			enabled: false
		},
		Item{
			id:      'hidden'
			bounds:  Rect{50, 0, 40, 40}
			visible: false
		},
		Item{
			id:        'non_focusable'
			bounds:    Rect{50, 0, 40, 40}
			focusable: false
		},
		Item{
			id:     'zero_w'
			bounds: Rect{50, 0, 0, 40}
		},
		Item{
			id:     'neg_h'
			bounds: Rect{50, 0, 40, -1}
		},
		Item{
			id:     'nan_x'
			bounds: Rect{math.nan(), 0, 40, 40}
		},
		Item{
			id:     'inf_y'
			bounds: Rect{50, math.inf(1), 40, 40}
		},
		Item{
			id:     'overflow_right'
			bounds: Rect{1e308, 0, 1e308, 40}
		},
		Item{
			id:     'overflow_bottom'
			bounds: Rect{50, 1e308, 40, 1e308}
		},
		Item{
			id:        'target'
			bounds:    Rect{200, 0, 40, 40}
			tab_index: -1 // still eligible for spatial navigation
		},
		// Duplicate id later in list is ignored (first valid wins).
		Item{
			id:     'target'
			bounds: Rect{60, 0, 40, 40}
		},
		Item{
			id:     'farther'
			bounds: Rect{150, 0, 40, 40}
		},
	]
	// Because duplicate 'target' at x=60 is ignored, 'farther' at x=150 beats original 'target' at x=200.
	assert navigate(items, 'start', .right, NavOptions{})? == 'farther'
	assert navigate(items, 'farther', .right, NavOptions{})? == 'target'
	assert tab_order(items) == ['start', 'farther']
}

fn test_tab_order_and_next_tab_traversal() {
	items := [
		Item{
			id:        'doc_first'
			bounds:    Rect{0, 0, 10, 10}
			tab_index: 0
		},
		Item{
			id:        'skip_neg'
			bounds:    Rect{10, 0, 10, 10}
			tab_index: -1
		},
		Item{
			id:        'pos_two_a'
			bounds:    Rect{20, 0, 10, 10}
			tab_index: 2
		},
		Item{
			id:        'pos_one'
			bounds:    Rect{30, 0, 10, 10}
			tab_index: 1
		},
		Item{
			id:        'pos_two_b'
			bounds:    Rect{40, 0, 10, 10}
			tab_index: 2
		},
		Item{
			id:        'doc_second'
			bounds:    Rect{50, 0, 10, 10}
			tab_index: 0
		},
		Item{
			id:        'disabled_pos'
			bounds:    Rect{60, 0, 10, 10}
			enabled:   false
			tab_index: 1
		},
	]

	assert tab_order(items) == ['pos_one', 'pos_two_a', 'pos_two_b', 'doc_first', 'doc_second']
	assert next_tab(items, '', false, false)? == 'pos_one'
	assert next_tab(items, '', true, false)? == 'doc_second'
	assert next_tab(items, 'pos_one', false, false)? == 'pos_two_a'
	assert next_tab(items, 'pos_two_a', true, false)? == 'pos_one'
	assert next_tab(items, 'doc_first', true, false)? == 'pos_two_b'
	assert next_tab(items, 'doc_second', false, false) == none
	assert next_tab(items, 'doc_second', false, true)? == 'pos_one'
	assert next_tab(items, 'pos_one', true, false) == none
	assert next_tab(items, 'pos_one', true, true)? == 'doc_second'

	// Single-item list does not wrap onto itself; empty list returns none.
	solo := [Item{
		id:     'only'
		bounds: Rect{0, 0, 10, 10}
	}]
	assert next_tab(solo, 'only', false, true) == none
	assert next_tab(solo, 'only', true, true) == none
	assert next_tab([]Item{}, '', false, true) == none
}

fn test_focus_memory_roving_recall_copy_isolation_and_cap() {
	items := [
		Item{
			id:        't_neg'
			group:     'toolbar'
			bounds:    Rect{0, 0, 20, 20}
			tab_index: -1
		},
		Item{
			id:        't_zero'
			group:     'toolbar'
			bounds:    Rect{30, 0, 20, 20}
			tab_index: 0
		},
		Item{
			id:        't_pos'
			group:     'toolbar'
			bounds:    Rect{60, 0, 20, 20}
			tab_index: 1
		},
		Item{
			id:        'neg_only'
			group:     'canvas'
			bounds:    Rect{0, 40, 20, 20}
			tab_index: -1
		},
	]

	mut mem := FocusMemory{}
	assert mem.recall('', items) == none
	assert mem.recall('missing', items) == none
	// No remembered item yet -> falls back to tab_order first ('t_pos'), or first valid negative-tab item ('neg_only').
	assert mem.recall('toolbar', items)? == 't_pos'
	assert mem.recall('canvas', items)? == 'neg_only'

	mem.remember('toolbar', 't_neg')!
	assert mem.recall('toolbar', items)? == 't_neg'

	// Value-copy isolation across forget alone (without prior remember reallocation).
	mut copy_forget := mem
	assert copy_forget.forget('toolbar')
	assert mem.recall('toolbar', items)? == 't_neg'
	assert copy_forget.recall('toolbar', items)? == 't_pos'

	// Value-copy isolation across remember and forget.
	mut copy := mem
	copy.remember('toolbar', 't_zero')!
	assert mem.recall('toolbar', items)? == 't_neg'
	assert copy.recall('toolbar', items)? == 't_zero'
	assert copy.forget('toolbar')
	assert !copy.forget('toolbar')
	assert mem.recall('toolbar', items)? == 't_neg'
	assert copy.recall('toolbar', items)? == 't_pos'

	// Stale remembered id (disabled or removed) falls back cleanly.
	mem.remember('toolbar', 'gone_id')!
	assert mem.recall('toolbar', items)? == 't_pos'

	// Empty group/id rejected; max_memory_groups cap enforced while updating existing group succeeds.
	if _ := mem.remember('', 'x') {
		assert false
	}
	if _ := mem.remember('g', '') {
		assert false
	}
	mut capped := new_memory()
	for i in 0 .. max_memory_groups {
		capped.remember('g${i}', 'id${i}')!
	}
	capped.remember('g0', 'updated')!
	if _ := capped.remember('overflow', 'id') {
		assert false
	}
}
