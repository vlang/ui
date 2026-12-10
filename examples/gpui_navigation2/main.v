module main

import os
import ui

// A gallery of the tab bar and the themed tree view after GPUI Kit's Tabs and
// Tree: every tab variant and size, icons, badges, prefix and suffix
// elements, closable and reorderable tabs, a bar that overflows into a scroll
// and a tab menu, themed tabbed panels, and trees with multiple selection,
// check boxes, lazily loaded folders, dragging, filtering and ten thousand
// virtualized nodes. The application owns every state: events go to each
// component's decoder, keys to its key helper, scroll positions come from
// on_scroll. GPUI_NAVIGATION2_PAGE=tree opens the tree page and
// GPUI_NAVIGATION2_DARK=1 the dark theme.

const window_width = 1280
const window_height = 860
const top = 140.0

struct Doc {
	id   string
	name string
	icon string
}

@[heap]
struct Gallery {
mut:
	dark     bool
	page     string = 'tabs'
	status   string = 'Click a tab bar, then use the arrow keys, Home and End, or Ctrl+Tab.'
	focus    string = 'variant-tab'
	bars     map[string]ui.TabBarState
	offsets  map[string]f64
	docs     []Doc = [
		Doc{'main', 'main.v', 'doc.text.fill'},
		Doc{'readme', 'README.md', 'doc'},
		Doc{'tabs', 'tab_bar.v', 'curlybraces'},
		Doc{'makefile', 'Makefile', 'gearshape'},
	]
	untitled int
	// Themed tabbed panels.
	side_current int
	side_hovered int = -1
	top_current  int = 1
	top_hovered  int = -1
	// Trees.
	files        []ui.TreeViewNode
	files_state  ui.TreeViewState
	files_offset f64
	query        string
	checks       []ui.TreeViewNode
	checks_state ui.TreeViewState
	big          []ui.TreeViewNode
	big_state    ui.TreeViewState
	big_offset   f64
	big_built    ui.VirtualListRange
	legacy       []ui.TreeViewNode
	// Work for after the rebuild.
	scroll_id         string
	scroll_to         f64
	scroll_horizontal bool
}

const gallery_state = &Gallery{}

fn gallery() &Gallery {
	return unsafe { gallery_state }
}

// ── Layout ──────────────────────────────────────────────────────────

struct Layout {
	width  f64
	height f64
	half   f64
	left   f64
	right  f64
	third  f64
}

fn layout() Layout {
	win := ui.bounds()
	return layout_for(win.width, win.height)
}

fn layout_for(width f64, height f64) Layout {
	half := (width - 72) / 2
	return Layout{
		width:  width
		height: height
		half:   half
		left:   24
		right:  48 + half
		third:  (width - 96) / 3
	}
}

fn text_style(theme ui.ComponentTheme, size f64, bold bool, muted bool) ui.TextStyle {
	return ui.TextStyle{
		color: if muted { theme.muted_foreground } else { theme.foreground }
		size:  size
		bold:  bold
	}
}

fn heading(theme ui.ComponentTheme, caption string, x f64, y f64, width f64) ui.Element {
	return ui.label('', caption, ui.rect(x, y, width, 24), text_style(theme, 16, true, false))
}

fn caption(theme ui.ComponentTheme, words string, x f64, y f64, width f64) ui.Element {
	return ui.label('', words, ui.rect(x, y, width, 18), text_style(theme, 12, false, true))
}

fn note(theme ui.ComponentTheme, words string, frame ui.Rect) ui.Element {
	return ui.label('', words, frame, ui.TextStyle{
		color:  theme.muted_foreground
		size:   13
		lines:  2
		valign: .top
	})
}

fn icon_button(id string, icon string, tip string, frame ui.Rect, theme ui.ComponentTheme) ui.Element {
	return ui.Element{
		...ui.styled_button(
			id:                  id
			frame:               frame
			icon:                icon
			variant:             .ghost
			size:                .small
			accessibility_label: tip
			theme:               theme
		) or { panic(err) }
		tooltip: tip
	}
}

// ── Tab bars ────────────────────────────────────────────────────────

fn (app &Gallery) bar_state(id string, fallback string) ui.TabBarState {
	return app.bars[id] or {
		ui.TabBarState{
			selected: fallback
		}
	}
}

fn account_items() []ui.TabBarItem {
	return [
		ui.tab_bar_item('account', 'Account'),
		ui.tab_bar_item('profile', 'Profile'),
		ui.tab_bar_item('documents', 'Documents'),
		ui.tab_bar_item('mail', 'Mail'),
		ui.TabBarItem{
			id:      'billing'
			label:   'Billing'
			enabled: false
		},
	]
}

const variants = [ui.TabVariant.tab, .outline, .pill, .segmented, .underline, .folder]

fn variant_name(variant ui.TabVariant) string {
	return match variant {
		.tab { 'tab' }
		.outline { 'outline' }
		.pill { 'pill' }
		.segmented { 'segmented' }
		.underline { 'underline' }
		.folder { 'folder' }
	}
}

fn variant_top(index int) f64 {
	return top + 32 + f64(index) * 62
}

