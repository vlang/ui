module main

import ui

const modal_view_width = 460
const modal_view_height = 340
const modal_view_vml_source = $embed_file('modal_view.vml').to_string()

pub struct ModalViewDemo {
pub mut:
	confirming bool
	status     string = 'No pending action.'
}

pub fn (mut app ModalViewDemo) open_confirmation() {
	app.confirming = true
	app.status = 'Waiting for confirmation.'
}

pub fn (mut app ModalViewDemo) close_confirmation() {
	app.confirming = false
	app.status = 'Action cancelled.'
}

pub fn (mut app ModalViewDemo) confirm() {
	app.confirming = false
	app.status = 'Action confirmed.'
}

fn main() {
	ui.run_vml[ModalViewDemo](
		source: modal_view_vml_source
		model:  ModalViewDemo{}
		title:  'Modal View'
		width:  modal_view_width
		height: modal_view_height
	) or { panic(err) }
}
