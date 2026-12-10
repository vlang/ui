module pivot

// Hard ceilings keep sums far below the i64 range: 16384 records of at most
// 1e12 add up to 1.64e16, so no aggregate can overflow.
pub const max_records_limit = 16384
pub const default_max_records = 4096
pub const max_headers_limit = 256
pub const default_max_headers = 128
pub const max_key_bytes = 64
pub const max_value = i64(1_000_000_000_000)

const err_uninit = 'pivot: uninitialized'
const err_options = 'pivot: invalid options'
const err_key = 'pivot: invalid key'
const err_value = 'pivot: value out of range'
const err_records = 'pivot: record limit reached'
const err_rows = 'pivot: row limit reached'
const err_cols = 'pivot: column limit reached'
const err_query = 'pivot: invalid query'

pub enum Agg {
	sum
	count
	min
	max
	mean_floor
}

// SortAxis orders headers; total_* compare the totals' Cell.value and break
// ties by byte-order key so output never depends on insertion order.
pub enum SortAxis {
	key_asc
	key_desc
	total_desc
	total_asc
}

pub struct Options {
pub:
	max_records int = default_max_records
	max_rows    int = default_max_headers
	max_cols    int = default_max_headers
}

pub struct Record {
pub:
	row_key string
	col_key string
	value   i64
}

pub struct Query {
pub:
	agg      Agg
	row_sort SortAxis
	col_sort SortAxis
}

// Cell: value is the Query.agg metric, 0 when has_value is false.
pub struct Cell {
pub mut:
	count     int
	sum       i64
	min       i64
	max       i64
	value     i64
	has_value bool
}

// Table totals are computed from the raw records of each slice, so a
// min, max, or mean_floor total is never a mean of means.
pub struct Table {
pub mut:
	rows        []string
	cols        []string
	cells       [][]Cell
	row_totals  []Cell
	col_totals  []Cell
	grand_total Cell
}

// Pivot: skipped private fields make a zero or decoded instance unusable.
// Copies share storage at first; mutators replace it, so edits stay separate.
pub struct Pivot {
mut:
	initialized bool     @[skip]
	max_records int      @[skip]
	max_rows    int      @[skip]
	max_cols    int      @[skip]
	recs        []Record @[skip]
}

// new validates the limits once so later calls can trust them.
pub fn new(opts Options) !Pivot {
	if opts.max_records < 1 || opts.max_records > max_records_limit || opts.max_rows < 1
		|| opts.max_rows > max_headers_limit || opts.max_cols < 1
		|| opts.max_cols > max_headers_limit {
		return error(err_options)
	}
	return Pivot{
		initialized: true
		max_records: opts.max_records
		max_rows:    opts.max_rows
		max_cols:    opts.max_cols
	}
}

// add copies the stored records and rescans them against up to 512 distinct
// keys on every accepted call. Use add_batch for bulk loads.
pub fn (mut p Pivot) add(rec Record) ! {
	p.add_batch([rec])!
}

// add_batch is all-or-nothing: every check runs before p is touched.
pub fn (mut p Pivot) add_batch(records []Record) ! {
	if !p.initialized {
		return error(err_uninit)
	}
	if records.len > p.max_records - p.recs.len {
		return error(err_records)
	}
	for r in records {
		if !valid_key(r.row_key) || !valid_key(r.col_key) {
			return error(err_key)
		}
		if r.value < -max_value || r.value > max_value {
			return error(err_value)
		}
	}
	mut rows := []string{}
	mut cols := []string{}
	collect(mut rows, mut cols, p.recs)
	collect(mut rows, mut cols, records)
	if rows.len > p.max_rows {
		return error(err_rows)
	}
	if cols.len > p.max_cols {
		return error(err_cols)
	}
	mut next := []Record{cap: p.recs.len + records.len}
	next << p.recs
	next << records
	p.recs = next
}

// clear keeps the limits; a new array leaves other copies unchanged.
pub fn (mut p Pivot) clear() ! {
	if !p.initialized {
		return error(err_uninit)
	}
	p.recs = []Record{}
}

// record_count is 0 for a zero or decoded Pivot.
pub fn (p Pivot) record_count() int {
	return p.recs.len
}

// records returns a detached copy.
pub fn (p Pivot) records() []Record {
	return p.recs.clone()
}

// build aggregates every record and sorts both axes.
pub fn (p Pivot) build(q Query) !Table {
	if !p.initialized {
		return error(err_uninit)
	}
	if !in_range(int(q.agg), int(Agg.mean_floor)) || !in_range(int(q.row_sort), int(SortAxis.total_asc))
		|| !in_range(int(q.col_sort), int(SortAxis.total_asc)) {
		return error(err_query)
	}
	mut rows := []string{}
	mut cols := []string{}
	collect(mut rows, mut cols, p.recs)
	mut cells := [][]Cell{}
	for _ in rows {
		cells << []Cell{len: cols.len}
	}
	mut rt := []Cell{len: rows.len}
	mut ct := []Cell{len: cols.len}
	mut grand := Cell{}
	for r in p.recs {
		ri := index_of(rows, r.row_key)
		ci := index_of(cols, r.col_key)
		cells[ri][ci].put(r.value, q.agg)
		rt[ri].put(r.value, q.agg)
		ct[ci].put(r.value, q.agg)
		grand.put(r.value, q.agg)
	}
	ro := order(q.row_sort, rows, rt)
	co := order(q.col_sort, cols, ct)
	mut t := Table{
		grand_total: grand
	}
	for j in co {
		t.cols << cols[j]
		t.col_totals << ct[j]
	}
	for i in ro {
		t.rows << rows[i]
		t.row_totals << rt[i]
		mut line := []Cell{}
		for j in co {
			line << cells[i][j]
		}
		t.cells << line
	}
	return t
}

