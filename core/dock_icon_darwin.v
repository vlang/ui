// NSApplication only needs the Objective-C runtime bridge, so this file serves
// custom-rendered macOS windows as well as the AppKit backend.
module ui

import macos

#flag darwin -framework AppKit

const ns_activation_policy_regular = i64(0)
const ns_activation_policy_accessory = i64(1)

fn native_set_dock_icon_visible(visible bool) bool {
	app := macos.msg_id(macos.get_class('NSApplication'), 'sharedApplication')
	policy := if visible { ns_activation_policy_regular } else { ns_activation_policy_accessory }
	macos.msg_void_i64(app, 'setActivationPolicy:', policy)
	return macos.msg_i64(app, 'activationPolicy') == policy
}
