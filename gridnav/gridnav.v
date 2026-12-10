// Module gridnav keeps the active cell and the selected range of a table or spreadsheet. It works
// on row and column numbers only, so it needs no window and does not care how the grid is drawn.
module gridnav

// The largest grid or Viewport, and the largest page_rows.
pub const max_rows = 1_000_000
pub const max_cols = 100_000
pub const max_page_rows = 10_000

// Direction is where move goes.
pub enum Direction {
	up
	down
	left
	right
}

// Cell is a place in the grid. Rows and columns count from 0.
pub struct Cell {
pub:
	row int
	col int
}

// CellRange is a rectangle of cells that includes all four of its edges.
pub struct CellRange {
pub:
	top    int
	bottom int
	left   int
	right  int
}

// contains reports whether c is in the range.
pub fn (r CellRange) contains(c Cell) bool {
	return c.row >= r.top && c.row <= r.bottom && c.col >= r.left && c.col <= r.right
}

// row_count returns the number of rows in the range.
pub fn (r CellRange) row_count() int {
	return if r.bottom < r.top { 0 } else { r.bottom - r.top + 1 }
}

// col_count returns the number of columns in the range.
pub fn (r CellRange) col_count() int {
	return if r.right < r.left { 0 } else { r.right - r.left + 1 }
}

// cell_count returns the number of cells, which for a large grid can exceed a 32-bit int.
pub fn (r CellRange) cell_count() i64 {
	return i64(r.row_count()) * i64(r.col_count())
}

// GridConfig describes a GridNav. new_grid checks it.
pub struct GridConfig {
pub:
	// From 1 to max_rows and from 1 to max_cols.
	rows int
	cols int
	// How far move_page goes, from 1 to max_page_rows.
	page_rows int = 10
	// Let tab go on in the next or previous row instead of stopping at the ends of the row.
	wrap_tab bool = true
}

// Viewport is the part of the grid on screen, in whole rows and columns. The first frozen_rows
// rows and frozen_cols columns of the grid always show, and the others scroll.
pub struct Viewport {
pub:
	// The first row and column of the part that scrolls, at least frozen_rows and frozen_cols.
	scroll_row int
	scroll_col int
	// How many rows and columns fit on screen, the frozen ones included.
	visible_rows int
	visible_cols int
	// Below visible_rows and visible_cols, so that there is room for the part that scrolls.
	frozen_rows int
	frozen_cols int
}

// GridNav is the cursor and selection of one grid. Construct it with new_grid: GridNav{} fails
// closed, and so does one decoded from JSON, which skips every field. Copies are independent.
pub struct GridNav {
	initialized bool @[skip]
mut:
	cfg         GridConfig @[skip]
	anchor_cell Cell       @[skip]
	active_cell Cell       @[skip]
	// Contains both cells, but can be larger than the range between them after tab or select_row.
	sel CellRange @[skip]
}

// new_grid checks cfg and returns a GridNav with the first cell active and selected.
pub fn new_grid(cfg GridConfig) !GridNav {
	check_size(cfg.rows, cfg.cols)!
	if cfg.page_rows < 1 || cfg.page_rows > max_page_rows {
		return error('gridnav: page_rows must be between 1 and ${max_page_rows}')
	}
	return GridNav{ initialized: true, cfg: cfg }
}

// move goes one cell in dir and stops at the edges of the grid. With extend the selection becomes
// the rectangle from the anchor to the new active cell, otherwise that cell alone. The same holds
// for move_page, move_home, move_end and select_cell.
pub fn (mut n GridNav) move(dir Direction, extend bool) !Cell {
	n.require_init()!
	if dir !in [.up, .down, .left, .right] {
		return error('gridnav: unknown direction')
	}
	mut row := n.active_cell.row
	mut col := n.active_cell.col
	match dir {
		.up { row-- }
		.down { row++ }
		.left { col-- }
		.right { col++ }
	}
	return n.land(row, col, extend)
}

