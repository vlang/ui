module shaping

import math
import os

fn bundled_font_path(name string) string {
	return os.join_path(os.dir(@FILE), '..', 'assets', 'fonts', name)
}

fn sample_font_path() string {
	return bundled_font_path('Roboto-Regular.ttf')
}

fn bytes_to_str(bytes []u8) string {
	return bytes.bytestr()
}

fn sum_advances(glyphs []ShapedGlyph) f64 {
	mut total := 0.0
	for glyph in glyphs {
		total += glyph.x_advance
	}
	return total
}

fn test_harfbuzz_enabled_flag() {
	$if ui_harfbuzz ? {
		assert harfbuzz_enabled() == true
	} $else {
		assert harfbuzz_enabled() == false
	}
}

fn test_empty_text_returns_clean_empty_run() ! {
	expected_backend := if harfbuzz_enabled() { 'harfbuzz' } else { 'fallback' }
	// Empty text must succeed without touching disk or C even with an empty or missing font path.
	ltr := shape_run('', '', 16.0, .ltr)!
	assert ltr.text == ''
	assert ltr.direction == .ltr
	assert ltr.glyphs.len == 0
	assert ltr.total_advance == 0.0
	assert ltr.backend == expected_backend

	rtl := shape_run('', '/nonexistent/path/missing.ttf', 24.0, .rtl)!
	assert rtl.text == ''
	assert rtl.direction == .rtl
	assert rtl.glyphs.len == 0
	assert rtl.total_advance == 0.0
	assert rtl.backend == expected_backend
}

fn test_ascii_ltr() ! {
	run := shape_run('Hello', sample_font_path(), 16.0, .ltr)!
	assert run.text == 'Hello'
	assert run.direction == .ltr
	assert run.glyphs.len == 5
	assert run.glyphs.map(it.cluster) == [0, 1, 2, 3, 4]
	assert run.total_advance > 0.0
	assert math.abs(run.total_advance - sum_advances(run.glyphs)) < 1e-9

	if harfbuzz_enabled() {
		assert run.backend == 'harfbuzz'
		for glyph in run.glyphs {
			assert glyph.glyph_id > 0
			assert glyph.x_advance > 0.0
			assert glyph.y_advance == 0.0
		}
		// Roboto maps ASCII letters to font glyph IDs rather than raw Unicode values.
		assert run.glyphs[0].glyph_id != u32(`H`)
	} else {
		assert run.backend == 'fallback'
		assert run.glyphs.map(it.glyph_id) == [u32(`H`), u32(`e`), u32(`l`), u32(`l`), u32(`o`)]
		for glyph in run.glyphs {
			assert math.abs(glyph.x_advance - 9.6) < 1e-9
			assert glyph.y_advance == 0.0
			assert glyph.x_offset == 0.0
			assert glyph.y_offset == 0.0
		}
		assert math.abs(run.total_advance - 48.0) < 1e-9
	}
}

fn test_rtl_reversal() ! {
	ltr := shape_run('ABC', sample_font_path(), 20.0, .ltr)!
	rtl := shape_run('ABC', sample_font_path(), 20.0, .rtl)!
	assert rtl.text == 'ABC'
	assert rtl.direction == .rtl
	assert rtl.glyphs.len == 3
	assert rtl.glyphs.map(it.cluster) == [2, 1, 0]
	assert rtl.total_advance > 0.0
	assert math.abs(rtl.total_advance - sum_advances(rtl.glyphs)) < 1e-9

	if harfbuzz_enabled() {
		assert rtl.glyphs[0].glyph_id == ltr.glyphs[2].glyph_id
		assert rtl.glyphs[1].glyph_id == ltr.glyphs[1].glyph_id
		assert rtl.glyphs[2].glyph_id == ltr.glyphs[0].glyph_id
	} else {
		assert rtl.glyphs.map(it.glyph_id) == [u32(`C`), u32(`B`), u32(`A`)]
		assert math.abs(rtl.total_advance - 36.0) < 1e-9
	}
}

