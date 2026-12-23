import ui
import ui.tokens

// These tests check that ui itself accepts what to_vss writes.

fn vars(doc string) map[string]string {
	set := tokens.parse_json(doc) or { panic(err) }
	vss := set.to_vss() or { panic(err) }
	sheet := ui.parse_stylesheet(vss) or { panic(err) }
	return sheet.variables.clone()
}

fn test_rem_dimensions_are_usable_lengths() {
	v := vars(r'{"r": {"$type": "dimension", "$value": {"value": 0.5, "unit": "rem"}},
		"p": {"$type": "dimension", "$value": {"value": 8, "unit": "px"}}}')
	assert ui.style_length_px(v['--r'], ui.StyleLengthCtx{})? == 8.0
	assert ui.style_length_px(v['--p'], ui.StyleLengthCtx{})? == 8.0
}

fn test_every_color_space_is_a_usable_color() {
	for space in ['srgb', 'srgb-linear', 'display-p3', 'a98-rgb', 'prophoto-rgb', 'rec2020', 'xyz-d65',
		'xyz-d50', 'hsl', 'hwb', 'lab', 'lch', 'oklab', 'oklch', 'future'] {
		value := '{"colorSpace":"${space}","components":[0.5,1e-7,"none"],"alpha":0.5,"hex":"#ff0080"}'
		v := vars('{"c": {"\$type": "color", "\$value": ${value}}}')
		color := ui.component_theme_token(v['--c'])!
		assert color.opacity > 0.49 && color.opacity < 0.51, space
	}
	for value in [
		r'{"colorSpace":"srgb","components":[1,0,0.5]}',
		r'{"colorSpace":"hsl","components":[330,100,50]}',
		r'{"colorSpace":"future","components":[1,2,3],"hex":"#ff0080"}',
	] {
		v := vars('{"c": {"\$type": "color", "\$value": ${value}}}')
		assert ui.component_theme_token(v['--c'])!.color == 0xff0080, value
	}
}

fn test_font_family_selects_the_first_font() {
	v := vars(r'{"f": {"$type": "fontFamily", "$value": ["Helvetica Neue", "sans-serif"]}}')
	// ui's font-family takes one name and trims its outer quotes.
	assert v['--f'].trim('"\'') == 'Helvetica Neue'
}
