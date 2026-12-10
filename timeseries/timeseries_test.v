module timeseries

import x.json2

struct Rng {
mut:
	state u64
}

fn (mut r Rng) next() u64 {
	r.state = r.state * 6364136223846793005 + 1442695040888963407
	return r.state >> 33
}

fn (mut r Rng) below(n int) int {
	return int(r.next() % u64(n))
}

fn mk(capacity int) Series {
	return new(Options{ capacity: capacity }) or { panic(err) }
}

fn mk_strict(capacity int) Series {
	return new(Options{ capacity: capacity, allow_equal_timestamps: false }) or { panic(err) }
}

fn sm(ts i64, value i64) Sample {
	return Sample{
		ts:    ts
		value: value
	}
}

fn fill(mut s Series, n int) {
	for i in 0 .. n {
		s.push(i64(i), i64(i) * 10) or { panic(err) }
	}
}

fn tss(samples []Sample) []i64 {
	mut out := []i64{}
	for x in samples {
		out << x.ts
	}
	return out
}

fn test_new_validates_capacity() {
	d := new(Options{}) or { panic(err) }
	assert d.capacity() == default_capacity
	assert d.len() == 0
	assert d.dropped_count() == 0
	assert max_capacity_limit == 65536
	assert default_capacity == 4096
	assert max_buckets_limit == 4096
	one := new(Options{ capacity: 1 }) or { panic(err) }
	assert one.capacity() == 1
	top := new(Options{ capacity: max_capacity_limit }) or { panic(err) }
	assert top.capacity() == 65536
	for bad in [0, -1, max_capacity_limit + 1, min_int, max_int] {
		if _ := new(Options{ capacity: bad }) {
			assert false
		} else {
			assert err.msg() == 'timeseries: invalid capacity'
		}
	}
}

const uninit_msg = 'timeseries: not initialized'

// op_errors runs every fallible operation and collects the error texts, so a
// missing error shows up as a shorter list.
fn op_errors(s Series) []string {
	mut c := s
	mut out := []string{}
	c.push(1, 1) or { out << err.msg() }
	c.push_batch([sm(1, 1)]) or { out << err.msg() }
	c.clear() or { out << err.msg() }
	_ := s.range(0, 1) or {
		out << err.msg()
		[]Sample{}
	}
	_ := s.summarize(0, 1) or {
		out << err.msg()
		Summary{}
	}
	_ := s.downsample_m4(0, 1, 1) or {
		out << err.msg()
		[]Bucket{}
	}
	_ := s.m4_points(0, 1, 1) or {
		out << err.msg()
		[]Sample{}
	}
	return out
}

fn assert_dead(s Series) {
	errs := op_errors(s)
	assert errs == [uninit_msg, uninit_msg, uninit_msg, uninit_msg, uninit_msg, uninit_msg, uninit_msg]
	assert s.len() == 0
	assert s.capacity() == 0
	assert s.dropped_count() == 0
	assert s.samples().len == 0
}

fn test_zero_series_fails_closed() {
	assert_dead(Series{})
}

fn test_forged_json_fails_closed() {
	mut decoded := 0
	for text in ['{}', '{"initialized":true}',
		'{"initialized":true,"cap":4,"ring":[{"ts":1,"value":2}]}',
		'{"cap":3,"allow_equal_ts":true,"head":1,"dropped":7}', '[1,2]'] {
		s := json2.decode[Series](text) or { continue }
		decoded++
		assert s == Series{}
		assert_dead(s)
	}
	// All four objects must decode, or the checks in the loop skipped some forged fields.
	assert decoded == 4
}

fn test_push_validates_inputs_atomically() {
	mut s := mk(4)
	s.push(5, 7) or { panic(err) }
	before := s.samples()
	for ts in [i64(-1), max_ts + 1, min_i64, max_i64] {
		s.push(ts, 1) or {
			assert err.msg() == 'timeseries: invalid timestamp'
			assert s.samples() == before
			continue
		}
		assert false
	}
	for v in [max_value + 1, -max_value - 1, min_i64, max_i64] {
		s.push(6, v) or {
			assert err.msg() == 'timeseries: invalid value'
			assert s.samples() == before
			continue
		}
		assert false
	}
	s.push(4, 1) or {
		assert err.msg() == 'timeseries: timestamp out of order'
		assert s.samples() == before
		assert s.dropped_count() == 0
		// Without samples there is no earlier timestamp whose order check could refuse -1.
		mut empty := mk(4)
		empty.push(-1, 1) or {
			assert err.msg() == 'timeseries: invalid timestamp'
			assert empty.len() == 0
			return
		}
		assert false
		return
	}
	assert false
}

