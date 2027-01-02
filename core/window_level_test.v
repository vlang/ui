module ui

$if macos {
	import macos
}

fn test_always_on_top_choice_is_remembered() {
	supported := $if macos || windows { true } $else { false }
	assert set_window_always_on_top(true) == supported
	assert window_level_state.on_top
	assert set_window_always_on_top(false) == supported
	assert !window_level_state.on_top
}

fn test_always_on_top_changes_windows_on_the_normal_level_only() {
	$if macos {
		app := macos.msg_id(macos.get_class('NSApplication'), 'sharedApplication')
		assert app != unsafe { nil }
		window := level_test_window('NSWindow', 1)
		borderless := level_test_window('NSWindow', 0)
		panel := level_test_window('NSPanel', 1)
		status := level_test_window('NSWindow', 0)
		macos.msg_void_i64(status, 'setLevel:', 25)
		status_panel := level_test_window('NSPanel', 1)
		macos.msg_void_i64(status_panel, 'setLevel:', 25)
		floating_panel := level_test_window('NSPanel', 1)
		macos.msg_void_i64(floating_panel, 'setLevel:', ns_window_level_floating)
		window_level_state_on_top(true)
		apply_window_level()
		for raised in [window, borderless, panel] {
			assert macos.msg_i64(raised, 'level') == ns_window_level_floating
		}
		// A window that loses its frame while raised is still lowered.
		macos.msg_void_u64(window, 'setStyleMask:', 0)
		set_window_always_on_top(false)
		for lowered in [window, borderless, panel] {
			assert macos.msg_i64(lowered, 'level') == ns_window_level_normal
		}
		for on_top in [true, false] {
			set_window_always_on_top(on_top)
			assert macos.msg_i64(status, 'level') == 25
			assert macos.msg_i64(status_panel, 'level') == 25
			assert macos.msg_i64(floating_panel, 'level') == ns_window_level_floating
		}
	}
}

$if macos {
	fn level_test_window(class_name string, style u64) macos.Id {
		return macos.msg_id_rect_u64_u64_bool(macos.alloc(class_name), 'initWithContentRect:styleMask:backing:defer:',
			macos.rect(0, 0, 200, 100), style, 2, false)
	}
}

// Stands in for a choice made before the windows existed.
fn window_level_state_on_top(on_top bool) {
	mut state := unsafe { window_level_state }
	state.on_top = on_top
}
