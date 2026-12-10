module main

import ui

const ide_toolbar_height = 46.0
const ide_palette_height = 62.0
const ide_status_height = 24.0
const ide_tab_height = 36.0
const ide_inspector_row_height = 24.0
const ide_inspector_field_height = 22.0

const color_window = u32(0xe5e7eb)
const color_panel = u32(0xf8fafc)
const color_panel_alt = u32(0xf1f5f9)
const color_border = u32(0xcbd5e1)
const color_text = u32(0x172033)
const color_muted = u32(0x64748b)
const color_primary = u32(0x2563eb)
const color_stage = u32(0x334155)

struct IdeLayout {
	frame     ui.Rect
	toolbar   ui.Rect
	palette   ui.Rect
	left      ui.Rect
	navigator ui.Rect
	inspector ui.Rect
	center    ui.Rect
	tabs      ui.Rect
	stage     ui.Rect
	output    ui.Rect
	status    ui.Rect
	form      ui.Rect
	scale     f64
}

fn minimum(value f64, other f64) f64 {
	return if value < other { value } else { other }
}

fn ide_layout(frame ui.Rect, app &IdeApp) IdeLayout {
	left_width := if frame.width >= 1120 { 286.0 } else { 244.0 }
	body_y := ide_toolbar_height + ide_palette_height
	status_y := frame.height - ide_status_height
	body_height := status_y - body_y
	center_x := left_width
	center_width := if frame.width - left_width > 320 {
		frame.width - left_width
	} else {
		320.0
	}
	mut navigator_height := body_height * 0.38
	if navigator_height < 210 {
		navigator_height = body_height / 2
	}
	if navigator_height > 310 {
		navigator_height = 310
	}
	output_height := if app.output_open && body_height > 420 {
		126.0
	} else if app.output_open {
		86.0
	} else {
		0.0
	}
	stage := ui.rect(center_x, body_y, center_width, body_height - ide_tab_height - output_height)
	tabs := ui.rect(center_x, stage.y + stage.height, center_width, ide_tab_height)
	output := ui.rect(center_x, tabs.y + tabs.height, center_width, output_height)
	available_width := stage.width - 54
	adaptive_height := adaptive_toolbar_height(app)
	available_height := stage.height - adaptive_height - 54
	mut scale := minimum(available_width / app.canvas_width(), available_height / app.canvas_height())
	if scale > 1 {
		scale = 1
	}
	if scale < 0.01 {
		scale = 0.01
	}
	form_width := app.canvas_width() * scale
	form_height := app.canvas_height() * scale
	return IdeLayout{
		frame:     frame
		toolbar:   ui.rect(0, 0, frame.width, ide_toolbar_height)
		palette:   ui.rect(0, ide_toolbar_height, frame.width, ide_palette_height)
		left:      ui.rect(0, body_y, left_width, body_height)
		navigator: ui.rect(0, body_y, left_width, navigator_height)
		inspector: ui.rect(0, body_y + navigator_height + 1, left_width, body_height - navigator_height - 1)
		center:    ui.rect(center_x, body_y, center_width, body_height)
		tabs:      tabs
		stage:     stage
		output:    output
		status:    ui.rect(0, status_y, frame.width, ide_status_height)
		form:      ui.rect(stage.x + (stage.width - form_width) / 2, stage.y + adaptive_height + (stage.height - adaptive_height - form_height) / 2, form_width, form_height)
		scale:     scale
	}
}

fn text_style(size f64, color u32, bold bool) ui.TextStyle {
	return ui.TextStyle{
		size:  size
		color: color
		bold:  bold
	}
}

fn panel(id string, frame ui.Rect, background u32, children []ui.Element) ui.Element {
	return ui.view(id, frame, ui.BoxStyle{
		bg: background
	}, children)
}

fn ide_button(id string, title string, frame ui.Rect, active bool) ui.Element {
	return ui.with_tooltip(ui.button(id, title, frame, ui.BoxStyle{
		bg:     if active { color_primary } else { 0xffffff }
		radius: 5
	}, text_style(11, if active { u32(0xffffff) } else { color_text }, active)), title)
}

