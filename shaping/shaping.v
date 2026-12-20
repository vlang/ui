// Module shaping converts UTF-8 text runs into positioned glyph sequences.
// Build with `-d ui_harfbuzz` to enable HarfBuzz OpenType shaping; default
// builds have zero C dependencies and use a deterministic codepoint fallback.
module shaping

import math

// max_text_bytes bounds the work of one shaping call and keeps byte lengths and
// cluster offsets far inside the 32-bit integers of the HarfBuzz API.
pub const max_text_bytes = 65536

// max_size_px is far above any real text size and keeps every position and their sum finite.
const max_size_px = 16777216.0

// Direction selects the horizontal visual order for a shaped run.
pub enum Direction {
	ltr
	rtl
}

// ShapedGlyph is one positioned glyph in visual order.
pub struct ShapedGlyph {
pub:
	glyph_id  u32
	cluster   int
	x_advance f64
	y_advance f64
	x_offset  f64
	y_offset  f64
}

// ShapedRun holds the positioned glyphs and total advance of one shaped text run.
pub struct ShapedRun {
pub:
	text          string
	direction     Direction
	glyphs        []ShapedGlyph
	total_advance f64
	backend       string
}

// harfbuzz_enabled reports whether HarfBuzz shaping was compiled in via `-d ui_harfbuzz`.
pub fn harfbuzz_enabled() bool {
	return backend_harfbuzz_enabled()
}

// shape_run validates inputs and shapes `text` at `size_px` in direction `dir`.
// Empty `text` returns a clean empty run without touching disk or C APIs.
// When HarfBuzz is enabled, `font_path` must name a readable regular font file.
pub fn shape_run(text string, font_path string, size_px f64, dir Direction) !ShapedRun {
	if dir != .ltr && dir != .rtl {
		return error('shaping: invalid direction')
	}
	if math.is_nan(size_px) || math.is_inf(size_px, 0) || size_px <= 0.0 || size_px > max_size_px {
		return error('shaping: size_px must be finite, positive and at most 16777216')
	}
	if text.len > max_text_bytes {
		return error('shaping: text length exceeds max_text_bytes')
	}
	if text == '' {
		return ShapedRun{
			text:          ''
			direction:     dir
			glyphs:        []ShapedGlyph{}
			total_advance: 0.0
			backend:       backend_name()
		}
	}
	if !is_valid_utf8(&text) {
		return error('shaping: text is not valid UTF-8')
	}
	return shape_run_backend(text, font_path, size_px, dir)
}

// is_valid_utf8 validates that every byte sequence in `text` is strict RFC 3629 UTF-8.
// It borrows `text` because `-ownership` builds would otherwise move an owned caller
// string (such as a slice of a paragraph) into it and reject the later backend call.
fn is_valid_utf8(text &string) bool {
	mut idx := 0
	for idx < text.len {
		_, width := decode_utf8_at(text, idx) or { return false }
		idx += width
	}
	return true
}

// decode_utf8_at decodes one strict RFC 3629 UTF-8 scalar value at byte offset `idx`.
// It borrows the text for the same reason as is_valid_utf8, so per-scalar calls in a
// loop never move or copy the run.
fn decode_utf8_at(text_ref &string, idx int) !(u32, int) {
	text := *text_ref
	if idx < 0 || idx >= text.len {
		return error('shaping: UTF-8 index out of bounds')
	}
	b0 := text[idx]
	if b0 < 0x80 {
		return u32(b0), 1
	}
	if b0 >= 0xC2 && b0 <= 0xDF {
		if idx + 1 >= text.len {
			return error('shaping: truncated UTF-8 sequence')
		}
		b1 := text[idx + 1]
		if (b1 & 0xC0) != 0x80 {
			return error('shaping: invalid UTF-8 continuation byte')
		}
		return (u32(b0 & 0x1F) << 6) | u32(b1 & 0x3F), 2
	}
	if b0 >= 0xE0 && b0 <= 0xEF {
		if idx + 2 >= text.len {
			return error('shaping: truncated UTF-8 sequence')
		}
		b1 := text[idx + 1]
		b2 := text[idx + 2]
		if (b1 & 0xC0) != 0x80 || (b2 & 0xC0) != 0x80 {
			return error('shaping: invalid UTF-8 continuation byte')
		}
		// Reject overlong 3-byte encodings (< U+0800) and UTF-16 surrogates (U+D800..U+DFFF).
		if (b0 == 0xE0 && b1 < 0xA0) || (b0 == 0xED && b1 >= 0xA0) {
			return error('shaping: invalid UTF-8 scalar value')
		}
		return (u32(b0 & 0x0F) << 12) | (u32(b1 & 0x3F) << 6) | u32(b2 & 0x3F), 3
	}
	if b0 >= 0xF0 && b0 <= 0xF4 {
		if idx + 3 >= text.len {
			return error('shaping: truncated UTF-8 sequence')
		}
		b1 := text[idx + 1]
		b2 := text[idx + 2]
		b3 := text[idx + 3]
		if (b1 & 0xC0) != 0x80 || (b2 & 0xC0) != 0x80 || (b3 & 0xC0) != 0x80 {
			return error('shaping: invalid UTF-8 continuation byte')
		}
		// Reject overlong 4-byte encodings (< U+10000) and codepoints above U+10FFFF.
		if (b0 == 0xF0 && b1 < 0x90) || (b0 == 0xF4 && b1 >= 0x90) {
			return error('shaping: invalid UTF-8 scalar value')
		}
		cp := (u32(b0 & 0x07) << 18) | (u32(b1 & 0x3F) << 12) | (u32(b2 & 0x3F) << 6) | u32(b3 & 0x3F)
		return cp, 4
	}
	return error('shaping: invalid UTF-8 lead byte')
}
