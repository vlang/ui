module main

import ui

const grid_width = 360
const grid_height = 260

fn grid_tree(frame ui.Rect) !ui.Element {
	captions := ['Overview', 'Activity', 'Messages', 'Files', 'Calendar', 'Settings']
	colors := [u32(0xdbeafe), u32(0xdcfce7), u32(0xfce7f3), u32(0xfef3c7), u32(0xede9fe),
		u32(0xe2e8f0)]
	mut children := []ui.Element{}
	for index, caption in captions {
		children << ui.button('dashboard-${index}', caption, ui.Rect{},
			ui.BoxStyle{ bg: colors[index], radius: 8 }, ui.TextStyle{})
	}
	dashboard := ui.grid(ui.GridConfig{
		id:       'dashboard'
		frame:    ui.rect(20, 60, frame.width - 40, frame.height - 80)
		columns:  3
		padding:  ui.GridPadding{ left: 8, right: 8, top: 8, bottom: 8 }
		spacing:  ui.GridSpacing{ horizontal: 8, vertical: 8 }
		children: children
	})!
	return ui.screen(0xf1f5f9, [
		ui.label('heading', 'Dashboard', ui.rect(20, 16, frame.width - 40, 32),
			ui.TextStyle{ color: 0x0f172a, size: 22, bold: true }),
		dashboard,
	])
}

fn build() ui.Element {
	return grid_tree(ui.bounds()) or { panic(err) }
}

fn event(_id string) {}

fn main() {
	ui.run_window('Grid layout', grid_width, grid_height, build, event)
}
