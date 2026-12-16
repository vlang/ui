// Module dataview filters, sorts, groups and pages table rows, and reports the result as
// indices into the source rows. It imports only math, has no global state and draws nothing.
module dataview

import math

pub const max_rows = 65536 // Rows in one Table.
pub const max_columns = 64 // Columns in one Table.
pub const max_sort_keys = 16 // Sort keys in one Query.
pub const max_filters = 32 // Filter rules in one Query.

// CellKind says which value a Cell holds. Cells of different kinds are never equal and order
// by kind, in the order below, so a column with mixed kinds still has one fixed order.
pub enum CellKind {
	empty
	text
	integer
	number
	boolean
}

// Cell is one typed value. Only the field that belongs to kind counts.
pub struct Cell {
pub:
	kind     CellKind
	text     string
	int_val  i64
	num_val  f64 // Never NaN, which has no place in an order.
	bool_val bool
}

// empty_cell returns a cell without a value. An empty string is a text value instead.
pub fn empty_cell() Cell {
	return Cell{}
}

// text_cell returns a text cell.
pub fn text_cell(s string) Cell {
	return Cell{ kind: .text, text: s }
}

// int_cell returns an integer cell.
pub fn int_cell(v i64) Cell {
	return Cell{ kind: .integer, int_val: v }
}

// num_cell returns a number cell. new_table and queries accept infinities and refuse NaN.
pub fn num_cell(v f64) Cell {
	return Cell{ kind: .number, num_val: v }
}

// bool_cell returns a boolean cell. false orders before true.
pub fn bool_cell(v bool) Cell {
	return Cell{ kind: .boolean, bool_val: v }
}

pub struct Row {
pub:
	id    string // Unique in the table.
	cells []Cell // One for each column.
}

pub enum SortDir {
	asc
	desc
}

// SortKey sorts by one column. nulls_last places empty cells the same way in both directions.
pub struct SortKey {
pub:
	column           int
	dir              SortDir
	nulls_last       bool = true
	case_insensitive bool // Ignore the case of ASCII letters in text.
}

pub enum FilterOp {
	eq
	neq
	contains
	starts_with
	gt
	gte
	lt
	lte
	is_empty
	not_empty
}

// FilterRule tests one column. An empty cell passes only is_empty.
pub struct FilterRule {
pub:
	column           int
	op               FilterOp
	value            Cell // Other kinds only pass neq. Not used by is_empty and not_empty.
	case_insensitive bool // Ignore the case of ASCII letters in text.
}

pub enum Combinator {
	and_all
	or_any
}

// Query selects and orders rows. The zero value returns every row in source order.
pub struct Query {
pub:
	filters    []FilterRule // Without any, every row passes.
	combinator Combinator = .and_all // Pass every filter, or at least one.
	sorts      []SortKey // The first key counts most. Ties keep their source order.
	offset     int       // Rows to skip after filtering and sorting.
	limit      int       // The most rows to return, or 0 for all.
}

// ViewResult is one page of a query. View index i shows source row row_indices[i].
pub struct ViewResult {
pub:
	total_rows    int // Rows in the table.
	filtered_rows int // Rows that passed the filters, on every page.
	row_indices   []int
	row_ids       []string
}

// source_to_view returns where a source row is on this page, or -1 when it is not on it.
pub fn (v &ViewResult) source_to_view(source_idx int) int {
	return v.row_indices.index(source_idx)
}

// Group holds the rows with equal cells in the grouped column, in sorted order.
pub struct Group {
pub:
	key         Cell
	row_indices []int
	row_ids     []string
}

// Table is a validated copy of the source rows that never changes. Construct it with
// new_table: Table{} fails closed, and so does one decoded from JSON, which skips every field.
pub struct Table {
	initialized bool           @[skip]
	width       int            @[skip]
	rows        []Row          @[skip]
	index       map[string]int @[skip] // Source index by row id.
}

