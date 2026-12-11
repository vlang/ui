// Module contrast provides WCAG 2.1/2.2 contrast measurement and repair independent of the UI backend.
module contrast

import math

pub const max_candidates = 256

const hex_digits = '0123456789abcdef'

// Rgba represents an 8-bit per channel sRGB color with alpha (default opaque 255).
pub struct Rgba {
pub:
	r u8
	g u8
	b u8
	a u8 = 255
}

// Level identifies standard W3C WCAG 2.1/2.2 contrast ratio thresholds.
pub enum Level {
	aa_ui
	aa_large
	aa_normal
	aaa_large
	aaa_normal
}

// min_ratio returns the minimum WCAG 2.1/2.2 contrast ratio required for level.
pub fn min_ratio(level Level) f64 {
	return match level {
		.aa_ui, .aa_large { 3.0 }
		.aa_normal, .aaa_large { 4.5 }
		.aaa_normal { 7.0 }
	}
}

// parse_hex parses #rgb, #rgba, #rrggbb, or #rrggbbaa (with optional leading '#').
pub fn parse_hex(raw string) !Rgba {
	s := if raw.starts_with('#') { raw[1..] } else { raw }
	if s.len == 3 || s.len == 4 {
		r := hex_nibble(s[0])!
		g := hex_nibble(s[1])!
		b := hex_nibble(s[2])!
		a := if s.len == 4 { hex_nibble(s[3])! } else { u8(15) }
		return Rgba{ r: r * 17, g: g * 17, b: b * 17, a: a * 17 }
	}
	if s.len == 6 || s.len == 8 {
		r := hex_byte(s[0], s[1])!
		g := hex_byte(s[2], s[3])!
		b := hex_byte(s[4], s[5])!
		a := if s.len == 8 { hex_byte(s[6], s[7])! } else { u8(255) }
		return Rgba{ r: r, g: g, b: b, a: a }
	}
	return error('contrast: hex color must have 3, 4, 6, or 8 ASCII hex digits')
}

// hex_rgb formats the RGB channels of c as lowercase '#rrggbb'.
pub fn (c Rgba) hex_rgb() string {
	mut out := []u8{len: 7}
	out[0] = `#`
	write_hex_pair(mut out, 1, c.r)
	write_hex_pair(mut out, 3, c.g)
	write_hex_pair(mut out, 5, c.b)
	return out.bytestr()
}

// hex_rgba formats all four channels of c as lowercase '#rrggbbaa'.
pub fn (c Rgba) hex_rgba() string {
	mut out := []u8{len: 9}
	out[0] = `#`
	write_hex_pair(mut out, 1, c.r)
	write_hex_pair(mut out, 3, c.g)
	write_hex_pair(mut out, 5, c.b)
	write_hex_pair(mut out, 7, c.a)
	return out.bytestr()
}

// composite_over blends fg over bg using exact integer Porter-Duff source-over compositing
// in sRGB with single half-up rounding to 8-bit channels.
pub fn composite_over(fg Rgba, bg Rgba) Rgba {
	if fg.a == 255 || bg.a == 0 {
		return fg
	}
	if fg.a == 0 {
		return bg
	}
	// Keep both weights at the same scale to round each output channel only once.
	w_fg := u64(fg.a) * 255
	w_bg := u64(bg.a) * u64(255 - fg.a)
	denom := w_fg + w_bg
	return Rgba{
		r: div_round_u8(u64(fg.r) * w_fg + u64(bg.r) * w_bg, denom)
		g: div_round_u8(u64(fg.g) * w_fg + u64(bg.g) * w_bg, denom)
		b: div_round_u8(u64(fg.b) * w_fg + u64(bg.b) * w_bg, denom)
		a: u8((denom + 127) / 255)
	}
}

// relative_luminance returns the W3C WCAG 2.1/2.2 relative luminance (0.0..1.0) of c's RGB channels.
pub fn relative_luminance(c Rgba) f64 {
	return 0.2126 * srgb_linear(c.r) + 0.7152 * srgb_linear(c.g) + 0.0722 * srgb_linear(c.b)
}

// contrast_ratio returns the W3C WCAG 2.1/2.2 contrast ratio (1.0..21.0) of fg composited over
// an opaque backdrop bg (bg.a must be 255).
pub fn contrast_ratio(fg Rgba, bg Rgba) !f64 {
	if bg.a != 255 {
		return error('contrast: background must be opaque (a == 255)')
	}
	eff := composite_over(fg, bg)
	return opaque_contrast(eff, bg)
}

// meets reports whether fg over opaque bg satisfies the minimum ratio for level.
pub fn meets(fg Rgba, bg Rgba, level Level) !bool {
	return contrast_ratio(fg, bg)! >= min_ratio(level)
}

