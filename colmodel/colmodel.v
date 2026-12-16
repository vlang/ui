// Module colmodel lays out virtual table columns in whole units. It draws nothing.
module colmodel

pub const default_max_cols = 128 // Default Config.max_cols.
pub const max_cols_limit = 512 // Highest Config.max_cols.
pub const max_id_bytes = 128 // Bytes in a column id.
pub const max_col_width = 16_384 // Widest column, so the widest table still fits in 32 bits.
const max_viewport = max_cols_limit * max_col_width // No sum of column widths can pass it either.
const zone_rank = [1, 0, 2]! // Display rank of each Pin value: left, then none, then right.
const white_space = [u32(0x20), 0xa0, 0x1680, 0x2028, 0x2029, 0x202f, 0x205f, 0x3000]!
const bidi_singles = [u32(0x061c), 0x200e, 0x200f]!

// Pin is the zone of a column. The zero value scrolls, so a plain ColSpec is never pinned.
pub enum Pin {
	none
	left
	right
}

// ColSpec is a column to add.
pub struct ColSpec {
pub:
	id        string // Unique in the model.
	width     int    // min_width to max_width.
	min_width int = 1             // 1 to max_col_width.
	max_width int = max_col_width // min_width to max_col_width.
	pin       Pin
	visible   bool = true
	resizable bool = true // resize and fit_width change only resizable columns.
}

// Column is a copy of a column in the model.
pub struct Column {
pub:
	id        string
	width     int
	min_width int
	max_width int
	pin       Pin
	visible   bool
	resizable bool
}

// PlacedColumn is a visible column in a viewport.
pub struct PlacedColumn {
pub:
	id        string
	pin       Pin
	x         int // Left edge in the viewport.
	width     int
	content_x int // Left edge within its zone, before scrolling.
	index     int // Position among all visible columns in display order.
}

// ViewportLayout is where the visible columns go for one scroll offset and viewport width.
pub struct ViewportLayout {
pub:
	left_width           int
	center_width         int // Room for scrolling columns; 0 when pinned ones fill the viewport.
	right_width          int
	scroll_content_width int // Width of all visible scrolling columns.
	max_scroll_x         int
	scroll_x             int // The offset passed in, held to 0..max_scroll_x.
	visible              []PlacedColumn
}

// HitResult is the column under a point, if found.
pub struct HitResult {
pub:
	found bool
	id    string
	pin   Pin
	index int
}

// Config sets the limits of a model.
pub struct Config {
pub:
	max_cols int = default_max_cols // 1 to max_cols_limit.
}

// Model holds the columns in display order. Model{} and a Model decoded from JSON fail closed.
pub struct Model {
mut:
	initialized bool     @[skip]
	cfg         Config   @[skip]
	cols        []Column @[skip]
}

// new_model checks cfg and every spec and returns the columns grouped by zone in the order given.
pub fn new_model(cfg Config, specs []ColSpec) !Model {
	if cfg.max_cols < 1 || cfg.max_cols > max_cols_limit { return error('colmodel: bad max_cols') }
	mut m := Model{ initialized: true, cfg: cfg }
	for spec in specs {
		m.add_column(spec)!
	}
	return m
}

// add_column appends a column to the end of its zone.
pub fn (mut m Model) add_column(spec ColSpec) ! {
	m.ready()!
	check_id(spec.id)!
	check_pin(spec.pin)!
	if spec.min_width < 1 || spec.width < spec.min_width || spec.max_width < spec.width
		|| spec.max_width > max_col_width {
		return error('colmodel: need 1 <= min_width <= width <= max_width <= ${max_col_width}')
	}
	if spec.id in m.cols.map(it.id) { return error('colmodel: a column with that id exists') }
	if m.cols.len >= m.cfg.max_cols { return error('colmodel: too many columns') }
	col := Column{
		id:        spec.id
		width:     spec.width
		min_width: spec.min_width
		max_width: spec.max_width
		pin:       spec.pin
		visible:   spec.visible
		resizable: spec.resizable
	}
	mut next := m.cols.clone()
	next.insert(zone_end(next, spec.pin), col)
	m.cols = next
}

