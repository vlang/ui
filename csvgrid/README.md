# csvgrid

Opt-in, zero-import RFC 4180 CSV and TSV table parser, cell-addressable grid, and serializer for spreadsheet paste, data-table import and export, and structured record exchange.

Records end with LF or CRLF, and a bare CR outside quotes is refused. Stray quotes, unclosed quotes, malformed UTF-8, and the 12 Unicode bidirectional formatting controls are refused too. So is every control character in a cell except tab (and CR and LF when multiline cells are allowed). TSV uses the same RFC 4180 quoting with a tab delimiter, not the unquoted IANA form. A leading UTF-8 byte order mark is kept as data, so one before a quoted cell is refused.

Rows, columns, cell bytes, and total bytes are bounded by `Options` and the exported `max_*_limit` constants. A zero value `Grid` or forged JSON never becomes usable, and an edit to one copy of a `Grid` never changes another.

`FormatOptions.neutralize_formulas` prefixes cells that start with `=`, `+`, `-`, `@`, tab, or CR with a single quote on export without changing the stored cells.

```v
import ui.csvgrid

fn main() {
	g := csvgrid.parse('name,note\r\nAda,"says ""hi"", twice"\r\n', csvgrid.Options{}) or { panic(err) }
	note := g.cell(1, 1) or { panic(err) }
	assert g.row_count() == 2
	assert note == 'says "hi", twice'
	mut edited := g
	edited.set_cell(1, 0, '=SUM(A1)') or { panic(err) }
	safe := edited.format(csvgrid.FormatOptions{ neutralize_formulas: true }) or { panic(err) }
	orig := g.cell(1, 0) or { panic(err) }
	broken := csvgrid.parse('a"b\n', csvgrid.Options{}) or { csvgrid.Grid{} }
	assert orig == 'Ada'
	assert safe == "name,note\n'=SUM(A1),\"says \"\"hi\"\", twice\"\n"
	assert broken.row_count() == 0
}
```
