// vtest build: macos
module ui

$if macos {
	import macos

	fn alert_button_info(ns_alert macos.Id) ([]string, []string, []u64) {
		arr := macos.msg_id(ns_alert, 'buttons')
		count := macos.msg_u64(arr, 'count')
		mut titles := []string{cap: int(count)}
		mut keys := []string{cap: int(count)}
		mut modifiers := []u64{cap: int(count)}
		for i in u64(0) .. count {
			btn := macos.msg_id_u64(arr, 'objectAtIndex:', i)
			titles << macos.utf8_string(macos.msg_id(btn, 'title'))
			keys << macos.utf8_string(macos.msg_id(btn, 'keyEquivalent'))
			modifiers << macos.msg_u64(btn, 'keyEquivalentModifierMask')
		}
		return titles, keys, modifiers
	}
}

fn test_darwin_alert_binds_escape_to_last_button_of_every_multi_button_set() {
	$if macos {
		pool := macos.autorelease_pool_new()
		defer {
			macos.release(pool)
		}
		sets := [
			MessageBoxButtons.ok,
			.ok_cancel,
			.yes_no,
			.yes_no_cancel,
			.retry_cancel,
		]
		for buttons in sets {
			ns_alert := native_build_alert(
				title:   'Confirm'
				text:    'Proceed with action?'
				style:   .question
				buttons: buttons
			)
			assert ns_alert != unsafe { nil }
			titles, keys, modifiers := alert_button_info(ns_alert)
			macos.release(ns_alert)
			expected_titles := message_box_button_titles(buttons)
			assert titles == expected_titles
			assert keys[0] == '\r'
			assert modifiers[0] == 0
			if expected_titles.len > 1 {
				assert keys[expected_titles.len - 1] == '\x1b'
				assert modifiers.last() == 0
				for middle in 1 .. expected_titles.len - 1 {
					assert keys[middle] == ''
				}
			} else {
				assert keys.len == 1
				assert keys[0] == '\r'
			}
		}
	}
}

fn test_darwin_alert_uses_custom_button_titles() {
	$if macos {
		pool := macos.autorelease_pool_new()
		defer {
			macos.release(pool)
		}
		ns_alert := native_build_alert(
			title:         'Delete file?'
			text:          'This cannot be undone.'
			buttons:       .ok_cancel
			button_titles: ['Delete', 'Keep']
		)
		assert ns_alert != unsafe { nil }
		titles, keys, _ := alert_button_info(ns_alert)
		macos.release(ns_alert)
		assert titles == ['Delete', 'Keep']
		assert keys == ['\r', '\x1b']
	}
}

fn test_darwin_alert_maps_styles_and_promotes_body_when_title_empty() {
	$if macos {
		pool := macos.autorelease_pool_new()
		defer {
			macos.release(pool)
		}
		a1 := native_build_alert(
			title: ''
			text:  'Disk full'
			style: .error
		)
		assert a1 != unsafe { nil }
		msg1 := macos.utf8_string(macos.msg_id(a1, 'messageText'))
		info1 := macos.utf8_string(macos.msg_id(a1, 'informativeText'))
		style1 := macos.msg_u64(a1, 'alertStyle')
		macos.release(a1)
		assert msg1 == 'Disk full'
		assert info1 == ''
		assert style1 == ns_alert_style_critical

		a2 := native_build_alert(
			title: 'Heads up'
			text:  'Unsaved changes'
			style: .warning
		)
		assert a2 != unsafe { nil }
		msg2 := macos.utf8_string(macos.msg_id(a2, 'messageText'))
		info2 := macos.utf8_string(macos.msg_id(a2, 'informativeText'))
		style2 := macos.msg_u64(a2, 'alertStyle')
		macos.release(a2)
		assert msg2 == 'Heads up'
		assert info2 == 'Unsaved changes'
		assert style2 == ns_alert_style_warning
	}
}
