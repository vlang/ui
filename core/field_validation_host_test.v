module ui

$if (android || linux || freebsd || openbsd || netbsd || dragonfly || solaris || ((macos || windows) && ui_custom_rendering ?)) && !ui_headless ? {
	import gg
	import os
}

struct FieldCommitTrace {
mut:
	events []string
}

fn test_field_error_set_clear_and_timing() {
	reset_field_validation_host_state()
	defer {
		reset_field_validation_host_state()
	}

	assert field_error('email') == ''
	assert field_due_error('email') == ''
	assert !field_has_due_error('email')

	// Empty ids are ignored so they never pollute the sparse tables.
	set_field_error('', 'ignored')
	set_field_error_timing('', 'ignored', true)
	assert field_error('') == ''
	assert !field_has_due_error('')

	set_field_error('email', 'Enter a valid email address')
	assert field_error('email') == 'Enter a valid email address'
	assert field_due_error('email') == 'Enter a valid email address'
	assert field_has_due_error('email')
	assert !field_error_entry('email').app_draws_error

	// Empty message clears the error entry.
	set_field_error('email', '')
	assert field_error('email') == ''
	assert field_due_error('email') == ''
	assert !field_has_due_error('email')

	// app_draws=true hides the framework-drawn error while preserving due_error.
	set_field_error_timing('email', 'Enter a valid email address', true)
	assert field_error('email') == ''
	assert field_due_error('email') == 'Enter a valid email address'
	assert field_has_due_error('email')
	entry := field_error_entry('email')
	assert entry.shown_error == ''
	assert entry.due_error == 'Enter a valid email address'
	assert entry.app_draws_error

	// app_draws=false restores framework drawing.
	set_field_error_timing('email', 'Bad email', false)
	assert field_error('email') == 'Bad email'
	assert field_due_error('email') == 'Bad email'
	assert !field_error_entry('email').app_draws_error

	clear_field_error('email')
	assert field_error('email') == ''
	assert field_due_error('email') == ''
	assert !field_has_due_error('email')

	set_field_error_timing('email', 'Still invalid', true)
	set_field_error_timing('email', '', true)
	assert !field_has_due_error('email')
	assert !field_error_entry('email').app_draws_error
}

fn test_field_validation_snapshot_blur_and_enter_helpers() {
	reset_field_validation_host_state()
	defer {
		reset_field_validation_host_state()
	}

	mut trace := &FieldCommitTrace{}
	on_field_commit('email', fn [mut trace] (value string) {
		trace.events << 'commit:${value}'
		if !value.contains('@') {
			set_field_error('email', 'Enter a valid email address')
		} else {
			clear_field_error('email')
		}
	})

	// Blur without focus-entry snapshot or with unchanged text stays silent.
	assert !field_validation_commit_if_changed('email', 'a')
	field_validation_note_focus_enter('email', '')
	assert !field_validation_commit_if_changed('email', '')
	assert trace.events.len == 0
	assert !field_has_due_error('email')

	// Changing text before blur fires commit once and drops the snapshot.
	assert 'email' !in g_field_entry_text
	field_validation_note_focus_enter('email', '')
	assert field_validation_commit_if_changed('email', 'not-valid')
	assert trace.events == ['commit:not-valid']
	assert field_error('email') == 'Enter a valid email address'
	assert !field_validation_commit_if_changed('email', 'not-valid')
	assert trace.events.len == 1

	// Enter commits even when unchanged and reports focus retention on due error.
	assert field_validation_commit_enter('email', 'not-valid')
	assert trace.events == ['commit:not-valid', 'commit:not-valid']
	assert field_validation_should_retain_focus('email')

	// Valid Enter clears error and allows focus to leave.
	assert !field_validation_commit_enter('email', 'user@example.com')
	assert field_error('email') == ''
	assert !field_validation_should_retain_focus('email')

	// Clearing commit handler stops further notifications.
	clear_field_commit('email')
	field_validation_note_focus_enter('email', 'user@example.com')
	assert !field_validation_commit_if_changed('email', 'changed')
	assert trace.events.len == 3

	// Reset wipes errors, snapshots, and handlers together.
	set_field_error('email', 'Err')
	field_validation_note_focus_enter('email', 'changed')
	reset_field_validation_host_state()
	assert !field_has_due_error('email')
	assert 'email' !in g_field_entry_text
}

