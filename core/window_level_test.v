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

fn test_always_on_top_changes_ordinary_windows_only() {
	$if macos {
		app := macos.msg_id(macos.get_class('NSApplication'), 'sharedApplication')
		assert app != unsafe { nil }
		frame := macos.rect(0, 0, 200, 100)
		window := macos.msg_id_rect_u64_u64_bool(macos.alloc('NSWindow'), 'initWithContentRect:styleMask:backing:defer:',
			frame, 1, 2, false)
		panel := macos.msg_id_rect_u64_u64_bool(macos.alloc('NSPanel'), 'initWithContentRect:styleMask:backing:defer:',
			frame, 1, 2, false)
		borderless := macos.msg_id_rect_u64_u64_bool(macos.alloc('NSWindow'), 'initWithContentRect:styleMask:backing:defer:',
			frame, 0, 2, false)
		window_level_state_on_top(true)
		apply_window_level()
		assert macos.msg_i64(window, 'level') == ns_window_level_floating
		assert macos.msg_i64(panel, 'level') == ns_window_level_normal
		assert macos.msg_i64(borderless, 'level') == ns_window_level_normal
		set_window_always_on_top(false)
		assert macos.msg_i64(window, 'level') == ns_window_level_normal
		macos.msg_void_i64(window, 'setLevel:', 8)
		set_window_always_on_top(true)
		assert macos.msg_i64(window, 'level') == 8
		set_window_always_on_top(false)
	}
}

// Stands in for a choice made before the windows existed.
fn window_level_state_on_top(on_top bool) {
	mut state := unsafe { window_level_state }
	state.on_top = on_top
}
