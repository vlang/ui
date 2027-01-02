// NSWindow only needs the Objective-C runtime bridge, so this file serves
// custom-rendered macOS windows as well as the AppKit backend.
module ui

import macos

#flag darwin -framework AppKit

const ns_window_level_normal = i64(0)
const ns_window_level_floating = i64(3)

fn native_set_windows_on_top(on_top bool) bool {
	app := macos.msg_id(macos.get_class('NSApplication'), 'sharedApplication')
	windows := macos.msg_id(app, 'windows')
	if windows == unsafe { nil } {
		return true
	}
	// A window entering a level goes in front of the others there. Visible
	// windows are listed front to back, so they go last and in reverse, which
	// keeps their order; `windows` has none.
	numbers := macos.msg_id_u64(macos.get_class('NSWindow'), 'windowNumbersWithOptions:', 0)
	mut visible := []macos.Id{}
	for i in u64(0) .. macos.msg_u64(numbers, 'count') {
		number := macos.msg_i64(macos.msg_id_u64(numbers, 'objectAtIndex:', i), 'integerValue')
		window := macos.msg_id_u64(app, 'windowWithWindowNumber:', u64(number))
		if window != unsafe { nil } {
			visible << window
		}
	}
	for i in u64(0) .. macos.msg_u64(windows, 'count') {
		window := macos.msg_id_u64(windows, 'objectAtIndex:', i)
		if window !in visible {
			native_set_window_on_top(window, on_top)
		}
	}
	for window in visible.reverse() {
		native_set_window_on_top(window, on_top)
	}
	return true
}

// Only a window on the normal level is raised, and only a raised one is
// lowered again. A window that chose its own level, such as the menu bar
// item's or a floating panel, keeps it.
fn native_set_window_on_top(window macos.Id, on_top bool) {
	raised_key := voidptr(macos.sel('ui2_raised_window'))
	level := macos.msg_i64(window, 'level')
	if on_top {
		if level == ns_window_level_normal {
			macos.set_associated_object(window, raised_key, window, 0)
			macos.msg_void_i64(window, 'setLevel:', ns_window_level_floating)
		}
	} else if macos.get_associated_object(window, raised_key) != unsafe { nil } {
		macos.set_associated_object(window, raised_key, unsafe { nil }, 0)
		if level == ns_window_level_floating {
			macos.msg_void_i64(window, 'setLevel:', ns_window_level_normal)
		}
	}
}
