module main

import ui

const gallery_width = 1000
const gallery_height = 700
const gallery_sheet_source = $embed_file('gallery.vss').to_string()

const gallery_accents = [
	['#2563eb', '#1d4ed8'],
	['#0d9488', '#0f766e'],
	['#e11d48', '#be123c'],
	['#d97706', '#b45309'],
]

const gallery_nav = ['Buttons', 'State', 'Cards', 'Queries']

struct GalleryDemo {
mut:
	section    string = 'Buttons'
	count      int
	notify     bool
	dark       bool
	accent     int
	status     string = 'Welcome to the stylesheet gallery.'
	base_sheet ui.Stylesheet
	nav_sheet  ui.Stylesheet
}

const gallery_state = &GalleryDemo{}

fn hoverable(el ui.Element) ui.Element {
	return ui.Element{
		...el
		hoverable: true
	}
}

fn nav_button(id string, title string, frame ui.Rect, active bool) ui.Element {
	mut classes := ['nav']
	if active {
		classes << 'active'
	}
	return hoverable(ui.with_classes(ui.button(id, title, frame, ui.BoxStyle{},
		ui.TextStyle{}), ...classes))
}

fn build_gallery_screen() ui.Element {
	state := unsafe { gallery_state }
	// The screen background is builder-owned (screen() takes a plain color),
	// so it follows the mode here; everything else comes from the sheet.
	screen_bg := if state.dark { u32(0x0f1420) } else { u32(0xeef1f6) }
	return ui.screen(screen_bg, [
		ui.view('topbar', ui.rect(0, 0, gallery_width, 64), ui.BoxStyle{}, [
			ui.with_classes(ui.label('title', 'Stylesheet Gallery', ui.rect(24, 10,
				500, 28), ui.TextStyle{}), 'title'),
			ui.with_classes(ui.label('platform', 'vss on ${ui.stylesheet_platform_name()} - one sheet, every backend',
				ui.rect(24, 38, 500, 18), ui.TextStyle{}), 'subtitle'),
			hoverable(ui.button('toggle_dark', if state.dark { 'Light' } else { 'Dark' },
				ui.rect(gallery_width - 320, 13, 140, 38), ui.BoxStyle{}, ui.TextStyle{})),
			hoverable(ui.with_classes(ui.button('cycle_accent', 'Accent ${state.accent + 1}/4',
				ui.rect(gallery_width - 164, 13, 140, 38), ui.BoxStyle{}, ui.TextStyle{}),
				'ghost')),
		]),
		ui.with_stylesheet(ui.view('sidebar', ui.rect(16, 80, 190, 536), ui.BoxStyle{},
			gallery_nav_buttons(state)), state.nav_sheet),
		ui.view('content', ui.rect(222, 80, 762, 536), ui.BoxStyle{},
			build_gallery_section(state)),
		ui.with_classes(ui.label('status', gallery_status(state), ui.rect(16, 628, 968,
			56), ui.TextStyle{}), 'readout'),
	])
}

fn gallery_nav_buttons(state &GalleryDemo) []ui.Element {
	mut buttons := []ui.Element{cap: gallery_nav.len}
	for index, name in gallery_nav {
		buttons << nav_button('nav_${name}', name, ui.rect(12, 12 + index * 52, 166, 40),
			state.section == name)
	}
	return buttons
}

fn build_gallery_section(state &GalleryDemo) []ui.Element {
	match state.section {
		'State' {
			return gallery_state_section(state)
		}
		'Cards' {
			return gallery_cards_section(state)
		}
		'Queries' {
			return gallery_queries_section()
		}
		else {
			return gallery_buttons_section(state)
		}
	}
}

fn gallery_buttons_section(state &GalleryDemo) []ui.Element {
	return [
		ui.with_classes(ui.label('h2', 'Buttons', ui.rect(0, 0, 700, 26), ui.TextStyle{}),
			'h2'),
		hoverable(ui.with_classes(ui.button('inc', 'Count: ${state.count}', ui.rect(0,
			38, 200, 38), ui.BoxStyle{}, ui.TextStyle{}), 'primary')),
		hoverable(ui.with_classes(ui.button('reset', 'Reset', ui.rect(212, 38, 140,
			38), ui.BoxStyle{}, ui.TextStyle{}), 'ghost')),
		hoverable(ui.with_classes(ui.button('boom', 'Danger', ui.rect(364, 38, 140,
			38), ui.BoxStyle{}, ui.TextStyle{}), 'danger')),
		ui.Element{
			...ui.button('never', 'Disabled', ui.rect(516, 38, 140, 38), ui.BoxStyle{},
				ui.TextStyle{})
			enabled: false
		},
		ui.with_classes(ui.label('hint', 'Hover, press and disable states all come from the sheet. The nav on the left is class-driven.',
			ui.rect(0, 90, 700, 40), ui.TextStyle{}), 'subtitle'),
	]
}

fn gallery_state_section(state &GalleryDemo) []ui.Element {
	return [
		ui.with_classes(ui.label('h2', 'State', ui.rect(0, 0, 700, 26), ui.TextStyle{}),
			'h2'),
		ui.checkbox('notify', 'Notify me (accent when checked)', state.notify, ui.rect(0,
			38, 340, 28), ui.TextStyle{}),
		hoverable(ui.button('toggle_dark2', if state.dark {
			'Switch to light'
		} else {
			'Switch to dark'
		},
			ui.rect(0, 78, 200, 38), ui.BoxStyle{}, ui.TextStyle{})),
		ui.with_classes(ui.label('dsl', 'This badge is styled from V code via the DSL constructor.',
			ui.rect(0, 130, 700, 22), ui.TextStyle{}), 'dsl-badge', 'live-dsl'),
	]
}

