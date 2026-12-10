module dataview

import math
import x.json2

// table_of returns a table with one row for each list of cells, with ids r0, r1 and so on.
fn table_of(rows [][]Cell) !Table {
	mut list := []Row{cap: rows.len}
	for i, cells in rows {
		list << Row{ id: 'r${i}', cells: cells }
	}
	return new_table(if rows.len == 0 { 1 } else { rows[0].len }, list)!
}

fn column_of(cells []Cell) !Table {
	return table_of(cells.map([it]))!
}

fn matching(t Table, op FilterOp, value Cell) ![]int {
	return t.query(Query{ filters: [FilterRule{ op: op, value: value }] })!.row_indices
}

fn matching_ci(t Table, op FilterOp, value Cell) ![]int {
	rule := FilterRule{ op: op, value: value, case_insensitive: true }
	return t.query(Query{ filters: [rule] })!.row_indices
}

fn sorted_by(t Table, key SortKey) ![]int {
	return t.query(Query{ sorts: [key] })!.row_indices
}

// table_error returns the message of a refused table, or '' when it was accepted.
fn table_error(column_count int, rows []Row) string {
	new_table(column_count, rows) or { return err.msg() }
	return ''
}

fn query_error(t Table, q Query) string {
	t.query(q) or { return err.msg() }
	return ''
}

fn group_error(t Table, q Query, column int) string {
	t.group_by(q, column) or { return err.msg() }
	return ''
}

fn row_error(t Table, source_idx int) string {
	t.row_at(source_idx) or { return err.msg() }
	return ''
}

fn id_error(id string) string {
	return table_error(1, [Row{ id: id, cells: [int_cell(1)] }])
}

fn test_zero_value_fails_closed() {
	zero := Table{}
	assert query_error(zero, Query{}).contains('new_table')
	assert group_error(zero, Query{}, 0) != ''
	assert row_error(zero, 0) != ''
	assert zero.row_count() == 0 && zero.column_count() == 0
	assert zero.index_of_id('a') == -1 && zero.index_of_id('') == -1
	assert ViewResult{}.source_to_view(0) == -1
}

fn test_json_decoding_cannot_fill_in_a_table() {
	decoded := json2.decode[Table]('{"initialized":true,"width":1,"rows":[{"id":"bad id","cells":[]}],"index":{"bad id":0}}')!
	assert decoded.row_count() == 0 && decoded.column_count() == 0
	assert decoded.index_of_id('bad id') == -1
	assert query_error(decoded, Query{}).contains('new_table')
	assert group_error(decoded, Query{}, 0) != ''
	assert row_error(decoded, 0) != ''
}

fn test_table_shape_and_limits() {
	for count in [-1, 0, max_columns + 1] {
		assert table_error(count, []) != ''
	}
	wide := new_table(max_columns, [Row{ id: 'a', cells: []Cell{len: max_columns} }])!
	assert wide.column_count() == max_columns
	assert sorted_by(wide, SortKey{ column: max_columns - 1 })! == [0]

	empty := new_table(1, [])!
	view := empty.query(Query{ sorts: [SortKey{}], offset: 3 })!
	assert view.total_rows == 0 && view.filtered_rows == 0
	assert view.row_indices.len == 0 && view.row_ids.len == 0
	assert empty.group_by(Query{}, 0)!.len == 0

	two := [int_cell(1), int_cell(2)]
	assert table_error(2, [Row{ id: 'a', cells: two }]) == ''
	assert table_error(1, [Row{ id: 'a', cells: two }]) != ''
	assert table_error(3, [Row{ id: 'a', cells: two }]) != ''
	assert table_error(2, [Row{ id: 'a', cells: two }, Row{ id: 'b' }]) != ''

	assert table_error(2, [Row{ id: 'a', cells: [int_cell(1), num_cell(math.nan())] }]) != ''
	// num_val does not count in a text cell.
	unused := Cell{ kind: .text, text: 'x', num_val: math.nan() }
	assert table_error(1, [Row{ id: 'a', cells: [unused] }]) == ''
}

fn test_row_limit() {
	mut rows := []Row{cap: max_rows + 1}
	for i in 0 .. max_rows {
		rows << Row{ id: 'r${i}', cells: [int_cell(i)] }
	}
	full := new_table(1, rows)!
	assert full.row_count() == max_rows
	assert full.index_of_id('r65535') == 65535
	last := full.query(Query{ sorts: [SortKey{ dir: .desc }], limit: 2 })!
	assert last.row_indices == [65535, 65534] && last.filtered_rows == max_rows
	assert full.group_by(Query{}, 0)!.len == max_rows
	rows << Row{ id: 'extra', cells: [int_cell(0)] }
	assert table_error(1, rows) != ''
}

