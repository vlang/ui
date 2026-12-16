module mdtable

// GFM pipe tables: strict parser, editable model, canonical formatter.
// Hard limits bound memory, and format refuses text that parse could not read.
pub const max_input_bytes = 65_536
pub const max_rows_limit = 1_024
pub const max_cols_limit = 64
pub const max_cell_bytes = 512

// Align is the column alignment; none_align is first so zero means no colon.
pub enum Align {
	none_align
	left
	center
	right
}

pub struct Options {
pub:
	max_rows   int  = max_rows_limit
	max_cols   int  = max_cols_limit
	pad_ragged bool = true
}

// Every field is private and @[skip]: the zero value and any x.json2 decoded
// value are uninitialized, and every fallible call refuses them. Mutators
// build a fresh slice and replace the field, so a copy made with `mut b := a`
// is never written through. A slice from a caller, << or delete is stored
// through .map(it): clone() would keep spare capacity that no limit bounds.
// Readers take &Table so an -ownership caller can still use the table after.
pub struct Table {
mut:
	initialized bool       @[skip]
	headers     []string   @[skip]
	aligns      []Align    @[skip]
	rows        [][]string @[skip]
	max_rows    int        @[skip]
	max_cols    int        @[skip]
}

fn ensure(ok bool, msg string) ! {
	if !ok {
		return error(msg)
	}
}

// banned: C0 except tab/LF/CR, DEL, C1, U+2028/2029 and the 12 bidi controls.
fn banned(cp int) bool {
	return (cp < 0x20 && cp != 9 && cp != 10 && cp != 13) || (cp >= 0x7F && cp <= 0x9F)
		|| cp == 0x2028 || cp == 0x2029 || cp == 0x061C || cp == 0x200E || cp == 0x200F
		|| (cp >= 0x202A && cp <= 0x202E) || (cp >= 0x2066 && cp <= 0x2069)
}

// decode_at reads one strict RFC 3629 scalar; width 0 means invalid.
fn decode_at(s string, i int) (int, int) {
	b0 := int(s[i])
	if b0 < 0x80 {
		return b0, 1
	}
	if b0 < 0xC2 || b0 > 0xF4 {
		return 0, 0
	}
	need := 1 + int(b0 >= 0xE0) + int(b0 >= 0xF0)
	// Compared as a length so i + need cannot overflow near max_int.
	if s.len - i <= need {
		return 0, 0
	}
	mut cp := b0 & (0x7F >> (need + 1))
	last := need + 1
	for k in 1 .. last {
		b := int(s[i + k])
		if b & 0xC0 != 0x80 {
			return 0, 0
		}
		cp = cp * 64 + (b & 0x3F)
	}
	// Overlong (below 2^11 or 2^16), surrogate and > U+10FFFF are invalid.
	low := int(u32(1) << (5 * need + 1))
	if cp < low || cp > 0x10FFFF || (cp >= 0xD800 && cp <= 0xDFFF) {
		return 0, 0
	}
	return cp, last
}

// clean checks UTF-8 and banned code points. With lines set, LF and CRLF are
// allowed and a bare CR is refused; without it every line break is refused.
fn clean(s string, lines bool) bool {
	n := s.len
	mut i := 0
	for i < n {
		cp, w := decode_at(s, i)
		if w == 0 || banned(cp) || (cp == 10 && !lines) {
			return false
		}
		if cp == 13 && (!lines || i + 1 >= n || s[i + 1] != `\n`) {
			return false
		}
		i += w
	}
	return true
}

fn check_opts(opts Options) ! {
	ensure(opts.max_rows >= 1 && opts.max_rows <= max_rows_limit && opts.max_cols >= 1
		&& opts.max_cols <= max_cols_limit, 'mdtable: invalid options')!
}

// valid_align refuses enum values forged by an unsafe cast.
fn valid_align(a Align) bool {
	return int(a) >= int(Align.none_align) && int(a) <= int(Align.right)
}

// check_cell keeps stored cells exactly what parse would produce: trimmed,
// single line, clean text. That makes the format round trip exact.
fn check_cell(s string) ! {
	ensure(s.len <= max_cell_bytes, 'mdtable: cell too large')!
	ensure(clean(s, false) && s.trim(' \t').len == s.len, 'mdtable: invalid cell text')!
}

