module main

import ui

const scaffold_width = 420
const scaffold_height = 640

fn build_scaffold_screen() ui.Element {
	frame := ui.bounds()
	title := ui.label('title', 'Scaffold', ui.rect(16, 0, 200, 56), ui.TextStyle{
		size: 20
		bold: true
	})
	body := ui.label('body', 'Content avoids both bars.', ui.rect(16, 16, 300, 24),
		ui.TextStyle{})
	nav := ui.label('nav', 'Bottom bar', ui.rect(16, 0, 200, 64), ui.TextStyle{
		valign: .middle
	})
	fab := ui.button('add', '+', ui.rect(0, 0, 56, 56), ui.BoxStyle{
		bg:     0x2563eb
		radius: 28
	}, ui.TextStyle{
		color: 0xffffff
		size:  24
		align: .center
	})
	snack := ui.label('snack', 'Saved', ui.rect(0, 0, 120, 40), ui.TextStyle{
		color: 0xffffff
		align: .center
	})
	snack_bar := ui.view('snack_bar', snack.frame, ui.BoxStyle{
		bg:     0x172033
		radius: 8
	}, [ui.Element{
		...snack
		frame: ui.rect(0, 0, 120, 40)
	}])
	content := ui.scaffold(
		id:                'app'
		frame:             frame
		top_bar_height:    56
		bottom_bar_height: 64
		top_bar:           [title]
		content:           [body]
		bottom_bar:        [nav]
		floating_action:   fab
		snackbar:          snack_bar
	) or { return ui.screen(0xf1f5f9, []) }
	return ui.screen(0xf1f5f9, [content])
}

fn handle_scaffold_event(_ string) {}

fn main() {
	ui.run_window('Scaffold', scaffold_width, scaffold_height, build_scaffold_screen,
		handle_scaffold_event)
}
