module ui

fn test_atk_constants_match_verified_header_values() {
	assert atk_role_invalid == 0
	assert atk_role_alert == 2
	assert atk_role_calendar == 5
	assert atk_role_check_box == 7
	assert atk_role_color_chooser == 9
	assert atk_role_combo_box == 11
	assert atk_role_dialog == 16
	assert atk_role_drawing_area == 18
	assert atk_role_image == 26
	assert atk_role_label == 28
	assert atk_role_list == 30
	assert atk_role_list_item == 31
	assert atk_role_menu == 32
	assert atk_role_menu_item == 34
	assert atk_role_page_tab == 36
	assert atk_role_page_tab_list == 37
	assert atk_role_panel == 38
	assert atk_role_password_text == 39
	assert atk_role_progress_bar == 41
	assert atk_role_push_button == 42
	assert atk_role_radio_button == 43
	assert atk_role_scroll_bar == 47
	assert atk_role_scroll_pane == 48
	assert atk_role_separator == 49
	assert atk_role_slider == 50
	assert atk_role_spin_button == 52
	assert atk_role_statusbar == 53
	assert atk_role_table == 54
	assert atk_role_text == 60
	assert atk_role_toggle_button == 61
	assert atk_role_tool_bar == 62
	assert atk_role_tool_tip == 63
	assert atk_role_tree == 64
	assert atk_role_unknown == 66
	assert atk_role_window == 68
	assert atk_role_application == 73
	assert atk_role_entry == 77
	assert atk_role_heading == 81
	assert atk_role_link == 86

	assert atk_state_checked == 4
	assert atk_state_enabled == 7
	assert atk_state_expanded == 9
	assert atk_state_focusable == 10
	assert atk_state_focused == 11
	assert atk_state_sensitive == 22
	assert atk_state_showing == 23
	assert atk_state_visible == 28
	assert atk_state_invalid_entry == 33
	assert atk_relation_described_by == 14

	// Guard against historical enum misalignments.
	assert atk_role_unknown != atk_role_invalid
	assert atk_role_list != atk_role_combo_box
	assert atk_role_push_button != atk_role_tool_bar
	assert atk_state_checked != 5
	assert atk_state_enabled != 8
	assert atk_state_focused != atk_state_focusable
	assert atk_state_sensitive != 29
}

fn test_every_element_kind_maps_to_defined_atk_role() {
	expected := {
		Kind.screen:         atk_role_window
		Kind.view:           atk_role_panel
		Kind.label:          atk_role_label
		Kind.image:          atk_role_image
		Kind.button:         atk_role_push_button
		Kind.checkbox:       atk_role_check_box
		Kind.dropdown:       atk_role_combo_box
		Kind.text_field:     atk_role_entry
		Kind.text_area:      atk_role_text
		Kind.scroll:         atk_role_scroll_pane
		Kind.slider:         atk_role_slider
		Kind.switch_control: atk_role_toggle_button
		Kind.toggle_button:  atk_role_toggle_button
		Kind.opengl:         atk_role_drawing_area
	}
	assert expected.len == 14
	for kind, want in expected {
		got_kind := atspi_role_for_kind(kind)
		assert got_kind == want, 'atspi_role_for_kind(${kind}) = ${got_kind}, want ${want}'
		assert got_kind != atk_role_unknown && got_kind != atk_role_invalid
		got_el := atspi_role_for_element(Element{
			kind: kind
		})
		assert got_el == want, 'atspi_role_for_element(${kind}) = ${got_el}, want ${want}'
	}

	// Specialized element properties without explicit accessibility_role.
	assert atspi_role_for_element(Element{
		kind:            .view
		button_behavior: true
	}) == atk_role_push_button
	assert atspi_role_for_element(Element{
		kind:   .text_field
		secure: true
	}) == atk_role_password_text

	// Constructor helpers preserve valid non-unknown roles.
	box := BoxStyle{}
	style := TextStyle{}
	frame := rect(0, 0, 100, 32)
	assert atspi_role_for_element(button('b1', 'Save', frame, box, style)) == atk_role_push_button
	assert atspi_role_for_element(checkbox('c1', 'Agree', true, frame, style)) == atk_role_check_box
	assert atspi_role_for_element(dropdown('d1', 'A', ['A', 'B'], frame, box, style)) == atk_role_combo_box
	assert atspi_role_for_element(text_field('t1', 'Email', '', frame, box, style, 0)) == atk_role_entry
	assert atspi_role_for_element(with_secure_entry(text_field('p1', 'Pass', '', frame,
		box, style, 0))) == atk_role_password_text
	assert atspi_role_for_element(text_area('ta1', 'Notes', frame, box, style)) == atk_role_text
	assert atspi_role_for_element(slider(SliderConfig{ id: 's1', frame: frame })) == atk_role_slider
	assert atspi_role_for_element(switch_control(SwitchConfig{ id: 'sw1', frame: frame })) == atk_role_toggle_button
	assert atspi_role_for_element(toggle_button(ToggleButtonConfig{
		id:    'tb1'
		title: 'Bold'
		frame: frame
	})) == atk_role_push_button
	assert atspi_role_for_element(button_view('bv1', frame, box, [])) == atk_role_push_button
}

