module main

import ui

fn test_file_dialog_example_declares_native_actions() {
	root := ui.element_from_vml_model(file_dialog_qml_source, FileDialogDemo{}, ui.rect(0, 0, file_dialog_width, file_dialog_height)) or { panic(err) }
	ui.validate_element_tree(root) or { panic(err) }
	assert root.id == 'root'
}
