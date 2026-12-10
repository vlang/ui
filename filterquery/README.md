# `ui.filterquery`

Opt-in parser for the text of a search bar, such as `from:alex "dark mode" -draft priority:1..3` (`import ui.filterquery`). It has no imports and no global state. It returns terms with their byte offsets, for drawing chips or colors, and writes a query back as text. It searches nothing: the application decides what `from` means and which rows match.

## Usage

```v
import ui.filterquery

input := 'from:alex "dark mode" -draft OR priority:1..3'
query := filterquery.parse(input)!
assert query.branches.len == 2 && query.term_count == 4
assert query.format() == input
draft := query.branches[0].terms[2]
assert draft.negated && draft.value == 'draft' && input[draft.start..draft.end] == '-draft'
priority := query.branches[1].terms[0]
assert priority.field == 'priority' && priority.range_start == '1' && priority.range_end == '3'
```

## Semantics

- **Query**: white space separates terms outside quotes, and a branch holds when all its terms do. Only the bare word `OR` in capitals separates branches, and one of them has to hold; `OR` needs a term on both sides. `or`, `AND` and parentheses are ordinary text, `"OR"` is a phrase, and `-OR` is a negated text term. A blank query has no branches, and `is_empty` is `true`.
- **Terms**: `draft` is a text, `"dark mode"` a phrase, `status:open` and `title:"dark mode"` are fields, and `priority:1..3`, `priority:1..` and `priority:..3` are ranges. A `-` right before any of them negates it. Only the first one does, so `--x` negates the text `-x`, and a lone `-` is an error. Values and bounds stay text, in the case they were typed.
- **Fields**: a name is an ASCII letter followed by letters, digits, `_`, `.` or `-`, with the colon and the value right after it. `12:30` is therefore text, but `https://example.com` is the field `https`: quote a URL to search for it. In an unquoted field value `..` makes a range, which takes one `..` and at least one bound, so `title:wait...` is an error and needs quotes too.
- **Quotes**: inside quotes `\"` is a quote, `\\` a backslash, and any other escape an error, like empty quotes, a missing closing quote, text right after it and a quote inside an unquoted term. Outside quotes a backslash is an ordinary character.
- **Format**: `format` puts one space between terms, and parsing its result gives the same branches and terms apart from byte offsets. In a query put together by hand it quotes the values that need it, which makes a text a phrase, and you should leave out any branch with no terms left because `OR` needs a term on both sides. A term that cannot be written, such as a range with a space in a bound, becomes `""`, which `parse` refuses.
- **Limits**: a query is one line of UTF-8 of at most 4096 bytes. U+2028, U+2029 and all control characters except tab are errors. That leaves 18 of the 25 Unicode `White_Space` code points, tab included; each separates terms outside quotes and is preserved inside them. It has at most 64 terms in 16 branches, names of at most 64 bytes, and values and bounds of at most 256 bytes after escapes are read. Errors give the byte offset, except for a query that is too long, and do not repeat the input.
