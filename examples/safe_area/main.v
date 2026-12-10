module main

import math
import ui

const safe_area_width = 420
const safe_area_height = 640

fn build_safe_area_screen() ui.Element {
	frame := ui.bounds()
	insets := ui.safe_area_insets()
	inner := ui.safe_content_rect(frame, ui.safe_area_padding(true, true, true, true, ui.LayoutPadding{}))
	headline := ui.label('insets', 'top ${int(insets.top)} left ${int(insets.left)} bottom ${int(insets.bottom)} right ${int(insets.right)}',
		ui.rect(0, 0, inner.width, 24), ui.TextStyle{ size: 13 })
	mut rows := []ui.Element{cap: 30}
	for i in 0 .. 30 {
		rows << ui.label('row_${i}', 'row ${i}', ui.rect(0, f64(i) * 32, math.max(inner.width - 32, 0),
			28), ui.TextStyle{})
	}
	list := ui.safe_viewport(
		id:       'rows'
		// The enclosing SafeArea already avoids all system intrusions.
		left:     false
		top:      false
		right:    false
		bottom:   false
		frame:    ui.rect(0, 32, inner.width, math.max(inner.height - 32, 0))
		minimum:  ui.LayoutPadding{
			left:   16
			right:  16
			bottom: 16
		}
		children: rows
	) or { return ui.screen(0xffffff, []) }
	content := ui.safe_area(
		id:       'safe'
		frame:    frame
		children: [headline, list]
	) or { return ui.screen(0xffffff, []) }
	return ui.screen(0xffffff, [content])
}

fn handle_safe_area_event(_ string) {}

fn main() {
	ui.run_window('Safe Area', safe_area_width, safe_area_height, build_safe_area_screen,
		handle_safe_area_event)
}
