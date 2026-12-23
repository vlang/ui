import textbuf
import x.json2

// Runes of every encoded width: 1, 2, 3 and 4 bytes.
const mixed = 'aé€\U0001F600z'

struct Prng {
mut:
	state u64
}

fn (mut r Prng) below(n int) int {
	r.state = r.state * 6364136223846793005 + 1442695040888963407
	return int((r.state >> 33) % u64(n))
}

fn make(initial string) textbuf.Buffer {
	return textbuf.new(initial, textbuf.Options{}) or { panic(err) }
}

fn failure(b textbuf.Buffer, start int, end int, text string) string {
	mut c := b
	c.replace(start, end, text) or {
		assert c.text() == b.text()
		assert c.piece_count() == b.piece_count()
		assert c.len_bytes() == b.len_bytes()
		return err.msg()
	}
	return ''
}

fn is_boundary(s string, i int) bool {
	return i == 0 || i == s.len || s[i] & 0xc0 != 0x80
}

fn boundaries(s string) []int {
	mut out := []int{}
	for i in 0 .. s.len + 1 {
		if is_boundary(s, i) {
			out << i
		}
	}
	return out
}

fn check_against(b textbuf.Buffer, want string, mut r Prng) ! {
	assert b.text() == want
	assert b.len_bytes() == want.len
	lines := want.split('\n')
	assert b.line_count() == lines.len
	mut offset := 0
	for n, line in lines {
		assert b.line(n)! == line
		assert b.line_byte_offset(n)! == offset
		for col in 0 .. line.len + 1 {
			at := offset + col
			if is_boundary(want, at) {
				assert b.byte_to_line_col(at)! == textbuf.LineCol{n, col}
				assert b.line_col_to_byte(textbuf.LineCol{n, col})! == at
				assert b.slice(0, at)! == want[..at]
				assert b.slice(at, want.len)! == want[at..]
			} else {
				if _ := b.byte_to_line_col(at) {
					assert false
				}
				if _ := b.line_col_to_byte(textbuf.LineCol{n, col}) {
					assert false
				}
				if _ := b.slice(at, want.len) {
					assert false
				}
			}
		}
		if _ := b.line_col_to_byte(textbuf.LineCol{n, line.len + 1}) {
			assert false
		}
		offset += line.len + 1
	}
	if _ := b.line(lines.len) {
		assert false
	}
	points := boundaries(want)
	for _ in 0 .. 4 {
		x := points[r.below(points.len)]
		y := points[r.below(points.len)]
		start := if x < y { x } else { y }
		end := if x < y { y } else { x }
		assert b.slice(start, end)! == want[start..end]
	}
}

fn test_readme_example() {
	mut buf := textbuf.new('hello\nworld', textbuf.Options{})!
	span := buf.replace(6, 11, 'V')!
	assert span == textbuf.EditSpan{6, 11, 7}
	assert buf.text() == 'hello\nV'
	assert buf.line_count() == 2
	assert buf.line(1)! == 'V'
	assert buf.byte_to_line_col(7)! == textbuf.LineCol{1, 1}
	assert buf.line_col_to_byte(textbuf.LineCol{0, 5})! == 5
}

fn test_empty_and_line_rules() {
	mut r := Prng{1}
	for s in ['', '\n', '\n\n', 'a', 'a\n', '\na', 'a\r\nb\r\n', 'a\rb', 'x y z', mixed] {
		check_against(make(s), s, mut r)!
	}
	empty := make('')
	assert empty.line_count() == 1
	assert empty.piece_count() == 0
	assert empty.line(0)! == ''
	crlf := make('a\r\nb')
	assert crlf.line(0)! == 'a\r'
	assert crlf.byte_to_line_col(2)! == textbuf.LineCol{0, 2}
	assert crlf.byte_to_line_col(3)! == textbuf.LineCol{1, 0}
}

