// Module timeseries keeps a bounded ring of integer samples. Its M4 downsampler
// keeps the first, lowest, highest and last retained sample of each bucket.
module timeseries

pub const max_capacity_limit = 65536
pub const default_capacity = 4096
pub const max_buckets_limit = 4096
// Keeps a sum of max_capacity_limit values far below the i64 range.
pub const max_value = i64(1_000_000_000_000)
// Keeps (ts - from) * buckets below the i64 range for every legal query.
pub const max_ts = i64(1_000_000_000_000_000)

const err_uninit = 'timeseries: not initialized'
const err_capacity = 'timeseries: invalid capacity'
const err_ts = 'timeseries: invalid timestamp'
const err_value = 'timeseries: invalid value'
const err_order = 'timeseries: timestamp out of order'
const err_range = 'timeseries: invalid range'
const err_buckets = 'timeseries: invalid bucket count'

pub struct Options {
pub:
	capacity               int  = default_capacity
	allow_equal_timestamps bool = true
}

pub struct Sample {
pub:
	ts    i64
	value i64
}

// Summary of an inclusive time range. Every field is 0 for an empty range.
pub struct Summary {
pub:
	count int
	first Sample
	last  Sample
	min   Sample
	max   Sample
	sum   i64
	// Exact mathematical floor(sum / count), also for negative sums.
	mean_floor i64
}

pub struct Bucket {
pub:
	index    int
	start_ts i64
	end_ts   i64
	count    int
	first    Sample
	min      Sample
	max      Sample
	last     Sample
}

// Series is a ring buffer that evicts its oldest sample when full. Every
// private field is skipped so zero and decoded values stay uninitialized.
pub struct Series {
mut:
	initialized    bool     @[skip]
	cap            int      @[skip]
	allow_equal_ts bool     @[skip]
	ring           []Sample @[skip]
	head           int      @[skip]
	dropped        u64      @[skip]
}

// Positions of the four M4 samples of one bucket, as chronological indexes.
struct Cell {
	index int
	first int
	last  int
	low   int
	high  int
}

// new rejects a capacity outside 1..max_capacity_limit.
pub fn new(opts Options) !Series {
	if opts.capacity < 1 || opts.capacity > max_capacity_limit {
		return error(err_capacity)
	}
	return Series{
		initialized:    true
		cap:            opts.capacity
		allow_equal_ts: opts.allow_equal_timestamps
	}
}

fn sat_add(a u64, n u64) u64 {
	return if a > max_u64 - n { max_u64 } else { a + n }
}

// V division truncates toward zero, so negative inexact quotients need a -1.
fn floor_div(a i64, b i64) i64 {
	q := a / b
	if a < 0 && a % b != 0 {
		return q - 1
	}
	return q
}

// edge is the first timestamp of bucket b: from + ceil(b * width / buckets).
fn edge(from_ts i64, width i64, buckets int, b int) i64 {
	return from_ts + (i64(b) * width + i64(buckets) - 1) / i64(buckets)
}

// The ring only wraps once full, so head < ring.len whenever it is read.
fn (s &Series) at(i int) Sample {
	return s.ring[(s.head + i) % s.ring.len]
}

// last_ts is -1 when empty, which no valid timestamp can be below or equal to.
fn (s &Series) last_ts() i64 {
	return if s.ring.len == 0 { i64(-1) } else { s.at(s.ring.len - 1).ts }
}