fn test_aria_role_overrides_and_fail_closed_unknown_roles() {
	aria_cases := {
		'button':           atk_role_push_button
		'  Button  ':       atk_role_push_button
		'togglebutton':     atk_role_toggle_button
		'toggle_button':    atk_role_toggle_button
		'switch':           atk_role_toggle_button
		'CHECKBOX':         atk_role_check_box
		'radio':            atk_role_radio_button
		'slider':           atk_role_slider
		'spinbutton':       atk_role_spin_button
		'combobox':         atk_role_combo_box
		'progressbar':      atk_role_progress_bar
		'textbox':          atk_role_entry
		'text_field':       atk_role_entry
		'entry':            atk_role_entry
		'searchbox':        atk_role_entry
		'password':         atk_role_password_text
		'textarea':         atk_role_text
		'text_area':        atk_role_text
		'document':         atk_role_text
		'text':             atk_role_label
		'label':            atk_role_label
		'note':             atk_role_label
		'heading':          atk_role_heading
		'img':              atk_role_image
		'image':            atk_role_image
		'link':             atk_role_link
		'list':             atk_role_list
		'listbox':          atk_role_list
		'listitem':         atk_role_list_item
		'option':           atk_role_list_item
		'treeitem':         atk_role_list_item
		'row':              atk_role_list_item
		'cell':             atk_role_list_item
		'gridcell':         atk_role_list_item
		'columnheader':     atk_role_list_item
		'menu':             atk_role_menu
		'menubar':          atk_role_menu
		'menuitem':         atk_role_menu_item
		'menuitemcheckbox': atk_role_menu_item
		'menuitemradio':    atk_role_menu_item
		'tab':              atk_role_page_tab
		'tablist':          atk_role_page_tab_list
		'toolbar':          atk_role_tool_bar
		'tooltip':          atk_role_tool_tip
		'tree':             atk_role_tree
		'table':            atk_role_table
		'grid':             atk_role_table
		'dialog':           atk_role_dialog
		'alertdialog':      atk_role_dialog
		'alert':            atk_role_alert
		'status':           atk_role_statusbar
		'log':              atk_role_statusbar
		'group':            atk_role_panel
		'radiogroup':       atk_role_panel
		'rowgroup':         atk_role_panel
		'form':             atk_role_panel
		'panel':            atk_role_panel
		'region':           atk_role_panel
		'navigation':       atk_role_panel
		'search':           atk_role_panel
		'presentation':     atk_role_panel
		'none':             atk_role_panel
		'scrollbar':        atk_role_scroll_bar
		'separator':        atk_role_separator
		'calendar':         atk_role_calendar
		'colorchooser':     atk_role_color_chooser
		'canvas':           atk_role_drawing_area
		'window':           atk_role_window
	}
	for role_str, want in aria_cases {
		got := atspi_role_for_aria(role_str)
		assert got == want, 'atspi_role_for_aria(${role_str}) = ${got}, want ${want}'
		got_el := atspi_role_for_element(Element{
			kind:               .view
			accessibility_role: role_str
		})
		assert got_el == want, 'override on view for ${role_str} = ${got_el}, want ${want}'
	}

	// Whitespace-only accessibility_role falls back to Element.kind.
	assert atspi_role_for_element(Element{
		kind:               .slider
		accessibility_role: '   '
	}) == atk_role_slider

	// Unknown explicit ARIA roles fail closed to atk_role_unknown (never 0 / invalid,
	// and never silently inheriting the underlying Element.kind).
	for bad in ['', '   ', 'unknown', 'not_a_real_role', 'custom_widget'] {
		got := atspi_role_for_aria(bad)
		assert got == atk_role_unknown, 'atspi_role_for_aria(${bad}) = ${got}, want ${atk_role_unknown}'
		assert got != atk_role_invalid
	}
	assert atspi_role_for_element(Element{
		kind:               .button
		accessibility_role: 'unrecognized_role'
	}) == atk_role_unknown
}

