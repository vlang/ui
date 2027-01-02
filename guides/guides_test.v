module guides

import math
import x.json2

const bad_input = 'guides: the rectangle or a setting is out of range'
const bad_anchor = 'guides: too many anchors, a bad anchor id or an anchor out of range'
const duplicate_id = 'guides: two anchors have the same id'
const bad_resize = 'guides: unknown resize edge, or rect is below min_width or min_height'

const white_space = [u32(0x09), 0x0a, 0x0b, 0x0c, 0x0d, 0x20, 0x85, 0xa0, 0x1680, 0x2000, 0x2001,
	0x2002, 0x2003, 0x2004, 0x2005, 0x2006, 0x2007, 0x2008, 0x2009, 0x200a, 0x2028, 0x2029, 0x202f,
	0x205f, 0x3000]!

fn rc(x f64, y f64, width f64, height f64) Rect {
	return Rect{
		x:      x
		y:      y
		width:  width
		height: height
	}
}

fn an(id string, x f64, y f64, width f64, height f64) Anchor {
	return Anchor{
		id:   id
		rect: rc(x, y, width, height)
	}
}

fn move_error(rect Rect, anchors []Anchor, cfg SnapConfig) string {
	snap_move(rect, anchors, cfg) or { return err.msg() }
	return ''
}

fn resize_error(rect Rect, edge ResizeEdge, anchors []Anchor, cfg SnapConfig) string {
	snap_resize(rect, edge, anchors, cfg) or { return err.msg() }
	return ''
}

fn x_lines(res SnapResult) []GuideLine {
	return res.guides.filter(it.axis == .x)
}

fn y_lines(res SnapResult) []GuideLine {
	return res.guides.filter(it.axis == .y)
}

fn has_negative_zero(res SnapResult) bool {
	mut values := [res.rect.x, res.rect.y, res.rect.width, res.rect.height, res.dx, res.dy]
	for line in res.guides {
		values << [line.position, line.start, line.end]
	}
	for gap in res.spacings {
		values << [gap.gap, gap.cross_pos, gap.a_start, gap.a_end, gap.b_start, gap.b_end]
	}
	return values.any(it == 0 && math.signbit(it))
}

fn test_move_snaps_a_left_edge_to_a_left_edge() ! {
	res := snap_move(rc(104, 40, 30, 20), [an('a', 100, 0, 50, 20)], SnapConfig{})!
	assert res.rect == rc(100, 40, 30, 20)
	assert res.snapped_x && !res.snapped_y
	assert res.dx == -4 && res.dy == 0
	assert res.guides == [
		GuideLine{
			axis:      .x
			kind:      .edge
			position:  100
			start:     0
			end:       60
			anchor_id: 'a'
		},
	]
	assert res.spacings.len == 0
}

fn test_move_snaps_a_right_edge_to_a_left_edge_and_both_axes() ! {
	res := snap_move(rc(60, 0, 30, 20), [an('b', 93, 0, 40, 20)], SnapConfig{})!
	assert res.rect == rc(63, 0, 30, 20)
	assert res.snapped_x && res.snapped_y
	assert res.dx == 3 && res.dy == 0
	assert x_lines(res) == [
		GuideLine{
			axis:      .x
			kind:      .edge
			position:  93
			start:     0
			end:       20
			anchor_id: 'b'
		},
	]
	// Top to top, bottom to bottom and center to center all hold at once.
	assert y_lines(res).map(it.kind) == [GuideKind.edge, .edge, .center]
	assert y_lines(res).map(it.position) == [0.0, 20, 10]
	for line in y_lines(res) {
		assert line.start == 63 && line.end == 133 && line.anchor_id == 'b'
	}
}

fn test_move_snaps_a_left_edge_to_a_right_edge() ! {
	res := snap_move(rc(52, 100, 10, 10), [an('a', 0, 0, 50, 20)], SnapConfig{})!
	assert res.rect.x == 50 && res.dx == -2
	assert res.guides == [
		GuideLine{
			axis:      .x
			kind:      .edge
			position:  50
			start:     0
			end:       110
			anchor_id: 'a'
		},
	]
}

fn test_move_snaps_centers() ! {
	res := snap_move(rc(23, 50, 50, 10), [an('a', 0, 0, 100, 20)], SnapConfig{})!
	assert res.rect.x == 25 && res.dx == 2
	assert res.guides == [
		GuideLine{
			axis:      .x
			kind:      .center
			position:  50
			start:     0
			end:       60
			anchor_id: 'a'
		},
	]
	off := snap_move(rc(23, 50, 50, 10), [an('a', 0, 0, 100, 20)], SnapConfig{ snap_centers: false })!
	assert !off.snapped_x && off.rect.x == 23
}

fn test_an_edge_beats_a_center_at_the_same_distance() ! {
	anchors := [an('e', 0, 0, 10, 10), an('c', 1, 0, 40, 10)]
	res := snap_move(rc(13, 100, 10, 10), anchors, SnapConfig{})!
	assert res.dx == -3 && res.rect.x == 10
	assert x_lines(res).map(it.kind) == [GuideKind.edge]
	assert x_lines(res)[0].anchor_id == 'e'
}

fn test_the_place_farther_left_wins_a_symmetric_tie() ! {
	anchors := [an('l', 0, 0, 10, 10), an('r', 26, 0, 10, 10)]
	res := snap_move(rc(12, 100, 12, 10), anchors, SnapConfig{})!
	assert res.dx == -2 && res.rect.x == 10
	assert x_lines(res).map(it.anchor_id) == ['l']
}

fn test_an_anchor_beats_the_grid_at_the_same_distance() ! {
	res := snap_move(rc(12, 100, 4, 4), [an('a', 0, 0, 10, 10)], SnapConfig{ grid_step: 7 })!
	assert res.dx == -2 && res.rect.x == 10
	assert x_lines(res).map(it.kind) == [GuideKind.edge]
}

fn test_equal_spacing_beats_the_grid_at_the_same_distance() ! {
	anchors := [an('a', 0, 0, 10, 10), an('b', 20, 0, 10, 10)]
	res := snap_move(rc(41, 0, 5, 10), anchors, SnapConfig{ grid_step: 42 })!
	assert res.dx == -1 && res.rect.x == 40
	assert x_lines(res).len == 0
	assert res.spacings == [
		SpacingGuide{
			axis:      .x
			gap:       10
			cross_pos: 5
			a_start:   10
			a_end:     20
			b_start:   30
			b_end:     40
			anchor_a:  'a'
			anchor_b:  'b'
		},
	]
}

fn test_a_nearer_center_beats_a_farther_edge() ! {
	anchors := [an('a', 0, 0, 20, 10), an('b', 8.5, 300, 0, 10)]
	res := snap_move(rc(9.5, 500, 0, 0), anchors, SnapConfig{})!
	assert res.dx == 0.5 && res.rect.x == 10
	assert res.guides.map(it.kind) == [GuideKind.center]
}

fn test_threshold_limits_the_distance() ! {
	anchor := [an('a', 0, 0, 10, 10)]
	assert snap_move(rc(16, 100, 4, 4), anchor, SnapConfig{})!.dx == -6
	assert !snap_move(rc(17, 100, 4, 4), anchor, SnapConfig{})!.snapped_x
	exact := SnapConfig{
		threshold: 0
	}
	assert !snap_move(rc(10.25, 100, 4, 4), anchor, exact)!.snapped_x
	assert snap_move(rc(10, 100, 4, 4), anchor, exact)!.snapped_x
}

fn test_a_rectangle_already_in_line_still_reports_the_snap() ! {
	res := snap_move(rc(10, 100, 4, 4), [an('a', 0, 0, 10, 10)], SnapConfig{})!
	assert res.snapped_x && res.dx == 0
	assert x_lines(res).len == 1
	again := snap_move(res.rect, [an('a', 0, 0, 10, 10)], SnapConfig{})!
	assert again.rect == res.rect && again.guides == res.guides
}