fn test_multibyte_utf8_cluster_offsets() ! {
	// Byte widths: 'A' (1 @ 0), U+00E9 (2 @ 1), U+4E2D (3 @ 3), U+1F600 (4 @ 6).
	sample := 'A\u00e9\u4e2d\U0001f600'
	assert sample.len == 10

	ltr := shape_run(sample, sample_font_path(), 16.0, .ltr)!
	assert ltr.glyphs.len == 4
	assert ltr.glyphs.map(it.cluster) == [0, 1, 3, 6]

	rtl := shape_run(sample, sample_font_path(), 16.0, .rtl)!
	assert rtl.glyphs.len == 4
	assert rtl.glyphs.map(it.cluster) == [6, 3, 1, 0]

	if !harfbuzz_enabled() {
		assert ltr.glyphs.map(it.glyph_id) == [u32(0x41), u32(0xE9), u32(0x4E2D), u32(0x1F600)]
		assert rtl.glyphs.map(it.glyph_id) == [u32(0x1F600), u32(0x4E2D), u32(0xE9), u32(0x41)]
	}
}

fn test_sliced_text_and_font_path_arguments() ! {
	// Sub-runs and font paths are often slices, which `-ownership` builds treat as owned
	// strings; shape_run must still compile and keep both usable after validating them.
	paragraph := 'Hi \u05e9\u05dc\u05d5\u05dd!'
	padded_font := sample_font_path() + '#'
	font := padded_font[..padded_font.len - 1]
	run := shape_run(paragraph[3..11], font, 16.0, .rtl)!
	assert run.text == '\u05e9\u05dc\u05d5\u05dd'
	assert run.glyphs.len == 4
	assert run.glyphs.map(it.cluster) == [6, 4, 2, 0]
}

fn test_utf8_range_edges_accepted() ! {
	// First and last scalar value of each multibyte UTF-8 length, and both neighbors of the surrogates.
	edges := [
		bytes_to_str([u8(0xC2), 0x80]),
		bytes_to_str([u8(0xDF), 0xBF]),
		bytes_to_str([u8(0xE0), 0xA0, 0x80]),
		bytes_to_str([u8(0xED), 0x9F, 0xBF]),
		bytes_to_str([u8(0xEE), 0x80, 0x80]),
		bytes_to_str([u8(0xEF), 0xBF, 0xBF]),
		bytes_to_str([u8(0xF0), 0x90, 0x80, 0x80]),
		bytes_to_str([u8(0xF4), 0x8F, 0xBF, 0xBF]),
	]
	run := shape_run(edges.join(''), sample_font_path(), 16.0, .ltr)!
	assert run.glyphs.map(it.cluster) == [0, 2, 4, 7, 10, 13, 16, 20]
	if !harfbuzz_enabled() {
		assert run.glyphs.map(it.glyph_id) == [u32(0x80), 0x7FF, 0x800, 0xD7FF, 0xE000, 0xFFFF,
			0x10000, 0x10FFFF]
	}
}

fn test_invalid_utf8_refused() {
	bad_inputs := [
		bytes_to_str([u8(0x80)]), // stray continuation byte
		bytes_to_str([u8(0xFF)]), // invalid lead byte
		bytes_to_str([u8(0xC3)]), // truncated 2-byte sequence
		bytes_to_str([u8(0xE2), 0x82]), // truncated 3-byte sequence
		bytes_to_str([u8(0xF0), 0x9F, 0x98]), // truncated 4-byte sequence
		bytes_to_str([u8(0xC0), 0xAF]), // overlong 2-byte '/'
		bytes_to_str([u8(0xE0), 0x80, 0xAF]), // overlong 3-byte '/'
		bytes_to_str([u8(0xED), 0xA0, 0x80]), // UTF-16 high surrogate U+D800
		bytes_to_str([u8(0xF0), 0x80, 0x80, 0xAF]), // overlong 4-byte '/'
		bytes_to_str([u8(0xF4), 0x90, 0x80, 0x80]), // above U+10FFFF
		bytes_to_str([u8(0xF5), 0x80, 0x80, 0x80]), // lead byte above 0xF4
		'ok' + bytes_to_str([u8(0xC3), 0x28]), // valid prefix followed by bad continuation
		bytes_to_str([u8(0xE2), 0x28, 0xA1]), // bad second byte of 3
		bytes_to_str([u8(0xE2), 0x82, 0x28]), // bad third byte of 3
		bytes_to_str([u8(0xF1), 0x28, 0x8C, 0xBC]), // bad second byte of 4
		bytes_to_str([u8(0xF0), 0x9F, 0x28, 0xBC]), // bad third byte of 4
		bytes_to_str([u8(0xF0), 0x9F, 0x98, 0x28]), // bad fourth byte of 4
	]
	mut rejected := 0
	for bad in bad_inputs {
		if run := shape_run(bad, sample_font_path(), 16.0, .ltr) {
			assert false, 'expected UTF-8 rejection, got ${run.glyphs.len} glyphs'
		} else {
			rejected++
		}
	}
	assert rejected == bad_inputs.len
}

