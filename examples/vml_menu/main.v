module main

import ui

const menus_source = $embed_file('menus.vml').to_string()

fn build() ui.Element {
	return ui.screen(0xffffff, [
		ui.label('hint', 'Choose a menu item; its action id is printed to the terminal.',
			ui.rect(20, 20, 460, 80), ui.TextStyle{
				size: 15
			}),
	])
}

fn on_event(id string) {
	println('Menu action: ${id}')
}

fn main() {
	menus := ui.menu_bar_from_vml(menus_source) or { panic(err) }
	ui.set_menu_bar(menus)
	ui.run_window('VML menus', 500, 180, build, on_event)
}