// new_table copies rows after checking that each has column_count cells, no NaN and a unique
// id. Ids are UTF-8 without white space or control characters. Errors never repeat an id.
pub fn new_table(column_count int, rows []Row) !Table {
	if column_count < 1 || column_count > max_columns || rows.len > max_rows {
		return error('dataview: table must have 1 to ${max_columns} columns and at most ${max_rows} rows')
	}
	mut own := []Row{cap: rows.len}
	mut index := map[string]int{}
	for i, row in rows {
		if !is_id(row.id) || row.id in index {
			return error('dataview: row ${i} needs a unique UTF-8 id without white space or control characters')
		}
		if row.cells.len != column_count || row.cells.any(is_nan_cell(it)) {
			return error('dataview: row ${i} must have ${column_count} cells and no NaN')
		}
		index[row.id] = i
		own << Row{ id: row.id, cells: row.cells.clone() }
	}
	return Table{ initialized: true, width: column_count, rows: own, index: index }
}

// row_count returns the number of source rows.
pub fn (t &Table) row_count() int {
	return t.rows.len
}

// column_count returns the number of cells in each row.
pub fn (t &Table) column_count() int {
	return t.width
}

// row_at returns a copy of the source row at source_idx.
pub fn (t &Table) row_at(source_idx int) !Row {
	if source_idx < 0 || source_idx >= t.rows.len {
		return error('dataview: row index is out of range')
	}
	return Row{ id: t.rows[source_idx].id, cells: t.rows[source_idx].cells.clone() }
}

// index_of_id returns the source index of the row with this id, or -1 without one.
pub fn (t &Table) index_of_id(id string) int {
	return t.index[id] or { -1 }
}

// query filters, then sorts, then cuts out the page. An offset past the end is an empty page.
pub fn (t &Table) query(q Query) !ViewResult {
	order := t.select_rows(q)!
	rest := order[math.min(q.offset, order.len)..]
	page := if q.limit == 0 || q.limit > rest.len { rest.clone() } else { rest[..q.limit].clone() }
	return ViewResult{
		total_rows:    t.rows.len
		filtered_rows: order.len
		row_indices:   page
		row_ids:       page.map(t.rows[it].id)
	}
}

// group_by filters and sorts like query, then gathers rows with equal cells in column. Groups
// keep the order of their first rows. Pages could split a group, so offset and limit are errors.
pub fn (t &Table) group_by(q Query, column int) ![]Group {
	t.check_column(column)!
	if q.offset != 0 || q.limit != 0 {
		return error('dataview: group_by takes no offset or limit')
	}
	mut members := map[string][]int{} // Iterates in the order the keys were added.
	for idx in t.select_rows(q)! {
		members[group_key(t.rows[idx].cells[column])] << idx
	}
	mut groups := []Group{cap: members.len}
	for _, indices in members {
		key := t.rows[indices[0]].cells[column]
		// V 0.5.2 generates invalid C for this map call inside the appended literal.
		row_ids := indices.map(t.rows[it].id)
		groups << Group{ key: key, row_indices: indices.clone(), row_ids: row_ids }
	}
	return groups
}

fn (t &Table) check_column(column int) ! {
	if column < 0 || column >= t.width {
		return error('dataview: column index is out of range')
	}
}

// select_rows checks q and returns the source indices of the rows that pass, in sorted order.
fn (t &Table) select_rows(q Query) ![]int {
	if !t.initialized {
		return error('dataview: table must be created with new_table')
	}
	if q.offset < 0 || q.limit < 0 || q.filters.len > max_filters || q.sorts.len > max_sort_keys {
		return error('dataview: query has a negative offset or limit, over ${max_filters} filters or over ${max_sort_keys} sort keys')
	}
	for key in q.sorts {
		t.check_column(key.column)!
	}
	for rule in q.filters {
		t.check_column(rule.column)!
		if rule.op in [.contains, .starts_with] && rule.value.kind != .text {
			return error('dataview: contains and starts_with need a text value')
		}
		if rule.op !in [.is_empty, .not_empty]
			&& (rule.value.kind == .empty || is_nan_cell(rule.value)) {
			return error('dataview: filter value must not be empty or NaN')
		}
	}
	mut kept := []int{}
	for i, row in t.rows {
		hits := q.filters.count(it.matches(row.cells[it.column]))
		if hits == q.filters.len || (hits > 0 && q.combinator == .or_any) {
			kept << i
		}
	}
	return t.merge_sort(kept, q.sorts)
}

