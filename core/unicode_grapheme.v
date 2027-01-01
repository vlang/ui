module ui

// Extended grapheme cluster segmentation following Unicode 18.0.0 UAX #29
// revision 49 (rules GB1 through GB999). Property ranges are packed in
// core/unicode_grapheme_data.v.

// 0 = Other (default when no range matches)
const gcb_cr = u8(1)
const gcb_lf = u8(2)
const gcb_control = u8(3)
const gcb_extend = u8(4)
const gcb_zwj = u8(5)
const gcb_regional_indicator = u8(6)
const gcb_prepend = u8(7)
const gcb_spacingmark = u8(8)
const gcb_l = u8(9)
const gcb_v = u8(10)
const gcb_t = u8(11)
const gcb_lv = u8(12)
const gcb_lvt = u8(13)

// 0 = None (default when no InCB property applies)
const incb_extend = u8(1)
const incb_consonant = u8(2)
const incb_linker = u8(3)

fn grapheme_flags(cp int) u8 {
	if cp >= 0x20 && cp <= 0x7e {
		return 0
	}
	mut lo := 0
	mut hi := unicode_grapheme_ranges.len
	for lo < hi {
		mid := (lo + hi) / 2
		entry := unicode_grapheme_ranges[mid]
		rlo := int(entry >> 28)
		rhi := int((entry >> 7) & 0x1fffff)
		if cp < rlo {
			hi = mid
		} else if cp > rhi {
			lo = mid + 1
		} else {
			return u8(entry & 0x7f)
		}
	}
	return 0
}

struct GraphemeScanner {
mut:
	started        bool
	previous       u8
	regional_count int
	emoji_base     bool
	emoji_join     bool
	after_linker   bool
}

// consume advances the UAX #29 state machine by ch and reports whether a
// grapheme cluster boundary occurs immediately before ch.
fn (mut s GraphemeScanner) consume(ch rune) bool {
	flags := grapheme_flags(int(ch))
	current := flags & 0x0f
	incb := (flags >> 4) & 0x03
	pictographic := (flags & 0x40) != 0
	mut split := s.started
	if s.previous == gcb_cr && current == gcb_lf {
		split = false
	} else if s.previous in [gcb_control, gcb_cr, gcb_lf]
		|| current in [gcb_control, gcb_cr, gcb_lf] {
		split = s.started
	} else if s.previous == gcb_l && current in [gcb_l, gcb_v, gcb_lv, gcb_lvt] {
		split = false
	} else if s.previous in [gcb_lv, gcb_v] && current in [gcb_v, gcb_t] {
		split = false
	} else if s.previous in [gcb_lvt, gcb_t] && current == gcb_t {
		split = false
	} else if current in [gcb_extend, gcb_zwj, gcb_spacingmark] || s.previous == gcb_prepend {
		split = false
	} else if incb == incb_consonant && s.after_linker {
		split = false
	} else if pictographic && s.emoji_join {
		split = false
	} else if s.previous == gcb_regional_indicator && current == gcb_regional_indicator
		&& s.regional_count % 2 == 1 {
		split = false
	}
	s.emoji_join = current == gcb_zwj && s.emoji_base
	if pictographic {
		s.emoji_base = true
	} else if current != gcb_extend {
		s.emoji_base = false
	}
	// GB9c (UAX #29 rev 49, Unicode 18.0.0): InCB=Linker InCB=Extend* x InCB=Consonant.
	if incb == incb_linker {
		s.after_linker = true
	} else if incb != incb_extend {
		s.after_linker = false
	}
	s.regional_count = if current == gcb_regional_indicator { s.regional_count + 1 } else { 0 }
	s.previous = current
	s.started = true
	return split
}

// decode_grapheme_utf8 decodes one UTF-8 scalar at offset without allocating;
// invalid or truncated sequences consume one byte as U+FFFD so scanning always
// advances.
fn decode_grapheme_utf8(text string, offset int) (rune, int) {
	b0 := text[offset]
	if b0 < 0x80 {
		return rune(b0), 1
	}
	if b0 < 0xc2 {
		return rune(0xfffd), 1
	}
	if b0 < 0xe0 {
		if offset + 1 >= text.len || text[offset + 1] & 0xc0 != 0x80 {
			return rune(0xfffd), 1
		}
		return ((rune(b0) & 0x1f) << 6) | (rune(text[offset + 1]) & 0x3f), 2
	}
	if b0 < 0xf0 {
		if offset + 2 >= text.len || text[offset + 1] & 0xc0 != 0x80
			|| text[offset + 2] & 0xc0 != 0x80 {
			return rune(0xfffd), 1
		}
		b1 := text[offset + 1]
		if (b0 == 0xe0 && b1 < 0xa0) || (b0 == 0xed && b1 >= 0xa0) {
			return rune(0xfffd), 1
		}
		return ((rune(b0) & 0x0f) << 12) | ((rune(b1) & 0x3f) << 6) | (rune(text[offset + 2]) & 0x3f), 3
	}
	if b0 < 0xf5 {
		if offset + 3 >= text.len || text[offset + 1] & 0xc0 != 0x80
			|| text[offset + 2] & 0xc0 != 0x80 || text[offset + 3] & 0xc0 != 0x80 {
			return rune(0xfffd), 1
		}
		b1 := text[offset + 1]
		if (b0 == 0xf0 && b1 < 0x90) || (b0 == 0xf4 && b1 >= 0x90) {
			return rune(0xfffd), 1
		}
		cp := ((rune(b0) & 0x07) << 18) | ((rune(b1) & 0x3f) << 12) | ((rune(text[offset + 2]) & 0x3f) << 6) | (rune(text[offset + 3]) & 0x3f)
		return cp, 4
	}
	return rune(0xfffd), 1
}

