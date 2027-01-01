// Fallback for targets with no integration this layer can drive. Every
// desktop and mobile OS ships its own bridge file, so this only answers for
// the platforms none of them covers.
module ui

fn native_haptic_supported() bool {
	return false
}

fn native_haptic(_style HapticStyle) bool {
	return false
}

fn native_app_badge_supported() bool {
	return false
}

fn native_set_app_badge(_count int) bool {
	return false
}

fn native_open_url_supported() bool {
	return false
}

fn native_open_url(_url string) bool {
	return false
}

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
