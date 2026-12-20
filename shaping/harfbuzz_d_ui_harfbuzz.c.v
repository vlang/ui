module shaping

import os

#pkgconfig harfbuzz
#include <hb.h>
#include <hb-ot.h>

// HB_DIRECTION_LTR and HB_DIRECTION_RTL from hb-common.h.
const hb_direction_ltr = u32(4)
const hb_direction_rtl = u32(5)

@[typedef]
struct C.hb_glyph_info_t {
	codepoint u32
	cluster   u32
}

@[typedef]
struct C.hb_glyph_position_t {
	x_advance i32
	y_advance i32
	x_offset  i32
	y_offset  i32
}

fn C.hb_blob_create_from_file(file_name &char) voidptr
fn C.hb_blob_get_length(blob voidptr) u32
fn C.hb_blob_destroy(blob voidptr)

fn C.hb_face_count(blob voidptr) u32
fn C.hb_face_create(blob voidptr, index u32) voidptr
fn C.hb_face_get_empty() voidptr
fn C.hb_face_get_glyph_count(face voidptr) u32
fn C.hb_face_get_upem(face voidptr) u32
fn C.hb_face_destroy(face voidptr)

fn C.hb_font_create(face voidptr) voidptr
fn C.hb_font_get_empty() voidptr
fn C.hb_font_set_scale(font voidptr, x_scale int, y_scale int)
fn C.hb_font_destroy(font voidptr)
fn C.hb_ot_font_set_funcs(font voidptr)

fn C.hb_buffer_create() voidptr
fn C.hb_buffer_allocation_successful(buffer voidptr) int
fn C.hb_buffer_add_utf8(buffer voidptr, text &char, text_length int, item_offset u32, item_length int)
fn C.hb_buffer_set_direction(buffer voidptr, direction u32)
fn C.hb_buffer_guess_segment_properties(buffer voidptr)
fn C.hb_buffer_get_glyph_infos(buffer voidptr, length &u32) voidptr
fn C.hb_buffer_get_glyph_positions(buffer voidptr, length &u32) voidptr
fn C.hb_buffer_destroy(buffer voidptr)

fn C.hb_shape(font voidptr, buffer voidptr, features voidptr, num_features u32)

fn backend_harfbuzz_enabled() bool {
	return true
}

fn backend_name() string {
	return 'harfbuzz'
}

fn shape_run_backend(text string, font_path string, size_px f64, dir Direction) !ShapedRun {
	if font_path == '' {
		return error('shaping: font_path is required when HarfBuzz is enabled')
	}
	// C file APIs stop at NUL, so reject embedded NUL bytes before stat and open.
	if font_path.contains_u8(0) {
		return error('shaping: font_path must not contain NUL bytes')
	}
	// os.stat takes ownership of an owned string under `-ownership`, and the path is still
	// needed for hb_blob_create_from_file below, so give it a cheap copy of the short path.
	st := os.stat(font_path.clone()) or {
		return error_with_code('shaping: cannot inspect font_path: ${err.msg()}', err.code())
	}
	// Reject special files before handing the path to HarfBuzz, which opens it separately.
	if st.get_filetype() != .regular {
		return error('shaping: font_path must refer to a regular file')
	}
	if st.size == 0 {
		return error('shaping: font file is empty')
	}

	blob := C.hb_blob_create_from_file(&char(font_path.str))
	if blob == unsafe { nil } {
		return error('shaping: failed to load font blob')
	}
	defer {
		C.hb_blob_destroy(blob)
	}
	if C.hb_blob_get_length(blob) == 0 || C.hb_face_count(blob) == 0 {
		return error('shaping: font file contains no valid OpenType face')
	}

	face := C.hb_face_create(blob, 0)
	if face == unsafe { nil } {
		return error('shaping: failed to create font face')
	}
	defer {
		C.hb_face_destroy(face)
	}
	if face == C.hb_face_get_empty() || C.hb_face_get_glyph_count(face) == 0 {
		return error('shaping: font face has no glyphs')
	}

	font := C.hb_font_create(face)
	if font == unsafe { nil } {
		return error('shaping: failed to create font')
	}
	defer {
		C.hb_font_destroy(font)
	}
	if font == C.hb_font_get_empty() {
		return error('shaping: font is empty')
	}
	// HarfBuzz positions are 32-bit integers, which a scale tied to size_px can overflow
	// at large sizes. Shape in the font's own units and scale to pixels in f64 instead.
	upem := C.hb_face_get_upem(face)
	if upem == 0 {
		return error('shaping: font face has zero units per em')
	}
	C.hb_font_set_scale(font, int(upem), int(upem))
	px_per_unit := size_px / f64(upem)
	C.hb_ot_font_set_funcs(font)

	buffer := C.hb_buffer_create()
	if buffer == unsafe { nil } {
		return error('shaping: failed to create shaping buffer')
	}
	defer {
		C.hb_buffer_destroy(buffer)
	}
	if C.hb_buffer_allocation_successful(buffer) == 0 {
		return error('shaping: buffer allocation failed')
	}
	C.hb_buffer_add_utf8(buffer, &char(text.str), text.len, 0, text.len)
	// Set direction before guessing so HarfBuzz keeps caller direction while inferring script.
	hb_dir := if dir == .rtl { hb_direction_rtl } else { hb_direction_ltr }
	C.hb_buffer_set_direction(buffer, hb_dir)
	C.hb_buffer_guess_segment_properties(buffer)
	C.hb_shape(font, buffer, unsafe { nil }, 0)
	if C.hb_buffer_allocation_successful(buffer) == 0 {
		return error('shaping: buffer allocation failed during shaping')
	}

	mut info_count := u32(0)
	mut pos_count := u32(0)
	infos := &C.hb_glyph_info_t(C.hb_buffer_get_glyph_infos(buffer, &info_count))
	positions := &C.hb_glyph_position_t(C.hb_buffer_get_glyph_positions(buffer, &pos_count))
	if info_count != pos_count {
		return error('shaping: glyph info and position counts diverged')
	}
	count := int(info_count)
	if count > 0 && (infos == unsafe { nil } || positions == unsafe { nil }) {
		return error('shaping: HarfBuzz returned null glyph arrays')
	}
	mut glyphs := []ShapedGlyph{cap: count}
	mut total_advance := 0.0
	for i in 0 .. count {
		// HarfBuzz guarantees infos and positions each contain `count` elements until buffer destruction.
		unsafe {
			x_adv := f64(positions[i].x_advance) * px_per_unit
			glyphs << ShapedGlyph{
				glyph_id:  infos[i].codepoint
				cluster:   int(infos[i].cluster)
				x_advance: x_adv
				y_advance: f64(positions[i].y_advance) * px_per_unit
				x_offset:  f64(positions[i].x_offset) * px_per_unit
				y_offset:  f64(positions[i].y_offset) * px_per_unit
			}
			total_advance += x_adv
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