// grapheme_boundaries returns the UTF-8 byte offsets of every extended grapheme
// cluster boundary in text, starting at 0 and ending at text.len when non-empty.
pub fn grapheme_boundaries(text string) []int {
	mut boundaries := [0]
	mut offset := 0
	mut scanner := GraphemeScanner{}
	for offset < text.len {
		ch, width := decode_grapheme_utf8(text, offset)
		if scanner.consume(ch) {
			boundaries << offset
		}
		offset += width
	}
	if text != '' {
		boundaries << text.len
	}
	return boundaries
}

// grapheme_safe_origin finds an index <= pos whose UAX #29 scanner state is
// independent of any preceding runes, avoiding a full prefix rescan for
// ordinary text while remaining exact for regional-indicator or ZWJ runs.
fn grapheme_safe_origin(runes []rune, pos int) int {
	mut origin := clamp_int(pos - 1, 0, runes.len)
	for origin > 0 {
		if grapheme_flags(int(runes[origin])) == 0 && grapheme_flags(int(runes[origin - 1])) == 0 {
			break
		}
		origin--
	}
	return origin
}

// prev_grapheme_rune returns the rune offset of the extended grapheme boundary
// immediately before caret, or 0 at the start of text.
pub fn prev_grapheme_rune(text string, caret int) int {
	return prev_grapheme_rune_in(text.runes(), caret)
}

fn prev_grapheme_rune_in(runes []rune, caret int) int {
	pos := clamp_int(caret, 0, runes.len)
	if pos == 0 {
		return 0
	}
	origin := grapheme_safe_origin(runes, pos)
	mut scanner := GraphemeScanner{}
	mut prev := origin
	for i := origin; i < pos; i++ {
		if scanner.consume(runes[i]) {
			prev = i
		}
	}
	return prev
}

// next_grapheme_rune returns the rune offset of the extended grapheme boundary
// immediately after caret, or rune_len(text) at the end of text.
pub fn next_grapheme_rune(text string, caret int) int {
	return next_grapheme_rune_in(text.runes(), caret)
}

fn next_grapheme_rune_in(runes []rune, caret int) int {
	return step_grapheme_rune_in(runes, caret, 1)
}

// step_grapheme_rune_in moves pos by delta extended grapheme clusters and stops
// at either end. A move of several clusters scans the text once rather than once
// per cluster, so its cost stays linear in the text length, and a move that
// cannot go further returns without scanning.
fn step_grapheme_rune_in(runes []rune, pos int, delta int) int {
	start := clamp_int(pos, 0, runes.len)
	if delta == 0 || (delta < 0 && start == 0) || (delta > 0 && start == runes.len) {
		return start
	}
	if delta == -1 {
		return prev_grapheme_rune_in(runes, start)
	}
	mut scanner := GraphemeScanner{}
	if delta < 0 {
		mut before := [0]
		for i in 0 .. start {
			if scanner.consume(runes[i]) {
				before << i
			}
		}
		return if delta <= -before.len { 0 } else { before[before.len + delta] }
	}
	mut remaining := delta
	for i := grapheme_safe_origin(runes, start); i < runes.len; i++ {
		if scanner.consume(runes[i]) && i > start {
			remaining--
			if remaining == 0 {
				return i
			}
		}
	}
	return runes.len
}

// snap_grapheme_rune_in returns pos unchanged when it already lies on a
// grapheme cluster boundary, or steps outward to the enclosing cluster's end
// (when forward) or start (otherwise).
fn snap_grapheme_rune_in(runes []rune, pos int, forward bool) int {
	clamped := clamp_int(pos, 0, runes.len)
	if clamped == 0 || clamped == runes.len {
		return clamped
	}
	prev := prev_grapheme_rune_in(runes, clamped)
	end := next_grapheme_rune_in(runes, prev)
	if end == clamped {
		return clamped
	}
	return if forward { end } else { prev }
}
