module ui

// WindowConfig describes a window opened beside the one `run_window` owns.
// Each window has its own element tree, so ids only have to be unique within it.
// Handlers left nil are simply not called.
pub struct WindowConfig {
pub:
	title      string
	width      int = 640
	height     int = 480
	min_width  int
	min_height int
	build      BuildFn    = unsafe { nil }
	event      EventFn    = unsafe { nil }
	key_event  KeyEventFn = unsafe { nil }
	scroll     ScrollFn   = unsafe { nil }
	// ready runs once the window is on screen with its first frame rendered.
	ready TimerFn = unsafe { nil }
	// closed runs when the window closes, however that happens.
	closed TimerFn = unsafe { nil }
}

// Window names a secondary window. The zero value names none, and a handle stays
// safe to use after its window has closed.
pub struct Window {
	id u64
}

// secondary_windows_supported reports whether `open_window` can open anything.
// Only the AppKit backend can; elsewhere an application has one window.
pub fn secondary_windows_supported() bool {
	$if macos {
		$if !ui_custom_rendering ? {
			return true
		}
	}
	return false
}

// open_window opens another window in this process and returns at once. Call it on
// the UI thread, after `run_window` has opened the main window. It returns none
// where secondary windows are not supported.
//
// While one of the window's handlers runs, `bounds`, `text`, `set_text`, `focus`,
// `scroll_offset`, `request_refresh` and the other calls that act on "the" window
// act on that one. Everywhere else, including `after` callbacks, they act on the
// main window; use `Window.refresh` to rebuild a secondary one.
pub fn open_window(config WindowConfig) ?Window {
	$if macos {
		$if !ui_custom_rendering ? {
			return native_open_window(config, false)
		}
	}
	return none
}

// run_modal_window opens a window and returns once it has closed. The
// application's other windows take no input meanwhile, but keep drawing. Call it on
// the UI thread. It reports whether the window was shown; macOS refuses, and this
// returns false at once, inside a view's drawing callback.
pub fn run_modal_window(config WindowConfig) bool {
	$if macos {
		$if !ui_custom_rendering ? {
			native_open_window(config, true) or { return false }
			return true
		}
	}
	return false
}

// close_window closes the window whose handler is running. In the main window, and
// where there is only one, that quits the application, except on iOS, where an
// application cannot quit itself.
pub fn close_window() {
	$if macos {
		$if !ui_custom_rendering ? {
			native_close_current_window()
			return
		}
	}
	$if !ios {
		quit()
	}
}

// event_in_secondary_window reports whether an NSEvent belongs to a window opened
// with open_window. An application that looks at events before AppKit delivers them
// uses it to leave those windows their own keys and clicks. It is false for every
// event where secondary windows are not supported.
pub fn event_in_secondary_window(event voidptr) bool {
	$if macos {
		$if !ui_custom_rendering ? {
			return native_event_in_secondary_window(event)
		}
	}
	return false
}

// is_open reports whether the window is still open.
pub fn (window Window) is_open() bool {
	$if macos {
		$if !ui_custom_rendering ? {
			return native_window_is_open(window.id)
		}
	}
	return false
}

// refresh schedules a rebuild of this window. It is safe to call from any thread.
pub fn (window Window) refresh() {
	$if macos {
		$if !ui_custom_rendering ? {
			native_request_window_refresh(window.id)
		}
	}
}

// show brings the window to the front and gives it the keyboard.
pub fn (window Window) show() {
	$if macos {
		$if !ui_custom_rendering ? {
			native_show_window(window.id)
		}
	}
}

// close closes the window. Call it on the UI thread.
pub fn (window Window) close() {
	$if macos {
		$if !ui_custom_rendering ? {
			native_close_window(window.id)
		}
	}
}
