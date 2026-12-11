// Module focus provides 2D spatial directional focus navigation, HTML-style
// tab-order traversal, and copy-on-write roving focus memory per container group.
// Functions that read an item list borrow it as &[]Item so programs built with
// -ownership can pass one list to every call instead of moving it into the first.
module focus

import math

pub const max_memory_groups = 1024

const coord_scale = 0.125

// Direction is one cardinal axis for 2D spatial focus movement.
pub enum Direction {
	up
	down
	left
	right
}

// Rect is an axis-aligned rectangle in logical UI coordinates (y increases downward).
pub struct Rect {
pub:
	x      f64
	y      f64
	width  f64
	height f64
}

// Item describes one focus candidate in a scene.
// Negative tab_index removes the item from Tab traversal while keeping it eligible for
// directional navigation when enabled, visible, and focusable are true.
pub struct Item {
pub:
	id        string
	group     string
	bounds    Rect
	enabled   bool = true
	visible   bool = true
	focusable bool = true
	tab_index int
}

// NavOptions configures spatial navigation behavior.
pub struct NavOptions {
pub:
	wrap       bool
	group_only bool
}

// FocusMemory remembers the most recently focused item id for each container group.
// The zero value is a valid empty FocusMemory.
pub struct FocusMemory {
mut:
	last map[string]string
}

// navigate finds the best focusable target strictly ahead of current_id in dir.
// Candidates overlapping on the cross axis outrank non-overlapping ones and rank by
// shortest primary edge gap (breaking ties by cross-axis center distance, primary center
// distance, and id). Returns none if current_id is invalid or no target exists in dir.
pub fn navigate(items &[]Item, current_id string, dir Direction, opts NavOptions) ?string {
	valid := valid_items(items)
	mut cur := Item{}
	mut found_cur := false
	for item in valid {
		if item.id == current_id {
			cur = item
			found_cur = true
			break
		}
	}
	if !found_cur {
		return none
	}
	mut has_best := false
	mut best := CandidateRank{}
	for cand in valid {
		if cand.id == cur.id || (opts.group_only && cand.group != cur.group) {
			continue
		}
		rank := score_candidate(cur.bounds, cand.bounds, cand.id, dir) or { continue }
		if !has_best || better_candidate(rank, best) {
			has_best = true
			best = rank
		}
	}
	if has_best {
		return best.id
	}
	if !opts.wrap {
		return none
	}
	return wrap_target(valid, cur, dir, opts.group_only)
}

// tab_order returns focusable item ids with tab_index >= 0 in deterministic HTML Tab order:
// positive tab_index ascending first, then tab_index == 0, preserving document order on ties.
pub fn tab_order(items &[]Item) []string {
	valid := valid_items(items)
	mut indexed := []IndexedItem{cap: valid.len}
	for i, item in valid {
		if item.tab_index < 0 {
			continue
		}
		indexed << IndexedItem{
			id:        item.id
			tab_index: item.tab_index
			order:     i
		}
	}
	indexed.sort_with_compare(fn (a &IndexedItem, b &IndexedItem) int {
		a_pos := a.tab_index > 0
		b_pos := b.tab_index > 0
		if a_pos != b_pos {
			return if a_pos { -1 } else { 1 }
		}
		if a.tab_index != b.tab_index {
			return if a.tab_index < b.tab_index { -1 } else { 1 }
		}
		return if a.order < b.order {
			-1
		} else if a.order > b.order {
			1
		} else {
			0
		}
	})
	return indexed.map(it.id)
}

// next_tab returns the next (or previous when backwards is true) item id in Tab order.
// When current_id is empty or absent, it returns the first id (or last when backwards).
pub fn next_tab(items &[]Item, current_id string, backwards bool, wrap bool) ?string {
	order := tab_order(items)
	if order.len == 0 {
		return none
	}
	mut idx := -1
	for i, id in order {
		if id == current_id {
			idx = i
			break
		}
	}
	if idx < 0 {
		return if backwards { order[order.len - 1] } else { order[0] }
	}
	if backwards {
		if idx > 0 {
			return order[idx - 1]
		}
		return if wrap && order.len > 1 { order[order.len - 1] } else { none }
	}
	if idx + 1 < order.len {
		return order[idx + 1]
	}
	return if wrap && order.len > 1 { order[0] } else { none }
}

// new_memory returns an empty FocusMemory.
pub fn new_memory() FocusMemory {
	return FocusMemory{}
}

// remember records id as the active focus target for group using copy-on-write storage.
pub fn (mut m FocusMemory) remember(group string, id string) ! {
	if group == '' || id == '' {
		return error('focus: group and id must be non-empty')
	}
	if group !in m.last && m.last.len >= max_memory_groups {
		return error('focus: memory exceeds ${max_memory_groups} groups')
	}
	mut next := m.last.clone()
	next[group] = id
	m.last = next
}

// forget removes any remembered focus target for group and reports whether one existed.
pub fn (mut m FocusMemory) forget(group string) bool {
	if group !in m.last {
		return false
	}
	mut next := m.last.clone()
	next.delete(group)
	m.last = next
	return true
}

// recall returns the remembered id for group if it is still a valid focusable item in group;
// otherwise it falls back to tab_order(group)[0], or the first valid item in group if every
// valid item in group has tab_index < 0.
pub fn (m &FocusMemory) recall(group string, items &[]Item) ?string {
	if group == '' {
		return none
	}
	valid := valid_items(items).filter(it.group == group)
	if valid.len == 0 {
		return none
	}
	if remembered := m.last[group] {
		for item in valid {
			if item.id == remembered {
				return remembered
			}
		}
	}
	order := tab_order(valid)
	if order.len > 0 {
		return order[0]
	}
	return valid[0].id
}

