module linemap

import x.json2

// Helpers keep every error-returning call out of assert expressions.
fn must_build(src string) SourceMap {
	return build(src) or { panic('unexpected build failure') }
}

fn build_err(src string) string {
	_ := build(src) or { return err.msg() }
	return 'ok'
}

fn range_err(m SourceMap, line int) string {
	_ := m.line_range(line) or { return err.msg() }
	return 'ok'
}

fn text_err(m SourceMap, line int) string {
	_ := m.line_text(line) or { return err.msg() }
	return 'ok'
}

fn lc_err(m SourceMap, offset int) string {
	_ := m.offset_to_line_col(offset) or { return err.msg() }
	return 'ok'
}

fn off_err(m SourceMap, line int, col int) string {
	_ := m.line_col_to_offset(line, col) or { return err.msg() }
	return 'ok'
}

fn span_err(m SourceMap, s int, e int) string {
	_ := m.span_pos(s, e) or { return err.msg() }
	return 'ok'
}

fn exc_err(m SourceMap, s int, e int, ctx int) string {
	_ := m.excerpt(s, e, ctx) or { return err.msg() }
	return 'ok'
}

fn must_range(m SourceMap, line int) ByteRange {
	return m.line_range(line) or { panic('unexpected range failure') }
}

fn must_lc(m SourceMap, offset int) LineCol {
	return m.offset_to_line_col(offset) or { panic('unexpected position failure') }
}

fn must_off(m SourceMap, line int, col int) int {
	return m.line_col_to_offset(line, col) or { panic('unexpected offset failure') }
}

fn must_span(m SourceMap, s int, e int) SpanPos {
	return m.span_pos(s, e) or { panic('unexpected span failure') }
}

fn must_exc(m SourceMap, s int, e int, ctx int) []ExcerptLine {
	return m.excerpt(s, e, ctx) or { panic('unexpected excerpt failure') }
}

fn must_text(m SourceMap, line int) string {
	return m.line_text(line) or { panic('unexpected text failure') }
}

fn lc(line int, byte_col int, char_col int) LineCol {
	return LineCol{
		line:     line
		byte_col: byte_col
		char_col: char_col
	}
}

fn enc(cp int) string {
	return rune(cp).str()
}

// 32-bit extremes spelled out so the same test runs on both int widths.
const lo32 = -2147483647 - 1
const hi32 = 2147483647

struct SrcCase {
	src  string
	want string
}

fn test_constants() {
	assert max_bytes == 4194304
	assert max_lines == 131072
	assert max_context_lines == 64
}

fn test_error_strings_are_distinct_fixed_ascii() {
	all := [err_not_built, err_size, err_lines, err_utf8, err_control, err_bidi, err_cr, err_line,
		err_col, err_offset, err_boundary, err_order, err_context]
	for i, a in all {
		assert a.starts_with('linemap: ')
		for ch in a.bytes() {
			assert ch >= 0x20 && ch < 0x7f
		}
		for j in i + 1 .. all.len {
			assert a != all[j]
		}
	}
}

fn test_empty_source_is_one_empty_line() {
	m := must_build('')
	assert m.line_count() == 1
	assert m.len_bytes() == 0
	r := must_range(m, 1)
	assert r.start == 0
	assert r.end == 0
	assert must_text(m, 1) == ''
	assert must_lc(m, 0) == lc(1, 1, 1)
	assert must_off(m, 1, 1) == 0
	assert off_err(m, 1, 2) == err_col
	assert must_span(m, 0, 0).end == lc(1, 1, 1)
}

fn test_lf_and_crlf_lines() {
	m := must_build('ab\r\ncd\nef')
	assert m.line_count() == 3
	assert m.len_bytes() == 9
	r1 := must_range(m, 1)
	r2 := must_range(m, 2)
	r3 := must_range(m, 3)
	assert r1.start == 0 && r1.end == 2
	assert r2.start == 4 && r2.end == 6
	assert r3.start == 7 && r3.end == 9
	assert must_text(m, 1) == 'ab'
	assert must_text(m, 2) == 'cd'
	assert must_text(m, 3) == 'ef'
	assert must_lc(m, 2) == lc(1, 3, 3)
	assert lc_err(m, 3) == err_boundary
	assert must_lc(m, 4) == lc(2, 1, 1)
	assert must_lc(m, 6) == lc(2, 3, 3)
	assert must_lc(m, 7) == lc(3, 1, 1)
	assert must_lc(m, 9) == lc(3, 3, 3)
}

