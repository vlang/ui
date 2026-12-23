# dashgrid
Opt-in 2D dashboard grid placer (`import ui.dashgrid`): integers only, no imports. Placed items never overlap.
- Bounds are "through" ranges, both ends included: `cols` 1 through 64, `max_rows` 1 through 1024, `max_items` 1 through 256 (defaults 12, 256, 128); `col` 0 through `cols - 1`, `row` 0 through `max_rows - 1`; `col + col_span <= cols`, `row + row_span <= max_rows`, spans at least 1. Ids are 1 through 64 bytes of strict UTF-8 with no C0, DEL or C1 control, none of the 25 Unicode White_Space characters and none of the 12 bidirectional controls (nothing else is checked, so this is not a full homoglyph defense). Metrics: `origin_x`, `origin_y` -1000000 through 1000000, `total_width` `cols` through 1000000, `row_height` 1 through 4096, `gap_x`, `gap_y` 0 through 256, and `(cols - 1) * gap_x < total_width`.
- Errors: a violated rule returns a fixed ASCII error that never echoes the input, and the grid stays unchanged. The zero `Grid`, and one decoded from JSON (every field is `@[skip]`), is uninitialized: every mutator, `item_by_id`, `layout` and `pixel_to_cell` return an error, `len` and `used_rows` return 0, `items` is empty.
- Collisions: colliding unlocked items are pushed down to just below the pusher, cascading first-in first-out in `(row, col, id)` order; locked items never move. Each queued item is checked at its current position when its turn comes: an item pushed onto a locked item and then pushed clear before its turn succeeds, while one that overlaps a locked item on its turn fails the call. A call that fails this way, or pushes an item past `max_rows`, is refused and nothing changes. `compact` moves each unlocked item, in that order, up to the smallest free row index (a short item can pass a taller or locked one into a gap above it). `place_auto` takes the first free `(row, col)`, row by row.
- Pixels: `avail = total_width - (cols - 1) * gap_x`; each column is `avail / cols` wide and the first `avail % cols` columns get one more pixel; `y = origin_y + row * (row_height + gap_y)`. Columns can be 0 wide (never hit), and `hit_test` excludes the right and bottom edges. In `pixel_to_cell` a gap pixel belongs to the cell left of or above it; outside the grid it returns `in_bounds: false`.
- Copy-on-write: `mut b := a` initially shares slice storage, but every mutator builds or clones a new array before writing, so changing `a` never changes `b` and the reverse. Cost: every mutator except `clear` re-sorts the items in O(n log n) and a cascade adds O(n log n) per push; `compact` is O(max_rows * n^2) at worst, `place_auto` O(rows * cols * n) and `hit_test` O(n).
```v
module main

import ui.dashgrid

fn main() {
	mut g := dashgrid.new(dashgrid.Options{ cols: 4, max_rows: 8 }) or { panic('new') }
	g.add(dashgrid.ItemSpec{ id: 'a', col: 0, row: 0, col_span: 2, row_span: 2 }) or { panic('add a') }
	g.add(dashgrid.ItemSpec{ id: 'b', col: 1, row: 0, col_span: 2, row_span: 1 }) or { panic('add b') }
	a := g.item_by_id('a') or { panic('item a') }
	if a.row != 1 { panic('a must be pushed below b') }
	m := dashgrid.Metrics{ total_width: 100, row_height: 10 }
	lay := g.layout(m) or { panic('layout') }
	if (dashgrid.hit_test(lay, 30, 5) or { '' }) != 'b' { panic('hit_test') }
	cell := g.pixel_to_cell(m, 60, 25) or { panic('cell') }
	if !cell.in_bounds || cell.col != 2 || cell.row != 2 { panic('pixel_to_cell') }
	mut refused := false
	g.add(dashgrid.ItemSpec{ id: 'a b', col: 3, row: 5, col_span: 1, row_span: 1 }) or { refused = true }
	if !refused || g.len() != 2 { panic('an id with a space must be refused') }
}
```
