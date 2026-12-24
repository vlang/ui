module ui

$if macos && !ui_custom_rendering ? {
	fn test_window_refresh_preserves_embedded_panel_edits_and_actions() {
		ensure_runtime_classes()
		mut st := state()
		st.root_view = native_new_flipped_view(native_rect(0, 0, 240, 120), BoxStyle{})
		st.button_handler = native_new_object('UI2ButtonHandler')
		mut registry := embedded_panels()
		panel := native_new_flipped_view(native_rect(0, 0, 180, 60), BoxStyle{})
		registry.panels['edit'] = EmbeddedPanel{
			root: panel
		}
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
}