fn blank(s string) bool {
	return s.trim(' \t').len == 0
}

// split_cells splits a line on unescaped pipes, drops one outer pipe on each
// side and trims cells. U+0001 is a safe stand-in for an escaped pipe because
// clean() already refused it, and bytes of | never occur inside UTF-8 scalars.
fn split_cells(line string) []string {
	l := line.trim(' \t')
	mut parts := l.replace('\\|', '\x01').split('|')
	if l.starts_with('|') {
		parts.delete(0)
	}
	// A trailing pipe leaves an empty last piece; an escaped one does not.
	if parts.last().len == 0 {
		parts.delete_last()
	}
	return parts.map(it.replace('\x01', '|').trim(' \t'))
}

// delim_align decodes `:?-+:?`; a cell with no dash is refused.
fn delim_align(c string) ?Align {
	left := c.starts_with(':')
	right := c.len > 1 && c.ends_with(':')
	body := c[if left { 1 } else { 0 }..if right { c.len - 1 } else { c.len }]
	if body.len == 0 || body.trim('-').len > 0 {
		return none
	}
	// Index: bit 0 is the left colon, bit 1 the right colon.
	kinds := [Align.none_align, .left, .right, .center]!
	return kinds[int(left) + 2 * int(right)]
}

// new builds an empty table; aligns needs exactly one entry per header.
pub fn new(headers []string, aligns []Align, opts Options) !Table {
	check_opts(opts)!
	ensure(headers.len >= 1 && headers.len <= opts.max_cols, 'mdtable: invalid column count')!
	ensure(aligns.len == headers.len, 'mdtable: align count mismatch')!
	ensure(aligns.all(valid_align(it)), 'mdtable: invalid alignment')!
	for h in headers {
		check_cell(h)!
	}
	return Table{
		initialized: true
		headers:     headers.map(it)
		aligns:      aligns.map(it)
		rows:        [][]string{}
		max_rows:    opts.max_rows
		max_cols:    opts.max_cols
	}
}

// parse reads one pipe table; blank lines may surround it and other text
// after it is refused. Short body rows are padded only with pad_ragged; rows
// with more cells than the header are always refused.
pub fn parse(src string, opts Options) !Table {
	check_opts(opts)!
	ensure(src.len <= max_input_bytes, 'mdtable: input too large')!
	ensure(clean(src, true), 'mdtable: invalid text')!
	// clean() guarantees every CR is part of a CRLF, so folding is exact.
	lines := src.replace('\r\n', '\n').split('\n')
	n := lines.len
	mut i := 0
	for i < n && blank(lines[i]) {
		i++
	}
	ensure(i < n && lines[i].contains('|'), 'mdtable: missing header')!
	headers := split_cells(lines[i])
	// A missing delimiter line reads as zero cells and fails the next check.
	marks := split_cells(lines[i + 1] or { '' })
	ensure(marks.len == headers.len, 'mdtable: invalid delimiter row')!
	mut aligns := []Align{}
	for m in marks {
		a := delim_align(m) or { return error('mdtable: invalid delimiter row') }
		aligns << a
	}
	mut t := new(headers, aligns, opts)!
	mut rows := [][]string{}
	i += 2
	for i < n && !blank(lines[i]) {
		ensure(rows.len < opts.max_rows, 'mdtable: too many rows')!
		mut cells := split_cells(lines[i])
		ensure(cells.len <= headers.len && (opts.pad_ragged || cells.len == headers.len), 'mdtable: invalid row width')!
		for cells.len < headers.len {
			cells << ''
		}
		for c in cells {
			check_cell(c)!
		}
		rows << cells.map(it)
		i++
	}
	for i < n {
		ensure(blank(lines[i]), 'mdtable: text after table')!
		i++
	}
	t.rows = rows.map(it)
	return t
}

// at checks a body position; col 0 is always valid once initialized.
fn (t &Table) at(row int, col int) ! {
	ensure(t.initialized, 'mdtable: table not initialized')!
	ensure(row >= 0 && row < t.rows.len && col >= 0 && col < t.headers.len, 'mdtable: index out of range')!
}

