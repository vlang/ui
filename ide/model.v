module main

import math
import os
import strconv
import ui

const default_form_width = 760.0
const default_form_height = 520.0
const designer_grid_size = 8.0

pub struct DesignerComponent {
pub mut:
	id            int
	kind          string
	name          string
	text          string
	x             f64
	y             f64
	width         f64
	height        f64
	background    u32
	color         u32 = 0x172033
	font_size     f64 = 14
	checked       bool
	event_handler string
	layout        ui.AdaptiveLayout
	variations    []ui.AdaptiveLayoutVariation
}

struct IdeSnapshot {
	components        []DesignerComponent
	selected_id       int
	next_id           int
	form_name         string
	form_width        f64
	form_height       f64
	form_background   u32
	adaptive          bool
	breakpoint_width  f64 = 600
	breakpoint_height f64 = 600
}

@[heap]
pub struct IdeApp {
pub mut:
	adaptive           bool
	breakpoint_width   f64 = 600
	breakpoint_height  f64 = 600
	preview_width      f64
	preview_height     f64
	edit_width_class   ui.AdaptiveSizeClass
	edit_height_class  ui.AdaptiveSizeClass
	show_layout_guides bool = true
	components         []DesignerComponent
	selected_id        int
	next_id            int    = 1
	form_name          string = 'Form1'
	form_width         f64    = default_form_width
	form_height        f64    = default_form_height
	form_background    u32    = 0xf8fafc
	project_root       string
	file_path          string
	path_input         string
	active_tab         string = 'designer'
	inspector_tab      string = 'properties'
	armed_kind         string
	source_text        string
	source_modified    bool
	dirty              bool
	show_grid          bool = true
	snap_to_grid       bool = true
	show_debug_overlay bool
	output_open        bool   = true
	status             string = 'Choose a component, then click the form to place it.'
	messages           string
mut:
	undo_stack         []IdeSnapshot
	redo_stack         []IdeSnapshot
	drag_component_id  int = -1
	drag_mode          string
	drag_grab_x        f64
	drag_grab_y        f64
	drag_checkpointed  bool
	palette_drag_kind  string
	palette_drag_x     f64
	palette_drag_y     f64
	palette_drag_moved bool
}

fn new_ide_app(root string) IdeApp {
	real_root := os.real_path(root)
	mut app := IdeApp{
		project_root: real_root
		path_input:   os.join_path(real_root, 'form.vml')
	}
	app.sync_source()
	app.log('Ready. The form is 760 x 520 logical pixels.')
	return app
}

fn (app &IdeApp) snapshot() IdeSnapshot {
	return IdeSnapshot{
		adaptive:          app.adaptive
		breakpoint_width:  app.breakpoint_width
		breakpoint_height: app.breakpoint_height
		components:        clone_designer_components(app.components)
		selected_id:       app.selected_id
		next_id:           app.next_id
		form_name:         app.form_name
		form_width:        app.form_width
		form_height:       app.form_height
		form_background:   app.form_background
	}
}

fn (mut app IdeApp) restore(snapshot IdeSnapshot) {
	app.components = clone_designer_components(snapshot.components)
	app.selected_id = snapshot.selected_id
	app.next_id = snapshot.next_id
	app.adaptive = snapshot.adaptive
	app.breakpoint_width = snapshot.breakpoint_width
	app.breakpoint_height = snapshot.breakpoint_height
	if !app.adaptive { app.reset_adaptive_preview() }
	app.form_name = snapshot.form_name
	app.form_width = snapshot.form_width
	app.form_height = snapshot.form_height
	app.form_background = snapshot.form_background
	app.sync_source()
	app.dirty = true
}

fn (mut app IdeApp) checkpoint() {
	app.undo_stack << app.snapshot()
	if app.undo_stack.len > 100 {
		app.undo_stack.delete(0)
	}
	app.redo_stack = []IdeSnapshot{}
}

fn (mut app IdeApp) undo() {
	if app.undo_stack.len == 0 {
		app.status = 'Nothing to undo.'
		return
	}
	app.redo_stack << app.snapshot()
	previous := app.undo_stack.last()
	app.undo_stack.delete_last()
	app.restore(previous)
	app.status = 'Undid the last designer change.'
	app.log(app.status)
}

fn (mut app IdeApp) redo() {
	if app.redo_stack.len == 0 {
		app.status = 'Nothing to redo.'
		return
	}
	app.undo_stack << app.snapshot()
	next := app.redo_stack.last()
	app.redo_stack.delete_last()
	app.restore(next)
	app.status = 'Redid the designer change.'
	app.log(app.status)
}

fn (mut app IdeApp) log(message string) {
	line := '> ${message}'
	app.messages = if app.messages.len == 0 { line } else { '${app.messages}\n${line}' }
	lines := app.messages.split_into_lines()
	if lines.len > 80 {
		app.messages = lines[lines.len - 80..].join('\n')
	}
}

