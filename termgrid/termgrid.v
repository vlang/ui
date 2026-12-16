module termgrid

// Pure-integer terminal cell grid; limits keep all index math far below 2^31.
pub const max_cols_limit = 512
pub const max_rows_limit = 256
pub const max_cells_limit = 65_536

// CellKind keeps `normal` first so a zero Cell is never half of a wide glyph.
pub enum CellKind {
	normal
	wide_lead
	wide_cont
}

// Options sizes a grid; see new() for the inclusive bounds.
pub struct Options {
pub:
	cols int
	rows int
}

// Cell is the public, read-only view of one terminal cell.
pub struct Cell {
pub:
	ch    rune
	fg    u32
	bg    u32
	attrs u16
	kind  CellKind
}

// DirtySpan covers the half-open column range [start_col, end_col) on one row.
pub struct DirtySpan {
pub:
	row       int
	start_col int
	end_col   int
}

// Rect is a column/row origin plus extents, all in cells.
pub struct Rect {
pub:
	col    int
	row    int
	width  int
	height int
}

// Grid is a value type. Every private field is @[skip] so the zero value and
// any JSON-decoded value stay uninitialized and fail closed. `mut b := a`
// shares slice storage, so every mutator replaces storage before writing.
pub struct Grid {
mut:
	initialized bool   @[skip]
	ncols       int    @[skip]
	nrows       int    @[skip]
	cells       []Cell @[skip]
	dirty       []bool @[skip]
	top         int    @[skip]
	bottom      int    @[skip]
}

fn blank_cell() Cell {
	return Cell{ ch: ` `, kind: .normal }
}

// valid_glyph rejects NUL, C0, DEL, C1, surrogates, values above U+10FFFF and
// the 12 bidirectional controls. It compares u32(ch), so the sign of rune cannot change a result.
fn valid_glyph(ch rune) bool {
	c := u32(ch)
	if c < 0x20 || (c >= 0x7f && c <= 0x9f) || (c >= 0xd800 && c <= 0xdfff) || c > 0x10ffff {
		return false
	}
	is_bidi := c == 0x61c || c == 0x200e || c == 0x200f || (c >= 0x202a && c <= 0x202e)
		|| (c >= 0x2066 && c <= 0x2069)
	return !is_bidi
}

// in_range is an unsigned check, so negative values and min_int cannot wrap.
fn in_range(v int, n int) bool {
	return u64(i64(v)) < u64(i64(n))
}

// mask_spans coalesces true flags per row; spans never cross a row boundary.
fn mask_spans(mask []bool, ncols int, nrows int) []DirtySpan {
	mut out := []DirtySpan{}
	for row in 0 .. nrows {
		mut col := 0
		for col < ncols {
			if !mask[row * ncols + col] {
				col++
				continue
			}
			start := col
			for col < ncols && mask[row * ncols + col] {
				col++
			}
			out << DirtySpan{ row: row, start_col: start, end_col: col }
		}
	}
	return out
}

// new returns a grid of blank cells. All cells start clean so that the first
// edits show up as exact dirty spans. Errors: cols outside 1 through 512,
// rows outside 1 through 256, or cols * rows above 65536.
pub fn new(opts Options) !Grid {
	if opts.cols < 1 || opts.cols > max_cols_limit {
		return error('cols out of range')
	}
	if opts.rows < 1 || opts.rows > max_rows_limit {
		return error('rows out of range')
	}
	// Both factors are range checked first, so the product cannot overflow.
	n := opts.cols * opts.rows
	if n > max_cells_limit {
		return error('too many cells')
	}
	return Grid{
		initialized: true
		ncols:       opts.cols
		nrows:       opts.rows
		cells:       []Cell{len: n, init: blank_cell()}
		dirty:       []bool{len: n}
		top:         0
		bottom:      opts.rows - 1
	}
}