fn test_every_anchor_at_the_winner_gets_a_guide_and_no_other() ! {
	anchors := [an('b', -20, 50, 20, 10), an('a', 0, 0, 30, 10), an('c', -10.5, 300, 10, 10)]
	res := snap_move(rc(2, 100, 10, 10), anchors, SnapConfig{})!
	assert res.dx == -2
	assert res.guides == [
		GuideLine{
			axis:      .x
			kind:      .edge
			position:  0
			start:     0
			end:       110
			anchor_id: 'a'
		},
		GuideLine{
			axis:      .x
			kind:      .edge
			position:  0
			start:     50
			end:       110
			anchor_id: 'b'
		},
	]
}

fn test_the_order_of_anchors_does_not_change_the_result() ! {
	anchors := [an('b', -20, 50, 20, 10), an('a', 0, 0, 30, 10), an('c', 40, 0, 10, 10),
		an('d', 12, 0, 6, 10)]
	cfg := SnapConfig{
		grid_step: 4
	}
	want := snap_move(rc(23, 1, 10, 10), anchors, cfg)!
	for shift in 1 .. anchors.len {
		mut turned := anchors[shift..].clone()
		turned << anchors[..shift]
		assert snap_move(rc(23, 1, 10, 10), turned, cfg)! == want
		assert snap_move(rc(23, 1, 10, 10), turned.reverse(), cfg)! == want
	}
}

fn test_zero_widths_give_one_guide_per_kind() ! {
	res := snap_move(rc(3, 100, 0, 0), [an('a', 5, 0, 0, 10)], SnapConfig{})!
	assert res.rect.x == 5
	assert res.guides.map(it.kind) == [GuideKind.edge, .center]
	assert res.guides.map(it.position) == [5.0, 5]
}

fn test_equal_spacing_after_the_last_anchor() ! {
	anchors := [an('a', 0, 0, 10, 20), an('b', 20, 0, 10, 20)]
	res := snap_move(rc(42, 5, 10, 10), anchors, SnapConfig{})!
	assert res.rect == rc(40, 5, 10, 10) && res.dx == -2
	assert res.spacings == [
		SpacingGuide{
			axis:      .x
			gap:       10
			cross_pos: 10
			a_start:   10
			a_end:     20
			b_start:   30
			b_end:     40
			anchor_a:  'a'
			anchor_b:  'b'
		},
	]
	assert x_lines(res).len == 0
	// The centers line up along y at the same time.
	assert y_lines(res) == [
		GuideLine{
			axis:      .y
			kind:      .center
			position:  10
			start:     0
			end:       50
			anchor_id: 'a'
		},
		GuideLine{
			axis:      .y
			kind:      .center
			position:  10
			start:     20
			end:       50
			anchor_id: 'b'
		},
	]
}

fn test_equal_spacing_before_the_first_anchor() ! {
	anchors := [an('a', 0, 0, 10, 20), an('b', 20, 0, 10, 20)]
	res := snap_move(rc(-23, 5, 10, 10), anchors, SnapConfig{})!
	assert res.rect.x == -20 && res.dx == 3
	assert res.spacings == [
		SpacingGuide{
			axis:      .x
			gap:       10
			cross_pos: 10
			a_start:   -10
			a_end:     0
			b_start:   10
			b_end:     20
			anchor_a:  'a'
			anchor_b:  'b'
		},
	]
}

fn test_equal_spacing_between_two_anchors() ! {
	anchors := [an('a', 0, 0, 10, 20), an('b', 40, 0, 10, 20)]
	res := snap_move(rc(22, 5, 10, 10), anchors, SnapConfig{})!
	assert res.rect.x == 20 && res.dx == -2
	assert res.spacings == [
		SpacingGuide{
			axis:      .x
			gap:       10
			cross_pos: 10
			a_start:   10
			a_end:     20
			b_start:   30
			b_end:     40
			anchor_a:  'a'
			anchor_b:  'b'
		},
	]
}

fn test_equal_spacing_along_y() ! {
	anchors := [an('a', 0, 0, 20, 10), an('b', 0, 20, 20, 10)]
	res := snap_move(rc(5, 42, 10, 10), anchors, SnapConfig{})!
	assert res.rect == rc(5, 40, 10, 10) && res.dy == -2 && res.dx == 0
	assert res.spacings == [
		SpacingGuide{
			axis:      .y
			gap:       10
			cross_pos: 10
			a_start:   10
			a_end:     20
			b_start:   30
			b_end:     40
			anchor_a:  'a'
			anchor_b:  'b'
		},
	]
	assert x_lines(res) == [
		GuideLine{
			axis:      .x
			kind:      .center
			position:  10
			start:     0
			end:       50
			anchor_id: 'a'
		},
		GuideLine{
			axis:      .x
			kind:      .center
			position:  10
			start:     20
			end:       50
			anchor_id: 'b'
		},
	]
}

fn test_spacing_needs_a_band_shared_by_all_three() ! {
	anchors := [an('a', 0, 0, 10, 20), an('b', 20, 0, 10, 20)]
	// Touching the row from below is not sharing a band with it.
	assert !snap_move(rc(42, 20, 10, 20), anchors, SnapConfig{})!.snapped_x
	assert !snap_move(rc(42, 100, 10, 20), anchors, SnapConfig{})!.snapped_x
	// The rectangle also snaps down to y = 20, but the marks stay in the band that paired it.
	res := snap_move(rc(42, 19, 10, 20), anchors, SnapConfig{})!
	assert res.rect == rc(40, 20, 10, 20)
	assert res.spacings.len == 1 && res.spacings[0].cross_pos == 19.5
	// An anchor in another row does not count either.
	other := [an('a', 0, 0, 10, 20), an('b', 20, 30, 10, 20)]
	assert !snap_move(rc(42, 5, 10, 10), other, SnapConfig{})!.snapped_x
}

fn test_spacing_ignores_gaps_with_another_anchor_in_them() ! {
	// b is between a and c, so their distance is no gap to repeat or to halve.
	row := [an('a', 0, 0, 40, 40), an('b', 60, 0, 60, 40), an('c', 300, 0, 40, 40)]
	between := snap_move(rc(148, 0, 40, 40), row, SnapConfig{})!
	assert !between.snapped_x && between.rect.x == 148 && between.spacings.len == 0
	// The distance from a to c is 260, so without b the rectangle would snap to 600 and -300.
	only_gaps := SnapConfig{ snap_edges: false, snap_centers: false }
	for x in [602.0, -302] {
		assert !snap_move(rc(x, 0, 40, 40), row, only_gaps)!.snapped_x
		assert snap_move(rc(x, 0, 40, 40), [row[0], row[2]], only_gaps)!.snapped_x
	}
	// The gap beside the rectangle has to be empty too, although a and b have nothing between them.
	pair := [an('a', 0, 0, 10, 20), an('b', 40, 0, 10, 20)]
	assert snap_move(rc(82, 0, 10, 20), pair, only_gaps)!.rect.x == 80
	for x in [45.0, 50, 70, 75] {
		// Inside the gap, reaching in from either side, and also without any width.
		for width in [0.0, 10] {
			extra := [pair[0], pair[1], an('o', x, 5, width, 5)]
			res := snap_move(rc(82, 0, 10, 20), extra, only_gaps)!
			open := x + width <= 50 // Only touches or overlaps b.
			assert res.snapped_x == open && res.spacings.len == if open { 1 } else { 0 }
		}
	}
	// A real edge further away is not displaced by such a row, and no mark is drawn through b.
	edge := snap_move(rc(148, 0, 40, 40), [row[0], row[1], row[2], an('d', 153, 90, 40, 40)],
		SnapConfig{})!
	assert edge.rect.x == 153 && edge.spacings.len == 0
	held := snap_move(rc(150, 0, 40, 40), [row[0], row[1], row[2], an('d', 150, 90, 40, 40)],
		SnapConfig{})!
	assert held.rect.x == 150 && held.spacings.len == 0
}

