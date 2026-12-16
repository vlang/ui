# mdtable

Opt-in GitHub-Flavored Markdown pipe-table parser, editable model, and canonical formatter. It is pure V with no imports and no floats: `import ui.mdtable`.

- Limits, all inclusive: input 0 through 65,536 bytes, rows 0 through `max_rows` (option: 1 through 1,024), columns 1 through `max_cols` (option: 1 through 64), and each cell 0 through 512 bytes.
- Text must be strict RFC 3629 UTF-8. NUL, C0 controls except tab/LF/CR, a bare CR, DEL, C1, U+2028, U+2029, and the 12 bidirectional controls are refused.
- Grammar: a header line with at least one pipe, a delimiter row with the same cell count (`:?-+:?`, so `:--` left, `:-:` center, `--:` right), then body rows. `\|` is a literal pipe, outer pipes are optional, and cells are trimmed of ASCII space and tab.
- A delimiter row may be dashes alone with no pipe, so `a\|` above `---` is a one-column table here and a heading in GFM. A header or delimiter line indented by four or more spaces or by a tab is still read, where GFM reads no table. Short body rows are padded with empty cells only when `pad_ragged` is true (the default). Rows with more cells than the header are refused in both modes, where GFM would drop the extra cells. Every non-blank line after the delimiter row is a body row until a blank line, and only blank lines may follow that.
- `new` and `parse` return an error for bad options, text, structure, or cells, never a partial table. Cells must be trimmed, single-line, and clean, so `parse(t.format()!, Options{pad_ragged: false})!` returns the same headers, alignments, and rows.
- `append_row`, `set_cell`, `set_align`, and `remove_row` return an error and change nothing on a bad index, cell count, or cell, on an `Align` value outside the enum, and on an `append_row` past `max_rows`. `row` and `cell` return an error on a bad index.
- `format` returns an error when its output would pass 65,536 bytes; it escapes `|` and pads by Unicode scalar count, not display width, so wide and combining characters do not line up in a monospace font. Error messages are fixed ASCII and never echo input.
- The zero value and any `x.json2` decoded value are uninitialized: `row_count` and `col_count` return 0, `headers` and `aligns` return empty lists, and every other method returns the error `mdtable: table not initialized`.
- Copy-on-write: `mut b := a` shares storage at first, but every mutator clones the affected slices before writing, so editing either value leaves the other unchanged; readers return copies. Stored and returned slices have no spare capacity, whatever capacity a caller's slice carries.
- Cost: `parse` and `format` are linear in the size of the text. `append_row`, `set_cell`, and `remove_row` clone all rows, O(rows x cols), and `set_align` clones only the alignments.

```v
module main

import ui.mdtable

fn main() {
	a := mdtable.parse('| Name | Qty |\n|:--|--:|\n| Tea | 2 |\n', mdtable.Options{}) or { panic('parse') }
	mut b := a
	b.append_row(['Cake', '10']) or { panic('append') }
	out := b.format() or { panic('format') }
	if a.row_count() != 1 || out != '| Name |  Qty |\n| :--- | ---: |\n| Tea  |    2 |\n| Cake |   10 |\n' { panic('unexpected') }
}
```
