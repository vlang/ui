module main

import os
import ui

const picker_width = 720
const picker_height = 520

struct PickerDemo {
mut:
	picker    ui.FilePicker
	selection string = 'Choose a mode to open the in-window picker.'
}

const picker_demo = &PickerDemo{}

fn build_picker_demo() ui.Element {
	state := unsafe { picker_demo }
	button_box := ui.BoxStyle{ bg: 0x2563eb, radius: 6 }
	button_text := ui.TextStyle{ color: 0xffffff }
	return ui.screen(0xf1f5f9, [
		ui.label('heading', 'Custom file picker', ui.rect(24, 20, 660, 32),
			ui.TextStyle{ size: 22, bold: true }),
		ui.label('description', 'Browse files inside this window, without desktop dialog helpers.',
			ui.rect(24, 58, 660, 24), ui.TextStyle{ color: 0x475569, size: 13 }),
		ui.button('open', 'Open files', ui.rect(24, 112, 140, 38), button_box, button_text),
		ui.button('save', 'Save file', ui.rect(176, 112, 140, 38), button_box, button_text),
		ui.button('folder', 'Choose folder', ui.rect(328, 112, 160, 38), button_box,
			button_text),
		ui.label('selection', state.selection, ui.rect(24, 180, 670, 80),
			ui.TextStyle{ color: 0x166534, size: 14 }),
		state.picker.render(ui.rect(0, 0, picker_width, picker_height)),
	])
}

fn handle_picker_demo(event string) {
	mut state := unsafe { picker_demo }
	value := if event == state.picker.config.id + '__go' {
		ui.text(state.picker.path_id())
	} else if event == state.picker.filename_id() {
		ui.text(state.picker.filename_id())
	} else {
		''
	}
	result := state.picker.handle(event, value)
	if result.handled {
		if result.done {
			state.selection = if result.paths.len > 0 {
				result.paths.join('\n')
			} else {
				'Cancelled.'
			}
		}
		ui.refresh()
		return
	}
	kind := match event {
		'open' { ui.FileDialogKind.open }
		'save' { ui.FileDialogKind.save }
		'folder' { ui.FileDialogKind.folder }
		else { return }
	}
	state.picker = ui.new_file_picker(
		id:     'demo_picker'
		dialog: ui.FileDialogConfig{
			kind:      kind
			directory: os.getwd()
			filename:  'new_file.txt'
			multiple:  true
		}
	) or {
		state.selection = 'Cannot open picker: ${err}'
		ui.refresh()
		return
	}
	state.picker.open() or { state.selection = 'Cannot open picker: ${err}' }
	ui.refresh()
}

fn main() {
	ui.run_window('Custom file picker', picker_width, picker_height, build_picker_demo,
		handle_picker_demo)
}