fn palette_drag_button(id string, title string, frame ui.Rect, active bool) ui.Element {
	element := ui.draggable_view_with_cursor(id, frame, ui.BoxStyle{
		bg:     if active { color_primary } else { 0xffffff }
		radius: 5
	}, ui.cursor_pointing_hand, [
		ui.label('', title, ui.rect(4, 4, frame.width - 8, frame.height - 8), ui.TextStyle{
			size:  11
			color: if active { u32(0xffffff) } else { color_text }
			bold:  active
			align: .center
		}),
	])
	return ui.Element{
		...ui.with_tooltip(element, 'Drag ${title} onto the form, or click to select it')
		accessibility_role:  'button'
		accessibility_label: '${title} component tool'
	}
}

fn toolbar_icon_button(id string, icon string, tooltip string, frame ui.Rect, active bool) ui.Element {
	return ui.Element{
		...ui.with_tooltip(ui.button(id, icon, frame, ui.BoxStyle{
			bg:     if active { color_primary } else { 0xffffff }
			radius: 5
		}, text_style(17, if active { u32(0xffffff) } else { color_text }, false)), tooltip)
		accessibility_role:  'button'
		accessibility_label: tooltip
	}
}

fn source_code_font_family() string {
	$if macos {
		return 'Menlo'
	} $else $if windows {
		return 'Consolas'
	} $else {
		return 'Roboto Mono'
	}
}

fn tiny_button(id string, title string, frame ui.Rect, enabled bool) ui.Element {
	return ui.Element{
		...ui.button(id, title, frame, ui.BoxStyle{
			bg:     0xffffff
			radius: 4
		}, text_style(10, color_text, false))
		enabled: enabled
	}
}

fn build_toolbar(layout IdeLayout, app &IdeApp) ui.Element {
	mut children := []ui.Element{}
	children << ui.label('', 'UI Studio', ui.rect(14, 11, 108, 24), text_style(17, 0xffffff, true))
	children << toolbar_icon_button('new_form', '＋', 'New Form', ui.rect(132, 8, 40, 30), false)
	children << toolbar_icon_button('open_path', '📂', 'Open Form', ui.rect(178, 8, 40, 30), false)
	children << toolbar_icon_button('save_form', '💾', 'Save Form', ui.rect(224, 8, 40, 30), false)
	children << toolbar_icon_button('undo', '↶', 'Undo', ui.rect(276, 8, 40, 30), false)
	children << toolbar_icon_button('redo', '↷', 'Redo', ui.rect(322, 8, 40, 30), false)
	children << toolbar_icon_button('preview', if app.active_tab == 'preview' {
		'■'
	} else {
		'▶'
	}, if app.active_tab == 'preview' { 'Return to Design' } else { 'Run Preview' }, ui.rect(374, 8, 44, 30), app.active_tab == 'preview')
	path_x := 434.0
	path_width := if layout.frame.width - path_x - 124 > 180 {
		layout.frame.width - path_x - 124
	} else {
		180.0
	}
	children << ui.text_field_with_change_and_submit('project_path', 'open_path', 'path/to/form.vml', app.path_input, ui.rect(path_x, 8, path_width, 30), ui.BoxStyle{
		bg:     0xffffff
		radius: 5
	}, text_style(10, color_text, false), ui.keyboard_default)
	children << ide_button('build_project', 'Build', ui.rect(path_x + path_width + 8, 8, 72, 30), false)
	return panel('toolbar', layout.toolbar, 0x172033, children)
}

