# `ui.dataview`

Opt-in filtering, sorting, grouping and paging for table rows (`import ui.dataview`). It imports only `math`, has no global state and draws nothing. Results are indices into the source rows, so a `DataTable` row function can show view row `i` as source row `view.row_indices[i]`.

## Usage

```v
import ui.dataview

files := dataview.new_table(2, [
	dataview.Row{ id: 'a', cells: [dataview.text_cell('main.v'), dataview.int_cell(120)] },
	dataview.Row{ id: 'b', cells: [dataview.text_cell('logo.png'), dataview.int_cell(900)] },
	dataview.Row{ id: 'c', cells: [dataview.text_cell('Map.v'), dataview.int_cell(120)] },
])!
by_size := [dataview.SortKey{ column: 1, dir: .desc }, dataview.SortKey{ column: 0, case_insensitive: true }]
view := files.query(dataview.Query{ sorts: by_size, offset: 1, limit: 2 })!
assert view.row_ids == ['a', 'c'] && view.filtered_rows == 3
assert view.row_indices[1] == 2 && view.source_to_view(2) == 1
```

## Semantics

- **Cells**: a cell is empty, text, integer, number or boolean. Kinds order in that sequence and are never equal, so `int_cell(1)` differs from `num_cell(1)`; use one kind per column. An empty string is text, not an empty cell. NaN is an error, and infinities are allowed.
- **Filters**: rows pass all rules (`.and_all`) or at least one (`.or_any`). Empty cells pass only `is_empty`, not even `neq`. Cells of another kind than the value pass only `neq` and `not_empty`. `contains` and `starts_with` need a text value.
- **Sorting**: the first key counts most, and ties keep the source order in both directions. `nulls_last` (the default) keeps empty cells at the end for `.asc` and `.desc`; `false` keeps them at the start. Text orders by bytes, so `Item 10` comes before `Item 9`. `case_insensitive` folds ASCII letters only.
- **Pages**: `offset` and `limit` apply last, and `limit: 0` means no limit. `filtered_rows` counts all pages. `source_to_view` is relative to the page and returns -1 for a row that is not on it.
- **Groups**: `group_by` filters and sorts first, and groups appear in the order of their first row. It refuses `offset` and `limit`. Text has to match exactly, and empty cells form one group.
- **Safety**: row ids are unique UTF-8 without white space or control characters, and errors do not repeat them. The `max_*` limits are 65536 rows, 64 columns, 16 sort keys and 32 filters. A table owns a copy of its rows and never changes, and `Table{}` or a table decoded from JSON fails closed: `query`, `group_by` and `row_at` return errors.