fn test_trailing_terminator_opens_empty_line() {
	m := must_build('a\n')
	assert m.line_count() == 2
	r := must_range(m, 2)
	assert r.start == 2 && r.end == 2
	assert must_lc(m, 2) == lc(2, 1, 1)
	c := must_build('a\r\n')
	assert c.line_count() == 2
	cr := must_range(c, 2)
	assert cr.start == 3 && cr.end == 3
	assert must_lc(c, 3) == lc(2, 1, 1)
	assert must_build('a').line_count() == 1
	assert must_build('\n').line_count() == 2
	assert must_build('\r\n\r\n').line_count() == 3
}

fn test_utf8_columns() {
	// a, 2-byte, 3-byte, 4-byte, b
	m := must_build('a' + enc(0xe9) + enc(0x20ac) + enc(0x1f600) + 'b')
	assert m.len_bytes() == 11
	byte_offsets := [0, 1, 3, 6, 10, 11]
	for k, off in byte_offsets {
		assert must_lc(m, off) == lc(1, off + 1, k + 1)
		assert must_off(m, 1, k + 1) == off
	}
	for off in [2, 4, 5, 7, 8, 9] {
		assert lc_err(m, off) == err_boundary
	}
	assert off_err(m, 1, 7) == err_col
	n := must_build(enc(0xe9) + '\n' + enc(0x20ac) + 'x')
	assert must_lc(n, 6) == lc(2, 4, 2)
	assert must_lc(n, 3) == lc(2, 1, 1)
	assert must_off(n, 2, 2) == 6
	assert must_text(n, 2) == enc(0x20ac) + 'x'
}

fn test_build_size_limit() {
	assert build_err('a'.repeat(max_bytes + 1)) == err_size
	m := must_build('a'.repeat(max_bytes))
	assert m.len_bytes() == max_bytes
	assert must_lc(m, max_bytes) == lc(1, max_bytes + 1, max_bytes + 1)
}

fn test_build_line_limit() {
	assert build_err('\n'.repeat(max_lines)) == err_lines
	assert build_err('\r\n'.repeat(max_lines)) == err_lines
	lf := must_build('\n'.repeat(max_lines - 1))
	assert lf.line_count() == max_lines
	crlf := must_build('\r\n'.repeat(max_lines - 1))
	assert crlf.line_count() == max_lines
	assert must_lc(crlf, crlf.len_bytes()) == lc(max_lines, 1, 1)
}

fn test_build_rejects_bare_cr() {
	for src in ['\r', 'a\r', 'a\rb', '\r\r\n', '\n\r', 'ab\r', '\ra\n'] {
		assert build_err(src) == err_cr
	}
	assert build_err('a\r\nb') == 'ok'
}

fn test_build_rejects_controls() {
	for b in [u8(0x00), 0x01, 0x08, 0x0b, 0x0c, 0x0e, 0x1b, 0x1f, 0x7f] {
		assert build_err([u8(`a`), b, u8(`b`)].bytestr()) == err_control
	}
	// C1 controls U+0080 through U+009F are the 2-byte forms C2 80 .. C2 9F.
	for b in [u8(0x80), 0x85, 0x9f] {
		assert build_err([u8(0xc2), b].bytestr()) == err_control
	}
	assert build_err('a\tb') == 'ok'
	assert build_err(' ~') == 'ok'
	assert build_err([u8(0xc2), 0xa0].bytestr()) == 'ok'
}

