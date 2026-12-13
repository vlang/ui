module ui

// Safe no-op AT-SPI2 hooks outside `-d ui_linux_atspi` Linux builds so default
// builds compile zero ATK/GLib code.
$if !(linux && ui_linux_atspi ?&& !ui_headless ?) {
	pub fn atspi_bridge_enabled() bool {
		return false
	}

	pub fn atspi_set_described_by(_id string, _target_id string) {}

	pub fn atspi_set_invalid(_id string, _invalid bool) {}

	pub fn atspi_sync_frame(_root Element, _focused_id string, _open_dropdown_id string) {}

	pub fn atspi_clear_frame() {}
}
