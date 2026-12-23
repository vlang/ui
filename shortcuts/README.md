# shortcuts

`ui.shortcuts` provides platform-aware semantic keyboard shortcut parsing, multi-key chord sequence matching, scoped `Keymap` dispatch, exact and prefix conflict detection, and human-readable accelerator formatting. It is opt-in: nothing else in `ui` imports it, it has zero imports, and it keeps no global mutable state.

## Example

```v
import ui.shortcuts

fn main() {
	mut km := shortcuts.new_keymap(.macos)
	km.bind_all(shortcuts.default_bindings(.macos))!
	km.bind(shortcuts.Binding{
		id:      'editor.format'
		command: 'editor.format'
		scope:   'editor'
		chord:   'primary+k primary+f'
	})!

	k1 := shortcuts.parse_stroke('cmd+k', .macos)!
	k2 := shortcuts.parse_stroke('cmd+f', .macos)!
	assert km.resolve([k1], ['editor']).status == .pending
	hit := km.resolve([k1, k2], ['editor'])
	assert hit.status == .matched && hit.binding.command == 'editor.format'
	assert hit.binding.display == '⌘K ⌘F'
}
```

## Semantics

- **Semantic `primary` modifier:** `primary` resolves to `cmd` on `.macos` and `ctrl` on `.windows`, `.linux`, and `.web`. Modifier aliases (`command`/`meta`/`super`, `control`, `option`/`opt`) normalize deterministically, and duplicate resolved modifiers (such as `primary+cmd+s` on macOS or `primary+ctrl+s` on Linux) return an error.
- **Multi-key chords:** Chords hold 1 to `max_chord_strokes` (4) space-separated strokes. Single-stroke `canonical()` strings (such as `cmd+shift+p`, `cmd++`, or `++` for an unmodified `+` key) match `ui.parse_menu_shortcut`, `ui.menu_shortcut_label`, and `ui.CommandPaletteItem.shortcut` on macOS, and off macOS when `cmd` is not used (`ui`'s menu helpers fold `cmd` into `Ctrl` off macOS). The Delete key is the exception: `forward_delete`, the name `ui` reports for it, parses as `delete`, which `ui` menus do not match against a Delete press.
- **Scoped dispatch:** `resolve(strokes, active_scopes)` searches `active_scopes` in caller priority order (appending global scope `''` as fallback if omitted). An exact match wins unless a higher-priority scope holds a pending chord prefix; within one scope, exact beats pending and later bindings shadow earlier ones. Replacing an existing `id` updates that slot in place.
- **Conflict detection and catalog:** `conflicts()` reports `.exact` and `.prefix` collisions (`cmd+k` vs `cmd+k cmd+s`) among enabled bindings in the same scope, sorted by `(scope, first_id, second_id)`. `bindings_for_scope(active_scopes)` lists every enabled binding whose scope is active or global, sorted by `(command, id)`.
- **Value isolation and validation:** `Keymap` uses copy-on-write slices and clones returned `chord.strokes` so value copies and public reads stay isolated, `bind_all` is atomic on error, bindings are capped at `max_bindings` (4096), and `id`, `command`, and `scope` reject invalid UTF-8, ASCII and Unicode `White_Space`, ASCII controls, DEL, and Unicode C1 controls (`U+0080..U+009F`).
