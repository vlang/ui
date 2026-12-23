module ui

fn test_dock_icon_choice_is_applied_and_remembered() {
	supported := $if macos { true } $else { false }
	assert set_dock_icon_visible(false) == supported
	assert dock_icon_state.hidden
	assert set_dock_icon_visible(true) == supported
	assert !dock_icon_state.hidden
}
