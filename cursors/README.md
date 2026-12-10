# `ui.cursors`

Opt-in set of carets and selections over one document (`import ui.cursors`) with no imports and no global state. It adds the next or every occurrence of the selected text, as Cmd+D and Cmd+Shift+L do in many editors, and edits at every selection at once. It draws nothing and reads no keys.

## Usage

```v
import ui.cursors

text := 'red blue red'
mut carets := cursors.single(text.len, cursors.Selection{ anchor: 0, head: 3 })!
found := carets.add_next_occurrence(text, true)!
assert found
assert carets.all() == [cursors.Selection{0, 3}, cursors.Selection{9, 12}]
result := carets.replace_all(text, ['green'])!
assert result.text == 'green blue green'
assert result.set.all() == [cursors.Selection{5, 5}, cursors.Selection{16, 16}]
```

## Semantics

- **Offsets** are bytes into UTF-8 text. `TextSelection` and `CodeRange` in `ui` count runes; rune `n` starts at byte `text.runes()[..n].string().len`.
- **Merging**: selections that overlap merge, and a caret merges with the selection or caret it touches. Selections that only touch (`0..2` and `2..4`) stay separate, and a caret between them joins the first. The result points the way the primary selection did if that is part of it and not a caret, and otherwise the way its first non-empty part did. The primary selection is followed through every merge.
- **Next occurrence**: `add_next_occurrence` searches from the end of the primary selection and wraps around once. The match becomes primary and takes its direction. It skips matches that overlap selected text, and returns false when none is left. With a caret as primary it is an error, so select a word first (`code_word_at` in `ui` finds one).
- **All occurrences**: `select_all_occurrences` replaces the set with the primary selection and every other match, from left to right, skipping those that overlap the primary selection or an earlier match. Without `case_sensitive`, both searches ignore the case of ASCII letters only.
- **Editing**: `replace_all` takes one replacement for all selections or one for each in document order. It returns the new text and a new set with a caret after each replacement; the old set does not change.
- **Edits made elsewhere**: `map_external_edit` moves selections the way `code_map_range` moves ranges, except that a selection replaced as a whole becomes a caret after the new text. A caret where text is inserted stays before it.
- **Safety**: the text given to a search or to `replace_all` must be valid UTF-8 of `doc_len` bytes, and no selection in the set, primary or not, may split a character. A result too long for a string is an error. A set holds at most `max_cursors` (1024) selections, counted before merging. Errors change nothing, `Set{}` fails closed, and value copies are independent.
