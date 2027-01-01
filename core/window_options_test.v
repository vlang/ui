// Tests for the window creation options: their defaults must keep the
// behaviour run_window has always had, so existing applications do not change
// appearance or redraw behaviour until they opt in.
module ui

fn test_window_options_default_to_the_run_window_behaviour() {
	opts := WindowOptions{}
	assert opts.sample_count == 4
	assert opts.title == ''
	assert opts.width == 0
	assert opts.height == 0
	assert opts.min_width == 0
	assert opts.min_height == 0
	assert !opts.alpha
	assert opts.app_id == ''
}

fn test_window_options_accept_alpha_and_app_id() {
	opts := WindowOptions{
		alpha:      true
		app_id:     'org.vlang.ui.demo'
		borderless: true
	}
	assert opts.alpha
	assert opts.app_id == 'org.vlang.ui.demo'
	assert opts.borderless
}

fn test_wayland_queries_and_ime_hooks_are_safe_when_idle() {
	assert !is_wayland()
	disp, surf := wayland_handles()
	assert disp == unsafe { nil }
	assert surf == unsafe { nil }

	set_ime_cursor_rect(12, 24, 2, 16)
	assert g_has_ime_cursor_rect
	assert g_ime_cursor_rect == Rect{
		x:      12
		y:      24
		width:  2
		height: 16
	}
	clear_ime_cursor_rect()
	assert !g_has_ime_cursor_rect

	assert !dispatch_ime_event(ImeEvent{
		kind: .preedit
		text: 'nihon'
	})
	mut received := []ImeEvent{}
	mut received_ptr := &received
	on_ime(fn [mut received_ptr] (ev ImeEvent) {
		received_ptr << ev
	})
	defer {
		on_ime(ImeFn(unsafe { nil }))
	}
	assert dispatch_ime_event(ImeEvent{
		kind:   .preedit
		text:   'nihon'
		cursor: 5
		length: 5
	})
	assert dispatch_ime_event(ImeEvent{
		kind: .commit
		text: '日本'
	})
	assert dispatch_ime_event(ImeEvent{
		kind: .clear
	})
	assert received.len == 3
	assert received[0].kind == .preedit
	assert received[0].text == 'nihon'
	assert received[1].kind == .commit
	assert received[1].text == '日本'
	assert received[2].kind == .clear
}
