# focus

`ui.focus` provides 2D spatial directional focus navigation, HTML-style `tab_index` Tab/Shift+Tab ordering, and copy-on-write roving focus memory per container group. It complements `ui.FocusTrap` (`core/component_dialogs_focus.v`) and `ui.toolbar_key` (`core/component_bars_toolbar.v`), is opt-in, depends only on stdlib `math`, and keeps no global mutable state.

## Example

```v
import ui.focus

fn main() {
	items := [
		focus.Item{ id: 'a1', group: 'grid', bounds: focus.Rect{ 0, 0, 100, 40 } },
		focus.Item{ id: 'a2', group: 'grid', bounds: focus.Rect{ 120, 0, 100, 40 } },
		focus.Item{ id: 'b1', group: 'grid', bounds: focus.Rect{ 0, 60, 100, 40 } },
	]
	assert focus.navigate(items, 'a1', .right, focus.NavOptions{})? == 'a2'
	assert focus.navigate(items, 'a1', .down, focus.NavOptions{})? == 'b1'
	assert focus.navigate(items, 'a2', .right, focus.NavOptions{ wrap: true })? == 'a1'

	mut mem := focus.new_memory()
	mem.remember('grid', 'b1')!
	assert mem.recall('grid', items)? == 'b1'
}
```

## Semantics

- **Candidate filtering:** Items must have a non-empty unique `id` (first valid occurrence wins), `enabled`, `visible`, and `focusable` all true, and finite positive `Rect` bounds whose `x + width` and `y + height` stay finite.
- **2D spatial navigation:** `navigate(items, current_id, dir, opts)` selects the closest candidate strictly ahead of `current_id` in `dir` (both primary edges advance, starting at or past the far edge or overlapping on the cross axis). Cross-axis overlapping candidates always outrank non-overlapping ones and rank by primary edge gap (breaking ties by cross-axis center distance, primary center distance, and `id`); non-overlapping candidates rank by eighth-scaled `hypot(pgap, ogap) + 2*ogap + 0.25*ocenter`. When `opts.wrap` is true and no target lies ahead, focus wraps only to candidates strictly behind `current_id`, ordered by cross-axis overlap, cross-axis gap, farthest opposite edge, cross-axis center distance, and `id`.
- **Tab ordering:** `tab_order(items)` and `next_tab(items, current_id, backwards, wrap)` follow HTML `tabindex` ordering: positive `tab_index` ascending first, then `tab_index == 0` in document order, skipping `tab_index < 0`.
- **Roving focus memory:** `FocusMemory` uses copy-on-write maps (capped at `max_memory_groups` = 1024). `recall(group, items)` returns the remembered `id` if it is still valid in `group`; otherwise it falls back to `tab_order` for `group`, or the first valid item in `group` when every valid item has `tab_index < 0`.
- **Ownership:** `navigate`, `tab_order`, `next_tab`, and `recall` borrow `items` as `&[]Item` (a plain `items` argument is passed by reference automatically), so programs built with `-ownership` can pass one item list to every call. Ids and groups are taken by value, so such programs pass `.clone()` of an owned id they keep using; `remember` stores its arguments.
