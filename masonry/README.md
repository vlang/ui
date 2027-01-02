# masonry

Opt-in integer multi-column masonry card layout (`import ui.masonry`) with
deterministic geometry on 32-bit and 64-bit targets.

- `container_width`, `min_col_width`, and card height range from 1 to 1,000,000
  pixels, inclusive. `max_cols` and `col_span` range from 1 to 64. Gutters and
  padding range from 0 to 512 pixels. A `Wall` holds up to 4,096 cards and
  requires at least one pixel of width inside its padding.
- IDs contain 1 to 64 bytes of valid UTF-8. The validator rejects C0 and C1
  controls, DEL, the 25 Unicode `White_Space` code points, and the 12
  bidirectional controls.
- Errors use fixed ASCII messages and omit input values. Failed mutators leave
  the wall unchanged. `new` and `set_width` reject invalid options. `add`
  rejects invalid cards, duplicate IDs, and additions to a full wall.
  `update_height` rejects invalid IDs, invalid heights, and unknown IDs.
- On an initialized wall, `remove` returns `false` for an unknown valid ID and
  errors on an invalid ID. `clear` and `layout` succeed on initialized walls.
  The zero value `Wall{}` and JSON-decoded walls are uninitialized because all
  fields are skipped during JSON decoding. For these walls, `len()` returns
  zero and every other method returns `masonry: wall not initialized`.
- `visible_in_y(top, bottom)` returns cards overlapping `[top, bottom)` in
  layout order. Equal bounds return an empty array and reversed bounds return
  an error. `hit_test(x, y)` returns `masonry: no card at point` on a miss.
- The layout uses the largest column count up to `max_cols` that fits the
  minimum column widths, gutters, and padding. If the minimum width cannot
  fit, the layout uses one narrower column. It distributes leftover pixels to
  the first columns, one pixel each. Cards go to the shortest span of columns,
  choosing the leftmost span on ties. `y` and `content_height` are `i64`.
- With V value semantics, `mut b := a` initially shares the card array. The
  `add`, `update_height`, and `remove` methods edit a clone in O(n) time.
  `clear` installs an empty array and `set_width` changes only the options in
  O(1) time. Changes to either copy are independent. `layout`, `visible_in_y`,
  and `hit_test` recompute the layout on each call in
  O(columns + n * columns * span) time.

```v
module main

import ui.masonry

fn main() {
	mut w := masonry.new(masonry.Options{
		container_width: 320
		min_col_width:   100
		col_gutter:      10
	})!
	w.add(masonry.Card{ id: 'a', height: 50 })!
	w.add(masonry.Card{ id: 'b', height: 30, col_span: 2 })!
	l := w.layout()!
	if l.col_count != 3 || l.placements[1].col != 1 || l.placements[1].width != 210 {
		panic('unexpected layout')
	}
	if w.hit_test(110, 0)! != 'b' || w.hit_test(0, 49)! != 'a' {
		panic('unexpected hit')
	}
	if w.visible_in_y(40, 60)!.len != 1 {
		panic('unexpected visible range')
	}
}
```
