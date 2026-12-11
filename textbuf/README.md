# textbuf

An opt-in, dependency-free piece-table text buffer with exact byte and `(line, col)` indexing: `import ui.textbuf`.

```v
import ui.textbuf

mut buf := textbuf.new('hello\nworld', textbuf.Options{})!
span := buf.replace(6, 11, 'V')!
assert span == textbuf.EditSpan{6, 11, 7}
assert buf.text() == 'hello\nV'
assert buf.line_count() == 2
assert buf.line(1)! == 'V'
assert buf.byte_to_line_col(7)! == textbuf.LineCol{1, 1}
assert buf.line_col_to_byte(textbuf.LineCol{0, 5})! == 5
```

Offsets and columns count UTF-8 bytes, lines and columns start at 0, and any offset inside a multi-byte sequence is refused. Boundaries are code points, not grapheme clusters.

Only LF ends a line. `line` omits the LF but keeps the CR of a CRLF pair, empty text has one line, and a trailing LF adds an empty last line.

Text must be valid UTF-8. Tab, LF, CR and general code points (including U+2028 and U+2029, which do not break lines) are accepted; other C0 controls, DEL, C1 controls and all Bidi_Control code points are refused, so this is not a byte-preserving editor for arbitrary files.

`Options` caps content at `max_bytes` (default 4 MiB, limit 16 MiB) and layout at `max_pieces` (default 4096, limit 32768). A refused edit changes nothing. Any edit that adds a piece, including a delete that splits one, can hit the piece cap. After `compact` the same edit needs at most 3 pieces, so a retry succeeds when `max_pieces` is 3 or more.

In standard V builds, copies (`mut b := a`) edit independently. Each insertion copies the append store, which is flattened automatically once it outgrows `max_bytes`. Line and offset lookups scan the pieces.

In an ownership-checked consumer, assignment moves a `Buffer`. To create a separate buffer from its text, use `textbuf.new(a.text(), opts)`.

A zero-value or JSON-decoded `Buffer` is uninitialized: edits and fallible queries return errors, `text` is empty and counts are 0.
