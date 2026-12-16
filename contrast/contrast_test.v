module main

import contrast
import math

fn approx(a f64, b f64, eps f64) bool {
	return math.abs(a - b) <= eps
}

fn test_hex_parsing_formatting_and_source_over_compositing() {
	c3 := contrast.parse_hex('#f80')!
	assert c3 == contrast.Rgba{ r: 255, g: 136, b: 0, a: 255 }
	assert c3.hex_rgb() == '#ff8800'
	assert c3.hex_rgba() == '#ff8800ff'

	c4 := contrast.parse_hex('0F8C')!
	assert c4 == contrast.Rgba{ r: 0, g: 255, b: 136, a: 204 }
	assert c4.hex_rgba() == '#00ff88cc'

	c6 := contrast.parse_hex('#112233')!
	assert c6 == contrast.Rgba{ r: 17, g: 34, b: 51, a: 255 }
	c8 := contrast.parse_hex('aAbBcC80')!
	assert c8 == contrast.Rgba{ r: 170, g: 187, b: 204, a: 128 }

	// Reject malformed lengths, whitespace, and non-hex characters without echoing raw input.
	for bad in ['', '#', '#12', '#12345', '#1234567', '#123456789', '#ggg', '#12345z', ' #fff',
		'#fff\n'] {
		if _ := contrast.parse_hex(bad) {
			assert false
		} else {
			assert !err.msg().contains('\n') && !err.msg().contains('\r')
			if bad != '' {
				assert !err.msg().contains(bad)
			}
		}
	}

	// Keep hidden RGB when the backdrop is transparent so compositing preserves the source color.
	white := contrast.Rgba{ r: 255, g: 255, b: 255, a: 255 }
	black := contrast.Rgba{ r: 0, g: 0, b: 0, a: 255 }
	clear := contrast.Rgba{ r: 10, g: 20, b: 30, a: 0 }
	semi := contrast.Rgba{ r: 0, g: 0, b: 0, a: 128 }
	assert contrast.composite_over(black, white) == black
	assert contrast.composite_over(clear, white) == white
	assert contrast.composite_over(semi, clear) == semi
	assert contrast.composite_over(clear, clear) == clear
	mid := contrast.composite_over(semi, white)
	assert mid == contrast.Rgba{ r: 127, g: 127, b: 127, a: 255 }
	// Semi-transparent over semi-transparent keeps non-255 composite alpha and rounds half-bytes up.
	semi_bg := contrast.Rgba{ r: 255, g: 0, b: 0, a: 128 }
	semi_fg := contrast.Rgba{ r: 0, g: 0, b: 255, a: 128 }
	blended := contrast.composite_over(semi_fg, semi_bg)
	assert blended == contrast.Rgba{ r: 85, g: 0, b: 170, a: 192 }
	// Use a source-over result of exactly 1.5 to distinguish half-up rounding from truncation.
	assert contrast.composite_over(contrast.Rgba{ r: 1, a: 30 }, contrast.Rgba{ r: 10, a: 2 }).hex_rgba() == '#02000020'
}

fn test_wcag_luminance_contrast_ratio_alpha_and_levels() {
	black := contrast.Rgba{ r: 0, g: 0, b: 0, a: 255 }
	white := contrast.Rgba{ r: 255, g: 255, b: 255, a: 255 }
	assert approx(contrast.relative_luminance(black), 0.0, 1e-12)
	assert approx(contrast.relative_luminance(white), 1.0, 1e-12)
	// Check channels 10 and 11 to catch a shift of the sRGB breakpoint across either byte.
	assert approx(contrast.relative_luminance(contrast.Rgba{ r: 10, g: 10, b: 10 }), (10.0 / 255.0) / 12.92,
		1e-12)
	assert approx(contrast.relative_luminance(contrast.Rgba{ r: 11, g: 11, b: 11 }), 0.0033465357638991586,
		1e-12)
	assert approx(contrast.relative_luminance(contrast.Rgba{ r: 255, g: 0, b: 0 }), 0.2126, 1e-12)
	assert approx(contrast.relative_luminance(contrast.Rgba{ r: 0, g: 255, b: 0 }), 0.7152, 1e-12)
	assert approx(contrast.relative_luminance(contrast.Rgba{ r: 0, g: 0, b: 255 }), 0.0722, 1e-12)

	assert approx(contrast.contrast_ratio(black, white)!, 21.0, 1e-12)
	assert approx(contrast.contrast_ratio(white, black)!, 21.0, 1e-12)
	assert approx(contrast.contrast_ratio(white, white)!, 1.0, 1e-12)

	// Check a translucent foreground whose effective contrast drops below AA for normal text.
	semi_black := contrast.Rgba{ r: 0, g: 0, b: 0, a: 128 }
	r_semi := contrast.contrast_ratio(semi_black, white)!
	assert r_semi > 3.9 && r_semi < 4.1
	assert contrast.meets(semi_black, white, .aa_large)!
	assert contrast.meets(semi_black, white, .aa_ui)!
	assert !contrast.meets(semi_black, white, .aa_normal)!
	assert !contrast.meets(semi_black, white, .aaa_large)!
	assert !contrast.meets(semi_black, white, .aaa_normal)!

	assert contrast.min_ratio(.aa_ui) == 3.0
	assert contrast.min_ratio(.aa_large) == 3.0
	assert contrast.min_ratio(.aa_normal) == 4.5
	assert contrast.min_ratio(.aaa_large) == 4.5
	assert contrast.min_ratio(.aaa_normal) == 7.0

	// Adjacent grays around 4.5:1 expose premature contrast rounding.
	aa_pass := contrast.parse_hex('#767676')!
	aa_fail := contrast.parse_hex('#777777')!
	assert contrast.meets(aa_pass, white, .aa_normal)!
	assert contrast.meets(aa_pass, white, .aaa_large)!
	assert !contrast.meets(aa_pass, white, .aaa_normal)!
	assert !contrast.meets(aa_fail, white, .aa_normal)!

	// A translucent backdrop needs another layer to determine the visible contrast.
	if _ := contrast.contrast_ratio(black, contrast.Rgba{ r: 255, g: 255, b: 255, a: 254 }) {
		assert false
	}
	if _ := contrast.meets(black, contrast.Rgba{ r: 255, g: 255, b: 255, a: 128 }, .aa_normal) {
		assert false
	}
}