fn test_effective_accessible_name_priority_and_secure_fields() {
	assert atspi_effective_name(Element{
		kind:                .button
		id:                  'save_btn'
		text:                'Save'
		accessibility_label: 'Save document'
	}) == 'Save document'
	assert atspi_effective_name(Element{
		kind:                .button
		id:                  'save_btn'
		text:                'Save'
		accessibility_label: '   '
	}) == 'Save'
	assert atspi_effective_name(Element{
		kind: .button
		id:   'save_btn'
		text: '  '
	}) == 'save_btn'
	assert atspi_effective_name(Element{
		kind: .view
	}) == ''

	// Secure text fields never expose raw password text as accessible name.
	assert atspi_effective_name(Element{
		kind:   .text_field
		id:     'password_input'
		text:   'top-secret-pass'
		secure: true
	}) == 'password_input'
	assert atspi_effective_name(Element{
		kind:                .text_field
		id:                  'password_input'
		text:                'top-secret-pass'
		secure:              true
		accessibility_label: 'Account password'
	}) == 'Account password'
}

fn test_state_snapshot_focus_enabled_checked_expanded_and_invalid() {
	focused_field := atspi_state_snapshot(Element{
		kind:                .text_field
		id:                  'email'
		accessibility_label: 'Email address'
	}, 'email', true)
	assert focused_field.name == 'Email address'
	assert focused_field.role == atk_role_entry
	assert focused_field.visible
	assert focused_field.enabled
	assert focused_field.focusable
	assert focused_field.focused
	assert !focused_field.checked
	assert !focused_field.expanded
	assert focused_field.invalid
	states := focused_field.active_states()
	assert atk_state_visible in states
	assert atk_state_showing in states
	assert atk_state_enabled in states
	assert atk_state_sensitive in states
	assert atk_state_focusable in states
	assert atk_state_focused in states
	assert atk_state_invalid_entry in states
	assert atk_state_checked !in states

	// Disabled or hidden elements cannot be focusable or focused.
	disabled_btn := atspi_state_snapshot(Element{
		kind:    .button
		id:      'submit'
		text:    'Submit'
		enabled: false
		focused: true
	}, 'submit', false)
	assert !disabled_btn.enabled
	assert !disabled_btn.focusable
	assert !disabled_btn.focused
	disabled_states := disabled_btn.active_states()
	assert atk_state_enabled !in disabled_states
	assert atk_state_sensitive !in disabled_states
	assert atk_state_focused !in disabled_states

	hidden_btn := atspi_state_snapshot(Element{
		kind:    .button
		id:      'ghost'
		text:    'Ghost'
		hidden:  true
		focused: true
	}, 'ghost', false)
	assert !hidden_btn.visible
	assert !hidden_btn.focusable
	assert !hidden_btn.focused
	hidden_states := hidden_btn.active_states()
	assert atk_state_visible !in hidden_states
	assert atk_state_showing !in hidden_states

	// Native toggle kinds trust el.checked even if accessibility_value lags behind.
	unchecked_box := atspi_state_snapshot(Element{
		kind:                .checkbox
		id:                  'agree'
		checked:             false
		accessibility_value: 'checked'
	}, '', false)
	assert !unchecked_box.checked

	// Composed ARIA controls parse value tokens accurately without false positives.
	radio_on := atspi_state_snapshot(Element{
		kind:                .view
		id:                  'plan_pro'
		accessibility_role:  'radio'
		accessibility_value: 'checked'
	}, '', false)
	assert radio_on.checked
	assert radio_on.focusable

	radio_off := atspi_state_snapshot(Element{
		kind:                .view
		id:                  'plan_free'
		accessibility_role:  'radio'
		accessibility_value: 'unchecked'
	}, '', false)
	assert !radio_off.checked

	disclosure := atspi_state_snapshot(Element{
		kind:                .view
		id:                  'details'
		accessibility_role:  'button'
		accessibility_value: 'expanded, mixed'
	}, '', false)
	assert disclosure.expanded
	assert atk_state_expanded in disclosure.active_states()

	static_lbl := atspi_state_snapshot(Element{
		kind: .label
		id:   'title'
		text: 'Settings'
	}, '', false)
	assert !static_lbl.focusable
	assert !static_lbl.focused
}

