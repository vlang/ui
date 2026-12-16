module cellmerge

// cellmerge is an opt-in ledger of merged regions for a bounded grid. It
// stores only the merges, so memory and lookups are O(merges), which the
// max_merges_limit ceiling bounds. Other ceilings keep sums within 32-bit int.
pub const max_rows_limit = 65_536
pub const max_cols_limit = 1_024
pub const max_merges_limit = 4_096
pub const default_max_merges = 512

// Dir is stored as i64, so casting any int to it keeps the value step checks.
pub enum Dir as i64 {
	up
	down
	left
	right
}

pub struct Options {
pub:
	rows       int
	cols       int
	max_merges int = default_max_merges
}

// Span is a 0-based inclusive rectangle [top..bottom] x [left..right].
pub struct Span {
pub:
	top    int
	left   int
	bottom int
	right  int
}

pub struct CellInfo {
pub:
	row       int
	col       int
	merged    bool
	is_anchor bool
	span      Span
}

pub struct Pos {
pub:
	row int
	col int
}

// Sheet keeps every field private and @[skip]ped, so both the zero value and
// a value decoded from forged JSON stay uninitialized and every fallible
// method refuses it. Copying a Sheet shares the backing storage of `list`
// until a mutator runs; every mutator builds a fresh slice, writes only into
// that fresh slice and then replaces `list`, so neither copy sees the other.
// Each stored slice has cap == len: memory stays at the merge count, and no
// spare slot exists for an append through one copy to land in the other's.
// Readers borrow the sheet so callers can keep using it in ownership mode.
pub struct Sheet {
mut:
	initialized bool   @[skip]
	nrows       int    @[skip]
	ncols       int    @[skip]
	limit       int    @[skip]
	list        []Span @[skip]
}

// new validates the options and returns a sheet with no merges.
pub fn new(opts Options) !Sheet {
	if opts.rows < 1 || opts.rows > max_rows_limit {
		return error('cellmerge: rows must be 1 through 65536')
	}
	if opts.cols < 1 || opts.cols > max_cols_limit {
		return error('cellmerge: cols must be 1 through 1024')
	}
	if opts.max_merges < 1 || opts.max_merges > max_merges_limit {
		return error('cellmerge: max_merges must be 1 through 4096')
	}
	return Sheet{ initialized: true, nrows: opts.rows, ncols: opts.cols, limit: opts.max_merges, list: []Span{} }
}

// in_range is 0 <= x < n. Reading x as an unsigned 64-bit value folds the
// negative test into one compare and cannot overflow for any int width.
fn in_range(x int, n int) bool {
	return u64(i64(x)) < u64(i64(n))
}

// covers is the same unsigned trick for a rectangle: a row above top or a
// column left of left wraps to a huge offset and fails the size compare.
fn covers(box Span, row int, col int) bool {
	height := u64(i64(box.bottom) - i64(box.top) + 1)
	width := u64(i64(box.right) - i64(box.left) + 1)
	return u64(i64(row)) - u64(i64(box.top)) < height && u64(i64(col)) - u64(i64(box.left)) < width
}

// by_origin orders spans by (top, left) with compares, not subtraction.
fn by_origin(a &Span, b &Span) int {
	if a.top != b.top {
		return if a.top < b.top { -1 } else { 1 }
	}
	if a.left != b.left {
		return if a.left < b.left { -1 } else { 1 }
	}
	return 0
}

// check_at validates an insertion or deletion position against size lines.
// A position equal to size is allowed because it means "after the last line".
fn check_at(at int, count int, size int) ! {
	if u64(i64(at)) > u64(i64(size)) {
		return error('cellmerge: position is out of bounds')
	}
	if count < 0 {
		return error('cellmerge: count must not be negative')
	}
}