fn test_push_accepts_exact_bounds() {
	mut s := mk(4)
	s.push(0, -max_value) or { panic(err) }
	s.push(max_ts, max_value) or { panic(err) }
	assert s.samples() == [sm(0, -max_value), sm(max_ts, max_value)]
	assert max_value == 1_000_000_000_000
	assert max_ts == 1_000_000_000_000_000
	mut t := mk(2)
	t.push(max_ts, 0) or { panic(err) }
	t.push(max_ts, 1) or { panic(err) }
	assert t.len() == 2
}

fn test_equal_timestamps_policy() {
	mut loose := mk(8)
	loose.push(3, 1) or { panic(err) }
	loose.push(3, 2) or { panic(err) }
	assert loose.len() == 2
	mut strict := mk_strict(8)
	strict.push(0, 1) or { panic(err) }
	strict.push(1, 1) or { panic(err) }
	assert strict.len() == 2
	assert strict.len() < strict.capacity()
	strict.push(1, 2) or {
		assert err.msg() == 'timeseries: timestamp out of order'
		strict.push_batch([sm(2, 1), sm(2, 2)]) or {
			assert err.msg() == 'timeseries: timestamp out of order'
			assert strict.samples() == [sm(0, 1), sm(1, 1)]
			return
		}
		assert false
		return
	}
	assert false
}

fn test_ring_wrap_evicts_oldest() {
	mut s := mk(3)
	fill(mut s, 3)
	assert s.dropped_count() == 0
	assert s.len() == 3
	for i in 3 .. 8 {
		s.push(i64(i), i64(i) * 10) or { panic(err) }
	}
	assert s.len() == 3
	assert s.dropped_count() == 5
	assert s.samples() == [sm(5, 50), sm(6, 60), sm(7, 70)]
	all := s.range(0, 100) or { panic(err) }
	assert all == [sm(5, 50), sm(6, 60), sm(7, 70)]
	one := s.range(6, 6) or { panic(err) }
	assert one == [sm(6, 60)]
}

fn test_push_batch_is_atomic() {
	mut s := mk(4)
	s.push_batch([sm(1, 1), sm(2, 2)]) or { panic(err) }
	before := s.samples()
	cases := [
		[sm(3, 1), sm(2, 1)],
		[sm(3, 1), sm(4, -max_value - 1)],
		[sm(3, 1), sm(max_ts + 1, 0)],
		[sm(1, 1)],
		[sm(3, 1), sm(4, 1), sm(-1, 0)],
	]
	msgs := ['timeseries: timestamp out of order', 'timeseries: invalid value',
		'timeseries: invalid timestamp', 'timeseries: timestamp out of order',
		'timeseries: invalid timestamp']
	for i, c in cases {
		s.push_batch(c) or {
			assert err.msg() == msgs[i]
			assert s.samples() == before
			assert s.dropped_count() == 0
			assert s.len() == 2
			continue
		}
		assert false
	}
	s.push_batch([]Sample{}) or { panic(err) }
	assert s.samples() == before
	s.push_batch([sm(2, 9), sm(2, 8)]) or { panic(err) }
	assert s.len() == 4
}

fn test_push_batch_overflow_and_wrap() {
	mut s := mk(3)
	s.push_batch([sm(1, 1), sm(2, 2), sm(3, 3), sm(4, 4), sm(5, 5)]) or { panic(err) }
	assert s.samples() == [sm(3, 3), sm(4, 4), sm(5, 5)]
	assert s.dropped_count() == 2
	s.push(6, 6) or { panic(err) }
	s.push_batch([sm(7, 7)]) or { panic(err) }
	assert s.samples() == [sm(5, 5), sm(6, 6), sm(7, 7)]
	assert s.dropped_count() == 4
	all := s.range(5, 7) or { panic(err) }
	assert all == s.samples()
}

fn test_push_batch_keeps_newest_for_every_length() {
	// A capacity of 4 that holds 0, 2 or 4 samples, or has wrapped after 6, gets batches that
	// fit, evict, fill the whole ring and are longer than it.
	for held in [0, 2, 4, 6] {
		for added in 0 .. 10 {
			mut s := mk(4)
			fill(mut s, held)
			mut batch := []Sample{}
			for i in held .. held + added {
				batch << sm(i64(i), i64(i) * 10)
			}
			s.push_batch(batch) or { panic(err) }
			total := held + added
			oldest := if total > 4 { total - 4 } else { 0 }
			mut want := []Sample{}
			for i in oldest .. total {
				want << sm(i64(i), i64(i) * 10)
			}
			assert s.samples() == want
			assert s.dropped_count() == u64(oldest)
			// The ring is a copy, also when all of it came from the batch.
			for i in 0 .. batch.len {
				batch[i] = sm(99, 99)
			}
			assert s.samples() == want
		}
	}
}

