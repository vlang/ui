module ui

import macos

// macos_menu_titles lists the row titles of an NSMenu ('-' for a separator).
fn macos_menu_titles(menu macos.Id) []string {
	mut out := []string{}
	for i in 0 .. macos.msg_i64(menu, 'numberOfItems') {
		item := macos.msg_id_u64(menu, 'itemAtIndex:', u64(i))
		if macos.msg_bool(item, 'isSeparatorItem') {
			out << '-'
		} else {
			out << macos.utf8_string(macos.msg_id(item, 'title'))
		}
	}
	return out
}

fn macos_submenu(main_menu macos.Id, i int) macos.Id {
	return macos.msg_id(macos.msg_id_u64(main_menu, 'itemAtIndex:', u64(i)), 'submenu')
}

fn test_macos_menu_bar_puts_the_apps_rows_in_its_application_menu() {
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	macos_install_menu_bar('Demo', [
		Menu{
			title: 'Demo'
			items: [menu_item('about', 'About Demo'),
				menu_item_with_shortcut('settings', 'Settings…', 'cmd+,')]
		},
		Menu{
			title: 'File'
			items: [menu_item_with_shortcut('new', 'New', 'cmd+n')]
		},
	])
	main_menu := macos.msg_id(macos_shared_application(), 'mainMenu')
	// The app's own menu is not a second menu: the bar is the application
	// menu, File, and the Window menu every Mac app has.
	assert macos.msg_i64(main_menu, 'numberOfItems') == 3
	assert macos_menu_titles(macos_submenu(main_menu, 0)) == ['About Demo', 'Settings…', '-',
		'Hide Demo', 'Hide Others', 'Show All', '-', 'Quit Demo']
	assert macos_menu_titles(macos_submenu(main_menu, 1)) == ['New']
	window := macos_submenu(main_menu, 2)
	assert macos_menu_titles(window) == ['Minimize', 'Zoom', '-', 'Bring All to Front']
	assert macos.msg_id(macos_shared_application(), 'windowsMenu') == window
	// Settings still emits its id; Hide is AppKit's own.
	settings := macos.msg_id_u64(macos_submenu(main_menu, 0), 'itemAtIndex:', 1)
	assert macos_menu_state().bar_ids[u64(voidptr(settings))] == 'settings'
	hide := macos.msg_id_u64(macos_submenu(main_menu, 0), 'itemAtIndex:', 3)
	assert u64(voidptr(hide)) !in macos_menu_state().bar_ids
}

fn test_macos_menu_bar_adds_the_window_rows_to_a_declared_window_menu() {
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	// Declared before File, the Window menu still ends the bar.
	macos_install_menu_bar('Demo', [
		Menu{
			title: 'Window'
			items: [menu_item('float', 'Float on Top')]
		},
		Menu{
			title: 'File'
			items: [menu_item('open', 'Open')]
		},
	])
	main_menu := macos.msg_id(macos_shared_application(), 'mainMenu')
	assert macos.msg_i64(main_menu, 'numberOfItems') == 3
	assert macos_menu_titles(macos_submenu(main_menu, 1)) == ['Open']
	window := macos_submenu(main_menu, 2)
	assert macos_menu_titles(window) == ['Float on Top', '-', 'Minimize', 'Zoom', '-',
		'Bring All to Front']
	assert macos.msg_id(macos_shared_application(), 'windowsMenu') == window
	// Without rows of its own, the application menu starts at Hide.
	assert macos_menu_titles(macos_submenu(main_menu, 0))[0] == 'Hide Demo'
}

fn test_macos_menu_bar_tolerates_empty_and_repeated_menus() {
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	macos_install_menu_bar('Demo', [
		Menu{
			title: 'Demo'
		},
		Menu{
			title: 'Window'
		},
		Menu{
			title: 'Window'
			items: [menu_item('float', 'Float on Top')]
		},
	])
	main_menu := macos.msg_id(macos_shared_application(), 'mainMenu')
	assert macos.msg_i64(main_menu, 'numberOfItems') == 3
	// An empty app menu adds no separator before the system rows.
	assert macos_menu_titles(macos_submenu(main_menu, 0))[0] == 'Hide Demo'
	// The first Window menu takes the window rows, even with none of its own,
	// and ends the bar; a second one stays as declared.
	assert macos_menu_titles(macos_submenu(main_menu, 1)) == ['Float on Top']
	assert macos_menu_titles(macos_submenu(main_menu, 2)) == ['Minimize', 'Zoom', '-',
		'Bring All to Front']
}

fn test_macos_menu_bar_ends_with_window_and_then_a_declared_help_menu() {
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	file := Menu{
		title: 'File'
		items: [menu_item('open', 'Open')]
	}
	window := Menu{
		title: 'Window'
		items: [menu_item('float', 'Float on Top')]
	}
	help := Menu{
		title: 'Help'
		items: [menu_item('guide', 'User Guide')]
	}
	system_rows := ['Minimize', 'Zoom', '-', 'Bring All to Front']
	for menus in [[file, window, help], [window, help, file], [help, file]] {
		macos_install_menu_bar('Demo', menus)
		main_menu := macos.msg_id(macos_shared_application(), 'mainMenu')
		assert macos.msg_i64(main_menu, 'numberOfItems') == 4
		assert macos_menu_titles(main_menu)[1..] == ['File', 'Window', 'Help']
		assert macos_menu_titles(macos_submenu(main_menu, 0))[0] == 'Hide Demo'
		assert macos_menu_titles(macos_submenu(main_menu, 1)) == ['Open']
		window_menu := macos_submenu(main_menu, 2)
		window_rows := if menus.len == 3 { ['Float on Top', '-'] } else { []string{} }
		assert macos_menu_titles(window_menu)[..window_rows.len] == window_rows
		assert macos_menu_titles(window_menu)[window_rows.len..] == system_rows
		assert macos.msg_id(macos_shared_application(), 'windowsMenu') == window_menu
		help_menu := macos_submenu(main_menu, 3)
		assert macos_menu_titles(help_menu) == ['User Guide']
		guide := macos.msg_id_u64(help_menu, 'itemAtIndex:', 0)
		assert macos_menu_state().bar_ids[u64(voidptr(guide))] == 'guide'
	}
	// A second Help menu stays where it was declared.
	macos_install_menu_bar('Demo', [help, help, file])
	main_menu := macos.msg_id(macos_shared_application(), 'mainMenu')
	assert macos_menu_titles(main_menu)[1..] == ['Help', 'File', 'Window', 'Help']
}