fn build_palette(layout IdeLayout, app &IdeApp) ui.Element {
	items := [
		['pointer', 'Pointer'],
		['label', 'Label'],
		['button', 'Button'],
		['text_field', 'Text field'],
		['text_area', 'Text area'],
		['checkbox', 'Checkbox'],
		['dropdown', 'Dropdown'],
		['rectangle', 'Rectangle'],
		['image', 'Image'],
		['card', 'Card'],
		['chip', 'Chip'],
		['badge', 'Badge'],
		['fab', 'FAB'],
		['app_bar', 'App bar'],
		['list_tile', 'List tile'],
		['divider', 'Divider'],
		['icon_button', 'Icon btn'],
		['radio', 'Radio'],
		['icon', 'Icon'],
		['spacer', 'Spacer'],
		['alert_dialog', 'Alert'],
		['bottom_sheet', 'Sheet'],
	]
	mut children := [
		ui.label('', 'STANDARD', ui.rect(14, 7, 82, 16), text_style(9, color_muted, true)),
	]
	mut x := 14.0
	for item in items {
		kind := item[0]
		title := item[1]
		width := if kind in ['text_field', 'text_area', 'rectangle', 'checkbox', 'dropdown'] {
			82.0
		} else {
			68.0
		}
		active := if kind == 'pointer' {
			app.armed_kind.len == 0 && app.palette_drag_kind.len == 0
		} else {
			app.armed_kind == kind || app.palette_drag_kind == kind
		}
		frame := ui.rect(x, 26, width, 28)
		children << if kind == 'pointer' {
			ide_button('palette_${kind}', title, frame, active)
		} else {
			palette_drag_button('palette_${kind}', title, frame, active)
		}
		x += width + 6
	}
	children << ui.label('', if app.palette_drag_kind.len > 0 {
		'Drag ${component_title(app.palette_drag_kind)} onto the form'
	} else if app.armed_kind.len > 0 {
		'${component_title(app.armed_kind)} tool selected - click the form'
	} else {
		'Selection tool'
	}, ui.rect(x + 8, 31, layout.frame.width - x - 24, 18), text_style(10, color_muted, false))
	return panel('palette', layout.palette, color_panel_alt, children)
}

fn build_object_tree(layout IdeLayout, app &IdeApp) ui.Element {
	width := layout.navigator.width
	height := layout.navigator.height
	mut children := []ui.Element{}
	children << ui.label('', 'OBJECT TREE', ui.rect(12, 9, 96, 18), text_style(10, color_muted, true))
	children << ui.label('', os_name(app.project_root), ui.rect(112, 9, width - 124, 18), ui.TextStyle{
		size:  9
		color: color_muted
		align: .right
	})
	mut rows := []ui.Element{}
	rows << tiny_button('select_form', '${if app.selected_id == 0 { '> ' } else { '' }}${app.form_name}: Screen', ui.rect(5, 2, width - 20, 28), true)
	for index, component in app.components {
		rows << tiny_button('tree_${component.id}', '${if app.selected_id == component.id {
			'> '
		} else {
			'  '
		}}${component.name}: ${component_tag(component.kind)}', ui.rect(12, 34 + index * 31, width - 27, 27), true)
	}
	tree_y := 34.0
	tree_height := height - tree_y - 72
	children << ui.scroll('object_tree', ui.rect(6, tree_y, width - 12, tree_height), color_panel, rows)
	children << panel('', ui.rect(0, height - 70, width, 1), color_border, [])
	children << tiny_button('project_form', '${if app.dirty { '*' } else { '' }}${display_file_name(app)}', ui.rect(8, height - 64, (width - 22) * 0.58, 26), true)
	children << tiny_button('generate_main', 'main.v +', ui.rect(14 + (width - 22) * 0.58, height - 64, (width - 22) * 0.42, 26), true)
	children << tiny_button('delete_component', 'Delete', ui.rect(8, height - 32, 58, 25), app.selected_id > 0)
	children << tiny_button('duplicate_component', 'Duplicate', ui.rect(72, height - 32, 72, 25), app.selected_id > 0)
	children << tiny_button('bring_front', 'Front', ui.rect(150, height - 32, width - 158, 25), app.selected_id > 0)
	return panel('object_tree_panel', layout.navigator, color_panel, children)
}

fn os_name(path string) string {
	name := path.replace('\\', '/').all_after_last('/')
	return if name.len > 0 { name } else { path }
}

fn display_file_name(app &IdeApp) string {
	if app.file_path.len > 0 {
		return os_name(app.file_path)
	}
	name := os_name(app.path_input)
	return if name.len > 0 { name } else { 'form.vml' }
}

fn inspector_field(id string, label string, value string, y f64, width f64) []ui.Element {
	return [
		ui.label('', label, ui.rect(4, y + 3, 78, 16), text_style(10, color_muted, false)),
		ui.text_field_with_change(id, '', value, ui.rect(86, y, width - 90, ide_inspector_field_height), ui.BoxStyle{
			bg:     0xffffff
			radius: 2
		}, text_style(10, color_text, false), ui.keyboard_default),
	]
}