fn page_bar(app &Gallery, theme ui.ComponentTheme, l Layout) ui.TabBarConfig {
	return ui.TabBarConfig{
		id:                  'pages'
		frame:               ui.rect(24, 84, l.width - 48, ui.tab_bar_height(.underline,
			.medium))
		items:               [
			ui.TabBarItem{
				id:    'tabs'
				label: 'Tabs'
				icon:  'rectangle.3.group'
			},
			ui.TabBarItem{
				id:    'tree'
				label: 'Tree'
				icon:  'list.bullet'
			},
		]
		state:               app.bar_state('pages', app.page)
		variant:             .underline
		accessibility_label: 'Gallery pages'
		theme:               theme
	}
}

fn tab_page_bars(app &Gallery, theme ui.ComponentTheme, l Layout) []ui.TabBarConfig {
	mut bars := []ui.TabBarConfig{}
	for index, variant in variants {
		id := 'variant-${variant_name(variant)}'
		bars << ui.TabBarConfig{
			id:                  id
			frame:               ui.rect(l.left, variant_top(index) + 20, l.half, ui.tab_bar_height(variant,
				.medium))
			items:               account_items()
			state:               app.bar_state(id, 'account')
			variant:             variant
			accessibility_label: '${variant_name(variant)} tabs'
			theme:               theme
		}
	}
	sizes := [ui.ComponentSize.small, .medium, .large]
	mut y := variant_top(variants.len) + 32
	for size in sizes {
		id := 'size-${size}'
		height := ui.tab_bar_height(.outline, size)
		bars << ui.TabBarConfig{
			id:      id
			frame:   ui.rect(l.left, y, l.half, height)
			items:   [
				ui.TabBarItem{
					id:    'home'
					label: 'Home'
					icon:  'house'
				},
				ui.TabBarItem{
					id:    'search'
					label: 'Search'
					icon:  'magnifyingglass'
				},
				ui.TabBarItem{
					id:    'alerts'
					label: 'Alerts'
					icon:  'bell'
					badge: '4'
				},
			]
			state:   app.bar_state(id, 'home')
			variant: .pill
			size:    size
			theme:   theme
		}
		y += height + 10
	}
	x := l.right
	w := l.half
	bars << ui.TabBarConfig{
		id:                  'icons'
		frame:               ui.rect(x, top + 32, 420, ui.tab_bar_height(.segmented, .medium))
		items:               [
			ui.TabBarItem{
				id:                  'person'
				icon:                'person'
				accessibility_label: 'People'
			},
			ui.TabBarItem{
				id:                  'calendar'
				icon:                'calendar'
				accessibility_label: 'Calendar'
			},
			ui.TabBarItem{
				id:                  'map'
				icon:                'map'
				accessibility_label: 'Map'
			},
			ui.tab_bar_item('settings', 'Settings'),
			ui.tab_bar_item('about', 'About'),
		]
		state:               app.bar_state('icons', 'calendar')
		variant:             .segmented
		fill:                true
		accessibility_label: 'Views'
		theme:               theme
	}
	mail_height := ui.tab_bar_height(.tab, .medium)
	bars << ui.TabBarConfig{
		id:                  'mail'
		frame:               ui.rect(x, top + 80, w, mail_height)
		items:               [
			ui.TabBarItem{
				id:    'inbox'
				label: 'Inbox'
				icon:  'tray'
				badge: '12'
			},
			ui.TabBarItem{
				id:         'flagged'
				label:      'Flagged'
				icon:       'flag'
				badge:      '3'
				badge_tone: .danger
			},
			ui.TabBarItem{
				id:    'sent'
				label: 'Sent'
				icon:  'paperplane.fill'
			},
			ui.TabBarItem{
				id:    'trash'
				label: 'Trash'
				icon:  'trash'
			},
		]
		state:               app.bar_state('mail', 'inbox')
		prefix:              [
			icon_button('mail-back', 'chevron.left', 'Back', ui.rect(4, (mail_height - 24) / 2,
				24, 24), theme),
			icon_button('mail-forward', 'chevron.right', 'Forward', ui.rect(30, (mail_height - 24) / 2,
				24, 24), theme),
		]
		prefix_size:         58
		suffix:              [
			icon_button('mail-new', 'square.and.pencil', 'New message', ui.rect(0, (mail_height - 24) / 2,
				24, 24), theme),
			icon_button('mail-more', 'ellipsis', 'More', ui.rect(26, (mail_height - 24) / 2,
				24, 24), theme),
		]
		suffix_size:         54
		accessibility_label: 'Mailboxes'
		theme:               theme
	}
	doc_height := ui.tab_bar_height(.folder, .medium)
	mut docs := []ui.TabBarItem{}
	for doc in app.docs {
		docs << ui.TabBarItem{
			id:       doc.id
			label:    doc.name
			icon:     doc.icon
			closable: true
		}
	}
	bars << ui.TabBarConfig{
		id:                  'docs'
		frame:               ui.rect(x, top + 164, w, doc_height)
		items:               docs
		state:               app.bar_state('docs', 'main')
		variant:             .folder
		max_tab_width:       150
		suffix:              [
			icon_button('doc-new', 'plus', 'New tab', ui.rect(4, (doc_height - 24) / 2 + 2,
				24, 24), theme),
		]
		suffix_size:         32
		reorderable:         true
		offset:              app.offsets['docs'] or { 0.0 }
		accessibility_label: 'Open files'
		theme:               theme
	}
	mut many := []ui.TabBarItem{}
	for index, name in ['Overview', 'Analytics', 'Reports', 'Notifications', 'Integrations', 'Billing',
		'Team members', 'Security', 'API keys', 'Webhooks', 'Audit log', 'Preferences'] {
		many << ui.TabBarItem{
			id:      'm${index}'
			label:   name
			enabled: index != 5
		}
	}
	bars << ui.TabBarConfig{
		id:                  'many'
		frame:               ui.rect(x, top + 330, w, ui.tab_bar_height(.underline, .medium))
		items:               many
		state:               app.bar_state('many', 'm0')
		variant:             .underline
		menu:                true
		max_tab_width:       110
		offset:              app.offsets['many'] or { 0.0 }
		accessibility_label: 'Sections'
		theme:               theme
	}
	return bars
}

