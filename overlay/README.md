# `ui.overlay`

Opt-in stack of open modals, drawers, popovers and tooltips (`import ui.overlay`) with no imports and no global state. It decides what Escape or a press outside closes, where focus goes back to and what is inert. It draws nothing: place a popover with `popover_place` and cycle Tab with `focus_trap_target`, both in `ui`.

## Usage

```v
import ui.overlay

mut layers := overlay.new_stack()
layers.open(overlay.LayerSpec{ id: 'settings', modal: true, return_focus_id: 'gear' })!
layers.open(overlay.LayerSpec{ id: 'fonts', kind: .popover, return_focus_id: 'font' })!
assert layers.is_inert('')! // The page is behind the modal.
assert !layers.is_inert('settings')! && !layers.is_inert('fonts')!
closed := layers.dismiss_escape()!
assert closed.layer_id == 'fonts' && closed.return_focus_id == 'font'
assert layers.ids() == ['settings']
```

## Semantics

- **Order**: a new layer opens on top. `ids` runs from bottom to top, the order to draw layers in. Before calling `focus_trap_target`, filter out inert layers (keep an `id` only if `!layers.is_inert(id)!`), then pass the remaining traps in that same bottom-to-top order.
- **Dismissal**: `dismiss_escape` and `dismiss_backdrop` look only at the top layer. If it refuses, or nothing is open, `dismissed` is false and nothing changes. `close` removes any open layer and `dismiss_top_non_modals` every layer above the top-most modal one; both ignore the dismiss flags.
- **Focus**: each result carries the `return_focus_id` given to `open`; the caller moves the focus. After `dismiss_top_non_modals`, use the last result. After closing a layer that was not on top, move the focus only if the closed layer held it and the target is still there and not inert.
- **Modal layers**: `modal: true` makes the page and every layer below inert; layers above stay usable. Kind `.modal`, the default, requires it and the other kinds may set it. `is_inert('')` asks about the page.
- **Safety**: ids must be unique, non-empty UTF-8 without white space or control characters; `return_focus_id` may be empty. At most `max_layers` (64) can be open. Errors, including for ids that are not open, change nothing and do not repeat the input. `Stack{}` fails closed, and value copies are independent.