fn test_edits_and_spans() {
	mut b := make('')
	mut span := b.insert(0, 'ad')!
	assert span == textbuf.EditSpan{0, 0, 2}
	span = b.insert(1, 'bc')!
	assert span == textbuf.EditSpan{1, 1, 3}
	assert b.text() == 'abcd'
	span = b.delete(1, 3)!
	assert span == textbuf.EditSpan{1, 3, 1}
	assert b.text() == 'ad'
	span = b.replace(0, 2, 'xyz\n')!
	assert span == textbuf.EditSpan{0, 2, 4}
	assert b.text() == 'xyz\n'
	pieces := b.piece_count()
	span = b.delete(2, 2)!
	assert span == textbuf.EditSpan{2, 2, 2}
	span = b.insert(2, '')!
	assert span == textbuf.EditSpan{2, 2, 2}
	assert b.piece_count() == pieces
	b.delete(0, 4)!
	assert b.text() == ''
	assert b.piece_count() == 0
	assert b.line_count() == 1
}

fn test_sequential_typing_coalesces() {
	mut b := make('[]')
	for i, c in ['h', 'e', 'y', '\n', 'é'] {
		b.insert(1 + i, c)!
	}
	assert b.text() == '[hey\né]'
	assert b.piece_count() == 3
	assert b.line_count() == 2
}

fn test_range_refusals() {
	b := make('abc')
	for pair in [[-1, 0], [0, -1], [2, 1], [0, 4], [4, 4], [min_int, 0], [0, max_int]] {
		assert failure(b, pair[0], pair[1], 'x').contains('out of bounds')
		if _ := b.slice(pair[0], pair[1]) {
			assert false
		}
	}
	for n in [-1, 1, max_int, min_int] {
		if _ := b.line(n) {
			assert false
		}
		if _ := b.line_byte_offset(n) {
			assert false
		}
		if _ := b.line_col_to_byte(textbuf.LineCol{n, 0}) {
			assert false
		}
	}
	for col in [-1, 4, max_int, min_int] {
		if _ := b.line_col_to_byte(textbuf.LineCol{0, col}) {
			assert false
		}
	}
	// A negative column on a later line would otherwise land inside the previous line.
	lines := make('a\nbc')
	for lc in [textbuf.LineCol{1, -1}, textbuf.LineCol{1, min_int}, textbuf.LineCol{0, -1},
		textbuf.LineCol{1, 3}, textbuf.LineCol{0, 2}] {
		if _ := lines.line_col_to_byte(lc) {
			assert false
		}
	}
	assert lines.line_col_to_byte(textbuf.LineCol{1, 0})! == 2
	assert lines.line_col_to_byte(textbuf.LineCol{0, 1})! == 1
	for offset in [-1, 4] {
		if _ := b.byte_to_line_col(offset) {
			assert false
		}
	}
}

fn test_multi_byte_boundaries_are_refused() {
	mut split := make('')
	// Insert rune by rune in reverse so every boundary is also a piece boundary.
	for c in ['z', '\U0001F600', '€', 'é', 'a'] {
		split.insert(0, c)!
	}
	for b in [make(mixed), split] {
		assert b.text() == mixed
		for offset in [2, 4, 5, 7, 8, 9] {
			assert failure(b, offset, offset, 'x').contains('splits')
			assert failure(b, offset, b.len_bytes(), '').contains('splits')
			assert failure(b, 0, offset, '').contains('splits')
			assert failure(b, offset, offset, '').contains('splits')
			if _ := b.slice(0, offset) {
				assert false
			}
			if _ := b.byte_to_line_col(offset) {
				assert false
			}
			if _ := b.line_col_to_byte(textbuf.LineCol{0, offset}) {
				assert false
			}
		}
		for offset in [0, 1, 3, 6, 10, 11] {
			assert failure(b, offset, offset, 'x') == ''
			assert b.line_col_to_byte(textbuf.LineCol{0, offset})! == offset
		}
	}
}

