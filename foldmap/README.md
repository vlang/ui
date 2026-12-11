# foldmap

Opt-in nested code-folding regions with exact document-line <-> visual-row mapping (`import ui.foldmap`). Lines are 0-based. Folding a region hides the lines after its header, `start_line + 1` through `end_line` inclusive, and a folded enclosing region also hides the headers inside it. `doc_to_visual` maps a hidden line to the row of the header of the outermost folded region that hides it, and both `doc_line` and `folded_by` name that header; on a visible line `doc_line` is the line itself and `folded_by` is -1.

- `new(line_count, Options{max_regions})`: `line_count` 0 through 1000000 inclusive; `max_regions` 1 through 16384 inclusive (default 4096).
- `set_regions`: atomic. Needs `0 <= start_line < end_line < line_count`, at most `max_regions`, unique starts, no partial overlap, depth 0 through 64 inclusive (top level is 0). Sorts by start; exact `(start_line, end_line)` matches keep their folded flag.
- `fold`/`unfold`/`toggle` need a region starting at that line; `fold_to_level(d)` takes `d` 0 through 64 inclusive (folds depth >= d, unfolds the rest); `reveal_line` unfolds every folded region with `start_line < line <= end_line`.
- `apply_edit(at, deleted, inserted)`: `at` 0 through `line_count` inclusive, both counts >= 0, `at + deleted <= line_count`, result <= 1000000 lines. A region is dropped iff its start or end line is deleted; other endpoints are renumbered, so enclosing regions grow or shrink.
- `doc_to_visual`, `is_line_hidden`, `reveal_line` take lines 0 through `line_count - 1` inclusive; `visual_to_doc` takes rows 0 through `visible_line_count() - 1`; `visible_slice(first, limit)` takes `first >= 0` and `limit` 0 through `max_slice_rows` (4096) inclusive, and returns `[]` when `first` is at or past the end.
- A zero `FoldMap` or one decoded by `x.json2` is uninitialized: every `!` method fails with `foldmap: not initialized`, readers return 0 or empty. Errors are fixed ASCII text and never echo input.
- Copy-on-write: `mut b := a` shares slice storage until one side is edited; every mutator replaces the region list with a clone or a freshly built list before writing, so editing `a` leaves `b` unchanged and the reverse. `regions()` returns a copy. Cost with R regions: `doc_to_visual`, `is_line_hidden` and `visual_to_doc` O(log R); `visible_slice` O(log R + limit); `regions()`, fold changes and `apply_edit` O(R); `set_regions` O(R log R).

```v
module main

import ui.foldmap

fn main() {
	mut m := foldmap.new(10, foldmap.Options{}) or { panic('new failed') }
	m.set_regions([foldmap.Region{ start_line: 1, end_line: 4 }]) or { panic('set failed') }
	changed := m.fold(1) or { panic('fold failed') }
	pos := m.doc_to_visual(3) or { panic('map failed') }
	back := m.visual_to_doc(2) or { panic('row failed') }
	if !changed || m.visible_line_count() != 7 || !pos.hidden || pos.folded_by != 1 || pos.visual_row != 1 || back != 5 {
		panic('unexpected fold mapping')
	}
}
```