fn gallery_card(id string, title string, note string, action string, frame ui.Rect) ui.Element {
	return ui.with_classes(ui.view(id, frame, ui.BoxStyle{}, [
		ui.with_classes(ui.label('${id}_title', title, ui.rect(16, 12, 400, 24),
			ui.TextStyle{}), 'card-title'),
		ui.with_classes(ui.label('${id}_note', note, ui.rect(16, 40, 400, 60),
			ui.TextStyle{}), 'card-note'),
		hoverable(ui.button(action, 'Run', ui.rect(16, 108, 160, 36), ui.BoxStyle{},
			ui.TextStyle{})),
	]), 'card')
}

fn gallery_cards_section(state &GalleryDemo) []ui.Element {
	_ = state
	return [
		ui.with_classes(ui.label('h2', 'Container queries', ui.rect(0, 0, 700, 26),
			ui.TextStyle{}), 'h2'),
		gallery_card('card_wide', 'Wide card', 'At 320px the container query grows this title.',
			'run_wide', ui.rect(0, 38, 320, 160)),
		gallery_card('card_narrow', 'Narrow card', 'At 220px the boosted 16px title applies.',
			'run_narrow', ui.rect(332, 38, 220, 160)),
		ui.with_classes(ui.label('hint', 'Both cards share one sheet; only the frame widths differ.',
			ui.rect(0, 210, 700, 22), ui.TextStyle{}), 'subtitle'),
	]
}

fn gallery_queries_section() []ui.Element {
	b := ui.bounds()
	orientation := if b.width >= b.height { 'landscape' } else { 'portrait' }
	pointer := if ui.stylesheet_is_coarse_pointer() { 'coarse' } else { 'fine' }
	mode := if ui.stylesheet_dark_mode() { 'dark' } else { 'light' }
	return [
		ui.with_classes(ui.label('h2', 'Live queries', ui.rect(0, 0, 700, 26),
			ui.TextStyle{}), 'h2'),
		ui.with_classes(ui.label('q1', 'orientation: ${orientation} (${b.width:.0f}x${b.height:.0f}) - resize the window',
			ui.rect(0, 38, 700, 22), ui.TextStyle{}), 'readout'),
		ui.with_classes(ui.label('q2', 'platform: ${ui.stylesheet_platform_name()} - pointer: ${pointer} - scheme: ${mode}',
			ui.rect(0, 64, 700, 22), ui.TextStyle{}), 'readout'),
		ui.with_classes(ui.label('q3', 'resolution: ${ui.stylesheet_live_dpi():.1f}dppx - shrink below 860px to restyle the header',
			ui.rect(0, 90, 700, 22), ui.TextStyle{}), 'readout'),
	]
}

fn gallery_status(state &GalleryDemo) string {
	b := ui.bounds()
	orientation := if b.width >= b.height { 'landscape' } else { 'portrait' }
	mode := if ui.stylesheet_dark_mode() { 'dark' } else { 'light' }
	return '${state.status} | ${orientation} ${b.width:.0f}x${b.height:.0f} ${ui.stylesheet_platform_name()} ${ui.stylesheet_live_dpi():.1f}x ${mode}'
}

fn gallery_apply_sheet(state &GalleryDemo) {
	mut vars := state.base_sheet.variables.clone()
	vars['@accent'] = gallery_accents[state.accent][0]
	vars['@accent-hover'] = gallery_accents[state.accent][1]
	ui.set_global_stylesheet(ui.Stylesheet{
		...state.base_sheet
		variables: vars
	})
}

fn handle_gallery_event(event string) {
	mut state := unsafe { gallery_state }
	if event.starts_with('nav_') {
		state.section = event[4..]
		state.status = 'Section: ${state.section}.'
	} else {
		match event {
			'inc' {
				state.count++
				state.status = 'Count is ${state.count}.'
			}
			'reset' {
				state.count = 0
				state.status = 'Counter reset.'
			}
			'boom' {
				state.status = 'Danger pressed (nothing breaks).'
			}
			'notify' {
				state.notify = !state.notify
				state.status = if state.notify { 'Notifications on.' } else { 'Notifications off.' }
			}
			'toggle_dark', 'toggle_dark2' {
				state.dark = !state.dark
				ui.set_stylesheet_dark(state.dark)
				state.status = if state.dark {
					'Dark variables active.'
				} else {
					'Light variables active.'
				}
			}
			'cycle_accent' {
				state.accent = (state.accent + 1) % gallery_accents.len
				gallery_apply_sheet(state)
				state.status = 'Accent ${state.accent + 1}/4.'
			}
			'run_wide', 'run_narrow' {
				state.status = 'Card action: ${event}.'
			}
			else {
				return
			}
		}
	}
	ui.refresh()
}

fn main() {
	base := ui.parse_stylesheet(gallery_sheet_source) or { panic(err) }
	dsl_rule := ui.style_rule('Label.live-dsl', {
		'color':       '#0d9488'
		'font-weight': 'bold'
	}) or { panic(err) }
	mut rules := base.rules.clone()
	rules << dsl_rule
	base_with_dsl := ui.Stylesheet{
		...base
		rules: rules
	}
	mut state := unsafe { gallery_state }
	state.base_sheet = base_with_dsl
	state.nav_sheet = ui.parse_stylesheet('Button.nav { border-radius: 10px; }') or {
		panic(err)
	}
	gallery_apply_sheet(state)
	ui.run_window('Stylesheet Gallery', gallery_width, gallery_height, build_gallery_screen,
		handle_gallery_event)
}
