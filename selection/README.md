# `ui.selection`

Opt-in pure-V selection model for lists, tables, trees, and file browsers (`import ui.selection`), with zero imports and zero global mutable state. `List` and `TreeView` already handle their own selection; use this for other views, or when a stored selection has to follow a changing item list.

## Usage

```v
import ui.selection

mut sel := selection.new_model(.multi, ['a', 'b', 'c', 'd'])!
sel.select_only('b')! // click
sel.select_range_to('d')! // Shift+click
assert sel.selected_ids() == ['b', 'c', 'd']
sel.sync_items(['d', 'a', 'b'])! // 'c' was removed and the rest reordered
assert sel.selected_ids() == ['d', 'b']
```

## Semantics

- **Pointer**: `select_only` (click) and `toggle` (Cmd/Ctrl+click) make their item the anchor and focus. `select_range_to` (Shift+click) replaces the selection with the inclusive range from the anchor, and `extend_range_to` (Shift+Cmd/Ctrl+click) adds that range; under `.multi` both keep the anchor, or set it to the target when there is none.
- **Keyboard**: `move_focus(delta)` moves focus only, so pass its result to `select_only` when selection should follow focus. `extend_focus(delta)` (Shift+Arrow) moves focus and selects the range from the anchor, or from the previously focused item when there is no anchor. Both stop at the list ends and return an error when there are no items.
- **Modes**: Under `.single`, range calls select the target alone and make it the anchor. Under `.none`, calls that take an id or delta only move focus, and the selection and anchor stay empty. `select_all` requires `.multi`. `set_mode(.single)` keeps the focused item if it is selected, else the first selected item; `set_mode(.none)` clears the selection and anchor.
- **Item changes**: `sync_items` keeps selected ids that are still present and clears a removed anchor. If the focused item was removed, focus moves to the nearest surviving item in the old order (the following one on a tie), else to the new item at the old index, clamped to the list end. Ids left out are deselected, including rows hidden by collapsing a tree branch.
- **Safety**: A model holds up to `max_items` (65536) unique, non-empty, valid UTF-8 ids without Unicode `White_Space` or control characters, so use keys rather than labels or raw file paths. Invalid input and zero-value `Model{}` mutators return an error without changing state or echoing the id. Value copies are fully isolated.