fn test_pick_foreground_adjust_for_contrast_and_bounds() {
	white := contrast.Rgba{ r: 255, g: 255, b: 255, a: 255 }
	black := contrast.Rgba{ r: 0, g: 0, b: 0, a: 255 }
	dark := contrast.parse_hex('#111827')!
	light_gray := contrast.parse_hex('#cccccc')!

	assert contrast.pick_foreground(white, [light_gray, dark, black])! == black
	assert contrast.pick_foreground(dark, [black, light_gray, white])! == white
	// Distinct transparent candidates make tie breaking observable despite equal contrast.
	c_a := contrast.Rgba{ r: 255, g: 0, b: 0, a: 0 }
	c_b := contrast.Rgba{ r: 0, g: 255, b: 0, a: 0 }
	assert contrast.pick_foreground(black, [c_a, c_b])! == c_a
	// Faint black loses to solid ink on white because alpha reduces its effective contrast.
	faint_black := contrast.Rgba{ r: 0, g: 0, b: 0, a: 64 }
	ink := contrast.parse_hex('#333333')!
	assert contrast.pick_foreground(white, [faint_black, ink])! == ink

	// Reject lists outside the supported range before reading the candidates.
	if _ := contrast.pick_foreground(white, []contrast.Rgba{}) {
		assert false
	}
	if _ := contrast.pick_foreground(contrast.Rgba{ r: 255, g: 255, b: 255, a: 200 }, [black]) {
		assert false
	}
	mut too_many := []contrast.Rgba{len: contrast.max_candidates + 1, init: black}
	if _ := contrast.pick_foreground(white, too_many) {
		assert false
	}

	// An already compliant color needs zero shift.
	already := contrast.parse_hex('#1e3a8a')!
	assert contrast.adjust_for_contrast(already, white, 4.5)! == already

	// Check the specific quantized colors to catch repairs that shift farther than required.
	amber := contrast.parse_hex('#f59e0b')!
	fixed_amber := contrast.adjust_for_contrast(amber, white, 4.5)!
	assert fixed_amber.hex_rgb() == '#a56a07' && contrast.contrast_ratio(fixed_amber, white)! >= 4.5
	assert contrast.adjust_for_contrast(contrast.parse_hex('#777')!, white, 4.5)!.hex_rgb() == '#767676'

	// Dark slate requires a lighter foreground to pass AAA for normal text.
	slate := contrast.parse_hex('#0f172a')!
	muted := contrast.parse_hex('#475569')!
	fixed_muted := contrast.adjust_for_contrast(muted, slate, 7.0)!
	assert fixed_muted.hex_rgb() == '#9ba3ad' && contrast.contrast_ratio(fixed_muted, slate)! >= 7.0

	// Both endpoints reach 3.0 on mid-gray, so the nearer passing color depends on the foreground.
	mid_gray := contrast.parse_hex('#808080')!
	near_white := contrast.parse_hex('#d0d0d0')!
	dim_dark := contrast.parse_hex('#505050')!
	assert contrast.contrast_ratio(near_white, mid_gray)! < 3.0
	assert contrast.contrast_ratio(dim_dark, mid_gray)! < 3.0
	adj_light := contrast.adjust_for_contrast(near_white, mid_gray, 3.0)!
	adj_dark := contrast.adjust_for_contrast(dim_dark, mid_gray, 3.0)!
	assert adj_light.hex_rgb() == '#e1e1e1' && contrast.contrast_ratio(adj_light, mid_gray)! >= 3.0
	assert adj_dark.hex_rgb() == '#373737' && contrast.contrast_ratio(adj_dark, mid_gray)! >= 3.0

	// Neither endpoint reaches 7.0 on mid-gray, so even the best fallback would fail.
	if _ := contrast.adjust_for_contrast(black, mid_gray, 7.0) {
		assert false
	}
	if _ := contrast.adjust_for_contrast(black, white, 0.99) {
		assert false
	}
	if _ := contrast.adjust_for_contrast(black, white, 21.01) {
		assert false
	}
	if _ := contrast.adjust_for_contrast(black, white, math.nan()) {
		assert false
	}
	if _ := contrast.adjust_for_contrast(black, white, math.inf(1)) {
		assert false
	}
	if _ := contrast.adjust_for_contrast(black, contrast.Rgba{ r: 255, g: 255, b: 255, a: 100 }, 4.5) {
		assert false
	}
}