fn test_build_rejects_malformed_utf8() {
	cases := [
		SrcCase{[u8(0xc0), 0x80].bytestr(), err_utf8},
		SrcCase{[u8(0xc0), 0xaf].bytestr(), err_utf8},
		SrcCase{[u8(0xc1), 0x81].bytestr(), err_utf8},
		SrcCase{[u8(0xc1), 0xbf].bytestr(), err_utf8},
		SrcCase{[u8(0xe0), 0x80, 0x80].bytestr(), err_utf8},
		SrcCase{[u8(0xe0), 0x9f, 0xbf].bytestr(), err_utf8},
		SrcCase{[u8(0xf0), 0x80, 0x80, 0x80].bytestr(), err_utf8},
		SrcCase{[u8(0xf0), 0x8f, 0xbf, 0xbf].bytestr(), err_utf8},
		SrcCase{[u8(0xed), 0xa0, 0x80].bytestr(), err_utf8},
		SrcCase{[u8(0xed), 0xbf, 0xbf].bytestr(), err_utf8},
		SrcCase{[u8(0xf4), 0x90, 0x80, 0x80].bytestr(), err_utf8},
		SrcCase{[u8(0xf5), 0x80, 0x80, 0x80].bytestr(), err_utf8},
		SrcCase{[u8(0xf8), 0x88, 0x80, 0x80, 0x80].bytestr(), err_utf8},
		SrcCase{[u8(0xfe)].bytestr(), err_utf8},
		SrcCase{[u8(0xff)].bytestr(), err_utf8},
		SrcCase{[u8(0x80)].bytestr(), err_utf8},
		SrcCase{[u8(0xbf)].bytestr(), err_utf8},
		SrcCase{[u8(0xc3), 0xc3].bytestr(), err_utf8},
		SrcCase{[u8(0xc3), 0x41].bytestr(), err_utf8},
		SrcCase{[u8(0xe2), 0x82, 0x41].bytestr(), err_utf8},
		SrcCase{[u8(0xe2), 0x41, 0x41].bytestr(), err_utf8},
		SrcCase{[u8(0xf0), 0x9f, 0x98, 0x41].bytestr(), err_utf8},
		SrcCase{[u8(0xf0), 0x9f, 0x41, 0x41].bytestr(), err_utf8},
		SrcCase{[u8(0xf0), 0x41, 0x41, 0x41].bytestr(), err_utf8},
		SrcCase{[u8(`a`), 0xc3].bytestr(), err_utf8},
		SrcCase{[u8(`a`), 0xe2, 0x82].bytestr(), err_utf8},
		SrcCase{[u8(`a`), 0xf0, 0x9f, 0x98].bytestr(), err_utf8},
	]
	for c in cases {
		assert build_err(c.src) == c.want
	}
	// Edges of the valid ranges stay accepted.
	for cp in [0xa0, 0x7ff, 0x800, 0xd7ff, 0xe000, 0xfeff, 0xffff, 0x10000, 0x10ffff] {
		assert build_err(enc(cp)) == 'ok'
	}
}

fn test_build_rejects_exactly_the_12_bidi_controls() {
	bidi := [0x61c, 0x200e, 0x200f, 0x202a, 0x202b, 0x202c, 0x202d, 0x202e, 0x2066, 0x2067, 0x2068,
		0x2069]
	assert bidi.len == 12
	for cp in bidi {
		assert build_err('a' + enc(cp) + 'b') == err_bidi
	}
	for cp in [0x61b, 0x61d, 0x200b, 0x200c, 0x200d, 0x2010, 0x2028, 0x2029, 0x202f, 0x2065, 0x206a] {
		assert build_err('a' + enc(cp) + 'b') == 'ok'
	}
}

fn test_range_and_text_bounds() {
	m := must_build('ab\r\nc' + enc(0xe9) + '\nxyz')
	assert m.line_count() == 3
	for bad in [0, -1, 4, lo32, hi32, min_int, max_int] {
		assert range_err(m, bad) == err_line
		assert text_err(m, bad) == err_line
	}
	for ok in [1, 2, 3] {
		assert range_err(m, ok) == 'ok'
	}
	r := must_range(m, 2)
	assert r.start == 4 && r.end == 7
	assert must_text(m, 3) == 'xyz'
}

