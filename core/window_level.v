module ui

@[heap]
struct WindowLevelState {
mut:
	on_top bool
}

const window_level_state = &WindowLevelState{}

// set_window_always_on_top keeps the application's windows above those of other
// applications, even while another application is active. Passing false returns
// them to the normal order.
//
// Called before `run_window`, it takes effect once the window opens. Afterwards
// it applies to every ordinary window the application has open; call it again
// after opening a window of your own, which would otherwise start out behind.
// It reports whether the platform can do it: macOS and Windows can, Linux, the
// BSDs, Android and iOS report false.
pub fn set_window_always_on_top(on_top bool) bool {
	mut state := unsafe { window_level_state }
	state.on_top = on_top
	return native_set_windows_on_top(on_top)
}

// apply_window_level gives a window that just opened the choice made before it.
fn apply_window_level() {
	if window_level_state.on_top {
		native_set_windows_on_top(true)
	}
}
