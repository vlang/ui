module main

import os
import time
import ui

@[heap]
struct SmokeState {
mut:
	built    bool
	verified bool
	error    string
}

const smoke_state = &SmokeState{}

fn build_smoke_screen() ui.Element {
	mut state := unsafe { smoke_state }
	state.built = true
	return ui.screen(0xf3f4f6, [
		ui.label('title', 'ui native Windows smoke test', ui.rect(16, 12, 360, 28), ui.TextStyle{
			size: 18
			bold: true
		}),
		ui.view('panel', ui.rect(16, 50, 360, 260), ui.BoxStyle{
			bg: 0xffffff
		}, [
			ui.with_native_style(ui.button('button', 'Native button', ui.rect(12, 12, 150, 34), ui.BoxStyle{}, ui.TextStyle{})),
			ui.dropdown('dropdown', 'Two', ['One', 'Two', 'Three'], ui.rect(178, 12, 160, 34), ui.BoxStyle{}, ui.TextStyle{}),
			ui.text_field_with_change_and_submit('field', 'submit', 'Native text field', 'hello', ui.rect(12, 60, 326, 32), ui.BoxStyle{}, ui.TextStyle{}, ui.keyboard_default),
			ui.text_area('area', 'Native multiline EDIT control', ui.rect(12, 106, 326, 72), ui.BoxStyle{}, ui.TextStyle{}),
			ui.image('image', '', ui.rect(12, 190, 40, 40)),
			ui.scroll('scroll', ui.rect(66, 190, 272, 54), 0xf8fafc, [
				ui.label('scroll-label', 'Native scrolling container', ui.rect(8, 8, 220, 24), ui.TextStyle{}),
				ui.label('scroll-overflow', 'overflow', ui.rect(8, 90, 100, 24), ui.TextStyle{}),
			]),
		]),
	])
}

fn handle_smoke_event(_event string) {}

fn verify_and_close_smoke_window() {
	mut state := unsafe { smoke_state }
	checks := {
		'title':        'ui native Windows smoke test'
		'button':       'Native button'
		'dropdown':     'Two'
		'field':        'hello'
		'area':         'Native multiline EDIT control'
		'scroll-label': 'Native scrolling container'
	}
	mut last_error := 'native controls were not built'
	for _ in 0 .. 100 {
		if state.built {
			mut ready := true
			for id, expected in checks {
				actual := ui.text(id)
				if actual != expected {
					last_error = '${id}: expected `${expected}`, got `${actual}`'
					ready = false
					break
				}
			}
			if ready {
				ui.text_area_set_selection('area', 7, 9)
				if ui.text_area_caret('area') != 7
					|| ui.text_area_selection_length('area') != 9 {
					last_error = 'native text-area selection did not round-trip'
				} else {
					state.verified = true
					ui.quit()
					return
				}
			}
		}
		time.sleep(100 * time.millisecond)
	}
	state.error = last_error
	ui.quit()
}

fn main() {
	spawn verify_and_close_smoke_window()
	ui.run_window('ui Wine smoke test', 392, 328, build_smoke_screen, handle_smoke_event)
	state := unsafe { smoke_state }
	if !state.built || !state.verified {
		eprintln('UI2_WINE_SMOKE_FAILED: ${state.error}')
		exit(1)
	}
	result_path := os.getenv('UI_WINE_SMOKE_RESULT')
	if result_path != '' {
		os.write_file(result_path, 'UI_WINE_SMOKE_OK\n') or {
			eprintln('UI2_WINE_SMOKE_FAILED: ${err}')
			exit(1)
		}
	}
	println('UI_WINE_SMOKE_OK')
}
