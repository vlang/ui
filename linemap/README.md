# linemap

Opt-in, read-only UTF-8 source map (`import ui.linemap`). `build(src)` checks a source once, and the `SourceMap` it returns converts between byte offsets and 1-based lines and columns. Use `excerpt` to get per-line highlight ranges for a diagnostic gutter.

- `build` returns a fixed error for a source over 4194304 bytes (`max_bytes`) or 131072 lines (`max_lines`) and for invalid RFC 3629 UTF-8. It also returns one for a C0 control other than tab, LF and CR, a CR that no LF follows, DEL, a C1 control (U+0080 through U+009F) or one of the 12 bidirectional controls (U+061C, U+200E, U+200F, U+202A through U+202E, U+2066 through U+2069).
- LF and CRLF end a line, while U+2028 and U+2029 are ordinary characters. A final terminator opens one more empty line, and `''` has one line. `byte_col` counts bytes and `char_col` counts Unicode scalar values from the start of the line.
- `line_range` and `line_text` accept line numbers from 1 through `line_count()` and leave out the terminator. Offsets run from 0 through `len_bytes()` and must land on character boundaries outside the interior of a CRLF terminator. `char_col` runs from 1 through the line's character count plus 1.
- `span_pos(start, end)` resolves a half-open byte span with start <= end. `excerpt(start, end, context_lines)` adds 0 through 64 (`max_context_lines`) lines on each side, clamped to the document. It highlights every line of the span from `start_col` up to `end_col` (`char_col` values, end excluded), so a span that ends at column 1 of a line highlights that line with an empty range.
- Errors never echo input. For `SourceMap{}` and a JSON-decoded `SourceMap`, `line_count()` and `len_bytes()` return 0 and the other methods return an error. Copies can share storage safely because the map is read-only. The line index and excerpt arrays have exact capacity.
- `build` takes O(bytes). `offset_to_line_col` takes O(log lines + line length) and `line_col_to_offset` takes O(line length).

```v
module main

import ui.linemap

fn main() {
	m := linemap.build('ab\r\nc\xc3\xa9\nxyz') or { panic('build failed') }
	lc := m.offset_to_line_col(7) or { panic('position failed') }
	back := m.line_col_to_offset(2, 3) or { panic('offset failed') }
	if lc.line != 2 || lc.byte_col != 4 || lc.char_col != 3 || back != 7 {
		panic('unexpected position')
	}
}
```