fn test_bad_ids_are_refused_without_echo() {
	mut bad := [
		[u8(0xc2)].bytestr(), // Truncated at the end of the string.
		[u8(0xe2), 0x82].bytestr(),
		[u8(0xf0), 0x9f, 0x98].bytestr(),
		[u8(0x80)].bytestr(), // Stray continuation bytes.
		[u8(0xbf)].bytestr(),
		[u8(0xc3), 0x28].bytestr(), // A lead byte without its continuation.
		[u8(0xc0), 0xaf].bytestr(), // Overlong forms.
		[u8(0xc1), 0x81].bytestr(),
		[u8(0xe0), 0x80, 0xaf].bytestr(),
		[u8(0xf0), 0x80, 0x80, 0xaf].bytestr(),
		[u8(0xed), 0xa0, 0x80].bytestr(), // The first and last surrogates.
		[u8(0xed), 0xbf, 0xbf].bytestr(),
		[u8(0xf4), 0x90, 0x80, 0x80].bytestr(), // Above U+10FFFF.
		[u8(0xf8), 0x88, 0x80, 0x80, 0x80].bytestr(),
		[u8(0xff)].bytestr(),
		[u8(0x00)].bytestr(), // The ends of C0, DEL and the ends of C1.
		[u8(0x1f)].bytestr(),
		[u8(0x7f)].bytestr(),
		[u8(0xc2), 0x80].bytestr(),
		[u8(0xc2), 0x9f].bytestr(),
	]
	// All 25 White_Space code points.
	mut spaces := [0x20, 0x85, 0xa0, 0x1680, 0x2028, 0x2029, 0x202f, 0x205f, 0x3000]
	for code in 0x09 .. 0x0e {
		spaces << code
	}
	for code in 0x2000 .. 0x200b {
		spaces << code
	}
	assert spaces.len == 25
	for code in spaces {
		bad << rune(code).str()
	}
	for part in bad {
		for id in [part, 'secret${part}', '${part}secret', 'secret${part}secret'] {
			message := id_error(id)
			assert message != '', 'accepted ${id.bytes()}'
			assert !message.contains('secret')
		}
	}
	assert id_error('') != ''
}

fn test_good_and_repeated_ids() {
	// The neighbors of refused code points, and the ends of each encoded length.
	for code in [0x21, 0x7e, 0xa1, 0x7ff, 0x800, 0x167f, 0x1681, 0x1fff, 0x200b, 0x2027, 0x202a,
		0x2030, 0x2060, 0x3001, 0xd7ff, 0xe000, 0xfffd, 0xffff, 0x10000, 0x10ffff] {
		id := rune(code).str()
		assert id_error(id) == '', 'refused ${code}'
		assert id_error('a${id}z') == ''
	}
	one := [int_cell(1)]
	repeated := table_error(1, [Row{ id: 'secret', cells: one }, Row{ id: 'b', cells: one },
		Row{ id: 'secret', cells: one }])
	assert repeated != '' && !repeated.contains('secret')
	// Ids are compared exactly.
	t := new_table(1, [Row{ id: 'a', cells: one }, Row{ id: 'A', cells: one }])!
	assert t.index_of_id('a') == 0 && t.index_of_id('A') == 1 && t.index_of_id('b') == -1
}

fn test_table_does_not_share_arrays() {
	mut cells := [int_cell(1), int_cell(2)]
	mut rows := [Row{ id: 'a', cells: unsafe { cells } }]
	t := new_table(2, rows)!
	cells[0] = int_cell(9)
	rows[0] = Row{ id: 'changed' }
	assert t.row_at(0)!.id == 'a' && t.row_at(0)!.cells[0].int_val == 1

	got := t.row_at(0)!
	mut returned := unsafe { got.cells }
	returned[1] = int_cell(9)
	assert t.row_at(0)!.cells[1].int_val == 2
	assert row_error(t, -1) != '' && row_error(t, 1) != ''
}