fn test_copy_on_write_isolation() {
	mut a := mk(3)
	fill(mut a, 2)
	mut p := a
	mut q := a
	p.push(10, 1) or { panic(err) }
	q.push(11, 2) or { panic(err) }
	assert a.samples() == [sm(0, 0), sm(1, 10)]
	assert p.samples() == [sm(0, 0), sm(1, 10), sm(10, 1)]
	assert q.samples() == [sm(0, 0), sm(1, 10), sm(11, 2)]
	// Three samples in eight slots: an array grown by doubling has a spare slot here,
	// which both copies would write if push appended in place.
	mut g := mk(8)
	fill(mut g, 3)
	mut gp := g
	mut gq := g
	gp.push(10, 1) or { panic(err) }
	gq.push(11, 2) or { panic(err) }
	assert g.samples() == [sm(0, 0), sm(1, 10), sm(2, 20)]
	assert gp.samples() == [sm(0, 0), sm(1, 10), sm(2, 20), sm(10, 1)]
	assert gq.samples() == [sm(0, 0), sm(1, 10), sm(2, 20), sm(11, 2)]
	mut full := mk(3)
	fill(mut full, 5)
	mut fp := full
	mut fq := full
	fp.push(20, 1) or { panic(err) }
	fq.push(21, 2) or { panic(err) }
	assert full.samples() == [sm(2, 20), sm(3, 30), sm(4, 40)]
	assert fp.samples() == [sm(3, 30), sm(4, 40), sm(20, 1)]
	assert fq.samples() == [sm(3, 30), sm(4, 40), sm(21, 2)]
	assert full.dropped_count() == 2
	assert fp.dropped_count() == 3
	// A clone owns its ring storage so it can outlive the original in ownership mode.
	mut snapshot := full.clone()
	assert snapshot.samples() == full.samples()
	assert snapshot.capacity() == full.capacity()
	assert snapshot.dropped_count() == full.dropped_count()
	snapshot.ring[snapshot.head] = sm(2, -20)
	assert snapshot.samples()[0] == sm(2, -20)
	assert full.samples()[0] == sm(2, 20)
	mut bp := a
	mut bq := a
	bp.push_batch([sm(30, 1)]) or { panic(err) }
	bq.push_batch([sm(31, 2)]) or { panic(err) }
	assert a.len() == 2
	assert bp.samples().last() == sm(30, 1)
	assert bq.samples().last() == sm(31, 2)
	mut c := full
	c.clear() or { panic(err) }
	assert c.len() == 0
	assert full.len() == 3
	assert full.dropped_count() == 2
	mut d := a
	mut e := a
	d.clear() or { panic(err) }
	e.push(40, 4) or { panic(err) }
	assert a.samples() == [sm(0, 0), sm(1, 10)]
	assert d.len() == 0
	assert e.samples() == [sm(0, 0), sm(1, 10), sm(40, 4)]
}

fn test_samples_and_range_are_detached() {
	// Four samples in three slots wrap the ring. Three in four do not, so the stored array is
	// already in order and returning it or a slice of it would look right.
	for c in [[3, 4], [4, 3]] {
		mut s := mk(c[0])
		fill(mut s, c[1])
		assert (s.head == 0) == (c[1] < c[0])
		oldest := i64(c[1] - 3)
		want := [sm(oldest, oldest * 10), sm(oldest + 1, oldest * 10 + 10),
			sm(oldest + 2, oldest * 10 + 20)]
		mut out := s.samples()
		assert out == want
		out[0] = sm(99, 99)
		assert s.samples() == want
		mut r := s.range(0, 10) or { panic(err) }
		assert r == want
		r[0] = sm(98, 98)
		assert s.samples() == want
	}
}

fn test_clear_keeps_capacity_and_policy() {
	mut s := mk_strict(3)
	fill(mut s, 5)
	assert s.dropped_count() == 2
	s.clear() or { panic(err) }
	assert s.len() == 0
	assert s.capacity() == 3
	assert s.dropped_count() == 0
	assert s.samples().len == 0
	s.push(0, 1) or { panic(err) }
	s.push(0, 2) or {
		assert err.msg() == 'timeseries: timestamp out of order'
		fill_more(mut s)
		return
	}
	assert false
}

fn fill_more(mut s Series) {
	s.push(1, 1) or { panic(err) }
	s.push(2, 2) or { panic(err) }
	assert s.len() == 3
	assert s.dropped_count() == 0
	s.push(3, 3) or { panic(err) }
	assert s.len() == 3
	assert s.dropped_count() == 1
	assert s.samples() == [sm(1, 1), sm(2, 2), sm(3, 3)]
	s.push(2, 0) or {
		assert err.msg() == 'timeseries: timestamp out of order'
		return
	}
	assert false
}

