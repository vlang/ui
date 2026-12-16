module scrollsnap

// Pure-integer 1D scroll-snap resolver. No floats are used so every platform
// and every `int` width resolves the same input to the same snap target.

// Hard caps keep every sum far inside i64 even for hostile input.
pub const max_items_limit = 8_192
pub const default_max_items = 1_024
pub const max_coord = i64(1_000_000_000_000)
pub const max_viewport = i64(1_000_000_000)

pub enum Strictness {
	mandatory // settle on the nearest snap point whenever there are items
	proximity // settle only when the nearest point is close enough
}

pub enum Align {
	start
	center
	end
}

pub struct Options {
pub:
	strictness    Strictness
	viewport_size i64
	content_size  i64
	pad_start     i64
	pad_end       i64
	proximity_px  i64
	max_items     int = default_max_items
}

pub struct Item {
pub:
	id          int
	offset      i64
	size        i64
	align       Align
	always_stop bool
}

// When `snapped` is false the index and id are -1 and `target_pos` is the
// clamped requested position, so callers can always scroll to `target_pos`.
pub struct SnapResult {
pub:
	snapped    bool
	target_pos i64
	item_index int = -1
	item_id    int = -1
}

// Every field is private and skipped by decoders, so a zero value or a value
// forged through JSON stays uninitialized and every operation fails closed.
// Readers borrow the track so callers can keep using it in ownership mode.
pub struct Track {
mut:
	initialized bool    @[skip]
	opts        Options @[skip]
	items       []Item  @[skip]
	targets     []i64   @[skip]
}

// new validates opts and returns an initialized, empty Track.
pub fn new(opts Options) !Track {
	opts.validate()!
	return Track{
		initialized: true
		opts:        opts
		items:       []Item{}
		targets:     []i64{}
	}
}

// Enum values can be forged by casts, so membership is a range test.
fn in_enum(n int, last int) bool {
	return n >= 0 && n <= last
}

// Sums are avoided where a hostile i64 could overflow.
fn (o Options) validate() ! {
	if !in_enum(int(o.strictness), int(Strictness.proximity)) {
		return error('scrollsnap: invalid strictness')
	}
	if o.viewport_size < 1 || o.viewport_size > max_viewport {
		return error('scrollsnap: viewport_size out of range')
	}
	if o.content_size < 0 || o.content_size > max_coord {
		return error('scrollsnap: content_size out of range')
	}
	if o.pad_start < 0 || o.pad_end < 0 {
		return error('scrollsnap: negative padding')
	}
	// Subtracting avoids overflow of pad_start + pad_end for huge pads.
	if o.pad_start >= o.viewport_size - o.pad_end {
		return error('scrollsnap: padding leaves no snapport')
	}
	if o.proximity_px < 0 || o.proximity_px > max_viewport {
		return error('scrollsnap: proximity_px out of range')
	}
	if o.max_items < 1 || o.max_items > max_items_limit {
		return error('scrollsnap: max_items out of range')
	}
}

// Comparing size with the room left avoids offset + size overflow.
fn validate_item(content_size i64, it Item) ! {
	if !in_enum(int(it.align), int(Align.end)) {
		return error('scrollsnap: invalid item align')
	}
	if it.offset < 0 {
		return error('scrollsnap: item offset negative')
	}
	if it.size < 1 {
		return error('scrollsnap: item size below 1')
	}
	if it.size > content_size - it.offset {
		return error('scrollsnap: item exceeds content')
	}
}

fn clamp_i64(v i64, lo i64, hi i64) i64 {
	if v < lo {
		return lo
	}
	if v > hi {
		return hi
	}
	return v
}

// Saturating add: positions and deltas are arbitrary i64 supplied by input
// devices, and the clamp afterwards needs the true sign of the sum.
fn add_sat(a i64, b i64) i64 {
	if b > 0 && a > max_i64 - b {
		return max_i64
	}
	if b < 0 && a < min_i64 - b {
		return min_i64
	}
	return a + b
}

// Callers pass clamped values (0 through max_coord), so this cannot overflow.
fn abs_gap(a i64, b i64) i64 {
	if a > b {
		return a - b
	}
	return b - a
}

fn (o Options) scroll_limit() i64 {
	if o.content_size > o.viewport_size {
		return o.content_size - o.viewport_size
	}
	return 0
}

// Center aligns offset + size/2 with pad_start + eff/2 (eff is the snapport
// width); both halves use truncating division of non-negative operands.
fn (o Options) target_of(it Item) i64 {
	eff := o.viewport_size - o.pad_start - o.pad_end
	raw := match it.align {
		.start { it.offset - o.pad_start }
		.center { it.offset + it.size / 2 - o.pad_start - eff / 2 }
		.end { it.offset + it.size - (o.viewport_size - o.pad_end) }
	}
	return clamp_i64(raw, 0, o.scroll_limit())
}

// Always a fresh slice: copies of a Track share storage until replaced.
fn (o Options) targets_for(items []Item) []i64 {
	n := items.len
	mut out := []i64{cap: n}
	for i in 0 .. n {
		out << o.target_of(items[i])
	}
	return out
}

fn (t &Track) require_init() ! {
	if !t.initialized {
		return error('scrollsnap: track not initialized')
	}
}