fn (g Grid) ready() ! {
	if !g.initialized {
		return error('grid is not initialized')
	}
}

fn (g Grid) check_pos(col int, row int) ! {
	if !in_range(col, g.ncols) {
		return error('column out of range')
	}
	if !in_range(row, g.nrows) {
		return error('row out of range')
	}
}

// own replaces both slices with fresh copies; call it only after validation.
fn (mut g Grid) own() {
	g.cells = g.cells.clone()
	g.dirty = g.dirty.clone()
}

fn (mut g Grid) set(col int, row int, c Cell) {
	i := row * g.ncols + col
	g.cells[i] = c
	g.dirty[i] = true
}

// heal blanks the partner of a wide half about to be overwritten (the grid
// invariant guarantees lead at col has cont at col + 1, and cont the reverse).
fn (mut g Grid) heal(col int, row int) {
	kind := g.cells[row * g.ncols + col].kind
	if kind == .wide_lead {
		g.set(col + 1, row, blank_cell())
	} else if kind == .wide_cont {
		g.set(col - 1, row, blank_cell())
	}
}

// put_cell writes one width-1 glyph and heals a split wide glyph. Errors:
// uninitialized grid, col outside 0 through cols-1, row outside 0 through
// rows-1, or an invalid character. Nothing changes on error.
pub fn (mut g Grid) put_cell(col int, row int, ch rune, fg u32, bg u32, attrs u16) ! {
	g.ready()!
	g.check_pos(col, row)!
	if !valid_glyph(ch) {
		return error('invalid character')
	}
	g.own()
	g.heal(col, row)
	g.set(col, row, Cell{ ch: ch, fg: fg, bg: bg, attrs: attrs, kind: .normal })
}

// put_wide writes a width-2 glyph as lead at col and cont at col + 1 (ch 0,
// same colors) and heals any wide glyph split by either cell. Errors are those
// of put_cell, plus col == cols-1 (no room for the cont cell).
pub fn (mut g Grid) put_wide(col int, row int, ch rune, fg u32, bg u32, attrs u16) ! {
	g.ready()!
	g.check_pos(col, row)!
	if col + 1 >= g.ncols {
		return error('wide glyph does not fit')
	}
	if !valid_glyph(ch) {
		return error('invalid character')
	}
	g.own()
	g.heal(col, row)
	g.heal(col + 1, row)
	g.set(col, row, Cell{ ch: ch, fg: fg, bg: bg, attrs: attrs, kind: .wide_lead })
	g.set(col + 1, row, Cell{ ch: 0, fg: fg, bg: bg, attrs: attrs, kind: .wide_cont })
}

// clear_rect blanks and dirties every cell of r, including partners of wide
// glyphs cut by its left or right edge. Errors: uninitialized grid, col or row
// outside the grid, width or height below 1, or an extent past the last
// column or row. Nothing changes on error.
pub fn (mut g Grid) clear_rect(r Rect) ! {
	g.ready()!
	g.check_pos(r.col, r.row)!
	if r.width < 1 {
		return error('width below minimum')
	}
	if r.height < 1 {
		return error('height below minimum')
	}
	// col and row are in range here, so these differences cannot overflow.
	if r.width > g.ncols - r.col {
		return error('width exceeds grid')
	}
	if r.height > g.nrows - r.row {
		return error('height exceeds grid')
	}
	g.own()
	col_end := r.col + r.width
	row_end := r.row + r.height
	for row in r.row .. row_end {
		for col in r.col .. col_end {
			g.heal(col, row)
			g.set(col, row, blank_cell())
		}
	}
}

// set_scroll_region sets the inclusive rows [top, bottom]. Errors: top below 0,
// bottom above rows-1, or top above bottom (these three imply the full range).
// It changes no cells and no dirty flags.
pub fn (mut g Grid) set_scroll_region(top int, bottom int) ! {
	g.ready()!
	if top < 0 {
		return error('scroll top out of range')
	}
	if bottom >= g.nrows {
		return error('scroll bottom out of range')
	}
	if top > bottom {
		return error('scroll region inverted')
	}
	g.top = top
	g.bottom = bottom
}