fn component_title(kind string) string {
	return match kind {
		'label' { 'Label' }
		'button' { 'Button' }
		'text_field' { 'Text field' }
		'text_area' { 'Text area' }
		'checkbox' { 'Checkbox' }
		'dropdown' { 'Dropdown' }
		'rectangle' { 'Rectangle' }
		'image' { 'Image' }
		'card' { 'Card' }
		'divider' { 'Divider' }
		'chip' { 'Chip' }
		'badge' { 'Badge' }
		'fab' { 'Floating action button' }
		'app_bar' { 'App bar' }
		'scaffold' { 'Scaffold' }
		'bottom_nav' { 'Bottom navigation bar' }
		'drawer' { 'Drawer' }
		'snackbar' { 'Snack bar' }
		'list_tile' { 'List tile' }
		'icon_button' { 'Icon button' }
		'radio' { 'Radio' }
		'icon' { 'Icon' }
		'spacer' { 'Spacer' }
		'alert_dialog' { 'Alert dialog' }
		'bottom_sheet' { 'Bottom sheet' }
		else { kind }
	}
}

fn component_tag(kind string) string {
	return match kind {
		'label' { 'Label' }
		'button' { 'Button' }
		'text_field' { 'TextField' }
		'text_area' { 'TextArea' }
		'checkbox' { 'Checkbox' }
		'dropdown' { 'Dropdown' }
		'rectangle' { 'Rectangle' }
		'image' { 'Image' }
		'card' { 'Card' }
		'divider' { 'Divider' }
		'chip' { 'Chip' }
		'badge' { 'Badge' }
		'fab' { 'FloatingActionButton' }
		'app_bar' { 'AppBar' }
		'scaffold' { 'Scaffold' }
		'bottom_nav' { 'BottomNavigationBar' }
		'drawer' { 'Drawer' }
		'snackbar' { 'SnackBar' }
		'list_tile' { 'ListTile' }
		'icon_button' { 'IconButton' }
		'radio' { 'Radio' }
		'icon' { 'Icon' }
		'spacer' { 'Spacer' }
		'alert_dialog' { 'AlertDialog' }
		'bottom_sheet' { 'BottomSheet' }
		else { '' }
	}
}

fn tag_component_kind(tag string) string {
	return match tag {
		'Label' { 'label' }
		'Button' { 'button' }
		'TextField' { 'text_field' }
		'TextArea' { 'text_area' }
		'Checkbox' { 'checkbox' }
		'Dropdown' { 'dropdown' }
		'Rectangle', 'View' { 'rectangle' }
		'Image' { 'image' }
		'Card' { 'card' }
		'Divider' { 'divider' }
		'Chip' { 'chip' }
		'Badge' { 'badge' }
		'FloatingActionButton' { 'fab' }
		'AppBar' { 'app_bar' }
		'Scaffold' { 'scaffold' }
		'BottomNavigationBar' { 'bottom_nav' }
		'Drawer' { 'drawer' }
		'SnackBar' { 'snackbar' }
		'ListTile' { 'list_tile' }
		'IconButton' { 'icon_button' }
		'Radio' { 'radio' }
		'Icon' { 'icon' }
		'Spacer' { 'spacer' }
		'AlertDialog' { 'alert_dialog' }
		'BottomSheet' { 'bottom_sheet' }
		else { '' }
	}
}

fn component_default_size(kind string) (f64, f64) {
	return match kind {
		'label' { 120.0, 26.0 }
		'button' { 112.0, 36.0 }
		'text_field' { 190.0, 36.0 }
		'text_area' { 240.0, 108.0 }
		'checkbox' { 150.0, 30.0 }
		'dropdown' { 170.0, 36.0 }
		'rectangle' { 160.0, 100.0 }
		'image' { 120.0, 100.0 }
		'card' { 220.0, 140.0 }
		'divider' { 200.0, 8.0 }
		'chip' { 96.0, 32.0 }
		'badge' { 44.0, 22.0 }
		'fab' { 56.0, 56.0 }
		'app_bar' { 320.0, 56.0 }
		'scaffold' { 320.0, 420.0 }
		'bottom_nav' { 320.0, 56.0 }
		'drawer' { 240.0, 320.0 }
		'snackbar' { 300.0, 48.0 }
		'list_tile' { 260.0, 64.0 }
		'icon_button' { 40.0, 40.0 }
		'radio' { 140.0, 30.0 }
		'icon' { 32.0, 32.0 }
		'spacer' { 40.0, 40.0 }
		'alert_dialog' { 320.0, 180.0 }
		'bottom_sheet' { 320.0, 240.0 }
		else { 120.0, 36.0 }
	}
}

