module rangeset

// Bounded canonical half-open integer interval sets. Coordinates stay inside
// a fixed i64 window so lengths (<= 2 * 10^12) and sums never overflow.
pub const min_coord = i64(-1_000_000_000_000)
pub const max_coord = i64(1_000_000_000_000)
// Hard cap on max_spans so memory and O(n) edits stay bounded.
pub const max_spans_limit = 16_384
pub const default_max_spans = 4_096

pub struct Options {
pub:
	max_spans int = default_max_spans
}

// Span is the half-open interval [start, end).
pub struct Span {
pub:
	start i64
	end   i64
}

// RangeSet keeps spans strictly sorted, non-empty, disjoint and non-adjacent.
// Every field is private and skipped by decoders, so a zero or decoded value
// is never initialized and every checked operation fails closed.
pub struct RangeSet {
mut:
	initialized bool    @[skip]
	opts        Options @[skip]
	data        []Span  @[skip]
}

fn valid_span(start i64, end i64) bool {
	return min_coord <= start && start < end && end <= max_coord
}

fn check_opts(opts Options) ! {
	if opts.max_spans < 1 || opts.max_spans > max_spans_limit {
		return error('rangeset: max_spans out of range')
	}
}

// new returns an empty initialized set.
pub fn new(opts Options) !RangeSet {
	check_opts(opts)!
	return RangeSet{
		initialized: true
		opts:        opts
	}
}

// from_spans validates every span before coalescing, so bad input never
// yields a partial result.
pub fn from_spans(spans []Span, opts Options) !RangeSet {
	s := new(opts)!
	for sp in spans {
		if !valid_span(sp.start, sp.end) {
			return error('rangeset: invalid span')
		}
	}
	mut sorted := copy_spans(spans)
	sorted.sort(a.start < b.start)
	return s.wrap(union_spans(sorted, []Span{}))
}

fn (s &RangeSet) ready() ! {
	if !s.initialized {
		return error('rangeset: not initialized')
	}
}

// ready_span checks the receiver first so a zero value never reaches range logic.
fn (s &RangeSet) ready_span(start i64, end i64) ! {
	s.ready()!
	if !valid_span(start, end) {
		return error('rangeset: invalid span')
	}
}

// copy_spans sizes the copy to src.len, because clone keeps spare capacity.
fn copy_spans(src []Span) []Span {
	mut out := []Span{cap: src.len}
	for sp in src {
		out << sp
	}
	return out
}

// limited enforces max_spans, then returns a copy sized to the span count.
fn (s &RangeSet) limited(data []Span) ![]Span {
	if data.len > s.opts.max_spans {
		return error('rangeset: too many spans')
	}
	return copy_spans(data)
}

// wrap builds a result that inherits the receiver's limits.
fn (s &RangeSet) wrap(data []Span) !RangeSet {
	return RangeSet{
		initialized: true
		opts:        s.opts
		data:        s.limited(data)!
	}
}

// first_above returns the first index whose span end (or start) exceeds x.
fn (s &RangeSet) first_above(x i64, by_end bool) int {
	mut lo := 0
	mut hi := s.data.len
	for lo < hi {
		mid := lo + (hi - lo) / 2
		edge := if by_end { s.data[mid].end } else { s.data[mid].start }
		if edge > x {
			hi = mid
		} else {
			lo = mid + 1
		}
	}
	return lo
}

// Mutators never write into s.data in place. Value copies share the backing
// array, so each edit builds a fresh slice and only then assigns it.

// add merges [start, end) with overlapping and adjacent spans.
pub fn (mut s RangeSet) add(start i64, end i64) ! {
	s.ready_span(start, end)!
	// start - 1 cannot overflow because start >= min_coord.
	i := s.first_above(start - 1, true)
	j := s.first_above(end, false)
	mut lo := start
	mut hi := end
	if i < j {
		lo = if s.data[i].start < lo { s.data[i].start } else { lo }
		hi = if s.data[j - 1].end > hi { s.data[j - 1].end } else { hi }
	}
	mut out := []Span{cap: s.data.len + 1}
	out << s.data[..i]
	out << Span{lo, hi}
	out << s.data[j..]
	s.data = s.limited(out)!
}

// remove subtracts [start, end); cutting a span's interior can add one span.
pub fn (mut s RangeSet) remove(start i64, end i64) ! {
	s.ready_span(start, end)!
	i := s.first_above(start, true)
	j := s.first_above(end - 1, false)
	if i >= j {
		return
	}
	mut out := []Span{cap: s.data.len + 1}
	out << s.data[..i]
	if s.data[i].start < start {
		out << Span{s.data[i].start, start}
	}
	if s.data[j - 1].end > end {
		out << Span{end, s.data[j - 1].end}
	}
	out << s.data[j..]
	s.data = s.limited(out)!
}

// clear drops all spans but keeps the initialized state and max_spans.
pub fn (mut s RangeSet) clear() ! {
	s.ready()!
	s.data = []Span{}
}

// span_count is the number of canonical spans; 0 for a zero value.
pub fn (s &RangeSet) span_count() int {
	return s.data.len
}

// is_empty is also true for a zero value; use an erroring query to tell them apart.
pub fn (s &RangeSet) is_empty() bool {
	return s.data.len == 0
}

// total_length sums span lengths; it cannot overflow i64.
pub fn (s &RangeSet) total_length() i64 {
	mut total := i64(0)
	for sp in s.data {
		total += sp.end - sp.start
	}
	return total
}