// move_page goes page_rows rows down or up and stops at the last or first row.
pub fn (mut n GridNav) move_page(down bool, extend bool) !Cell {
	n.require_init()!
	step := if down { n.cfg.page_rows } else { -n.cfg.page_rows }
	return n.land(n.active_cell.row + step, n.active_cell.col, extend)
}

// move_home goes to the first column of the row, or to the first cell of the grid.
pub fn (mut n GridNav) move_home(to_grid_start bool, extend bool) !Cell {
	n.require_init()!
	row := if to_grid_start { 0 } else { n.active_cell.row }
	return n.land(row, 0, extend)
}

// move_end goes to the last column of the row, or to the last cell of the grid.
pub fn (mut n GridNav) move_end(to_grid_end bool, extend bool) !Cell {
	n.require_init()!
	row := if to_grid_end { n.cfg.rows - 1 } else { n.active_cell.row }
	return n.land(row, n.cfg.cols - 1, extend)
}

// tab goes to the next cell, or with backward to the previous one. While several cells are
// selected it goes around inside the selection, row by row, and keeps the selection and the
// anchor. Otherwise it follows wrap_tab and stops at the first and last cell of the grid.
pub fn (mut n GridNav) tab(backward bool) !Cell {
	n.require_init()!
	single := n.sel.cell_count() == 1
	area := if single { n.whole_grid() } else { n.sel }
	mut row := n.active_cell.row
	mut col := if backward { n.active_cell.col - 1 } else { n.active_cell.col + 1 }
	if col < area.left {
		row--
		col = area.right
	} else if col > area.right {
		row++
		col = area.left
	}
	if single {
		if row != n.active_cell.row && (!n.cfg.wrap_tab || row < 0 || row >= n.cfg.rows) {
			return n.active_cell
		}
		return n.land(row, col, false)
	}
	height := area.row_count()
	n.active_cell = Cell{area.top + (row - area.top + height) % height, col}
	return n.active_cell
}

// select_cell makes cell active, as a click does, or a Shift-click with extend.
pub fn (mut n GridNav) select_cell(cell Cell, extend bool) !CellRange {
	n.require_init()!
	if !n.whole_grid().contains(cell) {
		return error('gridnav: cell is outside the grid')
	}
	n.land(cell.row, cell.col, extend)
	return n.sel
}

// select_row selects a whole row, or with extend every row from the anchor's to this one. The
// active cell moves to the row and keeps its column, and the anchor moves to the first column.
pub fn (mut n GridNav) select_row(row int, extend bool) !CellRange {
	n.require_init()!
	if row < 0 || row >= n.cfg.rows {
		return error('gridnav: row is outside the grid')
	}
	first := if extend { n.anchor_cell.row } else { row }
	n.anchor_cell = Cell{first, 0}
	n.active_cell = Cell{row, n.active_cell.col}
	n.sel = span(n.anchor_cell, Cell{row, n.cfg.cols - 1})
	return n.sel
}

// select_col selects a whole column, or with extend every column from the anchor's to this one.
// The active cell moves to the column and keeps its row, and the anchor moves to the first row.
pub fn (mut n GridNav) select_col(col int, extend bool) !CellRange {
	n.require_init()!
	if col < 0 || col >= n.cfg.cols {
		return error('gridnav: column is outside the grid')
	}
	first := if extend { n.anchor_cell.col } else { col }
	n.anchor_cell = Cell{0, first}
	n.active_cell = Cell{n.active_cell.row, col}
	n.sel = span(n.anchor_cell, Cell{n.cfg.rows - 1, col})
	return n.sel
}

// select_all selects the whole grid and leaves the active cell and the anchor where they are.
pub fn (mut n GridNav) select_all() !CellRange {
	n.require_init()!
	n.sel = n.whole_grid()
	return n.sel
}