fn test_dropped_count_saturates() {
	mut s := mk(1)
	s.push(0, 0) or { panic(err) }
	s.dropped = max_u64 - 1
	s.push(1, 0) or { panic(err) }
	assert s.dropped_count() == max_u64
	s.push(2, 0) or { panic(err) }
	assert s.dropped_count() == max_u64
	s.push_batch([sm(3, 0), sm(4, 0)]) or { panic(err) }
	assert s.dropped_count() == max_u64
	s.dropped = max_u64 - 1
	s.push_batch([sm(4, 0), sm(4, 1)]) or { panic(err) }
	assert s.dropped_count() == max_u64
	s.dropped = 5
	s.push_batch([sm(5, 0), sm(6, 0)]) or { panic(err) }
	assert s.dropped_count() == 7
}

fn test_range_is_inclusive_and_validated() {
	mut s := mk(8)
	for t in [i64(2), 4, 4, 4, 6, 9] {
		s.push(t, t * 2) or { panic(err) }
	}
	spans := [[i64(4), 4], [i64(2), 6], [i64(3), 5], [i64(0), max_ts], [i64(9), 9]]
	wants := [[i64(4), 4, 4], [i64(2), 4, 4, 4, 6], [i64(4), 4, 4], [i64(2), 4, 4, 4, 6, 9], [i64(9)]]
	for i, p in spans {
		got := s.range(p[0], p[1]) or { panic(err) }
		assert tss(got) == wants[i]
	}
	for p in [[i64(10), 20], [i64(7), 8], [i64(0), 1]] {
		got := s.range(p[0], p[1]) or { panic(err) }
		assert got == []Sample{}
	}
	pairs := [[i64(-1), 5], [i64(5), 4], [i64(0), max_ts + 1], [min_i64, 0], [i64(0), max_i64]]
	for p in pairs {
		s.range(p[0], p[1]) or {
			assert err.msg() == 'timeseries: invalid range'
			continue
		}
		assert false
	}
}

fn test_summarize_exact() {
	mut s := mk(8)
	for i, v in [i64(5), -3, 5, -3, 0] {
		s.push(i64(i), v) or { panic(err) }
	}
	m := s.summarize(0, 4) or { panic(err) }
	assert m.count == 5
	assert m.first == sm(0, 5)
	assert m.last == sm(4, 0)
	assert m.min == sm(1, -3)
	assert m.max == sm(0, 5)
	assert m.sum == 4
	assert m.mean_floor == 0
	n := s.summarize(1, 1) or { panic(err) }
	assert n.count == 1
	assert n.sum == -3
	assert n.mean_floor == -3
	e := s.summarize(100, 200) or { panic(err) }
	assert e == Summary{}
	mut msg := ''
	_ := s.summarize(5, 4) or {
		msg = err.msg()
		Summary{}
	}
	assert msg == 'timeseries: invalid range'
}

fn test_mean_floor_rounds_down_for_negative_sums() {
	mut s := mk(8)
	for i, v in [i64(-3), -4] {
		s.push(i64(i), v) or { panic(err) }
	}
	m := s.summarize(0, 1) or { panic(err) }
	assert m.sum == -7
	assert m.mean_floor == -4
	mut t := mk(8)
	for i, v in [i64(-3), -3, 0] {
		t.push(i64(i), v) or { panic(err) }
	}
	inexact := t.summarize(0, 2) or { panic(err) }
	assert inexact.mean_floor == -2
	exact := t.summarize(0, 1) or { panic(err) }
	assert exact.mean_floor == -3
	mut u := mk(8)
	for i, v in [i64(7), 0] {
		u.push(i64(i), v) or { panic(err) }
	}
	positive := u.summarize(0, 1) or { panic(err) }
	assert positive.mean_floor == 3
	assert floor_div(-1, 3) == -1
	assert floor_div(1, 3) == 0
	assert floor_div(-6, 3) == -2
}

fn test_summarize_never_overflows() {
	mut s := mk(max_capacity_limit)
	mut batch := []Sample{cap: max_capacity_limit}
	for i in 0 .. max_capacity_limit {
		batch << sm(i64(i), max_value)
	}
	s.push_batch(batch) or { panic(err) }
	m := s.summarize(0, 100000) or { panic(err) }
	assert m.count == 65536
	assert m.sum == 65536 * max_value
	assert m.mean_floor == max_value
	mut t := mk(max_capacity_limit)
	mut neg := []Sample{cap: max_capacity_limit}
	for i in 0 .. max_capacity_limit {
		neg << sm(i64(i), -max_value)
	}
	t.push_batch(neg) or { panic(err) }
	n := t.summarize(0, 100000) or { panic(err) }
	assert n.sum == -65536 * max_value
	assert n.mean_floor == -max_value
}