fn find_bar(bars []ui.TabBarConfig, id string) ?ui.TabBarConfig {
	for bar in bars {
		if bar.id == id {
			return bar
		}
	}
	return none
}

// ── Tabbed panels ───────────────────────────────────────────────────

fn panel_page(theme ui.ComponentTheme, title string, body string) ui.Element {
	return ui.view('', ui.rect(0, 0, 10, 10), ui.BoxStyle{
		transparent: true
	}, [
		ui.label('', title, ui.rect(16, 14, 240, 22), text_style(theme, 15, true, false)),
		ui.label('', body, ui.rect(16, 40, 240, 40), ui.TextStyle{
			color:  theme.muted_foreground
			size:   12
			lines:  2
			valign: .top
		}),
	])
}

fn side_panel(app &Gallery, theme ui.ComponentTheme, l Layout) ui.TabbedPanelConfig {
	pages := [
		['General', 'gearshape', 'Name, language and region.'],
		['Appearance', 'paintbrush', 'Theme, accent and density.'],
		['Privacy', 'lock', 'Who can see what you share.'],
		['Shortcuts', 'key', 'Keys for common actions.'],
	]
	mut tabs := []ui.TabbedPanelTab{}
	for index, page in pages {
		tabs << ui.TabbedPanelTab{
			title:   page[0]
			icon:    page[1]
			enabled: index != 3
			content: panel_page(theme, page[0], page[2])
		}
	}
	return ui.TabbedPanelConfig{
		id:                  'side-panel'
		frame:               ui.rect(l.right, top + 470, (l.half - 16) / 2 + 40, l.height - top - 494)
		current:             app.side_current
		tab_position:        .left_top
		variant:             .pill
		theme:               theme
		bar_size:            136
		hovered:             app.side_hovered
		tabs:                tabs
		accessibility_label: 'Settings'
	}
}

fn top_panel(app &Gallery, theme ui.ComponentTheme, l Layout) ui.TabbedPanelConfig {
	x := l.right + (l.half - 16) / 2 + 56
	mut tabs := []ui.TabbedPanelTab{}
	for title in ['Code', 'Issues', 'Pulls'] {
		tabs << ui.TabbedPanelTab{
			title:   title
			badge:   if title == 'Issues' { '8' } else { '' }
			content: panel_page(theme, title, 'The ${title.to_lower()} of the repository.')
		}
	}
	return ui.TabbedPanelConfig{
		id:           'top-panel'
		frame:        ui.rect(x, top + 470, l.right + l.half - x, l.height - top - 494)
		current:      app.top_current
		tab_position: .top_left
		variant:      .tab
		theme:        theme
		hovered:      app.top_hovered
		tabs:         tabs
	}
}

// ── Trees ───────────────────────────────────────────────────────────

fn file_menu(id string) []ui.MenuEntry {
	return [ui.MenuEntry{
		id:    'delete:${id}'
		title: 'Delete'
	}]
}

fn file(id string, name string, size string) ui.TreeViewNode {
	icon := if name.ends_with('.v') {
		'curlybraces'
	} else if name.ends_with('.md') {
		'doc.text.fill'
	} else if name.ends_with('.png') {
		'photo'
	} else {
		'doc'
	}
	return ui.TreeViewNode{
		id:       id
		text:     name
		icon:     icon
		trailing: size
		menu:     file_menu(id)
	}
}

fn folder(id string, name string, expanded bool, children []ui.TreeViewNode) ui.TreeViewNode {
	return ui.TreeViewNode{
		id:            id
		text:          name
		icon:          'folder'
		expanded_icon: 'folder.fill'
		expanded:      expanded
		children:      children
		menu:          file_menu(id)
	}
}

fn initial_files() []ui.TreeViewNode {
	return [
		folder('src', 'src', true, [
			folder('src/ui', 'ui', true, [
				file('src/ui/tab_bar.v', 'tab_bar.v', '18 KB'),
				ui.TreeViewNode{
					...file('src/ui/tree_view.v', 'tree_view.v', '24 KB')
					selected: true
				},
				file('src/ui/symbols.v', 'symbols.v', '6 KB'),
			]),
			file('src/main.v', 'main.v', '2 KB'),
		]),
		ui.TreeViewNode{
			id:            'remote'
			text:          'remote (loads lazily)'
			icon:          'cloud'
			expanded_icon: 'cloud'
			has_children:  true
		},
		folder('docs', 'docs', false, [
			file('docs/guide.md', 'guide.md', '9 KB'),
			file('docs/logo.png', 'logo.png', '31 KB'),
		]),
		ui.TreeViewNode{
			...folder('vendor', 'vendor (locked)', false, [
				file('vendor/lib.v', 'lib.v', '1 KB'),
			])
			enabled: false
		},
		file('readme', 'README.md', '4 KB'),
		file('license', 'LICENSE', '1 KB'),
	]
}