fn (g Grid) check_lines(lines int) ! {
	if lines < 1 {
		return error('scroll lines below minimum')
	}
	if lines > g.bottom - g.top + 1 {
		return error('scroll lines exceed region')
	}
}

// settle blanks the whole rows [from, to) and dirties the entire scroll region.
fn (mut g Grid) settle(from int, to int) {
	blank_start := from * g.ncols
	blank_end := to * g.ncols
	for i in blank_start .. blank_end {
		g.cells[i] = blank_cell()
	}
	mark_start := g.top * g.ncols
	mark_end := (g.bottom + 1) * g.ncols
	for i in mark_start .. mark_end {
		g.dirty[i] = true
	}
}

// scroll_up moves region rows up by lines and blanks the bottom lines rows.
// Errors: uninitialized grid, lines below 1, or lines above the region height
// (bottom - top + 1, so 1 through the height, both included).
pub fn (mut g Grid) scroll_up(lines int) ! {
	g.ready()!
	g.check_lines(lines)!
	g.own()
	ncols := g.ncols
	moved_end := g.bottom - lines + 1
	// Ascending copy order is safe: sources always lie below destinations.
	for row in g.top .. moved_end {
		for col in 0 .. ncols {
			g.cells[row * ncols + col] = g.cells[(row + lines) * ncols + col]
		}
	}
	g.settle(moved_end, g.bottom + 1)
}

// scroll_down is the mirror of scroll_up and has the same errors.
pub fn (mut g Grid) scroll_down(lines int) ! {
	g.ready()!
	g.check_lines(lines)!
	g.own()
	ncols := g.ncols
	moved := g.bottom - g.top + 1 - lines
	// Descending copy order is safe: sources always lie above destinations.
	for k in 0 .. moved {
		row := g.bottom - k
		for col in 0 .. ncols {
			g.cells[row * ncols + col] = g.cells[(row - lines) * ncols + col]
		}
	}
	g.settle(g.top, g.top + lines)
}

// clear_dirty marks every cell clean. Error: uninitialized grid.
pub fn (mut g Grid) clear_dirty() ! {
	g.ready()!
	g.dirty = []bool{len: g.dirty.len}
}

// cols returns 0 for an uninitialized grid.
pub fn (g &Grid) cols() int {
	return g.ncols
}

// rows returns 0 for an uninitialized grid.
pub fn (g &Grid) rows() int {
	return g.nrows
}

// cell_at errors on an uninitialized grid or a column/row outside the grid.
pub fn (g &Grid) cell_at(col int, row int) !Cell {
	g.ready()!
	g.check_pos(col, row)!
	return g.cells[row * g.ncols + col]
}

// dirty_spans lists dirty runs ordered by (row, start_col). Error: uninitialized
// grid. Dirty means written since new() or the last clear_dirty(), even when
// the written value equals the old one.
pub fn (g &Grid) dirty_spans() ![]DirtySpan {
	g.ready()!
	return mask_spans(g.dirty, g.ncols, g.nrows)
}

// diff_from lists maximal runs of cells where g differs from prev in any Cell
// field, ignoring dirty flags. Errors: either grid uninitialized, or sizes differ.
pub fn (g &Grid) diff_from(prev &Grid) ![]DirtySpan {
	g.ready()!
	if !prev.initialized {
		return error('previous grid is not initialized')
	}
	if g.ncols != prev.ncols || g.nrows != prev.nrows {
		return error('grid size mismatch')
	}
	n := g.cells.len
	mut mask := []bool{len: n}
	for i in 0 .. n {
		mask[i] = g.cells[i] != prev.cells[i]
	}
	return mask_spans(mask, g.ncols, g.nrows)
}
