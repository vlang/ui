// Module guides snaps a moved or resized rectangle to nearby edges, centers, equal gaps or a grid.
module guides

import math

pub const max_items = 512 // Anchors in one call.
pub const max_coord = 1_000_000_000.0 // The largest coordinate, size or setting.
pub const max_id_len = 128 // Bytes in an anchor id.
const tolerance = 1e-5 // Places this close are equal, so rounding up to max_coord cannot split them.
const min_code = [u32(0), 0, 0x80, 0x800, 0x10000]! // Lowest code point per UTF-8 length.

// Axis is the direction in which something snaps: x sideways, y up or down.
pub enum Axis {
	x
	y
}

// GuideKind is what a snap lines up with. Of equally near snaps, the kind listed first wins.
pub enum GuideKind {
	edge
	center
	spacing // Described by a SpacingGuide, never by a GuideLine.
	grid
}

// ResizeEdge is the edge or corner that is dragged.
pub enum ResizeEdge {
	left
	right
	top
	bottom
	top_left
	top_right
	bottom_left
	bottom_right
}

// Rect is a rectangle. Its left and top edges are at x and y, and its size may be 0.
pub struct Rect {
pub:
	x      f64
	y      f64
	width  f64
	height f64
}

// Anchor is a rectangle that stays where it is. Its id has to be unique within a call.
pub struct Anchor {
pub:
	id   string
	rect Rect
}

// SnapConfig has the settings for snap_move and snap_resize.
pub struct SnapConfig {
pub:
	threshold    f64 = 6.0 // The farthest a snap may move an edge. 0 finds what lines up within 1e-5.
	grid_step    f64 // The distance between grid lines, counted from 0. 0 turns the grid off.
	snap_edges   bool = true // Edge to edge, also from a left edge to a right one.
	snap_centers bool = true // Center to center, or from a dragged edge to a center.
	snap_spacing bool = true // To equal, empty gaps beside or between two anchors, in snap_move only.
	min_width    f64  = 1.0  // The smallest width that snap_resize may produce.
	min_height   f64  = 1.0
}

// GuideLine is a line at x = position (axis x) or y = position over the rectangle and the anchor.
pub struct GuideLine {
pub:
	axis      Axis
	kind      GuideKind
	position  f64
	start     f64
	end       f64
	anchor_id string // Empty for the grid.
}

// SpacingGuide is two equal gaps along axis, marked at cross_pos in the band that paired them.
pub struct SpacingGuide {
pub:
	axis      Axis
	gap       f64 // a_end - a_start, within 1e-5 of b_end - b_start.
	cross_pos f64
	a_start   f64
	a_end     f64
	b_start   f64
	b_end     f64
	anchor_a  string // The left or upper one of the two anchors.
	anchor_b  string
}

// SnapResult is the snapped rectangle and everything it lines up with on the axes that snapped.
pub struct SnapResult {
pub:
	rect      Rect
	snapped_x bool // Also true if the rectangle already lined up.
	snapped_y bool
	dx        f64            // How far the left edge moved, or the right one if only it is dragged.
	dy        f64            // How far the top edge moved, or the bottom one if only it is dragged.
	guides    []GuideLine    // Sorted by axis, kind, position and anchor_id, without duplicates.
	spacings  []SpacingGuide // Sorted by axis, anchor_a and anchor_b, without duplicates.
}

struct Candidate {
	kind   GuideKind
	target f64 // Where the measured edge goes, and once kept, where it really ends up.
	first  int // The two anchors of a spacing.
	second int
	slot   int // The place of the rectangle in the row: 0 first, 1 between, 2 last.
	rect   Rect
}

// Search finds the snap along x. For the y axis it gets every rectangle with x and y swapped.
struct Search {
	items []Anchor
	band  []Anchor // Those beside rect across the axis. Only they can form or block a row.
	cfg   SnapConfig
	left  bool // The left edge moves. When both edges move, the rectangle moves as a whole.
	right bool
	from  f64 // The edge that is measured: the left one, unless only the right one moves.
mut:
	rect  Rect // After a snap, moved along x. Its y and height stay those of the input.
	delta f64
	found []Candidate // In the order of GuideKind.
}

// snap_move returns where rect snaps to. Its size stays, and x and y snap independently.
pub fn snap_move(rect Rect, anchors []Anchor, cfg SnapConfig) !SnapResult {
	items := check_input(rect, anchors, cfg)!
	any_size := SnapConfig{ ...cfg, min_width: 0, min_height: 0 }
	return snap(clean(rect), items, any_size, true, true, true, true)
}

