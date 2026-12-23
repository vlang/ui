// Only macOS has a Dock.
module ui

fn native_set_dock_icon_visible(_visible bool) bool {
	return false
}
