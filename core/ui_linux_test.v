module ui

import gg
import sokol.sapp

fn test_linux_immediate_backend_defaults() {
	assert bounds() == Rect{
		width:  800
		height: 600
	}
	assert control_support(.button) == .supported
	assert control_support(.text_field) == .supported
	assert control_support(.dropdown) == .partial
	assert control_support(.text_area) == .partial
}

fn test_wayland_fractional_scale_recovery() {
	$if !ui_headless ? {
		assert effective_wayland_scale(1.0, 800, 600, 1000, 750, true) == f32(1.25)
		assert effective_wayland_scale(1.0, 801, 601, 1001, 751, true) == f32(1.25)
		assert effective_wayland_scale(1.0, 800, 600, 1200, 900, true) == f32(1.5)
		assert effective_wayland_scale(1.0, 800, 600, 1400, 1050, true) == f32(1.75)
		assert effective_wayland_scale(1.0, 800, 600, 800, 600, true) == f32(1.0)
		// Non-Wayland backends or explicit raw DPI > 1.0 are preserved unchanged.
		assert effective_wayland_scale(1.0, 800, 600, 1200, 900, false) == f32(1.0)
		assert effective_wayland_scale(2.0, 800, 600, 1600, 1200, true) == f32(2.0)
	}
}

fn test_wayland_idle_keepalive_gating() {
	$if !ui_headless ? {
		assert should_schedule_idle_keepalive(.on_demand, false)
		assert !should_schedule_idle_keepalive(.on_demand, true)
		assert !should_schedule_idle_keepalive(.continuous, false)
		assert !should_schedule_idle_keepalive(.manual, false)
	}
}

fn test_ime_handler_never_blocks_normal_key_and_mouse_events() {
	$if !ui_headless ? {
		for typ in [sapp.EventType.key_down, .key_up, .char, .mouse_down, .mouse_move, .mouse_up,
			.resized, .focused] {
			assert !is_ime_event_type(typ)
			assert ime_event_kind_from_event(typ, 0) == none
		}

		mut ime_calls := 0
		mut ime_ptr := &ime_calls
		on_ime(fn [mut ime_ptr] (_ev ImeEvent) {
			unsafe {
				(*ime_ptr)++
			}
		})
		defer {
			on_ime(ImeFn(unsafe { nil }))
		}

		mut key_calls := 0
		mut key_ptr := &key_calls
		on_key_event(fn [mut key_ptr] (_ev KeyEvent) {
			unsafe {
				(*key_ptr)++
			}
		})
		defer {
			on_key_event(KeyEventFn(unsafe { nil }))
		}

		mut mouse_calls := 0
		mut mouse_ptr := &mouse_calls
		on_mouse_button(fn [mut mouse_ptr] (_btn int, _down bool, _x f64, _y f64) {
			unsafe {
				(*mouse_ptr)++
			}
		})
		defer {
			on_mouse_button(MouseButtonFn(unsafe { nil }))
		}

		mut test_app := GgApp{}
		key_ev := gg.Event{
			typ:      .key_down
			key_code: .a
		}
		on_event(&key_ev, &test_app)
		mouse_ev := gg.Event{
			typ:          .mouse_down
			mouse_button: .left
			mouse_x:      12
			mouse_y:      24
		}
		on_event(&mouse_ev, &test_app)

		assert ime_calls == 0
		assert key_calls == 1
		assert mouse_calls == 1
	}
}

fn test_dispatch_native_ime_event_maps_kinds_and_rejects_non_ime() {
	$if linux && !ui_headless ? {
		previous_ime := g_ime_handler
		defer {
			on_ime(previous_ime)
		}

		mut captured := []ImeEvent{}
		mut captured_ptr := &captured
		on_ime(fn [mut captured_ptr] (ev ImeEvent) {
			unsafe {
				(*captured_ptr) << ev
			}
		})

		assert !dispatch_native_ime_event(sapp.EventType.key_down, 0, 'x', 0, 1)
		assert !dispatch_native_ime_event(sapp.EventType.mouse_down, 1, 'y', 0, 1)
		assert captured.len == 0

		mut tested_native_ime := false
		$for item in sapp.EventType.values {
			if is_ime_event_type(item.value) && item.value.str() == 'ime' {
				tested_native_ime = true
				assert dispatch_native_ime_event(item.value, 0, 'nihao', 5, 0)
				assert dispatch_native_ime_event(item.value, 1, '你好', 0, 2)
				assert dispatch_native_ime_event(item.value, 2, '', 0, 0)
				assert !dispatch_native_ime_event(item.value, 99, 'bad', 0, 0)
			}
		}
		if tested_native_ime {
			assert captured == [
				ImeEvent{
					kind:   .preedit
					text:   'nihao'
					cursor: 5
					length: 0
				},
				ImeEvent{
					kind:   .commit
					text:   '你好'
					cursor: 0
					length: 2
				},
				ImeEvent{
					kind:   .clear
					text:   ''
					cursor: 0
					length: 0
				},
			]
		}
	}
}
