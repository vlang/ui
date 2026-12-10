module main

import math
import ui

// A gallery of the table components. Two simple tables show the styled Table:
// a header, rows, a footer and a caption, row hover, stripes, column dividers,
// custom cells and clickable rows. Below them a DataTable holds 5,000 people:
// click a header to sort, drag a header divider to resize, tick rows or click
// one to select it, and scroll both ways while the header follows. Only the rows
// in view are built. The keyboard moves the selection (arrows, Page Up/Down,
// Home/End, Space, Cmd/Ctrl+A, Escape).

struct Person {
	id       int
	name     string
	email    string
	role     string
	status   string
	amount   f64
	progress f64
	joined   string
	country  string
}

@[heap]
struct Gallery {
mut:
	dark           bool
	loading        bool
	empty          bool
	striped        bool              = true
	size           ui.ComponentSize = .medium
	people         []Person
	order          []int // Display index to people index.
	position       []int // People index to display index.
	sort_column    int = -1
	sort_direction ui.TableSortDirection
	selected       map[int]bool // By person id.
	active_id      int = -1
	widths         []f64
	drag           ui.TableResizeDrag
	hovered        int = -1
	invoice_hover  int = -1
	team_hover     int = -1
	team_clicked   string
}

const gallery = &Gallery{}

const window_width = 1200
const window_height = 860
const people_count = 5000
const people_id = 'people'

const first_names = ['Ava', 'Liam', 'Mia', 'Noah', 'Zoe', 'Ethan', 'Isla', 'Lucas', 'Aria', 'Mateo',
	'Nora', 'Leo', 'Ivy', 'Hugo', 'Elena', 'Kai', 'Sofia', 'Omar', 'Yuki', 'Ines']
const last_names = ['Smith', 'Garcia', 'Chen', 'Weber', 'Rossi', 'Kowalski', 'Novak', 'Silva',
	'Tanaka', 'Haddad', 'Larsen', 'Dubois', 'Okafor', 'Petrov', 'Nguyen', 'Costa', 'Ivanova', 'Kim',
	'Moreau', 'Singh']
const roles = ['Owner', 'Admin', 'Editor', 'Viewer', 'Viewer', 'Editor']
const statuses = ['Active', 'Active', 'Active', 'Invited', 'Suspended']
const countries = ['Australia', 'Brazil', 'Canada', 'France', 'Germany', 'India', 'Japan', 'Kenya',
	'Mexico', 'Norway', 'Spain', 'Vietnam']

// The data table's columns at their starting widths; the gallery keeps the
// widths the user drags them to.
fn people_columns() []ui.TableColumn {
	return [
		ui.TableColumn{
			key:       'id'
			title:     'ID'
			width:     72
			min_width: 56
			align:     .right
			sortable:  true
		},
		ui.TableColumn{
			key:      'name'
			title:    'Name'
			width:    180
			sortable: true
		},
		ui.TableColumn{
			key:   'email'
			title: 'Email'
			width: 250
		},
		ui.TableColumn{
			key:      'role'
			title:    'Role'
			width:    100
			sortable: true
		},
		ui.TableColumn{
			key:       'status'
			title:     'Status'
			width:     112
			min_width: 96
			sortable:  true
		},
		ui.TableColumn{
			key:      'amount'
			title:    'Amount'
			width:    120
			align:    .right
			sortable: true
		},
		ui.TableColumn{
			key:      'progress'
			title:    'Progress'
			width:    150
			sortable: true
		},
		ui.TableColumn{
			key:      'joined'
			title:    'Joined'
			width:    110
			sortable: true
		},
		ui.TableColumn{
			key:      'country'
			title:    'Country'
			width:    130
			sortable: true
		},
	]
}

fn make_people() []Person {
	mut people := []Person{cap: people_count}
	mut seed := u32(20261017)
	for i in 0 .. people_count {
		seed = seed * 1664525 + 1013904223
		a := int(seed >> 8)
		first := first_names[a % first_names.len]
		last := last_names[(a / 20) % last_names.len]
		people << Person{
			id:       i + 1
			name:     '${first} ${last}'
			email:    '${first.to_lower()}.${last.to_lower()}${i + 1}@example.com'
			role:     roles[(a / 400) % roles.len]
			status:   statuses[(a / 2400) % statuses.len]
			amount:   f64((a / 7) % 500000) / 100
			progress: f64((a / 13) % 101)
			joined:   '20${19 + (a / 31) % 7}-${pad2(1 + (a / 17) % 12)}-${pad2(1 + (a / 23) % 28)}'
			country:  countries[(a / 29) % countries.len]
		}
	}
	return people
}

