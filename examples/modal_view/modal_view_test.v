module main

import ui

fn test_modal_view_demo_opens_confirms_and_dismisses() {
	mut app := ui.new_vml_app(modal_view_vml_source, ModalViewDemo{}) or { panic(err) }
	initial := app.build(ui.rect(0, 0, modal_view_width, modal_view_height)) or { panic(err) }
	assert initial.children[3].hidden
	app.handle(initial.children[2].action_id) or { panic(err) }
	assert app.state().confirming

	opened := app.build(ui.rect(0, 0, modal_view_width, modal_view_height)) or { panic(err) }
	modal := opened.children[3]
	assert !modal.hidden
	assert modal.children[2].children[0].text == 'Confirm action'
	app.handle(modal.children[2].children[3].action_id) or { panic(err) }
	assert !app.state().confirming
	assert app.state().status == 'Action confirmed.'

	app.handle(modal.children[2].children[2].action_id) or { panic(err) }
	assert app.state().status == 'Action cancelled.'
}