// spans returns a length-sized copy so callers cannot alter the canonical storage.
pub fn (s &RangeSet) spans() []Span {
	return copy_spans(s.data)
}

// bounds returns the smallest span covering the whole set.
pub fn (s &RangeSet) bounds() !Span {
	s.ready()!
	if s.data.len == 0 {
		return error('rangeset: empty')
	}
	return Span{s.data[0].start, s.data[s.data.len - 1].end}
}

// contains accepts max_coord (never covered, so false) to keep the query total
// over the closed coordinate window.
pub fn (s &RangeSet) contains(point i64) !bool {
	s.ready()!
	if point < min_coord || point > max_coord {
		return error('rangeset: point out of range')
	}
	i := s.first_above(point, true)
	return i < s.data.len && s.data[i].start <= point
}

// contains_range reports whether all of [start, end) is covered.
pub fn (s &RangeSet) contains_range(start i64, end i64) !bool {
	s.ready_span(start, end)!
	// Canonical spans are non-adjacent, so a covered range lies in one span.
	i := s.first_above(start, true)
	return i < s.data.len && s.data[i].start <= start && end <= s.data[i].end
}

// intersects reports whether any point of [start, end) is covered.
pub fn (s &RangeSet) intersects(start i64, end i64) !bool {
	s.ready_span(start, end)!
	i := s.first_above(start, true)
	return i < s.data.len && s.data[i].start < end
}

// union_spans merges two start-sorted lists, coalescing touching spans.
fn union_spans(a []Span, b []Span) []Span {
	mut out := []Span{cap: a.len + b.len}
	na := a.len
	nb := b.len
	mut i := 0
	mut j := 0
	for i < na || j < nb {
		next := if j >= nb || (i < na && a[i].start <= b[j].start) {
			i++
			a[i - 1]
		} else {
			j++
			b[j - 1]
		}
		last := out.len - 1
		if last >= 0 && next.start <= out[last].end {
			if next.end > out[last].end {
				out[last] = Span{out[last].start, next.end}
			}
		} else {
			out << next
		}
	}
	return out
}

// intersect_spans pairs canonical lists; each pair emits at most one piece and
// pieces from distinct pairs cannot touch, so the result stays canonical.
fn intersect_spans(a []Span, b []Span) []Span {
	mut out := []Span{}
	na := a.len
	nb := b.len
	mut i := 0
	mut j := 0
	for i < na && j < nb {
		lo := if a[i].start > b[j].start { a[i].start } else { b[j].start }
		hi := if a[i].end < b[j].end { a[i].end } else { b[j].end }
		if lo < hi {
			out << Span{lo, hi}
		}
		if a[i].end < b[j].end {
			i++
		} else {
			j++
		}
	}
	return out
}

// subtract_spans cuts each span of a by the spans of b. b is canonical, so each
// later b span ends past cur, and the removed b span between two pieces keeps
// them non-adjacent.
fn subtract_spans(a []Span, b []Span) []Span {
	mut out := []Span{}
	nb := b.len
	mut j := 0
	for sp in a {
		for j < nb && b[j].end <= sp.start {
			j++
		}
		mut cur := sp.start
		mut k := j
		for k < nb && b[k].start < sp.end {
			if b[k].start > cur {
				out << Span{cur, b[k].start}
			}
			cur = b[k].end
			k++
		}
		if cur < sp.end {
			out << Span{cur, sp.end}
		}
	}
	return out
}

// union returns s plus other as a new set limited by s's max_spans.
pub fn (s &RangeSet) union(other &RangeSet) !RangeSet {
	s.ready()!
	other.ready()!
	return s.wrap(union_spans(s.data, other.data))
}

// intersect returns the points present in both sets.
pub fn (s &RangeSet) intersect(other &RangeSet) !RangeSet {
	s.ready()!
	other.ready()!
	return s.wrap(intersect_spans(s.data, other.data))
}

// subtract returns the points of s that are not in other.
pub fn (s &RangeSet) subtract(other &RangeSet) !RangeSet {
	s.ready()!
	other.ready()!
	return s.wrap(subtract_spans(s.data, other.data))
}

// complement returns the gaps of s inside [lo, hi).
pub fn (s &RangeSet) complement(lo i64, hi i64) !RangeSet {
	s.ready_span(lo, hi)!
	return s.wrap(subtract_spans([Span{lo, hi}], s.data))
}

// clamp keeps only the part of s inside [lo, hi).
pub fn (s &RangeSet) clamp(lo i64, hi i64) !RangeSet {
	s.ready_span(lo, hi)!
	return s.wrap(intersect_spans(s.data, [Span{lo, hi}]))
}

// shift moves every span by delta. The checks compare delta against the
// remaining headroom instead of adding, so no i64 overflow is possible even
// for extreme deltas; an empty set accepts any delta.
pub fn (s &RangeSet) shift(delta i64) !RangeSet {
	s.ready()!
	n := s.data.len
	if n > 0 {
		if delta > max_coord - s.data[n - 1].end || delta < min_coord - s.data[0].start {
			return error('rangeset: shift out of range')
		}
	}
	mut out := []Span{cap: n}
	for i in 0 .. n {
		out << Span{s.data[i].start + delta, s.data[i].end + delta}
	}
	return s.wrap(out)
}