fn leaf(id string, name string, checked bool) ui.TreeViewNode {
	return ui.TreeViewNode{
		id:      id
		text:    name
		checked: checked
	}
}

fn initial_checks() []ui.TreeViewNode {
	return [
		ui.TreeViewNode{
			id:       'files'
			text:     'Files'
			icon:     'folder'
			expanded: true
			children: [
				leaf('files.read', 'Read', true),
				leaf('files.write', 'Write', true),
				leaf('files.delete', 'Delete', false),
			]
		},
		ui.TreeViewNode{
			id:       'admin'
			text:     'Administration'
			icon:     'shield'
			expanded: true
			children: [
				leaf('admin.users', 'Manage users', true),
				leaf('admin.billing', 'Billing', true),
			]
		},
		ui.TreeViewNode{
			id:       'notify'
			text:     'Notifications'
			icon:     'bell'
			expanded: true
			children: [
				leaf('notify.email', 'Email', false),
				ui.TreeViewNode{
					id:       'notify.push'
					text:     'Push'
					expanded: true
					children: [
						leaf('notify.push.mobile', 'Mobile', false),
						leaf('notify.push.desktop', 'Desktop', false),
					]
				},
				ui.TreeViewNode{
					...leaf('notify.sms', 'SMS (unavailable)', false)
					enabled: false
				},
			]
		},
	]
}

const big_folders = 100
const big_files = 100

fn initial_big() []ui.TreeViewNode {
	mut folders := []ui.TreeViewNode{cap: big_folders}
	for f in 0 .. big_folders {
		mut files := []ui.TreeViewNode{cap: big_files}
		for i in 0 .. big_files {
			files << ui.TreeViewNode{
				id:       'b${f}/${i}'
				text:     'record_${f:03}_${i:03}.json'
				icon:     'doc'
				trailing: '${(f * 7 + i * 13) % 97 + 1} KB'
			}
		}
		folders << ui.TreeViewNode{
			id:            'b${f}'
			text:          'batch ${f:03}'
			icon:          'folder'
			expanded_icon: 'folder.fill'
			expanded:      true
			children:      files
		}
	}
	return folders
}

fn initial_legacy() []ui.TreeViewNode {
	return [
		ui.TreeViewNode{
			id:               'l-docs'
			text:             'Documentation'
			expanded:         true
			toggle_action_id: 'legacy-toggle:l-docs'
			action_id:        'legacy-select:l-docs'
			children:         [
				ui.TreeViewNode{
					id:        'l-guide'
					text:      'Guide'
					action_id: 'legacy-select:l-guide'
					selected:  true
				},
				ui.TreeViewNode{
					id:        'l-api'
					text:      'API'
					action_id: 'legacy-select:l-api'
				},
			]
		},
	]
}

fn files_config(app &Gallery, theme ui.ComponentTheme, l Layout) ui.TreeViewConfig {
	return ui.TreeViewConfig{
		id:                  'files'
		frame:               ui.rect(l.left, top + 108, l.third, l.height - top - 132)
		nodes:               ui.tree_view_filter(app.files, app.query)
		theme:               theme
		selection:           .multiple
		state:               app.files_state
		offset:              app.files_offset
		reorderable:         app.query.len == 0
		accessibility_label: 'Files'
	}
}

fn checks_config(app &Gallery, theme ui.ComponentTheme, l Layout) ui.TreeViewConfig {
	return ui.TreeViewConfig{
		id:                  'checks'
		frame:               ui.rect(l.left + l.third + 24, top + 64, l.third, 380)
		nodes:               app.checks
		theme:               theme
		checkable:           true
		selection:           .none
		state:               app.checks_state
		accessibility_label: 'Permissions'
	}
}

fn big_config(app &Gallery, theme ui.ComponentTheme, l Layout) ui.TreeViewConfig {
	return ui.TreeViewConfig{
		id:                  'big'
		frame:               ui.rect(l.left + 2 * (l.third + 24), top + 64, l.third, l.height - top - 88)
		nodes:               app.big
		theme:               theme
		size:                .small
		state:               app.big_state
		offset:              app.big_offset
		virtualize:          true
		overscan:            4
		row_content:         fn [theme] (node ui.TreeViewNode, frame ui.Rect, selected bool) []ui.Element {
			return record_row(theme, node, frame)
		}
		accessibility_label: 'Records'
	}
}

