module main

import ui

const box_layout_width = 520
const box_layout_height = 360
const box_layout_vml_source = $embed_file('box_layout.vml').to_string()

pub struct BoxLayoutDemo {}

fn main() {
	ui.run_vml[BoxLayoutDemo](
		source: box_layout_vml_source
		model:  BoxLayoutDemo{}
		title:  'Box Layout'
		width:  box_layout_width
		height: box_layout_height
	) or { panic(err) }
}
