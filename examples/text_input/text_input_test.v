module main

import ui

fn find_text_input_element(element ui.Element, id string) ?ui.Element {
	if element.id == id {
		return element
	}
	for child in element.children {
		if found := find_text_input_element(child, id) {
			return found
		}
	}
	return none
}

fn test_text_input_demo_builds_single_and_multiline_editors() {
	root := ui.element_from_vml_model(text_input_vml_source, TextInputDemo{}, ui.rect(0, 0,
		text_input_width, text_input_height)) or { panic(err) }
	title := find_text_input_element(root, 'title') or { panic('missing title input') }
	notes := find_text_input_element(root, 'notes') or { panic('missing notes input') }
	assert title.kind == .text_field
	assert title.submit_id.len > 0
	assert notes.kind == .text_area
	assert notes.emit_change
}