struct IndexedItem {
	id        string
	tab_index int
	order     int
}

struct CandidateRank {
	id      string
	overlap bool
	score   f64
	pgap    f64
	ogap    f64
	ocenter f64
	pcenter f64
}

fn rect_valid(r Rect) bool {
	return math.is_finite(r.x) && math.is_finite(r.y) && math.is_finite(r.width)
		&& math.is_finite(r.height) && r.width > 0.0 && r.height > 0.0
		&& math.is_finite(r.x + r.width) && math.is_finite(r.y + r.height)
}

fn valid_items(items []Item) []Item {
	mut seen := map[string]bool{}
	mut out := []Item{cap: items.len}
	for item in items {
		if item.id == '' || item.id in seen || !item.enabled || !item.visible || !item.focusable
			|| !rect_valid(item.bounds) {
			continue
		}
		seen[item.id] = true
		out << item
	}
	return out
}

// project_axis maps r into (primary_min, primary_max, ortho_min, ortho_max) so motion
// in dir always points toward increasing primary coordinate (exact IEEE-754 sign flip).
fn project_axis(r Rect, dir Direction) (f64, f64, f64, f64) {
	return match dir {
		.right { r.x, r.x + r.width, r.y, r.y + r.height }
		.left { -(r.x + r.width), -r.x, r.y, r.y + r.height }
		.down { r.y, r.y + r.height, r.x, r.x + r.width }
		.up { -(r.y + r.height), -r.y, r.x, r.x + r.width }
	}
}

fn scaled_diff(a f64, b f64) f64 {
	return a * coord_scale - b * coord_scale
}

fn scaled_mid(a f64, b f64) f64 {
	return a * (coord_scale * 0.5) + b * (coord_scale * 0.5)
}

fn interval_gap_raw(a0 f64, a1 f64, b0 f64, b1 f64) f64 {
	return if a1 < b0 {
		b0 - a1
	} else if b1 < a0 {
		a0 - b1
	} else {
		0.0
	}
}

fn interval_gap_scaled(a0 f64, a1 f64, b0 f64, b1 f64) f64 {
	return if a1 < b0 {
		scaled_diff(b0, a1)
	} else if b1 < a0 {
		scaled_diff(a0, b1)
	} else {
		0.0
	}
}

// is_strictly_ahead tests raw unscaled edges so touching large or subnormal rects never alias.
fn is_strictly_ahead(cur Rect, cand Rect, dir Direction) bool {
	ap0, ap1, ao0, ao1 := project_axis(cur, dir)
	bp0, bp1, bo0, bo1 := project_axis(cand, dir)
	return bp0 > ap0 && bp1 > ap1 && (bp0 >= ap1 || (ao0 < bo1 && bo0 < ao1))
}

fn score_candidate(cur Rect, cand Rect, id string, dir Direction) ?CandidateRank {
	if !is_strictly_ahead(cur, cand, dir) {
		return none
	}
	ap0, ap1, ao0, ao1 := project_axis(cur, dir)
	bp0, bp1, bo0, bo1 := project_axis(cand, dir)
	overlap := ao0 < bo1 && bo0 < ao1
	spgap := math.max(0.0, scaled_diff(bp0, ap1))
	sogap := interval_gap_scaled(ao0, ao1, bo0, bo1)
	spcenter := math.abs(scaled_mid(bp0, bp1) - scaled_mid(ap0, ap1))
	socenter := math.abs(scaled_mid(bo0, bo1) - scaled_mid(ao0, ao1))
	// Overlapping targets rank by exact raw leading edge (no subnormal underflow or overflow).
	// Non-overlapping targets rank by the 0.125-scaled score alone: every term and the sum stay
	// <= 0.92 * max_f64, while a raw center distance can overflow before its 0.25 weight applies.
	score := if overlap {
		math.max(bp0, ap1)
	} else {
		math.hypot(spgap, sogap) + 2.0 * sogap + 0.25 * socenter
	}
	return CandidateRank{ id: id, overlap: overlap, score: score, pgap: spgap, ogap: sogap, ocenter: socenter, pcenter: spcenter }
}

fn better_candidate(a CandidateRank, b CandidateRank) bool {
	if a.overlap != b.overlap { return a.overlap }
	if a.score != b.score { return a.score < b.score }
	if a.pgap != b.pgap { return a.pgap < b.pgap }
	if a.ogap != b.ogap { return a.ogap < b.ogap }
	if a.ocenter != b.ocenter { return a.ocenter < b.ocenter }
	if a.pcenter != b.pcenter { return a.pcenter < b.pcenter }
	return a.id < b.id
}

fn wrap_target(valid []Item, cur Item, dir Direction, group_only bool) ?string {
	opp := match dir {
		.right { Direction.left }
		.left { Direction.right }
		.down { Direction.up }
		.up { Direction.down }
	}
	_, _, ao0, ao1 := project_axis(cur.bounds, dir)
	mut has_best := false
	mut best := CandidateRank{}
	for cand in valid {
		if cand.id == cur.id || (group_only && cand.group != cur.group)
			|| !is_strictly_ahead(cur.bounds, cand.bounds, opp) {
			continue
		}
		bp0, _, bo0, bo1 := project_axis(cand.bounds, dir)
		rank := CandidateRank{
			id:      cand.id
			overlap: ao0 < bo1 && bo0 < ao1
			score:   interval_gap_raw(ao0, ao1, bo0, bo1)
			pgap:    interval_gap_scaled(ao0, ao1, bo0, bo1)
			ogap:    bp0
			ocenter: math.abs(scaled_mid(bo0, bo1) - scaled_mid(ao0, ao1))
		}
		if !has_best || better_candidate(rank, best) {
			has_best = true
			best = rank
		}
	}
	return if has_best { best.id } else { none }
}