fn test_invalid_utf8_is_refused() {
	bad := [[u8(0x80)], [u8(0xbf)], [u8(0xc0), 0xaf], [u8(0xc1), 0xbf], [u8(0xc2)], [u8(0xc2),
		0x41], [u8(0xe0), 0x80, 0x80], [u8(0xe0), 0x9f, 0xbf], [u8(0xe2), 0x82],
		[u8(0xed), 0xa0, 0x80], [u8(0xed), 0xbf, 0xbf], [u8(0xf0), 0x80, 0x80, 0x80],
		[u8(0xf0), 0x8f, 0xbf, 0xbf], [u8(0xf0), 0x9f, 0x98], [u8(0xf4), 0x90, 0x80, 0x80],
		[u8(0xf5), 0x80, 0x80, 0x80], [u8(0xfe)], [u8(0xff)], [u8(0x61), 0xa9]]
	b := make('ok')
	for bytes in bad {
		s := bytes.bytestr()
		assert failure(b, 1, 1, s) == 'textbuf: text is not valid UTF-8'
		assert failure(b, 0, 2, 'fine' + s) == 'textbuf: text is not valid UTF-8'
		if _ := textbuf.new(s, textbuf.Options{}) {
			assert false
		}
	}
}

fn test_code_point_policy() {
	mut refused := [0x7f, 0x061c, 0x200e, 0x200f]
	for cp in 0 .. 0x20 {
		if cp !in [9, 10, 13] {
			refused << cp
		}
	}
	for cp in 0x80 .. 0xa0 {
		refused << cp
	}
	for cp in 0x202a .. 0x202f {
		refused << cp
	}
	for cp in 0x2066 .. 0x206a {
		refused << cp
	}
	b := make('ok')
	for cp in refused {
		s := utf32(cp)
		assert failure(b, 1, 1, s) == 'textbuf: text contains a refused control code point'
		if _ := textbuf.new(s, textbuf.Options{}) {
			assert false
		}
	}
	for cp in [9, 10, 13, 0x20, 0x7e, 0xa0, 0x7ff, 0x800, 0x061b, 0x061d, 0x200d, 0x2010, 0x2028,
		0x2029, 0x202f, 0x2065, 0x206a, 0xd7ff, 0xe000, 0xfeff, 0xfffd, 0xffff, 0x10000, 0x10ffff] {
		assert failure(b, 1, 1, utf32(cp)) == ''
	}
}

fn utf32(cp int) string {
	if cp < 0x80 {
		return [u8(cp)].bytestr()
	}
	if cp < 0x800 {
		return [u8(0xc0 | (cp >> 6)), u8(0x80 | (cp & 0x3f))].bytestr()
	}
	if cp < 0x10000 {
		return [u8(0xe0 | (cp >> 12)), u8(0x80 | ((cp >> 6) & 0x3f)), u8(0x80 | (cp & 0x3f))].bytestr()
	}
	return [u8(0xf0 | (cp >> 18)), u8(0x80 | ((cp >> 12) & 0x3f)), u8(0x80 | ((cp >> 6) & 0x3f)),
		u8(0x80 | (cp & 0x3f))].bytestr()
}

fn test_option_bounds() {
	assert textbuf.default_max_bytes == 4194304
	assert textbuf.max_bytes_limit == 16777216
	assert textbuf.default_max_pieces == 4096
	assert textbuf.max_pieces_limit == 32768
	for n in [min_int, -1, 0, textbuf.max_bytes_limit + 1] {
		if _ := textbuf.new('', textbuf.Options{ max_bytes: n }) {
			assert false
		}
	}
	for n in [min_int, -1, 0, textbuf.max_pieces_limit + 1] {
		if _ := textbuf.new('', textbuf.Options{ max_pieces: n }) {
			assert false
		}
	}
	textbuf.new('a', textbuf.Options{1, 1})!
	textbuf.new('', textbuf.Options{textbuf.max_bytes_limit, textbuf.max_pieces_limit})!
}

fn test_max_bytes_exact_and_one_past() {
	opts := textbuf.Options{
		max_bytes: 8
	}
	if _ := textbuf.new('123456789', opts) {
		assert false
	}
	mut b := textbuf.new('12345678', opts)!
	assert failure(b, 8, 8, 'x') == 'textbuf: edit exceeds max_bytes'
	assert failure(b, 0, 1, 'xy') == 'textbuf: edit exceeds max_bytes'
	assert failure(b, 0, 1, 'é') == 'textbuf: edit exceeds max_bytes'
	b.replace(0, 2, 'é')!
	assert b.len_bytes() == 8
	b.delete(0, 2)!
	b.insert(6, 'yz')!
	assert b.len_bytes() == 8
	assert b.text() == '345678yz'
}