fn test_downsample_buckets_are_exact() {
	mut s := mk(16)
	for x in [sm(10, 2), sm(11, 5), sm(12, 1), sm(20, -4), sm(21, 9), sm(29, 3), sm(30, 100)] {
		s.push(x.ts, x.value) or { panic(err) }
	}
	b := s.downsample_m4(10, 29, 4) or { panic(err) }
	assert b.len == 3
	assert b[0] == Bucket{
		index:    0
		start_ts: 10
		end_ts:   14
		count:    3
		first:    sm(10, 2)
		min:      sm(12, 1)
		max:      sm(11, 5)
		last:     sm(12, 1)
	}
	assert b[1] == Bucket{
		index:    2
		start_ts: 20
		end_ts:   24
		count:    2
		first:    sm(20, -4)
		min:      sm(20, -4)
		max:      sm(21, 9)
		last:     sm(21, 9)
	}
	assert b[2] == Bucket{
		index:    3
		start_ts: 25
		end_ts:   29
		count:    1
		first:    sm(29, 3)
		min:      sm(29, 3)
		max:      sm(29, 3)
		last:     sm(29, 3)
	}
}

fn test_downsample_single_instant_and_sparse_buckets() {
	mut s := mk(8)
	for v in [i64(1), 3, 2] {
		s.push(5, v) or { panic(err) }
	}
	one := s.downsample_m4(5, 5, 4) or { panic(err) }
	assert one == [
		Bucket{
			index:    0
			start_ts: 5
			end_ts:   5
			count:    3
			first:    sm(5, 1)
			min:      sm(5, 1)
			max:      sm(5, 3)
			last:     sm(5, 2)
		},
	]
	mut t := mk(8)
	t.push(0, 7) or { panic(err) }
	t.push(1, 8) or { panic(err) }
	two := t.downsample_m4(0, 1, 4) or { panic(err) }
	assert two.len == 2
	assert [two[0].index, two[1].index] == [0, 2]
	assert [two[0].start_ts, two[0].end_ts, two[1].start_ts, two[1].end_ts] == [
		i64(0),
		0,
		1,
		1,
	]
	no_buckets := t.downsample_m4(2, 9, 3) or { panic(err) }
	assert no_buckets.len == 0
	no_points := t.m4_points(2, 9, 3) or { panic(err) }
	assert no_points.len == 0
}

fn test_downsample_never_overflows_at_max_ts() {
	mut s := mk(8)
	s.push(0, 1) or { panic(err) }
	s.push(max_ts - 1, 2) or { panic(err) }
	s.push(max_ts, 3) or { panic(err) }
	b := s.downsample_m4(0, max_ts, max_buckets_limit) or { panic(err) }
	assert b.len == 2
	assert b[0].index == 0
	assert b[0].count == 1
	assert b[1].index == 4095
	assert b[1].count == 2
	assert b[1].end_ts == max_ts
	assert b[1].first == sm(max_ts - 1, 2)
	assert b[1].last == sm(max_ts, 3)
	assert b[1].start_ts == 999_755_859_375_001
	pts := s.m4_points(0, max_ts, 1) or { panic(err) }
	assert pts == [sm(0, 1), sm(max_ts, 3)]
	late := s.downsample_m4(max_ts - 1, max_ts, 4) or { panic(err) }
	assert late.len == 2
	assert late[0].start_ts == max_ts - 1
	assert late[1].end_ts == max_ts
}

// query_errors returns the error texts of the four read queries.
fn query_errors(s Series, from_ts i64, to_ts i64, buckets int) []string {
	mut out := []string{}
	_ := s.range(from_ts, to_ts) or {
		out << err.msg()
		[]Sample{}
	}
	_ := s.summarize(from_ts, to_ts) or {
		out << err.msg()
		Summary{}
	}
	_ := s.downsample_m4(from_ts, to_ts, buckets) or {
		out << err.msg()
		[]Bucket{}
	}
	_ := s.m4_points(from_ts, to_ts, buckets) or {
		out << err.msg()
		[]Sample{}
	}
	return out
}

fn test_bucket_arguments_are_validated() {
	mut s := mk(4)
	fill(mut s, 3)
	bad_msg := 'timeseries: invalid bucket count'
	for bad in [0, -1, max_buckets_limit + 1, min_int, max_int] {
		errs := query_errors(s, 0, 2, bad)
		assert errs == [bad_msg, bad_msg]
	}
	one := s.downsample_m4(0, 2, 1) or { panic(err) }
	assert one.len == 1
	most := s.downsample_m4(0, 2, max_buckets_limit) or { panic(err) }
	assert most.len == 3
	pts := s.m4_points(0, 2, max_buckets_limit) or { panic(err) }
	assert pts.len == 3
	range_msg := 'timeseries: invalid range'
	for p in [[i64(-1), 2], [i64(3), 2], [i64(0), max_ts + 1]] {
		errs := query_errors(s, p[0], p[1], 1)
		assert errs == [range_msg, range_msg, range_msg, range_msg]
	}
}

fn pts_of(values []i64) []Sample {
	mut s := mk(16)
	for i, v in values {
		s.push(i64(i), v) or { panic(err) }
	}
	return s.m4_points(0, i64(values.len), 1) or { panic(err) }
}

