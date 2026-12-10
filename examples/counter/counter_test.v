module main

import ui

fn find_counter_element(element ui.Element, id string) ?ui.Element {
	if element.id == id {
		return element
	}
	for child in element.children {
		if found := find_counter_element(child, id) {
			return found
		}
	}
	return none
}

fn test_counter_increments() {
	mut app := CounterApp{}
	app.increment()
	app.increment()
	assert app.count == 2
}

fn test_counter_vml_builds_valid_ui() {
	app := CounterApp{
		count: 7
	}
	root := ui.element_from_vml_model(counter_vml_source, app, ui.rect(0, 0, counter_width, counter_height)) or { panic(err) }
	assert (find_counter_element(root, 'count') or { panic('missing count') }).text == '7'
	button := find_counter_element(root, 'increment') or { panic('missing Count button') }
	assert button.text == 'Count'
	assert button.action_id.len > 0
	assert button.native_style
}