fn test_offset_bounds() {
	m := must_build('ab\r\nc' + enc(0xe9) + '\nxyz')
	assert m.len_bytes() == 11
	for bad in [-1, 12, lo32, hi32, min_int, max_int] {
		assert lc_err(m, bad) == err_offset
	}
	// Inside CRLF, then inside the 2-byte character.
	assert lc_err(m, 3) == err_boundary
	assert lc_err(m, 6) == err_boundary
	assert lc_err(m, 0) == 'ok'
	assert lc_err(m, 11) == 'ok'
	// The LF of a lone-LF line is a valid end-of-line offset.
	assert must_lc(m, 7) == lc(2, 4, 3)
}

fn test_line_col_bounds() {
	m := must_build('ab\r\nc' + enc(0xe9) + '\nxyz')
	for bad in [0, 4, -1, lo32, hi32, min_int, max_int] {
		assert off_err(m, bad, 1) == err_line
	}
	for bad in [0, -1, 4, lo32, hi32, min_int, max_int] {
		assert off_err(m, 1, bad) == err_col
	}
	// Valid columns run from 1 through the character count plus 1.
	assert must_off(m, 1, 3) == 2
	assert off_err(m, 1, 4) == err_col
	assert must_off(m, 2, 3) == 7
	assert off_err(m, 2, 4) == err_col
	assert must_off(m, 3, 4) == 11
	assert off_err(m, 3, 5) == err_col
}

fn test_span_bounds_one_rule_each() {
	m := must_build('ab\r\nc' + enc(0xe9) + '\nxyz')
	assert span_err(m, -1, 2) == err_offset
	assert span_err(m, lo32, 2) == err_offset
	assert span_err(m, min_int, 2) == err_offset
	assert span_err(m, 2, 12) == err_offset
	assert span_err(m, 2, hi32) == err_offset
	assert span_err(m, 2, max_int) == err_offset
	assert span_err(m, 3, 5) == err_boundary
	assert span_err(m, 2, 3) == err_boundary
	assert span_err(m, 6, 7) == err_boundary
	assert span_err(m, 5, 6) == err_boundary
	assert span_err(m, 5, 2) == err_order
	assert span_err(m, 11, 0) == err_order
	assert span_err(m, 0, 11) == 'ok'
	assert span_err(m, 2, 2) == 'ok'
	sp := must_span(m, 2, 8)
	assert sp.start == lc(1, 3, 3)
	assert sp.end == lc(3, 1, 1)
	assert sp.start_byte == 2
	assert sp.end_byte == 8
}

fn test_excerpt_context_bounds_one_rule_each() {
	m := must_build('l1\nl2\nl3\nl4\nl5\nl6\nl7')
	assert exc_err(m, 10, 11, -1) == err_context
	assert exc_err(m, 10, 11, max_context_lines + 1) == err_context
	assert exc_err(m, 10, 11, lo32) == err_context
	assert exc_err(m, 10, 11, hi32) == err_context
	assert exc_err(m, 10, 11, min_int) == err_context
	assert exc_err(m, 10, 11, max_int) == err_context
	assert exc_err(m, 10, 11, 0) == 'ok'
	assert exc_err(m, 10, 11, max_context_lines) == 'ok'
	assert exc_err(m, -1, 11, 0) == err_offset
	assert exc_err(m, 10, 99, 0) == err_offset
	assert exc_err(m, 11, 10, 0) == err_order
	assert must_exc(m, 10, 11, max_context_lines).len == 7
}

