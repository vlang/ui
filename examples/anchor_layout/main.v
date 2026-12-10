module main

import ui

const anchor_width = 380
const anchor_height = 320
const anchor_vml_source = $embed_file('anchor_layout.vml').to_string()

pub struct AnchorLayoutDemo {}

fn main() {
	ui.run_vml[AnchorLayoutDemo](
		source: anchor_vml_source
		model:  AnchorLayoutDemo{}
		title:  'Anchor Layout'
		width:  anchor_width
		height: anchor_height
	) or { panic(err) }
}
