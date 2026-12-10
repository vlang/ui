module main

import ui

const composable_width = 420
const composable_height = 360

fn build_composable_screen() ui.Element {
	frame := ui.bounds()
	width := frame.width - 32
	presets := ui.component_variant_presets()
	return ui.screen(0xf1f5f9, [
		ui.composable_button('save', ui.rect(16, 16, width, 44), presets['default'], .medium, [], 'Save', ui.TextStyle{ color: 0x111111 }) or { return ui.screen(0xf1f5f9, []) },
		ui.composable_button('delete', ui.rect(16, 68, width, 44), presets['destructive'], .medium, [], 'Delete', ui.TextStyle{ color: 0xffffff }) or { return ui.screen(0xf1f5f9, []) },
		ui.composable_button('ghost', ui.rect(16, 120, width, 44), presets['ghost'], .medium, [], 'Ghost', ui.TextStyle{ color: 0x111111 }) or { return ui.screen(0xf1f5f9, []) },
		ui.composable_card('card', ui.rect(16, 172, width, 120), presets['default'], ui.ComponentParts{
			body:   [ui.label('body', 'Card body', ui.rect(0, 0, width - 32, 24), ui.TextStyle{})]
			footer: [ui.label('foot', 'Footer', ui.rect(0, 28, width - 32, 20), ui.TextStyle{ color: 0x64748b })]
		}) or { return ui.screen(0xf1f5f9, []) },
		ui.composable_input('search', ui.rect(16, 304, width, 40), presets['outline'],
			ui.image('search_icon', 'symbol:magnifyingglass', ui.rect(8, 12, 16, 16)),
			ui.button('clear_search', '×', ui.rect(width - 32, 4, 28, 32),
				ui.BoxStyle{ transparent: true }, ui.TextStyle{}),
			'Search', '', ui.TextStyle{}) or { return ui.screen(0xf1f5f9, []) },
	])
}

fn handle_composable_event(event string) {
	if event == 'clear_search' {
		ui.set_text(ui.composable_input_field_id('search'), '')
		ui.refresh()
	}
}

fn main() {
	$if ios {
		ui.run(build_composable_screen, handle_composable_event)
	} $else {
		ui.run_window('Composable', composable_width, composable_height, build_composable_screen,
			handle_composable_event)
	}
}