// remove_column deletes a column and returns true, or returns false when no column has the id.
pub fn (mut m Model) remove_column(id string) !bool {
	m.ready()!
	check_id(id)!
	if id !in m.cols.map(it.id) { return false }
	m.cols = m.cols.filter(it.id != id)
	return true
}

// resize sets and returns the width of a resizable column, held to min_width..max_width.
pub fn (mut m Model) resize(id string, width int) !int {
	i := m.existing(id)!
	if width < 1 { return error('colmodel: width must be at least 1') }
	col := m.cols[i]
	if !col.resizable { return error('colmodel: the column is not resizable') }
	w := clamp(width, col.min_width, col.max_width)
	mut next := m.cols.clone() // A new array, so an earlier copy of the model keeps its own.
	next[i] = Column{ ...col, width: w }
	m.cols = next
	return w
}

// set_visible shows or hides a column. A hidden column keeps its width, zone and place.
pub fn (mut m Model) set_visible(id string, visible bool) ! {
	i := m.existing(id)!
	mut next := m.cols.clone()
	next[i] = Column{ ...next[i], visible: visible }
	m.cols = next
}

// set_pin moves a column to the end of zone pin, or does nothing when it is already there.
pub fn (mut m Model) set_pin(id string, pin Pin) ! {
	check_pin(pin)!
	i := m.existing(id)!
	if m.cols[i].pin != pin { m.place(i, pin, m.cols.filter(it.pin == pin).len) }
}

// move_column moves a column to zone_index of zone to_pin, counted after taking the column out.
pub fn (mut m Model) move_column(id string, to_pin Pin, zone_index int) ! {
	check_pin(to_pin)!
	i := m.existing(id)!
	n := m.cols.filter(it.pin == to_pin).len - if m.cols[i].pin == to_pin { 1 } else { 0 }
	if zone_index < 0 || zone_index > n { return error('colmodel: zone_index is out of range') }
	m.place(i, to_pin, zone_index)
}

// fit_width fits the visible resizable columns to viewport_width and returns the visible total.
// As in CSS flexbox, a round holds the under-minimum or the over-maximum columns, or all if even.
pub fn (mut m Model) fit_width(viewport_width int) !int {
	m.ready()!
	check_viewport(viewport_width, 1)!
	mut next := m.cols.clone()
	mut open := []int{len: next.len, init: index}.filter(next[it].visible && next[it].resizable)
	mut remaining := viewport_width - visible_width(next.filter(!it.resizable), true, .none)
	for open.len > 0 {
		left := if remaining > 0 { remaining } else { 0 }
		share, extra := left / open.len, left % open.len
		mut excess := 0
		for k, i in open {
			want := share + if k < extra { 1 } else { 0 }
			excess += clamp(want, next[i].min_width, next[i].max_width) - want
		}
		mut still := []int{}
		for k, i in open {
			want := share + if k < extra { 1 } else { 0 }
			w := clamp(want, next[i].min_width, next[i].max_width)
			hold := excess == 0 || (excess > 0 && w > want) || (excess < 0 && w < want)
			if hold { next[i] = Column{ ...next[i], width: w } }
			if hold { remaining -= w } else { still << i }
		}
		open = still.clone()
	}
	m.cols = next
	return visible_width(next, true, .none)
}

// layout places visible columns; the right zone ends at viewport_width but never overlaps the left.
pub fn (m &Model) layout(scroll_x int, viewport_width int) !ViewportLayout {
	m.ready()!
	check_viewport(viewport_width, 0)!
	left_w := visible_width(m.cols, false, .left)
	content_w := visible_width(m.cols, false, .none)
	right_w := visible_width(m.cols, false, .right)
	right_origin := clamp(viewport_width - right_w, left_w, viewport_width)
	center_w := right_origin - left_w
	max_scroll := if content_w > center_w { content_w - center_w } else { 0 }
	sx := clamp(scroll_x, 0, max_scroll)
	mut shown := []PlacedColumn{}
	origin := [left_w - sx, 0, right_origin]! // Viewport x of each zone's start, indexed by Pin.
	mut at := [0, 0, 0]! // The next left edge within each zone.
	mut index := 0
	for col in m.cols {
		if !col.visible { continue }
		start := at[int(col.pin)]
		at[int(col.pin)] += col.width
		if col.pin != .none || (center_w > 0 && start + col.width > sx && start < sx + center_w) {
			shown << PlacedColumn{
				id:        col.id
				pin:       col.pin
				x:         origin[int(col.pin)] + start
				width:     col.width
				content_x: start
				index:     index
			}
		}
		index++
	}
	return ViewportLayout{
		left_width:           left_w
		center_width:         center_w
		right_width:          right_w
		scroll_content_width: content_w
		max_scroll_x:         max_scroll
		scroll_x:             sx
		visible:              shown
	}
}