fn test_spacing_is_not_blocked_by_what_is_not_in_the_gap() ! {
	pair := [an('a', 0, 0, 10, 20), an('b', 20, 0, 10, 20)]
	cfg := SnapConfig{ snap_edges: false, snap_centers: false }
	for other in [
		an('o', 12, 20, 6, 20), // Only touches the band.
		an('o', 12, 1, 6, 4), // Beside a and b, but above the rectangle.
		an('o', 20, 0, 10, 20), // The same place as b.
		an('o', -50, -50, 200, 200), // A panel behind the whole row.
	] {
		for x in [42.0, -22] {
			res := snap_move(rc(x, 5, 10, 10), [pair[0], pair[1], other], cfg)!
			assert res.rect.x == if x > 0 { 40.0 } else { -20.0 }
			assert res.spacings.any(it.axis == .x && it.anchor_a == 'a' && it.anchor_b == 'b')
		}
	}
	// A strip that runs through a row without holding it is in the way.
	strip := [pair[0], pair[1], an('o', -50, 8, 200, 4)]
	assert !snap_move(rc(42, 5, 10, 10), strip, cfg)!.snapped_x
}

fn test_spacing_along_y_ignores_gaps_with_another_anchor_in_them() ! {
	column := [an('a', 0, 0, 40, 40), an('b', 0, 60, 40, 60), an('c', 0, 300, 40, 40)]
	res := snap_move(rc(0, 148, 40, 40), column, SnapConfig{})!
	assert !res.snapped_y && res.rect.y == 148 && res.spacings.len == 0
}

fn test_spacing_can_be_turned_off_and_is_only_for_moves() ! {
	anchors := [an('a', 0, 0, 10, 20), an('b', 20, 0, 10, 20)]
	assert !snap_move(rc(42, 5, 10, 10), anchors, SnapConfig{ snap_spacing: false })!.snapped_x
	// Moving the left edge of this rectangle to 40 would space it equally, but a resize does not.
	res := snap_resize(rc(35, 0, 4, 20), .right, anchors, SnapConfig{})!
	assert !res.snapped_x && res.rect == rc(35, 0, 4, 20)
	edge := snap_resize(rc(41, 0, 4, 20), .left, anchors, SnapConfig{})!
	assert !edge.snapped_x && edge.spacings.len == 0
}

fn test_grid_snaps_to_the_nearest_line() ! {
	res := snap_move(rc(13, 100, 5, 5), []Anchor{}, SnapConfig{ grid_step: 8 })!
	assert res.rect == rc(16, 96, 5, 5)
	assert res.dx == 3 && res.dy == -4
	assert res.guides == [
		GuideLine{
			axis:     .x
			kind:     .grid
			position: 16
			start:    96
			end:      101
		},
		GuideLine{
			axis:     .y
			kind:     .grid
			position: 96
			start:    16
			end:      21
		},
	]
	assert !snap_move(rc(13, 100, 5, 5), []Anchor{}, SnapConfig{})!.snapped_x
	assert snap_move(rc(-13, -3, 5, 5), []Anchor{}, SnapConfig{ grid_step: 8 })!.rect == rc(-16, 0, 5, 5)
}

fn test_grid_lines_closer_than_the_tolerance_give_one_guide() ! {
	res := snap_move(rc(0.3, 0, 1, 1), []Anchor{}, SnapConfig{ grid_step: 1e-12 })!
	assert res.snapped_x && res.snapped_y
	assert res.guides.len == 2
	assert res.guides.map(it.kind) == [GuideKind.grid, .grid]
}

fn test_a_tiny_grid_step_snaps_in_place_at_any_coordinate() ! {
	// max_coord / 1e-300 overflows a float, so the grid line has to come from the remainder.
	for rect in [rc(10, -10, 3, 3), rc(max_coord, -max_coord, 0, 0), rc(-max_coord, max_coord, 0, 0)] {
		res := snap_move(rect, []Anchor{}, SnapConfig{ grid_step: 1e-300 })!
		assert res.rect == rect && res.dx == 0 && res.dy == 0
		assert res.snapped_x && res.snapped_y
		assert res.guides.map(it.position) == [rect.x, rect.y]
		grown := snap_resize(rect, .bottom_right, []Anchor{}, SnapConfig{
			grid_step:  1e-300
			min_width:  0
			min_height: 0
		})!
		assert grown.rect == rect && grown.snapped_x && grown.snapped_y
	}
}

fn test_resize_snaps_only_the_dragged_edge() ! {
	right := snap_resize(rc(0, 0, 20, 20), .right, [an('a', 23, 100, 10, 10)], SnapConfig{})!
	assert right.rect == rc(0, 0, 23, 20)
	assert right.dx == 3 && right.snapped_x && !right.snapped_y
	assert right.guides == [
		GuideLine{
			axis:      .x
			kind:      .edge
			position:  23
			start:     0
			end:       110
			anchor_id: 'a'
		},
	]
	left := snap_resize(rc(10, 0, 20, 20), .left, [an('a', 0, 100, 7, 10)], SnapConfig{})!
	assert left.rect == rc(7, 0, 23, 20) && left.dx == -3
	grid := snap_resize(rc(0, 0, 13, 10), .right, []Anchor{}, SnapConfig{ grid_step: 8 })!
	assert grid.rect == rc(0, 0, 16, 10) && grid.guides.map(it.kind) == [GuideKind.grid]
	center := snap_resize(rc(0, 0, 20, 20), .bottom, [an('a', 50, 0, 10, 46)], SnapConfig{})!
	assert center.rect == rc(0, 0, 20, 23) && center.guides.map(it.kind) == [GuideKind.center]
}

fn test_resize_snaps_both_edges_of_a_corner() ! {
	tl := snap_resize(rc(10, 10, 20, 20), .top_left, [an('a', 0, 0, 8, 7)], SnapConfig{})!
	assert tl.rect == rc(8, 7, 22, 23)
	assert tl.dx == -2 && tl.dy == -3 && tl.snapped_x && tl.snapped_y
	br := snap_resize(rc(0, 0, 20, 20), .bottom_right, [an('a', 22, 23, 5, 5)], SnapConfig{})!
	assert br.rect == rc(0, 0, 22, 23) && br.dx == 2 && br.dy == 3
	tr := snap_resize(rc(0, 10, 20, 20), .top_right, [an('a', 22, 0, 5, 8)], SnapConfig{})!
	assert tr.rect == rc(0, 8, 22, 22)
	bl := snap_resize(rc(10, 0, 20, 20), .bottom_left, [an('a', 0, 22, 8, 5)], SnapConfig{})!
	assert bl.rect == rc(8, 0, 22, 22)
}

fn test_resize_skips_snaps_below_the_minimum_size() ! {
	anchors := [an('a', 17, 100, 0, 5), an('b', 24, 200, 0, 5)]
	free := snap_resize(rc(0, 0, 20, 20), .right, anchors, SnapConfig{})!
	assert free.rect.width == 17
	limited := snap_resize(rc(0, 0, 20, 20), .right, anchors, SnapConfig{ min_width: 18 })!
	assert limited.rect.width == 24 && limited.dx == 4
	rows := [an('a', 100, 17, 5, 0), an('b', 200, 24, 5, 0)]
	tall := snap_resize(rc(0, 0, 20, 20), .bottom, rows, SnapConfig{ min_height: 18 })!
	assert tall.rect.height == 24 && tall.dy == 4
	// A snap that would turn the rectangle inside out is never taken.
	flat := snap_resize(rc(0, 0, 4, 4), .right, [an('a', -1, 0, 0, 0)], SnapConfig{ min_width: 0 })!
	assert !flat.snapped_x
}