// record_row is the virtualized tree's own row content, as GPUI Kit's
// render_item draws one: an icon, the name and, for a record, a meter of its
// size.
fn record_row(theme ui.ComponentTheme, node ui.TreeViewNode, frame ui.Rect) []ui.Element {
	h := frame.height
	is_folder := node.children.len > 0
	icon := if is_folder {
		if node.expanded { 'folder.fill' } else { 'folder' }
	} else {
		'doc'
	}
	mut out := [
		ui.Element{
			...ui.image('', 'symbol:' + icon, ui.rect(0, (h - 14) / 2, 14, 14))
			text_style: ui.TextStyle{
				color: if is_folder { theme.primary } else { theme.muted_foreground }
			}
		},
	]
	meter := 56.0
	name_width := frame.width - 20 - if is_folder { 0.0 } else { meter + 52 }
	out << ui.label('', node.text, ui.rect(20, 0, name_width, h), ui.TextStyle{
		color: theme.foreground
		size:  12
	})
	if is_folder {
		return out
	}
	size := node.trailing.all_before(' ').int()
	x := frame.width - meter - 44
	out << ui.view('', ui.rect(x, (h - 4) / 2, meter, 4), ui.BoxStyle{
		bg:     theme.muted
		radius: 2
	}, [
		ui.view('', ui.rect(0, 0, meter * f64(size) / 97, 4), ui.BoxStyle{
			bg:     theme.primary
			radius: 2
		}, []ui.Element{}),
	])
	out << ui.label('', node.trailing, ui.rect(frame.width - 40, 0, 40, h), ui.TextStyle{
		color: theme.muted_foreground
		size:  11
		align: .right
	})
	return out
}

// legacy_config is a tree_view without a theme: the application styles its
// rows, as before the GPUI Kit look existed.
fn legacy_config(app &Gallery, theme ui.ComponentTheme, l Layout) ui.TreeViewConfig {
	return ui.TreeViewConfig{
		id:                    'legacy'
		frame:                 ui.rect(l.left + l.third + 24, top + 524, l.third, 116)
		box:                   ui.BoxStyle{
			transparent: true
		}
		row_height:            34
		spacing:               2
		indent:                22
		disclosure_width:      26
		row_box:               ui.BoxStyle{
			bg:     theme.muted
			radius: 4
		}
		selected_row_box:      ui.BoxStyle{
			bg:     theme.primary
			radius: 4
		}
		disclosure_box:        ui.BoxStyle{
			bg:     theme.muted
			radius: 4
		}
		text_style:            ui.TextStyle{
			color: theme.foreground
			size:  14
		}
		selected_text_style:   ui.TextStyle{
			color: theme.primary_foreground
			size:  14
			bold:  true
		}
		disclosure_text_style: ui.TextStyle{
			color: theme.muted_foreground
			size:  12
		}
		nodes:                 app.legacy
	}
}

fn checked_leaves(nodes []ui.TreeViewNode, mut out []string) {
	for node in nodes {
		if node.children.len == 0 && node.checked {
			out << node.text
		}
		checked_leaves(node.children, mut out)
	}
}

// ── Building ────────────────────────────────────────────────────────

fn build_tabs_page(mut children []ui.Element, app &Gallery, theme ui.ComponentTheme, l Layout) []ui.Element {
	bars := tab_page_bars(app, theme, l)
	children << heading(theme, 'Variants', l.left, top, l.half)
	for index, variant in variants {
		children << caption(theme, '.${variant_name(variant)}', l.left, variant_top(index), l.half)
	}
	children << heading(theme, 'Sizes', l.left, variant_top(variants.len), l.half)
	children << heading(theme, 'Icons, badges, prefix and suffix', l.right, top, l.half)
	children << heading(theme, 'Closable tabs: drag to reorder, + to add', l.right, top + 132,
		l.half)
	// The folder bar's selected tab joins the content below it.
	docs := find_bar(bars, 'docs') or { panic('no docs bar') }
	current := docs.state.selected
	mut current_name := 'No file open'
	for doc in app.docs {
		if doc.id == current {
			current_name = 'Editing ${doc.name}'
		}
	}
	children << ui.view('', ui.rect(docs.frame.x, docs.frame.y + docs.frame.height, docs.frame.width,
		76), ui.BoxStyle{
		bg:            theme.background
		border_color:  theme.border
		border_left:   1
		border_right:  1
		border_bottom: 1
	}, [
		ui.label('', current_name, ui.rect(16, 12, docs.frame.width - 32, 20), text_style(theme,
			14, true, false)),
		ui.label('', '${app.docs.len} files open. Close one with its ×; the selection moves to the next tab.',
			ui.rect(16, 36, docs.frame.width - 32, 18), text_style(theme, 12, false, true)),
	])
	children << heading(theme, 'Overflow: scrolling and the tab menu', l.right, top + 298, l.half)
	children << heading(theme, 'Themed tabbed panels', l.right, top + 410, l.half)
	children << note(theme, 'tabbed_panel with a variant: tabs beside the content (pill), or above it (tab).',
		ui.rect(l.right, top + 436, l.half, 20))
	for bar in bars {
		children << ui.tab_bar(bar) or { panic(err) }
	}
	children << ui.tabbed_panel(side_panel(app, theme, l)) or { panic(err) }
	children << ui.tabbed_panel(top_panel(app, theme, l)) or { panic(err) }
	// The tab menu is drawn last, over everything it may cover.
	many := find_bar(bars, 'many') or { panic('no menu bar') }
	if many.state.menu.open {
		children << ui.tab_bar_menu(many, ui.tab_bar_menu_anchor(many), ui.bounds()) or {
			panic(err)
		}
	}
	return children
}

