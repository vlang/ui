module main

import ui

fn find_toggle_element(element ui.Element, id string) ?ui.Element {
	if element.id == id {
		return element
	}
	for child in element.children {
		if found := find_toggle_element(child, id) {
			return found
		}
	}
	return none
}

fn test_toggle_button_demo_reflects_pressed_state() {
	mut app := ToggleButtonDemo{}
	released := ui.element_from_vml_model(toggle_vml_source, app, ui.rect(0, 0, toggle_width, toggle_height)) or { panic(err) }
	button := find_toggle_element(released, 'bold') or { panic('missing toggle button') }
	assert button.kind == .toggle_button
	assert button.checked
	assert (find_toggle_element(released, 'state') or { panic('missing state') }).text == 'Bold'

	app.bold = false
	app.italic = true
	pressed := ui.element_from_vml_model(toggle_vml_source, app, ui.rect(0, 0, toggle_width, toggle_height)) or { panic(err) }
	assert !(find_toggle_element(pressed, 'bold') or { panic('missing toggle button') }).checked
	assert (find_toggle_element(pressed, 'italic') or { panic('missing toggle button') }).checked
	assert (find_toggle_element(pressed, 'state') or { panic('missing state') }).text == 'Italic'
}