fn test_text_filters() {
	t := column_of([text_cell('Apple'), text_cell('apple pie'), text_cell('PINEAPPLE'), text_cell(''),
		empty_cell(), int_cell(5), num_cell(5), bool_cell(true)])!
	assert matching(t, .eq, text_cell('apple'))! == []
	assert matching_ci(t, .eq, text_cell('aPPLE'))! == [0]
	assert matching(t, .eq, text_cell(''))! == [3]
	assert matching(t, .neq, text_cell('APPLE'))! == [0, 1, 2, 3, 5, 6, 7]
	assert matching_ci(t, .neq, text_cell('APPLE'))! == [1, 2, 3, 5, 6, 7]
	assert matching(t, .contains, text_cell('apple'))! == [1]
	assert matching_ci(t, .contains, text_cell('aPPle'))! == [0, 1, 2]
	assert matching(t, .contains, text_cell(''))! == [0, 1, 2, 3]
	assert matching(t, .starts_with, text_cell('App'))! == [0]
	assert matching_ci(t, .starts_with, text_cell('APP'))! == [0, 1]
	assert matching(t, .gt, text_cell('Apple'))! == [1, 2]
	assert matching(t, .gte, text_cell('Apple'))! == [0, 1, 2]
	assert matching(t, .lt, text_cell('Apple'))! == [3]
	assert matching(t, .lte, text_cell('Apple'))! == [0, 3]
	assert matching(t, .lt, text_cell('B'))! == [0, 3]
	assert matching_ci(t, .lt, text_cell('B'))! == [0, 1, 3]
	assert matching(t, .is_empty, empty_cell())! == [4]
	assert matching(t, .not_empty, empty_cell())! == [0, 1, 2, 3, 5, 6, 7]

	// Only ASCII letters fold.
	accents := column_of([text_cell('Éa'), text_cell('éA')])!
	assert matching_ci(accents, .eq, text_cell('éa'))! == [1]
}

fn test_typed_filters() {
	t := column_of([int_cell(4), int_cell(5), num_cell(5), num_cell(5.5), bool_cell(false),
		bool_cell(true), empty_cell(), text_cell('5')])!
	assert matching(t, .eq, int_cell(5))! == [1]
	assert matching(t, .neq, int_cell(5))! == [0, 2, 3, 4, 5, 7]
	assert matching(t, .gt, int_cell(4))! == [1]
	assert matching(t, .gte, int_cell(4))! == [0, 1]
	assert matching(t, .lt, int_cell(5))! == [0]
	assert matching(t, .lte, int_cell(5))! == [0, 1]
	assert matching(t, .eq, num_cell(5))! == [2]
	assert matching(t, .gt, num_cell(math.inf(-1)))! == [2, 3]
	assert matching(t, .lte, num_cell(5))! == [2]
	assert matching(t, .eq, bool_cell(true))! == [5]
	assert matching(t, .lt, bool_cell(true))! == [4]

	// These integers are the same number as an f64.
	big := column_of([int_cell(9007199254740992), int_cell(9007199254740993)])!
	assert matching(big, .eq, int_cell(9007199254740993))! == [1]
}

fn test_combinators() {
	t := table_of([[int_cell(1), text_cell('x')], [int_cell(1), text_cell('y')],
		[int_cell(2), text_cell('x')], [int_cell(2), text_cell('y')]])!
	rules := [FilterRule{ column: 0, op: .eq, value: int_cell(1) },
		FilterRule{ column: 1, op: .eq, value: text_cell('x') }]
	assert t.query(Query{ filters: rules })!.row_indices == [0]
	assert t.query(Query{ filters: rules, combinator: .or_any })!.row_indices == [0, 1, 2]
	assert t.query(Query{ combinator: .or_any })!.row_indices == [0, 1, 2, 3]
	none_match := [FilterRule{ column: 0, op: .is_empty }, FilterRule{ column: 1, op: .is_empty }]
	assert t.query(Query{ filters: none_match, combinator: .or_any })!.row_indices == []
}

