# IME composition

`ui.ime` tracks preedit for one focus context. The host forwards input method
events, draws the snapshot and inserts only the string returned by commit.

```v
import ui.ime

mut input := ime.Session{}
field := 'search'
draft := 'ka'
final_text := '\u304b'
input.begin(field)!
input.update_for(field, draft, 0, draft.len, [ime.Clause{0, 2}], 2)!
input.set_anchor(ime.Rect{ x: 20, y: 8, height: 16 })!
println(input.snapshot().text)
println(input.commit_for(field, final_text)!)
```

`begin` keeps a repeated target's state and clears it on a focus change.
`is_composing()` stays true through empty updates. `update`, `set_anchor`,
`commit` and `cancel` act on the current target. For delayed events, use
`update_for`, `set_anchor_for`, `commit_for` and `cancel_for` with the original
target ID first. These reject idle or mismatched targets. If a callback can
outlive a commit, cancel or focus change, give the next composition a new
ID even when it belongs to the same field.

Commit accepts the host's final text, including an empty string. Commit and
cancel clear all state. Only unguarded cancel is a no-op while idle. Errors
leave the session unchanged. Inputs are borrowed, so use named strings or
slices. Stored values, snapshots and commit results have independent copies.

- Target IDs are nonempty UTF-8 up to `max_target_id_len` (256 bytes).
- Preedit and commit text are UTF-8 up to `max_preedit_bytes` (65,536 bytes).
- All offsets are bytes at rune boundaries. Ranges are half-open. The mark
  may be empty. The cursor can be anywhere from zero through the text length.
- Up to `max_clauses` (256) nonempty clauses fit inside the mark in ascending
  order without overlap. Gaps are allowed. Pass `[]ime.Clause{}` for none.
- The optional anchor uses host coordinates and nonnegative width and height.

## Text bridges

`text_capabilities_for(platform)` gives static host assumptions. No OS probing
or event handling runs here. `text_bridge_for(platform, intent)` always returns
`.readonly` for read-only text. Hybrid means custom drawing with host IME input.

| Platform | Editable | Custom drawn | IME features |
| --- | --- | --- | --- |
| macos, windows, linux_gtk, linux_kde | native_host | hybrid | Preedit, clauses, candidate anchor |
| ios, android | native_host | hybrid | Same, plus soft keyboard |
| web, wasm (DOM host) | native_host | hybrid | Preedit |
| linux_x11 | hybrid | hybrid | Preedit, candidate anchor |
| tui, unknown | custom | custom | None |
