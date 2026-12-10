module main

import ui

const page_width = 420
const page_height = 280
const page_vml_source = $embed_file('page_layout.vml').to_string()

pub struct PageLayoutDemo {
pub mut:
	page int
}

pub fn (mut app PageLayoutDemo) previous() {
	app.page = ui.page_layout_previous(app.page, 3)
}

pub fn (mut app PageLayoutDemo) next() {
	app.page = ui.page_layout_next(app.page, 3)
}

fn main() {
	ui.run_vml[PageLayoutDemo](
		source: page_vml_source
		model:  PageLayoutDemo{}
		title:  'Page Layout'
		width:  page_width
		height: page_height
	) or { panic(err) }
}