// reshape maps the extent [lo, hi] on one axis. Inserting count lines before
// line at moves a merge that starts at or after it and stretches one that
// strictly encloses it. Removing [at, at+count) snaps an end inside the block
// to the block edge, which may leave hi < lo (empty); callers drop those.
fn reshape(lo int, hi int, at int, count int, shrink bool) (int, int) {
	if !shrink {
		if lo >= at {
			return lo + count, hi + count
		}
		return lo, if at <= hi { hi + count } else { hi }
	}
	end := at + count
	new_lo := if lo >= end {
		lo - count
	} else if lo >= at {
		at
	} else {
		lo
	}
	new_hi := if hi >= end {
		hi - count
	} else if hi >= at {
		at - 1
	} else {
		hi
	}
	return new_lo, new_hi
}

fn (s &Sheet) ready() ! {
	if !s.initialized {
		return error('cellmerge: sheet is not initialized')
	}
}

fn (s &Sheet) check_cell(row int, col int) ! {
	if !in_range(row, s.nrows) || !in_range(col, s.ncols) {
		return error('cellmerge: cell is out of bounds')
	}
}

// find returns the index of the merge covering the cell, or -1.
fn (s &Sheet) find(row int, col int) int {
	n := s.list.len
	for i in 0 .. n {
		if covers(s.list[i], row, col) {
			return i
		}
	}
	return -1
}

// extent is the merge covering the cell, or the 1x1 span of the cell itself.
fn (s &Sheet) extent(row int, col int) Span {
	i := s.find(row, col)
	if i >= 0 {
		return s.list[i]
	}
	return Span{ top: row, left: col, bottom: row, right: col }
}

// reshaped builds a brand new slice for an insert or delete on one axis.
// Merges reduced to nothing or to a single cell are dropped. Deleting can
// reorder merges that now share a top row, so the result is sorted again,
// then copied to exact length because dropped merges leave capacity unused.
fn (s &Sheet) reshaped(vertical bool, at int, count int, shrink bool) []Span {
	n := s.list.len
	mut next := []Span{cap: n}
	for i in 0 .. n {
		m := s.list[i]
		mut top, mut bottom, mut left, mut right := m.top, m.bottom, m.left, m.right
		if vertical {
			top, bottom = reshape(top, bottom, at, count, shrink)
		} else {
			left, right = reshape(left, right, at, count, shrink)
		}
		if top <= bottom && left <= right && (bottom > top || right > left) {
			next << Span{ top: top, left: left, bottom: bottom, right: right }
		}
	}
	next.sort_with_compare(by_origin)
	return next[..next.len].clone()
}

// merge adds a region. All checks run before the first write, so a refused
// call leaves the sheet untouched.
pub fn (mut s Sheet) merge(span Span) ! {
	s.ready()!
	if !in_range(span.top, s.nrows) || !in_range(span.bottom, s.nrows) || span.top > span.bottom {
		return error('cellmerge: span rows are invalid')
	}
	if !in_range(span.left, s.ncols) || !in_range(span.right, s.ncols) || span.left > span.right {
		return error('cellmerge: span cols are invalid')
	}
	if span.bottom == span.top && span.right == span.left {
		return error('cellmerge: span covers a single cell')
	}
	n := s.list.len
	if n >= s.limit {
		return error('cellmerge: merge limit reached')
	}
	for i in 0 .. n {
		m := s.list[i]
		if span.top <= m.bottom && m.top <= span.bottom && span.left <= m.right
			&& m.left <= span.right {
			return error('cellmerge: span overlaps an existing merge')
		}
	}
	mut next := []Span{cap: n + 1}
	for i in 0 .. n {
		next << s.list[i]
	}
	next << span
	next.sort_with_compare(by_origin)
	s.list = next
}

// unmerge_at removes the merge covering the cell and reports whether one existed.
pub fn (mut s Sheet) unmerge_at(row int, col int) !bool {
	s.ready()!
	s.check_cell(row, col)!
	hit := s.find(row, col)
	if hit < 0 {
		return false
	}
	n := s.list.len
	mut next := []Span{cap: n - 1}
	for i in 0 .. n {
		if i != hit {
			next << s.list[i]
		}
	}
	s.list = next
	return true
}