fn test_invalid_queries() {
	t := table_of([[int_cell(1), text_cell('x')]])!
	assert query_error(t, Query{ offset: -1 }) != ''
	assert query_error(t, Query{ limit: -1 }) != ''
	for column in [-1, 2] {
		assert query_error(t, Query{ sorts: [SortKey{ column: column }] }) != ''
		assert query_error(t, Query{ filters: [FilterRule{ column: column, op: .is_empty }] }) != ''
		assert group_error(t, Query{}, column) != ''
	}
	rule := FilterRule{ op: .not_empty }
	assert query_error(t, Query{ filters: []FilterRule{len: max_filters, init: rule} }) == ''
	assert query_error(t, Query{ filters: []FilterRule{len: max_filters + 1, init: rule} }) != ''
	assert query_error(t, Query{ sorts: []SortKey{len: max_sort_keys} }) == ''
	assert query_error(t, Query{ sorts: []SortKey{len: max_sort_keys + 1} }) != ''

	for op in [FilterOp.eq, .neq, .gt, .gte, .lt, .lte, .contains, .starts_with] {
		assert query_error(t, Query{ filters: [FilterRule{ op: op }] }) != ''
		assert query_error(t, Query{ filters: [FilterRule{ op: op, value: num_cell(math.nan()) }] }) != ''
	}
	for op in [FilterOp.contains, .starts_with] {
		assert query_error(t, Query{ filters: [FilterRule{ op: op, value: int_cell(1) }] }) != ''
	}
	for op in [FilterOp.is_empty, .not_empty] {
		assert query_error(t, Query{ filters: [FilterRule{ op: op, value: num_cell(math.nan()) }] }) == ''
	}
	// A refused query leaves the table usable.
	assert t.query(Query{})!.row_ids == ['r0']
}

// The expected order comes from listing the key values in order, without any comparison.
fn test_sorting_by_two_keys_is_stable() {
	mut sizes := []int{len: 34, init: index + 1}
	sizes << 1000
	for size in sizes {
		mut rows := [][]Cell{cap: size}
		for i in 0 .. size {
			rows << [int_cell((i * 7) % 5), int_cell((i * i) % 3)]
		}
		mut expected := []int{cap: size}
		for first in [4, 3, 2, 1, 0] {
			for second in [0, 1, 2] {
				for i in 0 .. size {
					if (i * 7) % 5 == first && (i * i) % 3 == second {
						expected << i
					}
				}
			}
		}
		keys := [SortKey{ column: 0, dir: .desc }, SortKey{ column: 1 }]
		t := table_of(rows)!
		view := t.query(Query{ sorts: keys })!
		assert view.row_indices == expected
		assert view.row_ids == expected.map('r${it}')
	}
}

fn test_empty_cells_keep_their_end() {
	t := column_of([int_cell(2), empty_cell(), int_cell(1), empty_cell(), int_cell(3)])!
	assert sorted_by(t, SortKey{})! == [2, 0, 4, 1, 3]
	assert sorted_by(t, SortKey{ dir: .desc })! == [4, 0, 2, 1, 3]
	assert sorted_by(t, SortKey{ nulls_last: false })! == [1, 3, 2, 0, 4]
	assert sorted_by(t, SortKey{ dir: .desc, nulls_last: false })! == [1, 3, 4, 0, 2]

	// Two empty cells are a tie, which the next key decides.
	pairs := table_of([[empty_cell(), int_cell(2)], [empty_cell(), int_cell(1)],
		[int_cell(1), int_cell(0)]])!
	keys := [SortKey{}, SortKey{ column: 1 }]
	assert pairs.query(Query{ sorts: keys })!.row_indices == [2, 1, 0]
}

fn test_order_of_kinds_text_and_numbers() {
	mixed := column_of([bool_cell(true), num_cell(1.5), int_cell(7), text_cell('z'), bool_cell(false),
		text_cell('a')])!
	assert sorted_by(mixed, SortKey{})! == [5, 3, 2, 1, 4, 0]
	assert sorted_by(mixed, SortKey{ dir: .desc })! == [0, 4, 1, 2, 3, 5]

	letters := column_of(['b', 'B', 'a', 'A', 'b', 'Ab'].map(text_cell(it)))!
	assert sorted_by(letters, SortKey{})! == [3, 5, 1, 2, 0, 4]
	assert sorted_by(letters, SortKey{ case_insensitive: true })! == [2, 3, 5, 0, 1, 4]
	assert sorted_by(letters, SortKey{ dir: .desc, case_insensitive: true })! == [0, 1, 4, 5, 2,
		3]

	numbers := column_of([num_cell(math.inf(1)), num_cell(0), num_cell(-1.5), num_cell(math.inf(-1))])!
	assert sorted_by(numbers, SortKey{})! == [3, 2, 1, 0]
	integers := column_of([int_cell(max_i64), int_cell(0), int_cell(min_i64)])!
	assert sorted_by(integers, SortKey{})! == [2, 1, 0]
}