fn test_tree_tracker_add_update_remove_and_state_transitions() {
	mut tracker := AtspiTreeTracker{}
	box := BoxStyle{}
	style := TextStyle{}
	frame := rect(0, 0, 120, 32)

	frame1 := screen(0xffffff, [
		view('form', frame, box, [
			text_field('email', 'Email', '', frame, box, style, 0),
			label('email_err', 'Required', frame, style),
			checkbox('agree', 'Accept', false, frame, style),
			dropdown('country', 'US', ['US', 'CA'], frame, box, style),
			Element{
				kind:   .button
				id:     'secret_hidden'
				text:   'Hidden'
				hidden: true
			},
		]),
	])

	diff1 := tracker.sync_tree(frame1, AtspiSyncState{
		focused_id:   'email'
		invalid_ids:  {
			'email': true
		}
		described_by: {
			'email': 'email_err'
		}
	})
	// Hidden subtree and unnamed screen root are excluded; named nodes are tracked.
	assert diff1.added.len == 5
	assert diff1.updated.len == 0
	assert diff1.removed.len == 0
	assert tracker.len() == 5
	assert tracker.snapshot('secret_hidden') == none
	email1 := tracker.snapshot('email') or { panic('missing email snapshot') }
	assert email1.parent_id == 'form'
	assert email1.focused
	assert email1.invalid
	assert email1.described_by == 'email_err'

	// Identical frame emits zero diff so no spurious AT-SPI signals fire.
	diff_noop := tracker.sync_tree(frame1, AtspiSyncState{
		focused_id:   'email'
		invalid_ids:  {
			'email': true
		}
		described_by: {
			'email': 'email_err'
		}
	})
	assert diff_noop.added.len == 0
	assert diff_noop.updated.len == 0
	assert diff_noop.removed.len == 0

	// Frame 2: focus moves to agree, agree becomes checked, email clears invalid and
	// error label disappears, country dropdown opens, and email gets a new label.
	frame2 := screen(0xffffff, [
		view('form', frame, box, [
			Element{
				kind:                .text_field
				id:                  'email'
				accessibility_label: 'Work Email'
			},
			checkbox('agree', 'Accept', true, frame, style),
			dropdown('country', 'US', ['US', 'CA'], frame, box, style),
		]),
	])
	diff2 := tracker.sync_tree(frame2, AtspiSyncState{
		focused_id:       'agree'
		open_dropdown_id: 'country'
	})
	assert diff2.added.len == 0
	assert diff2.removed == ['email_err']
	assert diff2.updated.len == 3
	assert tracker.len() == 4

	mut by_id := map[string]AtspiNodeDiff{}
	for upd in diff2.updated {
		by_id[upd.id] = upd
	}
	email_upd := by_id['email'] or { panic('missing email update') }
	assert email_upd.name_changed
	assert !email_upd.role_changed
	assert email_upd.described_by_changed
	assert email_upd.snapshot.name == 'Work Email'
	assert email_upd.state_changes == [
		AtspiStateChange{
			state: atk_state_focused
			value: false
		},
		AtspiStateChange{
			state: atk_state_invalid_entry
			value: false
		},
	]

	agree_upd := by_id['agree'] or { panic('missing agree update') }
	assert agree_upd.state_changes == [
		AtspiStateChange{
			state: atk_state_focused
			value: true
		},
		AtspiStateChange{
			state: atk_state_checked
			value: true
		},
	]

	country_upd := by_id['country'] or { panic('missing country update') }
	assert country_upd.state_changes == [
		AtspiStateChange{
			state: atk_state_expanded
			value: true
		},
	]

	// Frame 3: disabling agree transitions enabled, sensitive, focusable, and focused.
	frame3 := screen(0xffffff, [
		view('form', frame, box, [
			Element{
				kind:                .text_field
				id:                  'email'
				accessibility_label: 'Work Email'
			},
			Element{
				kind:                .checkbox
				id:                  'agree'
				text:                'Accept'
				checked:             true
				enabled:             false
				accessibility_role:  'checkbox'
				accessibility_label: 'Accept'
			},
			dropdown('country', 'US', ['US', 'CA'], frame, box, style),
		]),
	])
	diff3 := tracker.sync_tree(frame3, AtspiSyncState{
		focused_id: 'agree'
	})
	mut agree_disable := AtspiNodeDiff{}
	for upd in diff3.updated {
		if upd.id == 'agree' {
			agree_disable = upd
		}
	}
	assert agree_disable.state_changes == [
		AtspiStateChange{
			state: atk_state_enabled
			value: false
		},
		AtspiStateChange{
			state: atk_state_sensitive
			value: false
		},
		AtspiStateChange{
			state: atk_state_focusable
			value: false
		},
		AtspiStateChange{
			state: atk_state_focused
			value: false
		},
	]

	// Duplicate and empty ids are ignored safely by sync_snapshots.
	dup_diff := tracker.sync_snapshots([
		AtspiStateSnapshot{
			id:   ''
			name: 'skip'
			role: atk_role_panel
		},
		AtspiStateSnapshot{
			id:   'only'
			name: 'First'
			role: atk_role_push_button
		},
		AtspiStateSnapshot{
			id:   'only'
			name: 'Duplicate'
			role: atk_role_label
		},
	])
	assert dup_diff.added.len == 1
	assert dup_diff.added[0].name == 'First'
	assert dup_diff.removed == ['agree', 'country', 'email', 'form']

	// clear returns sorted remaining ids and empties the tracker.
	cleared := tracker.clear()
	assert cleared == ['only']
	assert tracker.len() == 0
	assert tracker.snapshot('only') == none
}