fn test_resize_rejects_unknown_edges_and_small_rectangles() {
	for number in [99, -1] {
		assert resize_error(rc(0, 0, 20, 20), unsafe { ResizeEdge(number) }, []Anchor{}, SnapConfig{}) == bad_resize
	}
	assert resize_error(rc(0, 0, 0.5, 20), .right, []Anchor{}, SnapConfig{}) == bad_resize
	assert resize_error(rc(0, 0, 20, 0.5), .right, []Anchor{}, SnapConfig{}) == bad_resize
	assert resize_error(rc(0, 0, 0, 0), .left, []Anchor{}, SnapConfig{ min_width: 0, min_height: 0 }) == ''
	assert move_error(rc(0, 0, 0.5, 0.5), []Anchor{}, SnapConfig{}) == ''
}

fn test_results_stay_inside_the_limits() ! {
	anchors := [an('a', max_coord - 7, 0, 10, 10)]
	cfg := SnapConfig{
		snap_centers: false
	}
	// The nearer right edge of the anchor is beyond max_coord, so the farther left edge wins.
	res := snap_move(rc(max_coord - 1, 100, 0, 0), anchors, cfg)!
	assert res.rect.x == max_coord - 7
	assert move_error(res.rect, anchors, cfg) == ''
	low := snap_move(rc(-max_coord + 1, 100, 0, 0), [an('a', -max_coord, 0, 0, 0)], cfg)!
	assert low.rect.x == -max_coord
}

fn test_negative_zero_is_accepted_and_never_returned() ! {
	neg := math.copysign(0.0, -1.0)
	assert math.signbit(neg)
	assert move_error(rc(neg, neg, neg, neg), [an('z', neg, neg, neg, neg)], SnapConfig{
		threshold: neg
		grid_step: neg
		min_width: neg
	}) == ''
	cfg := SnapConfig{
		snap_centers: false
	}
	res := snap_move(rc(2, 100, 5, 5), [an('z', neg, 0, 10, 10)], cfg)!
	assert res.rect.x == 0 && !math.signbit(res.rect.x)
	assert res.guides.len == 1 && !math.signbit(res.guides[0].position)
}

fn test_negative_zero_is_never_returned_in_any_field() ! {
	neg := math.copysign(0.0, -1.0)
	still := snap_move(rc(neg, 50, 5, 5), []Anchor{}, SnapConfig{})!
	assert !math.signbit(still.rect.x)
	all := snap_move(rc(neg, neg, neg, neg), []Anchor{}, SnapConfig{})!
	assert !has_negative_zero(all) && !all.snapped_x
	cfg := SnapConfig{
		snap_centers: false
	}
	line := snap_move(rc(2, 100, 5, 5), [an('z', 0, neg, 10, 10)], cfg)!
	assert line.guides.len == 1 && !math.signbit(line.guides[0].start)
	row := [an('a', -20, 0, 10, 20), an('b', neg, 0, 10, 20)]
	gap := snap_move(rc(22, 5, 10, 10), row, SnapConfig{})!
	assert gap.spacings.len == 1 && !math.signbit(gap.spacings[0].a_end)
	for res in [still, line, gap] {
		assert !has_negative_zero(res)
	}
}

fn test_decimal_rounding_does_not_hide_a_guide() ! {
	// 0.1 + 0.2 is not 0.3, so this needs the tolerance.
	res := snap_move(rc(2.3, 100, 0, 0), [an('a', 0.1, 0, 0.2, 10), an('b', 0.3, 0, 50, 10)],
		SnapConfig{ snap_centers: false })!
	assert res.guides.map(it.anchor_id) == ['a', 'b']
	// 0.3 is just below three steps of 0.1, so fmod returns almost a whole step.
	grid := snap_move(rc(0.3, 100, 0, 0), [an('a', 0.3, 0, 0, 10)], SnapConfig{ grid_step: 0.1 })!
	assert grid.rect.x == 0.3
	assert x_lines(grid).map(it.kind) == [GuideKind.edge, .center, .grid]
}

fn test_rounding_does_not_decide_at_large_coordinates() ! {
	far := snap_move(rc(100000002.2, 100, 0, 0), [an('a', 100000000.1, 0, 0.1, 10),
		an('b', 100000000.2, 0, 50, 10)], SnapConfig{ snap_centers: false })!
	assert far.guides.map(it.anchor_id) == ['a', 'b']
	// The edge is 3 to the right and the center 3 to the left, also when rounded far from 0.
	for origin in [0.0, 1e8] {
		tie := snap_move(rc(origin, 500, 0.8, 0), [
			an('e', origin - 98.6, 0, 102.4, 10),
			an('c', origin - 53, 0, 100.8, 10),
		], SnapConfig{})!
		assert tie.dx > 0 && tie.guides.map(it.kind) == [GuideKind.edge]
	}
}

fn test_a_very_narrow_rectangle_gets_no_duplicate_guides() ! {
	// Both edges of the rectangle round to the same place, so each anchor gets one line.
	res := snap_move(rc(999999992, 100, 2e-8, 0), [an('a', 999999990, 0, 0, 10),
		an('b', 999999990, 20, 0, 10)], SnapConfig{ snap_centers: false })!
	assert res.guides.map(it.anchor_id) == ['a', 'b']
	x := max_coord
	edges := SnapConfig{
		threshold:    0
		snap_centers: false
		snap_spacing: false
	}
	dups := snap_move(rc(x, 0, 2e-9, 1), [an('b', x, 0, 0, 1), an('a', x, 0, 0, 1)], edges)!
	assert x_lines(dups).map(it.anchor_id) == ['a', 'b']
}

fn test_thin_edges_and_small_gaps_are_not_skipped() ! {
	edges := SnapConfig{
		threshold:    0
		snap_centers: false
		snap_spacing: false
	}
	thin_rect := snap_move(rc(0, 0, 5e-10, 1), [an('a', 1.25e-9, 0, 0, 1)], edges)!
	thin_anchor := snap_move(rc(0, 0, 0, 1), [an('a', -1.25e-9, 0, 5e-10, 1)], edges)!
	assert thin_rect.snapped_x && thin_anchor.snapped_x
	space := SnapConfig{
		threshold:    0
		snap_edges:   false
		snap_centers: false
	}
	// Places within 1e-5 are equal, so a gap of 1e-9 is no gap.
	tiny := snap_move(rc(3e-9, 0, 0, 1), [an('a', 0, 0, 1e-9, 1), an('b', 2e-9, 0, 5e-10, 1)],
		space)!
	assert !tiny.snapped_x && tiny.spacings.len == 0
	pair := [an('a', 0, 0, 1e-4, 1), an('b', 3e-4, 0, 1e-4, 1)]
	outer := snap_move(rc(6e-4, 0, 0, 1), pair, space)!
	inner := snap_move(rc(1.5e-4, 0, 1e-4, 1), pair, space)!
	assert outer.snapped_x && outer.spacings.len == 1 && outer.spacings[0].b_end == outer.rect.x
	assert inner.snapped_x && inner.spacings.len == 1 && inner.spacings[0].a_end == inner.rect.x
	for res in [outer, inner] {
		assert res.spacings[0].a_end - res.spacings[0].a_start > tolerance
		assert res.spacings[0].b_end - res.spacings[0].b_start > tolerance
	}
}