fn test_field_error_caption_rect_sits_below_field_frame() {
	field := rect(24, 80, 240, 34)
	caption := field_error_caption_rect(field)
	assert caption.x == field.x
	assert caption.y == field.y + field.height + field_error_caption_gap
	assert caption.width == field.width
	assert caption.height == font_line_height(field_error_caption_font_size)
	assert caption.height > 0
}

$if (android || linux || freebsd || openbsd || netbsd || dragonfly || solaris || ((macos || windows) && ui_custom_rendering ?)) && !ui_headless ? {
	const test_shift_modifier = u32(gg.Modifier.shift)

	// A middle click pastes the desktop's primary selection on Linux and the
	// BSDs. Without a display there is none to read, or to replace.
	fn testsuite_begin() {
		os.unsetenv('DISPLAY')
		os.unsetenv('WAYLAND_DISPLAY')
	}

	fn fvh_email_valid(value string) bool {
		at := value.index('@') or { return false }
		if at < 1 || at >= value.len - 1 {
			return false
		}
		domain := value[at + 1..]
		dot := domain.index('.') or { return false }
		return dot >= 1 && dot < domain.len - 1
	}

	fn fvh_setup_two_fields() {
		reset_clipboard_test_globals()
		reset_field_validation_host_state()
		set_test_active_field('email')
		set_test_active_field('name')
		set_test_text_kind('email', .text_field)
		set_test_text_kind('name', .text_field)
		replace_text_value('email', '')
		replace_text_editor('email', text_editor(''.clone()))
		replace_text_value('name', '')
		replace_text_editor('name', text_editor(''.clone()))
		set_test_hit_targets([
			HitTarget{
				id:          'email'
				action_id:   'email_changed'
				submit_id:   'email_submit'
				x:           20
				y:           20
				w:           200
				h:           32
				text_field:  true
				emit_change: true
			},
			HitTarget{
				id:          'name'
				action_id:   'name_changed'
				submit_id:   'name_submit'
				x:           20
				y:           80
				w:           200
				h:           32
				text_field:  true
				emit_change: true
			},
		])
	}

	// fvh_add_notes_and_plan puts a text area and a dropdown under the two fields.
	fn fvh_add_notes_and_plan() {
		set_test_active_field('notes')
		set_test_text_kind('notes', .text_area)
		replace_text_value('notes', '')
		replace_text_editor('notes', text_editor(''.clone()))
		set_test_text_area_layout('notes', TextAreaLayout{
			lines:   ['']
			width:   200
			style:   TextStyle{
				size: 10
			}
			content: rect(20, 140, 200, 60)
		})
		mut targets := g_hit_targets.clone()
		targets << HitTarget{
			id:        'notes'
			x:         20
			y:         140
			w:         200
			h:         60
			text_area: true
		}
		targets << HitTarget{
			id:       'plan'
			x:        20
			y:        220
			w:        200
			h:        32
			dropdown: true
			options:  ['Free', 'Team']
		}
		set_test_hit_targets(targets)
	}

	fn fvh_teardown() {
		close_dropdown()
		close_menu_bar()
		g_pending_field_focus = ''
		g_text_area_layouts.delete('notes')
		forget_text_state('notes')
		forget_text_state('email')
		forget_text_state('name')
		clear_test_active_fields()
		reset_clipboard_test_globals()
		reset_field_validation_host_state()
	}

	fn fvh_type_string(s string) {
		for r in s.runes() {
			handle_char_input(u32(r), 0)
		}
	}

	fn fvh_click(x f64, y f64) {
		handle_touch_down(x, y)
		handle_touch_up(x, y)
	}

	fn fvh_mouse_click(x f64, y f64) {
		app := &GgApp{}
		on_event(&gg.Event{ typ: .mouse_down, mouse_x: f32(x), mouse_y: f32(y) }, app)
		on_event(&gg.Event{ typ: .mouse_up, mouse_x: f32(x), mouse_y: f32(y) }, app)
	}

	// fvh_finish_frame runs the frame pending work asked for, if there is any.
	fn fvh_finish_frame() ?FrameWork {
		mut app := immediate_gg_app()
		work := app.scheduler.begin_frame(0)?
		app.scheduler.finish_frame(work)
		return work
	}

	fn test_immediate_untouched_tab_through_does_not_commit_or_show_error() {
		fvh_setup_two_fields()
		defer {
			fvh_teardown()
		}

		mut trace := &FieldCommitTrace{}
		on_field_commit('email', fn [mut trace] (value string) {
			trace.events << 'email:${value}'
			if !fvh_email_valid(value) {
				set_field_error('email', 'Enter a valid email address')
			}
		})
		on_field_commit('name', fn [mut trace] (value string) {
			trace.events << 'name:${value}'
			if value == '' {
				set_field_error('name', 'Name is required')
			}
		})

		// Click into email, then Tab through untouched to name and Shift-Tab back.
		fvh_click(40, 30)
		assert focused_id() == 'email'
		handle_key_down(.tab, 0)
		assert focused_id() == 'name'
		assert trace.events.len == 0
		assert field_error('email') == ''
		assert !field_has_due_error('email')

		handle_key_down(.tab, test_shift_modifier)
		assert focused_id() == 'email'
		assert trace.events.len == 0
		assert field_error('name') == ''

		// Typing and reverting back to the entry text also does not commit on Tab.
		fvh_type_string('a')
		handle_key_down(.backspace, 0)
		assert text('email') == ''
		handle_key_down(.tab, 0)
		assert focused_id() == 'name'
		assert trace.events.len == 0
		assert field_error('email') == ''

		// Clicking empty space leaves focus cleanly without firing commit.
		fvh_click(300, 300)
		assert focused_id() == ''
		assert trace.events.len == 0
	}

	fn test_immediate_blur_after_edit_fires_commit_and_sets_error() {
		fvh_setup_two_fields()
		defer {
			fvh_teardown()
		}

		mut trace := &FieldCommitTrace{}
		set_test_event_handler(fn [mut trace] (event string) {
			trace.events << 'event:${event}'
		})
		on_field_commit('email', fn [mut trace] (value string) {
			trace.events << 'commit:email:${value}'
			if !fvh_email_valid(value) {
				set_field_error('email', 'Enter a valid email address')
			} else {
				clear_field_error('email')
			}
		})
		on_field_commit('name', fn [mut trace] (value string) {
			trace.events << 'commit:name:${value}'
		})

		// Typing incomplete text emits edits only; no commit or error while typing.
		fvh_click(40, 30)
		fvh_type_string('bad')
		assert text('email') == 'bad'
		assert field_error('email') == ''
		assert trace.events == ['event:email_changed', 'event:email_changed', 'event:email_changed']

		// Clicking away commits the changed text and records the error.
		trace.events.clear()
		fvh_click(300, 300)
		assert focused_id() == ''
		assert trace.events == ['commit:email:bad']
		assert field_error('email') == 'Enter a valid email address'
		assert field_has_due_error('email')

		// Re-entering and Tabbing out untouched does not re-commit.
		trace.events.clear()
		fvh_click(40, 30)
		assert focused_id() == 'email'
		handle_key_down(.tab, 0)
		assert focused_id() == 'name'
		assert trace.events.len == 0

		// Editing name and Shift-Tabbing back commits name.
		fvh_type_string('Al')
		trace.events.clear()
		handle_key_down(.tab, test_shift_modifier)
		assert focused_id() == 'email'
		assert trace.events == ['commit:name:Al']
	}

	fn test_immediate_enter_while_invalid_retains_focus_and_runs_commit_and_submit() {
		fvh_setup_two_fields()
		defer {
			fvh_teardown()
		}

		mut trace := &FieldCommitTrace{}
		set_test_event_handler(fn [mut trace] (event string) {
			trace.events << 'event:${event}'
		})
		on_field_commit('email', fn [mut trace] (value string) {
			trace.events << 'commit:${value}'
			if !fvh_email_valid(value) {
				set_field_error('email', 'Enter a valid email address')
			} else {
				clear_field_error('email')
			}
		})

		fvh_click(40, 30)
		fvh_type_string('bad')
		trace.events.clear()

		// Enter fires commit and submit first, then retains focus because invalid.
		handle_key_down(.enter, 0)
		assert trace.events == ['commit:bad', 'event:email_submit']
		assert field_error('email') == 'Enter a valid email address'
		assert focused_id() == 'email'
		editor := get_test_text_editor('email') or { panic('missing editor') }
		assert editor.text == 'bad'
		assert editor.selection.caret == 3

		// Keypad Enter keeps focus on the invalid field too.
		trace.events.clear()
		handle_key_down(.kp_enter, 0)
		assert trace.events == ['commit:bad', 'event:email_submit']
		assert focused_id() == 'email'

		// Validation performed inside submit_id (without on_field_commit) also retains focus.
		clear_field_commit('email')
		clear_field_error('email')
		set_test_event_handler(fn [mut trace] (event string) {
			trace.events << 'event:${event}'
			if event == 'email_submit' && !fvh_email_valid(text('email')) {
				set_field_error('email', 'Submit rejected email')
			}
		})
		trace.events.clear()
		handle_key_down(.enter, 0)
		assert trace.events == ['event:email_submit']
		assert field_error('email') == 'Submit rejected email'
		assert focused_id() == 'email'
	}

	fn test_immediate_fixing_text_clears_error_on_edit_and_lets_enter_leave_focus() {
		fvh_setup_two_fields()
		defer {
			fvh_teardown()
		}

		mut trace := &FieldCommitTrace{}
		set_test_event_handler(fn [mut trace] (event string) {
			trace.events << 'event:${event}'
			// Reward early: clear the active error on edit once the value is valid.
			if event == 'email_changed' && field_has_due_error('email')
				&& fvh_email_valid(text('email')) {
				clear_field_error('email')
			}
		})
		on_field_commit('email', fn [mut trace] (value string) {
			trace.events << 'commit:${value}'
			if !fvh_email_valid(value) {
				set_field_error('email', 'Enter a valid email address')
			} else {
				clear_field_error('email')
			}
		})

		fvh_click(40, 30)
		fvh_type_string('bad')
		handle_key_down(.enter, 0)
		assert focused_id() == 'email'
		assert field_error('email') == 'Enter a valid email address'

		// Fixing the address clears the error immediately during live editing.
		fvh_type_string('@ok.co')
		assert text('email') == 'bad@ok.co'
		assert field_error('email') == ''
		assert field_due_error('email') == ''
		assert !field_has_due_error('email')
		assert focused_id() == 'email'

		// Pressing Enter on the now-valid field clears focus as before.
		trace.events.clear()
		handle_key_down(.enter, 0)
		assert trace.events == ['commit:bad@ok.co', 'event:email_submit']
		assert focused_id() == ''
	}

	fn test_immediate_app_draws_error_suppresses_shown_error_but_retains_enter_focus() {
		fvh_setup_two_fields()
		defer {
			fvh_teardown()
		}

		on_field_commit('email', fn (value string) {
			if !fvh_email_valid(value) {
				set_field_error_timing('email', 'Enter a valid email address', true)
			} else {
				set_field_error_timing('email', '', true)
			}
		})

		fvh_click(40, 30)
		fvh_type_string('bad')
		handle_key_down(.enter, 0)

		assert field_error('email') == ''
		assert field_due_error('email') == 'Enter a valid email address'
		assert field_has_due_error('email')
		assert field_error_entry('email').app_draws_error
		assert focused_id() == 'email'

		// Once valid, Enter clears due_error and releases focus.
		fvh_type_string('@ok.co')
		handle_key_down(.enter, 0)
		assert !field_has_due_error('email')
		assert focused_id() == ''
	}

	fn test_immediate_submit_focus_redirect_and_unmount_prune() {
		fvh_setup_two_fields()
		defer {
			fvh_teardown()
		}

		mut trace := &FieldCommitTrace{}
		on_field_commit('email', fn [mut trace] (value string) {
			trace.events << 'commit:${value}'
			clear_field_error('email')
		})
		set_test_event_handler(fn [mut trace] (event string) {
			trace.events << 'event:${event}'
			if event == 'email_submit' {
				focus('name')
			}
		})

		// If submit_id explicitly moves focus to another field, Enter preserves it
		// and does not double-commit the field that was just committed.
		fvh_click(40, 30)
		fvh_type_string('a@b.co')
		trace.events.clear()
		handle_key_down(.enter, 0)
		assert focused_id() == 'name'
		assert trace.events == ['commit:a@b.co', 'event:email_submit']

		// Pruning unmounted fields drops focus-entry snapshots without committing.
		clear_test_active_fields()
		trace.events.clear()
		prune_unmounted_state()
		assert focused_id() == ''
		assert 'email' !in g_field_entry_text
		assert 'name' !in g_field_entry_text
		assert trace.events.len == 0
	}

	fn test_immediate_text_area_click_commits_both_ways() {
		fvh_setup_two_fields()
		fvh_add_notes_and_plan()
		defer {
			fvh_teardown()
		}

		mut trace := &FieldCommitTrace{}
		on_field_commit('email', fn [mut trace] (value string) {
			trace.events << 'email:${value}'
		})
		on_field_commit('notes', fn [mut trace] (value string) {
			trace.events << 'notes:${value}'
		})

		// A mouse press focuses the area before the release does anything.
		fvh_mouse_click(40, 30)
		fvh_type_string('bad')
		fvh_mouse_click(40, 150)
		assert focused_id() == 'notes'
		assert trace.events == ['email:bad']
		fvh_type_string('x')
		fvh_mouse_click(300, 300)
		assert focused_id() == ''
		assert trace.events == ['email:bad', 'notes:x']

		// A tap focuses it on release.
		trace.events.clear()
		fvh_click(40, 30)
		fvh_type_string('2')
		fvh_click(40, 150)
		assert focused_id() == 'notes'
		fvh_type_string('y')
		fvh_click(40, 30)
		assert trace.events == ['email:bad2', 'notes:xy']

		// Shift extends a selection only in an area that already had focus.
		app := &GgApp{}
		shift := u32(gg.Modifier.shift)
		on_event(&gg.Event{ typ: .mouse_down, mouse_x: 40, mouse_y: 150, modifiers: shift }, app)
		on_event(&gg.Event{ typ: .mouse_up, mouse_x: 40, mouse_y: 150, modifiers: shift }, app)
		assert focused_id() == 'notes'
		editor := get_test_text_editor('notes') or { panic('missing editor') }
		assert editor.selection.collapsed()
	}

	fn test_immediate_dropdown_and_middle_click_commit_the_field_they_leave() {
		fvh_setup_two_fields()
		fvh_add_notes_and_plan()
		defer {
			fvh_teardown()
		}

		mut trace := &FieldCommitTrace{}
		on_field_commit('email', fn [mut trace] (value string) {
			trace.events << 'email:${value}'
		})
		on_field_commit('name', fn [mut trace] (value string) {
			trace.events << 'name:${value}'
		})

		fvh_mouse_click(40, 30)
		fvh_type_string('a')
		fvh_mouse_click(40, 230)
		assert g_open_dropdown == 'plan'
		assert focused_id() == ''
		assert trace.events == ['email:a']

		// Tab leaves the fields under an open list or menu alone.
		app := &GgApp{}
		on_event(&gg.Event{ typ: .key_down, key_code: .tab }, app)
		on_event(&gg.Event{ typ: .char, char_code: u32(`z`) }, app)
		assert g_open_dropdown == 'plan'
		assert focused_id() == ''
		assert text('email') == 'a'
		close_dropdown()
		g_menu_open_path = [0]
		on_event(&gg.Event{ typ: .key_down, key_code: .tab }, app)
		assert focused_id() == ''
		close_menu_bar()

		trace.events.clear()
		fvh_mouse_click(40, 90)
		fvh_type_string('b')
		handle_middle_click(40, 30)
		assert focused_id() == 'email'
		assert trace.events == ['name:b']
	}

	fn test_immediate_commit_handler_that_takes_focus_back_wins() {
		fvh_setup_two_fields()
		fvh_add_notes_and_plan()
		defer {
			fvh_teardown()
		}

		mut trace := &FieldCommitTrace{}
		on_field_commit('email', fn [mut trace] (value string) {
			trace.events << value
			focus('email')
		})

		fvh_mouse_click(40, 30)
		fvh_type_string('a')
		fvh_mouse_click(40, 90)
		assert focused_id() == 'email'
		fvh_type_string('b')
		app := &GgApp{}
		on_event(&gg.Event{ typ: .mouse_down, mouse_x: 40, mouse_y: 150 }, app)
		assert focused_id() == 'email'
		assert g_touch.text_selection_id == ''
		on_event(&gg.Event{ typ: .mouse_up, mouse_x: 40, mouse_y: 150 }, app)
		assert focused_id() == 'email'
		fvh_type_string('c')
		fvh_mouse_click(40, 230)
		assert focused_id() == 'email'
		assert g_open_dropdown == ''
		fvh_type_string('d')
		took_press := handle_middle_click(40, 90)
		assert took_press
		assert focused_id() == 'email'
		assert trace.events == ['a', 'ab', 'abc', 'abcd']
	}

	fn test_immediate_enter_handlers_can_keep_or_move_focus() {
		fvh_setup_two_fields()
		defer {
			fvh_teardown()
		}

		mut trace := &FieldCommitTrace{}
		on_field_commit('email', fn [mut trace] (value string) {
			trace.events << value
		})

		// A message composer clears its field on submit and goes on in it.
		set_test_event_handler(fn (event string) {
			if event == 'email_submit' {
				set_text('email', '')
				focus('email')
			}
		})
		fvh_click(40, 30)
		fvh_type_string('hi')
		handle_key_down(.enter, 0)
		assert focused_id() == 'email'
		assert text('email') == ''
		assert trace.events == ['hi']
		// Leaving it untouched has nothing new to commit, an edit has.
		fvh_click(300, 300)
		assert trace.events == ['hi']
		fvh_click(40, 30)
		fvh_type_string('a')
		handle_key_down(.enter, 0)
		fvh_type_string('b')
		fvh_click(300, 300)
		assert trace.events == ['hi', 'a', 'b']

		// That request belongs to its own Enter: a plain one still leaves, and so
		// does one whose handler asks for a field the next tree adds.
		set_test_event_handler(fn (_ string) {})
		fvh_click(40, 30)
		handle_key_down(.enter, 0)
		assert focused_id() == ''
		set_test_event_handler(fn (_ string) {
			focus('later')
		})
		fvh_click(40, 30)
		handle_key_down(.enter, 0)
		assert focused_id() == ''
		assert g_pending_field_focus == 'later'

		// Letting the field go in a handler wins over its due error.
		set_test_event_handler(fn (_ string) {
			set_field_error('email', 'Required')
			dismiss_keyboard()
		})
		fvh_click(40, 30)
		handle_key_down(.enter, 0)
		assert focused_id() == ''
		clear_field_error('email')

		// Clearing the field and moving on does not commit the cleared text.
		trace.events.clear()
		set_test_event_handler(fn (event string) {
			if event == 'email_submit' {
				set_text('email', '')
				focus('name')
			}
		})
		fvh_click(40, 30)
		handle_key_down(.enter, 0)
		assert focused_id() == 'name'
		assert trace.events == ['b']
	}

	fn test_immediate_tab_leaves_a_key_handler_focus_call_alone() {
		fvh_setup_two_fields()
		defer {
			g_key_handler = KeyFn(unsafe { nil })
			fvh_teardown()
		}

		// Neither handler consumes the key; only the first one moves focus.
		app := &GgApp{}
		on_key(fn (_ string) {
			focus('name')
		})
		fvh_click(40, 30)
		on_event(&gg.Event{ typ: .key_down, key_code: .tab }, app)
		assert focused_id() == 'name'
		on_key(fn (_ string) {})
		on_event(&gg.Event{ typ: .key_down, key_code: .tab }, app)
		assert focused_id() == 'email'
	}

	fn test_immediate_tab_with_one_field_keeps_the_caret() {
		fvh_setup_two_fields()
		defer {
			fvh_teardown()
		}

		set_test_hit_targets([g_hit_targets[0]])
		fvh_click(40, 30)
		fvh_type_string('abc')
		handle_key_down(.home, 0)
		handle_key_down(.tab, 0)
		assert focused_id() == 'email'
		editor := get_test_text_editor('email') or { panic('missing editor') }
		assert editor.selection.caret == 0
	}

	fn test_immediate_replaced_field_is_dropped_without_a_commit() {
		fvh_setup_two_fields()
		defer {
			fvh_teardown()
		}

		mut trace := &FieldCommitTrace{}
		on_field_commit('email', fn [mut trace] (value string) {
			trace.events << value
		})

		// focus() on a field the next tree adds waits for that tree. A frame
		// applies it once the tree is drawn, before it prunes the old field.
		name := g_hit_targets[1]
		set_test_hit_targets([g_hit_targets[0]])
		fvh_click(40, 30)
		fvh_type_string('bad')
		focus('name')
		assert focused_id() == 'email'
		clear_test_active_fields()
		set_test_active_field('name')
		set_test_hit_targets([name])
		focus(g_pending_field_focus)
		assert focused_id() == 'name'
		assert trace.events.len == 0
		assert 'email' !in g_field_entry_text
		prune_unmounted_state()
		assert focused_id() == 'name'
		assert trace.events.len == 0
	}

	fn test_immediate_error_and_commit_ask_for_a_frame() {
		fvh_setup_two_fields()
		defer {
			fvh_teardown()
		}

		fvh_click(40, 30)
		fvh_finish_frame() or { panic('the click asked for no frame') }
		assert !render_stats().pending

		// A changed error repaints; setting the same one again stays idle.
		set_field_error('email', 'Required')
		work := fvh_finish_frame() or { panic('the error asked for no frame') }
		assert !work.build
		set_field_error('email', 'Required')
		assert !render_stats().pending
		clear_field_error('email')
		assert render_stats().pending
		fvh_finish_frame() or { panic('clearing asked for no frame') }
		clear_field_error('email')
		assert !render_stats().pending

		// A commit can change app state, so it rebuilds like an event does.
		on_field_commit('email', fn (_ string) {})
		set_text('email', 'bad')
		focus('')
		commit := fvh_finish_frame() or { panic('the commit asked for no frame') }
		assert commit.build
	}
}