fn test_tree_tracker_role_parent_and_visibility_changes() {
	mut tracker := AtspiTreeTracker{}
	d1 := tracker.sync_snapshots([
		AtspiStateSnapshot{
			id:        'item'
			parent_id: 'group_a'
			name:      'Mode'
			role:      atk_role_push_button
			visible:   true
			enabled:   true
			focusable: true
		},
	])
	assert d1.added.len == 1

	d2 := tracker.sync_snapshots([
		AtspiStateSnapshot{
			id:        'item'
			parent_id: 'group_b'
			name:      'Mode'
			role:      atk_role_toggle_button
			visible:   false
			enabled:   true
			focusable: false
		},
	])
	assert d2.updated.len == 1
	upd := d2.updated[0]
	assert !upd.name_changed
	assert upd.role_changed
	assert upd.parent_changed
	assert upd.state_changes == [
		AtspiStateChange{
			state: atk_state_visible
			value: false
		},
		AtspiStateChange{
			state: atk_state_showing
			value: false
		},
		AtspiStateChange{
			state: atk_state_focusable
			value: false
		},
	]
}

fn test_tree_tracker_children_of_a_repeated_id_keep_their_kept_ancestor() {
	mut tracker := AtspiTreeTracker{}
	diff := tracker.sync_tree(Element{
		kind:     .view
		id:       'root'
		children: [
			Element{
				kind: .view
				id:   'x'
			},
			Element{
				kind:     .view
				id:       'x'
				children: [
					Element{
						kind: .label
						id:   'c'
					},
				]
			},
		]
	}, AtspiSyncState{})
	assert diff.added.map(it.id) == ['root', 'x', 'c']
	// The second 'x' is dropped, so 'c' hangs under 'root', not under the first 'x'.
	assert diff.added.map(it.parent_id) == ['', 'root', 'root']
}

fn atspi_test_live_checked(id string) ?bool {
	return match id {
		'agree', 'plain' { true }
		'mute' { false }
		else { none }
	}
}

fn test_tree_tracker_reports_the_live_value_of_toggle_kinds() {
	tree := Element{
		kind:     .view
		id:       'form'
		children: [
			checkbox('agree', 'Accept', false, rect(0, 0, 120, 32), TextStyle{}),
			Element{
				kind:    .switch_control
				id:      'mute'
				checked: true
			},
			Element{
				kind:    .toggle_button
				id:      'bold'
				checked: true
			},
			Element{
				kind: .button
				id:   'plain'
			},
		]
	}
	mut tracker := AtspiTreeTracker{}
	declared := tracker.sync_tree(tree, AtspiSyncState{})
	assert declared.added.map(it.id) == ['form', 'agree', 'mute', 'bold', 'plain']
	assert declared.added.map(it.checked) == [false, false, true, true, false]

	// The same declared tree after a click changed what two toggles show.
	live := tracker.sync_tree(tree, AtspiSyncState{
		live_checked: atspi_test_live_checked
	})
	assert live.added.len == 0
	assert live.removed.len == 0
	assert live.updated.map(it.id) == ['agree', 'mute']
	assert live.updated[0].state_changes == [
		AtspiStateChange{
			state: atk_state_checked
			value: true
		},
	]
	assert live.updated[1].state_changes == [
		AtspiStateChange{
			state: atk_state_checked
			value: false
		},
	]
	// 'bold' is not mounted, so its declared value stands; 'plain' is no toggle kind.
	assert (tracker.snapshot('bold') or { panic('missing bold') }).checked
	assert !(tracker.snapshot('plain') or { panic('missing plain') }).checked
}

fn test_atspi_stub_hooks_are_safe_noops_when_bridge_disabled() {
	$if !(linux && ui_linux_atspi ?&& !ui_headless ?) {
		assert !atspi_bridge_enabled()
		atspi_set_described_by('email', 'email_err')
		atspi_set_invalid('email', true)
		atspi_sync_frame(screen(0xffffff, []), 'email', '')
		atspi_clear_frame()
	}
}

