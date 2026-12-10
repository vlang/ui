# `ui.transferlist`

Opt-in state for a dual-pane transfer list (`import ui.transferlist`), such as assigning roles or permissions, picking table columns, allowing tools for an agent or tagging many items at once. It has no imports and no global state, and it draws nothing: the application shows `visible(.source)` and `visible(.target)` and calls these functions from its buttons, keys and scripts.

```v
import ui.transferlist

mut roles := transferlist.new(max_target: 2)!
roles.add(id: 'admin', label: 'Administrator', group: 'Staff', pane: .target, locked: true)!
roles.add(id: 'editor', label: 'Editor', group: 'Staff')!
roles.add(id: 'viewer', label: 'Viewer', group: 'Guests')!
roles.set_filter(.source, 'STAFF')!
checked := roles.check_all_visible(.source)!
moved := roles.move_checked(.source)!
assert checked == 1 && moved == 1 && roles.items(.target).map(it.id) == ['admin', 'editor']
if _ := roles.move_item('viewer', .target) {
	panic('the target pane holds at most 2 items')
}
```

## Semantics

- **Items**: `add` appends an unchecked item to the end of its pane. An id has 1 to 128 bytes, is unique across both panes and is compared byte for byte. A label has 1 to 256 bytes and a group 0 to 256. A list holds at most `max_items` items (256 by default, up to 4096) and its target pane at most `max_target` (256 by default, 0 to `max_items`), so a smaller `max_items` needs a `max_target` too.
- **Filters**: `set_filter` takes 0 to 256 bytes. An item is visible when its label, id or group contains the filter of its pane, comparing A-Z as a-z, and an empty filter shows every item. A filter never changes checked marks, so hidden items stay checked.
- **Checking**: `set_checked` and `toggle_checked` change the mark of one item, visible or not. `check_range` needs both ends visible in the pane, takes them in either order and checks the unlocked visible items between them, inclusive. `check_all_visible` checks every unlocked visible item. Both return how many items they newly checked. `clear_checked` unchecks every item of a pane, hidden ones too, and returns how many.
- **Moving**: `move_checked` moves the visible, checked, unlocked items of a pane, `move_all_visible` every visible unlocked one, and both return how many. `move_item` moves one item, visible or not, and returns false when it is already in that pane. Moved items go to the end of the other pane in their order, unchecked. A move that would put more than `max_target` items in the target pane fails and moves nothing. `reorder_target` moves a target item to an index in the whole pane, counted after the item is taken out, and keeps its mark.
- **Locking**: `set_locked` locks or unlocks an item, and locking unchecks it. `set_checked`, `toggle_checked`, `move_item`, `reorder_target` and `remove` fail on a locked item, and the calls on a whole pane skip it. `remove` returns false when no item has the id.
- **Safety**: ids, labels, groups and filters are UTF-8 (RFC 3629) without control characters, U+2028, U+2029 or the 12 bidi controls such as U+202E, and ids have no white space either. A changing call fails on a malformed value or a `Pane` cast from another number, and, except for `add` and `remove`, on an id no item has. A failed call changes nothing, its error never repeats the input, and copies of a list never share items. `TransferList{}` and a value decoded from JSON fail in every changing call; the read-only calls return empty or zero results for them, for an unknown `Pane` and, from `find`, for a malformed id.
