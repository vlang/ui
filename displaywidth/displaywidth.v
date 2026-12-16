module displaywidth

// unicode_version is the Unicode UCD release used for width and grapheme tables.
pub const unicode_version = '18.0.0'

// GCB values are ordered so zero-width classes (CR through ZWJ) form one contiguous range.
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

const incb_extend = u8(1)
const incb_consonant = u8(2)
const incb_linker = u8(3)

fn grapheme_flags(cp u32) u8 {
	if (cp >= 0x20 && cp <= 0x7e) || cp > 0x10ffff {
		return 0
	}
	// Hangul syllables alternate LV every 28 code points with 27 LVTs, avoiding 798 table entries.
	if cp >= 0xac00 && cp <= 0xd7a3 {
		return if (cp - 0xac00) % 28 == 0 { gcb_lv } else { gcb_lvt }
	}
	mut lo := 0
	mut hi := grapheme_ranges.len
	for lo < hi {
		mid := lo + (hi - lo) / 2
		entry := grapheme_ranges[mid]
		rlo := u32(entry >> 28)
		rhi := u32((entry >> 7) & 0x1fffff)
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

fn in_wide_ranges(cp u32) bool {
	if cp < 0x1100 || cp > 0x3fffd {
		return false
	}
	mut lo := 0
	mut hi := wide_ranges.len
	for lo < hi {
		mid := lo + (hi - lo) / 2
		entry := wide_ranges[mid]
		rlo := u32(entry >> 21)
		rhi := u32(entry & 0x1fffff)
		if cp < rlo {
			hi = mid
		} else if cp > rhi {
			lo = mid + 1
		} else {
			return true
		}
	}
	return false
}

fn is_zero_width_gcb(gcb u8) bool {
	return gcb >= gcb_cr && gcb <= gcb_zwj
}

// is_zero_width reports whether cp occupies zero terminal columns on its own:
// C0 controls, DEL, C1 controls, GCB=Control format controls, nonspacing and
// enclosing marks, other Extend code points (variation selectors too) and ZWJ.
pub fn is_zero_width(cp rune) bool {
	c := u32(cp)
	if c >= 0x20 && c <= 0x7e {
		return false
	}
	if c < 0x20 || (c >= 0x7f && c <= 0x9f) {
		return true
	}
	return is_zero_width_gcb(grapheme_flags(c) & 0x0f)
}

// is_wide reports whether cp occupies two terminal columns on its own under
// Unicode 18.0.0 East Asian Width (Wide or Fullwidth). Zero-width code points
// return false so is_wide and is_zero_width remain mutually exclusive.
pub fn is_wide(cp rune) bool {
	c := u32(cp)
	if c < 0x1100 || c > 0x3fffd {
		return false
	}
	if is_zero_width_gcb(grapheme_flags(c) & 0x0f) {
		return false
	}
	return in_wide_ranges(c)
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

// consume_flags advances the UAX #29 rev 49 state machine and reports whether a
// cluster boundary occurs immediately before the current code point.
fn (mut s GraphemeScanner) consume_flags(flags u8) bool {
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

// decode_utf8 decodes one scalar at offset without allocating; malformed or
// truncated sequences consume one byte as U+FFFD so scanning always terminates.
fn decode_utf8(s string, offset int) (rune, int) {
	b0 := s[offset]
	if b0 < 0x80 {
		return rune(b0), 1
	}
	if b0 < 0xc2 {
		return rune(0xfffd), 1
	}
	if b0 < 0xe0 {
		if offset + 1 >= s.len || s[offset + 1] & 0xc0 != 0x80 {
			return rune(0xfffd), 1
		}
		return ((rune(b0) & 0x1f) << 6) | (rune(s[offset + 1]) & 0x3f), 2
	}
	if b0 < 0xf0 {
		if offset + 2 >= s.len || s[offset + 1] & 0xc0 != 0x80 || s[offset + 2] & 0xc0 != 0x80 {
			return rune(0xfffd), 1
		}
		b1 := s[offset + 1]
		if (b0 == 0xe0 && b1 < 0xa0) || (b0 == 0xed && b1 >= 0xa0) {
			return rune(0xfffd), 1
		}
		return ((rune(b0) & 0x0f) << 12) | ((rune(b1) & 0x3f) << 6) | (rune(s[offset + 2]) & 0x3f), 3
	}
	if b0 < 0xf5 {
		if offset + 3 >= s.len || s[offset + 1] & 0xc0 != 0x80 || s[offset + 2] & 0xc0 != 0x80
			|| s[offset + 3] & 0xc0 != 0x80 {
			return rune(0xfffd), 1
		}
		b1 := s[offset + 1]
		if (b0 == 0xf0 && b1 < 0x90) || (b0 == 0xf4 && b1 >= 0x90) {
			return rune(0xfffd), 1
		}
		cp := ((rune(b0) & 0x07) << 18) | ((rune(b1) & 0x3f) << 12) | ((rune(s[offset + 2]) & 0x3f) << 6) | (rune(s[offset + 3]) & 0x3f)
		return cp, 4
	}
	return rune(0xfffd), 1
}

struct ClusterMeasure {
mut:
	has_base bool
	has_wide bool
	emoji_vs bool
	ri_count int
}

fn (mut m ClusterMeasure) add(cp u32, gcb u8) {
	if cp == 0xfe0f {
		m.emoji_vs = true
		return
	}
	if cp == 0xfe0e {
		m.emoji_vs = false
		return
	}
	if is_zero_width_gcb(gcb) {
		return
	}
	m.has_base = true
	if gcb == gcb_regional_indicator {
		m.ri_count++
	} else if !m.has_wide && in_wide_ranges(cp) {
		m.has_wide = true
	}
}

fn (m ClusterMeasure) width() int {
	if !m.has_base {
		return 0
	}
	if m.has_wide || m.emoji_vs || m.ri_count >= 2 {
		return 2
	}
	return 1
}

// cluster_width returns the terminal column width (0, 1, or 2) of a single
// extended grapheme cluster. Pass multi-cluster strings to text_width.
pub fn cluster_width(cluster string) int {
	if cluster == '' {
		return 0
	}
	if cluster.len == 1 && cluster[0] < 0x80 {
		return if cluster[0] >= 0x20 && cluster[0] <= 0x7e { 1 } else { 0 }
	}
	mut m := ClusterMeasure{}
	mut offset := 0
	for offset < cluster.len {
		ch, step := decode_utf8(cluster, offset)
		c := u32(ch)
		m.add(c, grapheme_flags(c) & 0x0f)
		offset += step
	}
	return m.width()
}

// ascii_text_width avoids the UAX #29 scanner when every byte is 7-bit ASCII;
// CR+LF is the only ASCII pair that merges, and both bytes have width 0.
fn ascii_text_width(s string) ?int {
	mut cols := 0
	for i in 0 .. s.len {
		b := s[i]
		if b >= 0x80 {
			return none
		}
		if b >= 0x20 && b <= 0x7e {
			cols++
		}
	}
	return cols
}

// measure_prefix scans extended grapheme clusters in one pass, returning total
// columns and the byte end of the longest prefix fitting within max_cols.
fn measure_prefix(s string, max_cols int) (int, int) {
	mut used := 0
	mut scanner := GraphemeScanner{}
	mut m := ClusterMeasure{}
	mut cluster_start := 0
	mut offset := 0
	for offset < s.len {
		ch, step := decode_utf8(s, offset)
		c := u32(ch)
		flags := grapheme_flags(c)
		if scanner.consume_flags(flags) {
			w := m.width()
			if w > max_cols - used {
				return used, cluster_start
			}
			used += w
			cluster_start = offset
			m = ClusterMeasure{}
		}
		m.add(c, flags & 0x0f)
		offset += step
	}
	w := m.width()
	if w > max_cols - used {
		return used, cluster_start
	}
	return used + w, s.len
}

// text_width returns the total terminal column width of s, segmented into
// Unicode 18.0.0 UAX #29 rev 49 extended grapheme clusters.
pub fn text_width(s string) int {
	if s == '' {
		return 0
	}
	if cols := ascii_text_width(s) {
		return cols
	}
	// Every UTF-8 byte contributes at most 1 column (wide chars need >= 3 bytes),
	// so passing s.len never clips and avoids duplicating the cluster loop.
	cols, _ := measure_prefix(s, s.len)
	return cols
}

// clip_to_width returns the longest prefix of s whose display width does not
// exceed max_cols without splitting any UTF-8 code point, grapheme cluster, or
// wide character. Returns '' when max_cols <= 0.
pub fn clip_to_width(s string, max_cols int) string {
	if max_cols <= 0 || s == '' {
		return ''
	}
	_, end := measure_prefix(s, max_cols)
	return if end == s.len { s } else { s[..end] }
}
