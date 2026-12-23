# MCP inspector

`ui.mcp` lets Model Context Protocol clients (JSON-RPC 2.0, protocol `2024-11-05`), such as developer tools and AI agents, read a running application's element tree and drive its controls through the application's own handlers. Applications that do not import it pay nothing for it. It opens no socket and starts no thread: the application decides where messages come from and calls the handlers on the thread that owns its UI state.

```v
import os
import ui.mcp

ctx := mcp.AppContext{
	build:     build_window // the same BuildFn the window renders
	on_action: handle_event // fn (id string) bool; returning false refuses the action
}
// A headless loop; a windowed app calls the handlers on its UI thread, e.g. in ui.after.
for line := os.get_raw_line(); line != ''; line = os.get_raw_line() {
	print(mcp.handle_stdio_batch(line, ctx)) // newline-delimited JSON-RPC on stdin
	flush_stdout()
}
```

A windowed application also connects the state its controls hold. Controls keep what the user typed, dragged, or toggled outside the declared tree, so without the `live_*` readers the replies show only what `build` declares:

```v
ctx := mcp.AppContext{
	build:          build_window
	on_action:      handle_event
	live_text:      ui.text
	live_value:     ui.slider_value
	live_checked:   ui.control_checked
	on_set_text:    fn (id string, text string) bool {
		ui.set_text(id, text)
		return true
	}
	on_set_value:   fn (id string, value f64) bool {
		ui.set_slider_value(id, value)
		return true
	}
	on_set_checked: fn (id string, checked bool) bool {
		ui.set_control_checked(id, checked)
		return true
	}
}
```

The readers are used for visible controls of the matching kind that have an id. They read what is mounted, so set them only while the window shows the tree `build` returns.

`handle_message` answers one message and returns `''` when no reply is due. `handle_stdio_batch` answers newline-delimited messages with newline-terminated replies, and `split_framed_lines` keeps a partial line between reads from a pipe or socket. `build` wins over `root` when both are set. Both handlers borrow `ctx`, so programs built with `-ownership` can pass one context to every call.

## Tools and resources

| Tool | Arguments | Effect |
| --- | --- | --- |
| `ui_tree` | `include_hidden` | The element tree as JSON (`null` if the root itself is hidden and `include_hidden` is false) |
| `ui_find` | `id`, `kind`, `role`, `text_contains`, `interactive_only`, `include_hidden` | Elements matching every given filter; `text_contains` ignores case and searches label, text, and value |
| `ui_activate` | `id` | Calls `on_action` with the element's `action_id`, or its `id` when that is empty. A checkbox, switch, or toggle button first changes its live state through `on_set_checked`, as a click does, and is refused unless both that and `live_checked` are set. A dropdown is refused: use `ui_select` |
| `ui_select` | `id`, `option` | Calls `on_set_text` with a `dropdown`'s `id` and one of its `options`, then `on_action` as `ui_activate` does |
| `ui_set_text` | `id`, `text` | Calls `on_set_text` with the element's `id` (the key `ui.set_text` takes) for an editable `text_field` or `text_area` |
| `ui_set_value` | `id`, `value` | Calls `on_set_value` with the element's `id` (the key `ui.set_slider_value` takes) for a `slider` with ordered, non-NaN bounds and a finite value accepted by `ui.slider_clamped_value` (`core/slider.v`) |
| `ui_focus` | `id` | Calls `on_focus` with the element's `id` (the key `ui.focus` takes) |

Resources `ui://tree` and `ui://interactive` return the visible tree (`null` if the root itself is hidden) and the visible interactive elements. Each element carries `id`, `action_id`, `kind`, `role`, `label`, `text`, `value`, `redacted`, `hidden`, `enabled`, `interactive`, and `frame` as `[x, y, width, height]`, plus `checked` for checkboxes, switches, and toggle buttons, `readonly` for text inputs, `options` for dropdowns, `slider_value`, `min_value`, and `max_value` for sliders, and `children` in trees. Numbers JSON cannot hold, such as an infinite or NaN slider bound, are written as `null`. `role` is `accessibility_role`, or the inspector's default for the kind when that is empty (`role_of` in `tree.v`): most defaults are ARIA role names such as `button` and `slider`, while a screen is `window` and a label is `text`.

## Safety

- `hidden` and `enabled` are effective values: an element inside a hidden or disabled container is hidden or disabled too. Hidden subtrees are left out unless `include_hidden` is set; a hidden root returns `null` from `ui_tree` (when `include_hidden` is false) and `ui://tree`, while `snapshot_tree` called directly returns that root, marked `hidden`, with no children.
- A `secure` element always reports empty `text` and `value` with `redacted: true`, and `text_contains` never matches its text. The `live_*` readers are never called for it, nor for another element with the same id.
- Actions are refused for a missing, hidden, or disabled target, a non-interactive target on `ui_activate` or `ui_focus`, a wrong kind, a read-only text input, an out-of-range or non-finite slider value (matching `ui.slider_clamped_value` in `core/slider.v`), or a slider whose `min_value` or `max_value` is NaN or whose `min_value` exceeds `max_value`. Unbounded ranges with finite and infinite bounds, such as `0..+inf`, still accept any finite value in range. A nil callback, or one that returns `false`, refuses the action too, so the application always has the last word. When `on_action` refuses after `ui_activate` toggled a control or `ui_select` chose an option, the control keeps its new state until the application changes it, as after a click. With duplicate ids, the first visible element wins.
- Every message must pass `validate_json_object`: at most 1 MiB of UTF-8 holding one object, nested at most 64 deep with at most 100,000 values, no duplicate keys, strict strings and numbers, and nothing after the object. A request holding a number beyond the `f64` range gets a parse error (`-32700`) once its id has passed, before its `jsonrpc`, `method` and `params` are checked, so that error comes before the `-32600` and `-32602` refusals below; valid notifications remain silent. A batch over 4 MiB is refused immediately by byte length, and a batch over 4096 lines is refused before splitting. Valid JSON that is not an object, `params` that is neither an object nor an array, and an id that is neither a string nor a number with an integer value are invalid requests (`-32600`); as in JSON Schema, `1.0` and `1e3` are integers and `1.5` is not; string and integer ids are echoed verbatim; `initialize` requires `protocolVersion`, `capabilities`, and `clientInfo`; unknown resource URIs return `-32002` without invoking `build`. `tools/list` and `resources/list` send whole lists without `nextCursor`, so they refuse any `cursor` with `-32602`. Notifications are never answered and never run tools.
