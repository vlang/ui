// vfmt off
// These tests exercise the native backend and do not apply to custom builds.
module ui

import macos
import math

$if !ui_custom_rendering ? {

fn test_appkit_key_codes_use_physical_ansi_positions() {
	assert appkit_key_code(0x2b) == .comma
	assert appkit_key_code(0x2d) == .n
	assert appkit_key_code(0x2e) == .m
	assert appkit_key_code(0xffff) == .invalid
}

fn test_macos_checkbox_uses_native_switch_and_retains_state() {
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	checkbox_view := native_new_checkbox(checkbox('native-check', 'Native checkbox', true, rect(0, 0, 180, 24), TextStyle{}))
	defer {
		macos.release(checkbox_view)
	}

	assert macos.msg_i64(checkbox_view, 'state') == 1
	native_finish_button_action(checkbox_view, true)
	assert macos.msg_i64(checkbox_view, 'state') == 1
}

fn test_macos_switch_uses_native_boolean_state() {
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	view := native_new_switch_control(switch_control(
		id: 'native-switch'
		frame: rect(0, 0, 83, 32)
		active: true
	))
	defer {
		macos.release(view)
	}

	assert macos.msg_i64(view, 'state') == 1
	macos.msg_void_i64(view, 'setState:', 0)
	assert macos.msg_i64(view, 'state') == 0
}

fn test_macos_toggle_button_retains_pressed_state() {
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	native := native_new_toggle_button(toggle_button(
		id: 'native-toggle'
		title: 'Bold'
		frame: rect(0, 0, 100, 32)
		pressed: true
	))
	defer {
		macos.release(native)
	}

	assert macos.msg_i64(native, 'state') == 1
	native_finish_button_action(native, true)
	assert macos.msg_i64(native, 'state') == 1
}

fn test_macos_toggle_button_groups_are_exclusive() {
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	left := native_new_toggle_button(toggle_button(
		id: 'left'
		title: 'Left'
		pressed: true
		group: 'alignment'
		allow_no_selection: false
	))
	right := native_new_toggle_button(toggle_button(
		id: 'right'
		title: 'Right'
		group: 'alignment'
		allow_no_selection: false
	))
	defer {
		macos.release(left)
		macos.release(right)
	}
	mut st := state()
	st.toggle_groups = map[u64]string{}
	st.toggle_allow_no_selection = map[u64]bool{}
	st.toggle_ids = map[u64]string{}
	st.toggle_views = map[u64]NativeView{}
	left_pointer := u64(voidptr(left))
	right_pointer := u64(voidptr(right))
	st.toggle_groups[left_pointer] = 'alignment'
	st.toggle_groups[right_pointer] = 'alignment'
	st.toggle_allow_no_selection[left_pointer] = false
	st.toggle_allow_no_selection[right_pointer] = false
	st.toggle_ids[left_pointer] = 'left'
	st.toggle_ids[right_pointer] = 'right'
	st.toggle_views[left_pointer] = left
	st.toggle_views[right_pointer] = right
	st.views['left'] = left
	st.views['right'] = right
	st.view_kinds['left'] = .toggle_button
	st.view_kinds['right'] = .toggle_button
	macos.msg_void_i64(right, 'setState:', i64(1))
	release_macos_toggle_group(right_pointer)
	assert macos.msg_i64(left, 'state') == 0
	assert macos.msg_i64(right, 'state') == 1
	macos.msg_void_i64(right, 'setState:', i64(0))
	commit_macos_toggle_button(right_pointer, right)
	assert macos.msg_i64(right, 'state') == 1
	mut members := toggle_button_group_members('right')
	members.sort()
	assert members == ['left', 'right']
	st.views.delete('left')
	st.views.delete('right')
	st.view_kinds.delete('left')
	st.view_kinds.delete('right')
	st.toggle_groups = map[u64]string{}
	st.toggle_allow_no_selection = map[u64]bool{}
	st.toggle_ids = map[u64]string{}
	st.toggle_views = map[u64]NativeView{}
}

fn test_macos_slider_uses_native_range_and_snaps_live_values() {
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	slider_view := native_new_slider(slider(
		id: 'native-slider'
		frame: rect(0, 0, 240, 28)
		min: -20
		max: 100
		value: 42
		step: 5
	))
	defer {
		macos.release(slider_view)
	}

	assert macos.msg_f64(slider_view, 'minValue') == -20
	assert macos.msg_f64(slider_view, 'maxValue') == 100
	assert macos.msg_f64(slider_view, 'doubleValue') == 42
	macos.msg_void_f64(slider_view, 'setDoubleValue:', 43)
	assert native_snap_slider_value(slider_view, SliderSpec{
		min: -20
		max: 100
		step: 5
	}) == 45
	assert macos.msg_f64(slider_view, 'doubleValue') == 45
}

fn test_macos_native_style_button_keeps_appkit_bezel_and_press_state() {
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	button_view := native_new_button(native_rect(0, 0, 96, 40), 'Count', BoxStyle{
		bg: 0x3478d4
		radius: 7
	}, 0xffffff, 15, true, false, false, 1, '', true)
	defer {
		macos.release(button_view)
	}

	assert macos.msg_bool(button_view, 'isBordered')
	assert macos.msg_u64(macos.msg_id(button_view, 'cell'), 'highlightsBy') & u64(2) != 0
	assert !macos.msg_bool(button_view, 'wantsLayer')
}

fn test_macos_transparent_box_controls_disable_native_backgrounds() {
	ensure_runtime_classes()
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	transparent_box := BoxStyle{
		bg: 0xff00ff
		transparent: true
	}
	button_view := native_new_button(native_rect(0, 0, 96, 40), 'Clear', BoxStyle{},
		0xffffff, 15, false, false, false, 0, '', true)
	scroll_view := native_new_scroll(native_rect(0, 0, 120, 80), BoxStyle{}, false,
		.vertical_only, false)
	toggle_view := native_new_toggle_button(toggle_button(
		title: 'Clear toggle'
		box: transparent_box
		native_style: true
	))
	dropdown_view := native_new_dropdown(dropdown('clear-dropdown', 'One', ['One'], rect(0,
		0, 120, 32), transparent_box, TextStyle{}))
	field := native_new_text_field(text_field('clear-field', '', '', rect(0, 0, 120, 32),
		transparent_box, TextStyle{}, keyboard_default))
	text_area_view := native_new_text_area(text_area('clear-area', '', rect(0, 0, 120, 80),
		transparent_box, TextStyle{}))
	defer {
		macos.release(button_view)
		macos.release(scroll_view)
		macos.release(toggle_view)
		macos.release(dropdown_view)
		macos.release(field)
		macos.release(text_area_view)
	}

	native_update_button(button_view, native_rect(0, 0, 96, 40), 'Clear', transparent_box,
		0xffffff, 15, false, false, false, 0, '', true)
	native_set_scroll_background(scroll_view, transparent_box)

	assert !macos.msg_bool(button_view, 'isBordered')
	assert macos.msg_bool(button_view, 'wantsLayer')
	layer := macos.msg_id(button_view, 'layer')
	assert native_is_nil(macos.msg_id(layer, 'backgroundColor'))
	assert !macos.msg_bool(scroll_view, 'drawsBackground')
	assert !macos.msg_bool(toggle_view, 'isBordered')
	assert !macos.msg_bool(dropdown_view, 'isBordered')
	assert !macos.msg_bool(field, 'drawsBackground')
	assert !macos.msg_bool(text_area_view, 'drawsBackground')
	text_view := text_area_text_view(text_area_view, false)
	assert !macos.msg_bool(text_view, 'drawsBackground')
}

fn test_macos_scroll_mode_selects_scrollers_and_document_size() {
	ensure_runtime_classes()
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	columns := scroll_with_mode('test-columns', rect(0, 0, 120, 80), 0xffffff, .horizontal_only, [
		view('', rect(0, 0, 200, 80), BoxStyle{}, []),
		view('', rect(200, 0, 200, 300), BoxStyle{}, []),
	])
	scroll_view := native_new_scroll(element_rect(columns.frame), columns.box, false,
		columns.scroll_mode, false)
	defer {
		macos.release(scroll_view)
	}
	assert macos.msg_bool(scroll_view, 'hasHorizontalScroller')
	assert !macos.msg_bool(scroll_view, 'hasVerticalScroller')

	// A sideways strip is as wide as its columns and no taller than what shows.
	assert scroll_document_size(columns, 120, 80) == ScrollDocument{
		width:          400
		height:         80
		follows_height: true
	}
	canvas := Element{
		...columns
		scroll_mode: .both
	}
	assert scroll_document_size(canvas, 120, 80) == ScrollDocument{
		width:  400
		height: 316
	}
	// A vertical list is held to the width that shows, however far its children reach,
	// so a scroller taking room of its own leaves no sideways range behind it.
	assert scroll_document_size(Element{
		...columns
		scroll_mode: .vertical_only
	}, 105, 80) == ScrollDocument{
		width:         105
		height:        316
		follows_width: true
	}
	// Content that fits across is held to the width that shows, which a scroller
	// taking room of its own makes less than the frame, so no sideways range is left.
	narrow := Element{
		...canvas
		children: [view('', rect(0, 0, 100, 300), BoxStyle{}, [])]
	}
	fitted := scroll_document_size(narrow, 105, 65)
	assert fitted == ScrollDocument{
		width:         105
		height:        316
		follows_width: true
	}
	assert fitted.autoresizing_mask() == ns_view_width_sizable
	assert scroll_document_size(columns, 120, 65).autoresizing_mask() == ns_view_height_sizable
	// Before the scroll view has been laid out there is only the frame to go by.
	assert scroll_document_size(narrow, 0, 0).width == 120

	native_set_scroll_axes(scroll_view, .both, false)
	assert macos.msg_bool(scroll_view, 'hasVerticalScroller')
	assert macos.msg_bool(scroll_view, 'hasHorizontalScroller')
}

fn test_macos_scroll_gesture_passes_to_an_enclosing_view_only_when_it_cannot_be_followed() {
	ensure_runtime_classes()
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	outer := native_new_scroll(native_rect(0, 0, 400, 300), BoxStyle{}, false, .horizontal_only, false)
	defer {
		macos.release(outer)
	}
	outer_document := native_new_flipped_view(native_rect(0, 0, 1200, 300), BoxStyle{})
	native_set_document_view(outer, outer_document)
	macos.release(outer_document)
	inner := native_new_scroll(native_rect(0, 0, 200, 150), BoxStyle{}, false, .horizontal_only, false)
	inner_document := native_new_flipped_view(native_rect(0, 0, 200, 150), BoxStyle{})
	native_set_document_view(inner, inner_document)
	macos.release(inner_document)
	native_add_subview(outer_document, inner)
	macos.release(inner)

	assert scroll_view_scrolls_axis(outer, true)
	assert !scroll_view_scrolls_axis(outer, false)
	// Content that fits leaves the inner strip nowhere to go, so a sideways gesture
	// over it belongs to the strip around it.
	assert !scroll_view_scrolls_axis(inner, true)
	assert scroll_view_passes_gesture(inner, true, -1)
	// Both strips are at their start, so no one can take a gesture heading back that
	// way, and nothing here scrolls vertically at all.
	assert !scroll_view_passes_gesture(inner, true, 1)
	assert !scroll_view_passes_gesture(inner, false, -1)
	// Once its content overflows it keeps the gesture itself...
	native_set_frame(inner_document, native_rect(0, 0, 800, 150))
	assert scroll_view_can_move(inner, true, -1)
	assert !scroll_view_passes_gesture(inner, true, -1)
	// ...until it has run out, where further the same way is the outer strip's again,
	// while the way back is still its own.
	darwin_msg_void_point(macos.msg_id(inner, 'contentView'), 'setBoundsOrigin:', darwin_point(600,
		0))
	assert !scroll_view_can_move(inner, true, -1)
	assert scroll_view_passes_gesture(inner, true, -1)
	assert scroll_view_can_move(inner, true, 1)
	assert !scroll_view_passes_gesture(inner, true, 1)
	// A view with nothing around it keeps even what it cannot use.
	assert !scroll_view_passes_gesture(outer, true, 1)

	// Ten short of its end, the inner strip has room for ten of a 48 point step and
	// the strip around it for the other 38; the way back is all its own.
	darwin_msg_void_point(macos.msg_id(inner, 'contentView'), 'setBoundsOrigin:', darwin_point(590,
		0))
	assert scroll_view_room(inner, true, 48) == 10
	assert scroll_view_room(outer, true, 48 - 10) == 38
	assert scroll_view_room(inner, true, -48) == -48
	assert scroll_view_room(inner, true, -1000) == -590
	// Neither has any along the axis it does not scroll, nor the outer back past its start.
	assert scroll_view_room(inner, false, 48) == 0
	assert scroll_view_room(outer, true, -48) == 0
}

fn test_macos_text_field_uses_native_bezel_without_layer_mask() {
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	field := native_new_text_field(text_field('field', 'Name', '', rect(0, 0, 200, 32), BoxStyle{
		radius: 6
	}, TextStyle{}, keyboard_default))
	defer {
		macos.release(field)
	}

	// AppKit owns the bezel shape. A custom backing layer was what produced
	// the clipped corner gaps in the rendered field.
	assert !macos.msg_bool(field, 'wantsLayer')
}

fn test_macos_controls_take_the_appearance_their_colors_call_for() {
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	// Light text on an unfilled field: a light bezel would hide it.
	dark_field := native_new_text_field(text_field('dark', '', 'san', rect(0, 0, 200, 32),
		BoxStyle{
		transparent: true
	}, TextStyle{
		color: 0xf1f5f9
	}, keyboard_default))
	defer {
		macos.release(dark_field)
	}
	// A filled field goes by its fill, whatever its text color.
	light_field := native_new_text_field(text_field('light', '', 'ada', rect(0, 0, 200, 32),
		BoxStyle{
		bg: 0xffffff
	}, TextStyle{
		color: 0xf1f5f9
	}, keyboard_default))
	defer {
		macos.release(light_field)
	}
	dark_box := native_new_checkbox(checkbox('box', 'Dark theme', true, rect(0, 0, 160, 24),
		TextStyle{
		color: 0xe2e8f0
	}))
	defer {
		macos.release(dark_box)
	}
	assert native_appearance_name(dark_field) == 'NSAppearanceNameDarkAqua'
	assert native_appearance_name(light_field) == 'NSAppearanceNameAqua'
	assert native_appearance_name(dark_box) == 'NSAppearanceNameDarkAqua'
}

fn test_macos_checkbox_title_takes_its_text_color() {
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	box := native_new_checkbox(checkbox('box', 'Remember me', false, rect(0, 0, 160, 24),
		TextStyle{
		color: 0xef4444
	}))
	defer {
		macos.release(box)
	}
	title := macos.msg_id(box, 'attributedTitle')
	assert macos.utf8_string(macos.msg_id(title, 'string')) == 'Remember me'
	attrs := darwin_msg_id_u64_id(title, 'attributesAtIndex:effectiveRange:', 0, macos.Id(unsafe { nil }))
	color := macos.msg_id1(attrs, 'objectForKey:', macos.nsstring('NSColor'))
	assert darwin_msg_bool_id(color, 'isEqual:', native_color(0xef4444))
}

fn test_macos_unlimited_line_budget_wraps() {
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	field := macos.msg_id_rect(macos.alloc('NSTextField'), 'initWithFrame:', appkit_rect(native_rect(0,
		0, 120, 60)))
	defer {
		macos.release(field)
	}
	native_apply_line_limit(field, 0)
	assert !macos.msg_bool(macos.msg_id(field, 'cell'), 'usesSingleLineMode')
	native_apply_line_limit(field, 1)
	assert macos.msg_bool(macos.msg_id(field, 'cell'), 'usesSingleLineMode')
}

fn test_macos_bordered_text_field_draws_its_box_instead_of_a_bezel() {
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	ensure_runtime_classes()
	styled := native_new_text_field(Element{
		...text_field('styled', 'Message', '', rect(0, 0, 240, 40), BoxStyle{
			bg:            0x1e293b
			radius:        8
			border_color:  0x334155
			border_left:   1
			border_top:    1
			border_right:  1
			border_bottom: 1
		}, TextStyle{
			size: 14
		}, keyboard_default)
		padding_left: 12
	})
	defer {
		macos.release(styled)
	}
	plain := native_new_text_field(text_field('plain', 'Name', '', rect(0, 0, 200, 32),
		BoxStyle{}, TextStyle{}, keyboard_default))
	defer {
		macos.release(plain)
	}
	assert !macos.msg_bool(styled, 'isBezeled')
	assert macos.msg_bool(plain, 'isBezeled')
	cell := macos.msg_id(styled, 'cell')
	assert darwin_msg_bool_id(cell, 'isKindOfClass:', macos.get_class('UI2TextFieldCell'))
	// One line of 14 pt text, centered in the 40 pt field and moved in by the padding.
	text_rect := C.ui2_macos_msg_rect_rect(cell, macos.sel('drawingRectForBounds:'), C.ui2_macos_rect{
		width:  240
		height: 40
	})
	assert text_rect.height > 14 && text_rect.height < 24
	assert math.abs(text_rect.y + text_rect.height / 2 - 20) < 1
	assert text_rect.x >= 12
}

fn native_appearance_name(view NativeView) string {
	return macos.utf8_string(macos.msg_id(macos.msg_id(view, 'appearance'), 'name'))
}

fn test_macos_independent_borders_follow_the_view_bounds() {
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	ensure_runtime_classes()
	view := native_new_view(native_rect(0, 0, 120, 80), BoxStyle{}, false)
	defer {
		macos.release(view)
	}
	box := BoxStyle{
		border_color:  0x28314a
		border_left:   1
		border_top:    2
		border_right:  3
		border_bottom: 4
	}
	native_set_box_borders(view, box)

	left := macos.get_associated_object(view, native_border_key('left'))
	top := macos.get_associated_object(view, native_border_key('top'))
	right := macos.get_associated_object(view, native_border_key('right'))
	bottom := macos.get_associated_object(view, native_border_key('bottom'))
	assert left != unsafe { nil }
	assert top != unsafe { nil }
	assert right != unsafe { nil }
	assert bottom != unsafe { nil }
	assert macos.msg_rect(left, 'frame') == macos.rect(0, 0, 1, 80)
	assert macos.msg_rect(top, 'frame') == macos.rect(0, 0, 120, 2)
	assert macos.msg_rect(right, 'frame') == macos.rect(117, 0, 3, 80)
	assert macos.msg_rect(bottom, 'frame') == macos.rect(0, 76, 120, 4)

	native_set_box_borders(view, BoxStyle{})
	assert macos.msg_bool(left, 'isHidden')
	assert macos.msg_bool(top, 'isHidden')
	assert macos.msg_bool(right, 'isHidden')
	assert macos.msg_bool(bottom, 'isHidden')
}

fn test_macos_text_area_restyles_when_the_runs_buffer_is_reused() {
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	ensure_runtime_classes()
	parent := native_new_view(native_rect(0, 0, 200, 100), BoxStyle{}, false)
	key := 'test-reused-runs'
	defer {
		remove_stale_nodes(map[string]bool{})
		macos.release(parent)
	}
	mut active := map[string]bool{}
	mut runs := [TextRun{
		text: 'hello'
	}]
	frame := rect(0, 0, 200, 100)
	native := render_element(parent, rich_text_area('reused-runs', 'hello', runs, frame, BoxStyle{},
		TextStyle{}), key, mut active)
	tv := text_area_text_view(native, false)
	assert macos.msg_f64(macos.msg_id(tv, 'font'), 'pointSize') == 15

	runs.clear()
	runs << TextRun{
		text: 'hello'
		style: TextStyle{
			size: 33
		}
	}
	render_element(parent, rich_text_area('reused-runs', 'hello', runs, frame, BoxStyle{}, TextStyle{}),
		key, mut active)
	assert macos.msg_f64(macos.msg_id(tv, 'font'), 'pointSize') == 33
}

fn test_macos_text_commands_report_forward_and_reverse_tab() {
	assert text_command_key(voidptr(macos.sel('insertTab:')), 0)? == 'tab'
	assert text_command_key(voidptr(macos.sel('insertTab:')), 0x20000)? == 'shift+tab'
	assert text_command_key(voidptr(macos.sel('insertBacktab:')), 0)? == 'shift+tab'
}
}

