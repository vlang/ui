// Piece-table UTF-8 text buffer with byte and (line, byte column) indexing.
// Only LF ends a line (a CRLF keeps its CR), so offsets always match the stored bytes.
module textbuf

pub const default_max_bytes = 4194304
pub const max_bytes_limit = 16777216
pub const default_max_pieces = 4096
pub const max_pieces_limit = 32768

const err_max_bytes = 'textbuf: edit exceeds max_bytes'
const err_utf8 = 'textbuf: text is not valid UTF-8'

pub struct Options {
pub:
	max_bytes  int = default_max_bytes
	max_pieces int = default_max_pieces
}

pub struct LineCol {
pub:
	line int
	col  int
}

pub struct EditSpan {
pub:
	start   int
	old_end int
	new_end int
}

struct Piece {
	from_added bool @[skip]
	start      int  @[skip]
	len        int  @[skip]
	lf_count   int  @[skip]
}

// Every field is skipped so that decoding untrusted data can never forge an initialized buffer.
pub struct Buffer {
mut:
	initialized bool    @[skip]
	max_bytes   int     @[skip]
	max_pieces  int     @[skip]
	size        int     @[skip]
	orig        string  @[skip]
	added       []u8    @[skip]
	pieces      []Piece @[skip]
}

// new is the only constructor, so every initialized buffer has bounded, validated content.
pub fn new(initial string, opts Options) !Buffer {
	if opts.max_bytes < 1 || opts.max_bytes > max_bytes_limit || opts.max_pieces < 1
		|| opts.max_pieces > max_pieces_limit {
		return error('textbuf: option is out of range')
	}
	// Check the length first so oversized input is refused without being scanned.
	if initial.len > opts.max_bytes {
		return error(err_max_bytes)
	}
	validate(initial)!
	mut b := Buffer{
		initialized: true
		max_bytes:   opts.max_bytes
		max_pieces:  opts.max_pieces
	}
	b.reset(initial.clone())
	return b
}

// insert shares replace's checks so the two can never disagree.
pub fn (mut b Buffer) insert(byte_offset int, text string) !EditSpan {
	return b.replace(byte_offset, byte_offset, text)
}

// delete can still hit max_pieces because removing from the middle splits a piece.
pub fn (mut b Buffer) delete(start int, end int) !EditSpan {
	return b.replace(start, end, '')
}

// replace checks every limit before assigning any field, so a refused edit changes nothing.
pub fn (mut b Buffer) replace(start int, end int, text string) !EditSpan {
	b.check_range(start, end)!
	kept := b.size - (end - start)
	if text.len > b.max_bytes - kept {
		return error(err_max_bytes)
	}
	validate(text)!
	span := EditSpan{start, end, start + text.len}
	if start == end && text == '' {
		return span
	}
	fresh := Piece{true, b.added.len, text.len, text.count('\n')}
	mut next := []Piece{cap: b.pieces.len + 2}
	mut pos := 0
	mut placed := false
	for p in b.pieces {
		stop := pos + p.len
		if pos < start {
			append_piece(mut next, b.part(p, 0, if start < stop { start - pos } else { p.len }))
		}
		if !placed && start <= stop {
			append_piece(mut next, fresh)
			placed = true
		}
		if stop > end {
			from := if end > pos { end - pos } else { 0 }
			append_piece(mut next, b.part(p, from, p.len - from))
		}
		pos = stop
	}
	if !placed {
		append_piece(mut next, fresh)
	}
	if next.len > b.max_pieces {
		return error('textbuf: edit exceeds max_pieces')
	}
	if text != '' {
		// Copies of a Buffer share backing arrays; appending in place would let them
		// overwrite each other's bytes within the spare capacity.
		b.added = b.added.clone()
		b.added << text.bytes()
	}
	b.pieces = next.clone()
	b.size = kept + text.len
	// Deleted insertions stay in the append-only store, so reclaim it to bound memory.
	if b.added.len > b.max_bytes {
		b.reset(b.text())
	}
	return span
}

// compact leaves at most one piece, so the next edit needs at most three.
pub fn (mut b Buffer) compact() ! {
	b.check_range(0, 0)!
	b.reset(b.text())
}

// len_bytes is cached because every range check needs it.
pub fn (b &Buffer) len_bytes() int {
	return b.size
}

// piece_count lets callers decide when compaction is worthwhile.
pub fn (b &Buffer) piece_count() int {
	return b.pieces.len
}

// line_count is 0 only when uninitialized because empty text still has one line.
pub fn (b &Buffer) line_count() int {
	if !b.initialized {
		return 0
	}
	mut count := 1
	for p in b.pieces {
		count += p.lf_count
	}
	return count
}

// text returns a fresh copy, so callers can never reach internal storage.
pub fn (b &Buffer) text() string {
	return b.collect(0, b.size)
}

// slice refuses split sequences so its result is always valid UTF-8.
pub fn (b &Buffer) slice(start int, end int) !string {
	b.check_range(start, end)!
	return b.collect(start, end)
}

// line excludes the LF but keeps any CR so no other bytes are hidden.
pub fn (b &Buffer) line(line_index int) !string {
	start := b.line_byte_offset(line_index)!
	return b.collect(start, b.line_end(line_index))
}

// line_byte_offset is the shared gate for every query that takes a line index.
pub fn (b &Buffer) line_byte_offset(line_index int) !int {
	b.check_range(0, 0)!
	if line_index < 0 || line_index >= b.line_count() {
		return error('textbuf: line index is out of bounds')
	}
	return b.line_start(line_index)
}

