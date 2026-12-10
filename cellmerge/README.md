# cellmerge: opt-in merged-cell ledger for a bounded grid (`import ui.cellmerge`)
- Bounds, all ends included: rows 1 through 65536, cols 1 through 1024, max_merges 1 through 4096 (default 512). A `Span` is 0-based inclusive; a merged `Span` lies inside the sheet, covers at least two cells and shares no cell with another merge.
- `insert_*`: `at` 0 through the size, both included, count 0 through the room left. Inserting between two lines of a merge stretches it, before its first line moves it, after its last line leaves it.
- `delete_*`: `at` 0 through the size, count up to the lines after `at`, and one line must remain. A merge loses the deleted lines, and one left with a single cell or none is dropped.
- Invalid arguments return a fixed error that never echoes input and change nothing. The zero value and a JSON-decoded `Sheet` (all fields `@[skip]`) are uninitialized: fallible methods return an error; `rows()`, `cols()`, `merge_count()` give 0 and `merges()` is empty.
- `step` leaves the current cell or merge in `dir`, looks at the next cell in the caller's row or column and returns the anchor of what covers it; at an edge it returns the anchor of the current cell or merge. A `Dir` outside its four values is an error. `merges()` is a copy sorted by (top, left).
- Copy-on-write: `mut b := a` shares the merge slice at first; every mutator writes only into a fresh slice and then swaps it in, so editing `a` leaves `b` unchanged and vice versa. The stored slice and the copy from `merges()` have no spare capacity (cap equals len). Lookups and `unmerge_at` cost O(m) in the merge count m; `merge`, inserts and deletes cost O(m log m).

This example uses V's default value semantics. In a consumer built with `-ownership`, `mut b := a` moves `a` instead of copying it; the read methods borrow the sheet and never move it.

```v
module main
import ui.cellmerge
fn main() {
	mut a := cellmerge.new(rows: 4, cols: 4)!
	a.merge(cellmerge.Span{ top: 1, left: 1, bottom: 2, right: 2 })!
	mut b := a
	b.insert_rows(0, 1)!
	if a.merges()[0].top != 1 || b.merges()[0].top != 2 { panic('copies are not isolated') }
	pos := a.step(0, 1, .down)!
	if pos.row != 1 || pos.col != 1 { panic('step missed the anchor') }
	a.merge(cellmerge.Span{ top: 2, left: 2, bottom: 3, right: 3 }) or { return }
	panic('overlap was accepted')
}
```
