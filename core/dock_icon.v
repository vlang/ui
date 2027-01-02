module ui

@[heap]
struct DockIconState {
mut:
	hidden bool
}

const dock_icon_state = &DockIconState{}

// set_dock_icon_visible shows or hides the application's macOS Dock icon.
// Without one the application also leaves the Cmd-Tab switcher; its windows
// still open, take focus and receive keys. A helper process that opens a window
// on behalf of another application uses it to avoid showing up as a second app.
//
// Call it before `run_window` (and before any `message_box`); every run function
// keeps the choice. With `-d ui_custom_rendering` the icon may still show briefly
// while the window launches: Sokol makes the application a regular one before UI
// can hide it again. It reports whether the platform applied the choice;
// platforms without a Dock report false.
pub fn set_dock_icon_visible(visible bool) bool {
	mut state := unsafe { dock_icon_state }
	state.hidden = !visible
	return native_set_dock_icon_visible(visible)
}
