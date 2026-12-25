// NSWindow only needs the Objective-C runtime bridge, so this file serves
// custom-rendered macOS windows as well as the AppKit backend.
module ui

import macos

#flag darwin -framework AppKit

const ns_window_level_normal = i64(0)
const ns_window_level_floating = i64(3)
const ns_window_style_titled_bit = u64(1)

// Panels, and borderless windows such as the menu bar item's, choose their own
// level. Only the two levels set here are replaced, so a window the application
// put on another one keeps it.
fn native_set_windows_on_top(on_top bool) bool {
	app := macos.msg_id(macos.get_class('NSApplication'), 'sharedApplication')
	windows := macos.msg_id(app, 'windows')
	if windows == unsafe { nil } {
		return true
	}
	from, to := if on_top {
		ns_window_level_normal, ns_window_level_floating
	} else {
		ns_window_level_floating, ns_window_level_normal
	}
	panel_class := macos.get_class('NSPanel')
	for i in u64(0) .. macos.msg_u64(windows, 'count') {
		window := macos.msg_id_u64(windows, 'objectAtIndex:', i)
		if macos.msg_u64(window, 'styleMask') & ns_window_style_titled_bit == 0
			|| macos.msg_bool_id(window, 'isKindOfClass:', panel_class) {
			continue
		}
		if macos.msg_i64(window, 'level') == from {
			macos.msg_void_i64(window, 'setLevel:', to)
		}
	}
	return true
}
