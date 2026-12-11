module csvgrid

// Ceilings keep every sum far below 2^31 so 32-bit and 64-bit int agree.
pub const max_rows_limit = 16384
pub const default_max_rows = 4096
pub const max_cols_limit = 256
pub const default_max_cols = 64
pub const max_cell_bytes_limit = 16384
pub const default_max_cell_bytes = 4096
pub const max_total_bytes_limit = 16_777_216
pub const default_max_total_bytes = 4_194_304

const dq = u8(0x22)
const lf = u8(0x0a)
const cr = u8(0x0d)

pub enum Delimiter {
	comma
	tab
	semicolon
	pipe
}

// The safest policy is first so a zero value rejects irregular tables.
pub enum RaggedPolicy {
	reject
	pad_empty
	keep_ragged
}

pub enum LineEnding {
	lf
	crlf
}

pub struct Options {
pub:
	delimiter             Delimiter    = .comma
	ragged                RaggedPolicy = .reject
	max_rows              int          = default_max_rows
	max_cols              int          = default_max_cols
	max_cell_bytes        int          = default_max_cell_bytes
	max_total_bytes       int          = default_max_total_bytes
	allow_multiline_cells bool         = true
}

pub struct FormatOptions {
pub:
	delimiter           Delimiter  = .comma
	line_ending         LineEnding = .lf
	quote_all           bool
	neutralize_formulas bool
}

// Private skipped fields keep zero values and forged JSON unusable. Mutators
// swap in fresh arrays so copies of a Grid never observe each other.
pub struct Grid {
mut:
	initialized bool       @[skip]
	opts        Options    @[skip]
	rows        [][]string @[skip]
	total_bytes int        @[skip]
}

// new returns an empty grid that enforces opts on every later mutation.
pub fn new(opts Options) !Grid {
	check_opts(opts)!
	return Grid{ initialized: true, opts: opts }
}

// parse reads RFC 4180 records ended by LF or CRLF. A bare CR outside quotes is refused.
pub fn parse(input string, opts Options) !Grid {
	check_opts(opts)!
	// Unescaping never grows data, so this also bounds stored cell bytes.
	if input.len > opts.max_total_bytes { return error('csvgrid: input too large') }
	if !text_ok(input, true, opts.allow_multiline_cells) { return error('csvgrid: invalid text') }
	d := delim_byte(opts.delimiter)
	mut rows := [][]string{}
	mut total := 0
	mut i := 0
	for i < input.len {
		if rows.len >= opts.max_rows { return error('csvgrid: too many rows') }
		mut row := []string{}
		for {
			if row.len >= opts.max_cols { return error('csvgrid: too many columns') }
			mut cell := ''
			if i < input.len && input[i] == dq {
				i++
				mut buf := []u8{}
				mut closed := false
				for i < input.len && !closed {
					c := input[i]
					i++
					if c == dq && i < input.len && input[i] == dq {
						buf << dq
						i++
					} else if c == dq {
						closed = true
					} else if (c == lf || c == cr) && !opts.allow_multiline_cells {
						return error('csvgrid: line break inside a cell')
					} else {
						buf << c
					}
				}
				if !closed { return error('csvgrid: unterminated quote') }
				cell = buf.bytestr()
			} else {
				start := i
				for i < input.len && input[i] != d && input[i] != lf && input[i] != cr {
					if input[i] == dq { return error('csvgrid: stray quote') }
					i++
				}
				cell = input[start..i]
			}
			if cell.len > opts.max_cell_bytes { return error('csvgrid: cell too large') }
			row << cell
			total += cell.len
			if i >= input.len { break }
			c := input[i]
			i++
			if c == d { continue }
			if c == lf { break }
			if c == cr && i < input.len && input[i] == lf {
				i++
				break
			}
			return error('csvgrid: malformed record')
		}
		rows << row
	}
	for r in rows {
		if opts.ragged == .reject && r.len != rows[0].len { return error('csvgrid: ragged rows') }
	}
	if opts.ragged == .pad_empty { rows = pad_rows(rows) }
	return Grid{ initialized: true, opts: opts, rows: rows, total_bytes: total }
}

