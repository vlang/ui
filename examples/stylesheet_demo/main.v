module main

import ui

const demo_width = 560
const demo_height = 520

// demo_sheet is the global vss sheet: type, class, id and pseudo-class
// selectors plus light/dark theme variables. Inline struct props still win;
// everything here only fills what the builders leave at defaults.
const demo_sheet = '
@accent: #2563eb;
@accent-hover: #1d4ed8;
light { @bg: #f1f5f9; @surface: #ffffff; @line: #cbd5e1; @ink: #172033; @muted: #64748b; }
dark { @bg: #0f172a; @surface: #1e293b; @line: #334155; @ink: #f8fafc; @muted: #b4c0d0; }

Button {
	background: @accent;
	color: white;
	border-radius: 6px;
	font-size: 14px;
}
Button:hover { background: @accent-hover; }
Button:pressed { opacity: 0.85; }
Button:disabled { opacity: 0.4; }
Button.ghost { background: @bg; color: @ink; border-color: @accent; border-width: 1px; }
Label { color: @ink; font-size: 14px; }
Label.title { font-size: 22px; font-weight: bold; }
Label.muted { color: @muted; font-size: 13px; }
@media (max-width: 480px) { Label.title { font-size: 16px; } }
Label.counter { font-size: 20px; font-weight: bold; }
Checkbox { color: @ink; }
Checkbox:checked { color: @accent; }
View.card {
	background: @surface;
	border-radius: 10px;
	border-color: @line;
	border-width: 1px;
}
'

// card_sheet is scoped to one card via with_stylesheet: on equal specificity
// it beats the global sheet inside that subtree only.
const card_sheet = '
Button { background: #0d9488; }
Label.title { font-size: 16px; }
'

struct StylesheetDemo {
mut:
	count      int
	checked    bool
	dark       bool
	status     string = 'Hover the buttons, then toggle dark mode.'
	sheet      ui.Stylesheet
	card_sheet ui.Stylesheet
}

const demo_state = &StylesheetDemo{}

fn hoverable(el ui.Element) ui.Element {
	return ui.Element{
		...el
		hoverable: true
	}
}

// demo_screen_bg reads the sheet's @bg for the active mode. screen() takes a
// plain color, so the builder follows the mode itself, while the sheet stays
// the one place the palette is written.
fn demo_screen_bg(sheet ui.Stylesheet) u32 {
	value := sheet.resolve_var('@bg', ui.stylesheet_dark_mode()) or { return 0xf1f5f9 }
	token := ui.component_theme_token(value) or { return 0xf1f5f9 }
	return token.color
}

fn build_demo_screen() ui.Element {
	state := unsafe { demo_state }
	return ui.screen(demo_screen_bg(state.sheet), [
		ui.with_classes(ui.label('title', 'Stylesheet Demo', ui.rect(24, 16, 512, 30),
			ui.TextStyle{}), 'title'),
		ui.with_classes(ui.label('subtitle', 'vss: one sheet for both backends',
			ui.rect(24, 48, 512, 20), ui.TextStyle{}), 'muted'),
		hoverable(ui.with_classes(ui.button('inc', 'Count: ${state.count}', ui.rect(24,
			84, 200, 38), ui.BoxStyle{}, ui.TextStyle{}), 'primary')),
		hoverable(ui.button('toggle_dark', if state.dark { 'Light mode' } else { 'Dark mode' },
			ui.rect(236, 84, 150, 38), ui.BoxStyle{}, ui.TextStyle{})),
		ui.Element{
			...ui.button('never', 'Disabled', ui.rect(398, 84, 138, 38), ui.BoxStyle{},
				ui.TextStyle{})
			enabled: false
		},
		ui.checkbox('check', 'Accent-checked box', state.checked, ui.rect(24, 134, 300,
			28), ui.TextStyle{}),
		ui.with_stylesheet(ui.with_classes(ui.view('card', ui.rect(24, 174, 512, 220),
			ui.BoxStyle{}, [
				ui.with_classes(ui.label('card_title', 'Scoped card', ui.rect(16, 12, 480,
					24), ui.TextStyle{}), 'title'),
				ui.with_classes(ui.label('card_note', 'The teal button below comes from the card-scoped sheet, not the global one.',
					ui.rect(16, 40, 480, 40), ui.TextStyle{}), 'muted'),
				hoverable(ui.button('scoped', 'Scoped action', ui.rect(16, 96, 200, 38),
					ui.BoxStyle{}, ui.TextStyle{})),
				ui.with_classes(ui.label('scoped_styled', 'Styled from V code via the DSL constructor.',
					ui.rect(16, 146, 480, 24), ui.TextStyle{}), 'from-dsl'),
			]), 'card'), state.card_sheet),
		ui.with_classes(ui.label('status', state.status, ui.rect(24, 406, 512, 60),
			ui.TextStyle{}), 'muted'),
	])
}

fn handle_demo_event(event string) {
	mut state := unsafe { demo_state }
	match event {
		'inc' {
			state.count++
			state.status = 'Count is ${state.count}.'
		}
		'toggle_dark' {
			state.dark = !state.dark
			ui.set_stylesheet_dark(state.dark)
			state.status = if state.dark {
				'Dark variables active.'
			} else {
				'Light variables active.'
			}
		}
		'check' {
			state.checked = !state.checked
			state.status = if state.checked {
				'Checkbox on: :checked rule applies.'
			} else {
				'Checkbox off.'
			}
		}
		'scoped' {
			state.status = 'Scoped button pressed: inner sheet won over global.'
		}
		else {
			return
		}
	}
	ui.refresh()
}

fn main() {
	global := ui.parse_stylesheet(demo_sheet) or { panic(err) }
	dsl_rule := ui.style_rule('Label.from-dsl', {
		'color':       '#0d9488'
		'font-weight': 'bold'
	}) or { panic(err) }
	mut rules := global.rules.clone()
	rules << dsl_rule
	// Re-index after adding rules: the parsed sheet's index only knows the
	// rules it was built from.
	sheet := ui.Stylesheet{
		...global
		rules:      rules
		rule_index: ui.stylesheet_index_rules(rules)
	}
	ui.set_global_stylesheet(sheet)
	mut state := unsafe { demo_state }
	state.sheet = sheet
	state.card_sheet = ui.parse_stylesheet(card_sheet) or { panic(err) }
	// The mode follows the OS until toggled; start the toggle in sync.
	state.dark = ui.stylesheet_dark_mode()
	ui.run_window('Stylesheet Demo', demo_width, demo_height, build_demo_screen,
		handle_demo_event)
}
