module shaping

// fallback_advance_ratio estimates horizontal glyph advance when no font metrics are loaded.
const fallback_advance_ratio = 0.6

fn backend_harfbuzz_enabled() bool {
	return false
}

fn backend_name() string {
	return 'fallback'
}

// shape_run_backend provides a deterministic pure-V one-glyph-per-codepoint
// fallback when `-d ui_harfbuzz` is not enabled.
fn shape_run_backend(text string, font_path string, size_px f64, dir Direction) !ShapedRun {
	_ = font_path
	advance := size_px * fallback_advance_ratio
	mut glyphs := []ShapedGlyph{cap: text.len}
	mut total_advance := 0.0
	mut idx := 0
	for idx < text.len {
		cp, width := decode_utf8_at(&text, idx)!
		glyphs << ShapedGlyph{
			glyph_id:  cp
			cluster:   idx
			x_advance: advance
		}
		total_advance += advance
		idx += width
	}
	// Match HarfBuzz visual ordering for RTL runs while keeping each glyph's UTF-8 byte cluster.
	if dir == .rtl {
		mut lo := 0
		mut hi := glyphs.len - 1
		for lo < hi {
			tmp := glyphs[lo]
			glyphs[lo] = glyphs[hi]
			glyphs[hi] = tmp
			lo++
			hi--
		}
	}
	return ShapedRun{
		text:          text
		direction:     dir
		glyphs:        glyphs
		total_advance: total_advance
		backend:       backend_name()
	}
}
