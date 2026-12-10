module main

import ui

fn find_logview_element(element ui.Element, id string) ?ui.Element {
	if element.id == id {
		return element
	}
	for child in element.children {
		if found := find_logview_element(child, id) {
			return found
		}
	}
	return none
}

fn test_logview_appends_batches_and_clears() {
	mut app := LogviewDemo{}
	app.start_scan()
	assert app.log.contains('task 1 complete')
	assert app.log.contains('task 8 complete')
	assert app.next_task == 9
	assert app.status == '8 tasks complete'
	app.start_scan()
	assert app.log.contains('task 16 complete')
	app.clear()
	assert app.log == ''
	assert app.next_task == 1
}

fn test_logview_vml_uses_readonly_log_and_native_actions() {
	root := ui.element_from_vml_model(logview_vml_source, LogviewDemo{}, ui.rect(0, 0, logview_width, logview_height)) or { panic(err) }
	ui.validate_element_tree(root) or { panic(err) }

	log := find_logview_element(root, 'log') or { panic('missing log area') }
	assert log.readonly
	assert (find_logview_element(root, 'start_scan') or { panic('missing scan button') }).native_style
	clear := find_logview_element(root, 'clear') or { panic('missing Clear button') }
	assert clear.native_style
	assert !clear.enabled
}
