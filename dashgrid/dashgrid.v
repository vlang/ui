module dashgrid

// Integer dashboard grid placer. Mutators edit a private copy and assign a fresh,
// exact-capacity array to g.data only on success: a refusal changes nothing and a
// struct copy sharing the old storage stays isolated. All Grid fields are @[skip], so
// the zero value and decoded JSON stay uninitialized and refuse everything.

pub const max_cols_limit = 64
pub const default_cols = 12
pub const max_rows_limit = 1024
pub const default_max_rows = 256
pub const max_items_limit = 256
pub const default_max_items = 128
pub const max_id_bytes = 64
pub const max_px_coord = 1_000_000

const tail_by_nibble = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 2, 3]!
const lead_masks = [0x7f, 0x1f, 0x0f, 0x07]!
const min_cp = [0, 0x80, 0x800, 0x10000]!
const err_id = 'dashgrid: invalid id'
const err_init = 'dashgrid: grid not initialized'

pub struct Options {
pub:
	cols      int = default_cols
	max_rows  int = default_max_rows
	max_items int = default_max_items
}

pub struct ItemSpec {
pub:
	id       string
	col      int
	row      int
	col_span int
	row_span int
	locked   bool
}

pub struct Item {
pub:
	id       string
	col      int
	row      int
	col_span int
	row_span int
	locked   bool
}

pub struct Rect {
pub:
	x      int
	y      int
	width  int
	height int
}

pub struct LayoutItem {
pub:
	id       string
	rect     Rect
	col      int
	row      int
	col_span int
	row_span int
	locked   bool
}

pub struct Metrics {
pub:
	origin_x    int
	origin_y    int
	total_width int
	row_height  int
	gap_x       int
	gap_y       int
}

pub struct CellPos {
pub:
	col       int
	row       int
	in_bounds bool
}

pub struct Grid {
mut:
	initialized bool   @[skip]
	cols        int    @[skip]
	max_rows    int    @[skip]
	max_items   int    @[skip]
	data        []Item @[skip] // sorted by (row, col, id) after every store
}

// new validates the options and returns a ready, empty grid.
pub fn new(opts Options) !Grid {
	reject(outside(opts.cols, 1, max_cols_limit), 'dashgrid: cols out of range')!
	reject(outside(opts.max_rows, 1, max_rows_limit), 'dashgrid: max_rows out of range')!
	reject(outside(opts.max_items, 1, max_items_limit), 'dashgrid: max_items out of range')!
	return Grid{ initialized: true, cols: opts.cols, max_rows: opts.max_rows, max_items: opts.max_items }
}

// reject evaluates its arguments eagerly, so callers keep each one overflow free.
fn reject(failed bool, msg string) ! {
	if failed {
		return error(msg)
	}
}

fn outside(v int, lo int, hi int) bool {
	return v < lo || v > hi
}

// in_span uses unsigned offsets after p >= start, so no int width can overflow.
fn in_span(p int, start int, size int) bool {
	return size > 0 && p >= start && u64(i64(p)) - u64(i64(start)) < u64(size)
}

// banned: C0, DEL, C1, 25 White_Space, 12 bidirectional controls, bad code points.
fn banned(cp int) bool {
	return cp <= 0x20 || !outside(cp, 0x7f, 0xa0) || cp == 0x1680 || cp == 0x061c
		|| !outside(cp, 0x2000, 0x200a) || cp == 0x200e || cp == 0x200f
		|| !outside(cp, 0x2028, 0x202f) || cp == 0x205f || !outside(cp, 0x2066, 0x2069)
		|| cp == 0x3000 || !outside(cp, 0xd800, 0xdfff) || cp > 0x10ffff
}

// check_id decodes UTF-8 by hand (no dependencies) and refuses overlong or truncated input.
fn (g Grid) check_id(id string) ! {
	reject(!g.initialized, err_init)!
	n := id.len
	reject(n == 0 || n > max_id_bytes, err_id)!
	mut i := 0
	for i < n {
		lead := int(id[i])
		tail := tail_by_nibble[lead >> 4]
		reject((lead > 0x7f && lead < 0xc2) || lead > 0xf4 || i + tail >= n, err_id)!
		mut cp := lead & lead_masks[tail]
		for k in 1 .. tail + 1 {
			reject(int(id[i + k]) & 0xc0 != 0x80, err_id)!
			cp = cp * 64 + (int(id[i + k]) & 0x3f)
		}
		reject(cp < min_cp[tail] || banned(cp), err_id)!
		i += tail + 1
	}
}

