module ui

// keep_application_focus asks the desktop to retain keyboard focus without
// selecting a particular control. Call on the UI thread while a visible
// window needs focus, and pass false when it no longer needs it. Windows
// may release the foreground lock on user input. The native macOS backend
// requests activation on each true call. Other backends report false.
pub fn keep_application_focus(enabled bool) bool {
	$if macos {
		$if !ui_custom_rendering ? {
			if enabled {
				native_activate()
			}
			return true
		}
	} $else $if windows {
		return windows_keep_application_focus(enabled)
	}
	return false
}