// snap_resize snaps the dragged edge or corner of rect. It fails if rect is below the minimum.
pub fn snap_resize(rect Rect, edge ResizeEdge, anchors []Anchor, cfg SnapConfig) !SnapResult {
	items := check_input(rect, anchors, cfg)!
	left := edge in [.left, .top_left, .bottom_left]
	right := edge in [.right, .top_right, .bottom_right]
	top := edge in [.top, .top_left, .top_right]
	bottom := edge in [.bottom, .bottom_left, .bottom_right]
	if !(left || right || top || bottom) || rect.width < cfg.min_width || rect.height < cfg.min_height {
		return error('guides: unknown resize edge, or rect is below min_width or min_height')
	}
	return snap(clean(rect), items, SnapConfig{ ...cfg, snap_spacing: false }, left, right, top, bottom)
}

fn snap(rect Rect, items []Anchor, cfg SnapConfig, left bool, right bool, top bool, bottom bool) SnapResult {
	x := search(rect, items, cfg, left, right)
	swapped := items.map(Anchor{ id: it.id, rect: swap(it.rect) })
	y := search(swap(rect), swapped, SnapConfig{ ...cfg, min_width: cfg.min_height }, top, bottom)
	snapped := clean(Rect{ x: x.rect.x, y: y.rect.x, width: x.rect.width, height: y.rect.width })
	mut lines := []GuideLine{}
	mut gaps := []SpacingGuide{}
	x.describe(.x, snapped, mut lines, mut gaps)
	y.describe(.y, swap(snapped), mut lines, mut gaps)
	return SnapResult{
		rect:      snapped
		snapped_x: x.found.len > 0
		snapped_y: y.found.len > 0
		dx:        x.delta
		dy:        y.delta
		guides:    lines
		spacings:  gaps
	}
}

fn search(rect Rect, items []Anchor, cfg SnapConfig, left bool, right bool) Search {
	from := if right && !left { rect.x + rect.width } else { rect.x }
	band := items.filter(overlap(rect, it.rect) > tolerance)
	mut s := Search{ items: items, band: band, cfg: cfg, left: left, right: right, from: from, rect: rect }
	if !left && !right {
		return s
	}
	if cfg.snap_edges {
		for offset in [0.0, if left && right { rect.width } else { 0.0 }] {
			for item in items {
				for end in [0.0, item.rect.width] {
					s.add(Candidate{ kind: .edge, target: item.rect.x + end - offset })
				}
			}
		}
	}
	if cfg.snap_centers {
		offset := if left && right { rect.width / 2 } else { 0.0 }
		for item in items {
			s.add(Candidate{ kind: .center, target: item.rect.x + item.rect.width / 2 - offset })
		}
	}
	if cfg.snap_spacing {
		for c in s.pairs(rect, cfg.threshold) {
			s.add(c)
		}
	}
	if cfg.grid_step > 0 {
		// Both neighbors. fmod is exact and the sums may round. On a line, the upper one loses a tie.
		rem := math.fmod(from, cfg.grid_step)
		other := if rem >= 0 { cfg.grid_step - rem } else { -(cfg.grid_step + rem) }
		for target in [from - rem, from + other] {
			s.add(Candidate{ kind: .grid, target: target })
		}
	}
	if s.found.len > 0 {
		least := s.found.map(math.abs(it.target - from)).sorted()[0]
		tied := s.found.filter(math.abs(it.target - from) <= least + tolerance)
		// No kind in tied comes before the first, and of that kind the place farthest left wins.
		best := tied.filter(it.kind == tied[0].kind).sorted(a.target < b.target)[0]
		s.rect = best.rect
		s.delta = best.target - from + 0.0
	}
	return s
}

// add keeps c if the next call would accept the result, with the place the edge rounds to.
fn (mut s Search) add(c Candidate) {
	x := if s.left { c.target } else { s.rect.x }
	end := if s.right { c.target } else { s.rect.x + s.rect.width }
	// In place or in a move the width stays, as recomputing it could round it below min_width.
	width := if c.target == s.from || s.left == s.right { s.rect.width } else { end - x }
	next := Rect{ ...s.rect, x: x, width: width }
	actual := if s.right && !s.left { next.x + next.width } else { next.x }
	if math.abs(actual - s.from) > s.cfg.threshold + tolerance || math.abs(actual - c.target) > tolerance
		|| !(within(next.x, -max_coord, max_coord) && within(next.width, s.cfg.min_width, max_coord)) {
		return
	}
	if c.kind == .spacing {
		s.row(next, s.band[c.first].rect, s.band[c.second].rect, c.slot) or { return }
	}
	s.found << Candidate{ ...c, target: actual + 0.0, rect: next }
}

