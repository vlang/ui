// Module daygrid lays out the timed events of a day or week view in columns, maps them to pixels,
// snaps drags to a time grid and finds free time, in whole minutes. It draws nothing.
module daygrid

pub const default_horizon_min = 1440 // One day.
pub const max_horizon_min = 10080 // Seven days.
pub const default_max_events = 256
pub const max_events_limit = 1024
pub const max_id_bytes = 128
// Every pixel input stays within this bound, so each product fits in i64 and each result in int.
pub const max_pixel_coord = 1048576

// Options sets the length of the grid in minutes and how many events it holds.
@[params]
pub struct Options {
pub:
	horizon_min int = default_horizon_min // 1 to max_horizon_min.
	max_events  int = default_max_events  // 1 to max_events_limit.
}

// Event occupies the half-open minutes [start_min, end_min).
pub struct Event {
pub:
	id        string
	start_min int
	end_min   int
}

// Slot is a half-open range of minutes.
pub struct Slot {
pub:
	start_min int
	end_min   int
}

// ColumnLayout places one event in the columns of its overlap cluster.
pub struct ColumnLayout {
pub:
	id         string
	start_min  int
	end_min    int
	cluster    int // Counts from 0 in time order; events of different clusters never overlap.
	col        int // 0 to total_cols - 1.
	col_span   int // Columns the event covers, from col rightward.
	total_cols int // Columns of the cluster: the most events that overlap at one minute.
}

// Viewport maps the minutes [view_start, view_end) onto a box of pixels.
pub struct Viewport {
pub:
	x          int // -max_pixel_coord to max_pixel_coord, like y.
	y          int
	width      int // 1 to max_pixel_coord, like height.
	height     int
	view_start int
	view_end   int
	col_gap    int // 0 to max_pixel_coord pixels between columns.
	min_height int = 1 // 1 to height pixels for the shortest box.
}

// PlacedEvent is the pixel box of an event that is visible in a viewport, with its layout.
pub struct PlacedEvent {
	ColumnLayout
pub:
	x              int
	y              int
	width          int
	height         int
	clipped_top    bool // The event starts before view_start.
	clipped_bottom bool // The event ends after view_end.
}

// HitResult is what event_at found; event is the zero value when found is false.
pub struct HitResult {
pub:
	found bool
	event PlacedEvent
}

// Grid holds the events of one view. Only new makes a usable grid, and copies change independently.
pub struct Grid {
mut:
	initialized bool    @[skip] // Only new sets it; JSON decoding skips every field.
	horizon     int     @[skip]
	limit       int     @[skip]
	items       []Event @[skip] // In layout order.
}

// new returns an empty grid.
pub fn new(opts Options) !Grid {
	need(in_range(opts.horizon_min, 1, max_horizon_min), 'horizon_min is out of range')!
	need(in_range(opts.max_events, 1, max_events_limit), 'max_events is out of range')!
	return Grid{ initialized: true, horizon: opts.horizon_min, limit: opts.max_events }
}

// add inserts an event with a new id.
pub fn (mut g Grid) add(ev Event) ! {
	g.ready()!
	check_id(ev.id)!
	need(span_ok(ev.start_min, ev.end_min, g.horizon), 'time range is out of range')!
	need(g.find(ev.id) < 0, 'an event with that id already exists')!
	need(g.items.len < g.limit, 'grid is full')!
	g.items = inserted(g.items, ev)
}

// update gives an existing event new times.
pub fn (mut g Grid) update(id string, start_min int, end_min int) ! {
	g.ready()!
	check_id(id)!
	need(span_ok(start_min, end_min, g.horizon), 'time range is out of range')!
	need(g.find(id) >= 0, 'no event has that id')!
	g.items = inserted(g.items.filter(it.id != id), Event{ id: id, start_min: start_min, end_min: end_min })
}

// remove deletes an event and returns whether it was there.
pub fn (mut g Grid) remove(id string) !bool {
	g.ready()!
	check_id(id)!
	if g.find(id) < 0 { return false }
	g.items = g.items.filter(it.id != id)
	return true
}

// clear deletes every event and returns how many there were.
pub fn (mut g Grid) clear() !int {
	g.ready()!
	n := g.items.len
	g.items = []Event{}
	return n
}

// event returns the event with that id.
pub fn (g &Grid) event(id string) ?Event {
	k := g.find(id)
	if k < 0 { return none }
	return g.items[k]
}

// events returns a copy of the events in layout order: by start, then longest first, then id.
pub fn (g &Grid) events() []Event { return g.items.clone() }

// len returns the number of events.
pub fn (g &Grid) len() int { return g.items.len }