fn test_append_store_is_reclaimed() {
	mut b := textbuf.new('ab', textbuf.Options{ max_bytes: 8 })!
	for _ in 0 .. 100 {
		b.insert(1, 'wxyz')!
		assert b.text() == 'awxyzb'
		b.delete(1, 5)!
		assert b.text() == 'ab'
	}
	b.compact()!
	for _ in 0 .. 3 {
		b.replace(1, b.len_bytes(), '1234')!
	}
	assert b.text() == 'a1234'
	assert b.piece_count() == 1
}

fn test_max_pieces_exact_and_one_past() {
	// An insertion in the middle of one piece needs exactly three.
	mut tight := textbuf.new('abcd', textbuf.Options{ max_pieces: 2 })!
	assert failure(tight, 2, 2, 'x') == 'textbuf: edit exceeds max_pieces'
	assert failure(tight, 1, 3, 'x') == 'textbuf: edit exceeds max_pieces'
	tight.insert(4, 'e')!
	assert tight.piece_count() == 2
	assert failure(tight, 0, 0, 'x') == 'textbuf: edit exceeds max_pieces'
	assert failure(tight, 1, 2, '') == 'textbuf: edit exceeds max_pieces'
	tight.insert(5, 'f')!
	assert tight.piece_count() == 2
	tight.compact()!
	assert tight.piece_count() == 1
	tight.delete(1, 2)!
	assert tight.text() == 'acdef'

	mut exact := textbuf.new('abcd', textbuf.Options{ max_pieces: 3 })!
	exact.insert(2, 'x')!
	assert exact.piece_count() == 3
	// Three pieces are enough for any edit of a compacted text.
	assert failure(exact, 1, 1, 'y') == 'textbuf: edit exceeds max_pieces'
	exact.compact()!
	exact.insert(1, 'y')!
	assert exact.text() == 'aybxcd'
	assert exact.piece_count() == 3
	mut single := textbuf.new('', textbuf.Options{ max_pieces: 1 })!
	single.insert(0, 'ab')!
	single.insert(2, 'c')!
	assert single.piece_count() == 1
	assert failure(single, 1, 1, 'x') == 'textbuf: edit exceeds max_pieces'
	assert failure(single, 1, 2, '') == 'textbuf: edit exceeds max_pieces'
}

fn test_compact() {
	mut b := make('one\nthree')
	b.insert(4, 'two\n')!
	assert b.piece_count() == 3
	b.compact()!
	assert b.piece_count() == 1
	assert b.text() == 'one\ntwo\nthree'
	assert b.line(1)! == 'two'
	b.compact()!
	assert b.piece_count() == 1
	b.delete(0, b.len_bytes())!
	b.compact()!
	assert b.piece_count() == 0
	assert b.line_count() == 1
}

fn test_copies_diverge_without_cross_corruption() {
	mut base := make('<>')
	// Five one-byte appends leave spare capacity in the shared store.
	for i, c in ['a', 'b', 'c', 'd', 'e'] {
		base.insert(1 + i, c)!
	}
	mut left := base
	mut right := base
	// One-byte inserts fit that capacity; longer ones would reallocate and hide aliasing.
	left.insert(6, 'L')!
	right.insert(6, 'R')!
	assert base.text() == '<abcde>'
	assert left.text() == '<abcdeL>'
	assert right.text() == '<abcdeR>'
	left.insert(7, 'EFT\n1')!
	right.insert(7, 'IGHT\n2')!
	base.insert(0, '0')!
	assert left.text() == '<abcdeLEFT\n1>'
	assert right.text() == '<abcdeRIGHT\n2>'
	assert base.text() == '0<abcde>'
	mut copy := left
	copy.delete(0, 3)!
	copy.compact()!
	assert left.text() == '<abcdeLEFT\n1>'
	assert copy.text() == 'cdeLEFT\n1>'
}