fn build_tree_page(mut children []ui.Element, mut app Gallery, theme ui.ComponentTheme, l Layout) []ui.Element {
	x2 := l.left + l.third + 24
	x3 := l.left + 2 * (l.third + 24)
	children << heading(theme, 'File tree', l.left, top, l.third)
	children << note(theme, 'Cmd/Ctrl-click toggles, Shift-click extends. Drag rows to move them; right-click to delete.',
		ui.rect(l.left, top + 26, l.third, 36))
	children << ui.input_group(
		id:          'filter'
		frame:       ui.rect(l.left, top + 66, l.third, 32)
		text:        app.query
		placeholder: 'Filter files…'
		addons:      [
			ui.InputGroupAddon{
				id:   'search'
				kind: .icon
				icon: 'magnifyingglass'
			},
		]
		clearable:   true
		theme:       theme
	) or { panic(err) }
	children << ui.tree_view(files_config(app, theme, l)) or { panic(err) }
	children << heading(theme, 'Check boxes', x2, top, l.third)
	children << note(theme, 'A folder shows whether all, some or none of what is in it is checked.',
		ui.rect(x2, top + 26, l.third, 36))
	children << ui.tree_view(checks_config(app, theme, l)) or { panic(err) }
	mut granted := []string{}
	checked_leaves(app.checks, mut granted)
	children << note(theme, 'Granted: ${granted.join(', ')}', ui.rect(x2, top + 452, l.third,
		36))
	children << heading(theme, 'Application-styled tree_view', x2, top + 492, l.third)
	children << ui.tree_view(legacy_config(app, theme, l)) or { panic(err) }
	big := big_config(app, theme, l)
	span := ui.tree_view_visible_range(big) or { panic(err) }
	app.big_built = span
	children << heading(theme, '10,100 nodes, virtualized, own row content', x3, top, l.third)
	children << note(theme, 'Only the rows in view are built: ${span.len()} now, from row ${span.start + 1}.',
		ui.rect(x3, top + 26, l.third, 36))
	children << ui.tree_view(big) or { panic(err) }
	return children
}

fn build() ui.Element {
	mut app := gallery()
	theme := ui.component_theme(app.dark)
	l := layout()
	mut children := [
		ui.label('', 'Tabs and tree', ui.rect(24, 16, 560, 30), text_style(theme, 22, true,
			false)),
		ui.link(
			id:    'theme'
			text:  'Light / dark'
			frame: ui.rect(l.width - 124, 18, 100, 28)
			theme: theme
		) or { panic(err) },
		ui.label('', app.status, ui.rect(24, 52, l.width - 48, 20), text_style(theme, 13,
			false, true)),
		ui.tab_bar(page_bar(app, theme, l)) or { panic(err) },
	]
	if app.page == 'tree' {
		children = build_tree_page(mut children, mut app, theme, l)
	} else {
		children = build_tabs_page(mut children, app, theme, l)
	}
	return ui.screen(theme.background, children)
}

// ── Events ──────────────────────────────────────────────────────────

fn (mut app Gallery) scroll_later(id string, offset f64, horizontal bool) {
	app.scroll_id = id
	app.scroll_to = offset
	app.scroll_horizontal = horizontal
}

fn tab_label(bar ui.TabBarConfig, id string) string {
	for item in bar.items {
		if item.id == id {
			return if item.label.len > 0 { item.label } else { item.accessibility_label }
		}
	}
	return id
}

fn (mut app Gallery) bar_step(bar ui.TabBarConfig, step ui.TabBarStep) {
	app.bars[bar.id] = step.state
	app.focus = bar.id
	if bar.id == 'pages' && step.selected {
		app.page = step.state.selected
		app.focus = if app.page == 'tree' { 'files' } else { 'variant-tab' }
	}
	if step.selected {
		app.status = '${bar.accessibility_label}: ${tab_label(bar, step.state.selected)}.'
	}
	if step.closed.len > 0 {
		app.close_doc(bar, step.closed)
		return
	}
	if step.moved {
		app.docs = ui.tab_bar_reorder(app.docs, step.from, step.to)
		app.status = 'Moved ${tab_label(bar, bar.items[step.from].id)} to place ${step.to + 1}.'
	}
	if step.reveal {
		moved := ui.TabBarConfig{
			...bar
			state: step.state
		}
		if offset := ui.tab_bar_reveal_offset(moved, step.state.selected) {
			app.offsets[bar.id] = offset
			app.scroll_later(ui.tab_bar_scroll_id(bar.id), offset, true)
		}
	}
}

fn (mut app Gallery) close_doc(bar ui.TabBarConfig, closed string) {
	state := app.bars[bar.id] or { ui.TabBarState{} }
	next := ui.tab_bar_after_close(bar.items, state.selected, closed)
	name := tab_label(bar, closed)
	app.docs = app.docs.filter(it.id != closed)
	app.bars[bar.id] = ui.TabBarState{
		...state
		selected: next
	}
	app.status = 'Closed ${name}.'
}

