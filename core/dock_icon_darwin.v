// NSApplication only needs the Objective-C runtime bridge, so this file serves
// custom-rendered macOS windows as well as the AppKit backend.
module ui

import macos

#flag darwin -framework AppKit

const ns_activation_policy_regular = i64(0)
const ns_activation_policy_accessory = i64(1)

// Changing the policy can deactivate an active application, which drops its
// windows behind others, so an active one is activated again.
fn native_set_dock_icon_visible(visible bool) bool {
	app := macos_shared_application()
	was_active := macos.msg_bool(app, 'isActive')
	policy := if visible { ns_activation_policy_regular } else { ns_activation_policy_accessory }
	macos.msg_void_i64(app, 'setActivationPolicy:', policy)
	if was_active {
		native_activate_application()
	}
	return macos.msg_i64(app, 'activationPolicy') == policy
}

fn native_activate_application() {
	macos.msg_void_bool(macos_shared_application(), 'activateIgnoringOtherApps:', true)
}
