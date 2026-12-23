module main

import ui
import ui.tv

const tv_home_width = 1280
const tv_home_height = 720

const tv_row_titles = ['Continue watching', 'Live TV']
const tv_rows = [
	['Big Buck Bunny', 'Sintel', 'Elephants Dream', 'Tears of Steel'],
	['News', 'Sports', 'Movies', 'Kids'],
]

@[heap]
struct TvHome {
mut:
	focused_row int
	focused_col int
	message     string
}

const home_state = &TvHome{}

fn (mut app TvHome) handle(intent tv.TvIntent) {
	match intent {
		.up {
			if app.focused_row > 0 {
				app.focused_row--
			}
		}
		.down {
			if app.focused_row < tv_rows.len - 1 {
				app.focused_row++
			}
		}
		.left {
			if app.focused_col > 0 {
				app.focused_col--
			}
		}
		.right {
			if app.focused_col < tv_rows[app.focused_row].len - 1 {
				app.focused_col++
			}
		}
		.activate {
			app.message = 'Playing ${tv_rows[app.focused_row][app.focused_col]}'
		}
		.back {
			if app.focused_row > 0 {
				app.focused_row = 0
			} else {
				ui.quit()
			}
		}
		else {}
	}
}

fn on_key(event ui.KeyEvent) {
	intent := tv.intent_from_key(event) or { return }
	mut app := unsafe { home_state }
	app.handle(intent)
	ui.consume_key()
	ui.refresh()
}

fn build() ui.Element {
	app := unsafe { home_state }
	scale := tv.type_scale(f64(tv_home_height))
	pad := tv.overscan_padding(ui.rect(0, 0, f64(tv_home_width), f64(tv_home_height)), 24)
	content_width := f64(tv_home_width) - pad.left - pad.right
	content_height := f64(tv_home_height) - pad.top - pad.bottom
	mut children := []ui.Element{}
	children << ui.label('title', 'V TV', ui.rect(0, 0, 400, f64(scale.headline) + 8),
		ui.TextStyle{
		size:  scale.headline
		bold:  true
		color: 0xffffff
	})
	mut y := f64(scale.headline) + 32
	for row_index, row in tv_rows {
		children << ui.label('row_${row_index}', tv_row_titles[row_index], ui.rect(0, y, 600,
			f64(scale.title) + 8), ui.TextStyle{
			size:  scale.title
			color: 0xb0b8c8
		})
		y += f64(scale.title) + 16
		mut x := 0.0
		for col_index, item in row {
			frame := ui.rect(x, y, 240, 120)
			focused := row_index == app.focused_row && col_index == app.focused_col
			if focused {
				children << tv.focus_ring(frame, 0x60a5fa, 12, 3)
			}
			bg := if focused { u32(0x1d4ed8) } else { u32(0x1e293b) }
			children << ui.view('card_${row_index}_${col_index}', frame, ui.BoxStyle{
				bg:     bg
				radius: 12
			}, [
				ui.label('card_${row_index}_${col_index}_label', item, ui.rect(16, 16, 208, 40),
					ui.TextStyle{
					size:  scale.body
					color: 0xffffff
				}),
			])
			x += 240 + 16
		}
		y += 120 + 32
	}
	children << ui.label('message', app.message, ui.rect(0, content_height - 40, content_width,
		28), ui.TextStyle{
		size:  scale.body
		color: 0x93c5fd
	})
	content := ui.view('content', ui.rect(pad.left, pad.top, content_width, content_height),
		ui.BoxStyle{
		transparent: true
	}, children)
	return ui.screen(0x0f172a, [content])
}

fn main() {
	ui.on_key_event(on_key)
	ui.run_window('V TV', tv_home_width, tv_home_height, build, fn (_ string) {})
}