fn test_invalid_size_px_and_direction_refused() {
	bad_sizes := [
		0.0,
		-0.0,
		-1.0,
		-16.5,
		math.nan(),
		math.inf(1),
		math.inf(-1),
		16777217.0, // max_size_px + 1, written out so that raising the bound fails here
	]
	mut rejected_sizes := 0
	for bad_size in bad_sizes {
		if run := shape_run('Hello', sample_font_path(), bad_size, .ltr) {
			assert false, 'expected size_px=${bad_size} rejection, got ${run.glyphs.len} glyphs'
		} else {
			rejected_sizes++
		}
		if run := shape_run('', '', bad_size, .ltr) {
			assert false, 'expected empty-text size_px=${bad_size} rejection, got ${run.glyphs.len} glyphs'
		} else {
			rejected_sizes++
		}
	}
	assert rejected_sizes == bad_sizes.len * 2
	raw_dir := 99
	invalid_dir := unsafe { Direction(raw_dir) }
	mut rejected_dir := false
	if run := shape_run('Hello', sample_font_path(), 16.0, invalid_dir) {
		assert false, 'expected invalid direction rejection, got ${run.glyphs.len} glyphs'
	} else {
		rejected_dir = true
	}
	assert rejected_dir
}

fn test_max_size_px_keeps_exact_positions() ! {
	run := shape_run('H', sample_font_path(), 16777216.0, .ltr)!
	assert run.glyphs.len == 1
	if !harfbuzz_enabled() {
		assert math.abs(run.total_advance - 10066329.6) < 1e-6
		return
	}
	// 16777216 px is 8192 times Roboto's 2048 units per em.
	assert run.total_advance == 1461.0 * 8192.0
	// Each U+0301 sits 351 units above the one before, so the longest stack that
	// max_text_bytes allows ends at 11500856 units, or about 94 billion px.
	stack := shape_run('x' + '\u0301'.repeat(32767), sample_font_path(), 16777216.0, .ltr)!
	assert stack.glyphs.len == 32768
	assert stack.glyphs.last().y_offset == 11500856.0 * 8192.0
}

fn test_max_text_bytes_boundary() ! {
	at_limit := 'a'.repeat(max_text_bytes)
	run := shape_run(at_limit, sample_font_path(), 10.0, .ltr)!
	assert run.glyphs.len == max_text_bytes
	assert run.glyphs[0].cluster == 0
	assert run.glyphs[max_text_bytes - 1].cluster == max_text_bytes - 1
	assert run.total_advance > 0.0

	over_limit := 'a'.repeat(max_text_bytes + 1)
	mut over_rejected := false
	if res := shape_run(over_limit, sample_font_path(), 10.0, .ltr) {
		assert false, 'expected max_text_bytes overflow rejection, got ${res.glyphs.len} glyphs'
	} else {
		over_rejected = true
	}
	assert over_rejected
}

fn test_harfbuzz_preserves_font_stat_error() {
	$if ui_harfbuzz ? {
		// A file used as a directory can fail differently from a missing file.
		path := os.join_path(sample_font_path(), 'child.ttf')
		os.stat(path.clone()) or {
			cause := err.msg()
			code := err.code()
			shape_run('Hi', path, 16.0, .ltr) or {
				assert err.code() == code
				assert err.msg() == 'shaping: cannot inspect font_path: ${cause}'
				return
			}
			assert false, 'expected invalid font path rejection'
			return
		}
		assert false, 'unexpected regular file below a font file'
	}
}

