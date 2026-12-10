# `ui.chips`

Opt-in state for a free-form chip field, such as email recipients, issue labels or filter tokens (`import ui.chips`), with no imports and no global state. Typed or pasted text turns into chips at a delimiter, and the keyboard focuses and deletes them. It draws nothing; `tag` in `ui` can show a chip with a close button. For a fixed list of options shown as removable tags, use `select_box` with `multiple` in `ui`.

## Usage

```v
import ui.chips

mut field := chips.new_input(duplicates: .reject, ascii_case_insensitive: true)!
typed := field.set_draft('ann@example.com, Bob@example.com, car')!
assert typed.added == ['ann@example.com', 'Bob@example.com'] && field.state().draft == ' car'
pasted := field.paste('ol@example.com\ndan@example.com')!
assert pasted.added == ['carol@example.com', 'dan@example.com'] && field.len() == 4
if _ := field.add_chip('bob@EXAMPLE.com') {
	panic('a duplicate must be rejected')
}
field.handle_key(.backspace)! // The draft is empty, so chip 3 gets focus.
removed := field.remove_at(1)!
assert removed == 'Bob@example.com' && field.state().focused_index == 2
```

## Semantics

- **Typing**: pass the whole text of the text box to `set_draft`. Each part ending in a delimiter becomes a chip, and the rest stays as the draft. `delimiters` is up to 16 distinct printable ASCII bytes, or `,` and `;` when empty. `paste` appends to the draft and commits every part, with tabs and line breaks as separators too; `\r\n` is one line break. `commit_draft`, or Enter with the draft focused, commits the draft. `add_chip` adds one chip and leaves the draft alone; it refuses an empty chip or one with a delimiter. All four put the focus on the draft.
- **Chips**: leading and trailing ASCII spaces (`0x20`) are trimmed from a part unless `trim_ascii_spaces` is false. Empty parts are skipped and counted in `skipped_empty`, except a zero-byte final part (an empty `commit_draft()`, `paste('')` with an empty draft, or an empty end after the last separator of a paste); a nonempty part that trims to empty still counts. A chip has at most `max_chip_len` bytes (128 by default, up to 256), and the field holds at most `max_chips` (64 by default, up to 256). Under the default `DuplicatePolicy.ignore` a duplicate is skipped and counted; `.reject` fails and `.allow` adds it. `ascii_case_insensitive` compares A-Z as a-z and keeps the case shown.
- **Keys**: `focused_index` is -1 while the draft has focus. In an empty draft, Backspace focuses the last chip and a second Backspace deletes it (or the first one deletes it without `backspace_highlights_first`), Left focuses the last chip and Home the first; with text in the draft these keys are left to the text box. On a focused chip, Backspace deletes it and focuses the one before it, or the new first chip. Delete deletes it and focuses the chip that takes its place, or the draft, and so does `remove_at`. Left, Right and Home move the focus, and Right past the last chip, End, Escape and Enter return it to the draft. When `remove_at` or `move_chip` shifts a focused chip, the focus goes with it.
- **Safety**: text is at most `max_draft_len` (1024) bytes, counting the draft with a paste, of UTF-8 without control characters (a paste may hold tabs and line breaks), U+2028, U+2029 or bidi controls. A failed call changes nothing, copies of a field never share chips, and errors never repeat the text. `ChipInput{}` and a value decoded from JSON fail in every changing call; `state()` and `len()` then report an empty field.
