# `ui.spans`

Use `import ui.spans` to attach inline marks such as bold, colors, links, or comments to byte ranges. The module updates those ranges as text changes and splits them into runs with a consistent set of marks. Convert the runs to `ui.TextRun` values to display them with `ui.rich_text_area`.

## Usage

```v
import ui.spans

text := 'one two three'
mut set := spans.new_set(text.len)!
set.apply(0, 7, spans.Mark{ key: 'bold' })!
set.apply(4, 13, spans.Mark{ key: 'link', value: 'https://vlang.io', bias: .exclusive })!
runs := set.runs()!
parts := runs.map(text[it.start..it.end])
assert parts == ['one ', 'two', ' three']
assert runs[1].marks.map(it.key) == ['bold', 'link']
set.map_edit(7, 7, 5)! // 5 bytes typed after 'two' become bold and part of the link.
assert set.all().map(it.end) == [12, 18]
```

## Semantics

- **Keys**: every byte has at most one value per key. `apply` replaces what the key had in the range, so `color=blue` over part of `color=red` trims or splits the red span. Different keys overlap freely. Spans that touch become one if key, value and bias are equal.
- **Toggle**: `toggle` removes the key and returns `false` if the whole range already has it with that value. Otherwise, also when only part of the range has it, it applies the mark and returns `true`.
- **Runs**: `runs` covers the document without gaps, including stretches without marks. Marks are sorted by key. `marks_at` looks at the byte after the offset, so it returns none at the end of the document.
- **Edits**: call `map_edit` with the replaced range and the new length. Text inserted inside a span joins it. At an edge, `bias` decides: `.expand_right` (the default) takes text inserted at the end, `.expand_left` at the start, `.expand_both` at either and `.exclusive` at neither. If two spans with one key both claim it, the earlier one gets it. Text that replaces something joins only spans that reach past it on both sides, whatever the bias, so call `apply` to keep a mark on a word typed over.
- **Limits**: offsets are bytes, and the caller keeps them on character boundaries. A set stores at most 4096 spans. Keys are non-empty UTF-8 without white space, at most 128 bytes. Values are one line of UTF-8, at most 512 bytes, and may be empty. Neither may hold control characters, tabs included. Errors change nothing and do not repeat the input. `SpanSet{}` fails closed, and value copies are independent.