fn (rule &FilterRule) matches(cell Cell) bool {
	if cell.kind == .empty {
		return rule.op == .is_empty
	}
	want := rule.value
	same := cell.kind == want.kind
	fold := rule.case_insensitive
	return match rule.op {
		.is_empty { false }
		.not_empty { true }
		.eq { compare_cells(cell, want, fold) == 0 }
		.neq { compare_cells(cell, want, fold) != 0 }
		.gt { same && compare_cells(cell, want, fold) > 0 }
		.gte { same && compare_cells(cell, want, fold) >= 0 }
		.lt { same && compare_cells(cell, want, fold) < 0 }
		.lte { same && compare_cells(cell, want, fold) <= 0 }
		.contains { same && fold_text(cell.text, fold).contains(fold_text(want.text, fold)) }
		.starts_with { same && fold_text(cell.text, fold).starts_with(fold_text(want.text, fold)) }
	}
}

fn (t &Table) merge_sort(indices []int, sorts []SortKey) []int {
	mut src := indices.clone()
	mut dst := indices.clone()
	for run := 1; run < src.len; run *= 2 {
		for low := 0; low < src.len; low += 2 * run {
			middle := math.min(low + run, src.len)
			high := math.min(middle + run, src.len)
			mut left := low
			for at in low .. high {
				right := middle + at - left
				// Taking the left row on a tie is what makes the sort stable.
				take_left := right == high
					|| (left < middle && t.compare_rows(src[left], src[right], sorts) <= 0)
				dst[at] = if take_left { src[left] } else { src[right] }
				left += int(take_left)
			}
		}
		src = dst.clone()
	}
	return src
}

fn (t &Table) compare_rows(a int, b int, sorts []SortKey) int {
	for key in sorts {
		x := t.rows[a].cells[key.column]
		y := t.rows[b].cells[key.column]
		// Empty cells are placed before dir applies, so descending does not move them.
		if x.kind != y.kind && (x.kind == .empty || y.kind == .empty) {
			return if (x.kind == .empty) == key.nulls_last { 1 } else { -1 }
		}
		result := compare_cells(x, y, key.case_insensitive)
		if result != 0 {
			return if key.dir == .desc { -result } else { result }
		}
	}
	return 0
}

fn compare_cells(a Cell, b Cell, fold bool) int {
	if a.kind != b.kind {
		return order_of(int(a.kind), int(b.kind))
	}
	return match a.kind {
		.empty { 0 }
		.text { compare_text(a.text, b.text, fold) }
		.integer { order_of(a.int_val, b.int_val) }
		.number { order_of(a.num_val, b.num_val) }
		.boolean { order_of(int(a.bool_val), int(b.bool_val)) }
	}
}

fn order_of[T](a T, b T) int {
	return int(a > b) - int(a < b)
}

// compare_text orders by bytes, and folds in place so that a sort does not allocate.
fn compare_text(a string, b string, fold bool) int {
	for i in 0 .. math.min(a.len, b.len) {
		x := if fold && a[i].is_capital() { a[i] + 32 } else { a[i] }
		y := if fold && b[i].is_capital() { b[i] + 32 } else { b[i] }
		if x != y {
			return order_of(x, y)
		}
	}
	return order_of(a.len, b.len)
}

fn fold_text(text string, fold bool) string {
	return if fold { text.to_lower_ascii() } else { text }
}

fn is_nan_cell(cell Cell) bool {
	return cell.kind == .number && math.is_nan(cell.num_val)
}

// group_key returns equal strings for equal cells only. The first letter keeps kinds apart.
fn group_key(cell Cell) string {
	bits := if cell.num_val == 0 { u64(0) } else { math.f64_bits(cell.num_val) } // -0.0 equals 0.0.
	return match cell.kind {
		.empty { 'e' }
		.text { 't${cell.text}' }
		.integer { 'i${cell.int_val}' }
		.number { 'n${bits}' }
		.boolean { 'b${cell.bool_val}' }
	}
}

// is_id takes UTF-8 without control characters or any of the 25 White_Space code points.
fn is_id(text string) bool {
	runes := text.runes()
	for r in runes {
		if r <= 0x20 || (r >= 0x7f && r <= 0xa0) || (r >= 0x2000 && r <= 0x200a)
			|| r in [rune(0x1680), 0x2028, 0x2029, 0x202f, 0x205f, 0x3000] {
			return false
		}
	}
	// Encoding writes only well-formed UTF-8, so malformed bytes do not come back unchanged.
	return text != '' && runes.string() == text
}