fn pad2(value int) string {
	return if value < 10 { '0${value}' } else { value.str() }
}

// money formats 1234.5 as $1,234.50.
fn money(value f64) string {
	cents := i64(math.round(value * 100))
	whole := cents / 100
	mut digits := whole.str()
	mut grouped := ''
	for digits.len > 3 {
		grouped = ',' + digits[digits.len - 3..] + grouped
		digits = digits[..digits.len - 3]
	}
	return '$' + digits + grouped + '.' + pad2(int(cents % 100))
}

fn count_text(value int) string {
	return if value >= 1000 { '${value / 1000},${value % 1000:03}' } else { value.str() }
}

fn init_gallery() {
	mut state := unsafe { gallery }
	state.people = make_people()
	state.widths = people_columns().map(it.width)
	resort(mut state)
}

// resort recomputes the display order with the stable sort helpers.
fn resort(mut state Gallery) {
	direction := if state.sort_column < 0 {
		ui.TableSortDirection.none
	} else {
		state.sort_direction
	}
	people := state.people
	state.order = match state.sort_column {
		0 { ui.table_sort_order_numbers(people.map(f64(it.id)), direction) }
		1 { ui.table_sort_order_text(people.map(it.name), direction) }
		3 { ui.table_sort_order_text(people.map(it.role), direction) }
		4 { ui.table_sort_order_text(people.map(it.status), direction) }
		5 { ui.table_sort_order_numbers(people.map(it.amount), direction) }
		6 { ui.table_sort_order_numbers(people.map(it.progress), direction) }
		7 { ui.table_sort_order_text(people.map(it.joined), direction) }
		8 { ui.table_sort_order_text(people.map(it.country), direction) }
		else { ui.table_sort_order_text([]string{len: people.len}, .none) }
	}
	state.position = []int{len: people.len}
	for display, index in state.order {
		state.position[index] = display
	}
}

fn mix(a u32, b u32, t f64) u32 {
	mut out := u32(0)
	for shift in [u32(16), 8, 0] {
		from := f64((a >> shift) & 0xff)
		to := f64((b >> shift) & 0xff)
		out |= u32(math.round(from + (to - from) * t)) << shift
	}
	return out
}

// pill is a status badge drawn into a cell's content box.
fn pill(text string, tone ui.ComponentTone, box_height f64, size f64, theme ui.ComponentTheme) ui.Element {
	tone_color, _ := theme.colors(tone)
	color := if tone == .neutral { theme.muted_foreground } else { tone_color }
	height := math.min(box_height - 8, size + 8)
	width := f64(text.len) * size * 0.62 + 16
	return ui.view('', ui.rect(0, (box_height - height) / 2, width, height), ui.BoxStyle{
		bg:     mix(theme.background, color, if theme.background == 0xffffff { 0.14 } else { 0.28 })
		radius: height / 2
	}, [
		ui.label('', text, ui.rect(0, 0, width, height), ui.TextStyle{
			color: if theme.background == 0xffffff {
				mix(color, theme.foreground, 0.35)
			} else {
				color
			}
			size:  size - 1
			align: .center
		}),
	])
}

fn status_tone(status string) ui.ComponentTone {
	return match status {
		'Active', 'Paid' { .success }
		'Invited', 'Pending' { .warning }
		'Suspended', 'Unpaid' { .danger }
		else { .neutral }
	}
}

// progress_bar is a thin bar and a percentage, drawn into a cell's content box.
fn progress_bar(value f64, width f64, box_height f64, size f64, theme ui.ComponentTheme) ui.Element {
	track := math.max(0.0, width - 40)
	y := (box_height - 6) / 2
	return ui.view('', ui.rect(0, 0, width, box_height), ui.BoxStyle{ transparent: true }, [
		ui.view('', ui.rect(0, y, track, 6), ui.BoxStyle{
			bg:     theme.muted
			radius: 3
		}, [
			ui.view('', ui.rect(0, 0, track * value / 100, 6), ui.BoxStyle{
				bg:     theme.primary
				radius: 3
			}, []ui.Element{}),
		]),
		ui.label('', '${int(value)}%', ui.rect(track, 0, 40, box_height), ui.TextStyle{
			color: theme.muted_foreground
			size:  size - 1
			align: .right
		}),
	])
}