// describe lists what rect lines up with where the snap left it, edges left to right and unique.
fn (s &Search) describe(axis Axis, rect Rect, mut lines []GuideLine, mut gaps []SpacingGuide) {
	if s.found.len == 0 { return }
	right := rect.x + rect.width
	first := if s.right && !s.left { right } else { rect.x }
	edges := if s.left && s.right && right != rect.x { [rect.x, right] } else { [first] }
	for edge in edges {
		for item in s.items {
			ends := [item.rect.x, item.rect.x + item.rect.width]
			if s.cfg.snap_edges && ends.any(math.abs(edge - it) <= tolerance) {
				lines << guide(axis, .edge, edge, rect, item)
			}
		}
	}
	mid := if s.left && s.right { rect.x + rect.width / 2 } else { first }
	for a in s.items {
		if s.cfg.snap_centers && math.abs(mid - (a.rect.x + a.rect.width / 2)) <= tolerance {
			lines << guide(axis, .center, mid, rect, a)
		}
	}
	marked := if s.cfg.snap_spacing { s.pairs(rect, 0) } else { []Candidate{} }
	for c in marked {
		a, b := s.band[c.first], s.band[c.second]
		r := s.row(rect, a.rect, b.rect, c.slot) or { continue }
		low, high := shared_band(s.rect, a.rect, b.rect) // As the other axis was.
		gaps << SpacingGuide{
			axis:      axis
			gap:       r[1].x - (r[0].x + r[0].width) + 0.0
			cross_pos: (low + high) / 2 + 0.0
			a_start:   r[0].x + r[0].width + 0.0
			a_end:     r[1].x + 0.0
			b_start:   r[1].x + r[1].width + 0.0
			b_end:     r[2].x + 0.0
			anchor_a:  a.id
			anchor_b:  b.id
		}
	}
	rem := math.abs(math.fmod(first, s.cfg.grid_step))
	if s.cfg.grid_step > 0 && (rem <= tolerance || s.cfg.grid_step - rem <= tolerance) {
		lines << guide(axis, .grid, first, rect, Anchor{ rect: rect })
	}
}

fn guide(axis Axis, kind GuideKind, position f64, rect Rect, anchor Anchor) GuideLine {
	return GuideLine{
		axis:      axis
		kind:      kind
		position:  position + 0.0
		start:     math.min(rect.y, anchor.rect.y) + 0.0
		end:       math.max(rect.y + rect.height, anchor.rect.y + anchor.rect.height) + 0.0
		anchor_id: anchor.id
	}
}

// pairs lists the places before, between and after every two anchors that are apart, if they are
// about reach or less from r. It only compares numbers, as few pairs are left for row to check.
fn (s &Search) pairs(r Rect, reach f64) []Candidate {
	starts := s.band.map(it.rect.x)
	ends := s.band.map(it.rect.x + it.rect.width)
	limit := reach + 3 * tolerance // Wider than what add and row accept, also after rounding.
	mut out := []Candidate{}
	for i, end in ends {
		for j, start in starts {
			gap := start - end
			if gap <= tolerance { continue } // Touching is no gap.
			for slot, target in [starts[i] - gap - r.width, end + (gap - r.width) / 2, ends[j] + gap]! {
				if math.abs(target - r.x) <= limit {
					out << Candidate{ kind: .spacing, first: i, second: j, slot: slot, target: target }
				}
			}
		}
	}
	return out
}

// row puts r at slot beside or between a and b, if that leaves two equal, empty gaps above 1e-5.
fn (s &Search) row(r Rect, a Rect, b Rect, slot int) ?[]Rect {
	first := if slot == 0 { r } else { a }
	middle := match slot {
		0 { a }
		1 { r }
		else { b }
	}
	last := if slot == 2 { r } else { b }
	g1 := middle.x - (first.x + first.width)
	g2 := last.x - (middle.x + middle.width)
	low, high := shared_band(s.rect, a, b)
	if high - low <= tolerance || !(g1 > tolerance && g2 > tolerance && math.abs(g1 - g2) <= tolerance)
		|| s.blocked(first, middle, a, b, low, high)
		|| s.blocked(middle, last, a, b, low, high) {
		return none
	}
	return [first, middle, last]
}