fn test_pages_and_index_mapping() {
	t := column_of([]int{len: 10, init: index}.map(int_cell(it)))!
	q := Query{
		filters: [FilterRule{ op: .gte, value: int_cell(3) }]
		sorts:   [SortKey{ dir: .desc }]
	}
	page := t.query(Query{ ...q, offset: 2, limit: 3 })!
	assert page.total_rows == 10 && page.filtered_rows == 7
	assert page.row_indices == [7, 6, 5] && page.row_ids == ['r7', 'r6', 'r5']
	for at, source in page.row_indices {
		assert page.source_to_view(source) == at
	}
	for source in [-1, 0, 8, 4, 10] {
		assert page.source_to_view(source) == -1
	}
	assert t.query(q)!.row_indices == [9, 8, 7, 6, 5, 4, 3]
	assert t.query(Query{ ...q, limit: 7 })!.row_indices.len == 7
	assert t.query(Query{ ...q, offset: 6, limit: 3 })!.row_indices == [3]
	assert t.query(Query{ ...q, offset: 1, limit: max_int })!.row_indices == [8, 7, 6, 5, 4, 3]
	for offset in [7, 8, max_int] {
		past := t.query(Query{ ...q, offset: offset, limit: max_int })!
		assert past.row_indices == [] && past.row_ids == [] && past.filtered_rows == 7
	}
}

fn test_groups() {
	t := column_of([text_cell('b'), text_cell('a'), text_cell('b'), empty_cell(), text_cell('A'),
		text_cell('a'), empty_cell(), text_cell('')])!
	groups := t.group_by(Query{}, 0)!
	assert groups.map(it.row_indices) == [[0, 2], [1, 5], [3, 6], [4], [7]]
	assert groups[1].key.text == 'a' && groups[1].row_ids == ['r1', 'r5']
	assert groups[2].key.kind == .empty && groups[4].key.kind == .text

	q := Query{ filters: [FilterRule{ op: .not_empty }], sorts: [SortKey{ case_insensitive: true }] }
	assert t.group_by(q, 0)!.map(it.row_indices) == [[7], [1, 5], [4], [0, 2]]
	assert t.group_by(Query{ filters: [FilterRule{ op: .eq, value: int_cell(1) }] }, 0)!.len == 0
	assert group_error(t, Query{ offset: 1 }, 0) != ''
	assert group_error(t, Query{ limit: 1 }, 0) != ''

	// The sort can use another column than the groups.
	ranked := table_of([[text_cell('x'), int_cell(3)], [text_cell('y'), int_cell(1)],
		[text_cell('x'), int_cell(2)]])!
	assert ranked.group_by(Query{ sorts: [SortKey{ column: 1 }] }, 0)!.map(it.row_indices) == [
		[1],
		[2, 0],
	]
}

fn test_groups_keep_kinds_and_values_apart() {
	kinds := column_of([text_cell('1'), int_cell(1), num_cell(1), bool_cell(true), text_cell('true'),
		text_cell('e'), empty_cell(), bool_cell(false), int_cell(1)])!
	assert kinds.group_by(Query{}, 0)!.map(it.row_indices) == [[0], [1, 8], [2], [3], [4], [5],
		[6], [7]]

	negative_zero := math.f64_from_bits(u64(1) << 63)
	after_one := math.f64_from_bits(math.f64_bits(1.0) + 1)
	numbers := column_of([num_cell(0), num_cell(negative_zero), num_cell(1), num_cell(after_one)])!
	assert numbers.group_by(Query{}, 0)!.map(it.row_indices) == [[0, 1], [2], [3]]
	assert sorted_by(numbers, SortKey{ dir: .desc })! == [3, 2, 0, 1]
}

fn test_readme_example() {
	files := new_table(2, [
		Row{ id: 'a', cells: [text_cell('main.v'), int_cell(120)] },
		Row{ id: 'b', cells: [text_cell('logo.png'), int_cell(900)] },
		Row{ id: 'c', cells: [text_cell('Map.v'), int_cell(120)] },
	])!
	by_size := [SortKey{ column: 1, dir: .desc }, SortKey{ column: 0, case_insensitive: true }]
	view := files.query(Query{ sorts: by_size, offset: 1, limit: 2 })!
	assert view.row_ids == ['a', 'c'] && view.filtered_rows == 3
	assert view.row_indices[1] == 2 && view.source_to_view(2) == 1
}
