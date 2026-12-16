module treemap

pub const max_items_limit = 1024
pub const default_max_items = 256
pub const max_id_bytes = 64
pub const max_label_bytes = 256
pub const max_weight = i64(1_000_000_000)
pub const max_extent = 1_000_000

pub struct Options {
pub:
	max_items int = default_max_items
}

pub struct Item {
pub:
	id     string
	label  string
	weight i64
}

pub struct Rect {
pub:
	x      int
	y      int
	width  int
	height int
}

pub struct Tile {
pub:
	id     string
	label  string
	weight i64
	rect   Rect
	inner  Rect
}

pub struct Layout {
pub:
	bounds       Rect
	total_weight i64
	tiles        []Tile
}

// Skipped private fields keep forged documents from ever looking initialized.
pub struct TreeMap {
mut:
	initialized bool   @[skip]
	max_items   int    @[skip]
	entries     []Item @[skip]
}

// new validates the capacity so a zero value stays unusable.
pub fn new(opts Options) !TreeMap {
	if opts.max_items < 1 || opts.max_items > max_items_limit {
		return error('treemap: max_items out of range')
	}
	return TreeMap{true, opts.max_items, []Item{}}
}

fn (t &TreeMap) ready() ! {
	if !t.initialized || t.max_items < 1 || t.max_items > max_items_limit {
		return error('treemap: not initialized')
	}
}

// The length guard subtracts from s.len so it cannot overflow.
fn decode_at(s string, i int) !(int, int) {
	b := int(s[i])
	if b < 0x80 {
		return b, 1
	}
	n := if b >= 0xf0 {
		4
	} else if b >= 0xe0 {
		3
	} else {
		2
	}
	if b < 0xc2 || b > 0xf4 || n > s.len - i {
		return error('treemap: invalid utf-8')
	}
	mut cp := b & (0xff >> (n + 1))
	for k in 1 .. n {
		c := int(s[i + k])
		if c & 0xc0 != 0x80 {
			return error('treemap: invalid utf-8')
		}
		cp = cp * 64 + (c & 0x3f)
	}
	if (n == 3 && cp < 0x800) || (n == 4 && cp < 0x10000) || cp > 0x10ffff
		|| (cp >= 0xd800 && cp <= 0xdfff) {
		return error('treemap: invalid utf-8')
	}
	return cp, n
}

fn is_bidi(cp int) bool {
	return cp == 0x61c || cp == 0x200e || cp == 0x200f || (cp >= 0x202a && cp <= 0x202e)
		|| (cp >= 0x2066 && cp <= 0x2069)
}

fn is_space(cp int) bool {
	return (cp >= 0x9 && cp <= 0xd) || cp == 0x20 || cp == 0x85 || cp == 0xa0 || cp == 0x1680
		|| (cp >= 0x2000 && cp <= 0x200a) || cp == 0x2028 || cp == 0x2029 || cp == 0x202f
		|| cp == 0x205f || cp == 0x3000
}

// Reject whitespace in IDs so invisible spacing cannot distinguish them.
fn check_text(s string, is_id bool) ! {
	if s.len > (if is_id { max_id_bytes } else { max_label_bytes }) || (is_id && s == '') {
		return error('treemap: invalid text')
	}
	mut i := 0
	for i < s.len {
		cp, n := decode_at(s, i) or { return error('treemap: invalid text') }
		if cp < 0x20 || cp == 0x7f || (cp >= 0x80 && cp < 0xa0) || is_bidi(cp) || cp == 0x2028
			|| cp == 0x2029 || (is_id && is_space(cp)) {
			return error('treemap: invalid text')
		}
		i += n
	}
}

fn check_item(item Item) ! {
	check_text(item.id, true)!
	check_text(item.label, false)!
	if item.weight < 1 || item.weight > max_weight {
		return error('treemap: weight out of range')
	}
}

fn within(v int, lo int) bool {
	return v >= lo && v <= max_extent
}

fn find(entries []Item, id string) int {
	for i, e in entries {
		if e.id == id {
			return i
		}
	}
	return -1
}

// add copies the array first because V struct copies share one buffer.
pub fn (mut t TreeMap) add(item Item) ! {
	t.ready()!
	check_item(item)!
	if t.entries.len >= t.max_items {
		return error('treemap: capacity reached')
	}
	if find(t.entries, item.id) >= 0 {
		return error('treemap: duplicate id')
	}
	mut next := t.entries.clone()
	next << item
	t.entries = next
}

// update replaces an entry in place, keeping insertion order.
pub fn (mut t TreeMap) update(item Item) ! {
	t.ready()!
	check_item(item)!
	at := find(t.entries, item.id)
	if at < 0 {
		return error('treemap: unknown id')
	}
	mut next := t.entries.clone()
	next[at] = item
	t.entries = next
}

// remove reports whether the id was present; malformed ids are errors.
pub fn (mut t TreeMap) remove(id string) !bool {
	t.ready()!
	check_text(id, true)!
	at := find(t.entries, id)
	if at < 0 {
		return false
	}
	mut next := t.entries.clone()
	next.delete(at)
	t.entries = next
	return true
}

// clear drops all entries but keeps the capacity.
pub fn (mut t TreeMap) clear() ! {
	t.ready()!
	t.entries = []Item{}
}

// items detaches the returned array so callers can change it independently.
pub fn (t &TreeMap) items() []Item {
	return t.entries.clone()
}