// column_at_x returns the column at viewport x; a pinned column wins over one scrolled under it.
pub fn (m &Model) column_at_x(x int, scroll_x int, viewport_width int) !HitResult {
	l := m.layout(scroll_x, viewport_width)!
	if x < 0 || x >= viewport_width { return HitResult{} }
	for p in l.visible {
		in_zone := p.pin != .none || (x >= l.left_width && x < l.left_width + l.center_width)
		if in_zone && x >= p.x && x < p.x + p.width {
			return HitResult{ found: true, id: p.id, pin: p.pin, index: p.index }
		}
	}
	return HitResult{}
}

// is_initialized reports whether the model came from new_model.
pub fn (m &Model) is_initialized() bool {
	return m.initialized
}

// len returns the number of columns, hidden ones included.
pub fn (m &Model) len() int {
	return m.cols.len
}

// columns returns a copy of every column in display order, hidden ones included.
pub fn (m &Model) columns() []Column {
	return m.cols.clone()
}

// find returns a copy of the column with id, or none.
pub fn (m &Model) find(id string) ?Column {
	i := m.cols.map(it.id).index(id)
	if i < 0 { return none }
	return m.cols[i]
}

fn (m &Model) ready() ! {
	if !m.initialized { return error('colmodel: Model must be created with new_model') }
}

fn (m &Model) existing(id string) !int {
	m.ready()!
	check_id(id)!
	i := m.cols.map(it.id).index(id)
	if i < 0 { return error('colmodel: no column has that id') }
	return i
}

fn (mut m Model) place(i int, pin Pin, zone_index int) {
	col := Column{ ...m.cols[i], pin: pin }
	mut next := m.cols.clone()
	next.delete(i)
	next.insert(zone_end(next, pin) - next.filter(it.pin == pin).len + zone_index, col)
	m.cols = next
}

fn zone_end(cols []Column, pin Pin) int {
	r := zone_rank[int(pin)]
	return cols.filter(zone_rank[int(it.pin)] <= r).len
}

fn visible_width(cols []Column, all bool, pin Pin) int {
	mut total := 0
	for col in cols {
		if col.visible && (all || col.pin == pin) { total += col.width }
	}
	return total
}

// clamp checks lo first, so v < lo returns lo even when lo > hi; layout relies on this when left_w > viewport_width.
fn clamp(v int, lo int, hi int) int {
	if v < lo { return lo }
	return if v > hi { hi } else { v }
}

fn check_viewport(w int, lo int) ! {
	if w < lo || w > max_viewport { return error('colmodel: viewport_width is out of range') }
}

// check_pin refuses values cast from numbers that name no zone.
fn check_pin(p Pin) ! {
	if p !in [Pin.none, .left, .right]! { return error('colmodel: unknown pin') }
}

// check_id refuses controls, 25 White_Space and 12 bidi characters; errors never echo the id.
fn check_id(id string) ! {
	if id == '' || id.len > max_id_bytes { return error('colmodel: id length is out of range') }
	mut i := 0
	for i < id.len {
		code, width := decode_at(id, i)
		if width == 0 { return error('colmodel: id must be valid UTF-8') }
		bad := code < 0x20 || (code >= 0x7f && code <= 0x9f) || code in white_space
			|| (code >= 0x2000 && code <= 0x200a) || code in bidi_singles
			|| (code >= 0x202a && code <= 0x202e) || (code >= 0x2066 && code <= 0x2069)
		if bad { return error('colmodel: id has a control, space or bidi character') }
		i += width
	}
}

// decode_at returns (code, width), width 0 if malformed; width > len - i cannot overflow.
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
