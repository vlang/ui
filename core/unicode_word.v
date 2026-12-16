module ui

// WordBreak is the Unicode 18.0.0 Word_Break property (UAX #29 section 4.1, rev 49).
pub enum WordBreak {
	other
	cr
	lf
	newline
	extend
	zwj
	regional_indicator
	format
	katakana
	hebrew_letter
	aletter
	single_quote
	double_quote
	midnumlet
	midletter
	midnum
	numeric
	extendnumlet
	wsegspace
}

fn word_entry(cp int) u64 {
	mut lo, mut hi := 0, unicode_word_ranges.len
	for lo < hi {
		mid := (lo + hi) / 2
		e := unicode_word_ranges[mid]
		r_lo := int((e >> 7) & 0x1fffff)
		if cp < r_lo {
			hi = mid
		} else if cp > r_lo + int(e >> 28) {
			lo = mid + 1
		} else {
			return e
		}
	}
	return 0
}

// word_break returns the Unicode 18.0.0 Word_Break property for cp.
pub fn word_break(cp rune) WordBreak {
	return unsafe { WordBreak(int(word_entry(int(cp)) & 0x1f)) }
}

// word_decode_utf8 decodes one UTF-8 scalar at s[pos], returning (cp, next_pos).
// Invalid UTF-8 bytes yield U+FFFD and advance by exactly 1 byte so returned
// byte offsets remain strictly monotonic within 0..s.len.
fn word_decode_utf8(s string, pos int) (int, int) {
	b0 := s[pos]
	if b0 < 0x80 {
		return int(b0), pos + 1
	}
	n := if b0 >= 0xc2 && b0 <= 0xdf {
		2
	} else if b0 >= 0xe0 && b0 <= 0xef {
		3
	} else if b0 >= 0xf0 && b0 <= 0xf4 {
		4
	} else {
		0
	}
	if n == 0 || pos + n > s.len {
		return 0xfffd, pos + 1
	}
	b1 := s[pos + 1]
	lo := if b0 == 0xe0 {
		u8(0xa0)
	} else if b0 == 0xf0 {
		u8(0x90)
	} else {
		u8(0x80)
	}
	hi := if b0 == 0xed {
		u8(0x9f)
	} else if b0 == 0xf4 {
		u8(0x8f)
	} else {
		u8(0xbf)
	}
	if b1 < lo || b1 > hi {
		return 0xfffd, pos + 1
	}
	if n == 2 {
		return (int(b0 & 0x1f) << 6) | int(b1 & 0x3f), pos + 2
	}
	b2 := s[pos + 2]
	if b2 < 0x80 || b2 > 0xbf {
		return 0xfffd, pos + 1
	}
	if n == 3 {
		return (int(b0 & 0x0f) << 12) | (int(b1 & 0x3f) << 6) | int(b2 & 0x3f), pos + 3
	}
	b3 := s[pos + 3]
	if b3 < 0x80 || b3 > 0xbf {
		return 0xfffd, pos + 1
	}
	return (int(b0 & 0x07) << 18) | (int(b1 & 0x3f) << 12) | (int(b2 & 0x3f) << 6) | int(b3 & 0x3f), pos + 4
}

// word_boundaries returns the UTF-8 byte offsets of every Unicode 18.0.0 UAX #29
// default word boundary in s, from 0 to s.len (empty slice for empty text).
pub fn word_boundaries(s string) []int {
	if s == '' {
		return []int{}
	}
	mut props := []WordBreak{cap: s.len}
	mut pict := []bool{cap: s.len}
	mut offsets := []int{cap: s.len + 1}
	for pos := 0; pos < s.len; {
		offsets << pos
		cp, next := word_decode_utf8(s, pos)
		e := word_entry(cp)
		props << unsafe { WordBreak(int(e & 0x1f)) }
		pict << ((e >> 5) & 1) != 0
		pos = next
	}
	offsets << s.len
	mut out := [0]
	mut ri_odd := props[0] == .regional_indicator
	for i in 1 .. props.len {
		if word_break_between(props, pict, i, ri_odd) {
			out << offsets[i]
		}
		if props[i] == .regional_indicator {
			ri_odd = !ri_odd
		} else if !word_ignorable(props[i]) {
			ri_odd = false
		}
	}
	out << s.len
	return out
}