fn test_m4_points_deduplicate_by_index() {
	values := [[i64(5)], [i64(5), 1], [i64(5), 1, 9, 3], [i64(1), 5, 9], [i64(9), 1, 1, 9],
		[i64(4), 4, 4], [i64(9), 1, 5], [i64(2), 8, 1, 3], [i64(2), 0, 9, 3, 4]]
	wants := [
		[sm(0, 5)],
		[sm(0, 5), sm(1, 1)],
		[sm(0, 5), sm(1, 1), sm(2, 9), sm(3, 3)],
		[sm(0, 1), sm(2, 9)],
		[sm(0, 9), sm(1, 1), sm(3, 9)],
		[sm(0, 4), sm(2, 4)],
		[sm(0, 9), sm(1, 1), sm(2, 5)],
		[sm(0, 2), sm(1, 8), sm(2, 1), sm(3, 3)],
		[sm(0, 2), sm(1, 0), sm(2, 9), sm(4, 4)],
	]
	for i, v in values {
		got := pts_of(v)
		assert got == wants[i]
	}
	// Two samples with the same timestamp and value are still two samples.
	mut s := mk(4)
	s.push(5, 4) or { panic(err) }
	s.push(5, 4) or { panic(err) }
	twins := s.m4_points(5, 5, 1) or { panic(err) }
	assert twins.len == 2
	assert twins == [sm(5, 4), sm(5, 4)]
}

fn test_m4_points_keep_first_and_last_of_every_bucket() {
	// In each bucket the first, highest, lowest and last sample are four different ones.
	mut s := mk(16)
	for i, v in [i64(5), 9, 1, 6, 5, 9, 1, 6, 5, 9, 1, 6] {
		s.push(i64(i), v) or { panic(err) }
	}
	pts := s.m4_points(0, 11, 3) or { panic(err) }
	assert pts.len == 12
	assert pts == s.samples()
}

fn test_m4_points_per_bucket_and_order() {
	mut s := mk(32)
	for i in 0 .. 20 {
		s.push(i64(i), if i % 5 == 2 { i64(100 + i) } else { i64(i) }) or { panic(err) }
	}
	pts := s.m4_points(0, 19, 4) or { panic(err) }
	assert pts.len <= 16
	for i in 1 .. pts.len {
		assert pts[i - 1].ts < pts[i].ts
	}
	b := s.downsample_m4(0, 19, 4) or { panic(err) }
	assert b.len == 4
	for k, x in b {
		assert x.index == k
		assert x.start_ts == i64(k) * 5
		assert x.end_ts == i64(k) * 5 + 4
		assert x.count == 5
	}
}

struct Naive {
mut:
	items   []Sample
	cap     int
	dropped int
	equal   bool
}

fn (n Naive) ok(prev i64, x Sample) bool {
	return x.ts >= 0 && x.ts <= max_ts && x.value >= -max_value && x.value <= max_value
		&& (x.ts > prev || (x.ts == prev && n.equal))
}

fn (mut n Naive) push(x Sample) bool {
	prev := if n.items.len > 0 { n.items.last().ts } else { i64(-1) }
	if !n.ok(prev, x) {
		return false
	}
	n.items << x
	if n.items.len > n.cap {
		n.items.delete(0)
		n.dropped++
	}
	return true
}

fn (mut n Naive) push_batch(xs []Sample) bool {
	mut trial := Naive{
		items:   n.items.clone()
		cap:     n.cap
		dropped: n.dropped
		equal:   n.equal
	}
	for x in xs {
		if !trial.push(x) {
			return false
		}
	}
	n.items = trial.items.clone()
	n.dropped = trial.dropped
	return true
}

fn (n Naive) within(from_ts i64, to_ts i64) []Sample {
	mut out := []Sample{}
	for x in n.items {
		if x.ts >= from_ts && x.ts <= to_ts {
			out << x
		}
	}
	return out
}

fn naive_bucket(from_ts i64, to_ts i64, buckets int, ts i64) int {
	return int((ts - from_ts) * i64(buckets) / (to_ts - from_ts + 1))
}

fn naive_buckets(xs []Sample, from_ts i64, to_ts i64, buckets int) []Bucket {
	mut out := []Bucket{}
	for x in xs {
		b := naive_bucket(from_ts, to_ts, buckets, x.ts)
		if out.len == 0 || out.last().index != b {
			mut lo := to_ts
			mut hi := from_ts
			for t := from_ts; t <= to_ts; t++ {
				if naive_bucket(from_ts, to_ts, buckets, t) == b {
					lo = if t < lo { t } else { lo }
					hi = if t > hi { t } else { hi }
				}
			}
			out << Bucket{
				index:    b
				start_ts: lo
				end_ts:   hi
				count:    1
				first:    x
				min:      x
				max:      x
				last:     x
			}
			continue
		}
		prev := out.last()
		out[out.len - 1] = Bucket{
			...prev
			count: prev.count + 1
			min:   if x.value < prev.min.value { x } else { prev.min }
			max:   if x.value > prev.max.value { x } else { prev.max }
			last:  x
		}
	}
	return out
}