// layout gives each event, in order, the leftmost free column of its overlap cluster, which uses
// the fewest columns; expand_spans widens it rightward over columns with nothing overlapping it.
pub fn (g &Grid) layout(expand_spans bool) []ColumnLayout {
	mut out := []ColumnLayout{cap: g.items.len}
	mut first := 0
	for first < g.items.len {
		mut last := first + 1
		mut reach := g.items[first].end_min
		for last < g.items.len && g.items[last].start_min < reach {
			if g.items[last].end_min > reach { reach = g.items[last].end_min }
			last++
		}
		cluster := if out.len == 0 { 0 } else { out.last().cluster + 1 }
		mut ends := []int{} // The end of the last event in each column.
		mut group := []ColumnLayout{}
		for e in g.items[first..last] {
			mut c := 0
			for c < ends.len && ends[c] > e.start_min { c++ }
			if c == ends.len { ends << e.end_min } else { ends[c] = e.end_min }
			group << ColumnLayout{ id: e.id, start_min: e.start_min, end_min: e.end_min, cluster: cluster, col: c }
		}
		for l in group {
			mut stop := if expand_spans { ends.len } else { l.col + 1 }
			for o in group {
				if o.col > l.col && o.col < stop && o.start_min < l.end_min && l.start_min < o.end_min {
					stop = o.col // The nearest column to the right with an event that overlaps l.
				}
			}
			out << ColumnLayout{ ...l, col_span: stop - l.col, total_cols: ends.len }
		}
		first = last
	}
	return out
}

// place returns, in layout order, the boxes of the events that overlap [view_start, view_end);
// see the README for the integer rounding, min_height and the narrow-width rules.
pub fn (g &Grid) place(vp Viewport, expand_spans bool) ![]PlacedEvent {
	g.ready()!
	g.check_viewport(vp)!
	mut out := []PlacedEvent{}
	for l in g.layout(expand_spans) {
		if l.end_min > vp.view_start && l.start_min < vp.view_end { out << project(l, vp) }
	}
	return out
}

// event_at returns the last box in place order that contains the pixel.
pub fn (g &Grid) event_at(px_x int, px_y int, vp Viewport, expand_spans bool) !HitResult {
	for b in g.place(vp, expand_spans)!.reverse() {
		if px_x >= b.x && px_x < b.x + b.width && px_y >= b.y && px_y < b.y + b.height {
			return HitResult{ found: true, event: b }
		}
	}
	return HitResult{}
}

// conflicts returns the events that overlap [start_min, end_min), except a non-empty exclude_id.
pub fn (g &Grid) conflicts(start_min int, end_min int, exclude_id string) ![]Event {
	g.ready()!
	need(span_ok(start_min, end_min, g.horizon), 'time range is out of range')!
	if exclude_id != '' { check_id(exclude_id)! }
	return g.items.filter(it.start_min < end_min && start_min < it.end_min && it.id != exclude_id)
}

// free_slots returns, in order, the maximal ranges inside [range_start, range_end) that no event
// covers and that last at least min_duration minutes. Touching events leave no gap.
pub fn (g &Grid) free_slots(range_start int, range_end int, min_duration int) ![]Slot {
	g.ready()!
	need(span_ok(range_start, range_end, g.horizon), 'time range is out of range')!
	need(in_range(min_duration, 1, range_end - range_start), 'min_duration is out of range')!
	mut out := []Slot{}
	mut at := range_start
	for e in g.items {
		if e.start_min >= range_end { break }
		if e.end_min <= at { continue }
		if e.start_min - at >= min_duration { out << Slot{ start_min: at, end_min: e.start_min } }
		at = e.end_min
	}
	if range_end - at >= min_duration { out << Slot{ start_min: at, end_min: range_end } }
	return out
}

// snap_move moves start_min by delta_min, rounds it to the nearest multiple of slot_min, halves
// up, and clamps it into [0, horizon_min - duration], so an event stops at either end.
pub fn snap_move(start_min int, duration int, delta_min int, slot_min int, horizon_min int) !Slot {
	check_snap(slot_min, horizon_min)!
	need(in_range(duration, 1, horizon_min), 'duration is out of range')!
	need(in_range(start_min, 0, horizon_min - duration), 'start_min is out of range')!
	start := snap_to(start_min, delta_min, slot_min, 0, horizon_min - duration)
	return Slot{ start_min: start, end_min: start + duration }
}

// snap_resize moves end_min like snap_move, clamped to [start_min + min_duration, horizon_min].
pub fn snap_resize(start_min int, end_min int, delta_min int, slot_min int, min_duration int, horizon_min int) !Slot {
	check_snap(slot_min, horizon_min)!
	need(span_ok(start_min, end_min, horizon_min), 'time range is out of range')!
	need(in_range(min_duration, 1, horizon_min - start_min), 'min_duration is out of range')!
	end := snap_to(end_min, delta_min, slot_min, start_min + min_duration, horizon_min)
	return Slot{ start_min: start_min, end_min: end }
}

fn need(ok bool, msg string) ! { if !ok { return error('daygrid: ${msg}') } }

fn in_range(v int, lo int, hi int) bool { return v >= lo && v <= hi }

fn span_ok(start_min int, end_min int, horizon int) bool {
	return start_min >= 0 && start_min < end_min && end_min <= horizon
}

fn (g &Grid) ready() ! { need(g.initialized, 'Grid must be created with new')! }

fn (g &Grid) find(id string) int { return g.items.map(it.id).index(id) }