// cell_at looks a cell up by key; the bounds guard tolerates hand-built tables.
pub fn (t Table) cell_at(row_key string, col_key string) ?Cell {
	ri := index_of(t.rows, row_key)
	ci := index_of(t.cols, col_key)
	if ri < 0 || ci < 0 || ri >= t.cells.len || ci >= t.cells[ri].len {
		return none
	}
	return t.cells[ri][ci]
}

// put keeps value current after every record so no finishing pass is needed.
fn (mut c Cell) put(v i64, a Agg) {
	if c.count == 0 || v < c.min {
		c.min = v
	}
	if c.count == 0 || v > c.max {
		c.max = v
	}
	c.count++
	c.sum += v
	c.has_value = true
	n := i64(c.count)
	c.value = match a {
		.sum { c.sum }
		.count { n }
		.min { c.min }
		.max { c.max }
		// C division truncates toward zero; step down for negative remainders.
		.mean_floor { c.sum / n - if c.sum % n < 0 { i64(1) } else { i64(0) } }
	}
}

fn in_range(v int, hi int) bool {
	return v >= 0 && v <= hi
}

fn index_of(list []string, key string) int {
	for i, x in list {
		if x == key {
			return i
		}
	}
	return -1
}

// collect adds unseen keys in first-seen order.
fn collect(mut rows []string, mut cols []string, recs []Record) {
	for r in recs {
		if index_of(rows, r.row_key) < 0 {
			rows << r.row_key
		}
		if index_of(cols, r.col_key) < 0 {
			cols << r.col_key
		}
	}
}

fn before(axis SortAxis, keys []string, totals []Cell, a int, b int) bool {
	if axis == .key_asc {
		return keys[a] < keys[b]
	}
	if axis == .key_desc {
		return keys[a] > keys[b]
	}
	x := totals[a].value
	y := totals[b].value
	if x != y {
		return if axis == .total_desc { x > y } else { x < y }
	}
	return keys[a] < keys[b]
}

// order is an insertion sort; headers are capped at 256 so it is cheap.
fn order(axis SortAxis, keys []string, totals []Cell) []int {
	mut idx := []int{}
	for i in 0 .. keys.len {
		idx << i
		mut j := idx.len - 1
		for j > 0 && before(axis, keys, totals, idx[j], idx[j - 1]) {
			idx[j], idx[j - 1] = idx[j - 1], idx[j]
			j--
		}
	}
	return idx
}

// forbidden_cp: C1 controls, other Unicode White_Space characters, line
// separators, and the 12 bidirectional controls.
fn forbidden_cp(cp int) bool {
	return (cp >= 0x80 && cp <= 0xa0) || cp == 0x61c || cp == 0x1680
		|| (cp >= 0x2000 && cp <= 0x200a) || cp == 0x200e || cp == 0x200f
		|| (cp >= 0x2028 && cp <= 0x202f) || cp == 0x205f || (cp >= 0x2066 && cp <= 0x2069)
		|| cp == 0x3000
}

// valid_key accepts strict RFC 3629 UTF-8. Interior ASCII spaces are allowed
// ('North America'); edge spaces are not, so 'a' and 'a ' cannot both be headers.
fn valid_key(s string) bool {
	if s == '' || s.len > max_key_bytes || s[0] == ` ` || s[s.len - 1] == ` ` {
		return false
	}
	mut i := 0
	for i < s.len {
		c := int(s[i])
		mut n := 0
		mut cp := c
		if c < 0x80 {
			if c < 0x20 || c == 0x7f {
				return false
			}
			i++
			continue
		} else if c >= 0xc2 && c <= 0xdf {
			n = 1
			cp = c & 0x1f
		} else if c >= 0xe0 && c <= 0xef {
			n = 2
			cp = c & 0x0f
		} else if c >= 0xf0 && c <= 0xf4 {
			n = 3
			cp = c & 0x07
		} else {
			return false
		}
		if n >= s.len - i {
			return false
		}
		for k in 1 .. n + 1 {
			b := int(s[i + k])
			if b & 0xc0 != 0x80 {
				return false
			}
			cp = cp * 64 + (b & 0x3f)
		}
		if (n == 2 && cp < 0x800) || (n == 3 && (cp < 0x10000 || cp > 0x10ffff)) {
			return false
		}
		if (cp >= 0xd800 && cp <= 0xdfff) || forbidden_cp(cp) {
			return false
		}
		i += n + 1
	}
	return true
}