// row_count and col_count are 0 until a grid is created by new or parse.
pub fn (g Grid) row_count() int {
	return g.rows.len
}

// col_count is the widest row, or 0 for an empty grid.
pub fn (g Grid) col_count() int {
	mut w := 0
	for r in g.rows {
		if r.len > w { w = r.len }
	}
	return w
}

// row_len is -1 for a bad index so it cannot be mistaken for an empty row.
pub fn (g Grid) row_len(row int) int {
	if !g.initialized || row < 0 || row >= g.rows.len { return -1 }
	return g.rows[row].len
}

// cell fails closed on a zero value or an out-of-range index.
pub fn (g Grid) cell(row int, col int) !string {
	g.at(row, col)!
	return g.rows[row][col]
}

// row returns a detached copy so callers cannot edit the grid through it.
pub fn (g Grid) row(row int) ![]string {
	g.at(row, 0)!
	return g.rows[row].clone()
}

// set_cell checks text and byte budgets before swapping in a fresh row list.
pub fn (mut g Grid) set_cell(row int, col int, value string) ! {
	g.at(row, col)!
	g.check_cell(value)!
	delta := value.len - g.rows[row][col].len
	if g.total_bytes + delta > g.opts.max_total_bytes { return error('csvgrid: total limit') }
	mut rows := g.rows.clone()
	mut r := g.rows[row].clone()
	r[col] = value
	rows[row] = r
	g.rows = rows
	g.total_bytes += delta
}

// append_row validates everything first, then swaps in a fresh row list.
pub fn (mut g Grid) append_row(cells []string) ! {
	g.need()!
	if cells.len < 1 || cells.len > g.opts.max_cols { return error('csvgrid: bad row width') }
	if g.rows.len >= g.opts.max_rows { return error('csvgrid: too many rows') }
	if g.opts.ragged == .reject && g.rows.len > 0 && cells.len != g.rows[0].len {
		return error('csvgrid: rows differ in width')
	}
	mut add := 0
	for c in cells {
		g.check_cell(c)!
		add += c.len
	}
	if add > g.opts.max_total_bytes - g.total_bytes { return error('csvgrid: total limit') }
	mut rows := g.rows.clone()
	rows << cells.clone()
	g.rows = if g.opts.ragged == .pad_empty { pad_rows(rows) } else { rows }
	g.total_bytes += add
}

// remove_row rebuilds the row list so earlier copies stay intact.
pub fn (mut g Grid) remove_row(row int) ! {
	g.at(row, 0)!
	mut rows := [][]string{cap: g.rows.len}
	for i, r in g.rows {
		if i != row { rows << r.clone() }
	}
	for c in g.rows[row] { g.total_bytes -= c.len }
	g.rows = rows
}

// format ends every record. parse with the same options and delimiter restores the grid when
// neutralize_formulas is false and the text, not just its cells, fits in max_total_bytes.
pub fn (g Grid) format(fopts FormatOptions) !string {
	g.need()!
	if int(fopts.delimiter) < 0 || int(fopts.delimiter) > int(Delimiter.pipe)
		|| int(fopts.line_ending) < 0 || int(fopts.line_ending) > int(LineEnding.crlf) {
		return error('csvgrid: unknown format option')
	}
	d := delim_byte(fopts.delimiter)
	mut out := []u8{cap: g.total_bytes + g.rows.len * 2}
	for r in g.rows {
		for ci, raw in r {
			if ci > 0 { out << d }
			// Spreadsheets may run cells starting with these bytes as formulas.
			mut c := raw
			if fopts.neutralize_formulas && raw.len > 0 && raw[0] in [u8(`=`), `+`, `-`, `@`, 9,
				cr] {
				c = "'" + raw
			}
			if fopts.quote_all || needs_quote(c, d) {
				out << dq
				for b in c.bytes() {
					if b == dq { out << dq }
					out << b
				}
				out << dq
			} else {
				out << c.bytes()
			}
		}
		if fopts.line_ending == .crlf { out << cr }
		out << lf
	}
	return out.bytestr()
}

