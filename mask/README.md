# `ui.mask`

Opt-in formatting of phone numbers, dates, codes and other text with a fixed pattern (`import ui.mask`), with no imports and no global state. It works out the display text and the caret offset for each edit. It draws nothing and reads no keys. To only check a finished value, use `ui.form_pattern_matches`.

## Usage

```v
import ui.mask

m := mask.new_mask('(###) ###-####')!
pasted := m.format('555.123.4567')!
assert pasted.display == '(555) 123-4567' && pasted.raw == '5551234567' && pasted.complete
cut := m.edit_delete(pasted.raw, 6, 6, true)! // Backspace right after `) `.
assert cut.display == '(551) 234-567' && cut.caret == 3
typed := m.edit_insert(cut.raw, cut.caret, '9')!
assert typed.display == '(559) 123-4567' && typed.caret == 6
```

## Semantics

- **Pattern**: `#` is a digit, `A` a letter, `*` a letter or digit and `h` a hex digit, all ASCII. `\` makes the next character literal (`\h`). Other printable ASCII is literal, including `?` and `|`, which `form_pattern_matches` treats as special.
- **Display**: by default it ends at the last filled slot, so it is empty for empty `raw` and never shows literals after the last slot. With `show_placeholder` it is always the whole pattern, with `placeholder` in empty slots; the placeholder must then not fit any slot.
- **Reading text**: `format` and `unmask` skip what does not fit, full-width digits included, and read back any display of the same mask exactly. Literals that fit a slot, such as the `1` in `+1 (###)`, are skipped only when the text repeats the literals before that slot from the first one on, and either one of those repeated does not fit (`+1555`) or all of them are there and more text follows. So `1 (555) 123-4567` keeps its `1`. At most one such repeat is skipped for each slot. To show stored `raw` without this guess, use `edit_insert(raw, 0, '')`.
- **Edits**: pass the `raw` and offsets of the last state. Characters after the edit move, and those that do not fit their new slot, or have none left, are dropped. Backspace and Delete step over literals. There is no single call to replace a selection. `edit_delete` and then `edit_insert` does it when all slots take the same class. In a mixed pattern such as `A#`, the delete moves later characters into earlier slots and drops those that do not fit: replacing the `X` of `X1` with `Y` this way gives `Y`, not `Y1`.
- **Caret**: `format` puts it right after the last filled slot. Edits put it at the next slot, past any literals, if that slot is shown, and otherwise right after the previous one. `display_to_slot` and `slot_to_display` convert between display offsets and indices in `raw`.
- **Safety**: at most `max_pattern_len` (256) bytes, `max_slots` (128) slots and `max_input_len` (1024) bytes of input. Input must be UTF-8 without control characters or line breaks. Errors do not repeat the input. `Mask{}` fails closed.
