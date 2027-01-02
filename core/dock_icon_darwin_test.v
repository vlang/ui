module ui

import macos

@[heap]
struct DockTestApplication {
mut:
	active      bool
	activations int
}

const dock_test_application = &DockTestApplication{}

fn dock_test_is_active(_self voidptr, _cmd voidptr) bool {
	return dock_test_application.active
}

fn dock_test_activate(_self voidptr, _cmd voidptr, _ignoring_others bool) {
	mut state := unsafe { dock_test_application }
	state.activations++
}

// The shared application becomes an NSApplication subclass whose active state the
// test controls; the activation policy stays AppKit's own.
fn testsuite_begin() {
	cls := macos.allocate_class_pair(macos.get_class('NSApplication'), 'UI2DockTestApplication')
	macos.add_method(cls, 'isActive', voidptr(dock_test_is_active), 'B@:')
	macos.add_method(cls, 'activateIgnoringOtherApps:', voidptr(dock_test_activate), 'v@:B')
	macos.register_class_pair(cls)
	assert macos.msg_id(cls, 'sharedApplication') == macos_shared_application()
}

fn test_dock_icon_sets_the_policy_and_only_reactivates_an_active_application() {
	mut state := unsafe { dock_test_application }
	app := macos_shared_application()
	for active in [false, true] {
		state.active = active
		state.activations = 0
		assert set_dock_icon_visible(false)
		assert macos.msg_i64(app, 'activationPolicy') == 1
		assert state.activations == if active { 1 } else { 0 }
		assert set_dock_icon_visible(true)
		assert macos.msg_i64(app, 'activationPolicy') == 0
		assert state.activations == if active { 2 } else { 0 }
	}
}