fn (g Grid) check_rect(col int, row int, col_span int, row_span int) ! {
	reject(outside(col, 0, g.cols - 1), 'dashgrid: col out of range')!
	reject(outside(row, 0, g.max_rows - 1), 'dashgrid: row out of range')!
	reject(outside(col_span, 1, g.cols) || col > g.cols - col_span, 'dashgrid: col_span out of range')!
	reject(outside(row_span, 1, g.max_rows) || row > g.max_rows - row_span, 'dashgrid: row_span out of range')!
}

fn (g Grid) admit(id string) ! {
	reject(g.data.any(it.id == id), 'dashgrid: duplicate id')!
	reject(g.data.len >= g.max_items, 'dashgrid: grid is full')!
}

fn overlap(a Item, b Item) bool {
	return a.col < b.col + b.col_span && b.col < a.col + a.col_span
		&& a.row < b.row + b.row_span && b.row < a.row + a.row_span
}

fn cmp(a &Item, b &Item) int {
	d := a.row * max_cols_limit + a.col - (b.row * max_cols_limit + b.col)
	return if d != 0 { d } else { a.id.compare(b.id) }
}

// resolve pushes colliders below the pusher, then each pushed item in turn (FIFO).
// Pushes strictly increase a bounded row index, so it ends; canonical order breaks ties.
fn resolve(mut w []Item, mover string, max_rows int) ! {
	mut queue := [mover]
	for head := 0; head < queue.len; head++ {
		m := w.filter(it.id == queue[head])[0]
		for h in w.filter(it.id != m.id && overlap(it, m)).sorted_with_compare(cmp) {
			reject(h.locked, 'dashgrid: blocked by locked item')!
			reject(m.row + m.row_span > max_rows - h.row_span, 'dashgrid: pushed past max_rows')!
			w = w.map(if it.id == h.id { Item{ ...h, row: m.row + m.row_span } } else { it })
			queue << h.id
		}
	}
}

// add inserts spec; colliding unlocked items are pushed down atomically.
pub fn (mut g Grid) add(spec ItemSpec) ! {
	g.check_id(spec.id)!
	g.check_rect(spec.col, spec.row, spec.col_span, spec.row_span)!
	g.admit(spec.id)!
	mut w := [...g.data,
		Item{ id: spec.id, col: spec.col, row: spec.row, col_span: spec.col_span, row_span: spec.row_span, locked: spec.locked }]
	resolve(mut w, spec.id, g.max_rows)!
	g.data = w.sorted_with_compare(cmp).map(it)
}

// place_auto puts a new item at the first free (row, col) in row-major order.
pub fn (mut g Grid) place_auto(id string, col_span int, row_span int, locked bool) !Item {
	g.check_id(id)!
	g.check_rect(0, 0, col_span, row_span)!
	g.admit(id)!
	cols := g.cols - col_span + 1
	slots := (g.max_rows - row_span + 1) * cols
	for k in 0 .. slots {
		cand := Item{ id: id, col: k % cols, row: k / cols, col_span: col_span, row_span: row_span, locked: locked }
		if !g.data.any(overlap(cand, it)) {
			g.data = [...g.data, cand].sorted_with_compare(cmp).map(it)
			return cand
		}
	}
	return error('dashgrid: no free slot')
}

fn (mut g Grid) edit(cur Item, col int, row int, col_span int, row_span int) ! {
	reject(cur.locked, 'dashgrid: item is locked')!
	g.check_rect(col, row, col_span, row_span)!
	moved := Item{ ...cur, col: col, row: row, col_span: col_span, row_span: row_span }
	mut w := g.data.map(if it.id == cur.id { moved } else { it })
	resolve(mut w, cur.id, g.max_rows)!
	g.data = w.sorted_with_compare(cmp)
}

// move relocates an unlocked item; collisions are pushed down atomically.
pub fn (mut g Grid) move(id string, col int, row int) ! {
	cur := g.item_by_id(id)!
	g.edit(cur, col, row, cur.col_span, cur.row_span)!
}

// resize changes the spans of an unlocked item; collisions are pushed down.
pub fn (mut g Grid) resize(id string, col_span int, row_span int) ! {
	cur := g.item_by_id(id)!
	g.edit(cur, cur.col, cur.row, col_span, row_span)!
}

// set_locked changes only the lock flag, so positions never change.
pub fn (mut g Grid) set_locked(id string, locked bool) ! {
	cur := g.item_by_id(id)!
	g.data = g.data.map(if it.id == id { Item{ ...cur, locked: locked } } else { it }).sorted_with_compare(cmp)
}