// set_items replaces all items atomically: new slices are built and checked
// first, so a failure leaves this Track and any copy of it untouched.
pub fn (mut t Track) set_items(items []Item) ! {
	t.require_init()!
	n := items.len
	if n > t.opts.max_items {
		return error('scrollsnap: too many items')
	}
	mut seen := map[int]bool{}
	mut next := []Item{cap: n}
	mut prev_offset := i64(0)
	for i in 0 .. n {
		it := items[i]
		validate_item(t.opts.content_size, it)!
		if it.offset < prev_offset {
			return error('scrollsnap: item offsets decrease')
		}
		if it.id in seen {
			return error('scrollsnap: duplicate item id')
		}
		seen[it.id] = true
		prev_offset = it.offset
		next << it
	}
	t.items = next
	t.targets = t.opts.targets_for(next)
}

// set_viewport swaps the geometry atomically. Stored items must still fit the
// new content; targets go into a new slice, never rewritten in place.
pub fn (mut t Track) set_viewport(viewport_size i64, content_size i64) ! {
	t.require_init()!
	o := Options{
		...t.opts
		viewport_size: viewport_size
		content_size:  content_size
	}
	o.validate()!
	n := t.items.len
	for i in 0 .. n {
		validate_item(content_size, t.items[i])!
	}
	t.targets = o.targets_for(t.items)
	t.opts = o
}

// clear drops all items by replacing storage, never by truncating in place.
pub fn (mut t Track) clear() ! {
	t.require_init()!
	t.items = []Item{}
	t.targets = []i64{}
}

// len returns the item count (0 for a zero value).
pub fn (t &Track) len() int {
	return t.items.len
}

// max_scroll returns the largest scroll position (0 for a zero value).
pub fn (t &Track) max_scroll() i64 {
	return t.opts.scroll_limit()
}

// snap_positions returns a copy of the clamped snap target of every item.
pub fn (t &Track) snap_positions() []i64 {
	return t.targets.clone()
}

fn (t &Track) clamp_pos(pos i64) i64 {
	return clamp_i64(pos, 0, t.opts.scroll_limit())
}

fn unsnapped(p i64) SnapResult {
	return SnapResult{
		target_pos: p
	}
}

fn (t &Track) at(i int) SnapResult {
	return SnapResult{
		snapped:    true
		target_pos: t.targets[i]
		item_index: i
		item_id:    t.items[i].id
	}
}

// settle picks the target nearest to p; ties go to the smaller target, then
// the lower index. Mixed alignments leave targets unsorted, hence the scan.
fn (t &Track) settle(p i64) SnapResult {
	n := t.targets.len
	if n == 0 {
		return unsnapped(p)
	}
	mut best := 0
	mut best_gap := abs_gap(t.targets[0], p)
	for i in 1 .. n {
		gap := abs_gap(t.targets[i], p)
		if gap < best_gap || (gap == best_gap && t.targets[i] < t.targets[best]) {
			best = i
			best_gap = gap
		}
	}
	if t.opts.strictness == .proximity && best_gap > t.opts.proximity_px {
		return unsnapped(p)
	}
	return t.at(best)
}

// snap_nearest settles the clamped pos on the nearest target.
pub fn (t &Track) snap_nearest(pos i64) !SnapResult {
	t.require_init()!
	return t.settle(t.clamp_pos(pos))
}

// snap_fling projects start_pos + delta, then stops at the first always_stop
// target strictly inside the traveled span (a barrier whatever the
// strictness); otherwise the end point settles by the nearest rule.
pub fn (t &Track) snap_fling(start_pos i64, delta i64) !SnapResult {
	t.require_init()!
	origin := t.clamp_pos(start_pos)
	dest := t.clamp_pos(add_sat(start_pos, delta))
	dir := if dest > origin { i64(1) } else { i64(-1) }
	n := t.items.len
	mut stop := -1
	for i in 0 .. n {
		tp := t.targets[i]
		if !t.items[i].always_stop || (tp - origin) * dir <= 0 || (dest - tp) * dir <= 0 {
			continue
		}
		if stop < 0 || (tp - t.targets[stop]) * dir < 0 {
			stop = i
		}
	}
	if stop >= 0 {
		return t.at(stop)
	}
	return t.settle(dest)
}

// stepped finds the nearest target strictly beyond p along dir (1 or -1);
// operands stay within 0 through max_coord so products cannot overflow.
fn (t &Track) stepped(p i64, dir i64) SnapResult {
	n := t.targets.len
	mut best := -1
	for i in 0 .. n {
		tp := t.targets[i]
		if (tp - p) * dir > 0 && (best < 0 || (tp - t.targets[best]) * dir < 0) {
			best = i
		}
	}
	if best < 0 {
		return t.settle(p)
	}
	return t.at(best)
}

// step_next moves to the smallest target above the clamped pos regardless of strictness,
// since the caller asked for a move; with none left it settles by nearest.
pub fn (t &Track) step_next(pos i64) !SnapResult {
	t.require_init()!
	return t.stepped(t.clamp_pos(pos), 1)
}

// step_prev is the mirror of step_next toward smaller positions.
pub fn (t &Track) step_prev(pos i64) !SnapResult {
	t.require_init()!
	return t.stepped(t.clamp_pos(pos), -1)
}