// pick_foreground returns the candidate in candidates (1..max_candidates) with the highest WCAG
// contrast ratio over opaque bg, breaking ties in favor of the earlier candidate.
pub fn pick_foreground(bg Rgba, candidates []Rgba) !Rgba {
	if bg.a != 255 {
		return error('contrast: background must be opaque (a == 255)')
	}
	if candidates.len == 0 || candidates.len > max_candidates {
		return error('contrast: candidates must contain 1..${max_candidates} entries')
	}
	mut best := candidates[0]
	mut best_ratio := opaque_contrast(composite_over(best, bg), bg)
	for i := 1; i < candidates.len; i++ {
		r := opaque_contrast(composite_over(candidates[i], bg), bg)
		if r > best_ratio {
			best = candidates[i]
			best_ratio = r
		}
	}
	return best
}

// adjust_for_contrast binary-searches the smallest blend fraction t in [0, 1] of fg (composited
// over opaque bg) toward black or white whose quantized sRGB result reaches at least min_target
// (1.0..21.0). When both endpoints reach min_target, it picks the smaller blend fraction t.
// An unreachable target returns an error so callers cannot mistake a fallback for a passing color.
pub fn adjust_for_contrast(fg Rgba, bg Rgba, min_target f64) !Rgba {
	if bg.a != 255 {
		return error('contrast: background must be opaque (a == 255)')
	}
	if math.is_nan(min_target) || math.is_inf(min_target, 0) || min_target < 1.0
		|| min_target > 21.0 {
		return error('contrast: min_target must be finite within 1.0..21.0')
	}
	base := composite_over(fg, bg)
	if opaque_contrast(base, bg) >= min_target {
		return base
	}
	black := Rgba{ r: 0, g: 0, b: 0, a: 255 }
	white := Rgba{ r: 255, g: 255, b: 255, a: 255 }
	r_black := opaque_contrast(black, bg)
	r_white := opaque_contrast(white, bg)
	ok_black := r_black >= min_target
	ok_white := r_white >= min_target
	if !ok_black && !ok_white {
		return error('contrast: target contrast ratio is unreachable on this background')
	}
	if ok_black && !ok_white {
		c, _ := search_blend(base, black, bg, min_target)
		return c
	}
	if ok_white && !ok_black {
		c, _ := search_blend(base, white, bg, min_target)
		return c
	}
	cb, tb := search_blend(base, black, bg, min_target)
	cw, tw := search_blend(base, white, bg, min_target)
	if tb < tw {
		return cb
	}
	if tw < tb {
		return cw
	}
	return if r_black >= r_white { cb } else { cw }
}

fn search_blend(base Rgba, endpoint Rgba, bg Rgba, target f64) (Rgba, f64) {
	mut lo := 0.0
	mut hi := 1.0
	mut best := endpoint
	// Keep the passing quantized color so rounding cannot bring the result below the target.
	for _ in 0 .. 24 {
		mid := (lo + hi) * 0.5
		cand := lerp_opaque(base, endpoint, mid)
		if opaque_contrast(cand, bg) >= target {
			best = cand
			hi = mid
		} else {
			lo = mid
		}
	}
	return best, hi
}

fn lerp_opaque(a Rgba, b Rgba, t f64) Rgba {
	return Rgba{
		r: clamp_u8(f64(a.r) + (f64(b.r) - f64(a.r)) * t)
		g: clamp_u8(f64(a.g) + (f64(b.g) - f64(a.g)) * t)
		b: clamp_u8(f64(a.b) + (f64(b.b) - f64(a.b)) * t)
		a: 255
	}
}

fn opaque_contrast(a Rgba, b Rgba) f64 {
	la := relative_luminance(a)
	lb := relative_luminance(b)
	hi := if la >= lb { la } else { lb }
	lo := if la >= lb { lb } else { la }
	return (hi + 0.05) / (lo + 0.05)
}

fn srgb_linear(ch u8) f64 {
	c := f64(ch) / 255.0
	return if c <= 0.04045 { c / 12.92 } else { math.pow((c + 0.055) / 1.055, 2.4) }
}

fn div_round_u8(num u64, denom u64) u8 {
	return u8((num * 2 + denom) / (denom * 2))
}

fn clamp_u8(v f64) u8 {
	n := int(math.round(v))
	if n <= 0 { return u8(0) }
	if n >= 255 { return u8(255) }
	return u8(n)
}

fn hex_nibble(ch u8) !u8 {
	return match ch {
		`0`...`9` { ch - `0` }
		`a`...`f` { ch - `a` + 10 }
		`A`...`F` { ch - `A` + 10 }
		else { error('contrast: invalid ASCII hex digit') }
	}
}

fn hex_byte(hi u8, lo u8) !u8 {
	return u8(hex_nibble(hi)! * 16 + hex_nibble(lo)!)
}

fn write_hex_pair(mut out []u8, at int, value u8) {
	out[at] = hex_digits[value >> 4]
	out[at + 1] = hex_digits[value & 0x0f]
}