fn test_anchors_that_are_not_apart_form_no_gap() ! {
	// Anchors on top of each other are never apart along the axis, so no pair of them is tried as
	// a row, with the grid alone and with every kind of snap on.
	mut stack := []Anchor{}
	for i in 0 .. max_items {
		stack << an('n${i}', 0, 0, 1, 1)
	}
	grid := snap_move(rc(0, 0, 1, 1), stack, SnapConfig{
		grid_step:    1
		snap_edges:   false
		snap_centers: false
	})!
	assert grid.snapped_x && grid.snapped_y && grid.guides.len == 2 && grid.spacings.len == 0
	assert grid.guides.all(it.kind == .grid)
	all := snap_move(rc(0.5, 0.25, 1, 1), stack, SnapConfig{})!
	assert all.snapped_x && all.snapped_y && all.rect.x == 0 && all.rect.y == 0
	assert all.spacings.len == 0 && all.guides.len == 6 * max_items
	// A gap of exactly 1e-5 is no gap, and one of 2e-5 is, both for the snap and for its marks.
	only_gaps := SnapConfig{
		threshold:    0
		snap_edges:   false
		snap_centers: false
	}
	at := snap_move(rc(2e-5, 0, 0, 1), [an('a', 0, 0, 0, 1), an('b', 1e-5, 0, 0, 1)], only_gaps)!
	assert !at.snapped_x && at.spacings.len == 0
	above := snap_move(rc(4e-5, 0, 0, 1), [an('a', 0, 0, 0, 1), an('b', 2e-5, 0, 0, 1)], only_gaps)!
	assert above.snapped_x && above.spacings.len == 1 && above.spacings[0].gap == 2e-5
	assert above.spacings[0].anchor_a == 'a' && above.spacings[0].anchor_b == 'b'
	// Held 8e-6 after b by the center of c, the rectangle is too close to b for a gap of its own,
	// although a and b are 1.5e-5 apart and the two distances differ by less than 1e-5.
	b_end := 1.5e-5 + 1.0
	held := snap_move(rc(b_end + 8e-6, 0, 0, 1), [an('a', 0, 0, 0, 1), an('b', 1.5e-5, 0, 1, 1),
		an('c', b_end + 8e-6, 5, 0, 1)], SnapConfig{ threshold: 0, snap_edges: false })!
	assert held.snapped_x && held.rect.x == b_end + 8e-6 && held.spacings.len == 0
	assert held.guides.any(it.kind == .center && it.anchor_id == 'c')
}

fn test_rounding_does_not_make_a_gap_between_touching_anchors() ! {
	// 17.4 + 51.8 rounds to just below 69.2, which must not count as a gap to repeat at about 99.2.
	row := [an('a', 17.4, 0, 51.8, 20), an('b', 69.2, 0, 30, 20)]
	off := snap_move(rc(101.2, 0, 40, 20), row, SnapConfig{ snap_edges: false, snap_centers: false })!
	assert !off.snapped_x && off.spacings.len == 0
	// Flush against a, the rectangle must not get a SpacingGuide with a gap of about 3.6e-15.
	flush := [an('a', 13.7, 0, 35.9, 20), an('b', 49.6, 0, 30, 20)]
	res := snap_move(rc(-36.7, 0, 48.4, 20), flush, SnapConfig{})!
	assert res.snapped_x && res.spacings.len == 0
}

fn test_rounding_does_not_make_a_band_out_of_touching_rectangles() ! {
	// 0.1 + 0.2 ends just above 0.3, where the rectangle starts, so the three only touch.
	row := [an('a', 0, 0.1, 10, 0.2), an('b', 20, 0.1, 10, 0.2)]
	off := snap_move(rc(40, 0.3, 10, 10), row, SnapConfig{ snap_edges: false, snap_centers: false })!
	assert !off.snapped_x && off.spacings.len == 0
	// Snapped by an edge instead, the rectangle still gets no gap marks from that row.
	edge := snap_move(rc(40, 0.3, 10, 10), [row[0], row[1], an('c', 40, 50, 0, 1)], SnapConfig{
		snap_centers: false
	})!
	assert edge.snapped_x && edge.spacings.len == 0
	assert x_lines(edge).map(it.anchor_id) == ['c']
}

fn test_guides_are_measured_on_the_returned_rectangle() ! {
	cfg := SnapConfig{
		threshold:    0
		snap_centers: false
		snap_spacing: false
	}
	// The right edge ends up at 0, and each anchor is measured from there.
	for width, point in {
		5e7: 1.0001e-5
		1e7: 9.9999e-6
	} {
		rect := rc(-width, 0, width, 1)
		anchors := [an('exact', 0, 0, 0, 1), an('boundary', point, 0, 0, 1)]
		want := if point > tolerance { ['exact'] } else { ['boundary', 'exact'] }
		resized := snap_resize(rect, .right, anchors, cfg)!
		moved := snap_move(rect, anchors, cfg)!
		assert x_lines(resized).map(it.anchor_id) == want
		assert x_lines(moved).map(it.anchor_id) == want
	}
	// The returned rectangle leaves gaps of 1 and 1.0000099999, equal within 1e-5.
	spaced := snap_move(rc(-1e7, 0, 9999999, 1), [an('a', 0, 0, 0, 1), an('b', 1.0000099999, 0, 0, 1),
		an('winner', -1e7, 100, 0, 1)], SnapConfig{
		...cfg
		snap_spacing: true
	})!
	assert spaced.dx == 0 && spaced.spacings.len == 1 && spaced.spacings[0].anchor_a == 'a'
	// Here the upper grid line rounds to 999999999 and the lower one to 1.0014e-5 below it.
	grid := snap_move(rc(999999999, 0, 0, 0), []Anchor{}, SnapConfig{ grid_step: 0.0000099999999899986 })!
	assert grid.dx == 0 && grid.rect.x == 999999999
	assert grid.guides.map(it.position) == [999999999.0, 0]
}

fn test_a_resize_already_at_the_minimum_width_still_lines_up() ! {
	// Recomputing 100.2 - 100.1 gives 0.09999999999999432, below the minimum.
	rect := rc(100.1, 0, 0.1, 1)
	cfg := SnapConfig{
		threshold:    0
		snap_centers: false
		min_width:    0.1
		min_height:   0
	}
	res := snap_resize(rect, .left, [an('a', 100.1, 0, 0, 1)], cfg)!
	assert res.snapped_x && res.rect == rect && res.dx == 0
}

fn test_dx_the_rectangle_and_the_guides_agree_after_rounding() ! {
	// 1e-8 is below the spacing of floats at 5e8, so the right edge stays at 0.
	wide := rc(-5e8, 0, 5e8, 1)
	edges := SnapConfig{
		threshold:    1
		snap_centers: false
		snap_spacing: false
	}
	right := snap_resize(wide, .right, [an('a', 1e-8, 0, 0, 1)], edges)!
	assert right.snapped_x && right.dx == 0 && right.rect.x + right.rect.width == 0
	assert right.guides.map(it.position) == [0.0]
	// Floats are 2^-23 apart at 2^29, so the rectangle between the anchors rounds to no width.
	base, ulp := 536870912.0, 1.0 / 8388608
	space := SnapConfig{
		threshold:    256 * ulp
		snap_edges:   false
		snap_centers: false
	}
	res := snap_move(rc(base, 0, ulp / 4, 1), [an('a', base, 0, 0, 1),
		an('b', base + 512 * ulp, 0, 0, 1)], space)!
	assert res.rect.x == base + res.dx && res.dx == 256 * ulp && res.spacings.len == 1
	gap := res.spacings[0]
	assert gap.gap == gap.a_end - gap.a_start && gap.gap > tolerance
	assert math.abs(gap.gap - (gap.b_end - gap.b_start)) <= tolerance
	assert gap.a_start == base && gap.a_end == res.rect.x && gap.b_start == res.rect.x
}

fn test_a_line_just_beyond_the_threshold_gets_a_guide_at_the_winner() ! {
	edges := SnapConfig{
		threshold:    0
		snap_centers: false
		snap_spacing: false
	}
	for a, b in {
		7.5e-10: 1.25e-9
		6e-6:    1.5e-5
	} {
		// b is beyond the threshold from the start, but within the tolerance of where a puts it.
		res := snap_move(rc(0, 0, 0, 1), [an('a', a, 0, 0, 1), an('b', b, 0, 0, 1)], edges)!
		assert res.rect.x == a && x_lines(res).map(it.anchor_id) == ['a', 'b']
	}
}