fn test_harfbuzz_font_validation_and_scaling() ! {
	if !harfbuzz_enabled() {
		// In fallback mode, font_path is unused and must not fail on missing paths.
		run := shape_run('Hi', '/nonexistent/font.ttf', 16.0, .ltr)!
		assert run.glyphs.len == 2
		fi := shape_run('fi', '/nonexistent/font.ttf', 16.0, .ltr)!
		assert fi.glyphs.len == 2
		return
	}

	// Missing, empty, NUL-containing, directory, and special-device paths must fail closed.
	mut rejected := 0
	if _ := shape_run('Hi', '', 16.0, .ltr) {
		assert false, 'expected empty font_path rejection'
	} else {
		rejected++
	}
	if _ := shape_run('Hi', sample_font_path() + bytes_to_str([u8(0)]), 16.0, .ltr) {
		assert false, 'expected NUL font_path rejection'
	} else {
		rejected++
	}
	if _ := shape_run('Hi', os.join_path(os.vtmp_dir(), 'ui_shaping_missing_${os.getpid()}.ttf'),
		16.0, .ltr)
	{
		assert false, 'expected missing font_path rejection'
	} else {
		rejected++
	}
	if _ := shape_run('Hi', os.dir(@FILE), 16.0, .ltr) {
		assert false, 'expected directory font_path rejection'
	} else {
		rejected++
	}
	$if !windows {
		if os.exists('/dev/null') {
			if _ := shape_run('Hi', '/dev/null', 16.0, .ltr) {
				assert false, 'expected non-regular device font_path rejection'
			} else {
				rejected++
			}
		}
	}

	// Empty and corrupt regular files must fail closed and release every handle cleanly.
	stamp := os.getpid()
	empty_path := os.join_path(os.vtmp_dir(), 'ui_shaping_empty_${stamp}.ttf')
	corrupt_path := os.join_path(os.vtmp_dir(), 'ui_shaping_corrupt_${stamp}.ttf')
	os.write_file(empty_path, '')!
	defer {
		os.rm(empty_path) or {}
	}
	os.write_file(corrupt_path, 'not a font file')!
	defer {
		os.rm(corrupt_path) or {}
	}
	if _ := shape_run('Hi', empty_path, 16.0, .ltr) {
		assert false, 'expected empty font file rejection'
	} else {
		rejected++
	}
	if _ := shape_run('Hi', corrupt_path, 16.0, .ltr) {
		assert false, 'expected corrupt font file rejection'
	} else {
		rejected++
	}
	assert rejected >= 6

	// OpenType GSUB ligature shaping must collapse 'fi' in Roboto into one glyph at cluster 0.
	fi := shape_run('fi', sample_font_path(), 16.0, .ltr)!
	assert fi.glyphs.len == 1
	assert fi.glyphs[0].cluster == 0
	assert fi.total_advance > 0.0

	// Doubling size_px doubles the total advance, with no rounding at either size.
	small := shape_run('Hello world', sample_font_path(), 16.0, .ltr)!
	large := shape_run('Hello world', sample_font_path(), 32.0, .ltr)!
	assert small.glyphs.len == large.glyphs.len
	assert math.abs(large.total_advance - 2.0 * small.total_advance) < 1e-9
}

fn test_harfbuzz_font_units_offsets_and_kerning() ! {
	if !harfbuzz_enabled() {
		return
	}
	// Roboto has 2048 units per em, so at 2048 px one pixel is one font unit and 'H'
	// (glyph 44) must advance by its 1461 hmtx units; a ratio check cannot show that.
	h := shape_run('H', sample_font_path(), 2048.0, .ltr)!
	assert h.glyphs.len == 1
	assert h.glyphs[0].glyph_id == 44
	assert h.glyphs[0].x_advance == 1461.0
	assert h.total_advance == 1461.0

	// Noto Sans Symbols 2 has 1000 units per em, and U+2715 is 864 of them wide.
	cross := shape_run('\u2715', bundled_font_path('NotoSansSymbols2-Regular.ttf'), 1000.0, .ltr)!
	assert cross.total_advance == 864.0

	// GPOS mark attachment moves U+0301 onto 'x' without advancing, which is the
	// only case here where x_offset and y_offset differ from zero and each other.
	mark := shape_run('x\u0301', sample_font_path(), 2048.0, .ltr)!
	assert mark.glyphs.len == 2
	assert mark.glyphs.map(it.cluster) == [0, 0]
	assert mark.glyphs[1].x_advance == 0.0
	assert mark.glyphs[1].y_advance == 0.0
	assert mark.glyphs[1].x_offset == 58.0
	assert mark.glyphs[1].y_offset == -10.0

	// GPOS kerning pulls 'V' toward 'A', so the pair is narrower than its letters apart.
	pair := shape_run('AV', sample_font_path(), 16.0, .ltr)!
	a := shape_run('A', sample_font_path(), 16.0, .ltr)!
	v := shape_run('V', sample_font_path(), 16.0, .ltr)!
	assert pair.glyphs.len == 2
	assert pair.total_advance < a.total_advance + v.total_advance
}