fn test_macos_each_text_view_has_its_own_undo_history() {
	ensure_runtime_classes()
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	mut st := state()
	if voidptr(st.button_handler) == unsafe { nil } {
		st.button_handler = native_new_object('UI2ButtonHandler')
	}
	el := Element{
		kind:           .text_area
		frame:          rect(0, 0, 200, 80)
		text:           'abc'
		disable_scroll: true
		enabled:        true
	}
	a := native_new_text_view(macos.rect(0, 0, 200, 80), el)
	b := native_new_text_view(macos.rect(0, 0, 200, 80), el)
	// Each asks its delegate, and gets a manager of its own: a window's
	// shared one would keep the typing of a view after the view is freed.
	um_a := macos.msg_id(a, 'undoManager')
	um_b := macos.msg_id(b, 'undoManager')
	assert !native_is_nil(um_a) && !native_is_nil(um_b)
	assert voidptr(um_a) != voidptr(um_b)
	assert voidptr(macos.msg_id(a, 'undoManager')) == voidptr(um_a)

	// Typing is undoable in its own view.
	macos.msg_void1(a, 'insertText:', macos.nsstring('x'))
	assert macos.msg_bool(um_a, 'canUndo')
	assert !macos.msg_bool(um_b, 'canUndo')

	// Text replaced from code drops the typing recorded before it.
	native_update_text_area(a, Element{
		...el
		text: 'replaced'
	}, true, false)
	assert !macos.msg_bool(um_a, 'canUndo')

	// Taking a view down releases its history with it.
	assert u64(voidptr(a)) in st.undo_managers
	unregister_node('a', a, .text_area, true)
	unregister_node('b', b, .text_area, true)
	assert u64(voidptr(a)) !in st.undo_managers && u64(voidptr(b)) !in st.undo_managers
	macos.release(a)
	macos.release(b)
}