// append_row needs cells.len == col_count(). It clones all rows, O(cells).
pub fn (mut t Table) append_row(cells []string) ! {
	ensure(t.initialized, 'mdtable: table not initialized')!
	ensure(cells.len == t.headers.len, 'mdtable: invalid row width')!
	ensure(t.rows.len < t.max_rows, 'mdtable: too many rows')!
	for c in cells {
		check_cell(c)!
	}
	mut rows := t.rows.clone()
	rows << cells.map(it)
	t.rows = rows.map(it)
}

// set_cell replaces one body cell in a fresh clone of the rows, O(cells).
pub fn (mut t Table) set_cell(row int, col int, value string) ! {
	t.at(row, col)!
	check_cell(value)!
	mut rows := t.rows.clone()
	mut fresh := rows[row].clone()
	fresh[col] = value
	rows[row] = fresh
	t.rows = rows
}

// set_align changes one alignment on a fresh copy of the list.
pub fn (mut t Table) set_align(col int, align Align) ! {
	ensure(t.initialized, 'mdtable: table not initialized')!
	ensure(col >= 0 && col < t.headers.len, 'mdtable: index out of range')!
	ensure(valid_align(align), 'mdtable: invalid alignment')!
	mut fresh := t.aligns.clone()
	fresh[col] = align
	t.aligns = fresh
}

// remove_row drops one row from a fresh clone of the rows, O(cells).
pub fn (mut t Table) remove_row(row int) ! {
	t.at(row, 0)!
	mut rows := t.rows.clone()
	rows.delete(row)
	t.rows = rows.map(it)
}

// row_count is 0 for an uninitialized table.
pub fn (t &Table) row_count() int {
	return t.rows.len
}

// col_count is 0 for an uninitialized table.
pub fn (t &Table) col_count() int {
	return t.headers.len
}

// headers returns a copy; empty for an uninitialized table.
pub fn (t &Table) headers() []string {
	return t.headers.clone()
}

// aligns returns a copy; empty for an uninitialized table.
pub fn (t &Table) aligns() []Align {
	return t.aligns.clone()
}

// row and cell read the body; row returns a copy.
pub fn (t &Table) row(index int) ![]string {
	t.at(index, 0)!
	return t.rows[index].clone()
}

// cell returns one body cell.
pub fn (t &Table) cell(row int, col int) !string {
	t.at(row, col)!
	return t.rows[row][col]
}

// min_width leaves room for three dashes plus the colons.
fn min_width(a Align) int {
	return [3, 4, 5, 4]![int(a)]
}

fn delim_cell(a Align, width int) string {
	lead := if a == .left || a == .center { ':' } else { '' }
	trail := if a == .right || a == .center { ':' } else { '' }
	return lead + '-'.repeat(width - lead.len - trail.len) + trail
}

// pad_line renders one line. Widths count scalars so multi-byte text lines
// up; the padding side follows the column alignment.
fn pad_line(cells []string, widths []int, aligns []Align) string {
	mut out := ''
	for c, cell in cells {
		gap := widths[c] - cell.runes().len
		before := match aligns[c] {
			.right { gap }
			.center { gap / 2 }
			else { 0 }
		}
		out += '| ' + ' '.repeat(before) + cell + ' '.repeat(gap - before) + ' '
	}
	return out + '|\n'
}

// format renders the canonical padded table. It fails if the text would pass
// max_input_bytes, because parse could not read such output back.
pub fn (t &Table) format() !string {
	ensure(t.initialized, 'mdtable: table not initialized')!
	mut grid := [][]string{}
	grid << t.headers.map(it.replace('|', '\\|'))
	for row in t.rows {
		grid << row.map(it.replace('|', '\\|'))
	}
	mut widths := t.aligns.map(min_width(it))
	for line in grid {
		for c, cell in line {
			widths[c] = if cell.runes().len > widths[c] { cell.runes().len } else { widths[c] }
		}
	}
	mut marks := []string{}
	for c, a in t.aligns {
		marks << delim_cell(a, widths[c])
	}
	grid.insert(1, marks)
	mut out := []string{}
	mut size := 0
	for line in grid {
		text := pad_line(line, widths, t.aligns)
		size += text.len
		ensure(size <= max_input_bytes, 'mdtable: formatted table too large')!
		out << text
	}
	return out.join('')
}