fn component_default_background(kind string) u32 {
	return match kind {
		'button' { u32(0x2563eb) }
		'text_field', 'text_area', 'dropdown' { u32(0xffffff) }
		'rectangle' { u32(0xdbeafe) }
		'image' { u32(0xe2e8f0) }
		'card' { u32(0xffffff) }
		'chip' { u32(0xe2e8f0) }
		'badge' { u32(0xef4444) }
		'fab' { u32(0x2563eb) }
		'app_bar' { u32(0x2563eb) }
		'scaffold' { u32(0xf8fafc) }
		'bottom_nav' { u32(0xffffff) }
		'drawer' { u32(0xffffff) }
		'snackbar' { u32(0x323232) }
		'list_tile' { u32(0xffffff) }
		'icon_button' { u32(0xffffff) }
		'radio' { u32(0xffffff) }
		'alert_dialog' { u32(0xffffff) }
		'bottom_sheet' { u32(0xffffff) }
		else { u32(0xffffff) }
	}
}

fn component_default_text(kind string, ordinal int) string {
	return match kind {
		'label' { 'Label ${ordinal}' }
		'button' { 'Button ${ordinal}' }
		'text_field' { 'Text field ${ordinal}' }
		'text_area' { 'Text area ${ordinal}' }
		'checkbox' { 'Checkbox ${ordinal}' }
		'dropdown' { 'Option 1' }
		'rectangle' { '' }
		'image' { '' }
		'chip' { 'Chip ${ordinal}' }
		'badge' { '${ordinal}' }
		'fab' { '+' }
		'app_bar' { 'App bar' }
		'list_tile' { 'List tile ${ordinal}' }
		'icon_button' { '+' }
		'radio' { 'Radio ${ordinal}' }
		'icon' { '★' }
		'alert_dialog' { 'Alert' }
		else { component_title(kind) }
	}
}

fn component_name_prefix(kind string) string {
	return match kind {
		'text_field' { 'text_field' }
		'text_area' { 'text_area' }
		else { kind }
	}
}

fn (app &IdeApp) component_ordinal(kind string) int {
	mut count := 1
	for component in app.components {
		if component.kind == kind {
			count++
		}
	}
	return count
}

fn (app &IdeApp) find_component_index(id int) int {
	for index, component in app.components {
		if component.id == id {
			return index
		}
	}
	return -1
}

fn (app &IdeApp) selected_component() ?DesignerComponent {
	index := app.find_component_index(app.selected_id)
	if index < 0 {
		return none
	}
	return app.component_for_canvas(app.components[index])
}

fn (app &IdeApp) inspector_property_ids() []string {
	if app.inspector_tab == 'layout' {
		if !app.adaptive { return []string{} }
		return if app.selected_id == 0 {
			['layout_breakpoint_width', 'layout_breakpoint_height']
		} else {
			['layout_min_width', 'layout_max_width', 'layout_min_height', 'layout_max_height']
		}
	}
	if app.inspector_tab == 'events' {
		return if app.selected_id > 0 { ['property_event'] } else { []string{} }
	}
	if app.selected_id == 0 {
		return [
			'form_property_name',
			'form_property_width',
			'form_property_height',
			'form_property_background',
		]
	}
	return [
		'property_name',
		'property_text',
		'property_x',
		'property_y',
		'property_width',
		'property_height',
		'property_background',
		'property_color',
		'property_font_size',
	]
}

fn (app &IdeApp) adjacent_inspector_property_id(current string, reverse bool) ?string {
	ids := app.inspector_property_ids()
	current_index := ids.index(current)
	if current_index < 0 || ids.len == 0 {
		return none
	}
	next_index := if reverse {
		if current_index == 0 { ids.len - 1 } else { current_index - 1 }
	} else {
		(current_index + 1) % ids.len
	}
	return ids[next_index]
}

fn (app &IdeApp) unique_component_name(kind string) string {
	prefix := component_name_prefix(kind)
	mut ordinal := 1
	for {
		candidate := '${prefix}${ordinal}'
		mut used := false
		for component in app.components {
			if component.name == candidate {
				used = true
				break
			}
		}
		if !used {
			return candidate
		}
		ordinal++
	}
	return '${prefix}${app.next_id}'
}

fn clamp(value f64, low f64, high f64) f64 {
	if high < low {
		return low
	}
	if value < low {
		return low
	}
	return if value > high { high } else { value }
}

fn snap_value(value f64, enabled bool) f64 {
	if !enabled {
		return value
	}
	return math.round(value / designer_grid_size) * designer_grid_size
}

fn snap_clamped(value f64, low f64, high f64, enabled bool) f64 {
	return clamp(snap_value(clamp(value, low, high), enabled), low, high)
}