fn build_form_inspector(width f64, app &IdeApp) []ui.Element {
	mut children := []ui.Element{}
	children << inspector_field('form_property_name', 'Name', app.form_name, 4, width)
	children << inspector_field('form_property_width', 'Width', int(app.form_width).str(), 4 + ide_inspector_row_height, width)
	children << inspector_field('form_property_height', 'Height', int(app.form_height).str(), 4 + ide_inspector_row_height * 2, width)
	children << inspector_field('form_property_background', 'Background', color_hex(app.form_background), 4 + ide_inspector_row_height * 3, width)
	children << ui.label('', 'Select a control or choose one from the palette, then click the form.', ui.rect(4, 4 + ide_inspector_row_height * 4, width - 8, 40), ui.TextStyle{
		size:  10
		color: color_muted
		lines: 3
	})
	return children
}

fn build_component_inspector(width f64, component DesignerComponent) []ui.Element {
	mut children := []ui.Element{}
	children << inspector_field('property_name', 'Name', component.name, 4, width)
	children << inspector_field('property_text', if component.kind == 'image' {
		'Source'
	} else {
		'Text'
	}, component.text, 4 + ide_inspector_row_height, width)
	children << inspector_field('property_x', 'X', int(component.x).str(), 4 + ide_inspector_row_height * 2, width)
	children << inspector_field('property_y', 'Y', int(component.y).str(), 4 + ide_inspector_row_height * 3, width)
	children << inspector_field('property_width', 'Width', int(component.width).str(), 4 + ide_inspector_row_height * 4, width)
	children << inspector_field('property_height', 'Height', int(component.height).str(), 4 + ide_inspector_row_height * 5, width)
	children << inspector_field('property_background', 'Background', color_hex(component.background), 4 + ide_inspector_row_height * 6, width)
	children << inspector_field('property_color', 'Foreground', color_hex(component.color), 4 + ide_inspector_row_height * 7, width)
	children << inspector_field('property_font_size', 'Font size', '${component.font_size:g}', 4 + ide_inspector_row_height * 8, width)
	mut final_row_y := 4 + ide_inspector_row_height * 9
	if component.kind == 'checkbox' {
		children << ui.checkbox('property_checked', 'Checked', component.checked, ui.rect(86, final_row_y, width - 90, ide_inspector_field_height), text_style(10, color_text, false))
		final_row_y += ide_inspector_row_height
	}
	children << ui.label('', 'Type', ui.rect(4, final_row_y + 3, 78, 16), text_style(10, color_muted, false))
	children << ui.label('', component_tag(component.kind), ui.rect(86, final_row_y + 3, width - 90, 16), text_style(10, color_text, true))
	return children
}

fn component_event_property(component DesignerComponent) string {
	return if component.kind in ['text_field', 'text_area', 'dropdown'] {
		'on_change'
	} else {
		'on_tap'
	}
}

fn build_events_inspector(width f64, app &IdeApp) []ui.Element {
	component := app.selected_component() or {
		return [ui.label('', 'Screen has no direct event. Select a control to bind an action id.', ui.rect(4, 4, width - 8, 40), ui.TextStyle{
			size:  10
			color: color_muted
			lines: 3
		})]
	}
	mut children := inspector_field('property_event', component_event_property(component), component.event_handler, 4, width)
	children << ui.label('', 'The generated action id is emitted by run_window. Handle it in main.v.', ui.rect(4, 4 + ide_inspector_row_height, width - 8, 40), ui.TextStyle{
		size:  10
		color: color_muted
		lines: 3
	})
	return children
}