fn (g &Grid) check_viewport(vp Viewport) ! {
	m := max_pixel_coord
	need(in_range(vp.x, -m, m) && in_range(vp.y, -m, m) && in_range(vp.width, 1, m)
		&& in_range(vp.height, 1, m) && in_range(vp.col_gap, 0, m)
		&& in_range(vp.min_height, 1, vp.height), 'viewport pixels are out of range')!
	need(span_ok(vp.view_start, vp.view_end, g.horizon), 'viewport time range is out of range')!
}

fn inserted(items []Event, ev Event) []Event {
	mut k := 0
	for k < items.len && before(items[k], ev) { k++ }
	mut out := items.clone()
	out.insert(k, ev)
	return out
}

// before orders by start, then the longer event first, then id; ids are unique, so it is total.
fn before(a Event, b Event) bool {
	if a.start_min != b.start_min { return a.start_min < b.start_min }
	if a.end_min != b.end_min { return a.end_min > b.end_min }
	return a.id < b.id
}

fn project(l ColumnLayout, vp Viewport) PlacedEvent {
	view_len := i64(vp.view_end - vp.view_start)
	vis_start := if l.start_min > vp.view_start { l.start_min } else { vp.view_start }
	vis_end := if l.end_min < vp.view_end { l.end_min } else { vp.view_end }
	mut top := vp.y + int(i64(vis_start - vp.view_start) * i64(vp.height) / view_len)
	bottom := vp.y + int(i64(vis_end - vp.view_start) * i64(vp.height) / view_len)
	h := if bottom - top < vp.min_height { vp.min_height } else { bottom - top }
	if top + h > vp.y + vp.height { top = vp.y + vp.height - h }
	n := l.total_cols
	// A gap that would leave no room for the columns is dropped instead of making widths negative.
	gap := if i64(vp.col_gap) * i64(n - 1) < i64(vp.width) { vp.col_gap } else { 0 }
	usable := i64(vp.width - gap * (n - 1))
	right_col := l.col + l.col_span - 1
	left := vp.x + int(i64(l.col) * usable / i64(n)) + l.col * gap
	right := vp.x + int(i64(right_col + 1) * usable / i64(n)) + right_col * gap
	return PlacedEvent{
		ColumnLayout:   l
		x:              left
		y:              top
		width:          right - left
		height:         h
		clipped_top:    l.start_min < vp.view_start
		clipped_bottom: l.end_min > vp.view_end
	}
}

fn check_snap(slot_min int, horizon_min int) ! {
	need(in_range(horizon_min, 1, max_horizon_min), 'horizon_min is out of range')!
	need(in_range(slot_min, 1, horizon_min), 'slot_min is out of range')!
}

// snap_to rounds from + delta to the nearest multiple of step, the upper one on a tie, then clamps.
// A delta past two horizons ends at lo or hi anyway, so limiting it first only prevents overflow.
// Division truncates toward zero. Rounding down differs only below 0, where lo >= 0 clamps.
fn snap_to(from int, delta int, step int, lo int, hi int) int {
	far := 2 * max_horizon_min
	moved := int_max(-far, int_min(delta, far))
	near := (2 * (from + moved) + step) / (2 * step) * step
	return int_max(lo, int_min(near, hi))
}

// check_id refuses malformed UTF-8, controls, bidi controls and white space, without echoing.
fn check_id(id string) ! {
	need(in_range(id.len, 1, max_id_bytes), 'id length is out of range')!
	mut i := 0
	for i < id.len {
		c, width := decode_at(id, i)
		need(width > 0, 'id must be valid UTF-8')!
		need(c >= 0x20 && !(c >= 0x7f && c <= 0x9f), 'id must not contain control characters')!
		need(c !in [u32(0x061c), 0x200e, 0x200f]! && !(c >= 0x202a && c <= 0x202e)
			&& !(c >= 0x2066 && c <= 0x2069), 'id must not contain bidi controls')!
		need(c !in [u32(0x20), 0xa0, 0x1680, 0x2028, 0x2029, 0x202f, 0x205f, 0x3000]!
			&& !(c >= 0x2000 && c <= 0x200a), 'id must not contain white space')!
		i += width
	}
}

// decode_at returns the code point at byte i and its width, or width 0 when malformed.
fn decode_at(text string, i int) (u32, int) {
	lead := u32(text[i])
	if lead < 0x80 { return lead, 1 }
	width := utf8_char_len(text[i])
	if lead < 0xc2 || lead > 0xf4 || width > text.len - i { return 0, 0 }
	mut code := lead & (u32(0x7f) >> u32(width))
	for k in i + 1 .. i + width {
		if (text[k] & 0xc0) != 0x80 { return 0, 0 }
		code = (code << 6) | u32(text[k] & 0x3f)
	}
	if (width == 3 && code < 0x800) || (width == 4 && code < 0x10000) { return 0, 0 }
	if code > 0x10ffff || (code >= 0xd800 && code <= 0xdfff) { return 0, 0 }
	return code, width
}