fn (mut app IdeApp) add_component(kind string, x f64, y f64) int {
	if !app.require_geometry_editable() || app.editing_variation() {
		app.status = 'Add controls in Base, then vary their layout or visibility by size class.'
		return -1
	}
	if component_tag(kind).len == 0 {
		return -1
	}
	app.checkpoint()
	width, height := component_default_size(kind)
	ordinal := app.component_ordinal(kind)
	id := app.next_id
	app.next_id++
	component := DesignerComponent{
		id:         id
		kind:       kind
		name:       app.unique_component_name(kind)
		text:       component_default_text(kind, ordinal)
		x:          snap_clamped(x, 0, app.form_width - width, app.snap_to_grid)
		y:          snap_clamped(y, 0, app.form_height - height, app.snap_to_grid)
		width:      width
		height:     height
		background: component_default_background(kind)
		color:      if kind == 'button' { u32(0xffffff) } else { u32(0x172033) }
	}
	app.components << component
	app.selected_id = id
	app.armed_kind = ''
	app.changed('${component_title(kind)} `${component.name}` added.')
	return id
}

fn (mut app IdeApp) duplicate_selected() {
	if !app.require_geometry_editable() || app.editing_variation() {
		app.status = 'Duplicate controls in Base; all their size-class variations are copied.'
		return
	}
	index := app.find_component_index(app.selected_id)
	if index < 0 {
		app.status = 'Select a component to duplicate.'
		return
	}
	app.checkpoint()
	original := app.components[index]
	id := app.next_id
	app.next_id++
	mut copy := DesignerComponent{
		...original
		id:   id
		name: app.unique_component_name(original.kind)
		x:    snap_clamped(original.x + 16, 0, app.form_width - original.width, app.snap_to_grid)
		y:    snap_clamped(original.y + 16, 0, app.form_height - original.height, app.snap_to_grid)
	}
	copy.variations = original.variations.clone()
	app.components << copy
	app.selected_id = id
	app.changed('Duplicated `${original.name}` as `${copy.name}`.')
}

fn (mut app IdeApp) delete_selected() {
	index := app.find_component_index(app.selected_id)
	if index < 0 {
		app.status = 'Select a component to delete.'
		return
	}
	app.checkpoint()
	name := app.components[index].name
	app.components.delete(index)
	app.selected_id = 0
	app.changed('Deleted `${name}`.')
}

fn (mut app IdeApp) reorder_selected(to_front bool) {
	index := app.find_component_index(app.selected_id)
	if index < 0 {
		return
	}
	if (to_front && index == app.components.len - 1) || (!to_front && index == 0) {
		return
	}
	app.checkpoint()
	component := app.components[index]
	app.components.delete(index)
	if to_front {
		app.components << component
	} else {
		app.components.insert(0, component)
	}
	app.changed(if to_front {
		'Brought `${component.name}` to front.'
	} else {
		'Sent `${component.name}` to back.'
	})
}

fn (mut app IdeApp) begin_drag(id int, mode string, local_x f64, local_y f64) {
	index := app.find_component_index(id)
	if index < 0 {
		return
	}
	app.selected_id = id
	if !app.require_geometry_editable() { return }
	component := app.component_for_canvas(app.components[index])
	app.drag_component_id = id
	app.drag_mode = mode
	app.drag_grab_x = local_x - component.x
	app.drag_grab_y = local_y - component.y
	app.drag_checkpointed = false
	app.status = if mode == 'resize' {
		'Resizing `${component.name}`.'
	} else {
		'Moving `${component.name}`.'
	}
}

fn (mut app IdeApp) drag_to(local_x f64, local_y f64) {
	index := app.find_component_index(app.drag_component_id)
	if index < 0 {
		return
	}
	if !app.drag_checkpointed {
		app.checkpoint()
		app.drag_checkpointed = true
	}
	if !app.require_geometry_editable() { return }
	mut component := app.component_for_canvas(app.components[index])
	if app.drag_mode == 'resize' {
		component.width = snap_clamped(local_x - component.x, 32, app.canvas_width() - component.x, app.snap_to_grid)
		component.height = snap_clamped(local_y - component.y, 24, app.canvas_height() - component.y, app.snap_to_grid)
	} else {
		component.x = snap_clamped(local_x - app.drag_grab_x, 0, app.canvas_width() - component.width, app.snap_to_grid)
		component.y = snap_clamped(local_y - app.drag_grab_y, 0, app.canvas_height() - component.height, app.snap_to_grid)
	}
	app.store_geometry(index, component)
	app.dirty = true
	app.sync_source()
}

fn (mut app IdeApp) end_drag() {
	if app.drag_checkpointed {
		component := app.selected_component() or { return }
		app.status = '${component.name}: ${int(component.x)}, ${int(component.y)}, ${int(component.width)} x ${int(component.height)}.'
		app.log(app.status)
	}
	app.drag_component_id = -1
	app.drag_mode = ''
	app.drag_checkpointed = false
}

fn (mut app IdeApp) nudge_selected(dx f64, dy f64) {
	index := app.find_component_index(app.selected_id)
	if index < 0 {
		return
	}
	if !app.require_geometry_editable() { return }
	app.checkpoint()
	if !app.require_geometry_editable() { return }
	mut component := app.component_for_canvas(app.components[index])
	component.x = clamp(component.x + dx, 0, app.canvas_width() - component.width)
	component.y = clamp(component.y + dy, 0, app.canvas_height() - component.height)
	app.store_geometry(index, component)
	app.changed('${component.name}: ${int(component.x)}, ${int(component.y)}.')
}