fn (mut app Gallery) panel_step(which string, step ui.TabbedPanelStep) {
	app.focus = which
	if which == 'side-panel' {
		app.side_current = step.current
		app.side_hovered = step.hovered
	} else {
		app.top_current = step.current
		app.top_hovered = step.hovered
	}
	if step.selected {
		app.status = 'Showing tab ${step.current + 1} of the ${which}.'
	}
}

fn (mut app Gallery) tree_step(which string, step ui.TreeViewStep) {
	app.focus = which
	theme := ui.component_theme(app.dark)
	l := layout()
	match which {
		'files' {
			app.files_state = step.state
			app.files = ui.tree_view_apply(app.files, step)
			if step.moved {
				if moved := ui.tree_view_move_nodes(app.files, step.move) {
					app.files = moved
					app.status = 'Moved ${step.move.node} ${step.move.position} ${step.move.target}.'
				}
			}
			if step.load.len > 0 {
				app.status = 'Loading ${step.node.text}…'
				id := step.load
				ui.after(0.9, fn [id] () {
					mut g := gallery()
					g.files = ui.tree_view_with_children(g.files, id, [
						file('${id}/api.v', 'api.v', '3 KB'),
						file('${id}/client.v', 'client.v', '5 KB'),
						folder('${id}/cache', 'cache', false, [
							file('${id}/cache/index.v', 'index.v', '2 KB'),
						]),
					])
					g.status = 'Loaded the remote folder.'
				})
			}
		}
		'checks' {
			app.checks_state = step.state
			app.checks = ui.tree_view_apply(app.checks, step)
		}
		else {
			app.big_state = step.state
			app.big = ui.tree_view_apply(app.big, step)
		}
	}
	if step.selection && step.selected.len > 0 {
		app.status = 'Selected ${step.selected.len}: ${step.selected.join(', ')}.'
	} else if step.confirmed {
		app.status = 'Opened ${step.node.text}.'
	} else if step.checked.len > 0 || step.unchecked.len > 0 {
		app.status = '${if step.checked.len > 0 { 'Checked' } else { 'Unchecked' }} ${step.node.text}.'
	}
	if step.reveal {
		config := match which {
			'files' { files_config(app, theme, l) }
			'checks' { checks_config(app, theme, l) }
			else { big_config(app, theme, l) }
		}
		if offset := ui.tree_view_reveal_offset(config, step.state.active) {
			if which == 'files' {
				app.files_offset = offset
			} else if which == 'big' {
				app.big_offset = offset
			}
			app.scroll_later(ui.tree_view_scroll_id(which), offset, false)
		}
	}
}

fn remove_node(nodes []ui.TreeViewNode, id string) []ui.TreeViewNode {
	mut out := []ui.TreeViewNode{}
	for node in nodes {
		if node.id == id {
			continue
		}
		out << ui.TreeViewNode{
			...node
			children: remove_node(node.children, id)
		}
	}
	return out
}

fn (mut app Gallery) handle_tabs_page(event string, theme ui.ComponentTheme, l Layout) bool {
	for bar in tab_page_bars(app, theme, l) {
		if step := ui.tab_bar_update(bar, event) {
			app.bar_step(bar, step)
			return true
		}
	}
	for which in ['side-panel', 'top-panel'] {
		panel := if which == 'side-panel' {
			side_panel(app, theme, l)
		} else {
			top_panel(app, theme, l)
		}
		if step := ui.tabbed_panel_update(panel, event) {
			app.panel_step(which, step)
			return true
		}
	}
	match event {
		'doc-new' {
			app.untitled++
			id := 'untitled-${app.untitled}'
			app.docs << Doc{id, 'Untitled ${app.untitled}', 'doc'}
			app.bars['docs'] = ui.TabBarState{
				...app.bar_state('docs', 'main')
				selected: id
			}
			app.status = 'Opened Untitled ${app.untitled}.'
			bars := tab_page_bars(app, theme, l)
			docs := find_bar(bars, 'docs') or { return true }
			if offset := ui.tab_bar_reveal_offset(docs, id) {
				app.offsets['docs'] = offset
				app.scroll_later(ui.tab_bar_scroll_id('docs'), offset, true)
			}
		}
		'mail-back', 'mail-forward', 'mail-new', 'mail-more' {
			app.status = 'Pressed ${event}.'
		}
		else {
			return false
		}
	}
	return true
}

fn (mut app Gallery) handle_tree_page(event string, theme ui.ComponentTheme, l Layout) bool {
	modifiers := ui.list_held_modifiers()
	for which in ['files', 'checks', 'big'] {
		config := match which {
			'files' { files_config(app, theme, l) }
			'checks' { checks_config(app, theme, l) }
			else { big_config(app, theme, l) }
		}
		if step := ui.tree_view_update(config, event, modifiers) {
			app.tree_step(which, step)
			return true
		}
	}
	filter := ui.InputGroupConfig{
		id:        'filter'
		text:      app.query
		clearable: true
	}
	if change := ui.input_group_event(filter, event) {
		match change.kind {
			.change {
				app.query = ui.text(ui.input_group_field_id('filter'))
			}
			.clear {
				app.query = ''
				ui.set_text(ui.input_group_field_id('filter'), '')
			}
			else {}
		}
		return true
	}
	if event.starts_with('delete:') {
		id := event['delete:'.len..]
		app.files = remove_node(app.files, id)
		app.status = 'Deleted ${id}.'
		return true
	}
	if event.starts_with('legacy-') {
		id := event.all_after(':')
		if event.starts_with('legacy-toggle:') {
			app.legacy = app.legacy.map(ui.TreeViewNode{
				...it
				expanded: if it.id == id { !it.expanded } else { it.expanded }
			})
		} else {
			app.legacy = ui.tree_view_apply(app.legacy, ui.TreeViewStep{
				selection: true
				selected:  [id]
			})
		}
		app.status = 'Application-styled tree: ${event}.'
		return true
	}
	return false
}