// edit validates and applies one insert or delete on one axis. Everything is
// checked before the first write, so a refused call changes nothing.
fn (mut s Sheet) edit(vertical bool, shrink bool, at int, count int) ! {
	s.ready()!
	size := if vertical { s.nrows } else { s.ncols }
	check_at(at, count, size)!
	if !shrink {
		// Subtraction form: size + count itself is never computed unchecked.
		if count > (if vertical { max_rows_limit } else { max_cols_limit }) - size {
			return error('cellmerge: insertion exceeds the size limit')
		}
	} else if count > size - at {
		return error('cellmerge: deletion exceeds the available lines')
	} else if count == size {
		return error('cellmerge: deletion would empty the sheet')
	}
	s.list = s.reshaped(vertical, at, count, shrink)
	after := if shrink { size - count } else { size + count }
	if vertical {
		s.nrows = after
	} else {
		s.ncols = after
	}
}

// insert_rows adds count empty rows before row at (at may equal rows()).
pub fn (mut s Sheet) insert_rows(at int, count int) ! {
	s.edit(true, false, at, count)!
}

// delete_rows removes rows [at, at+count) and keeps at least one row.
pub fn (mut s Sheet) delete_rows(at int, count int) ! {
	s.edit(true, true, at, count)!
}

// insert_cols adds count empty columns before column at (at may equal cols()).
pub fn (mut s Sheet) insert_cols(at int, count int) ! {
	s.edit(false, false, at, count)!
}

// delete_cols removes columns [at, at+count) and keeps at least one column.
pub fn (mut s Sheet) delete_cols(at int, count int) ! {
	s.edit(false, true, at, count)!
}

// clear drops every merge but keeps the size and the merge limit. It swaps in
// a new slice instead of truncating, so a copy sharing the old one is safe.
pub fn (mut s Sheet) clear() ! {
	s.ready()!
	s.list = []Span{}
}

// rows returns the row count, or 0 for an uninitialized sheet.
pub fn (s &Sheet) rows() int {
	return s.nrows
}

// cols returns the column count, or 0 for an uninitialized sheet.
pub fn (s &Sheet) cols() int {
	return s.ncols
}

// merge_count returns the number of merges, or 0 for an uninitialized sheet.
pub fn (s &Sheet) merge_count() int {
	return s.list.len
}

// merges returns the regions sorted by (top, left). The slice is a copy.
pub fn (s &Sheet) merges() []Span {
	return s.list.clone()
}

// cell_info describes a cell; an unmerged cell is its own 1x1 anchor.
pub fn (s &Sheet) cell_info(row int, col int) !CellInfo {
	s.ready()!
	s.check_cell(row, col)!
	box := s.extent(row, col)
	return CellInfo{ row: row, col: col, merged: s.find(row, col) >= 0, is_anchor: row == box.top && col == box.left, span: box }
}

// step moves the cursor out of the current cell or merge in dir and lands on
// the anchor (top-left) of whatever is there. The other coordinate is kept,
// so stepping down through a wide merge stays in the caller's column. At a
// sheet edge the cursor stays, reported as the anchor of the current cell.
pub fn (s &Sheet) step(row int, col int, dir Dir) !Pos {
	s.ready()!
	s.check_cell(row, col)!
	if i64(dir) < 0 || i64(dir) > 3 {
		return error('cellmerge: direction is invalid')
	}
	cur := s.extent(row, col)
	mut r := row
	mut c := col
	match dir {
		.up { r = cur.top - 1 }
		.down { r = cur.bottom + 1 }
		.left { c = cur.left - 1 }
		.right { c = cur.right + 1 }
	}
	if !in_range(r, s.nrows) || !in_range(c, s.ncols) {
		return Pos{ row: cur.top, col: cur.left }
	}
	target := s.extent(r, c)
	return Pos{ row: target.top, col: target.left }
}