fn test_macos_restyling_a_text_area_keeps_its_undo_history() {
	ensure_runtime_classes()
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	mut st := state()
	if voidptr(st.button_handler) == unsafe { nil } {
		st.button_handler = native_new_object('UI2ButtonHandler')
	}
	el := Element{
		kind:           .text_area
		frame:          rect(0, 0, 200, 80)
		text:           'abc'
		disable_scroll: true
		enabled:        true
		text_runs:      [TextRun{
			text: 'abc'
		}]
	}
	tv := native_new_text_view(macos.rect(0, 0, 200, 80), el)
	um := macos.msg_id(tv, 'undoManager')
	native_text_view_restore_selected_range(tv, 0, 0, false)
	macos.msg_void1(tv, 'insertText:', macos.nsstring('x'))
	assert macos.utf8_string(macos.msg_id(tv, 'string')) == 'xabc'
	assert macos.msg_bool(um, 'canUndo')
	// The app keeps the typed text and colours it again (a code editor's
	// syntax colouring): the same text with new runs is not a replacement,
	// so the typing stays undoable.
	native_update_text_area(tv, Element{
		...el
		text:      'xabc'
		text_runs: [TextRun{
			text: 'x'
		}, TextRun{
			text:  'abc'
			style: TextStyle{
				color: 0xff0000
			}
		}]
	}, true, true)
	assert macos.utf8_string(macos.msg_id(tv, 'string')) == 'xabc'
	assert macos.msg_bool(um, 'canUndo')
	macos.msg_void(um, 'undo')
	assert macos.utf8_string(macos.msg_id(tv, 'string')) == 'abc'
	unregister_node('tv', tv, .text_area, true)
	macos.release(tv)
}

