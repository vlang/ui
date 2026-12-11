# timeseries

Opt-in, import-free store for integer telemetry samples, with an M4 downsampler for charts and sparklines that draw many samples into a narrow width. Each bucket keeps its first, lowest, highest and last retained sample; evicted samples are not included.

`capacity` is 1 through `max_capacity_limit` (65,536) and `default_capacity` (4,096) if not set. Timestamps are `0` through `max_ts` and values `-max_value` through `max_value`, all inclusive. A timestamp must not be below the newest retained one, and may equal it unless `allow_equal_timestamps` is false. A full ring evicts its oldest sample and counts it in `dropped_count()`; `clear()` removes all samples and resets that count.

```v
import ui.timeseries

fn main() {
	mut s := timeseries.new(timeseries.Options{ capacity: 8 })!
	for i, v in [i64(3), 4, 90, 5, 6, -40, 7, 8, 9] {
		s.push(i64(i) * 10, v)!
	}
	assert s.len() == 8 && s.dropped_count() == 1
	sum := s.summarize(0, 100)!
	assert sum.count == 8 && sum.max.value == 90 && sum.min.value == -40
	pts := s.m4_points(0, 100, 2)!
	assert pts.len == 5
	assert pts[1].value == 90 && pts[2].value == -40
	buckets := s.downsample_m4(0, 100, 2)!
	assert buckets.len == 2 && buckets[0].count + buckets[1].count == 8
}
```

Queries need `0 <= from_ts <= to_ts <= max_ts` and include both ends; `downsample_m4` and `m4_points` also need 1 through `max_buckets_limit` (4,096) buckets. `summarize` returns `count == 0` for an empty range, and `mean_floor` is the exact floor of sum over count. On ties, the lowest and highest sample are the earliest ones. Only non-empty buckets are returned, and `m4_points` lists their samples in time order, with a sample that fills two roles listed once.

With standard V value semantics, `mut b := a` shares the ring at first. `push`, `push_batch` and `clear` build a new ring instead of writing to it, so editing one copy never affects another, and each push copies the samples held. In an ownership-checked program, use `mut b := a.clone()` to keep both values. A failed call changes nothing. `Series{}` and JSON-decoded values fail every call that can return an error, while `len`, `capacity` and `dropped_count` return 0 and `samples` returns an empty array.
