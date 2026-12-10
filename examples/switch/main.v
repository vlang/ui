module main

import ui

const switch_width = 320
const switch_height = 160
const switch_vml_source = $embed_file('switch.vml').to_string()

pub struct SwitchDemo {
pub mut:
	enabled bool = true
}

fn main() {
	ui.run_vml[SwitchDemo](
		source: switch_vml_source
		model:  SwitchDemo{}
		title:  'Switch'
		width:  switch_width
		height: switch_height
	) or { panic(err) }
}
