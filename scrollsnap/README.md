# scrollsnap

Opt-in pure-integer 1D scroll-snap resolver (no floats) for carousels, pagers and wheel/touch containers.

- Inclusive bounds: `viewport_size` 1 through 1000000000, `content_size` 0 through 1000000000000, `proximity_px` 0 through 1000000000, `max_items` 1 through 8192 (default 1024); paddings are 0 or more with `pad_start + pad_end < viewport_size`. Items need `offset >= 0`, `size >= 1`, `offset + size <= content_size`, unique `id`, non-decreasing `offset`.
- Targets, with `eff = viewport_size - pad_start - pad_end` and truncating division: start `offset - pad_start`; center `offset + size/2 - pad_start - eff/2`; end `offset + size - (viewport_size - pad_end)`; each clamped to 0 through `max_scroll = max(content_size - viewport_size, 0)`, both included.
- `snap_nearest` clamps `pos`; ties go to the smaller target, then the lower index; under `.proximity` it snaps only if the gap is `<= proximity_px`. Otherwise `snapped` is false, `item_index` and `item_id` are -1 and `target_pos` is the clamped position.
- `snap_fling` clamps `start_pos + delta` overflow-free and stops at the first `always_stop` target strictly between the clamped start and the end (whatever the strictness; the lower index on a tie), else settles nearest; `step_next`/`step_prev` take the nearest target strictly beyond the clamped `pos` (ignoring proximity), else settle nearest.
- Errors: `new`, `set_items`, `set_viewport`, `clear` and the snap queries return fixed ASCII errors that never echo input, and a failed mutator changes nothing. A zero-value or JSON-decoded `Track` (every field private and `@[skip]`) is uninitialized: `set_items`, `set_viewport`, `clear`, `snap_nearest`, `snap_fling`, `step_next` and `step_prev` return `scrollsnap: track not initialized`, while `len()`, `max_scroll()` and `snap_positions()` give 0, 0 and empty.
- Copy-on-write: `mut b := a` shares slice storage at first (a program built with `-ownership` moves `a` instead); every mutator builds or clones the affected slices before writing, so editing either side leaves the other unchanged. The snap queries run in O(n) without allocating on an initialized track; `set_items` is O(n) (map for ids); `snap_positions` copies O(n).

```v
module main

import ui.scrollsnap

fn main() {
	mut t := scrollsnap.new(viewport_size: 100, content_size: 1000) or { panic('new') }
	t.set_items([scrollsnap.Item{ id: 1, offset: 0, size: 100 },
		scrollsnap.Item{ id: 2, offset: 300, size: 100, align: .center, always_stop: true }]) or { panic('items') }
	near := t.snap_nearest(260) or { panic('nearest') }
	if !near.snapped || near.item_id != 2 || near.target_pos != 300 { panic('nearest wrong') }
	fling := t.snap_fling(0, 800) or { panic('fling') }
	if fling.item_index != 1 || fling.target_pos != 300 { panic('fling wrong') }
	_ = scrollsnap.Track{}.step_next(0) or { return } // zero value fails closed
	panic('zero value accepted')
}
```