// person_row builds the row shown at a display index. The data table calls it
// only for the rows in view.
fn person_row(index int) ui.TableRow {
	state := unsafe { gallery }
	person := state.people[state.order[index]]
	theme := ui.component_theme(state.dark)
	metrics := ui.table_metrics(state.size)
	box_height := metrics.row_height
	progress_width := state.widths[6] - 2 * metrics.padding
	return ui.TableRow{
		key:      person.id.str()
		selected: person.id in state.selected
		enabled:  person.status != 'Suspended' || person.id % 7 != 0
		cells:    [
			ui.TableCell{
				text:  person.id.str()
				color: theme.muted_foreground
			},
			ui.TableCell{
				text: person.name
			},
			ui.TableCell{
				text: person.email
			},
			ui.TableCell{
				text: person.role
				bold: person.role == 'Owner'
			},
			ui.TableCell{
				text:    person.status
				content: [pill(person.status, status_tone(person.status), box_height, metrics.font_size,
					theme)]
			},
			ui.TableCell{
				text: money(person.amount)
			},
			ui.TableCell{
				content: [progress_bar(person.progress, progress_width, box_height, metrics.font_size,
					theme)]
			},
			ui.TableCell{
				text: person.joined
			},
			ui.TableCell{
				text: person.country
			},
		]
	}
}

fn people_config(state &Gallery) ui.DataTableConfig {
	body := ui.data_table_body_id(people_id)
	base := people_columns()
	mut columns := []ui.TableColumn{cap: base.len}
	for i, column in base {
		columns << ui.TableColumn{
			...column
			width: state.widths[i]
		}
	}
	count := if state.empty { 0 } else { state.people.len }
	mut total := 0.0
	mut progress := 0.0
	for person in state.people {
		total += person.amount
		progress += person.progress
	}
	total_millions := total / 1e6
	range := ui.data_table_layout(ui.DataTableConfig{
		frame:     people_frame()
		columns:   columns
		row_count: count
		selection: .multiple
		scroll_y:  ui.scroll_offset(body)
		size:      state.size
		overscan:  0
	}).rows
	sorted := if state.sort_column >= 0 && state.sort_direction != .none {
		' · sorted by ${base[state.sort_column].title.to_lower()}, ${state.sort_direction}'
	} else {
		''
	}
	return ui.DataTableConfig{
		id:             people_id
		frame:          people_frame()
		columns:        columns
		row_count:      count
		row:            person_row
		footer:         if state.empty {
			[]ui.TableRow{}
		} else {
			[
				ui.TableRow{
					cells: [ui.TableCell{}, ui.TableCell{
						text: '${count_text(count)} people'
						bold: true
					}, ui.TableCell{}, ui.TableCell{}, ui.TableCell{}, ui.TableCell{
						text: '$${total_millions:.2f}M'
						bold: true
					}, ui.TableCell{
						text: 'average ${int(progress / f64(state.people.len))}%'
					}]
				},
			]
		}
		caption:        if state.loading {
			'Loading…'
		} else if count == 0 {
			'Nothing to show'
		} else {
			'Rows ${count_text(range.start + 1)}–${count_text(range.end)} of ${count_text(count)} on screen · ${count_text(state.selected.len)} selected${sorted}'
		}
		scroll_x:       ui.scroll_horizontal_offset(body)
		scroll_y:       ui.scroll_offset(body)
		sort_column:    state.sort_column
		sort_direction: state.sort_direction
		selection:      .multiple
		selected_count: if state.empty { 0 } else { state.selected.len }
		active_row:     if state.active_id > 0 { state.position[state.active_id - 1] } else { -1 }
		resize_drag:    state.drag
		hovered_row:    state.hovered
		loading:        state.loading
		striped:        state.striped
		empty_text:     'No people match'
		size:           state.size
		theme:          ui.component_theme(state.dark)
	}
}

fn people_frame() ui.Rect {
	return ui.rect(24, 396, window_width - 48, 440)
}

// sized gives a simple table the height its rows, footer and caption take.
fn sized(config ui.TableConfig) ui.TableConfig {
	return ui.TableConfig{
		...config
		frame: ui.rect(config.frame.x, config.frame.y, config.frame.width, ui.table_height(config))
	}
}