// word_line_bounds returns the [start, end) byte span of the LF-terminated line
// containing pos (including its trailing '\n' when present). Because WB3a/WB3b
// always break after LF and only WB3 joins CR+LF inside the line, segmenting
// s[start..end] yields the exact global boundaries for that line.
fn word_line_bounds(s string, pos int) (int, int) {
	mut a := pos
	for a > 0 && s[a - 1] != `\n` {
		a--
	}
	mut b := pos
	for b < s.len && s[b] != `\n` {
		b++
	}
	if b < s.len {
		b++
	}
	return a, b
}

// word_range_at returns the byte range (start, end) of the UAX #29 segment
// containing byte_pos. Out-of-range positions clamp to empty ranges at 0 or s.len.
pub fn word_range_at(s string, byte_pos int) (int, int) {
	if s == '' || byte_pos < 0 {
		return 0, 0
	}
	if byte_pos >= s.len {
		return s.len, s.len
	}
	a, b := word_line_bounds(s, byte_pos)
	breaks := word_boundaries(s[a..b])
	rel := byte_pos - a
	mut lo, mut hi := 0, breaks.len - 2
	for lo <= hi {
		mid := lo + (hi - lo) / 2
		if rel < breaks[mid] {
			hi = mid - 1
		} else if rel >= breaks[mid + 1] {
			lo = mid + 1
		} else {
			return a + breaks[mid], a + breaks[mid + 1]
		}
	}
	return b, b
}

// word_next_boundary returns the first UAX #29 word boundary strictly after byte_pos,
// or s.len when byte_pos is at or past the end.
pub fn word_next_boundary(s string, byte_pos int) int {
	if s == '' || byte_pos >= s.len {
		return s.len
	}
	if byte_pos < 0 {
		return 0
	}
	a, b := word_line_bounds(s, byte_pos)
	rel := byte_pos - a
	for off in word_boundaries(s[a..b]) {
		if off > rel {
			return a + off
		}
	}
	return b
}

// word_prev_boundary returns the last UAX #29 word boundary strictly before byte_pos,
// or 0 when byte_pos is at or before the start.
pub fn word_prev_boundary(s string, byte_pos int) int {
	if s == '' || byte_pos <= 0 {
		return 0
	}
	if byte_pos > s.len {
		return s.len
	}
	a, b := word_line_bounds(s, byte_pos - 1)
	rel := byte_pos - a
	breaks := word_boundaries(s[a..b])
	for i := breaks.len - 1; i >= 0; i-- {
		if breaks[i] < rel {
			return a + breaks[i]
		}
	}
	return a
}

// WordReader reports whether byte positions in a text fall inside a word
// segment (one holding a Unicode letter, number, or connector punctuation,
// i.e. General_Category L*, N*, or Pc; whitespace, symbols, and other
// punctuation return false). Because word boundaries never cross LF (WB3a,
// WB3b), it caches segmentation one LF-terminated line at a time.
pub struct WordReader {
	text string
mut:
	line_start int = -1
	line_end   int
	bounds     []int
	words      []bool
}

// new_word_reader returns a line-cached WordReader for text.
pub fn new_word_reader(text string) WordReader {
	return WordReader{
		text: text
	}
}

// in_word reports whether the byte at pos lies inside a word segment.
pub fn (mut r WordReader) in_word(pos int) bool {
	if pos < 0 || pos >= r.text.len {
		return false
	}
	if r.line_start < 0 || pos < r.line_start || pos >= r.line_end {
		a, b := word_line_bounds(r.text, pos)
		r.line_start, r.line_end = a, b
		line := r.text[a..b]
		r.bounds = word_boundaries(line)
		r.words = []bool{len: r.bounds.len - 1, init: word_like(line[r.bounds[index]..r.bounds[index + 1]])}
	}
	offset := pos - r.line_start
	mut lo, mut hi := 0, r.words.len - 1
	for lo <= hi {
		mid := lo + (hi - lo) / 2
		if offset < r.bounds[mid] {
			hi = mid - 1
		} else if offset >= r.bounds[mid + 1] {
			lo = mid + 1
		} else {
			return r.words[mid]
		}
	}
	return false
}