// naive_points looks at each bucket on its own and lists every sample that has one of the
// four roles, in the order of the samples, so it needs no rule for duplicates.
fn naive_points(xs []Sample, from_ts i64, to_ts i64, buckets int) []Sample {
	mut out := []Sample{}
	for b in 0 .. buckets {
		mut part := []Sample{}
		for x in xs {
			if naive_bucket(from_ts, to_ts, buckets, x.ts) == b {
				part << x
			}
		}
		mut low := 0
		mut high := 0
		for i, x in part {
			low = if x.value < part[low].value { i } else { low }
			high = if x.value > part[high].value { i } else { high }
		}
		for i, x in part {
			if i == 0 || i == low || i == high || i == part.len - 1 {
				out << x
			}
		}
	}
	return out
}

fn naive_summary(xs []Sample) Summary {
	if xs.len == 0 {
		return Summary{}
	}
	mut sum := i64(0)
	mut low := xs[0]
	mut high := xs[0]
	for x in xs {
		sum += x.value
		if x.value < low.value {
			low = x
		}
		if x.value > high.value {
			high = x
		}
	}
	mut mean := sum / i64(xs.len)
	for mean * i64(xs.len) > sum {
		mean--
	}
	return Summary{
		count:      xs.len
		first:      xs[0]
		last:       xs.last()
		min:        low
		max:        high
		sum:        sum
		mean_floor: mean
	}
}

fn random_sample(mut r Rng, prev i64) Sample {
	ts := match r.below(12) {
		0 { prev - i64(r.below(3)) }
		1 { i64(-1) }
		else { prev + i64(r.below(4)) }
	}
	value := match r.below(15) {
		0 { max_value }
		1 { -max_value }
		2 { max_value + 1 }
		3 { -max_value - 1 }
		else { i64(r.below(61)) - 30 }
	}
	return sm(if ts < 0 && r.below(2) == 0 { i64(0) } else { ts }, value)
}

fn test_seeded_oracle_matches_naive_model() {
	mut r := Rng{
		state: 90210
	}
	for equal in [true, false] {
		for cap in [1, 2, 5, 12, 40] {
			mut s := new(Options{ capacity: cap, allow_equal_timestamps: equal }) or { panic(err) }
			mut m := Naive{
				cap:   cap
				equal: equal
			}
			for _ in 0 .. 300 {
				prev := if m.items.len > 0 { m.items.last().ts } else { i64(0) }
				match r.below(10) {
					0, 1, 2, 3, 4 {
						x := random_sample(mut r, prev)
						mut failed := false
						s.push(x.ts, x.value) or { failed = true }
						accepted := m.push(x)
						assert failed == !accepted
					}
					5, 6 {
						n := r.below(8)
						mut xs := []Sample{}
						mut last := prev
						for _ in 0 .. n {
							x := random_sample(mut r, last)
							xs << x
							last = if x.ts > last { x.ts } else { last }
						}
						mut failed := false
						s.push_batch(xs) or { failed = true }
						accepted := m.push_batch(xs)
						assert failed == !accepted
					}
					7 {
						if r.below(6) == 0 {
							s.clear() or { panic(err) }
							m.items = []Sample{}
							m.dropped = 0
						}
					}
					else {}
				}
				assert s.samples() == m.items
				assert s.len() == m.items.len
				assert s.dropped_count() == u64(m.dropped)
				from_ts := if prev > 30 { prev - 30 + i64(r.below(35)) } else { i64(r.below(5)) }
				to_ts := from_ts + i64(r.below(40))
				want := m.within(from_ts, to_ts)
				in_range := s.range(from_ts, to_ts) or { panic(err) }
				assert in_range == want
				summary := s.summarize(from_ts, to_ts) or { panic(err) }
				assert summary == naive_summary(want)
				buckets := 1 + r.below(9)
				got := s.downsample_m4(from_ts, to_ts, buckets) or { panic(err) }
				assert got == naive_buckets(want, from_ts, to_ts, buckets)
				pts := s.m4_points(from_ts, to_ts, buckets) or { panic(err) }
				assert pts == naive_points(want, from_ts, to_ts, buckets)
			}
		}
	}
}

