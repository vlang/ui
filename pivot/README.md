# pivot

Opt-in integer cross-tabulation: group `(row, column, value)` records into a grid with row, column, and grand totals, using exact `i64` arithmetic. Values lie in `-max_value` through `max_value` (1e12), both included, and at most `max_records_limit` (16384) records are kept, so sums cannot overflow. `Options` sets `max_records` (4096 by default) and the header limits `max_rows` and `max_cols` (each 128 by default, at most `max_headers_limit`, 256).

Headers are non-empty single-line strict UTF-8 of at most `max_key_bytes` (64) bytes. Interior ASCII spaces are allowed ('North America'); edge spaces, C0, DEL, C1, other Unicode White_Space characters, U+2028, U+2029, and the 12 bidirectional controls are refused.

`build` returns a `Table`, and `cell_at` finds a cell by its row and column key, or returns `none` for a key the table lacks. A cell without records has `has_value == false` and every number `0`. `mean_floor` is the exact floor, also for negative sums. Totals come from the raw records of each slice, never a mean of means. Sorting by total breaks ties by byte-order key.

`add_batch` is all-or-nothing. Each `add` copies the stored records and rescans their keys, so prefer `add_batch` for bulk loads. With V's default value semantics, `mut b := a` shares storage at first. `add`, `add_batch`, and `clear` write to a new array, so editing either copy leaves the other unchanged. Callers compiled with `-ownership` follow V's move rules. On a zero or JSON-decoded `Pivot`, `add`, `add_batch`, `clear`, and `build` return an error, `record_count` returns `0`, and `records` returns an empty array.

```v
import ui.pivot

fn main() {
	mut p := pivot.new(pivot.Options{})!
	p.add_batch([pivot.Record{'North America', 'Q1', 10}, pivot.Record{'North America', 'Q2', -7},
		pivot.Record{'Europe', 'Q1', 4}, pivot.Record{'Europe', 'Q1', 5}])!
	t := p.build(pivot.Query{ agg: .sum, row_sort: .total_desc })!
	if t.rows != ['Europe', 'North America'] || t.grand_total.sum != 12 {
		panic('unexpected table')
	}
	eu := t.cell_at('Europe', 'Q1') or { panic('missing cell') }
	if eu.count != 2 || eu.value != 9 {
		panic('unexpected cell')
	}
}
```