fn test_excerpt_highlight_columns() {
	m := must_build('l1\nl2\nl3\nl4\nl5\nl6\nl7')
	one := must_exc(m, 10, 11, 0)
	assert one.len == 1
	assert one[0] == ExcerptLine{
		line:        4
		text:        'l4'
		highlighted: true
		start_col:   2
		end_col:     3
	}
	ctx := must_exc(m, 10, 11, 1)
	assert ctx.len == 3
	assert ctx[0] == ExcerptLine{
		line: 3
		text: 'l3'
	}
	assert ctx[1].highlighted && ctx[1].start_col == 2 && ctx[1].end_col == 3
	assert ctx[2] == ExcerptLine{
		line: 5
		text: 'l5'
	}
	// Multi-line span: line 2 column 2 through line 4 column 2.
	multi := must_exc(m, 4, 10, 1)
	assert multi.len == 5
	assert !multi[0].highlighted && multi[0].line == 1
	assert multi[1].start_col == 2 && multi[1].end_col == 3
	assert multi[2].start_col == 1 && multi[2].end_col == 3
	assert multi[3].start_col == 1 && multi[3].end_col == 2
	assert !multi[4].highlighted && multi[4].line == 5
	// Context is clamped at both ends; line == context stays at line 1.
	line2 := must_exc(m, 4, 5, 2)
	assert line2.len == 4
	assert line2[0].line == 1
	line3 := must_exc(m, 7, 8, 2)
	assert line3.len == 5
	assert line3[0].line == 1
	line4 := must_exc(m, 10, 11, 2)
	assert line4.len == 5
	assert line4[0].line == 2
	tail := must_exc(m, 18, 19, 2)
	assert tail.len == 3
	assert tail[0].line == 5 && tail[2].line == 7
	// A span ending at column 1 of the next line highlights it with no width.
	edge := must_exc(m, 0, 3, 0)
	assert edge.len == 2
	assert edge[0].start_col == 1 && edge[0].end_col == 3
	assert edge[1].highlighted && edge[1].start_col == 1 && edge[1].end_col == 1
	// An empty span at the end of a line.
	empty := must_exc(m, 2, 2, 0)
	assert empty.len == 1
	assert empty[0].start_col == 3 && empty[0].end_col == 3
}

fn test_excerpt_text_excludes_crlf() {
	m := must_build('a\r\n' + enc(0x20ac) + 'b\r\nc')
	ex := must_exc(m, 0, m.len_bytes(), 0)
	assert ex.len == 3
	assert ex[0].text == 'a'
	assert ex[1].text == enc(0x20ac) + 'b'
	assert ex[2].text == 'c'
	assert ex[1].start_col == 1 && ex[1].end_col == 3
	assert ex[2].end_col == 2
}

fn test_zero_value_fails_closed() {
	m := SourceMap{}
	assert m.line_count() == 0
	assert m.len_bytes() == 0
	assert range_err(m, 1) == err_not_built
	assert text_err(m, 1) == err_not_built
	assert lc_err(m, 0) == err_not_built
	assert off_err(m, 1, 1) == err_not_built
	assert span_err(m, 0, 0) == err_not_built
	assert exc_err(m, 0, 0, 0) == err_not_built
	assert exc_err(m, 0, 0, -1) == err_not_built
}

fn assert_unbuilt(m SourceMap) {
	assert m.line_count() == 0
	assert m.len_bytes() == 0
	assert range_err(m, 1) == err_not_built
	assert text_err(m, 1) == err_not_built
	assert lc_err(m, 0) == err_not_built
	assert off_err(m, 1, 1) == err_not_built
	assert span_err(m, 0, 0) == err_not_built
	assert exc_err(m, 0, 0, 0) == err_not_built
}

fn test_forged_json_fails_closed() {
	forged := [
		'{}',
		'{"initialized":true}',
		'{"initialized":true,"src":"abc"}',
		'{"src":"abc","starts":[0],"ends":[3]}',
		'{"initialized":true,"src":"abc","starts":[0],"ends":[3]}',
		'{"initialized":true,"src":"abcdefghij","starts":[0,5],"ends":[4,9]}',
		'{"initialized":true,"starts":[0,0,0],"ends":[99,99,99]}',
		'{"unknown":1}',
	]
	mut decoded := 0
	for raw in forged {
		m := json2.decode[SourceMap](raw) or { continue }
		decoded++
		assert_unbuilt(m)
	}
	assert decoded == 8
	// Wrong-shape JSON may be refused or decoded depending on the V version;
	// either way no usable map can come out of it.
	if arr := json2.decode[SourceMap]('[1,2]') {
		assert_unbuilt(arr)
	}
}

fn test_built_value_is_not_decoded_back() {
	m := must_build('a\nb')
	raw := json2.encode(m)
	back := json2.decode[SourceMap](raw) or { SourceMap{} }
	assert back.line_count() == 0
	assert lc_err(back, 0) == err_not_built
	assert m.line_count() == 2
}