// byte_to_line_col counts the column in bytes to match the offsets used for edits.
pub fn (b &Buffer) byte_to_line_col(byte_offset int) !LineCol {
	b.check_range(byte_offset, byte_offset)!
	mut line := 0
	mut pos := 0
	for p in b.pieces {
		if pos >= byte_offset {
			break
		}
		line += b.part(p, 0, if byte_offset - pos < p.len { byte_offset - pos } else { p.len }).lf_count
		pos += p.len
	}
	return LineCol{line, byte_offset - b.line_start(line)}
}

// line_col_to_byte never clamps, so a stale position is reported instead of moved.
pub fn (b &Buffer) line_col_to_byte(lc LineCol) !int {
	start := b.line_byte_offset(lc.line)!
	// Compare against the line length so a huge column cannot overflow the sum.
	if lc.col < 0 || lc.col > b.line_end(lc.line) - start {
		return error('textbuf: column is out of bounds')
	}
	b.check_range(start + lc.col, start + lc.col)!
	return start + lc.col
}

fn (b &Buffer) check_range(start int, end int) ! {
	if !b.initialized {
		return error('textbuf: buffer is not initialized')
	}
	if start < 0 || start > end || end > b.size {
		return error('textbuf: byte range is out of bounds')
	}
	if !b.is_boundary(start) || !b.is_boundary(end) {
		return error('textbuf: byte offset splits a UTF-8 sequence')
	}
}

// Stored text is always valid UTF-8, so only a continuation byte marks a split sequence.
fn (b &Buffer) is_boundary(offset int) bool {
	mut pos := 0
	for p in b.pieces {
		if offset < pos + p.len {
			return b.byte_in(p, offset - pos) & 0xc0 != 0x80
		}
		pos += p.len
	}
	return true
}

fn (b &Buffer) byte_in(p Piece, i int) u8 {
	return if p.from_added { b.added[p.start + i] } else { b.orig[p.start + i] }
}

fn (b &Buffer) chunk(p Piece, from int, to int) string {
	first, last := p.start + from, p.start + to
	return if p.from_added { b.added[first..last].bytestr() } else { b.orig[first..last] }
}

// part must only be called on stored pieces because it reads their bytes to count lines.
fn (b &Buffer) part(p Piece, from int, length int) Piece {
	if length == p.len {
		return p
	}
	return Piece{p.from_added, p.start + from, length, b.chunk(p, from, from + length).count('\n')}
}

fn (b &Buffer) collect(start int, end int) string {
	mut parts := []string{}
	mut pos := 0
	for p in b.pieces {
		from := if start > pos { start - pos } else { 0 }
		to := if end - pos < p.len { end - pos } else { p.len }
		if from < to {
			parts << b.chunk(p, from, to)
		}
		pos += p.len
	}
	return parts.join('')
}

fn (b &Buffer) line_start(line_index int) int {
	mut left := line_index
	mut pos := 0
	for p in b.pieces {
		if left <= p.lf_count {
			mut i := 0
			for left > 0 {
				if b.byte_in(p, i) == `\n` {
					left--
				}
				i++
			}
			return pos + i
		}
		left -= p.lf_count
		pos += p.len
	}
	return pos
}

fn (b &Buffer) line_end(line_index int) int {
	return if line_index + 1 < b.line_count() { b.line_start(line_index + 1) - 1 } else { b.size }
}

fn (mut b Buffer) reset(content string) {
	b.orig = content
	b.size = content.len
	b.added = []u8{}
	b.pieces = []Piece{}
	if content != '' {
		b.pieces << Piece{false, 0, content.len, content.count('\n')}
	}
}

// Merging contiguous runs keeps sequential typing from consuming one piece per keystroke.
fn append_piece(mut list []Piece, p Piece) {
	if p.len == 0 {
		return
	}
	if list.len > 0 && list.last().from_added == p.from_added
		&& list.last().start + list.last().len == p.start {
		last := list.pop()
		list << Piece{p.from_added, last.start, last.len + p.len, last.lf_count + p.lf_count}
		return
	}
	list << p
}

// Other controls and bidi overrides could make displayed text differ from stored text.
fn is_refused(cp u32) bool {
	return (cp < 0x20 && cp != `\t` && cp != `\n` && cp != `\r`) || (cp >= 0x7f && cp <= 0x9f)
		|| cp == 0x061c || cp == 0x200e || cp == 0x200f || (cp >= 0x202a && cp <= 0x202e)
		|| (cp >= 0x2066 && cp <= 0x2069)
}

fn validate(s string) ! {
	mut i := 0
	for i < s.len {
		lead := s[i]
		mut tail, mut cp, mut lowest := 0, u32(lead), u32(0)
		if lead >= 0xc2 && lead <= 0xdf {
			tail, cp, lowest = 1, u32(lead & 0x1f), u32(0x80)
		} else if lead >= 0xe0 && lead <= 0xef {
			tail, cp, lowest = 2, u32(lead & 0x0f), u32(0x800)
		} else if lead >= 0xf0 && lead <= 0xf4 {
			tail, cp, lowest = 3, u32(lead & 0x07), u32(0x10000)
		} else if lead >= 0x80 {
			return error(err_utf8)
		}
		if tail >= s.len - i {
			return error(err_utf8)
		}
		for k in 1 .. tail + 1 {
			next := s[i + k]
			if next & 0xc0 != 0x80 {
				return error(err_utf8)
			}
			cp = (cp << 6) | u32(next & 0x3f)
		}
		if cp < lowest || (cp >= 0xd800 && cp <= 0xdfff) || cp > 0x10ffff {
			return error(err_utf8)
		}
		if is_refused(cp) {
			return error('textbuf: text contains a refused control code point')
		}
		i += tail + 1
	}
}
