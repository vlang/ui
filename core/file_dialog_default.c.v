// Fallback for targets whose platform dialog needs a UI callback this layer
// cannot install, including Android and iOS.
module ui

fn native_file_dialog_supported() bool {
	return false
}

fn native_file_dialog(cfg FileDialogConfig) []string {
	eprintln('ui: native file dialogs are unavailable on this target')
	return []string{}
}