// resize changes the number of rows and columns. What no longer fits moves to the last row or
// column, and a larger grid leaves the cells and the selection as they are.
pub fn (mut n GridNav) resize(rows int, cols int) ! {
	n.require_init()!
	check_size(rows, cols)!
	n.cfg = GridConfig{ ...n.cfg, rows: rows, cols: cols }
	n.anchor_cell = n.nearest(n.anchor_cell.row, n.anchor_cell.col)
	n.active_cell = n.nearest(n.active_cell.row, n.active_cell.col)
	n.sel = span(n.nearest(n.sel.top, n.sel.left), n.nearest(n.sel.bottom, n.sel.right))
}

// scroll_into_view returns vp scrolled as little as possible to show the active cell. Frozen rows
// and columns need no scrolling. A position past the last full screen moves back to it.
pub fn (n &GridNav) scroll_into_view(vp Viewport) !Viewport {
	n.require_init()!
	if vp.visible_rows > max_rows || vp.visible_cols > max_cols {
		return error('gridnav: the viewport has more than max_rows rows or max_cols columns')
	}
	at := n.active_cell
	row := fit_axis('row', at.row, vp.scroll_row, vp.visible_rows, vp.frozen_rows, n.cfg.rows)!
	col := fit_axis('col', at.col, vp.scroll_col, vp.visible_cols, vp.frozen_cols, n.cfg.cols)!
	return Viewport{ ...vp, scroll_row: row, scroll_col: col }
}

// active returns the active cell, the one that keys move and typing edits.
pub fn (n &GridNav) active() Cell {
	return n.active_cell
}

// anchor returns the cell that an extended selection starts from.
pub fn (n &GridNav) anchor() Cell {
	return n.anchor_cell
}

// selection returns the selected range.
pub fn (n &GridNav) selection() CellRange {
	return n.sel
}

// rows returns the number of rows in the grid.
pub fn (n &GridNav) rows() int {
	return n.cfg.rows
}

// cols returns the number of columns in the grid.
pub fn (n &GridNav) cols() int {
	return n.cfg.cols
}

// config returns the configuration with the current number of rows and columns.
pub fn (n &GridNav) config() GridConfig {
	return n.cfg
}

fn (n &GridNav) require_init() ! {
	if !n.initialized {
		return error('gridnav: construct the grid with new_grid')
	}
}

fn (n &GridNav) whole_grid() CellRange {
	return CellRange{0, n.cfg.rows - 1, 0, n.cfg.cols - 1}
}

fn (n &GridNav) nearest(row int, col int) Cell {
	return Cell{clamp(row, 0, n.cfg.rows - 1), clamp(col, 0, n.cfg.cols - 1)}
}

fn (mut n GridNav) land(row int, col int, extend bool) Cell {
	n.active_cell = n.nearest(row, col)
	if !extend {
		n.anchor_cell = n.active_cell
	}
	n.sel = span(n.anchor_cell, n.active_cell)
	return n.active_cell
}

fn check_size(rows int, cols int) ! {
	if rows < 1 || rows > max_rows || cols < 1 || cols > max_cols {
		return error('gridnav: a grid has 1 to ${max_rows} rows and 1 to ${max_cols} columns')
	}
}

fn span(a Cell, b Cell) CellRange {
	top := if a.row < b.row { a.row } else { b.row }
	left := if a.col < b.col { a.col } else { b.col }
	return CellRange{top, a.row + b.row - top, left, a.col + b.col - left}
}

fn fit_axis(name string, active int, scroll int, visible int, frozen int, count int) !int {
	if frozen < 0 || frozen >= visible || frozen > count {
		return error('gridnav: frozen_${name}s must fit the grid and be below visible_${name}s')
	}
	if scroll < frozen {
		return error('gridnav: scroll_${name} must be at least frozen_${name}s')
	}
	pane := visible - frozen
	shown := if active < frozen { scroll } else { clamp(scroll, active - pane + 1, active) }
	return clamp(shown, frozen, count - pane)
}

// When high is below low, as for a viewport larger than the grid, the result is low.
fn clamp(value int, low int, high int) int {
	capped := if value > high { high } else { value }
	return if capped < low { low } else { capped }
}