fn invoices_config(state &Gallery) ui.TableConfig {
	return sized(ui.TableConfig{
		id:          'invoices'
		frame:       ui.rect(24, 92, 560, 0)
		columns:     [
			ui.TableColumn{
				title: 'Invoice'
				width: 100
			},
			ui.TableColumn{
				title: 'Status'
			},
			ui.TableColumn{
				title: 'Method'
			},
			ui.TableColumn{
				title: 'Amount'
				width: 110
				align: .right
			},
		]
		rows:        if state.empty {
			[]ui.TableRow{}
		} else {
			[
				ui.table_text_row(['INV001', 'Paid', 'Credit card', '$250.00']),
				ui.table_text_row(['INV002', 'Pending', 'PayPal', '$150.00']),
				ui.table_text_row(['INV003', 'Unpaid', 'Bank transfer', '$350.00']),
				ui.table_text_row(['INV004', 'Paid', 'Credit card', '$450.00']),
				ui.table_text_row(['INV005', 'Paid', 'PayPal', '$550.00']),
			]
		}
		footer:      [
			ui.TableRow{
				cells: [ui.TableCell{
					text: 'Total'
					bold: true
				}, ui.TableCell{}, ui.TableCell{}, ui.TableCell{
					text: if state.empty { '$0.00' } else { '$1,750.00' }
					bold: true
				}]
			},
		]
		caption:     'A list of your recent invoices.'
		hoverable:   true
		hovered_row: state.invoice_hover
		empty_text:  'No invoices yet'
		theme:       ui.component_theme(state.dark)
	})
}

struct Member {
	name      string
	role      string
	email     string
	last_seen string
}

const members = [
	Member{'Olivia Martin', 'Owner', 'olivia@example.com', 'now'},
	Member{'Jackson Lee', 'Admin', 'jackson@example.com', '5 min ago'},
	Member{'Isabella Nguyen', 'Editor', 'isabella@example.com', '2 h ago'},
	Member{'William Kim', 'Viewer', 'will@example.com', 'yesterday'},
	Member{'Sofia Davis', 'Editor', 'sofia@example.com', '3 days ago'},
]

fn team_config(state &Gallery) ui.TableConfig {
	theme := ui.component_theme(state.dark)
	metrics := ui.table_metrics(.small)
	mut rows := []ui.TableRow{}
	for member in members {
		avatar := ui.avatar(
			frame: ui.rect(0, (metrics.row_height - 26) / 2, 26, 26)
			name:  member.name
			theme: theme
		) or { panic(err) }
		rows << ui.TableRow{
			key:   member.email
			cells: [
				ui.TableCell{
					text:    member.name
					content: [avatar, ui.label('', member.name, ui.rect(34, 0, 150, metrics.row_height),
						ui.TextStyle{
							color: theme.foreground
							size:  metrics.font_size
						})]
				},
				ui.TableCell{
					text:    member.role
					content: [pill(member.role, if member.role == 'Owner' {
						ui.ComponentTone.primary
					} else {
						ui.ComponentTone.neutral
					}, metrics.row_height, metrics.font_size, theme)]
				},
				ui.TableCell{
					text: member.email
				},
				ui.TableCell{
					text:  member.last_seen
					color: theme.muted_foreground
				},
			]
		}
	}
	return sized(ui.TableConfig{
		id:              'team'
		frame:           ui.rect(616, 92, 560, 0)
		columns:         [
			ui.TableColumn{
				title: 'Member'
				flex:  2
			},
			ui.TableColumn{
				title: 'Role'
				width: 90
			},
			ui.TableColumn{
				title: 'Email'
				flex:  2
			},
			ui.TableColumn{
				title: 'Last seen'
				width: 96
				align: .right
			},
		]
		rows:            rows
		caption:         if state.team_clicked.len > 0 {
			'Clicked ${state.team_clicked}'
		} else {
			'Rows are buttons here: click one.'
		}
		striped:         true
		column_dividers: true
		hoverable:       true
		hovered_row:     state.team_hover
		clickable_rows:  true
		size:            .small
		theme:           theme
	})
}

fn section_title(text string, x f64, y f64, theme ui.ComponentTheme) ui.Element {
	return ui.label('', text, ui.rect(x, y, 560, 24), ui.TextStyle{
		color: theme.foreground
		size:  16
		bold:  true
	})
}

fn note(text string, frame ui.Rect, theme ui.ComponentTheme) ui.Element {
	return ui.label('', text, frame, ui.TextStyle{
		color: theme.muted_foreground
		size:  12
	})
}

fn toolbar_button(id string, text string, x f64, width f64, theme ui.ComponentTheme, active bool) ui.Element {
	return ui.button(id, text, ui.rect(x, 18, width, 28), ui.BoxStyle{
		bg:     if active { theme.primary } else { theme.muted }
		radius: 6
	}, ui.TextStyle{
		color: if active { theme.primary_foreground } else { theme.foreground }
		size:  13
		align: .center
	})
}

