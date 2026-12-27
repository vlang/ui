// NSHapticFeedbackManager and NSDockTile only need the Objective-C runtime
// bridge, so this file serves custom-rendered macOS windows as well as the
// AppKit backend.
module ui

import macos

#flag darwin -framework AppKit
#insert "@VMODROOT/core/platform_darwin.h"

fn C.ui2_platform_perform_feedback(performer voidptr, pattern i64, performance_time i64)
fn C.ui2_platform_open_url(workspace voidptr, url voidptr) bool

// NSHapticFeedbackPerformanceTime from AppKit's NSHapticFeedback.h. ui asks
// for .now so a tap fires immediately rather than waiting for the next drawing
// pass, which is what .default currently means.
enum NSHapticFeedbackPerformanceTime {
	default_time   = 0
	now            = 1
	draw_completed = 2
}

fn native_haptic_supported() bool {
	return true
}

fn native_haptic(style HapticStyle) bool {
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	performer := macos.msg_id(macos.get_class('NSHapticFeedbackManager'), 'defaultPerformer')
	if performer == unsafe { nil } {
		return false
	}
	// NSHapticFeedbackPattern values: generic, alignment and level change.
	pattern := match style {
		.light { 0 }
		.medium { 1 }
		.heavy { 2 }
		.selection { 1 }
		.success { 2 }
		.warning { 0 }
		.error { 2 }
	}
	C.ui2_platform_perform_feedback(performer, i64(pattern), i64(NSHapticFeedbackPerformanceTime.now))
	return true
}

fn native_app_badge_supported() bool {
	return true
}

fn native_set_app_badge(count int) bool {
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	app := macos.msg_id(macos.get_class('NSApplication'), 'sharedApplication')
	if app == unsafe { nil } {
		return false
	}
	tile := macos.msg_id(app, 'dockTile')
	if tile == unsafe { nil } {
		return false
	}
	label := if count <= 0 { '' } else { count.str() }
	macos.msg_void1(tile, 'setBadgeLabel:', macos.nsstring(label))
	return true
}

fn native_open_url_supported() bool {
	return true
}

fn native_open_url(url string) bool {
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	workspace := macos.msg_id(macos.get_class('NSWorkspace'), 'sharedWorkspace')
	if workspace == unsafe { nil } {
		return false
	}
	target := macos.msg_id1(macos.get_class('NSURL'), 'URLWithString:', macos.nsstring(url))
	if target == unsafe { nil } {
		return false
	}
	return C.ui2_platform_open_url(workspace, target)
}

// The share sheet picker anchors to a view the shared layer does not own, so
// macOS answers unsupported here; apps that need it draw their own target
// list on top of share-capable backends.
fn native_share_supported() bool {
	return false
}

fn native_share_text(_text string) bool {
	return false
}

fn native_is_wayland() bool {
	return false
}

fn native_wayland_handles() (voidptr, voidptr) {
	return unsafe { nil }, unsafe { nil }
}

fn native_set_ime_cursor_rect(_x f64, _y f64, _width f64, _height f64) {}