fn test_copies_are_isolated_from_both_sides() {
	// Five lines: the index arrays are only partly filled after build().
	mut a := must_build('a\nbb\r\nccc\ndddd\neeeee')
	mut b := a
	assert b.line_count() == 5
	a = must_build('x\ny')
	assert a.line_count() == 2
	assert b.line_count() == 5
	assert must_text(b, 5) == 'eeeee'
	assert must_text(a, 2) == 'y'
	b = must_build('only')
	assert b.line_count() == 1
	assert a.line_count() == 2
	assert must_text(a, 1) == 'x'
	assert lc_err(a, 3) == 'ok'
	assert lc_err(b, 5) == err_offset
	// Excerpt results are fresh arrays; editing one never alters another.
	mut first := must_exc(a, 0, 1, 1)
	first[0] = ExcerptLine{}
	second := must_exc(a, 0, 1, 1)
	assert second[0].text == 'x'
	assert second[0].highlighted
}

fn test_index_and_excerpt_have_exact_capacity() {
	// build() grows its index by appending, which leaves spare slots; 1001
	// lines cannot fill a doubled capacity exactly.
	for src in ['', 'a', 'a\n', 'a\r\nb\nc', 'x\n'.repeat(1000)] {
		m := must_build(src)
		assert m.starts.len == m.line_count()
		assert m.ends.len == m.starts.len
		assert m.starts.cap == m.starts.len
		assert m.ends.cap == m.ends.len
		ex := must_exc(m, 0, src.len, max_context_lines)
		assert ex.len == m.line_count()
		assert ex.cap == ex.len
	}
}

struct Rng {
mut:
	state u64
}

fn (mut r Rng) next(n int) int {
	r.state = r.state * u64(6364136223846793005) + u64(1442695040888963407)
	return int((r.state >> 33) % u64(n))
}

const pieces = ['a', 'Z', ' ', '\t', '~', 'é', '€', '😀']!

fn gen_doc(mut r Rng) string {
	lines := 1 + r.next(6)
	mut s := ''
	for li in 0 .. lines {
		chars := r.next(6)
		for _ in 0 .. chars {
			s += pieces[r.next(pieces.len)]
		}
		if li < lines - 1 {
			s += if r.next(2) == 0 { '\n' } else { '\r\n' }
		}
	}
	return s
}

// The reference model below shares no code with the implementation: it scans
// bytes linearly and counts characters with the standard library.
struct RefPos {
	ok       bool
	line     int
	byte_col int
	char_col int
}

fn ref_pos(src string, off int) RefPos {
	if off < 0 || off > src.len {
		return RefPos{}
	}
	if off < src.len && src[off] >= 0x80 && src[off] < 0xc0 {
		return RefPos{}
	}
	if off > 0 && off < src.len && src[off - 1] == 0x0d && src[off] == 0x0a {
		return RefPos{}
	}
	mut line := 1
	mut line_start := 0
	for j in 0 .. off {
		if src[j] == 0x0a {
			line++
			line_start = j + 1
		}
	}
	return RefPos{
		ok:       true
		line:     line
		byte_col: off - line_start + 1
		char_col: src[line_start..off].runes().len + 1
	}
}

fn ref_offset(src string, line int, col int) int {
	for off in 0 .. src.len + 1 {
		p := ref_pos(src, off)
		if p.ok && p.line == line && p.char_col == col {
			return off
		}
	}
	return -1
}

fn ref_lines(src string) []string {
	return src.replace('\r\n', '\n').split('\n')
}

fn ref_excerpt(src string, s int, e int, ctx int) []ExcerptLine {
	lines := ref_lines(src)
	ps := ref_pos(src, s)
	pe := ref_pos(src, e)
	lo := if ps.line - ctx > 1 { ps.line - ctx } else { 1 }
	hi := if pe.line + ctx < lines.len { pe.line + ctx } else { lines.len }
	mut out := []ExcerptLine{}
	for l in lo .. hi + 1 {
		hl := l >= ps.line && l <= pe.line
		mut sc := 0
		mut ec := 0
		if hl {
			sc = if l == ps.line { ps.char_col } else { 1 }
			ec = if l == pe.line { pe.char_col } else { lines[l - 1].runes().len + 1 }
		}
		out << ExcerptLine{
			line:        l
			text:        lines[l - 1]
			highlighted: hl
			start_col:   sc
			end_col:     ec
		}
	}
	return out
}