fn build() ui.Element {
	state := unsafe { gallery }
	theme := ui.component_theme(state.dark)
	size_name := match state.size {
		.small { 'Small' }
		.medium { 'Medium' }
		.large { 'Large' }
	}
	mut children := [
		ui.label('', 'Table components', ui.rect(24, 18, 300, 28), ui.TextStyle{
			color: theme.foreground
			size:  20
			bold:  true
		}),
		toolbar_button('striped', 'Striped', 640, 80, theme, state.striped),
		toolbar_button('size', 'Size: ${size_name}', 726, 110, theme, false),
		toolbar_button('loading', 'Loading', 842, 80, theme, state.loading),
		toolbar_button('empty', 'Empty', 928, 80, theme, state.empty),
		toolbar_button('theme', 'Dark theme', 1014, 100, theme, state.dark),
		section_title('Table', 24, 60, theme),
		note('Header, footer, caption and row hover', ui.rect(80, 64, 400, 18), theme),
		section_title('Small, striped, dividers, custom cells', 616, 60, theme),
		ui.table(invoices_config(state)) or { panic(err) },
		ui.table(team_config(state)) or { panic(err) },
		section_title('Data table: ${count_text(state.people.len)} rows', 24, 366, theme),
		note('Sort: click a header · resize: drag a divider · keys: arrows, Page Up/Down, Home/End, Space, Cmd+A, Esc',
			ui.rect(260, 370, 916, 18), theme),
		ui.data_table(people_config(state)) or { panic(err) },
	]
	return ui.screen(theme.background, children)
}

fn apply_people(mut state Gallery, event ui.DataTableEvent) {
	match event.kind {
		.sort {
			state.sort_column = if event.direction == .none { -1 } else { event.column }
			state.sort_direction = event.direction
			resort(mut state)
		}
		.select_row {
			id := state.people[state.order[event.row]].id
			state.selected = {
				id: true
			}
			state.active_id = id
		}
		.toggle_row {
			id := state.people[state.order[event.row]].id
			if event.checked {
				state.selected[id] = true
			} else {
				state.selected.delete(id)
			}
			state.active_id = id
		}
		.select_all {
			state.selected = map[int]bool{}
			if event.checked {
				for person in state.people {
					state.selected[person.id] = true
				}
			}
		}
		.clear_selection {
			state.selected = map[int]bool{}
		}
		.hover_row {
			state.hovered = event.row
		}
		.resize_start {
			state.drag = event.drag
		}
		.resize {
			state.widths = event.widths
		}
		.resize_end {
			state.widths = event.widths
			state.drag = ui.TableResizeDrag{}
		}
	}
}

fn on_event(event string) {
	mut state := unsafe { gallery }
	match event {
		'theme' {
			state.dark = !state.dark
		}
		'loading' {
			state.loading = !state.loading
		}
		'empty' {
			state.empty = !state.empty
			state.hovered = -1
			state.invoice_hover = -1
		}
		'striped' {
			state.striped = !state.striped
		}
		'size' {
			state.size = match state.size {
				.small { .medium }
				.medium { .large }
				.large { .small }
			}
		}
		else {
			if e := ui.data_table_event(people_config(state), event) {
				apply_people(mut state, e)
			} else if e := ui.table_event(invoices_config(state), event) {
				state.invoice_hover = e.row
			} else if e := ui.table_event(team_config(state), event) {
				if e.kind == .hover_row {
					state.team_hover = e.row
				} else {
					state.team_clicked = members[e.row].name
				}
			} else {
				return
			}
		}
	}
	ui.refresh()
}

fn on_key_event(event ui.KeyEvent) {
	mut state := unsafe { gallery }
	config := people_config(state)
	e := ui.data_table_event_from_key(config, event) or { return }
	ui.consume_key()
	apply_people(mut state, e)
	if e.kind in [.select_row, .toggle_row] {
		if offset := ui.data_table_scroll_to_row(config, e.row) {
			ui.scroll_to_offset(ui.data_table_body_id(people_id), offset)
		}
	}
	ui.refresh()
}

fn on_scroll(id string) {
	// The rows built follow the body's offset, so a scroll rebuilds. A scroll can
	// be reported while a build is being put on screen, so ask for the rebuild
	// rather than running it here. (The custom renderer rebuilds every frame.)
	if id == ui.data_table_body_id(people_id) {
		ui.request_refresh()
	}
}

fn main() {
	init_gallery()
	ui.on_key_event(on_key_event)
	ui.on_scroll(on_scroll)
	ui.run_window('UI Table Components', window_width, window_height, build, on_event)
}
