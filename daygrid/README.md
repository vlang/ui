# `ui.daygrid`

Opt-in layout for the timed events of a day or week view (`import ui.daygrid`): side-by-side columns for events that overlap, pixel boxes, hit testing, conflicts, free time and snapping a drag to a time grid. It has no imports and no global state, computes in whole minutes and pixels with integers only, and draws nothing.

```v
import ui.daygrid

mut g := daygrid.new()!
g.add(daygrid.Event{ id: 'review', start_min: 540, end_min: 660 })!
g.add(daygrid.Event{ id: 'standup', start_min: 540, end_min: 570 })!
g.add(daygrid.Event{ id: 'call', start_min: 560, end_min: 600 })!
g.add(daygrid.Event{ id: 'lunch', start_min: 600, end_min: 630 })!
cols := g.layout(true).map('${it.id}:${it.col}+${it.col_span}/${it.total_cols}')
assert cols == ['review:0+1/3', 'standup:1+1/3', 'call:2+1/3', 'lunch:1+2/3']
vp := daygrid.Viewport{ width: 300, height: 600, view_start: 480, view_end: 720, col_gap: 6 }
lunch := g.place(vp, true)![3]
assert lunch.x == 102 && lunch.y == 300 && lunch.width == 198 && lunch.height == 75
assert g.event_at(150, 310, vp, true)!.event.id == 'lunch'
assert g.conflicts(590, 610, 'lunch')!.map(it.id) == ['review', 'call']
assert g.free_slots(480, 720, 30)!.map('${it.start_min}-${it.end_min}') == ['480-540', '660-720']
assert daygrid.snap_move(600, 30, 22, 15, 1440)! == daygrid.Slot{ start_min: 615, end_min: 645 }
```

- **Events**: `new` takes `horizon_min` 1 to 10080 minutes (1440 by default) and `max_events` 1 to 1024 (256 by default). An event covers `[start_min, end_min)` with `0 <= start_min < end_min <= horizon_min`, and the ranges given to `place`, `event_at`, `conflicts` and `free_slots` have the same bounds. Its id has 1 to 128 bytes of UTF-8 (RFC 3629) without control characters, the 12 bidi controls such as U+202E, or any of the 25 Unicode `White_Space` characters. `add` refuses a duplicate id and a full grid, and `update` an unknown id. `remove` returns false for an unknown id, and `clear` returns how many events it removed. A failed call changes nothing and its error does not repeat the id.
- **Columns**: `events`, `layout`, `place` and `conflicts` list events by `start_min`, then longest first, then id. Events that overlap, directly or through others, form a cluster. Each event takes the leftmost column whose last event ended by its start, so `total_cols` is the most events of the cluster that overlap at one minute. With `expand_spans`, `col_span` grows rightward while the next column holds no event that overlaps it.
- **Pixels**: `place` keeps the events that overlap `[view_start, view_end)` and clips them to it. Minute `m` maps to `y + (m - view_start) * height / (view_end - view_start)`, rounded down. A box is at least `min_height` tall and moves up to stay inside the viewport. `event_at` returns the last box in list order that holds the pixel. With `n = total_cols`, `col_gap` counts only while `col_gap * (n - 1) < width`. With `u` the width left after the gaps, column `c` runs from `x + c * u / n + c * col_gap` to `x + (c + 1) * u / n + c * col_gap`, each quotient rounded down. The last column ends at `x + width`, and a box can be 0 pixels wide when `u < n`.
- **Free time and snapping**: `conflicts` returns the events that overlap a range, without the one that a non-empty `exclude_id` names. `free_slots` returns the maximal gaps of at least `min_duration` minutes (1 to the length of the range) in `[range_start, range_end)`, and touching events leave no gap. `snap_move` rounds `start_min + delta_min` to the nearest multiple of `slot_min`, halves up, then clamps it into `[0, horizon_min - duration]`. `snap_resize` does the same with `end_min` and `[start_min + min_duration, horizon_min]`. Both fail unless the event fits a `horizon_min` of 1 to 10080, `slot_min` is 1 to `horizon_min` and, for `snap_resize`, `min_duration` is 1 to `horizon_min - start_min`. They first clamp `delta_min` to 20160 minutes (`2 * max_horizon_min`) either way, which never changes the result, so any `int` delta is safe whether `int` has 32 or 64 bits.
- **Limits and copies**: a `Viewport` has `x` and `y` within `max_pixel_coord` (1048576) of 0, `width` and `height` 1 to that bound, `col_gap` 0 to it and `min_height` 1 (the default) to `height`. Every change builds a new array, so after `mut b := a` a change to one never shows in the other, and `events` returns a copy. `Grid{}` and a grid decoded with `x.json2` fail in every call that returns an error, and `event`, `events`, `len` and `layout` give `none`, empty lists or 0.
