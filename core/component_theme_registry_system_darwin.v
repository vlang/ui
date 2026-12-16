// NSUserDefaults and NSWorkspace only need the Objective-C runtime bridge, so
// this file serves custom-rendered macOS windows as well as the AppKit backend.
module ui

import macos

#flag darwin -framework AppKit

// native_system_appearance reads the Appearance setting from the global
// defaults domain: AppleInterfaceStyle is "Dark" while the system is dark,
// including when it switches automatically, and absent while it is light.
// Asking NSApp for its effective appearance would need an application object,
// which core/ does not own.
fn native_system_appearance() SystemAppearance {
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	defaults := macos.msg_id(macos.get_class('NSUserDefaults'), 'standardUserDefaults')
	if defaults == unsafe { nil } {
		return .unknown
	}
	style := macos.msg_id1(defaults, 'stringForKey:', macos.nsstring('AppleInterfaceStyle'))
	if style == unsafe { nil } {
		return .light
	}
	return if macos.utf8_string(style).to_lower() == 'dark' { .dark } else { .light }
}

// native_reduced_motion reads macOS's Reduce motion setting without NSApplication.
fn native_reduced_motion() bool {
	pool := macos.autorelease_pool_new()
	defer { macos.release(pool) }
	workspace_cls := macos.get_class('NSWorkspace')
	if workspace_cls == unsafe { nil } { return false }
	workspace := macos.msg_id(workspace_cls, 'sharedWorkspace')
	if workspace == unsafe { nil } { return false }
	$if !ui_headless ? {
		if !darwin_responds_to(workspace, 'accessibilityDisplayShouldReduceMotion') { return false }
	}
	return macos.msg_bool(workspace, 'accessibilityDisplayShouldReduceMotion')
}