fn test_zero_value_and_decoded_fail_closed() {
	forged := '{"initialized":true,"max_bytes":100,"max_pieces":100,"size":3,"orig":"abc","added":[1],"pieces":[{}]}'
	for original in [textbuf.Buffer{}, json2.decode[textbuf.Buffer]('{}')!,
		json2.decode[textbuf.Buffer](forged)!] {
		mut b := original
		assert b.len_bytes() == 0
		assert b.piece_count() == 0
		assert b.line_count() == 0
		assert b.text() == ''
		mut errors := []string{}
		b.insert(0, 'a') or { errors << err.msg() }
		b.insert(0, '') or { errors << err.msg() }
		b.delete(0, 0) or { errors << err.msg() }
		b.replace(0, 0, 'a') or { errors << err.msg() }
		b.compact() or { errors << err.msg() }
		b.slice(0, 0) or { errors << err.msg() }
		b.line(0) or { errors << err.msg() }
		b.line_byte_offset(0) or { errors << err.msg() }
		b.byte_to_line_col(0) or { errors << err.msg() }
		b.line_col_to_byte(textbuf.LineCol{}) or { errors << err.msg() }
		assert errors == []string{len: 10, init: 'textbuf: buffer is not initialized'}
		assert b.text() == ''
	}
}

fn random_text(mut r Prng) string {
	atoms := ['a', 'b', ' ', '\t', '\r', '\n', '\n', 'é', '€', '\U0001F600', '\r\n']!
	mut out := ''
	count := r.below(7)
	for _ in 0 .. count {
		out += atoms[r.below(atoms.len)]
	}
	return out
}

fn test_random_edits_match_string_oracle() {
	opts := textbuf.Options{
		max_bytes:  96
		max_pieces: 12
	}
	mut r := Prng{0x5eed}
	mut b := textbuf.new('seed\né', opts)!
	mut want := 'seed\né'
	mut snapshot := b
	mut snapshot_want := want
	mut piece_refusals := 0
	mut byte_refusals := 0
	for step in 0 .. 5000 {
		points := boundaries(want)
		start := points[r.below(points.len)]
		mut end := start
		mut text := ''
		kind := r.below(3)
		if kind > 0 {
			later := points.filter(it >= start)
			span := if later.len < 12 { later.len } else { 12 }
			end = later[r.below(span)]
		}
		if kind != 1 {
			text = random_text(mut r)
		}
		next := want[..start] + text + want[end..]
		if next.len > opts.max_bytes {
			assert failure(b, start, end, text) == 'textbuf: edit exceeds max_bytes'
			byte_refusals++
			// Shrink so the walk does not stall against the byte cap.
			cut := points[r.below(points.len)]
			b.compact()!
			b.delete(0, cut)!
			want = want[cut..]
		} else {
			refusal := failure(b, start, end, text)
			if refusal != '' {
				assert refusal == 'textbuf: edit exceeds max_pieces'
				piece_refusals++
				b.compact()!
			}
			result := match kind {
				0 { b.insert(start, text)! }
				1 { b.delete(start, end)! }
				else { b.replace(start, end, text)! }
			}
			assert result == textbuf.EditSpan{start, end, start + text.len}
			want = next
		}
		assert b.piece_count() <= opts.max_pieces
		check_against(b, want, mut r)!
		assert snapshot.text() == snapshot_want
		if step % 17 == 0 {
			// Fork and keep both sides editing to catch shared-storage writes.
			snapshot = b
			snapshot.compact()!
			if step % 34 == 0 {
				snapshot = b
			}
			if snapshot.len_bytes() + 2 <= opts.max_bytes {
				snapshot.insert(snapshot.len_bytes(), '##') or {
					snapshot.compact()!
					snapshot.insert(snapshot.len_bytes(), '##')!
				}
			}
			snapshot_want = snapshot.text()
		}
		if step % 251 == 0 {
			b.compact()!
			assert b.piece_count() <= 1
			check_against(b, want, mut r)!
		}
	}
	assert piece_refusals > 0
	assert byte_refusals > 0
}