fn word_like(segment string) bool {
	for pos := 0; pos < segment.len; {
		cp, next := word_decode_utf8(segment, pos)
		if (word_entry(cp) & 0x40) != 0 {
			return true
		}
		pos = next
	}
	return false
}

fn word_ignorable(p WordBreak) bool {
	return p in [.extend, .format, .zwj]
}

fn word_ahletter(p WordBreak) bool {
	return p in [.aletter, .hebrew_letter]
}

fn word_midnumletq(p WordBreak) bool {
	return p in [.midnumlet, .single_quote]
}

fn word_left(props []WordBreak, i int) int {
	mut j := i - 1
	for j >= 0 && word_ignorable(props[j]) {
		j--
	}
	if j < 0 || props[j] in [.cr, .lf, .newline] {
		return i - 1
	}
	return j
}

fn word_right(props []WordBreak, i int) int {
	mut j := i + 1
	for j < props.len && word_ignorable(props[j]) {
		j++
	}
	return if j < props.len { j } else { -1 }
}

fn word_at(props []WordBreak, i int) WordBreak {
	return if i >= 0 && i < props.len { props[i] } else { WordBreak.other }
}

fn word_break_between(props []WordBreak, pict []bool, i int, ri_odd bool) bool {
	before := props[i - 1]
	b := props[i]
	if before == .cr && b == .lf {
		return false // WB3
	}
	if before in [.newline, .cr, .lf] || b in [.newline, .cr, .lf] {
		return true // WB3a, WB3b
	}
	if before == .zwj && pict[i] {
		return false // WB3c
	}
	if before == .wsegspace && b == .wsegspace {
		return false // WB3d
	}
	if word_ignorable(b) {
		return false // WB4
	}
	l := word_left(props, i)
	a := word_at(props, l)
	aa := word_at(props, if l > 0 { word_left(props, l) } else { -1 })
	c := word_at(props, word_right(props, i))
	if word_ahletter(a) && word_ahletter(b) {
		return false // WB5
	}
	if word_ahletter(a) && (b == .midletter || word_midnumletq(b)) && word_ahletter(c) {
		return false // WB6
	}
	if word_ahletter(aa) && (a == .midletter || word_midnumletq(a)) && word_ahletter(b) {
		return false // WB7
	}
	if a == .hebrew_letter && b == .single_quote {
		return false // WB7a
	}
	if a == .hebrew_letter && b == .double_quote && c == .hebrew_letter {
		return false // WB7b
	}
	if aa == .hebrew_letter && a == .double_quote && b == .hebrew_letter {
		return false // WB7c
	}
	if (a == .numeric && b == .numeric) || (word_ahletter(a) && b == .numeric)
		|| (a == .numeric && word_ahletter(b)) {
		return false // WB8, WB9, WB10
	}
	if aa == .numeric && (a == .midnum || word_midnumletq(a)) && b == .numeric {
		return false // WB11
	}
	if a == .numeric && (b == .midnum || word_midnumletq(b)) && c == .numeric {
		return false // WB12
	}
	if a == .katakana && b == .katakana {
		return false // WB13
	}
	if (word_ahletter(a) || a in [.numeric, .katakana, .extendnumlet]) && b == .extendnumlet {
		return false // WB13a
	}
	if a == .extendnumlet && (word_ahletter(b) || b in [.numeric, .katakana]) {
		return false // WB13b
	}
	if a == .regional_indicator && b == .regional_indicator {
		// WB15, WB16: break only after an even count of preceding regional indicators.
		return !ri_odd
	}
	return true // WB999
}