const oracle_steps = 3200

fn test_random_oracle_against_naive_model() {
	mut r := Rng{
		state: 0x5eed1234
	}
	mut steps := 0
	mut pos_ok := 0
	mut span_ok := 0
	mut exc_ok := 0
	mut exc_err_count := 0
	for _ in 0 .. oracle_steps {
		steps++
		src := gen_doc(mut r)
		m := must_build(src)
		lines := ref_lines(src)
		assert m.line_count() == lines.len
		assert m.len_bytes() == src.len
		assert m.starts.cap == m.starts.len
		assert m.ends.cap == m.ends.len
		for li, text in lines {
			assert must_text(m, li + 1) == text
			rg := must_range(m, li + 1)
			assert rg.end - rg.start == text.len
		}
		top := src.len + 2
		for off in -1 .. top {
			p := ref_pos(src, off)
			if p.ok {
				pos_ok++
				got := must_lc(m, off)
				assert got == lc(p.line, p.byte_col, p.char_col)
				assert must_off(m, got.line, got.char_col) == off
			} else {
				assert lc_err(m, off) != 'ok'
			}
		}
		line_top := lines.len + 2
		for line in 0 .. line_top {
			col_top := if line >= 1 && line <= lines.len {
				lines[line - 1].runes().len + 3
			} else {
				3
			}
			for col in 0 .. col_top {
				want := ref_offset(src, line, col)
				if want >= 0 {
					assert must_off(m, line, col) == want
				} else {
					assert off_err(m, line, col) != 'ok'
				}
			}
		}
		for _ in 0 .. 4 {
			s := r.next(src.len + 3) - 1
			e := r.next(src.len + 3) - 1
			ctx := r.next(70) - 2
			ps := ref_pos(src, s)
			pe := ref_pos(src, e)
			if ps.ok && pe.ok && s <= e {
				span_ok++
				sp := must_span(m, s, e)
				assert sp.start == lc(ps.line, ps.byte_col, ps.char_col)
				assert sp.end == lc(pe.line, pe.byte_col, pe.char_col)
				assert sp.start_byte == s && sp.end_byte == e
				if ctx >= 0 && ctx <= max_context_lines {
					exc_ok++
					got := must_exc(m, s, e, ctx)
					want := ref_excerpt(src, s, e, ctx)
					assert got.len == want.len
					assert got.cap == got.len
					for k in 0 .. want.len {
						assert got[k] == want[k]
					}
				} else {
					exc_err_count++
					assert exc_err(m, s, e, ctx) == err_context
				}
			} else {
				assert span_err(m, s, e) != 'ok'
				assert exc_err(m, s, e, ctx) != 'ok'
			}
		}
	}
	assert steps == oracle_steps
	// The generator must exercise both outcomes, or the oracle proves little.
	assert pos_ok > 20000
	assert span_ok > 2000
	assert exc_ok > 2000
	assert exc_err_count > 20
}

fn test_excerpt_full_context_around_utf8_crlf() {
	src := 'x\n'.repeat(65) + 'é\r\n' + 'y\n'.repeat(65)
	m := must_build(src)
	ex := must_exc(m, 130, 134, 64)
	assert ex.len == 130
	assert ex.cap == 130
	assert ex[0] == ExcerptLine{ line: 2, text: 'x' }
	assert ex[64] == ExcerptLine{
		line:        66
		text:        'é'
		highlighted: true
		start_col:   1
		end_col:     2
	}
	assert ex[65] == ExcerptLine{
		line:        67
		text:        'y'
		highlighted: true
		start_col:   1
		end_col:     1
	}
	assert ex[129] == ExcerptLine{ line: 131, text: 'y' }
	assert exc_err(m, 130, 133, 64) == err_boundary
	assert exc_err(m, 130, 134, 65) == err_context
}
