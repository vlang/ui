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
