# termgrid

`import ui.termgrid` enables a 2D terminal cell grid with wide-glyph integrity, scroll regions, dirty tracking, and row diffs. The module uses integer operations and has no imports.

- All bounds are inclusive. A grid has 1 through 512 columns, 1 through 256 rows, and at most 65,536 cells (`max_cols_limit`, `max_rows_limit`, and `max_cells_limit`). Column and row indices start at zero. `clear_rect` takes width 1 through `cols - col` and height 1 through `rows - row`. A scroll region defaults to the full grid and scrolls by at least one line and at most its height. Its top and bottom must both be valid rows, with top at or above bottom. Glyph validation rejects NUL, C0, DEL, C1, surrogates, values above U+10FFFF, and the 12 bidirectional controls (U+061C, U+200E, U+200F, U+202A through U+202E, and U+2066 through U+2069).
- Failed calls leave the grid unchanged and return fixed ASCII error messages that exclude the input. For a zero-value or JSON-decoded `Grid`, `cols()` and `rows()` return 0, and all other methods return `grid is not initialized`. `put_wide` fails at the last column. `diff_from` requires an initialized `prev` with the same dimensions.
- `put_wide` stores a `wide_lead` and a `wide_cont`. The continuation has `ch` 0 and shares the lead cell's colors and attributes. `put_cell`, `put_wide`, and `clear_rect` blank and dirty any orphaned partner they create. Scrolling moves whole rows to keep pairs together. Clears, repairs, and scrolls blank cells to a space with `fg`, `bg`, and `attrs` all set to 0.
- `new` starts every cell clean. Writes dirty their cells even when the value is unchanged, scrolling dirties the whole region, and `set_scroll_region` leaves all dirty flags as they are. `dirty_spans` returns half-open `[start_col, end_col)` runs ordered by row and start column, with each run confined to a single row. `diff_from` compares cell contents independently of dirty flags.
- With V's default value semantics, `mut b := a` shares slice storage at first. Every mutator that writes cells or dirty flags replaces the affected slices before writing so edits are isolated to one copy. Those mutators, `dirty_spans`, and `diff_from` take O(cols * rows) time. `set_scroll_region`, `cell_at`, `cols()`, and `rows()` take O(1) time.

The example exits with a nonzero status if a check fails, including under `-prod`.

```v
module main

import ui.termgrid

fn main() {
	mut g := termgrid.new(termgrid.Options{ cols: 4, rows: 2 }) or { panic('new failed') }
	g.put_wide(0, 0, `中`, 1, 2, 0) or { panic('put_wide failed') }
	g.put_cell(1, 0, `x`, 1, 2, 0) or { panic('put_cell failed') }
	left := g.cell_at(0, 0) or { panic('cell_at failed') }
	spans := g.dirty_spans() or { panic('dirty_spans failed') }
	if left.ch != ` ` || spans.len != 1 || spans[0].end_col != 2 { panic('unexpected state') }
	g.put_cell(4, 0, `x`, 0, 0, 0) or { return }
	panic('column 4 of a 4-column grid was accepted')
}
```