fn (mut app Gallery) handle(event string) bool {
	theme := ui.component_theme(app.dark)
	l := layout()
	if event == 'theme' {
		app.dark = !app.dark
		return true
	}
	if step := ui.tab_bar_update(page_bar(app, theme, l), event) {
		app.bar_step(page_bar(app, theme, l), step)
		return true
	}
	return if app.page == 'tree' {
		app.handle_tree_page(event, theme, l)
	} else {
		app.handle_tabs_page(event, theme, l)
	}
}

fn (mut app Gallery) settle() {
	ui.refresh()
	if app.scroll_id.len > 0 {
		if app.scroll_horizontal {
			ui.scroll_to_horizontal_offset(app.scroll_id, app.scroll_to)
		} else {
			ui.scroll_to_offset(app.scroll_id, app.scroll_to)
		}
		app.scroll_id = ''
	}
}

fn on_event(event string) {
	mut app := gallery()
	if app.handle(event) {
		app.settle()
	}
}

fn on_key(event ui.KeyEvent) {
	mut app := gallery()
	theme := ui.component_theme(app.dark)
	l := layout()
	if ui.focused_id() == ui.input_group_field_id('filter') {
		return
	}
	match app.focus {
		'files', 'checks', 'big' {
			config := match app.focus {
				'files' { files_config(app, theme, l) }
				'checks' { checks_config(app, theme, l) }
				else { big_config(app, theme, l) }
			}
			step := ui.tree_view_key(config, event) or { return }
			app.tree_step(app.focus, step)
		}
		'side-panel', 'top-panel' {
			panel := if app.focus == 'side-panel' {
				side_panel(app, theme, l)
			} else {
				top_panel(app, theme, l)
			}
			step := ui.tabbed_panel_key(panel, event) or { return }
			app.panel_step(app.focus, step)
		}
		else {
			bars := tab_page_bars(app, theme, l)
			bar := if app.focus == 'pages' {
				page_bar(app, theme, l)
			} else {
				find_bar(bars, app.focus) or { return }
			}
			step := ui.tab_bar_key(bar, event) or { return }
			app.bar_step(bar, step)
		}
	}
	ui.consume_key()
	app.settle()
}

fn on_scroll(id string) {
	mut app := gallery()
	match id {
		ui.tab_bar_scroll_id('docs') {
			app.offsets['docs'] = ui.scroll_horizontal_offset(id)
		}
		ui.tab_bar_scroll_id('many') {
			app.offsets['many'] = ui.scroll_horizontal_offset(id)
		}
		ui.tree_view_scroll_id('files') {
			app.files_offset = ui.scroll_offset(id)
		}
		ui.tree_view_scroll_id('big') {
			app.big_offset = ui.scroll_offset(id)
			next := ui.tree_view_visible_range(big_config(app, ui.component_theme(app.dark),
				layout())) or { return }
			if next.start != app.big_built.start || next.end != app.big_built.end {
				ui.request_refresh()
			}
		}
		else {}
	}
}

fn main() {
	mut app := gallery()
	app.files = initial_files()
	app.checks = initial_checks()
	app.big = initial_big()
	app.legacy = initial_legacy()
	app.files_state = ui.TreeViewState{
		active: 'src/ui/tree_view.v'
		anchor: 'src/ui/tree_view.v'
	}
	app.bars['many'] = ui.TabBarState{
		selected: 'm7'
	}
	app.bars['variant-pill'] = ui.TabBarState{
		selected: 'profile'
		hovered:  'documents'
	}
	app.bars['variant-folder'] = ui.TabBarState{
		selected: 'documents'
		hovered:  'account'
	}
	if os.getenv('GPUI_NAVIGATION2_PAGE') == 'tree' {
		app.page = 'tree'
		app.focus = 'files'
		app.bars['pages'] = ui.TabBarState{
			selected: 'tree'
		}
	}
	app.dark = os.getenv('GPUI_NAVIGATION2_DARK') == '1'
	// Open the overflowing bar scrolled to its selected tab; the offset is
	// taken up when the strip is first laid out.
	start := layout_for(window_width, window_height)
	if many := find_bar(tab_page_bars(app, ui.component_theme(app.dark), start), 'many') {
		if offset := ui.tab_bar_reveal_offset(many, many.state.selected) {
			app.offsets['many'] = offset
			ui.scroll_to_horizontal_offset(ui.tab_bar_scroll_id('many'), offset)
		}
	}
	ui.on_key_event(on_key)
	ui.on_scroll(on_scroll)
	ui.run_window('GPUI Kit tabs and tree', window_width, window_height, build, on_event)
}