// Timestamps are integers, so lower_bound(to + 1) is the end of an inclusive range.
fn (s &Series) lower_bound(t i64) int {
	mut lo := 0
	mut hi := s.ring.len
	for lo < hi {
		mid := lo + (hi - lo) / 2
		if s.at(mid).ts < t {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	return lo
}

fn (s &Series) check_sample(prev_ts i64, ts i64, value i64) ! {
	if ts < 0 || ts > max_ts {
		return error(err_ts)
	}
	if value < -max_value || value > max_value {
		return error(err_value)
	}
	if ts < prev_ts || (ts == prev_ts && !s.allow_equal_ts) {
		return error(err_order)
	}
}

fn (s &Series) check_query(from_ts i64, to_ts i64) ! {
	if !s.initialized {
		return error(err_uninit)
	}
	if from_ts < 0 || to_ts < from_ts || to_ts > max_ts {
		return error(err_range)
	}
}

// push appends one sample. `mut b := a` shares the ring at first, and every mutator
// builds a new ring instead of writing to it, so one copy never affects another.
pub fn (mut s Series) push(ts i64, value i64) ! {
	if !s.initialized {
		return error(err_uninit)
	}
	s.check_sample(s.last_ts(), ts, value)!
	sample := Sample{
		ts:    ts
		value: value
	}
	if s.ring.len < s.cap {
		mut grown := []Sample{cap: s.ring.len + 1}
		grown << s.ring
		grown << sample
		s.ring = grown
		return
	}
	mut next := s.ring.clone()
	next[s.head] = sample
	s.ring = next
	s.head = (s.head + 1) % s.cap
	s.dropped = sat_add(s.dropped, 1)
}

// push_batch validates every sample before changing anything. The oldest samples
// are evicted as by sequential pushes, and at most `capacity` samples are copied.
pub fn (mut s Series) push_batch(samples []Sample) ! {
	if !s.initialized {
		return error(err_uninit)
	}
	mut prev := s.last_ts()
	for smp in samples {
		s.check_sample(prev, smp.ts, smp.value)!
		prev = smp.ts
	}
	added := if samples.len < s.cap { samples.len } else { s.cap }
	kept := if s.ring.len < s.cap - added { s.ring.len } else { s.cap - added }
	mut next := []Sample{cap: kept + added}
	for i in s.ring.len - kept .. s.ring.len {
		next << s.at(i)
	}
	start := samples.len - added
	for i in 0 .. added {
		next << samples[start + i]
	}
	s.dropped = sat_add(s.dropped, u64(s.ring.len - kept) + u64(samples.len - added))
	s.ring = next
	s.head = 0
}

// clear drops all samples and the eviction counter but keeps the settings.
pub fn (mut s Series) clear() ! {
	if !s.initialized {
		return error(err_uninit)
	}
	s.ring = []Sample{}
	s.head = 0
	s.dropped = 0
}

// clone detaches the ring so ownership-checked callers can keep both values.
pub fn (s &Series) clone() Series {
	return Series{
		...s
		ring: s.ring.clone()
	}
}

// len is the number of retained samples.
pub fn (s &Series) len() int {
	return s.ring.len
}

// capacity is the configured ring size.
pub fn (s &Series) capacity() int {
	return s.cap
}

// dropped_count saturates at max_u64.
pub fn (s &Series) dropped_count() u64 {
	return s.dropped
}

// samples returns a detached copy ordered oldest to newest.
pub fn (s &Series) samples() []Sample {
	mut out := []Sample{cap: s.ring.len}
	out << s.ring[s.head..]
	out << s.ring[..s.head]
	return out
}

// range includes both ends. Queries need 0 <= from_ts <= to_ts <= max_ts.
pub fn (s &Series) range(from_ts i64, to_ts i64) ![]Sample {
	s.check_query(from_ts, to_ts)!
	lo := s.lower_bound(from_ts)
	hi := s.lower_bound(to_ts + 1)
	mut out := []Sample{cap: hi - lo}
	for i in lo .. hi {
		out << s.at(i)
	}
	return out
}

// summarize reports count 0 for an empty range. min and max are the earliest on ties.
pub fn (s &Series) summarize(from_ts i64, to_ts i64) !Summary {
	s.check_query(from_ts, to_ts)!
	lo := s.lower_bound(from_ts)
	hi := s.lower_bound(to_ts + 1)
	if hi == lo {
		return Summary{}
	}
	mut low := s.at(lo)
	mut high := low
	mut sum := i64(0)
	for i in lo .. hi {
		smp := s.at(i)
		if smp.value < low.value {
			low = smp
		}
		if smp.value > high.value {
			high = smp
		}
		sum += smp.value
	}
	return Summary{
		count:      hi - lo
		first:      s.at(lo)
		last:       s.at(hi - 1)
		min:        low
		max:        high
		sum:        sum
		mean_floor: floor_div(sum, i64(hi - lo))
	}
}

// cells groups the samples of [from_ts, to_ts] into non-empty buckets. The
// bucket of a timestamp is floor((ts - from) * buckets / (to - from + 1)).
fn (s &Series) cells(from_ts i64, to_ts i64, buckets int) ![]Cell {
	s.check_query(from_ts, to_ts)!
	if buckets < 1 || buckets > max_buckets_limit {
		return error(err_buckets)
	}
	width := to_ts - from_ts + 1
	lo := s.lower_bound(from_ts)
	hi := s.lower_bound(to_ts + 1)
	mut out := []Cell{}
	for i in lo .. hi {
		smp := s.at(i)
		b := int((smp.ts - from_ts) * i64(buckets) / width)
		if out.len == 0 || out[out.len - 1].index != b {
			out << Cell{
				index: b
				first: i
				last:  i
				low:   i
				high:  i
			}
			continue
		}
		k := out.len - 1
		out[k] = Cell{
			...out[k]
			last: i
			low:  if smp.value < s.at(out[k].low).value { i } else { out[k].low }
			high: if smp.value > s.at(out[k].high).value { i } else { out[k].high }
		}
	}
	return out
}

// downsample_m4 returns only non-empty buckets in ascending index order. Their
// lowest min and highest max are those of the retained samples in the range.
pub fn (s &Series) downsample_m4(from_ts i64, to_ts i64, buckets int) ![]Bucket {
	cells := s.cells(from_ts, to_ts, buckets)!
	width := to_ts - from_ts + 1
	mut out := []Bucket{cap: cells.len}
	for c in cells {
		out << Bucket{
			index:    c.index
			start_ts: edge(from_ts, width, buckets, c.index)
			end_ts:   edge(from_ts, width, buckets, c.index + 1) - 1
			count:    c.last - c.first + 1
			first:    s.at(c.first)
			min:      s.at(c.low)
			max:      s.at(c.high)
			last:     s.at(c.last)
		}
	}
	return out
}

// m4_points lists the M4 samples of each bucket in time order, each index once.
pub fn (s &Series) m4_points(from_ts i64, to_ts i64, buckets int) ![]Sample {
	cells := s.cells(from_ts, to_ts, buckets)!
	mut out := []Sample{cap: cells.len * 4}
	for c in cells {
		early := if c.low < c.high { c.low } else { c.high }
		late := if c.low < c.high { c.high } else { c.low }
		mut prev := -1
		for idx in [c.first, early, late, c.last] {
			if idx != prev {
				out << s.at(idx)
				prev = idx
			}
		}
	}
	return out
}