$if linux && (ui_linux_atspi ?&& !ui_headless ?) {
	@[typedef]
	struct C.GObject {}

	fn C.atk_get_root() voidptr
	fn C.atk_object_get_name(obj voidptr) &char
	fn C.atk_object_get_role(obj voidptr) int
	fn C.atk_object_get_n_accessible_children(obj voidptr) int
	fn C.atk_object_ref_accessible_child(obj voidptr, index int) voidptr
	fn C.atk_object_ref_state_set(obj voidptr) voidptr
	fn C.atk_object_ref_relation_set(obj voidptr) voidptr
	fn C.atk_state_set_contains_state(states voidptr, state_type int) int
	fn C.atk_relation_set_contains_target(set voidptr, relationship int, target voidptr) int
	fn C.g_object_weak_ref(obj voidptr, cb fn (voidptr, &C.GObject), data voidptr)
	fn C.g_signal_connect_data(obj voidptr, signal &char, callback voidptr, data voidptr, destroy voidptr, flags int) u64

	struct AtspiTestSignals {
	mut:
		events []string
	}

	// GLib calls these with C's own types, so each parameter keeps C's width.
	fn atspi_test_state_cb(_ &C.AtkObject, state_name &char, active i32, data voidptr) {
		mut log := unsafe { &AtspiTestSignals(data) }
		log.events << '${unsafe { cstring_to_vstring(state_name) }}:${active}'
	}

	fn atspi_test_child_cb(_ &C.AtkObject, index u32, child voidptr, data voidptr) {
		mut log := unsafe { &AtspiTestSignals(data) }
		log.events << '${index}:${unsafe { cstring_to_vstring(C.atk_object_get_name(child)) }}'
	}

	fn atspi_test_finalized_cb(data voidptr, _ &C.GObject) {
		unsafe { *(&int(data)) += 1 }
	}

	fn atspi_test_notify_cb(_ &C.GObject, _ voidptr, data voidptr) {
		unsafe { *(&int(data)) += 1 }
	}

	// atspi_test_children walks a parent the way an AT-SPI2 client does.
	fn atspi_test_children(obj voidptr) []voidptr {
		mut out := []voidptr{}
		for i in 0 .. C.atk_object_get_n_accessible_children(obj) {
			child := C.atk_object_ref_accessible_child(obj, i)
			out << child
			C.g_object_unref(child)
		}
		return out
	}

	fn atspi_test_previous_root() &C.AtkObject {
		// Bridge cleanup still queries the live tree after a callback change.
		return atspi_root()
	}

	fn test_linux_native_atspi_objects_relations_and_notifications() {
		assert atspi_bridge_enabled()
		atspi_clear_frame()
		mut util := unsafe { &C.AtkUtilClass(C.g_type_class_ref(C.atk_util_get_type())) }
		previous := util.get_root
		util.get_root = atspi_test_previous_root
		defer {
			atspi_clear_frame()
			util.get_root = previous
			C.g_type_class_unref(util)
		}
		// Until a window's first frame has looked for a bus, a frame asks for the next.
		assert atspi_pump()
		atspi_set_invalid('email', true)
		atspi_set_described_by('email', 'email_err')
		box := BoxStyle{}
		style := TextStyle{}
		frame := rect(0, 0, 120, 32)
		tree1 := screen(0xffffff, [
			view('form', frame, box, [
				Element{
					kind:                .text_field
					id:                  'email'
					accessibility_label: 'Email'
				},
				Element{
					kind:               .label
					id:                 'email_err'
					text:               'Invalid email'
					accessibility_role: 'alert'
				},
				checkbox('agree', 'Accept', false, frame, style),
				Element{
					kind:               .button
					id:                 'bad_role'
					accessibility_role: 'nonexistent_role'
				},
			]),
		])
		atspi_sync_frame(tree1, 'email', '')
		mut rt := unsafe { atspi_runtime_singleton }
		email_obj := rt.objects['email'] or { panic('missing email AtkObject') }
		err_obj := rt.objects['email_err'] or { panic('missing email_err AtkObject') }
		agree_obj := rt.objects['agree'] or { panic('missing agree AtkObject') }
		form_obj := rt.objects['form'] or { panic('missing form AtkObject') }
		bad_obj := rt.objects['bad_role'] or { panic('missing bad_role AtkObject') }

		assert unsafe { cstring_to_vstring(C.atk_object_get_name(email_obj)) } == 'Email'
		assert C.atk_object_get_role(email_obj) == atk_role_entry
		assert C.atk_object_get_parent(email_obj) == form_obj
		assert C.atk_object_get_role(err_obj) == atk_role_alert
		assert C.atk_object_get_role(bad_obj) == atk_role_unknown

		// A client starts at ATK's root and reaches every object through child lists.
		root_obj := C.atk_get_root()
		assert !isnil(root_obj)
		assert root_obj == rt.root
		assert C.atk_object_get_role(root_obj) == atk_role_application
		assert unsafe { cstring_to_vstring(C.atk_object_get_name(root_obj)) } == arguments()[0].all_after_last('/')
		assert atspi_test_children(root_obj) == [form_obj]
		assert C.atk_object_get_parent(form_obj) == root_obj
		assert atspi_test_children(form_obj) == [email_obj, err_obj, agree_obj, bad_obj]
		assert atspi_test_children(email_obj).len == 0
		assert isnil(C.atk_object_ref_accessible_child(form_obj, 4))
		assert isnil(C.atk_object_ref_accessible_child(form_obj, -1))

		states := C.atk_object_ref_state_set(email_obj)
		defer {
			C.g_object_unref(states)
		}
		assert C.atk_state_set_contains_state(states, atk_state_focused) != 0
		assert C.atk_state_set_contains_state(states, atk_state_invalid_entry) != 0
		assert C.atk_state_set_contains_state(states, atk_state_enabled) != 0

		rels := C.atk_object_ref_relation_set(email_obj)
		defer {
			C.g_object_unref(rels)
		}
		assert C.atk_relation_set_contains_target(rels, atk_relation_described_by, err_obj) != 0

		mut email_log := AtspiTestSignals{}
		mut agree_log := AtspiTestSignals{}
		mut gone_log := AtspiTestSignals{}
		mut came_log := AtspiTestSignals{}
		// GLib takes every handler as a GCallback, which an untyped pointer converts to.
		state_cb := voidptr(atspi_test_state_cb)
		child_cb := voidptr(atspi_test_child_cb)
		assert C.g_signal_connect_data(email_obj, c'state-change', state_cb, &email_log,
			unsafe { nil }, 0) != 0
		assert C.g_signal_connect_data(agree_obj, c'state-change', state_cb, &agree_log,
			unsafe { nil }, 0) != 0
		assert C.g_signal_connect_data(form_obj, c'children-changed::remove', child_cb,
			&gone_log, unsafe { nil }, 0) != 0
		assert C.g_signal_connect_data(form_obj, c'children-changed::add', child_cb, &came_log,
			unsafe { nil }, 0) != 0

		mut err_finalized := 0
		C.g_object_weak_ref(err_obj, atspi_test_finalized_cb, &err_finalized)
		mut email_renamed := 0
		mut email_new_role := 0
		notify_cb := voidptr(atspi_test_notify_cb)
		assert C.g_signal_connect_data(email_obj, c'notify::accessible-name', notify_cb,
			&email_renamed, unsafe { nil }, 0) != 0
		assert C.g_signal_connect_data(email_obj, c'notify::accessible-role', notify_cb,
			&email_new_role, unsafe { nil }, 0) != 0

		atspi_set_invalid('email', false)
		atspi_set_described_by('email', '')
		tree2 := screen(0xffffff, [
			view('form', frame, box, [
				Element{
					kind:                .text_field
					id:                  'email'
					accessibility_label: 'Work Email'
				},
				checkbox('agree', 'Accept', true, frame, style),
			]),
		])
		atspi_sync_frame(tree2, 'agree', '')
		assert unsafe { cstring_to_vstring(C.atk_object_get_name(email_obj)) } == 'Work Email'
		assert email_renamed == 1
		assert email_new_role == 0
		assert email_log.events == ['focused:0', 'invalid-entry:0']
		assert agree_log.events == ['focused:1', 'checked:1']
		assert err_finalized == 1
		assert 'email_err' !in rt.objects
		// Removed children are reported from the end, and kept ones are left alone.
		assert atspi_test_children(form_obj) == [email_obj, agree_obj]
		assert gone_log.events == ['3:bad_role', '1:Invalid email']
		assert came_log.events.len == 0

		// A new child in the middle is added at its place in tree order, and a new
		// role on a kept object is notified.
		gone_log.events.clear()
		tree3 := screen(0xffffff, [
			view('form', frame, box, [
				Element{
					kind:                .text_field
					id:                  'email'
					accessibility_label: 'Work Email'
					accessibility_role:  'combobox'
				},
				label('hint', 'Hint', frame, style),
				checkbox('agree', 'Accept', true, frame, style),
			]),
		])
		atspi_sync_frame(tree3, 'agree', '')
		assert C.atk_object_get_role(email_obj) == atk_role_combo_box
		assert email_new_role == 1
		assert email_renamed == 1
		hint_obj := rt.objects['hint'] or { panic('missing hint AtkObject') }
		assert atspi_test_children(form_obj) == [email_obj, hint_obj, agree_obj]
		assert gone_log.events.len == 0
		assert came_log.events == ['1:Hint']

		// Swapped children are reported whole, and a child moved under a new parent
		// leaves the old list.
		came_log.events.clear()
		tree4 := screen(0xffffff, [
			view('form', frame, box, [
				checkbox('agree', 'Accept', true, frame, style),
				Element{
					kind:                .text_field
					id:                  'email'
					accessibility_label: 'Work Email'
				},
				view('box', frame, box, [
					label('hint', 'Hint', frame, style),
				]),
			]),
		])
		atspi_sync_frame(tree4, 'agree', '')
		box_obj := rt.objects['box'] or { panic('missing box AtkObject') }
		assert atspi_test_children(form_obj) == [agree_obj, email_obj, box_obj]
		assert atspi_test_children(box_obj) == [hint_obj]
		assert C.atk_object_get_parent(hint_obj) == box_obj
		assert gone_log.events == ['2:Accept', '1:Hint', '0:Work Email']
		assert came_log.events == ['0:Accept', '1:Work Email', '2:box']

		// On the bus the loop sleeps at most 50 ms, or 1 ms for the counted sleeps
		// after an answer; off the bus the cap steps aside.
		on_bus := rt.bus_state == 1
		if on_bus {
			rt.hot = 2
			assert atspi_frame_sleep() == 0.001
			assert rt.hot == 1
			rt.hot = 0
			assert atspi_frame_sleep() == 0.05
		} else {
			assert atspi_frame_sleep() == -1.0
		}

		// atspi_clear_frame reports the last top-level child, leaves the bus and
		// releases every object and the root, so ATK has no root until the next
		// window.
		mut root_log := AtspiTestSignals{}
		assert C.g_signal_connect_data(root_obj, c'children-changed::remove', child_cb,
			&root_log, unsafe { nil }, 0) != 0
		mut root_finalized := 0
		C.g_object_weak_ref(root_obj, atspi_test_finalized_cb, &root_finalized)
		mut objects_finalized := 0
		for obj in [form_obj, agree_obj, email_obj, box_obj, hint_obj] {
			C.g_object_weak_ref(obj, atspi_test_finalized_cb, &objects_finalized)
		}
		rt.hot = 7
		atspi_clear_frame()
		assert rt.objects.len == 0
		assert objects_finalized == 5
		assert root_log.events == ['0:form']
		assert rt.bus_state == 0
		assert rt.hot == 0
		assert atspi_frame_sleep() == -1.0
		assert isnil(rt.root)
		assert isnil(rt.util)
		assert voidptr(util.get_root) == voidptr(atspi_test_previous_root)
		assert isnil(C.atk_get_root())
		// at-spi2-atk's cleanup keeps the reference its init took, so only a root
		// that never reached a bus is finalized here.
		if !on_bus {
			assert root_finalized == 1
		}

		// A second window gets a new root and registers again. Closing it with a
		// DESCRIBED_BY relation and an invalid id in place releases those too.
		util.get_root = previous
		atspi_set_invalid('email', true)
		atspi_set_described_by('email', 'email_err')
		atspi_sync_frame(tree1, 'email', '')
		root2_obj := C.atk_get_root()
		assert !isnil(root2_obj)
		assert root2_obj == rt.root
		form2_obj := rt.objects['form'] or { panic('missing second form AtkObject') }
		assert atspi_test_children(root2_obj) == [form2_obj]
		assert (rt.bus_state == 1) == on_bus
		assert (atspi_frame_sleep() >= 0) == on_bus
		// On the bus every frame asks for the next one; without a bus none does.
		assert atspi_pump() == on_bus
		assert 'email' in rt.described_targets
		mut root2_finalized := 0
		C.g_object_weak_ref(root2_obj, atspi_test_finalized_cb, &root2_finalized)
		mut objects2_finalized := 0
		for _, obj in rt.objects {
			C.g_object_weak_ref(obj, atspi_test_finalized_cb, &objects2_finalized)
		}
		// A different owner can take over while the window is still open.
		util.get_root = atspi_test_previous_root
		atspi_clear_frame()
		assert objects2_finalized == 5
		assert rt.described_targets.len == 0
		assert rt.described_by.len == 0
		assert rt.invalid_ids.len == 0
		assert rt.bus_state == 0
		assert voidptr(util.get_root) == voidptr(atspi_test_previous_root)
		assert isnil(C.atk_get_root())
		if !on_bus {
			assert root2_finalized == 1
		}
	}
}