fn test_grid_neighbors_may_round_and_stay_within_the_tolerance() ! {
	// The exact lines are 12 / 2^27 below and 9 / 2^27 above, and both round to 16 / 2^27 away.
	step := 21.0 / 134217728
	res := snap_move(rc(999999999, -999999999, 0, 0), []Anchor{}, SnapConfig{ grid_step: step })!
	assert res.dx == -16.0 / 134217728 && res.dy == -16.0 / 134217728
	assert res.rect.x == 999999999 + res.dx && res.rect.y == -999999999 + res.dy
	assert res.guides.map(it.position) == [res.rect.x, res.rect.y]
	zero := snap_move(rc(7.5e-10, 0, 0, 0), []Anchor{}, SnapConfig{ threshold: 0, grid_step: 1 })!
	assert zero.dx == -7.5e-10 && zero.rect.x == 0 && zero.snapped_x
	// The farther neighbor is from + (step - rem), and both the difference and the sum may round.
	// Here the nearer line at 0 would make the rectangle too wide, and the left edge ends one
	// float above the line at step, which a float can hold. The guide follows the edge.
	unit := 1.0 / 8388608
	far_step := 800000000 + unit
	far := snap_resize(rc(3 * unit / 2, 0, max_coord, 1), .left, []Anchor{}, SnapConfig{
		threshold: max_coord
		grid_step: far_step
	})!
	assert far.snapped_x && far.rect.x - far_step == unit && unit <= tolerance
	assert far.guides.len == 1 && far.guides[0].kind == .grid && far.guides[0].position == far.rect.x
}

fn test_rejects_values_out_of_range() {
	nan := math.nan()
	inf := math.inf(1)
	for value in [nan, inf, -inf, max_coord + 1, -max_coord - 1] {
		assert move_error(rc(value, 0, 1, 1), []Anchor{}, SnapConfig{}) == bad_input
		assert move_error(rc(0, value, 1, 1), []Anchor{}, SnapConfig{}) == bad_input
		assert move_error(rc(0, 0, 1, 1), [an('a', value, 0, 1, 1)], SnapConfig{}) == bad_anchor
		assert move_error(rc(0, 0, 1, 1), [an('a', 0, value, 1, 1)], SnapConfig{}) == bad_anchor
	}
	for value in [nan, inf, -inf, max_coord + 1, -1.0, -1e-300] {
		assert move_error(rc(0, 0, value, 1), []Anchor{}, SnapConfig{}) == bad_input
		assert move_error(rc(0, 0, 1, value), []Anchor{}, SnapConfig{}) == bad_input
		assert move_error(rc(0, 0, 1, 1), [an('a', 0, 0, value, 1)], SnapConfig{}) == bad_anchor
		assert move_error(rc(0, 0, 1, 1), [an('a', 0, 0, 1, value)], SnapConfig{}) == bad_anchor
		assert move_error(rc(0, 0, 1, 1), []Anchor{}, SnapConfig{ threshold: value }) == bad_input
		assert move_error(rc(0, 0, 1, 1), []Anchor{}, SnapConfig{ grid_step: value }) == bad_input
		assert move_error(rc(0, 0, 1, 1), []Anchor{}, SnapConfig{ min_width: value }) == bad_input
		assert move_error(rc(0, 0, 1, 1), []Anchor{}, SnapConfig{ min_height: value }) == bad_input
		assert resize_error(rc(0, 0, 1, 1), .left, []Anchor{}, SnapConfig{ threshold: value }) == bad_input
	}
	edge := SnapConfig{
		threshold:  max_coord
		grid_step:  max_coord
		min_width:  0
		min_height: 0
	}
	assert move_error(rc(max_coord, -max_coord, max_coord, max_coord), [
		an('a', -max_coord, max_coord, max_coord, 0),
	], edge) == ''
}

fn test_anchor_count_is_limited() ! {
	mut many := []Anchor{}
	for i in 0 .. max_items {
		many << an('n${i}', f64(i) * 20, f64(i) * 40, 10, 10)
	}
	assert snap_move(rc(3, 3, 10, 10), many, SnapConfig{})!.rect.x == 0
	many << an('extra', -500, -500, 1, 1)
	assert move_error(rc(3, 3, 10, 10), many, SnapConfig{}) == bad_anchor
	assert resize_error(rc(3, 3, 10, 10), .left, many, SnapConfig{}) == bad_anchor
}

fn test_anchor_ids_must_be_unique() {
	assert move_error(rc(0, 0, 1, 1), [an('a', 0, 0, 1, 1), an('a', 5, 5, 1, 1)], SnapConfig{}) == duplicate_id
	spread := [an('b', 0, 0, 1, 1), an('a', 5, 5, 1, 1), an('b', 9, 9, 1, 1)]
	assert move_error(rc(0, 0, 1, 1), spread, SnapConfig{}) == duplicate_id
	assert resize_error(rc(0, 0, 1, 1), .top, spread, SnapConfig{}) == duplicate_id
}

fn test_anchor_ids_are_checked_utf8_without_controls_or_white_space() {
	assert white_space.len == 25
	for code in white_space {
		assert !valid_id('a' + utf32_to_str(code) + 'b')
		assert !valid_id(utf32_to_str(code))
	}
	for b in 0 .. 0x20 {
		assert !valid_id('a' + u8(b).ascii_str())
	}
	assert !valid_id('a\x7f')
	for code in 0x80 .. 0xa0 {
		assert !valid_id('a' + utf32_to_str(u32(code)))
	}
	for code in [u32(0xa1), 0x167f, 0x1681, 0x1fff, 0x200b, 0x2027, 0x202a, 0x205e, 0x2060, 0x3001] {
		assert valid_id('a' + utf32_to_str(code))
	}
	for id in ['a', 'node-1', '\xc3\xbc', '\xe6\x97\xa5\xe6\x9c\xac', '\xf0\x9f\x98\x80', '\xf4\x8f\xbf\xbf',
		'x'.repeat(max_id_len), '\xe6\x97\xa5'.repeat(42) + 'xx'] {
		assert valid_id(id), id
	}
	for id in ['', 'x'.repeat(max_id_len + 1), '\xe6\x97\xa5'.repeat(43), '\x80', '\xbf', 'id\xc2',
		'id\xe6\x97', '\xf0\x9f\x98', '\xc0\x80', '\xc1\xbf', '\xe0\x81\x81', '\xf0\x80\x81\x81',
		'\xed\xa0\x80', '\xed\xbf\xbf', '\xf4\x90\x80\x80', '\xf5\x80\x80\x80', '\xff', '\xe2\x28\xa1',
		'a\xc2\x41', '\xf0\x9f\x98\x41'] {
		assert !valid_id(id)
	}
	assert move_error(rc(0, 0, 1, 1), [an('a b', 0, 0, 1, 1)], SnapConfig{}) == bad_anchor
	assert move_error(rc(0, 0, 1, 1), [an('', 0, 0, 1, 1)], SnapConfig{}) == bad_anchor
	assert move_error(rc(0, 0, 1, 1), [an('\xe3\x80\x80', 0, 0, 1, 1)], SnapConfig{}) == bad_anchor
}

fn test_plain_structs_decode_from_json() ! {
	rect := json2.decode[Rect]('{"x":104.0,"y":40.0,"width":30.0,"height":20.0}')!
	anchor := json2.decode[Anchor]('{"id":"a","rect":{"x":100.0,"y":0.0,"width":50.0,"height":20.0}}')!
	cfg := json2.decode[SnapConfig]('{"threshold":6.0,"grid_step":0.0,"snap_edges":true,"snap_centers":true,"snap_spacing":true,"min_width":1.0,"min_height":1.0}')!
	assert snap_move(rect, [anchor], cfg)!.rect == rc(100, 40, 30, 20)
	negative := json2.decode[SnapConfig]('{"threshold":-1.0,"grid_step":0.0,"snap_edges":true,"snap_centers":true,"snap_spacing":true,"min_width":1.0,"min_height":1.0}')!
	assert move_error(rect, [anchor], negative) == bad_input
	spaced := json2.decode[Anchor]('{"id":"a b","rect":{"x":0.0,"y":0.0,"width":1.0,"height":1.0}}')!
	assert move_error(rect, [spaced], cfg) == bad_anchor
	inside_out := json2.decode[Rect]('{"x":0.0,"y":0.0,"width":-5.0,"height":1.0}')!
	assert move_error(inside_out, [anchor], cfg) == bad_input
}