fn build_object_inspector(layout IdeLayout, app &IdeApp) ui.Element {
	width := layout.inspector.width
	mut children := []ui.Element{}
	children << ui.label('', 'OBJECT INSPECTOR', ui.rect(8, 6, width - 16, 16), text_style(10, color_muted, true))
	selection_title := if component := app.selected_component() {
		'${component.name}: ${component_tag(component.kind)}'
	} else {
		'${app.form_name}: Screen'
	}
	children << ui.label('', selection_title, ui.rect(8, 24, width - 16, 18), text_style(11, color_text, true))
	tab_width := (width - 24) / 3
	children << ide_button('inspector_properties', 'Properties', ui.rect(6, 46, tab_width, 24), app.inspector_tab == 'properties')
	children << ide_button('inspector_layout', 'Layout', ui.rect(12 + tab_width, 46, tab_width, 24), app.inspector_tab == 'layout')
	children << ide_button('inspector_events', 'Events', ui.rect(18 + tab_width * 2, 46, tab_width, 24), app.inspector_tab == 'events')
	property_children := if app.inspector_tab == 'layout' {
		build_layout_inspector(width - 12, app)
	} else if app.inspector_tab == 'events' {
		build_events_inspector(width - 12, app)
	} else if component := app.selected_component() {
		build_component_inspector(width - 12, component)
	} else {
		build_form_inspector(width - 12, app)
	}
	children << ui.scroll('property_grid', ui.rect(4, 74, width - 8, layout.inspector.height - 78), color_panel, property_children)
	return panel('object_inspector_panel', layout.inspector, color_panel, children)
}

fn build_tabs(layout IdeLayout, app &IdeApp) ui.Element {
	mut children := []ui.Element{}
	children << ide_button('tab_designer', 'Design', ui.rect(10, 4, 78, 28), app.active_tab == 'designer')
	children << ide_button('tab_source', 'Source', ui.rect(94, 4, 78, 28), app.active_tab == 'source')
	children << ide_button('tab_preview', 'Preview', ui.rect(178, 4, 78, 28), app.active_tab == 'preview')
	info_width := if app.output_open { layout.tabs.width - 282 } else { layout.tabs.width - 366 }
	children << ui.label('', '${app.form_name}  ${int(app.canvas_width())} x ${int(app.canvas_height())}  ${int(layout.scale * 100)}%', ui.rect(270, 9, info_width, 18), text_style(10, color_muted, false))
	if !app.output_open {
		children << tiny_button('toggle_output', 'Messages', ui.rect(layout.tabs.width - 80, 6, 72, 24), true)
	}
	return panel('document_tabs', layout.tabs, color_panel_alt, children)
}

fn palette_drag_preview(layout IdeLayout, app &IdeApp) ui.Element {
	component_width, component_height := component_default_size(app.palette_drag_kind)
	width := component_width * layout.scale
	height := component_height * layout.scale
	valid := app.active_tab == 'designer' && app.palette_drag_x >= layout.form.x
		&& app.palette_drag_x <= layout.form.x + layout.form.width
		&& app.palette_drag_y >= layout.form.y
		&& app.palette_drag_y <= layout.form.y + layout.form.height
	return panel('palette_drag_preview', ui.rect(app.palette_drag_x - width / 2, app.palette_drag_y - height / 2, width, height), if valid {
		u32(0x93c5fd)
	} else {
		u32(0xcbd5e1)
	}, [
		ui.label('', component_title(app.palette_drag_kind), ui.rect(4, 4, width - 8, height - 8), ui.TextStyle{
			size:  10
			color: color_text
			bold:  true
			align: .center
		}),
	])
}

fn grid_children(app &IdeApp, scale f64) []ui.Element {
	mut children := []ui.Element{}
	if !app.show_grid {
		return children
	}
	spacing := designer_grid_size * scale
	mut x := spacing
	for x < app.canvas_width() * scale {
		children << panel('', ui.rect(x, 0, 1, app.canvas_height() * scale), 0xe8edf3, [])
		x += spacing
	}
	mut y := spacing
	for y < app.canvas_height() * scale {
		children << panel('', ui.rect(0, y, app.canvas_width() * scale, 1), 0xe8edf3, [])
		y += spacing
	}
	return children
}