// blocked tells if an anchor is in the gap from p to q, in the band from low to high that
// a and b share with the rectangle. A panel around both a and b is behind the row, not in it.
fn (s &Search) blocked(p Rect, q Rect, a Rect, b Rect, low f64, high f64) bool {
	for i in 0 .. s.band.len {
		o := &s.band[i].rect
		if o.x < q.x - tolerance && o.x + o.width > p.x + p.width + tolerance
			&& math.min(high, o.y + o.height) - math.max(low, o.y) > tolerance
			&& !(holds(*o, a) && holds(*o, b)) {
			return true
		}
	}
	return false
}

// holds tells if inner lies within outer, both along and across the axis.
fn holds(outer Rect, inner Rect) bool {
	return inner.x >= outer.x - tolerance && inner.y >= outer.y - tolerance
		&& inner.x + inner.width <= outer.x + outer.width + tolerance
		&& inner.y + inner.height <= outer.y + outer.height + tolerance
}

// clean turns -0.0 into 0.0, so that it is never returned.
fn clean(r Rect) Rect {
	return Rect{ x: r.x + 0.0, y: r.y + 0.0, width: r.width + 0.0, height: r.height + 0.0 }
}

// overlap is how much of the other axis a and b share, at most 0 if they only touch.
fn overlap(a Rect, b Rect) f64 {
	return math.min(a.y + a.height, b.y + b.height) - math.max(a.y, b.y)
}

fn shared_band(a Rect, b Rect, c Rect) (f64, f64) {
	low := math.max(a.y, math.max(b.y, c.y))
	high := math.min(a.y + a.height, math.min(b.y + b.height, c.y + c.height))
	return low, high
}

fn swap(r Rect) Rect {
	return Rect{ x: r.y, y: r.x, width: r.height, height: r.width }
}

// within is false for NaN, as every comparison with NaN is.
fn within(value f64, low f64, high f64) bool {
	return value >= low && value <= high
}

// check_input returns the anchors sorted by id, so that their order cannot change the result.
fn check_input(rect Rect, anchors []Anchor, cfg SnapConfig) ![]Anchor {
	settings := [cfg.threshold, cfg.grid_step, cfg.min_width, cfg.min_height]
	if !valid_rect(rect) || settings.any(!within(it, 0, max_coord)) {
		return error('guides: the rectangle or a setting is out of range')
	}
	if anchors.len > max_items || anchors.any(!valid_id(it.id) || !valid_rect(it.rect)) {
		return error('guides: too many anchors, a bad anchor id or an anchor out of range')
	}
	items := anchors.sorted(a.id < b.id)
	for i in 1 .. items.len {
		if items[i].id == items[i - 1].id {
			return error('guides: two anchors have the same id')
		}
	}
	return items.map(Anchor{ id: it.id, rect: clean(it.rect) })
}

fn valid_rect(r Rect) bool {
	return within(r.x, -max_coord, max_coord) && within(r.y, -max_coord, max_coord)
		&& within(r.width, 0, max_coord) && within(r.height, 0, max_coord)
}

// valid_id accepts 1 to max_id_len bytes of UTF-8 (RFC 3629) without controls or White_Space.
fn valid_id(id string) bool {
	mut i := 0
	for i < id.len {
		width := utf8_char_len(id[i])
		if id.len > max_id_len || (id[i] >= 0x80 && id[i] < 0xc2) || id[i] > 0xf4
			|| width > id.len - i || id[i + 1..i + width].bytes().any((it & 0xc0) != 0x80) {
			return false
		}
		mut code := if width == 1 { u32(id[i]) } else { u32(id[i]) & (u32(0x7f) >> u32(width)) }
		for k in i + 1 .. i + width {
			code = (code << 6) | u32(id[k] & 0x3f)
		}
		if code < min_code[width] || code > 0x10ffff || (code >= 0xd800 && code <= 0xdfff)
			|| code <= 0x20 || (code >= 0x7f && code <= 0xa0) || (code >= 0x2000 && code <= 0x200a)
			|| code in [u32(0x1680), 0x2028, 0x2029, 0x202f, 0x205f, 0x3000] {
			return false
		}
		i += width
	}
	return id != ''
}