fn test_bucket_edges_are_exact_at_every_scale() {
	mut r := Rng{
		state: 4242
	}
	for iter in 0 .. 300 {
		from_ts := if iter % 3 == 0 { i64(0) } else { i64(r.below(1000)) }
		span := if iter % 2 == 0 {
			i64(r.below(5000))
		} else {
			max_ts - from_ts - i64(r.below(1000))
		}
		to_ts := from_ts + span
		buckets := 1 + r.below(max_buckets_limit)
		mut s := mk(64)
		for k in 0 .. 40 {
			s.push(from_ts + span * i64(k) / 39, i64(k)) or { panic(err) }
		}
		width := span + 1
		bks := s.downsample_m4(from_ts, to_ts, buckets) or { panic(err) }
		for b in bks {
			d0 := b.start_ts - from_ts
			d1 := b.end_ts - from_ts
			assert d0 * i64(buckets) >= i64(b.index) * width
			assert d1 * i64(buckets) < i64(b.index + 1) * width
			assert d0 == 0 || (d0 - 1) * i64(buckets) < i64(b.index) * width
			assert (d1 + 1) * i64(buckets) >= i64(b.index + 1) * width
			assert b.first.ts >= b.start_ts && b.last.ts <= b.end_ts
			assert b.count >= 1
		}
	}
}

fn spike_series(mut r Rng) (Series, i64, i64, int) {
	cap := 1 + r.below(64)
	mut s := mk(cap)
	n := r.below(200)
	mut ts := i64(r.below(5))
	for _ in 0 .. n {
		ts += i64(r.below(4))
		roll := r.below(20)
		v := if roll == 0 {
			max_value
		} else if roll == 1 {
			-max_value
		} else {
			i64(r.below(101)) - 50
		}
		s.push(ts, v) or { panic(err) }
	}
	from_ts := i64(r.below(int(ts) + 3))
	to_ts := from_ts + i64(r.below(int(ts) + 3))
	return s, from_ts, to_ts, 1 + r.below(24)
}

fn test_m4_preserves_spikes_over_seeded_series() {
	mut r := Rng{
		state: 20260101
	}
	mut nonempty := 0
	for _ in 0 .. 2000 {
		s, from_ts, to_ts, buckets := spike_series(mut r)
		raw := s.range(from_ts, to_ts) or { panic(err) }
		pts := s.m4_points(from_ts, to_ts, buckets) or { panic(err) }
		bks := s.downsample_m4(from_ts, to_ts, buckets) or { panic(err) }
		assert pts.len <= 4 * buckets
		if raw.len == 0 {
			assert pts.len == 0
			assert bks.len == 0
			continue
		}
		nonempty++
		mut low := raw[0].value
		mut high := raw[0].value
		for x in raw {
			low = if x.value < low { x.value } else { low }
			high = if x.value > high { x.value } else { high }
		}
		mut plow := pts[0].value
		mut phigh := pts[0].value
		for x in pts {
			plow = if x.value < plow { x.value } else { plow }
			phigh = if x.value > phigh { x.value } else { phigh }
		}
		assert plow == low
		assert phigh == high
		mut blow := bks[0].min.value
		mut bhigh := bks[0].max.value
		mut total := 0
		for b in bks {
			blow = if b.min.value < blow { b.min.value } else { blow }
			bhigh = if b.max.value > bhigh { b.max.value } else { bhigh }
			total += b.count
		}
		assert blow == low
		assert bhigh == high
		assert total == raw.len
		assert pts[0] == raw[0]
		assert pts.last() == raw.last()
		for i in 1 .. pts.len {
			assert pts[i - 1].ts <= pts[i].ts
		}
	}
	assert nonempty > 1000
}

fn test_error_text_is_fixed() {
	mut s := mk(4)
	s.push(5, 5) or { panic(err) }
	mut texts := []string{}
	s.push(-123456789, 1) or { texts << err.msg() }
	s.push(max_ts + 987654321, 1) or { texts << err.msg() }
	s.push(6, 987654321987654321) or { texts << err.msg() }
	s.push(4, 1) or { texts << err.msg() }
	s.push_batch([sm(6, 424242424242424242)]) or { texts << err.msg() }
	_ := s.range(31337, 7) or {
		texts << err.msg()
		[]Sample{}
	}
	_ := s.summarize(-31337, 7) or {
		texts << err.msg()
		Summary{}
	}
	_ := s.downsample_m4(0, 5, 515151) or {
		texts << err.msg()
		[]Bucket{}
	}
	_ := new(Options{ capacity: 616161 }) or {
		texts << err.msg()
		Series{}
	}
	assert texts == [
		'timeseries: invalid timestamp',
		'timeseries: invalid timestamp',
		'timeseries: invalid value',
		'timeseries: timestamp out of order',
		'timeseries: invalid value',
		'timeseries: invalid range',
		'timeseries: invalid range',
		'timeseries: invalid bucket count',
		'timeseries: invalid capacity',
	]
	for sentinel in ['123456789', '987654321', '424242', '31337', '515151', '616161'] {
		for msg in texts {
			assert !msg.contains(sentinel)
		}
	}
	assert s.samples() == [sm(5, 5)]
}
