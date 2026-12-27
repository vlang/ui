module ui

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
