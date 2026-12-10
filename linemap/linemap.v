module linemap

// The source index is opt-in. build() validates the text once so lookups can
// trust the bytes and use a binary search plus a scan of one line.

pub const max_bytes = 4_194_304
pub const max_lines = 131_072
pub const max_context_lines = 64

// Fixed messages. They never include caller input, so a hostile source cannot
// inject text into logs or UI panels through an error.
const err_not_built = 'linemap: source map not built'
const err_size = 'linemap: source too large'
const err_lines = 'linemap: too many lines'
const err_utf8 = 'linemap: invalid UTF-8'
const err_control = 'linemap: forbidden control character'
const err_bidi = 'linemap: forbidden bidirectional control'
const err_cr = 'linemap: bare carriage return'
const err_line = 'linemap: line out of range'
const err_col = 'linemap: column out of range'
const err_offset = 'linemap: offset out of range'
const err_boundary = 'linemap: offset not on a boundary'
const err_order = 'linemap: span start after end'
const err_context = 'linemap: context out of range'

// LineCol is a 1-based position. byte_col counts bytes from the line start,
// char_col counts Unicode scalar values from the line start.
pub struct LineCol {
pub:
	line     int
	byte_col int
	char_col int
}

// SpanPos is a half-open byte span [start_byte, end_byte) with both ends
// resolved to line positions.
pub struct SpanPos {
pub:
	start      LineCol
	end        LineCol
	start_byte int
	end_byte   int
}

// ByteRange is a half-open byte span that excludes the line terminator.
pub struct ByteRange {
pub:
	start int
	end   int
}

// ExcerptLine is one line of an excerpt. For highlighted lines start_col is an
// inclusive and end_col an exclusive 1-based char_col; otherwise both are 0.
pub struct ExcerptLine {
pub:
	line        int
	text        string
	highlighted bool
	start_col   int
	end_col     int
}

// SourceMap skips its private fields during JSON decoding, so a decoded
// map stays unbuilt. The read-only methods borrow the map so callers can
// query it repeatedly with ownership checking enabled.
pub struct SourceMap {
	initialized bool   @[skip]
	src         string @[skip]
	starts      []int  @[skip]
	ends        []int  @[skip]
}

// build validates src and indexes its lines. A final LF or CRLF opens one more
// empty line, and the empty string is one empty line.
pub fn build(src string) !SourceMap {
	n := src.len
	if n > max_bytes {
		return error(err_size)
	}
	mut starts := [0]
	mut ends := []int{}
	mut i := 0
	for i < n {
		b := int(src[i])
		mut term := 0
		if b == 0x0d {
			// A lone CR would make line splitting depend on the reader.
			if n - i < 2 || src[i + 1] != 0x0a {
				return error(err_cr)
			}
			term = 2
		} else if b == 0x0a {
			term = 1
		}
		if term > 0 {
			if starts.len == max_lines {
				return error(err_lines)
			}
			ends << i
			i += term
			starts << i
			continue
		}
		if b < 0x80 {
			// Tab is the only C0 control allowed inside a line.
			if (b < 0x20 && b != 0x09) || b == 0x7f {
				return error(err_control)
			}
			i++
			continue
		}
		size := lead_size(b)
		if size == 0 || n - i < size {
			return error(err_utf8)
		}
		mut cp := b & (0x7f >> size)
		for k in 1 .. size {
			c := int(src[i + k])
			if (c & 0xc0) != 0x80 {
				return error(err_utf8)
			}
			cp = cp * 64 + (c & 0x3f)
		}
		// The lead byte filter already removed 2-byte overlongs.
		if (size == 3 && (cp < 0x800 || (cp >= 0xd800 && cp <= 0xdfff)))
			|| (size == 4 && (cp < 0x10000 || cp > 0x10ffff)) {
			return error(err_utf8)
		}
		if cp < 0xa0 {
			return error(err_control)
		}
		if is_bidi(cp) {
			return error(err_bidi)
		}
		i += size
	}
	ends << n
	// Appends leave spare slots; exact-length copies keep the index at its size.
	return SourceMap{
		initialized: true
		src:         src
		starts:      starts[..starts.len].clone()
		ends:        ends[..ends.len].clone()
	}
}

// lead_size is the byte length of the character a lead byte starts, or 0 when
// the byte can never start a well-formed character (C0, C1, F5..FF and
// continuation bytes).
fn lead_size(b int) int {
	if b < 0x80 {
		return 1
	}
	if b >= 0xc2 && b <= 0xdf {
		return 2
	}
	if b >= 0xe0 && b <= 0xef {
		return 3
	}
	if b >= 0xf0 && b <= 0xf4 {
		return 4
	}
	return 0
}

// is_bidi lists the 12 bidirectional controls that can reorder displayed text
// so that it no longer matches the bytes a reader or compiler sees.
fn is_bidi(cp int) bool {
	return cp == 0x61c || cp == 0x200e || cp == 0x200f || (cp >= 0x202a && cp <= 0x202e)
		|| (cp >= 0x2066 && cp <= 0x2069)
}

// len_bytes is the source size in bytes; 0 for an unbuilt map.
pub fn (m &SourceMap) len_bytes() int {
	return m.src.len
}