// The reference below finds every snap by trying every place, without the shortcuts of the module,
// and measures the guides on the final rectangle. Its layouts use multiples of 0.5, so that every
// sum and comparison here is exact. Gaps and shared bands still have to exceed 1e-5, as touching
// does not count; the tests above cover the rest of the tolerance.

struct Pick {
	kind  GuideKind
	delta f64
}

struct Lcg {
mut:
	state u64
}

fn (mut g Lcg) below(n int) int {
	g.state = g.state * 6364136223846793005 + 1442695040888963407
	return int((g.state >> 33) % u64(n))
}

// half returns a multiple of 0.5, and half of its zeros as -0.0, which no result may return.
fn (mut g Lcg) half(n int, shift f64) f64 {
	value := f64(g.below(n)) / 2 - shift
	return if value == 0 && g.below(2) == 0 { math.copysign(0.0, -1.0) } else { value }
}

fn (mut g Lcg) rect() Rect {
	x := g.half(96, 8)
	y := g.half(96, 8)
	width := g.half(32, 0)
	height := g.half(32, 0)
	return rc(x, y, width, height)
}

fn flip(r Rect) Rect {
	return rc(r.y, r.x, r.height, r.width)
}

fn flip_all(anchors []Anchor) []Anchor {
	return anchors.map(Anchor{ id: it.id, rect: flip(it.rect) })
}

fn ref_overlap(a Rect, b Rect, c Rect) bool {
	top := math.max(a.y, math.max(b.y, c.y))
	bottom := math.min(a.y + a.height, math.min(b.y + b.height, c.y + c.height))
	return bottom - top > tolerance
}

// ref_empty tells if no anchor but a and b reaches into the gap from left to right, in the band
// that a and b share with the rectangle. Anchors that enclose both a and b do not count.
fn ref_empty(left f64, right f64, rect Rect, a Anchor, b Anchor, anchors []Anchor) bool {
	top := math.max(rect.y, math.max(a.rect.y, b.rect.y))
	bottom := math.min(rect.y + rect.height, math.min(a.rect.y + a.rect.height,
		b.rect.y + b.rect.height))
	for o in anchors {
		if o.id == a.id || o.id == b.id {
			continue
		}
		x_end := o.rect.x + o.rect.width
		y_end := o.rect.y + o.rect.height
		encloses := [a.rect, b.rect].all(it.x >= o.rect.x && it.y >= o.rect.y
			&& it.x + it.width <= x_end && it.y + it.height <= y_end)
		if x_end > left && o.rect.x < right && y_end > top && o.rect.y < bottom
			&& o.rect.height > 0 && !encloses {
			return false
		}
	}
	return true
}

fn ref_better(p Pick, q Pick) bool {
	if math.abs(p.delta) != math.abs(q.delta) {
		return math.abs(p.delta) < math.abs(q.delta)
	}
	if p.kind != q.kind {
		return int(p.kind) < int(q.kind)
	}
	return p.delta < q.delta
}

// ref_apply moves the measured edge by delta. mode is move, left (the left or top edge), right or
// none.
fn ref_apply(start f64, size f64, mode string, delta f64) (f64, f64) {
	if mode == 'move' {
		return start + delta, size
	}
	if mode == 'left' {
		return start + delta, size - delta
	}
	if mode == 'right' {
		return start, size + delta
	}
	return start, size
}

fn ref_pick(rect Rect, anchors []Anchor, cfg SnapConfig, mode string, min_size f64) (bool, f64) {
	if mode == 'none' {
		return false, 0.0
	}
	edge := if mode == 'right' { rect.x + rect.width } else { rect.x }
	tips := if mode == 'move' { [0.0, rect.width] } else { [0.0] }
	mid := if mode == 'move' { rect.width / 2 } else { 0.0 }
	mut picks := []Pick{}
	for a in anchors {
		for tip in tips {
			if cfg.snap_edges {
				picks << Pick{ kind: .edge, delta: a.rect.x - (edge + tip) }
				picks << Pick{ kind: .edge, delta: a.rect.x + a.rect.width - (edge + tip) }
			}
		}
		if cfg.snap_centers {
			picks << Pick{ kind: .center, delta: a.rect.x + a.rect.width / 2 - (edge + mid) }
		}
		for b in anchors {
			gap := b.rect.x - (a.rect.x + a.rect.width)
			if mode != 'move' || !cfg.snap_spacing || gap <= tolerance
				|| !ref_overlap(rect, a.rect, b.rect) {
				continue
			}
			a_end := a.rect.x + a.rect.width
			b_end := b.rect.x + b.rect.width
			apart := ref_empty(a_end, b.rect.x, rect, a, b, anchors)
			if apart && ref_empty(a.rect.x - gap, a.rect.x, rect, a, b, anchors) {
				picks << Pick{ kind: .spacing, delta: a.rect.x - gap - rect.width - edge }
			}
			if apart && ref_empty(b_end, b_end + gap, rect, a, b, anchors) {
				picks << Pick{ kind: .spacing, delta: b_end + gap - edge }
			}
			between := a_end + (gap - rect.width) / 2
			if gap > rect.width && ref_empty(a_end, between, rect, a, b, anchors)
				&& ref_empty(between + rect.width, b.rect.x, rect, a, b, anchors) {
				picks << Pick{ kind: .spacing, delta: between - edge }
			}
		}
	}
	if cfg.grid_step > 0 {
		low := int(math.floor((edge - cfg.threshold) / cfg.grid_step)) - 1
		high := int(math.ceil((edge + cfg.threshold) / cfg.grid_step)) + 1
		for k in low .. high + 1 {
			picks << Pick{ kind: .grid, delta: f64(k) * cfg.grid_step - edge }
		}
	}
	mut found := false
	mut best := Pick{}
	for p in picks {
		start, size := ref_apply(rect.x, rect.width, mode, p.delta)
		if math.abs(p.delta) > cfg.threshold || size < min_size || size > max_coord
			|| math.abs(start) > max_coord {
			continue
		}
		if !found || ref_better(p, best) {
			best = p
			found = true
		}
	}
	return found, best.delta
}

fn ref_lines(axis Axis, fin Rect, anchors []Anchor, cfg SnapConfig, mode string) []GuideLine {
	mut tips := [fin.x]
	if mode == 'right' {
		tips = [fin.x + fin.width]
	} else if mode == 'move' && fin.width > 0 {
		tips << fin.x + fin.width
	}
	center := if mode == 'move' { fin.x + fin.width / 2 } else { tips[0] }
	mut out := []GuideLine{}
	for a in anchors {
		start := math.min(fin.y, a.rect.y)
		end := math.max(fin.y + fin.height, a.rect.y + a.rect.height)
		for p in tips {
			if cfg.snap_edges && (p == a.rect.x || p == a.rect.x + a.rect.width) {
				out << GuideLine{
					axis:      axis
					kind:      .edge
					position:  p
					start:     start
					end:       end
					anchor_id: a.id
				}
			}
		}
		if cfg.snap_centers && center == a.rect.x + a.rect.width / 2 {
			out << GuideLine{
				axis:      axis
				kind:      .center
				position:  center
				start:     start
				end:       end
				anchor_id: a.id
			}
		}
	}
	if cfg.grid_step > 0 && math.round(tips[0] / cfg.grid_step) * cfg.grid_step == tips[0] {
		out << GuideLine{
			axis:     axis
			kind:     .grid
			position: tips[0]
			start:    fin.y
			end:      fin.y + fin.height
		}
	}
	return out
}

