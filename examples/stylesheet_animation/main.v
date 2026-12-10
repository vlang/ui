@[has_globals]
module main

import ui

const demo_width = 420
const demo_height = 320

const demo_sheet = '
@accent: #2563eb;

@keyframes pulse {
	from { opacity: 1; }
	50%  { opacity: 0.4; }
	to   { opacity: 1; }
}

Button {
	background: @accent;
	color: white;
	border-radius: 8px;
	transition: background 0.2s ease, opacity 0.15s;
}
Button:hover { background: #1d4ed8; opacity: 0.9; }
Button.loading { animation: pulse 1s ease-in-out infinite; }
'

__global g_demo_loading = false

fn build() ui.Element {
	classes := if g_demo_loading { 'loading' } else { '' }
	label := if g_demo_loading { 'Pulsing (click to stop)' } else { 'Pulse (hover or click me)' }
	mut btn := ui.button('pulse', label, ui.rect(40, 60, 200, 44), ui.BoxStyle{}, ui.TextStyle{})
	if classes.len > 0 {
		btn = ui.with_classes(btn, classes)
	}
	return ui.view('root', ui.rect(0, 0, demo_width, demo_height), ui.BoxStyle{ bg: 0xf1f5f9 }, [btn])
}

fn main() {
	ui.set_global_stylesheet(ui.parse_stylesheet(demo_sheet) or { panic(err) })
	$if ios {
		ui.run(build, handle_event)
	} $else {
		ui.run_window('VSS animations', demo_width, demo_height, build, handle_event)
	}
}

fn handle_event(event string) {
	if event == 'pulse' {
		g_demo_loading = !g_demo_loading
	}
}
