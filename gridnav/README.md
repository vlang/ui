# `ui.gridnav`

Opt-in cell cursor and range selection for tables and spreadsheets (`import ui.gridnav`): arrow keys, Shift ranges, Tab inside a selection, whole rows and columns, and scrolling with frozen panes. It has no imports and no global state and works on row and column numbers only. The application maps keys and clicks to calls and draws the result.

## Usage

```v
import ui.gridnav

mut sheet := gridnav.new_grid(gridnav.GridConfig{ rows: 100, cols: 8 })!
sheet.select_cell(gridnav.Cell{ row: 2, col: 1 }, false)! // A click.
sheet.move(.down, true)! // Shift+Down.
sheet.move(.right, true)! // Shift+Right.
println(sheet.selection().cell_count()) // 4
next := sheet.tab(false)! // Past the last selected cell, back to the first.
println('${next.row} ${next.col}') // 2 1
```

- **Cells and ranges**: rows and columns count from 0, and a `CellRange` includes its edges. The active cell is the one that keys move. With `extend` (Shift), `move`, `move_page`, `move_home`, `move_end` and `select_cell` select the rectangle from the anchor to the new active cell, and without it that cell alone. Moves stop at the edges of the grid.
- **Tab**: while several cells are selected, `tab` goes around inside the selection row by row and keeps the selection and the anchor. With one cell it goes through the grid and stops at the first and last cell. `wrap_tab: false` keeps it in its row.
- **Rows and columns**: `select_row` moves the active cell to `row` and keeps its column. Without `extend` the anchor moves to `(row, 0)`. With it the anchor keeps its row, its column becomes 0, and every row from the anchor's to `row` is selected. `select_col` moves the active cell to `col` and keeps its row. Without `extend` the anchor moves to `(0, col)`. With it the anchor keeps its column, its row becomes 0, and every column from the anchor's to `col` is selected. `select_all` moves neither cell. An extending move afterwards selects from the anchor to the new active cell, so to add whole rows call `select_row(row, true)` again.
- **resize**: cells and ranges that no longer fit move to the last row or column. A larger grid does not extend the selection.
- **Scrolling**: `scroll_into_view` returns the `Viewport` with the smallest change that shows the active cell, separately for rows and columns. `visible_rows` includes the first `frozen_rows` rows, which never scroll. `scroll_row` is the grid row right below them, so it is at least `frozen_rows`. A position past the last full screen moves back to it. Columns work the same way.
- **Limits**: 1 to 1000000 rows, 1 to 100000 columns and `page_rows` from 1 to 10000. `cell_count` returns an `i64`. Cells, rows and columns outside the grid, unnamed `Direction` values and viewports without room to scroll are errors. Failed calls change nothing.
- **Uninitialized grids**: on `GridNav{}` and a grid decoded from JSON, `move`, `move_page`, `move_home`, `move_end`, `tab`, `select_cell`, `select_row`, `select_col`, `select_all`, `resize` and `scroll_into_view` return errors. `active` and `anchor` return `Cell{}`, `selection` returns `CellRange{}`, `rows` and `cols` return 0, and `config` returns `GridConfig{}`. Copies of a grid are independent.