fn ref_spacings(axis Axis, input Rect, fin Rect, anchors []Anchor) []SpacingGuide {
	mut out := []SpacingGuide{}
	for a in anchors {
		for b in anchors {
			gap := b.rect.x - (a.rect.x + a.rect.width)
			if gap <= tolerance || !ref_overlap(input, a.rect, b.rect) {
				continue
			}
			mut row := []Rect{}
			mut width := gap
			if fin.x + fin.width + gap == a.rect.x {
				row = [fin, a.rect, b.rect]
			} else if fin.x == b.rect.x + b.rect.width + gap {
				row = [a.rect, b.rect, fin]
			} else if gap > fin.width && fin.x - (a.rect.x + a.rect.width) == (gap - fin.width) / 2 {
				row = [a.rect, fin, b.rect]
				width = (gap - fin.width) / 2
			} else {
				continue
			}
			if !ref_empty(row[0].x + row[0].width, row[1].x, input, a, b, anchors)
				|| !ref_empty(row[1].x + row[1].width, row[2].x, input, a, b, anchors) {
				continue
			}
			top := math.max(input.y, math.max(a.rect.y, b.rect.y))
			bottom := math.min(input.y + input.height, math.min(a.rect.y + a.rect.height,
				b.rect.y + b.rect.height))
			out << SpacingGuide{
				axis:      axis
				gap:       width
				cross_pos: (top + bottom) / 2
				a_start:   row[0].x + row[0].width
				a_end:     row[1].x
				b_start:   row[1].x + row[1].width
				b_end:     row[2].x
				anchor_a:  a.id
				anchor_b:  b.id
			}
		}
	}
	return out
}

fn ref_line_before(a GuideLine, b GuideLine) bool {
	if a.axis != b.axis {
		return int(a.axis) < int(b.axis)
	}
	if a.kind != b.kind {
		return int(a.kind) < int(b.kind)
	}
	if a.position != b.position {
		return a.position < b.position
	}
	return a.anchor_id < b.anchor_id
}

fn ref_gap_before(a SpacingGuide, b SpacingGuide) bool {
	if a.axis != b.axis {
		return int(a.axis) < int(b.axis)
	}
	if a.anchor_a != b.anchor_a {
		return a.anchor_a < b.anchor_a
	}
	return a.anchor_b < b.anchor_b
}

fn ref_sort_lines(mut lines []GuideLine) {
	for i in 1 .. lines.len {
		mut j := i
		for j > 0 && ref_line_before(lines[j], lines[j - 1]) {
			lines[j], lines[j - 1] = lines[j - 1], lines[j]
			j--
		}
	}
}

fn ref_sort_gaps(mut gaps []SpacingGuide) {
	for i in 1 .. gaps.len {
		mut j := i
		for j > 0 && ref_gap_before(gaps[j], gaps[j - 1]) {
			gaps[j], gaps[j - 1] = gaps[j - 1], gaps[j]
			j--
		}
	}
}

fn ref_snap(rect Rect, x_mode string, y_mode string, anchors []Anchor, cfg SnapConfig) SnapResult {
	x_min := if x_mode == 'move' { 0.0 } else { cfg.min_width }
	y_min := if y_mode == 'move' { 0.0 } else { cfg.min_height }
	turned := flip_all(anchors)
	snapped_x, dx := ref_pick(rect, anchors, cfg, x_mode, x_min)
	snapped_y, dy := ref_pick(flip(rect), turned, cfg, y_mode, y_min)
	x, width := ref_apply(rect.x, rect.width, if snapped_x { x_mode } else { 'none' }, dx)
	y, height := ref_apply(rect.y, rect.height, if snapped_y { y_mode } else { 'none' }, dy)
	fin := rc(x, y, width, height)
	mut lines := []GuideLine{}
	mut gaps := []SpacingGuide{}
	if snapped_x {
		lines << ref_lines(.x, fin, anchors, cfg, x_mode)
		if x_mode == 'move' && cfg.snap_spacing {
			gaps << ref_spacings(.x, rect, fin, anchors)
		}
	}
	if snapped_y {
		lines << ref_lines(.y, flip(fin), turned, cfg, y_mode)
		if y_mode == 'move' && cfg.snap_spacing {
			gaps << ref_spacings(.y, flip(rect), flip(fin), turned)
		}
	}
	ref_sort_lines(mut lines)
	ref_sort_gaps(mut gaps)
	return SnapResult{
		rect:      fin
		snapped_x: snapped_x
		snapped_y: snapped_y
		dx:        dx
		dy:        dy
		guides:    lines
		spacings:  gaps
	}
}

fn check_same(got SnapResult, want SnapResult, label string) {
	assert got.rect == want.rect, label
	assert got.snapped_x == want.snapped_x && got.snapped_y == want.snapped_y, label
	assert got.dx == want.dx && got.dy == want.dy, label
	assert got.guides == want.guides, label
	assert got.spacings == want.spacings, label
	assert !has_negative_zero(got), label
}

fn random_config(mut g Lcg) SnapConfig {
	thresholds := [0.0, 1.5, 3, 6]
	steps := [0.0, 2, 2.5, 5]
	minimums := [0.0, 1, 3]
	threshold := thresholds[g.below(4)]
	grid_step := steps[g.below(4)]
	snap_edges := g.below(5) > 0
	snap_centers := g.below(5) > 0
	snap_spacing := g.below(5) > 0
	min_width := minimums[g.below(3)]
	min_height := minimums[g.below(3)]
	return SnapConfig{
		threshold:    threshold
		grid_step:    grid_step
		snap_edges:   snap_edges
		snap_centers: snap_centers
		snap_spacing: snap_spacing
		min_width:    min_width
		min_height:   min_height
	}
}

fn test_matches_the_reference_on_random_layouts() ! {
	ids := ['k', 'b', 'f', 'a', 'd', 'c']
	edges := [ResizeEdge.left, .right, .top, .bottom, .top_left, .top_right, .bottom_left,
		.bottom_right]
	x_modes := ['left', 'right', 'none', 'none', 'left', 'right', 'left', 'right']
	y_modes := ['none', 'none', 'left', 'right', 'left', 'left', 'right', 'right']
	mut g := Lcg{
		state: 20261207
	}
	mut resized := 0
	mut snapped := 0
	mut spaced := 0
	for n in 0 .. 8000 {
		mut anchors := []Anchor{}
		count := g.below(7)
		for i in 0 .. count {
			anchors << Anchor{
				id:   ids[i]
				rect: g.rect()
			}
		}
		cfg := random_config(mut g)
		rect := g.rect()
		got := snap_move(rect, anchors, cfg)!
		check_same(got, ref_snap(rect, 'move', 'move', anchors, cfg), 'move ${n}')
		if got.snapped_x || got.snapped_y {
			snapped++
		}
		if got.spacings.len > 0 {
			spaced++
		}
		for k, edge in edges {
			if rect.width < cfg.min_width || rect.height < cfg.min_height {
				assert resize_error(rect, edge, anchors, cfg) == bad_resize
				continue
			}
			res := snap_resize(rect, edge, anchors, cfg)!
			check_same(res, ref_snap(rect, x_modes[k], y_modes[k], anchors, cfg), 'resize ${n} ${edge}')
			resized++
		}
	}
	// The layouts have to exercise the rules, not only agree on doing nothing.
	assert resized > 40000 && snapped > 4000 && spaced > 80
}

fn test_matches_the_reference_for_every_position_in_a_row() ! {
	anchors := [an('c', 30, 0, 10, 20), an('a', 0, 4, 10, 20), an('b', 14, 2, 6, 20)]
	for flags in 0 .. 8 {
		for threshold in [0.0, 2, 6] {
			for grid_step in [0.0, 4, 7.5] {
				cfg := SnapConfig{
					threshold:    threshold
					grid_step:    grid_step
					snap_edges:   flags & 1 != 0
					snap_centers: flags & 2 != 0
					snap_spacing: flags & 4 != 0
				}
				for step in 0 .. 161 {
					rect := rc(f64(step) / 2 - 20, 3, 5, 10)
					got := snap_move(rect, anchors, cfg)!
					check_same(got, ref_snap(rect, 'move', 'move', anchors, cfg), 'row ${step}')
					right := snap_resize(rect, .right, anchors, cfg)!
					check_same(right, ref_snap(rect, 'right', 'none', anchors, cfg), 'right ${step}')
				}
			}
		}
	}
}