// Round cumulative positions so adjacent tiles share a pixel boundary.
// cum * span * 2 stays below 2.1e18.
fn cut(cum i64, sum i64, span int) int {
	return int((cum * i64(span) * 2 + sum) / (sum * 2))
}

// The one-pixel floor keeps strips visible. It never exceeds long: a strip with
// no short side takes every item left, so no strip starts with long at 0.
fn thickness(sum i64, rem_w i64, long int) int {
	d := int((sum * i64(long) * 2 + rem_w) / (rem_w * 2))
	return if d < 1 { 1 } else { d }
}

// Worst aspect ratio of ws[a..b] as num/den; den 0 means an empty tile, and
// operands are at most 1e6 so callers can cross-multiply in i64.
fn worst(ws []i64, a int, b int, sum i64, d int, short int) (i64, i64) {
	mut lo := i64(short)
	mut hi := i64(0)
	mut prev := 0
	mut cum := i64(0)
	for k in a .. b {
		cum += ws[k]
		cur := cut(cum, sum, short)
		l := i64(cur - prev)
		lo = if l < lo { l } else { lo }
		hi = if l > hi { l } else { hi }
		prev = cur
	}
	dd := i64(d)
	if lo == 0 {
		return dd, 0
	}
	if dd * dd >= hi * lo {
		return dd, lo
	}
	return hi, dd
}

// The last strip takes everything left, so the partition is exact.
fn squarify(ws []i64, bounds Rect, total i64) []Rect {
	mut out := []Rect{len: ws.len}
	mut rem := bounds
	mut rem_w := total
	mut i := 0
	for i < ws.len {
		wide := rem.width >= rem.height
		long := if wide { rem.width } else { rem.height }
		short := if wide { rem.height } else { rem.width }
		mut j := i + 1
		mut sum := ws[i]
		mut d := thickness(sum, rem_w, long)
		mut an, mut ad := worst(ws, i, j, sum, d, short)
		for j < ws.len {
			s2 := sum + ws[j]
			d2 := thickness(s2, rem_w, long)
			bn, bd := worst(ws, i, j + 1, s2, d2, short)
			if bn * ad > an * bd {
				break
			}
			sum = s2
			d = d2
			an = bn
			ad = bd
			j++
		}
		mut prev := 0
		mut cum := i64(0)
		for k in i .. j {
			cum += ws[k]
			cur := cut(cum, sum, short)
			px := if wide { 0 } else { prev }
			py := if wide { prev } else { 0 }
			sw := if wide { d } else { cur - prev }
			sh := if wide { cur - prev } else { d }
			out[k] = Rect{rem.x + px, rem.y + py, sw, sh}
			prev = cur
		}
		dx := if wide { d } else { 0 }
		dy := if wide { 0 } else { d }
		rem = Rect{rem.x + dx, rem.y + dy, rem.width - dx, rem.height - dy}
		rem_w -= sum
		i = j
	}
	return out
}

fn shrink(r Rect, k int) Rect {
	w := if 2 * k >= r.width { 0 } else { r.width - 2 * k }
	h := if 2 * k >= r.height { 0 } else { r.height - 2 * k }
	x := r.x + if w == 0 { r.width / 2 } else { k }
	y := r.y + if h == 0 { r.height / 2 } else { k }
	return Rect{x, y, w, h}
}

// layout returns tiles in insertion order. An empty map accepts any valid bounds;
// a non-empty map needs a non-zero area. Tiles can be empty when items outnumber
// pixels, and when a strip before them rounds up to the full side.
pub fn (t &TreeMap) layout(bounds Rect, inset int) !Layout {
	t.ready()!
	if !within(bounds.width, 0) || !within(bounds.height, 0) || !within(bounds.x, -max_extent)
		|| !within(bounds.y, -max_extent) || !within(inset, 0) {
		return error('treemap: bounds or inset out of range')
	}
	n := t.entries.len
	if n == 0 {
		return Layout{bounds, 0, []Tile{}}
	}
	if bounds.width < 1 || bounds.height < 1 {
		return error('treemap: empty bounds')
	}
	mut order := []int{len: n, init: index}
	for k in 1 .. n {
		v := order[k]
		mut m := k
		for m > 0 && t.entries[order[m - 1]].weight < t.entries[v].weight {
			order[m] = order[m - 1]
			m--
		}
		order[m] = v
	}
	ws := order.map(t.entries[it].weight)
	mut total := i64(0)
	for w in ws {
		total += w
	}
	rects := squarify(ws, bounds, total)
	mut tiles := []Tile{len: n}
	for k in 0 .. n {
		e := t.entries[order[k]]
		tiles[order[k]] = Tile{e.id, e.label, e.weight, rects[k], shrink(rects[k], inset)}
	}
	return Layout{bounds, total, tiles}
}

// hit_test finds the first non-empty tile containing the point. Unsigned offsets
// avoid overflowing the far edge of caller-built rectangles.
pub fn (l &Layout) hit_test(x int, y int) ?int {
	for i, t in l.tiles {
		r := t.rect
		if r.width > 0 && r.height > 0 && x >= r.x && y >= r.y
			&& u64(i64(x)) - u64(i64(r.x)) < u64(r.width)
			&& u64(i64(y)) - u64(i64(r.y)) < u64(r.height) {
			return i
		}
	}
	return none
}

// tile_by_id scans the tiles so lookups work for layouts constructed by callers.
pub fn (l &Layout) tile_by_id(id string) ?Tile {
	for t in l.tiles {
		if t.id == id {
			return t
		}
	}
	return none
}