// Keep selection targets in screen pixels when possible, but do not let them
// extend beyond very small controls in a fitted adaptive canvas.
fn selection_outline(width f64, height f64, id int) []ui.Element {
	line_width := minimum(2, width)
	line_height := minimum(2, height)
	marker_width := minimum(7, width)
	marker_height := minimum(7, height)
	handle_width := minimum(9, width)
	handle_height := minimum(9, height)
	mut children := [
		panel('', ui.rect(0, 0, width, line_height), color_primary, []),
		panel('', ui.rect(0, height - line_height, width, line_height), color_primary, []),
		panel('', ui.rect(0, 0, line_width, height), color_primary, []),
		panel('', ui.rect(width - line_width, 0, line_width, height), color_primary, []),
		panel('', ui.rect(0, 0, marker_width, marker_height), color_primary, []),
		panel('', ui.rect(width - marker_width, 0, marker_width, marker_height), color_primary, []),
		panel('', ui.rect(0, height - marker_height, marker_width, marker_height), color_primary, []),
	]
	children << ui.draggable_view_with_cursor('resize_${id}', ui.rect(width - handle_width, height - handle_height, handle_width, handle_height), ui.BoxStyle{
		bg: color_primary
	}, ui.cursor_resize_nwse, [])
	return children
}

// Adaptive stretching can leave a control smaller than its own content insets.
// Clip its child frames instead of passing negative sizes to the renderer or
// replacing the entire control with an empty box.
fn designer_content_frame(frame ui.Rect, width f64, height f64) ui.Rect {
	left := clamp(frame.x, 0, width)
	top := clamp(frame.y, 0, height)
	right := clamp(frame.x + frame.width, left, width)
	bottom := clamp(frame.y + frame.height, top, height)
	return ui.rect(left, top, right - left, bottom - top)
}

fn designer_component(component DesignerComponent, selected bool, scale f64) ui.Element {
	width := component.width * scale
	height := component.height * scale
	mut children := []ui.Element{}
	// Scale the font and all content insets together with the frame. A minimum
	// screen-space font size would overflow short controls when zoomed out.
	font_size := clamp(component.font_size, 8, 32) * scale
	match component.kind {
		'label' {
			children << ui.label('', component.text, ui.rect(4 * scale, 2 * scale, width - 8 * scale, height - 4 * scale), text_style(font_size, component.color, false))
		}
		'button' {
			children << ui.label('', component.text, ui.rect(5 * scale, (height - font_size - 3 * scale) / 2, width - 10 * scale, font_size + 5 * scale), ui.TextStyle{
				size:  font_size
				color: component.color
				align: .center
			})
		}
		'text_field' {
			children << ui.label('', component.text, ui.rect(9 * scale, (height - font_size - 3 * scale) / 2, width - 18 * scale, font_size + 5 * scale), text_style(font_size, 0x94a3b8, false))
		}
		'text_area' {
			children << ui.label('', component.text, ui.rect(9 * scale, 7 * scale, width - 18 * scale, height - 14 * scale), ui.TextStyle{
				size:  font_size
				color: component.color
				lines: 4
			})
		}
		'checkbox' {
			children << panel('', ui.rect(4 * scale, (height - 16 * scale) / 2, 16 * scale, 16 * scale), 0xffffff, [])
			if component.checked {
				children << ui.label('', 'x', ui.rect(5 * scale, (height - 17 * scale) / 2, 15 * scale, 17 * scale), text_style(font_size, color_primary, true))
			}
			children << ui.label('', component.text, ui.rect(26 * scale, (height - font_size - 3 * scale) / 2, width - 30 * scale, font_size + 5 * scale), text_style(font_size, component.color, false))
		}
		'dropdown' {
			children << ui.label('', component.text, ui.rect(9 * scale, (height - font_size - 3 * scale) / 2, width - 32 * scale, font_size + 5 * scale), text_style(font_size, component.color, false))
			children << ui.label('', 'v', ui.rect(width - 24 * scale, (height - font_size - 3 * scale) / 2, 18 * scale, font_size + 5 * scale), ui.TextStyle{
				size:  font_size
				color: color_muted
				align: .center
			})
		}
		'rectangle' {
			children << ui.label('', component.name, ui.rect(6 * scale, 5 * scale, width - 12 * scale, 18 * scale), text_style(9 * scale, color_muted, false))
		}
		'image' {
			children << ui.label('', if component.text.len > 0 {
				os_name(component.text)
			} else {
				'IMAGE'
			}, ui.rect(5 * scale, (height - 18 * scale) / 2, width - 10 * scale, 18 * scale), ui.TextStyle{
				size:  10 * scale
				color: color_muted
				align: .center
				bold:  true
			})
		}
		else {}
	}
	for index, child in children {
		children[index] = ui.Element{
			...child
			frame: designer_content_frame(child.frame, width, height)
		}
	}
	if selected {
		children << selection_outline(width, height, component.id)
	}
	transparent := component.kind in ['label', 'checkbox']
	return ui.draggable_view_with_cursor('cmp_${component.id}', ui.rect(component.x * scale, component.y * scale, width, height), ui.BoxStyle{
		bg:          component.background
		radius:      if component.kind in ['button', 'text_field', 'text_area', 'dropdown', 'rectangle'] {
			5.0 * scale
		} else {
			0
		}
		transparent: transparent
	}, ui.cursor_pointing_hand, children)
}

