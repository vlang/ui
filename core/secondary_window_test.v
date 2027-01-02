module ui

// The calls an application makes without asking which backend it runs on.
fn test_secondary_window_calls_are_harmless_without_one() {
	if secondary_windows_supported() {
		return
	}
	config := WindowConfig{
		build: fn () Element {
			return screen(0xffffff, [])
		}
	}
	assert open_window(config) == none
	assert !run_modal_window(config)
	assert !event_in_secondary_window(unsafe { nil })
}

fn test_main_window_is_not_the_zero_window() {
	assert main_window() != Window{}
	if !secondary_windows_supported() {
		assert main_window().is_open()
	}
}

fn test_the_zero_window_names_none() {
	window := Window{}
	assert !window.is_open()
	window.refresh()
	window.show()
	window.close()
}
