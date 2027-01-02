// vtest build: macos && !ui_custom_rendering?
module ui

$if macos && !ui_custom_rendering ? {
	import macos

	// mount_test_host installs a root view that belongs to no window and
	// returns the function that takes it and everything rendered down again.
	fn mount_test_host() fn () {
		pool := macos.autorelease_pool_new()
		ensure_runtime_classes()
		mut st := state()
		old_root := st.root_view
		old_handler := st.button_handler
		st.root_view = native_new_flipped_view(native_rect(0, 0, 240, 120), BoxStyle{})
		st.button_handler = native_new_object('UI2ButtonHandler')
		return fn [pool, old_root, old_handler] () {
			mut st := state()
			for id in embedded_panels().panels.keys() {
				remove_embedded_panel(id)
			}
			remove_stale_nodes(map[string]bool{})
			reset_window_registrations()
			macos.release(st.root_view)
			macos.release(st.button_handler)
			st.root_view = old_root
			st.button_handler = old_handler
			macos.release(pool)
		}
	}

	fn open_test_panel(id string) NativeView {
		root := native_new_flipped_view(native_rect(0, 0, 180, 60), BoxStyle{})
		mut registry := embedded_panels()
		registry.panels[id] = EmbeddedPanel{
			root: root
		}
		return root
	}

	fn test_window_refresh_preserves_embedded_panel_edits_and_actions() {
		unmount := mount_test_host()
		defer {
			unmount()
		}
		st := state()
		panel := open_test_panel('edit')
		field := text_field_with_change_and_submit('name', 'save', '', 'initial',
			rect(10, 10, 160, 24), BoxStyle{}, TextStyle{}, 0)
		mut active := map[string]bool{}
		render_element(panel, field, 'ui-panel/edit', mut active)
		original := embedded_browser_control('name')
		set_text('name', 'draft')
		render_root(screen(0xffffff, [label('host', 'Host', rect(0, 0, 80, 20), TextStyle{})]))
		render_root(screen(0xffffff, []))
		assert 'host' !in st.views
		assert 'name' in st.views
		assert embedded_browser_control('name') == original
		assert text('name') == 'draft'
		assert st.control_ids[u64(original)] == 'save'
		assert st.control_change_ids[u64(original)] == 'name'
		remove_embedded_panel('edit')
		render_root(screen(0xffffff, []))
		assert 'name' !in st.views
		assert 'ui-panel/edit' !in st.nodes
	}

	fn test_window_refresh_preserves_embedded_settings_without_a_panel() {
		unmount := mount_test_host()
		defer {
			unmount()
		}
		st := state()
		settings := native_new_flipped_view(native_rect(0, 0, 180, 60), BoxStyle{})
		defer {
			macos.release(settings)
		}
		update_embedded_settings(settings, view('settings', rect(0, 0, 180, 60), BoxStyle{}, [
			text_field_with_change_and_submit('name', 'save', '', 'initial', rect(10, 10, 160, 24),
				BoxStyle{}, TextStyle{}, 0),
		]))
		assert embedded_panels().panels.len == 0
		original := embedded_browser_control('name')
		set_text('name', 'draft')
		render_root(screen(0xffffff, [label('host', 'Host', rect(0, 0, 80, 20), TextStyle{})]))
		render_root(screen(0xffffff, []))
		assert 'host' !in st.views
		assert !native_is_nil(original)
		assert embedded_browser_control('name') == original
		assert text('name') == 'draft'
		assert st.control_ids[u64(original)] == 'save'
		assert st.control_change_ids[u64(original)] == 'name'
		remove_embedded_settings()
		render_root(screen(0xffffff, []))
		assert 'name' !in st.views
		assert 'ui-embedded-settings' !in st.nodes
	}

	fn test_window_refresh_with_a_panel_drops_stale_hover_ids() {
		unmount := mount_test_host()
		defer {
			unmount()
		}
		st := state()
		open_test_panel('open')
		row := view('row', rect(0, 0, 80, 20), BoxStyle{}, [])
		hoverable := Element{
			...row
			hoverable: true
		}
		render_root(screen(0xffffff, [hoverable]))
		native := st.views['row'] or { native_nil_view() }
		assert !native_is_nil(native)
		assert st.hover_ids[u64(voidptr(native))] == 'row'
		// The same native view now shows an element that does not ask for hover.
		render_root(screen(0xffffff, [row]))
		assert voidptr(st.views['row'] or { native_nil_view() }) == voidptr(native)
		assert st.hover_ids.len == 0
		// A removed view must not leave its address behind.
		render_root(screen(0xffffff, [hoverable]))
		assert st.hover_ids.len == 1
		render_root(screen(0xffffff, []))
		assert st.hover_ids.len == 0
	}

	fn test_window_refresh_with_a_panel_drops_ids_an_element_lost() {
		unmount := mount_test_host()
		defer {
			unmount()
		}
		st := state()
		open_test_panel('open')
		list := scroll('list', rect(0, 0, 80, 40), 0xffffff, [])
		notes := text_area('notes', 'text', rect(0, 40, 80, 40), BoxStyle{}, TextStyle{})
		render_root(screen(0xffffff, [list, notes]))
		list_view := st.nodes['i:0'] or { native_nil_view() }
		notes_view := st.nodes['i:1'] or { native_nil_view() }
		assert st.scroll_ids.values() == ['list']
		assert st.textview_ids.values() == ['notes']
		assert st.textview_action_ids.values() == ['notes']
		render_root(screen(0xffffff, [
			Element{
				...list
				id: ''
			},
			Element{
				...notes
				id: ''
			},
		]))
		assert voidptr(st.nodes['i:0'] or { native_nil_view() }) == voidptr(list_view)
		assert voidptr(st.nodes['i:1'] or { native_nil_view() }) == voidptr(notes_view)
		assert st.scroll_ids.len == 0
		assert st.textview_ids.len == 0
		assert st.textview_action_ids.len == 0
	}
}