@[heap]
struct KeyLog {
mut:
	keys []string
}

fn test_macos_unconsumed_cmd_c_reaches_the_app_once() {
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	mut st := state()
	previous := st.key_handler
	defer {
		st.key_handler = previous
	}
	mut log := &KeyLog{}
	on_key(fn [mut log] (key string) {
		log.keys << key
	})
	// No control is focused, so nothing native answers the copy either.
	assert !handle_native_edit_key('cmd+c')
	assert dispatch_command_key('cmd+c')
	assert log.keys == ['cmd+c']
	assert dispatch_command_key('cmd+k')
	assert log.keys == ['cmd+c', 'cmd+k']
}

fn test_macos_cmd_z_undoes_in_the_text_views_own_history() {
	ensure_runtime_classes()
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	mut st := state()
	if voidptr(st.button_handler) == unsafe { nil } {
		st.button_handler = native_new_object('UI2ButtonHandler')
	}
	el := Element{
		kind:           .text_area
		frame:          rect(0, 0, 200, 80)
		text:           'abc'
		disable_scroll: true
		enabled:        true
	}
	tv := native_new_text_view(macos.rect(0, 0, 200, 80), el)
	macos.msg_void1(tv, 'insertText:', macos.nsstring('x'))
	typed := macos.utf8_string(macos.msg_id(tv, 'string'))
	assert typed.len == 4 && typed.contains('x')
	assert native_text_view_undo(voidptr(tv), false)
	assert macos.utf8_string(macos.msg_id(tv, 'string')) == 'abc'
	assert native_text_view_undo(voidptr(tv), true)
	assert macos.utf8_string(macos.msg_id(tv, 'string')) == typed
	// Anything that is not a text view of ours is left to the window.
	assert !native_text_view_undo(unsafe { nil }, false)
	assert !native_text_view_undo(voidptr(st.button_handler), false)
	unregister_node('tv', tv, .text_area, true)
	macos.release(tv)
}