// line_count is the number of lines (at least 1 once built); 0 for an unbuilt
// map, whose index arrays are empty.
pub fn (m &SourceMap) line_count() int {
	return m.starts.len
}

// bounds trusts a line number that the caller already checked.
fn (m &SourceMap) bounds(line int) ByteRange {
	return ByteRange{
		start: m.starts[line - 1]
		end:   m.ends[line - 1]
	}
}

// line_range returns the bytes of a line without its CR/LF terminator. line
// runs from 1 through line_count(), both included.
pub fn (m &SourceMap) line_range(line int) !ByteRange {
	if !m.initialized {
		return error(err_not_built)
	}
	if line < 1 || line > m.starts.len {
		return error(err_line)
	}
	return m.bounds(line)
}

// line_text returns the text of a line without its terminator.
pub fn (m &SourceMap) line_text(line int) !string {
	r := m.line_range(line)!
	return m.src[r.start..r.end]
}

// char_count counts characters in [from, to) by skipping continuation bytes;
// this is exact because build() rejected malformed UTF-8.
fn (m &SourceMap) char_count(from int, to int) int {
	mut count := 0
	for j in from .. to {
		if (m.src[j] & 0xc0) != 0x80 {
			count++
		}
	}
	return count
}

// line_index returns the 0-based line holding offset: the last line whose
// start is <= offset. starts[0] is 0, so a valid offset always has an answer.
fn (m &SourceMap) line_index(offset int) int {
	mut lo := 0
	mut hi := m.starts.len - 1
	for lo < hi {
		mid := lo + (hi - lo + 1) / 2
		if m.starts[mid] <= offset {
			lo = mid
		} else {
			hi = mid - 1
		}
	}
	return lo
}

// offset_to_line_col resolves a byte offset from 0 through len_bytes(), both
// included. It must start a character (or be the end) and must not sit
// between the CR and LF of one terminator.
pub fn (m &SourceMap) offset_to_line_col(offset int) !LineCol {
	if !m.initialized {
		return error(err_not_built)
	}
	if offset < 0 || offset > m.src.len {
		return error(err_offset)
	}
	if offset < m.src.len && (m.src[offset] & 0xc0) == 0x80 {
		return error(err_boundary)
	}
	idx := m.line_index(offset)
	// Past the line end but before the next line start can only be the LF of
	// a CRLF, because a single LF terminator ends exactly at the next start.
	if offset > m.ends[idx] {
		return error(err_boundary)
	}
	start := m.starts[idx]
	return LineCol{
		line:     idx + 1
		byte_col: offset - start + 1
		char_col: m.char_count(start, offset) + 1
	}
}

// line_col_to_offset maps a line (1 through line_count(), both included) and
// a char_col (1 through the line length in characters plus 1, both included;
// the last value is the end of the line) to a byte offset.
pub fn (m &SourceMap) line_col_to_offset(line int, char_col int) !int {
	r := m.line_range(line)!
	mut pos := r.start
	mut col := 1
	// The walk stops at the line end, and a char_col below 1 never enters it,
	// so both kinds of bad column end up as col != char_col.
	for col < char_col && pos < r.end {
		pos += lead_size(int(m.src[pos]))
		col++
	}
	if col != char_col {
		return error(err_col)
	}
	return pos
}

// span_pos resolves the half-open span [start_byte, end_byte). Both ends use
// the offset_to_line_col rules and start_byte must not exceed end_byte.
pub fn (m &SourceMap) span_pos(start_byte int, end_byte int) !SpanPos {
	start := m.offset_to_line_col(start_byte)!
	end := m.offset_to_line_col(end_byte)!
	if start_byte > end_byte {
		return error(err_order)
	}
	return SpanPos{
		start:      start
		end:        end
		start_byte: start_byte
		end_byte:   end_byte
	}
}

// excerpt returns the lines of the span plus context_lines lines on each side
// (0 through max_context_lines, both included), clamped to the document. Lines
// from the span start line through the span end line are highlighted. A span
// that ends at column 1 of a line highlights that line with an empty range.
pub fn (m &SourceMap) excerpt(start_byte int, end_byte int, context_lines int) ![]ExcerptLine {
	sp := m.span_pos(start_byte, end_byte)!
	if context_lines < 0 || context_lines > max_context_lines {
		return error(err_context)
	}
	first := if sp.start.line > context_lines { sp.start.line - context_lines } else { 1 }
	wanted := sp.end.line + context_lines
	stop := if wanted < m.starts.len { wanted + 1 } else { m.starts.len + 1 }
	mut out := []ExcerptLine{cap: stop - first}
	for line in first .. stop {
		r := m.bounds(line)
		highlighted := line >= sp.start.line && line <= sp.end.line
		mut start_col := 0
		mut end_col := 0
		if highlighted {
			start_col = if line == sp.start.line { sp.start.char_col } else { 1 }
			end_col = if line == sp.end.line {
				sp.end.char_col
			} else {
				m.char_count(r.start, r.end) + 1
			}
		}
		out << ExcerptLine{
			line:        line
			text:        m.src[r.start..r.end]
			highlighted: highlighted
			start_col:   start_col
			end_col:     end_col
		}
	}
	return out
}
