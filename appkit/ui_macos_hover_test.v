// vfmt off
module ui

$if !ui_custom_rendering ? {

import macos

fn test_macos_shortened_text_shows_whole_text_on_hover() {
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	long_title := 'Restart numbering from the beginning of this list'
	narrow := button('hover-narrow', long_title, rect(0, 0, 60, 24), BoxStyle{}, TextStyle{
		size: 12
	})
	narrow_view := native_create_element(narrow)
	defer {
		macos.release(narrow_view)
	}
	assert native_hover_text('narrow', narrow_view, narrow) == long_title

	wide := button('hover-wide', 'Bold', rect(0, 0, 200, 24), BoxStyle{}, TextStyle{
		size: 12
	})
	wide_view := native_create_element(wide)
	defer {
		macos.release(wide_view)
	}
	assert native_hover_text('wide', wide_view, wide) == ''

	// A title that only just fits is measured rather than waved through, and is not
	// given the tooltip meant for text that was cut short.
	snug := button('hover-snug', 'Heading 1', rect(0, 0, 76, 24), BoxStyle{}, TextStyle{
		size: 12
	})
	snug_view := native_create_element(snug)
	defer {
		macos.release(snug_view)
	}
	assert !text_surely_fits(snug.text, snug)
	assert native_hover_text('snug', snug_view, snug) == ''

	label_el := label('hover-label', long_title, rect(0, 0, 80, 18), TextStyle{
		size: 12
	})
	label_view := native_create_element(label_el)
	defer {
		macos.release(label_view)
	}
	assert native_hover_text('label', label_view, label_el) == long_title

	// Help the caller gave wins over the text it would otherwise repeat.
	helped := with_tooltip(narrow, 'Restart numbering')
	assert native_hover_text('narrow', narrow_view, helped) == 'Restart numbering'

	options := ['Calibri (Body) and a long family name', 'Arial']
	dropdown_el := dropdown('hover-dropdown', options[0], options, rect(0, 0, 90, 24),
		BoxStyle{}, TextStyle{
		size: 12
	})
	dropdown_view := native_create_element(dropdown_el)
	defer {
		macos.release(dropdown_view)
	}
	assert native_hover_text('dropdown', dropdown_view, dropdown_el) == options[0]
}

fn test_macos_composite_button_uses_pointer_view_and_passive_child_classes() {
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	ensure_runtime_classes()
	el := button_view('save_card', rect(0, 0, 160, 48), BoxStyle{}, [
		label('save_card_label', 'Save changes', rect(12, 12, 136, 24), TextStyle{}),
	])
	native := native_create_element(el)
	label_native := native_create_element(el.children[0])
	decorative_native := native_create_element(view('decoration', rect(0, 0, 20, 20),
		BoxStyle{}, []Element{}))
	defer {
		macos.release(native)
		macos.release(label_native)
		macos.release(decorative_native)
	}

	assert darwin_msg_bool_id(native, 'isKindOfClass:', macos.get_class('UI2PointerView'))
	assert darwin_msg_bool_id(label_native, 'isKindOfClass:', macos.get_class('UI2PointerLabel'))
	assert darwin_msg_bool_id(decorative_native, 'isKindOfClass:',
		macos.get_class('UI2PointerChildView'))
	assert darwin_responds_to(native, 'accessibilityPerformPress')
	register_pointer(native, el)
	pointer := u64(voidptr(native))
	mut st := state()
	assert (st.pointer_buttons[pointer] or { false })
	assert (st.pointer_ids[pointer] or { '' }) == 'save_card'

	disabled := Element{
		...el
		enabled: false
	}
	register_pointer(native, disabled)
	assert pointer !in st.pointer_buttons
	assert pointer !in st.pointer_ids
}

fn test_macos_the_cursor_comes_from_the_view_under_the_pointer() {
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	ensure_runtime_classes()
	// A button with a hand cursor and a label in it, as a dialog over an
	// editor has: over the label the button's hand shows, whatever is behind.
	el := Element{
		...button_view('cursor_save', rect(0, 0, 160, 48), BoxStyle{}, [
			label('cursor_save_label', 'Save', rect(12, 12, 136, 24), TextStyle{}),
		])
		cursor: cursor_pointing_hand
	}
	native := native_create_element(el)
	label_native := native_create_element(el.children[0])
	plain := native_create_element(view('cursor_plain', rect(0, 0, 20, 20), BoxStyle{},
		[]Element{}))
	field := native_create_element(text_area('cursor_text', 'hello', rect(0, 0, 100, 40),
		BoxStyle{}, TextStyle{}))
	defer {
		macos.release(native)
		macos.release(label_native)
		macos.release(plain)
		macos.release(field)
	}
	macos.msg_void1(native, 'addSubview:', label_native)
	register_pointer(native, el)
	assert native_cursor_for_view(label_native) == cursor_pointing_hand
	assert native_cursor_for_view(native) == cursor_pointing_hand
	// Nothing that names a cursor: the arrow, not a text view's I-beam.
	assert native_cursor_for_view(plain) == 'arrow'
	// Text that can be edited keeps AppKit's own cursor.
	mut inner := field
	if !darwin_msg_bool_id(inner, 'isKindOfClass:', macos.get_class('NSTextView')) {
		inner = macos.msg_id(field, 'documentView')
	}
	assert native_cursor_for_view(inner) == ''
	// Under the root, ui's own views get the arrow, as the bare root does; a
	// view an embedder added, as a webview, keeps the cursor it sets itself.
	root := native_new_object('NSView')
	foreign := native_new_object('NSView')
	foreign_child := native_new_object('NSView')
	macos.msg_void1(root, 'addSubview:', plain)
	macos.msg_void1(root, 'addSubview:', foreign)
	macos.msg_void1(foreign, 'addSubview:', foreign_child)
	mut st := state()
	previous_root := st.root_view
	st.root_view = root
	st.nodes['cursor_plain'] = plain
	defer {
		st.root_view = previous_root
		st.nodes.delete('cursor_plain')
		macos.release(foreign_child)
		macos.release(foreign)
		macos.release(root)
	}
	assert native_cursor_for_view(root) == 'arrow'
	assert native_cursor_for_view(plain) == 'arrow'
	assert native_cursor_for_view(foreign) == ''
	assert native_cursor_for_view(foreign_child) == ''
}

fn test_macos_a_render_leaves_the_cursor_of_a_drag_alone() {
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	ensure_runtime_classes()
	root := native_create_element(view('cursor_root', rect(0, 0, 100, 100), BoxStyle{}, []Element{}))
	el := Element{
		...view('cursor_target', rect(0, 0, 100, 100), BoxStyle{}, []Element{})
		cursor: cursor_pointing_hand
	}
	target := native_create_element(el)
	macos.msg_void1(root, 'addSubview:', target)
	register_pointer(target, el)
	mut st := state()
	previous_root := st.root_view
	st.root_view = root
	cursor_class := macos.get_class('NSCursor')
	previous_cursor := macos.msg_id(cursor_class, 'currentCursor')
	defer {
		macos.msg_void(previous_cursor, 'set')
		st.root_view = previous_root
		st.cursor_ids.delete(u64(voidptr(target)))
		macos.release(target)
		macos.release(root)
	}
	dragging := native_cursor('resize_ew')
	hand := native_cursor(cursor_pointing_hand)
	assert dragging != hand
	macos.msg_void(dragging, 'set')
	inside := DarwinPoint{
		x: 50
		y: 50
	}
	native_update_cursor_after_render(inside, 1)
	assert macos.msg_id(cursor_class, 'currentCursor') == dragging
	// Released outside the root: not ui's cursor to change either.
	native_update_cursor_after_render(DarwinPoint{
		x: 500
		y: 500
	}, 0)
	assert macos.msg_id(cursor_class, 'currentCursor') == dragging
	native_update_cursor_after_render(inside, 0)
	assert macos.msg_id(cursor_class, 'currentCursor') == hand
}
}