fn build_designer_form(layout IdeLayout, app &IdeApp) ui.Element {
	mut children := grid_children(app, layout.scale)
	if app.components.len == 0 && layout.form.width > 80 {
		children << ui.label('', 'Choose a control from the palette, then click here to place it.', ui.rect(30, 28, layout.form.width - 60, 28), ui.TextStyle{
			size:  12
			color: 0x94a3b8
			align: .center
		})
	}
	children << adaptive_guide_children(app, layout.scale)
	for raw in app.components {
		component := app.component_for_canvas(raw)
		if component.width <= 0 || component.height <= 0 { continue }
		children << designer_component(component, component.id == app.selected_id, layout.scale)
		if component.layout.hidden {
			children << ui.label('', 'Hidden', ui.rect(component.x * layout.scale, component.y * layout.scale, 54, 16), text_style(9, color_muted, true))
		}
	}
	return ui.clickable_view('form_surface', layout.form, ui.BoxStyle{
		bg: app.form_background
	}, children)
}

fn preview_component(component DesignerComponent, scale f64) ui.Element {
	frame := ui.rect(component.x * scale, component.y * scale, component.width * scale, component.height * scale)
	style := text_style(clamp(component.font_size * scale, 8, 32), component.color, false)
	box := ui.BoxStyle{
		bg:          component.background
		radius:      5 * scale
		transparent: component.kind in ['label', 'checkbox']
	}
	id := 'preview_${component.id}'
	return match component.kind {
		'label' { ui.label(id, component.text, frame, style) }
		'button' { ui.button(id, component.text, frame, box, style) }
		'text_field' {
			ui.text_field(id, component.text, '', frame, box, style, ui.keyboard_default)
		}
		'text_area' { ui.text_area(id, component.text, frame, box, style) }
		'checkbox' { ui.checkbox(id, component.text, component.checked, frame, style) }
		'dropdown' {
			ui.dropdown(id, component.text, ['Option 1', 'Option 2', 'Option 3'], frame, box, style)
		}
		'rectangle' { ui.view(id, frame, box, []) }
		'image' {
			if component.text.len > 0 {
				ui.image(id, component.text, frame)
			} else {
				ui.view(id, frame, box, [ui.label('', 'IMAGE', ui.rect(0, 0, frame.width, frame.height), ui.TextStyle{
					color: color_muted
					size:  10
					align: .center
				})])
			}
		}
		else { ui.view(id, frame, box, []) }
	}
}

fn build_preview_form(layout IdeLayout, app &IdeApp) ui.Element {
	mut children := []ui.Element{}
	for raw in app.components {
		component := app.component_for_canvas(raw)
		if component.layout.hidden || component.width <= 0 || component.height <= 0 { continue }
		children << preview_component(component, layout.scale)
	}
	return panel('preview_form', layout.form, app.form_background, children)
}

