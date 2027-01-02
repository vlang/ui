module ui

fn test_release_application_focus_without_a_window() {
	$if macos {
		$if !ui_custom_rendering ? {
			assert keep_application_focus(false)
			return
		}
	}
	$if !windows {
		assert !keep_application_focus(false)
		assert !keep_application_focus(true)
	}
}