fn valid_identifier(value string) bool {
	if value.len == 0 {
		return false
	}
	for index, c in value.bytes() {
		if !((c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`) || c == `_` || (index > 0 && c >= `0` && c <= `9`)) {
			return false
		}
	}
	return true
}

fn parse_f64_property(raw string) ?f64 {
	trimmed := raw.trim_space()
	if trimmed.len == 0 {
		return none
	}
	value := strconv.atof64(trimmed) or { return none }
	if math.is_nan(value) || math.is_inf(value, 0) { return none }
	return value
}

fn parse_color_property(raw string) ?u32 {
	trimmed := raw.trim_space()
	if trimmed.len != 7 || !trimmed.starts_with('#') {
		return none
	}
	for c in trimmed[1..].bytes() {
		if !((c >= `0` && c <= `9`) || (c >= `a` && c <= `f`) || (c >= `A` && c <= `F`)) {
			return none
		}
	}
	return ui.parse_hex_color(trimmed)
}

fn color_hex(color u32) string {
	return '#${color:06X}'
}

fn (app &IdeApp) component_name_available(name string, except_id int) bool {
	for component in app.components {
		if component.id != except_id && component.name == name {
			return false
		}
	}
	return true
}

fn (mut app IdeApp) set_component_text_property(field string, value string) bool {
	if field in ['property_x', 'property_y', 'property_width', 'property_height'] {
		return app.set_geometry_property(field, value)
	}
	index := app.find_component_index(app.selected_id)
	if index < 0 {
		return false
	}
	mut component := app.components[index]
	match field {
		'property_name' {
			if !valid_identifier(value) {
				app.status = 'Name must be a V/VML identifier.'
				return false
			}
			if !app.component_name_available(value, component.id) {
				app.status = '`${value}` is already used on this form.'
				return false
			}
			if component.name == value {
				return false
			}
			app.checkpoint()
			component.name = value
		}
		'property_text' {
			if component.text == value {
				return false
			}
			app.checkpoint()
			component.text = value
		}
		'property_event' {
			if value.len > 0 && !valid_identifier(value) {
				app.status = 'Event names must be V/VML identifiers.'
				return false
			}
			if component.event_handler == value {
				return false
			}
			app.checkpoint()
			component.event_handler = value
		}
		'property_font_size' {
			number := parse_f64_property(value) or {
				app.status = 'Enter a finite numeric value.'
				return false
			}
			app.checkpoint()
			component.font_size = clamp(number, 8, 72)
		}
		'property_background', 'property_color' {
			color := parse_color_property(value) or {
				app.status = 'Colors use #RRGGBB.'
				return false
			}
			app.checkpoint()
			if field == 'property_background' {
				component.background = color
			} else {
				component.color = color
			}
		}
		else {
			return false
		}
	}
	app.components[index] = component
	app.changed('Updated `${component.name}`.')
	return true
}

fn (mut app IdeApp) toggle_selected_checked() {
	index := app.find_component_index(app.selected_id)
	if index < 0 || app.components[index].kind != 'checkbox' {
		return
	}
	app.checkpoint()
	app.components[index].checked = !app.components[index].checked
	app.changed('Updated `${app.components[index].name}`.')
}

fn (mut app IdeApp) set_form_property(field string, value string) bool {
	match field {
		'form_property_name' {
			if !valid_identifier(value) {
				app.status = 'Form name must be a V/VML identifier.'
				return false
			}
			if app.form_name == value {
				return false
			}
			app.checkpoint()
			app.form_name = value
		}
		'form_property_width', 'form_property_height' {
			number := parse_f64_property(value) or {
				app.status = 'Enter a numeric form size.'
				return false
			}
			app.checkpoint()
			if field == 'form_property_width' {
				app.resize_design_canvas(clamp(number, 320, 1920), app.form_height)
			} else {
				app.resize_design_canvas(app.form_width, clamp(number, 240, 1200))
			}
		}
		'form_property_background' {
			color := parse_color_property(value) or {
				app.status = 'Colors use #RRGGBB.'
				return false
			}
			if app.form_background == color {
				return false
			}
			app.checkpoint()
			app.form_background = color
		}
		else {
			return false
		}
	}
	app.changed('Updated form properties.')
	return true
}

fn (mut app IdeApp) keep_components_on_form() {
	for index, item in app.components {
		mut component := item
		component.width = clamp(component.width, 32, app.form_width)
		component.height = clamp(component.height, 24, app.form_height)
		component.x = clamp(component.x, 0, app.form_width - component.width)
		component.y = clamp(component.y, 0, app.form_height - component.height)
		app.components[index] = component
	}
}

fn (mut app IdeApp) changed(message string) {
	app.dirty = true
	app.sync_source()
	app.status = message
	app.log(message)
}

fn vml_escape(value string) string {
	return value.replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n').replace('\t', '\\t')
}

fn component_vml(component DesignerComponent) string {
	tag := component_tag(component.kind)
	mut properties := [
		'id: ${component.name}',
		'x: ${component.x:g}',
		'y: ${component.y:g}',
		'width: ${component.width:g}',
		'height: ${component.height:g}',
	]
	properties << adaptive_rule_properties(component.layout, false)
	match component.kind {
		'label' {
			properties << 'text: "${vml_escape(component.text)}"'
			properties << 'color: ${color_hex(component.color)}'
			properties << 'font_size: ${component.font_size:g}'
		}
		'button' {
			properties << 'text: "${vml_escape(component.text)}"'
			properties << 'background: ${color_hex(component.background)}'
			properties << 'color: ${color_hex(component.color)}'
			properties << 'font_size: ${component.font_size:g}'
			properties << 'corner_radius: 6'
		}
		'text_field' {
			properties << 'placeholder: "${vml_escape(component.text)}"'
			properties << 'background: ${color_hex(component.background)}'
			properties << 'color: ${color_hex(component.color)}'
			properties << 'font_size: ${component.font_size:g}'
			properties << 'corner_radius: 5'
		}
		'text_area' {
			properties << 'text: "${vml_escape(component.text)}"'
			properties << 'background: ${color_hex(component.background)}'
			properties << 'color: ${color_hex(component.color)}'
			properties << 'font_size: ${component.font_size:g}'
			properties << 'corner_radius: 5'
		}
		'checkbox' {
			properties << 'text: "${vml_escape(component.text)}"'
			properties << 'checked: ${component.checked}'
			properties << 'color: ${color_hex(component.color)}'
			properties << 'font_size: ${component.font_size:g}'
		}
		'dropdown' {
			properties << 'text: "${vml_escape(component.text)}"'
			properties << 'background: ${color_hex(component.background)}'
			properties << 'color: ${color_hex(component.color)}'
			properties << 'font_size: ${component.font_size:g}'
			properties << 'Option { text: "Option 1" }'
			properties << 'Option { text: "Option 2" }'
			properties << 'Option { text: "Option 3" }'
		}
		'rectangle' {
			properties << 'background: ${color_hex(component.background)}'
			properties << 'corner_radius: 4'
		}
		'image' {
			if component.text.len > 0 {
				properties << 'source: "${vml_escape(component.text)}"'
			}
		}
		'card' {
			properties << 'background: ${color_hex(component.background)}'
			properties << 'corner_radius: 12'
		}
		'chip' {
			properties << 'text: "${vml_escape(component.text)}"'
			properties << 'background: ${color_hex(component.background)}'
			properties << 'color: ${color_hex(component.color)}'
			properties << 'corner_radius: ${component.height / 2:g}'
		}
		'badge' {
			properties << 'text: "${vml_escape(component.text)}"'
			properties << 'background: ${color_hex(component.background)}'
			properties << 'color: #FFFFFF'
		}
		'fab' {
			properties << 'text: "${vml_escape(component.text)}"'
			properties << 'background: ${color_hex(component.background)}'
			properties << 'color: #FFFFFF'
			properties << 'corner_radius: ${component.width / 2:g}'
		}
		'app_bar' {
			properties << 'title: "${vml_escape(component.text)}"'
			properties << 'background: ${color_hex(component.background)}'
			properties << 'color: ${color_hex(component.color)}'
		}
		'snackbar' {
			properties << 'text: "${vml_escape(component.text)}"'
			properties << 'background: ${color_hex(component.background)}'
			properties << 'color: #FFFFFF'
		}
		'list_tile' {
			properties << 'title: "${vml_escape(component.text)}"'
		}
		'icon_button' {
			properties << 'text: "${vml_escape(component.text)}"'
			properties << 'background: ${color_hex(component.background)}'
		}
		'radio' {
			properties << 'text: "${vml_escape(component.text)}"'
			properties << 'selected: false'
		}
		'icon' {
			properties << 'text: "${vml_escape(component.text)}"'
		}
		'alert_dialog' {
			properties << 'title: "${vml_escape(component.text)}"'
			properties << 'text: "Message"'
			properties << 'background: ${color_hex(component.background)}'
		}
		'bottom_sheet' {
			properties << 'open: false'
			properties << 'background: ${color_hex(component.background)}'
		}
		else {}
	}
	if component.event_handler.len > 0 {
		event_property := if component.kind in ['text_field', 'text_area', 'dropdown'] {
			'on_change'
		} else {
			'on_tap'
		}
		properties << '${event_property}: ${component.event_handler}'
		if component.kind in ['label', 'rectangle', 'image'] {
			properties << 'clickable: true'
		}
	}
	for variation in component.variations { properties << adaptive_variation_vml(variation) }
	if component.kind == 'dropdown' || component.variations.len > 0 {
		mut lines := ['    ${tag} {']
		for property in properties {
			lines << '        ${property}'
		}
		lines << '    }'
		return lines.join('\n')
	}
	return '    ${tag} { ${properties.join(' ')} }'
}

fn generate_vml(app &IdeApp) string {
	mut lines := [
		'// Generated by the ui visual IDE. Designer metadata is kept on Screen.',
		'Screen {',
		'    id: ${app.form_name}',
		'    width: ${app.form_width:g}',
		'    height: ${app.form_height:g}',
		'    background: ${color_hex(app.form_background)}',
	]
	if app.adaptive {
		lines << '    adaptive: true'
		lines << '    layout_breakpoint_width: ${app.breakpoint_width:g}'
		lines << '    layout_breakpoint_height: ${app.breakpoint_height:g}'
	}
	for component in app.components {
		lines << ''
		lines << component_vml(component)
	}
	lines << '}'
	return lines.join('\n') + '\n'
}

fn (mut app IdeApp) sync_source() {
	app.source_text = generate_vml(app)
	app.source_modified = false
}

fn node_number(node &ui.VNode, key string, fallback f64) !f64 {
	raw := node.prop(key)
	if raw.len == 0 {
		return fallback
	}
	return parse_f64_property(raw) or { return error('`${key}` on `${node.id}` must be a plain finite number') }
}

fn node_color(node &ui.VNode, key string, fallback u32) !u32 {
	raw := node.prop(key)
	if raw.len == 0 {
		return fallback
	}
	return parse_color_property(raw) or { return error('`${key}` on `${node.id}` must use #RRGGBB') }
}

fn component_from_node(node &ui.VNode, id int) !DesignerComponent {
	kind := tag_component_kind(node.tag)
	if kind.len == 0 {
		return error('unsupported designer component `${node.tag}`')
	}
	default_width, default_height := component_default_size(kind)
	name := if node.id.len > 0 { node.id } else { '${component_name_prefix(kind)}${id}' }
	if !valid_identifier(name) {
		return error('`${name}` is not a valid component id')
	}
	for child in node.children {
		if child.tag != 'LayoutVariation' && (node.tag != 'Dropdown' || child.tag != 'Option') {
			return error('nested `${child.tag}` inside `${name}` is not editable by the visual designer')
		}
	}
	mut text := node.prop('text')
	if kind == 'text_field' {
		text = node.prop_or('placeholder', text)
	} else if kind == 'image' {
		text = node.prop_or('source', node.prop('path'))
	}
	if node_number(node, 'width', default_width)! < 0 || node_number(node, 'height', default_height)! < 0 {
		return error('designer control dimensions must be non-negative')
	}
	return DesignerComponent{
		layout:        ui.adaptive_layout_from_vnode(node)!
		variations:    ui.adaptive_variations_from_vnode(node)!
		id:            id
		kind:          kind
		name:          name
		text:          text
		x:             node_number(node, 'x', 0)!
		y:             node_number(node, 'y', 0)!
		width:         node_number(node, 'width', default_width)!
		height:        node_number(node, 'height', default_height)!
		background:    node_color(node, 'background', component_default_background(kind))!
		color:         node_color(node, 'color', if kind == 'button' {
			u32(0xffffff)
		} else {
			u32(0x172033)
		})!
		font_size:     node_number(node, 'font_size', 14)!
		checked:       node.prop_bool('checked')
		event_handler: if kind in ['text_field', 'text_area', 'dropdown'] {
			node.prop('on_change')
		} else {
			node.prop('on_tap')
		}
	}
}

fn document_from_vml(source string) !IdeSnapshot {
	root := ui.parse_vml(source)!
	if root.tag != 'Screen' {
		return error('the designer expects a Screen root')
	}
	mut components := []DesignerComponent{}
	mut names := map[string]bool{}
	for child in root.children {
		if child.tag in ['MenuItem', 'Option'] {
			continue
		}
		kind := tag_component_kind(child.tag)
		if kind.len == 0 {
			return error('`${child.tag}` is not yet editable by the visual designer')
		}
		component := component_from_node(child, components.len + 1)!
		if component.name in names {
			return error('duplicate component id `${component.name}`')
		}
		names[component.name] = true
		components << component
	}
	form_name := root.prop_or('id', 'Form1')
	if !valid_identifier(form_name) {
		return error('`${form_name}` is not a valid form id')
	}
	adaptive_raw := root.prop_or('adaptive', 'false')
	if adaptive_raw !in ['true', 'false'] { return error('adaptive must be true or false') }
	width := node_number(root, 'width', default_form_width)!
	height := node_number(root, 'height', default_form_height)!
	bw := node_number(root, 'layout_breakpoint_width', 600)!
	bh := node_number(root, 'layout_breakpoint_height', 600)!
	if width <= 0 || height <= 0 || bw <= 0 || bh <= 0 {
		return error('form dimensions and size-class breakpoints must be positive')
	}
	return IdeSnapshot{
		adaptive:          adaptive_raw == 'true'
		breakpoint_width:  bw
		breakpoint_height: bh
		components:        components
		selected_id:       0
		next_id:           components.len + 1
		form_name:         form_name
		form_width:        width
		form_height:       height
		form_background:   node_color(root, 'background', 0xf8fafc)!
	}
}

fn (mut app IdeApp) apply_source(source string) ! {
	document := document_from_vml(source)!
	app.checkpoint()
	app.restore(document)
	app.reset_adaptive_preview()
	app.source_text = generate_vml(app)
	app.source_modified = false
	app.active_tab = 'designer'
	app.inspector_tab = 'properties'
	app.status = 'Source applied to the visual designer.'
	app.log(app.status)
}

fn resolve_vml_path(raw_path string, root string) !string {
	trimmed := raw_path.trim_space()
	if trimmed.len == 0 {
		return error('enter a .vml file path')
	}
	mut path := if os.is_abs_path(trimmed) { trimmed } else { os.join_path(root, trimmed) }
	if os.is_dir(path) {
		mut names := os.ls(path)!
		names.sort()
		for name in names {
			if os.file_ext(name).to_lower() == '.vml' {
				return os.real_path(os.join_path(path, name))
			}
		}
		return error('no .vml files found in `${path}`')
	}
	if os.file_ext(path).len == 0 {
		path += '.vml'
	}
	return os.real_path(path)
}

fn (mut app IdeApp) open_document(raw_path string) ! {
	path := resolve_vml_path(raw_path, app.project_root)!
	source := os.read_file(path)!
	document := document_from_vml(source)!
	app.restore(document)
	app.reset_adaptive_preview()
	app.file_path = path
	app.path_input = path
	app.project_root = os.dir(path)
	app.source_text = generate_vml(app)
	app.source_modified = false
	app.undo_stack = []IdeSnapshot{}
	app.redo_stack = []IdeSnapshot{}
	app.dirty = false
	app.status = 'Opened ${os.file_name(path)}.'
	app.log(app.status)
}

fn (mut app IdeApp) save_document() !string {
	path := resolve_vml_path(app.path_input, app.project_root)!
	if app.file_path.len == 0 && os.exists(path) {
		return error('`${path}` already exists; open it first or choose another path')
	}
	os.mkdir_all(os.dir(path))!
	app.sync_source()
	os.write_file(path, app.source_text)!
	app.file_path = path
	app.path_input = path
	app.project_root = os.dir(path)
	app.dirty = false
	app.status = 'Saved ${os.file_name(path)}.'
	app.log(app.status)
	return path
}

fn companion_main_source(app &IdeApp, vml_name string) string {
	const_name := 'form_source'
	return "module main\n\nimport ui\n\nconst ${const_name} = \$embed_file('${vml_escape(vml_name)}').to_string()\n\nfn build_form() ui.Element {\n\treturn ui.element_from_vml(${const_name}, ui.bounds()) or {\n\t\teprintln('Could not load ${vml_escape(vml_name)}: \${err}')\n\t\tui.screen(0x${app.form_background:06x}, [])\n\t}\n}\n\nfn handle_form_event(event string) {\n\tprintln('event: \${event}')\n}\n\nfn main() {\n\tui.run_window('${vml_escape(app.form_name)}', ${int(app.form_width)}, ${int(app.form_height)}, build_form, handle_form_event)\n}\n"
}

fn (mut app IdeApp) generate_companion(overwrite bool) !string {
	vml_path := if app.file_path.len > 0 { app.file_path } else { app.save_document()! }
	main_path := os.join_path(os.dir(vml_path), 'main.v')
	if os.exists(main_path) && !overwrite {
		return error('`${main_path}` already exists; it was left unchanged')
	}
	os.write_file(main_path, companion_main_source(app, os.file_name(vml_path)))!
	app.status = 'Generated ${main_path}.'
	app.log(app.status)
	return main_path
}

fn (mut app IdeApp) new_document() {
	app.adaptive = false
	app.breakpoint_width = 600
	app.breakpoint_height = 600
	app.reset_adaptive_preview()
	app.components = []DesignerComponent{}
	app.selected_id = 0
	app.next_id = 1
	app.form_name = 'Form1'
	app.form_width = default_form_width
	app.form_height = default_form_height
	app.form_background = 0xf8fafc
	app.file_path = ''
	app.path_input = os.join_path(app.project_root, 'form.vml')
	app.active_tab = 'designer'
	app.armed_kind = ''
	app.source_modified = false
	app.undo_stack = []IdeSnapshot{}
	app.redo_stack = []IdeSnapshot{}
	app.dirty = false
	app.sync_source()
	app.status = 'New Form1 created.'
	app.log(app.status)
}