// remove deletes an item and reports whether it existed; the id is validated first.
pub fn (mut g Grid) remove(id string) !bool {
	g.check_id(id)!
	existed := g.data.any(it.id == id)
	g.data = g.data.filter(it.id != id).sorted_with_compare(cmp).map(it)
	return existed
}

// compact settles locked items, then moves each unlocked item up, in canonical order,
// to the smallest row where it fits; its own row always works, since earlier items only move up.
pub fn (mut g Grid) compact() ! {
	reject(!g.initialized, err_init)!
	mut settled := g.data.filter(it.locked)
	for cur in g.data.filter(!it.locked) {
		top := cur.row
		mut at := cur
		for r in 0 .. top {
			cand := Item{ ...cur, row: r }
			if !settled.any(overlap(cand, it)) {
				at = cand
				break
			}
		}
		settled << at
	}
	g.data = settled.sorted_with_compare(cmp).map(it)
}

// clear removes every item.
pub fn (mut g Grid) clear() ! {
	reject(!g.initialized, err_init)!
	g.data = []Item{}
}

// len is the item count; the zero value reports 0.
pub fn (g Grid) len() int {
	return g.data.len
}

// used_rows is one past the bottom-most occupied row (0 when empty).
pub fn (g Grid) used_rows() int {
	mut used := 0
	for it in g.data {
		used = if it.row + it.row_span > used { it.row + it.row_span } else { used }
	}
	return used
}

// items returns a copy sorted by (row, col, id).
pub fn (g Grid) items() []Item {
	return g.data.clone()
}

// item_by_id returns a copy of one item.
pub fn (g Grid) item_by_id(id string) !Item {
	g.check_id(id)!
	hit := g.data.filter(it.id == id)
	reject(hit.len == 0, 'dashgrid: unknown id')!
	return hit[0]
}

fn (g Grid) check_metrics(m Metrics) ! {
	reject(!g.initialized, err_init)!
	reject(outside(m.origin_x, -max_px_coord, max_px_coord)
		|| outside(m.origin_y, -max_px_coord, max_px_coord), 'dashgrid: origin out of range')!
	reject(outside(m.total_width, g.cols, max_px_coord), 'dashgrid: total_width out of range')!
	reject(outside(m.row_height, 1, 4096), 'dashgrid: row_height out of range')!
	reject(outside(m.gap_x, 0, 256) || outside(m.gap_y, 0, 256), 'dashgrid: gap out of range')!
	reject((g.cols - 1) * m.gap_x >= m.total_width, 'dashgrid: gaps exceed total_width')!
}

// col_x is the left edge of column c: avail = total_width - gaps is split as
// avail / cols each and the first avail % cols columns get one extra pixel.
fn col_x(m Metrics, cols int, c int) int {
	avail := m.total_width - (cols - 1) * m.gap_x
	rem := avail % cols
	return c * (avail / cols + m.gap_x) + if c < rem { c } else { rem }
}

// layout turns the grid into pixel rectangles, in items() order.
pub fn (g Grid) layout(m Metrics) ![]LayoutItem {
	g.check_metrics(m)!
	pitch := m.row_height + m.gap_y
	mut out := []LayoutItem{cap: g.data.len}
	for it in g.data {
		left := col_x(m, g.cols, it.col)
		wide := col_x(m, g.cols, it.col + it.col_span) - left - m.gap_x
		rect := Rect{ x: m.origin_x + left, y: m.origin_y + it.row * pitch, width: wide, height: it.row_span * pitch - m.gap_y }
		out << LayoutItem{ id: it.id, rect: rect, col: it.col, row: it.row, col_span: it.col_span, row_span: it.row_span, locked: it.locked }
	}
	return out
}

// hit_test returns the first listed id whose rect holds the point.
pub fn hit_test(items []LayoutItem, x int, y int) ?string {
	for it in items {
		if in_span(x, it.rect.x, it.rect.width) && in_span(y, it.rect.y, it.rect.height) {
			return it.id
		}
	}
	return none
}

// pixel_to_cell finds the cell slot holding a point; gap pixels belong to the cell
// left of or above them. Outside the grid box it returns the zero CellPos.
pub fn (g Grid) pixel_to_cell(m Metrics, x int, y int) !CellPos {
	g.check_metrics(m)!
	pitch := m.row_height + m.gap_y
	if !in_span(x, m.origin_x, m.total_width) || !in_span(y, m.origin_y, g.max_rows * pitch - m.gap_y) {
		return CellPos{}
	}
	mut col := 0
	for x - m.origin_x >= col_x(m, g.cols, col + 1) {
		col++
	}
	return CellPos{ col: col, row: (y - m.origin_y) / pitch, in_bounds: true }
}