fn (g Grid) need() ! {
	if !g.initialized { return error('csvgrid: grid is not initialized') }
}

fn (g Grid) at(row int, col int) ! {
	g.need()!
	if row < 0 || row >= g.rows.len || col < 0 || col >= g.rows[row].len {
		return error('csvgrid: index out of range')
	}
}

fn (g Grid) check_cell(s string) ! {
	if s.len > g.opts.max_cell_bytes { return error('csvgrid: cell too large') }
	if !text_ok(s, g.opts.allow_multiline_cells, g.opts.allow_multiline_cells) {
		return error('csvgrid: invalid cell text')
	}
}

fn check_opts(o Options) ! {
	if int(o.delimiter) < 0 || int(o.delimiter) > int(Delimiter.pipe) || int(o.ragged) < 0
		|| int(o.ragged) > int(RaggedPolicy.keep_ragged) {
		return error('csvgrid: unknown option value')
	}
	if o.max_rows < 1 || o.max_rows > max_rows_limit || o.max_cols < 1
		|| o.max_cols > max_cols_limit || o.max_cell_bytes < 1
		|| o.max_cell_bytes > max_cell_bytes_limit || o.max_total_bytes < 1
		|| o.max_total_bytes > max_total_bytes_limit {
		return error('csvgrid: option out of range')
	}
}

fn delim_byte(d Delimiter) u8 {
	return match d {
		.comma { `,` }
		.tab { `\t` }
		.semicolon { `;` }
		.pipe { `|` }
	}
}

fn needs_quote(c string, d u8) bool {
	for b in c.bytes() {
		if b == d || b == dq || b == lf || b == cr { return true }
	}
	return false
}

fn pad_rows(rows [][]string) [][]string {
	mut w := 0
	for r in rows {
		if r.len > w { w = r.len }
	}
	mut out := [][]string{cap: rows.len}
	for r in rows {
		mut n := r.clone()
		for n.len < w { n << '' }
		out << n
	}
	return out
}

// text_ok enforces strict RFC 3629 UTF-8, then rejects controls except tab (and CR and LF with
// allow_nl) and the 12 bidirectional controls (U+061C, U+200E..U+200F, U+202A..U+202E, U+2066..U+2069).
fn text_ok(s string, allow_nl bool, allow_ls bool) bool {
	mut i := 0
	for i < s.len {
		c := int(s[i])
		mut n := 1
		mut cp := c
		if c >= 0xc2 && c <= 0xdf {
			n = 2
			cp = c & 0x1f
		} else if c >= 0xe0 && c <= 0xef {
			n = 3
			cp = c & 0x0f
		} else if c >= 0xf0 && c <= 0xf4 {
			n = 4
			cp = c & 0x07
		} else if c >= 0x80 {
			return false
		}
		if n > s.len - i { return false }
		for k in 1 .. n {
			b := int(s[i + k])
			if b & 0xc0 != 0x80 { return false }
			cp = cp * 64 + (b & 0x3f)
		}
		if (n == 3 && cp < 0x800) || (n == 4 && cp < 0x10000) || cp > 0x10ffff
			|| (cp >= 0xd800 && cp <= 0xdfff) {
			return false
		}
		if cp == 0x0a || cp == 0x0d {
			if !allow_nl { return false }
		} else if (cp < 0x20 && cp != 0x09) || (cp >= 0x7f && cp <= 0x9f) {
			return false
		}
		if cp == 0x061c || cp == 0x200e || cp == 0x200f || (cp >= 0x202a && cp <= 0x202e)
			|| (cp >= 0x2066 && cp <= 0x2069) {
			return false
		}
		if (cp == 0x2028 || cp == 0x2029) && !allow_ls { return false }
		i += n
	}
	return true
}