fn build_source_editor(layout IdeLayout, app &IdeApp) []ui.Element {
	padding := 10.0
	apply_width := 116.0
	mut editor := ui.text_area('source_editor', app.source_text, ui.rect(layout.stage.x + padding, layout.stage.y + padding, layout.stage.width - padding * 2, layout.stage.height - 54), ui.BoxStyle{
		bg:     0x0f172a
		radius: 5
	}, ui.TextStyle{
		color:       0xe2e8f0
		size:        12
		font_family: source_code_font_family()
	})
	editor = ui.Element{
		...editor
		action_id:   'source_edit'
		emit_change: true
	}
	return [
		panel('source_stage', layout.stage, 0x1e293b, []),
		editor,
		ide_button('apply_source', 'Apply to designer', ui.rect(layout.stage.x + layout.stage.width - apply_width - padding, layout.stage.y + layout.stage.height - 38, apply_width, 28), false),
		ui.label('', 'Edit generated VML, then apply it to return to Design.', ui.rect(layout.stage.x + padding, layout.stage.y + layout.stage.height - 34, layout.stage.width - apply_width - 32, 18), text_style(10, 0xcbd5e1, false)),
	]
}

fn build_output(layout IdeLayout, app &IdeApp) []ui.Element {
	if layout.output.height <= 0 {
		return []ui.Element{}
	}
	mut output := ui.text_area('build_output', app.messages, ui.rect(layout.output.x + 6, layout.output.y + 25, layout.output.width - 12, layout.output.height - 30), ui.BoxStyle{
		bg: 0x0f172a
	}, ui.TextStyle{
		color:       0xcbd5e1
		size:        10
		font_family: 'Roboto Mono'
	})
	output = ui.Element{
		...output
		readonly: true
	}
	return [
		panel('output_panel', layout.output, 0x1e293b, []),
		ui.label('', 'MESSAGES', ui.rect(layout.output.x + 10, layout.output.y + 5, 90, 16), text_style(9, 0x94a3b8, true)),
		tiny_button('toggle_output', 'Hide', ui.rect(layout.output.x + layout.output.width - 48, layout.output.y + 3, 40, 20), true),
		output,
	]
}

fn build_status(layout IdeLayout, app &IdeApp) ui.Element {
	selected := if component := app.selected_component() { component.name } else { app.form_name }
	mut children := [
		ui.label('', app.status, ui.rect(10, 4, layout.status.width - 300, 16), text_style(10, color_text, false)),
		ui.label('', '${selected}   Grid ${if app.show_grid { 'on' } else { 'off' }}   Snap ${if app.snap_to_grid {
			'on'
		} else {
			'off'
		}}', ui.rect(layout.status.width - 286, 4, 276, 16), ui.TextStyle{
			size:  10
			color: color_muted
			align: .right
		}),
	]
	return panel('status_bar', layout.status, 0xe2e8f0, children)
}

fn build_ide(frame ui.Rect, app &IdeApp) ui.Element {
	layout := ide_layout(frame, app)
	mut children := []ui.Element{}
	children << build_toolbar(layout, app)
	children << build_palette(layout, app)
	children << build_object_tree(layout, app)
	children << build_object_inspector(layout, app)
	children << panel('designer_stage', layout.stage, color_stage, [])
	match app.active_tab {
		'source' { children << build_source_editor(layout, app) }
		'preview' { children << build_preview_form(layout, app) }
		else { children << build_designer_form(layout, app) }
	}
	children << build_adaptive_toolbar(layout, app)
	children << build_tabs(layout, app)
	children << build_output(layout, app)
	children << build_status(layout, app)
	if app.palette_drag_kind.len > 0 && app.palette_drag_moved {
		children << palette_drag_preview(layout, app)
	}
	if app.show_debug_overlay {
		children << build_debug_overlay(layout, app)
	}
	return ui.screen(color_window, children)
}

fn build_debug_overlay(layout IdeLayout, app &IdeApp) ui.Element {
	mut children := []ui.Element{}
	scale := layout.scale
	for component in app.components {
		frame := ui.rect(layout.form.x + component.x * scale, layout.form.y + component.y * scale,
			component.width * scale, component.height * scale)
		children << ui.view('debug_${component.id}', frame, ui.BoxStyle{
			transparent:   true
			border_color:  0xef4444
			border_left:   1
			border_top:    1
			border_right:  1
			border_bottom: 1
			radius:        0
		}, [
			ui.label('debug_label_${component.id}', '${component.kind} #${component.id}', ui.rect(2, 2, frame.width - 4, 14), ui.TextStyle{
				color: 0xef4444
				size:  9
			}),
		])
	}
	return ui.view('debug_overlay', layout.form, ui.BoxStyle{ transparent: true }, children)
}
