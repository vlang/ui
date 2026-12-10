module main

import ui

@[heap]
struct CatalogState {
mut:
	page       int = 5
	dark       bool
	open       bool   = true
	show_alert bool   = true
	show_tag   bool   = true
	message    string = 'Use the controls to exercise their action IDs.'
}

const catalog_state = &CatalogState{}

fn build_catalog() ui.Element {
	state := unsafe { catalog_state }
	theme := ui.component_theme(state.dark)
	mut children := [ui.label('', 'Portable component catalog', ui.rect(24, 16, 680, 32),
		ui.TextStyle{ color: theme.foreground, size: 22, bold: true })]
	children << ui.link(
		id:    'theme'
		text:  'Toggle light / dark'
		frame: ui.rect(24, 56, 140, 32)
		theme: theme
	) or { panic(err) }
	children << ui.breadcrumb(
		id:    'breadcrumb'
		frame: ui.rect(24, 100, 640, 32)
		theme: theme
		items: [ui.BreadcrumbItem{ id: 'home', label: 'Home' },
			ui.BreadcrumbItem{ id: 'components', label: 'Components' },
			ui.BreadcrumbItem{ id: 'catalog', label: 'Catalog' }]
	) or { panic(err) }
	children << ui.avatar(
		id:    'avatar'
		name:  'Ada Lovelace'
		frame: ui.rect(24, 152, 48, 48)
		theme: theme
	) or { panic(err) }
	children << ui.badge(id: 'badge', count: 127, frame: ui.rect(88, 164, 56, 28), theme: theme) or { panic(err) }
	children << ui.kbd(
		id:    'shortcut'
		keys:  ['Ctrl', 'K']
		frame: ui.rect(160, 160, 112, 32)
		theme: theme
	) or { panic(err) }
	if state.show_tag {
		children << ui.tag(
			id:           'tag'
			text:         'Removable'
			close_action: 'remove-tag'
			frame:        ui.rect(292, 160, 150, 32)
			theme:        theme
		) or { panic(err) }
	}
	children << ui.separator(frame: ui.rect(24, 220, 640, 4), theme: theme) or { panic(err) }
	if state.show_alert {
		children << ui.inline_alert(
			id:             'alert'
			title:          'Declarative components'
			description:    'The app owns all state. Dismiss this message to remove it.'
			dismiss_action: 'dismiss-alert'
			frame:          ui.rect(24, 244, 640, 88)
			theme:          theme
		) or { panic(err) }
	}
	children << ui.group_box(
		id:       'profile'
		title:    'Profile'
		frame:    ui.rect(24, 352, 304, 140)
		theme:    theme
		children: [ui.description_list(
			frame: ui.rect(0, 0, 288, 76)
			theme: theme
			items: [ui.DescriptionItem{'Name', 'Ada Lovelace'},
				ui.DescriptionItem{'Status', 'Active'}]
		) or { panic(err) }]
	) or { panic(err) }
	children << ui.empty_state(
		id:          'empty'
		title:       'No attachments'
		description: 'Add your first attachment.'
		action_text: 'Add attachment'
		action_id:   'add'
		frame:       ui.rect(352, 352, 312, 140)
		theme:       theme
	) or { panic(err) }
	children << ui.collapsible(
		id:       'details'
		title:    'Loading placeholders'
		open:     state.open
		frame:    ui.rect(24, 516, 640, 100)
		theme:    theme
		children: [
			ui.skeleton(frame: ui.rect(8, 8, 40, 40), circle: true, theme: theme) or { panic(err) },
			ui.skeleton(frame: ui.rect(64, 8, 300, 16), theme: theme) or { panic(err) },
			ui.skeleton(frame: ui.rect(64, 32, 220, 16), theme: theme) or { panic(err) },
		]
	) or { panic(err) }
	children << ui.pagination(
		id:    'pages'
		state: ui.pagination_state(state.page, 20)
		frame: ui.rect(24, 640, 640, 40)
		theme: theme
	) or { panic(err) }
	children << ui.label('', state.message, ui.rect(24, 696, 640, 40), ui.TextStyle{ color: theme.foreground, lines: 0 })
	return ui.screen(theme.background, children)
}

fn on_event(event string) {
	mut state := unsafe { catalog_state }
	if page := ui.pagination_page_from_action('pages', ui.pagination_state(state.page, 20), event) {
		state.page = page
		state.message = 'Selected page ${page}.'
	} else {
		match event {
			'theme' { state.dark = !state.dark }
			'details' { state.open = !state.open }
			'dismiss-alert' { state.show_alert = false }
			'remove-tag' { state.show_tag = false }
			'add' { state.message = 'The application handles attachment selection here.' }
			'home', 'components' { state.message = 'Navigate to ${event}.' }
			else { return }
		}
	}
	ui.refresh()
}

fn main() {
	ui.run_window('UI Component Catalog', 700, 760, build_catalog, on_event)
}
