// vfmt off
@[has_globals]
module ui

$if (android || linux || freebsd || openbsd || netbsd || dragonfly || solaris || ((macos || windows) && ui_custom_rendering ?)) && !ui_headless ? {
	__global scroll_test_events = []string{}
	__global scroll_test_measurements = 0

	fn reset_scroll_test_state() {
		reset_scroll_test_globals()
		scroll_test_events = []string{}
		scroll_test_measurements = 0
		close_dropdown()
	}

	fn scroll_test_width(line string) f64 {
		scroll_test_measurements++
		return f64(line.runes().len) * 10
	}

	fn scroll_test_changed(id string) {
		scroll_test_events << id
	}

fn test_text_area_wraps_words_and_preserves_explicit_blank_lines() {
		reset_scroll_test_state()
		assert wrap_text_area_lines('one two three', 70, scroll_test_width) == ['one two', 'three']
		assert wrap_text_area_lines('one\r\n\r\ntwo\n', 100, scroll_test_width) == ['one', '', 'two', '']
		assert wrap_text_area_lines('', 100, scroll_test_width) == ['']
		assert wrap_text_area_lines('one\ttwo', 30, scroll_test_width) == ['one', 'two']
	}

	fn test_page_navigation_scrolls_the_focused_text_area() {
		reset_scroll_test_state()
		frame := rect(0, 0, 100, 80)
		register_scroll_view('notes', frame, frame, 400, true, true, false)
		set_test_focused_field('notes')
		page_focused_text_area(1)
		assert scroll_offset('notes') == 80
		page_focused_text_area(10)
		assert scroll_offset('notes') == 320
		page_focused_text_area(-1)
		assert scroll_offset('notes') == 240
	}

	fn test_text_area_wraps_long_words_without_splitting_utf8_bytes() {
		reset_scroll_test_state()
		assert wrap_text_area_lines('é界🙂abcd', 30, scroll_test_width) == ['é界🙂', 'abc', 'd']
		assert wrap_text_area_lines('é界', 1, scroll_test_width) == ['é', '界']
		assert wrap_text_area_lines('abc', 0, scroll_test_width).len == 0
		assert wrap_text_area_lines('abc', -1, scroll_test_width).len == 0
	}

	fn test_text_area_does_not_limit_content_to_one_thousand_lines() {
		reset_scroll_test_state()
		mut lines := []string{}
		for index in 0 .. 1105 {
			lines << 'line ${index}'
		}
		assert wrap_text_area_lines(lines.join('\n'), 500, scroll_test_width) == lines
	}

	fn test_text_area_wrap_cache_tracks_text_width_and_font_changes() {
		reset_scroll_test_state()
		style := TextStyle{}
		assert text_area_lines('text', 'abcdef', 30, style, 15, scroll_test_width) == ['abc', 'def']
		measured := scroll_test_measurements
		assert text_area_lines('text', 'abcdef', 30, style, 15, scroll_test_width) == ['abc', 'def']
		assert scroll_test_measurements == measured
		assert text_area_lines('text', 'abcdef', 60, style, 15, scroll_test_width) == ['abcdef']
		assert text_area_lines('text', 'new', 60, style, 15, scroll_test_width) == ['new']
		before_font := scroll_test_measurements
		text_area_lines('text', 'new', 60, TextStyle{size: 20}, 20, scroll_test_width)
		assert scroll_test_measurements > before_font
	}

	fn test_text_area_content_is_top_aligned_and_clipped_inside_its_pane() {
		content := text_area_content_rect(rect(20, 100, 200, 216), 12, true)
		assert content == rect(32, 108, 176, 200)
		first, last := visible_text_area_rows(100, content.y, 20, 0, content)
		assert first == 0
		assert last == 10
		bottom_first, bottom_last := visible_text_area_rows(100, content.y, 20, 1800, content)
		assert bottom_first == 90
		assert bottom_last == 100
		parent_clip := intersect_rect(content, rect(0, 138, 150, 70))
		assert parent_clip == rect(32, 138, 118, 70)
		clipped_first, clipped_last := visible_text_area_rows(100, content.y, 20, 0, parent_clip)
		assert clipped_first == 1
		assert clipped_last == 5
		empty_first, empty_last := visible_text_area_rows(100, content.y, 20, 0, Rect{})
		assert empty_first == 0
		assert empty_last == 0
		small := text_area_content_rect(rect(0, 0, 10, 10), 12, true)
		assert small.width == 0
		assert small.height == 0
	}

	fn scroll_test_panes() {
		clip := rect(0, 0, 300, 200)
		// Read-only text areas register exactly like editable areas: registration
		// is outside the editable hit-target branch in render_element.
		register_scroll_view('info', rect(0, 0, 100, 100), clip, 400, true, true, false)
		register_scroll_view('text', rect(120, 0, 100, 100), clip, 1000, true, true, false)
	}

	fn test_readonly_panes_scroll_independently_with_wheel_and_drag() {
		reset_scroll_test_state()
		scroll_test_panes()
		on_scroll(scroll_test_changed)
		handle_mouse_scroll(150, 50, -2)
		assert scroll_offset('text') == 96
		assert scroll_offset('info') == 0
		handle_mouse_scroll(50, 50, -1)
		assert scroll_offset('info') == 48
		handle_mouse_scroll(110, 50, -1)
		assert scroll_offset('info') == 48
		assert scroll_offset('text') == 96
		handle_touch_down(150, 80)
		handle_touch_move(150, 30)
		handle_touch_up(150, 30)
		assert scroll_offset('text') == 146
		assert scroll_offset('info') == 48
		assert embedded_focused_field() == ''
		assert scroll_test_events == ['text', 'info', 'text']
	}

	fn test_text_area_scroll_clamps_at_both_ends() {
		reset_scroll_test_state()
		scroll_test_panes()
		on_scroll(scroll_test_changed)
		handle_mouse_scroll(150, 50, -1000)
		assert scroll_offset('text') == 900
		handle_mouse_scroll(150, 50, -1000)
		assert scroll_test_events.len == 1
		handle_mouse_scroll(150, 50, 1000)
		assert scroll_offset('text') == 0
		handle_mouse_scroll(150, 50, 1000)
		assert scroll_test_events == ['text', 'text']
	}

	fn test_text_area_scroll_survives_rebuild_and_clamps_after_resize_or_edit() {
		reset_scroll_test_state()
		scroll_test_panes()
		handle_mouse_scroll(150, 50, -2)
		reset_scroll_frame()
		clip := rect(0, 0, 500, 500)
		assert register_scroll_view('text', rect(120, 0, 200, 200), clip, 1000, true, true, false) == 96
		on_scroll(scroll_test_changed)
		reset_scroll_frame()
		assert register_scroll_view('text', rect(120, 0, 200, 950), clip, 1000, true, true, false) == 50
		reset_scroll_frame()
		assert register_scroll_view('text', rect(120, 0, 200, 950), clip, 30, true, true, false) == 0
		assert scroll_test_events == ['text', 'text']
	}

	fn test_text_area_scroll_hit_testing_uses_visible_clip_and_inner_first_order() {
		reset_scroll_test_state()
		clip := rect(0, 0, 300, 300)
		register_scroll_view('outer', clip, clip, 1000, true, true, false)
		register_scroll_view('inner', rect(20, 20, 100, 200), rect(0, 0, 300, 100), 1000,
			true, true, false)
		assert scroll_maximum('inner') == 800
		assert get_scroll_areas()['inner'] == rect(20, 20, 100, 80)
		handle_mouse_scroll(50, 50, -1)
		assert scroll_offset('inner') == 48
		assert scroll_offset('outer') == 0
		handle_mouse_scroll(50, 150, -1)
		assert scroll_offset('outer') == 48
		assert scroll_offset('inner') == 48
	}

	fn test_scroll_hit_testing_falls_through_a_fitted_child_to_its_parent() {
		reset_scroll_test_state()
		clip := rect(0, 0, 300, 300)
		register_scroll_view('outer', clip, clip, 1000, true, true, false)
		register_scroll_view('inner', rect(20, 20, 100, 100), clip, 100, true, true,
			false)
		assert scroll_maximum('inner') == 0
		assert scroll_hit_test(50, 50) == 'outer'
		handle_mouse_scroll(50, 50, -1)
		assert scroll_offset('inner') == 0
		assert scroll_offset('outer') == 48
	}

	fn nested_scroll_test_panes() {
		clip := rect(0, 0, 300, 300)
		register_scroll_view('outer', clip, clip, 1200, true, true, false)
		register_scroll_view_in_parent('inner', 'outer', rect(20, 20, 100, 100), clip,
			200, true, true, false)
	}

	fn test_mouse_wheel_chains_remaining_delta_to_a_parent_at_child_boundary() {
		reset_scroll_test_state()
		nested_scroll_test_panes()
		set_scroll_offset('inner', 80, scroll_maximum('inner'))
		on_scroll(scroll_test_changed)

		handle_mouse_scroll(50, 50, -1)
		assert scroll_offset('inner') == 100
		assert scroll_offset('outer') == 28
		handle_mouse_scroll(50, 50, -1)
		assert scroll_offset('inner') == 100
		assert scroll_offset('outer') == 76
		assert scroll_test_events == ['inner', 'outer', 'outer']

		set_scroll_offset('inner', 0, scroll_maximum('inner'))
		scroll_test_events = []string{}
		handle_mouse_scroll(50, 50, 1)
		assert scroll_offset('inner') == 0
		assert scroll_offset('outer') == 28
		assert scroll_test_events == ['outer']
	}

	fn test_touch_drag_chains_remaining_delta_and_reverses_into_the_child() {
		reset_scroll_test_state()
		nested_scroll_test_panes()
		set_scroll_offset('inner', 80, scroll_maximum('inner'))
		on_scroll(scroll_test_changed)

		handle_touch_down(50, 80)
		handle_touch_move(50, 30)
		assert scroll_offset('inner') == 100
		assert scroll_offset('outer') == 30
		handle_touch_move(50, 0)
		assert scroll_offset('inner') == 100
		assert scroll_offset('outer') == 60
		handle_touch_move(50, 40)
		assert scroll_offset('inner') == 60
		assert scroll_offset('outer') == 60
		handle_touch_up(50, 40)
		assert scroll_test_events == ['inner', 'outer', 'outer', 'inner']
	}

	fn test_touch_drag_keeps_its_parent_chain_when_the_child_is_culled() {
		reset_scroll_test_state()
		nested_scroll_test_panes()
		set_scroll_offset('inner', 80, scroll_maximum('inner'))

		handle_touch_down(50, 80)
		assert get_touch_state().scroll_chain == ['inner', 'outer']
		handle_touch_move(50, 30)
		assert scroll_offset('inner') == 100
		assert scroll_offset('outer') == 30

		// Simulate the next frame after the parent has moved the child outside
		// its viewport. Only the parent is registered, but the renderer retains
		// scroll state from the child's still-mounted element subtree.
		clear_active_scrolls_for_test()
		reset_scroll_frame()
		clip := rect(0, 0, 300, 300)
		register_scroll_view('outer', clip, clip, 1200, true, true, false)
		retain_culled_scroll_state(Element{
			kind: .view
			children: [Element{
				kind: .scroll
				id: 'inner'
			}]
		})
		prune_unmounted_state()
		assert 'inner' !in get_scroll_viewports()
		assert scroll_offset('inner') == 100
		assert get_scroll_content_h()['inner'] == 200
		assert get_scroll_parents().len == 0

		handle_touch_move(50, 0)
		assert scroll_offset('outer') == 60
		handle_touch_move(50, 40)
		assert scroll_offset('outer') == 20

		// Re-registering the child after it re-enters the viewport restores its
		// previous position instead of jumping back to the top.
		reset_scroll_frame()
		register_scroll_view('outer', clip, clip, 1200, true, true, false)
		assert register_scroll_view_in_parent('inner', 'outer', rect(20, 20, 100,
			100), clip, 200, true, true, false) == 100
		handle_touch_up(50, 40)
	}

	fn test_keyed_anonymous_text_areas_get_independent_nested_scroll_state() {
		reset_scroll_test_state()
		first := Element{kind: .text_area, key: '0'}
		second := Element{kind: .text_area, key: '1'}
		first_id := text_area_scroll_id(first)
		second_id := text_area_scroll_id(second)
		assert first_id == anonymous_text_area_scroll_prefix + '0'
		assert second_id == anonymous_text_area_scroll_prefix + '1'
		assert first_id != second_id
		assert text_area_scroll_id(Element{kind: .text_area, id: 'notes', key: '0'}) == 'notes'
		assert text_area_scroll_id(Element{kind: .text_area}) == ''

		clip := rect(0, 0, 300, 200)
		register_scroll_view('outer', clip, clip, 1000, true, true, false)
		register_scroll_view(first_id, rect(20, 20, 100, 100), clip, 600, true, true, false)
		register_scroll_view(second_id, rect(140, 20, 100, 100), clip, 600, true, true, false)
		handle_mouse_scroll(50, 50, -1)
		assert scroll_offset(first_id) == 48
		assert scroll_offset(second_id) == 0
		assert scroll_offset('outer') == 0
		handle_mouse_scroll(170, 50, -2)
		assert scroll_offset(first_id) == 48
		assert scroll_offset(second_id) == 96
		assert scroll_offset('outer') == 0
	}

	fn test_short_disabled_and_hidden_scrollbar_panes() {
		reset_scroll_test_state()
		frame := rect(0, 0, 100, 100)
		register_scroll_view('short', frame, frame, 50, true, true, false)
		assert scroll_hit_test(50, 50) == ''
		on_scroll(scroll_test_changed)
		handle_mouse_scroll(50, 50, -1)
		assert scroll_offset('short') == 0
		assert scroll_test_events.len == 0
		reset_scroll_frame()
		register_scroll_view('disabled', frame, frame, 1000, false, true, false)
		assert scroll_hit_test(50, 50) == ''
		reset_scroll_frame()
		register_scroll_view('hidden-bar', frame, frame, 1000, true, false, false)
		assert 'hidden-bar' !in get_scrollbar_geometries()
		handle_mouse_scroll(50, 50, -0.5)
		assert scroll_offset('hidden-bar') == 24
	}

	fn test_scrollbar_geometry_matches_the_scroll_range() {
		frame := rect(0, 0, 100, 100)
		top := scrollbar_geometry(frame, 1000, 0, false)
		assert top.track == rect(91, 4, 5, 92)
		assert top.thumb == rect(91, 4, 5, 28)
		bottom := scrollbar_geometry(frame, 1000, 900, false)
		assert bottom.thumb.y + bottom.thumb.height == bottom.track.y + bottom.track.height
		assert scrollbar_geometry(frame, 50, 0, false) == ScrollbarGeometry{}
		persistent := scrollbar_geometry(frame, 50, 0, true)
		assert persistent.track == persistent.thumb
		assert scrollbar_geometry(rect(0, 0, 5, 5), 1000, 0, true) == ScrollbarGeometry{}
	}

	fn test_scrollbar_thumb_drag_and_track_click_reach_the_bottom() {
		reset_scroll_test_state()
		frame := rect(0, 0, 100, 100)
		register_scroll_view('text', frame, frame, 1000, true, true, false)
		handle_touch_down(94, 10)
		assert get_touch_state().scrollbar_drag
		handle_touch_move(94, 74)
		handle_touch_up(94, 74)
		assert scroll_offset('text') == 900
		assert embedded_focused_field() == ''
		set_scroll_offset('text', 0, 900)
		reset_scroll_frame()
		register_scroll_view('text', frame, frame, 1000, true, true, false)
		handle_touch_down(94, 90)
		handle_touch_up(94, 90)
		assert scroll_offset('text') == 900
	}

	fn test_scroll_to_rect_uses_the_full_viewport_height() {
		reset_scroll_test_state()
		register_scroll_view('text', rect(0, 0, 100, 100), rect(0, 0, 100, 50), 1000,
			true, true, false)
		scroll_to_rect('text', 0, 950, 10, 10)
		assert scroll_offset('text') == 860
		scroll_to_rect('text', 0, 0, 10, 10)
		assert scroll_offset('text') == 0
	}

	fn test_unmounted_text_area_drops_scroll_and_wrapping_state() {
		reset_scroll_test_state()
		scroll_test_panes()
		text_area_lines('text', 'abcdef', 30, TextStyle{}, 15, scroll_test_width)
		set_test_text_value('text', 'abcdef')
		set_test_text_kind('text', .text_area)
		clear_active_scrolls_for_test()
		reset_scroll_frame()
		prune_unmounted_state()
		assert 'text' !in get_scroll_offsets()
		assert 'text' !in get_scroll_content_h()
		assert 'text' !in get_text_area_layouts()
		assert scroll_hit_test(150, 50) == ''
	}

	fn test_scroll_to_offset_moves_a_registered_scroll_view() {
		reset_scroll_test_state()
		frame := rect(0, 0, 100, 100)
		register_scroll_view('notes', frame, frame, 400, true, true, false)
		scroll_to_offset('notes', 120)
		assert scroll_offset('notes') == 120
		// Past the end settles at the end rather than scrolling into nothing.
		scroll_to_offset('notes', 10_000)
		assert scroll_offset('notes') == 300
		scroll_to_offset('notes', -50)
		assert scroll_offset('notes') == 0
	}

	fn test_scroll_to_offset_survives_until_the_view_exists() {
		reset_scroll_test_state()
		// A screen that opens where it was last left asks before anything is laid out.
		scroll_to_offset('notes', 120)
		frame := rect(0, 0, 100, 100)
		register_scroll_view('notes', frame, frame, 400, true, true, false)
		assert scroll_offset('notes') == 120
	}

	fn test_scroll_to_offset_survives_frames_drawn_without_the_view() {
		reset_scroll_test_state()
		// A conditional or asynchronously loaded pane is not in the tree yet, so frames
		// render without it. Those frames must not take the request away with them.
		scroll_to_offset('notes', 120)
		reset_scroll_frame()
		prune_unmounted_state()
		reset_scroll_frame()
		prune_unmounted_state()
		frame := rect(0, 0, 100, 100)
		register_scroll_view('notes', frame, frame, 400, true, true, false)
		assert scroll_offset('notes') == 120
	}

	fn test_scroll_to_offset_is_spent_once_the_view_takes_it() {
		reset_scroll_test_state()
		scroll_to_offset('notes', 120)
		frame := rect(0, 0, 100, 100)
		register_scroll_view('notes', frame, frame, 400, true, true, false)
		assert scroll_offset('notes') == 120
		// The request is not reapplied over a position the user has since scrolled to.
		set_scroll_offset('notes', 40, scroll_maximum('notes'))
		reset_scroll_frame()
		register_scroll_view('notes', frame, frame, 400, true, true, false)
		assert scroll_offset('notes') == 40
	}

	fn test_scroll_to_offset_is_clamped_once_the_range_is_known() {
		reset_scroll_test_state()
		scroll_to_offset('notes', 10_000)
		frame := rect(0, 0, 100, 100)
		register_scroll_view('notes', frame, frame, 400, true, true, false)
		// Registering learns the real range, so the stored request is brought inside it.
		assert scroll_offset('notes') == 300
	}

	// A pane a hundred wide over four hundred of columns, with no vertical axis.
	fn horizontal_scroll_test_pane() {
		frame := rect(0, 0, 100, 100)
		register_scroll_view('columns', frame, frame, 0, true, false, false)
		register_scroll_view_width('columns', 400, true, false, false)
	}

	fn test_horizontal_wheel_scrolls_a_sideways_pane_and_clamps_at_both_ends() {
		reset_scroll_test_state()
		horizontal_scroll_test_pane()
		on_scroll(scroll_test_changed)
		assert scroll_maximum('columns') == 0
		assert scroll_maximum_x('columns') == 300
		assert scroll_hit_test(50, 50) == 'columns'
		handle_mouse_scroll_horizontal(50, 50, -1)
		assert scroll_horizontal_offset('columns') == 48
		// A plain wheel finds no vertical range here to move.
		handle_mouse_scroll(50, 50, -1)
		assert scroll_offset('columns') == 0
		assert scroll_horizontal_offset('columns') == 48
		handle_mouse_scroll_horizontal(50, 50, -1000)
		assert scroll_horizontal_offset('columns') == 300
		handle_mouse_scroll_horizontal(50, 50, -1000)
		handle_mouse_scroll_horizontal(50, 50, 1000)
		assert scroll_horizontal_offset('columns') == 0
		assert scroll_test_events == ['columns', 'columns', 'columns']
	}

	fn test_sideways_strip_leaves_vertical_distance_to_its_parent() {
		reset_scroll_test_state()
		clip := rect(0, 0, 300, 300)
		register_scroll_view('list', clip, clip, 1200, true, true, false)
		register_scroll_view_in_parent('strip', 'list', rect(20, 20, 100, 100), clip,
			0, true, false, false)
		register_scroll_view_width('strip', 500, true, false, false)
		handle_mouse_scroll(50, 50, -1)
		assert scroll_offset('list') == 48
		assert scroll_offset('strip') == 0
		handle_mouse_scroll_horizontal(50, 50, -1)
		assert scroll_horizontal_offset('strip') == 48
		assert scroll_horizontal_offset('list') == 0
		// A drag moves each axis in the pane that has room for it.
		handle_touch_down(50, 80)
		handle_touch_move(20, 50)
		handle_touch_up(20, 50)
		assert scroll_horizontal_offset('strip') == 78
		assert scroll_offset('list') == 78
		assert scroll_offset('strip') == 0
	}

	fn test_horizontal_scrollbar_geometry_runs_along_the_bottom_edge() {
		frame := rect(0, 0, 100, 100)
		left := scrollbar_geometry_x(frame, 1000, 0, false, false)
		assert left.track == rect(4, 91, 92, 5)
		assert left.thumb == rect(4, 91, 28, 5)
		right := scrollbar_geometry_x(frame, 1000, 900, false, false)
		assert right.thumb.x + right.thumb.width == right.track.x + right.track.width
		// Beside a vertical scroller the track leaves the corner they would share.
		assert scrollbar_geometry_x(frame, 1000, 0, false, true).track == rect(4, 91, 83, 5)
		assert scrollbar_geometry_x(frame, 50, 0, false, false) == ScrollbarGeometry{}
		persistent := scrollbar_geometry_x(frame, 50, 0, true, false)
		assert persistent.track == persistent.thumb
		assert scrollbar_geometry_x(rect(0, 0, 5, 5), 1000, 0, true, false) == ScrollbarGeometry{}
	}

	fn test_horizontal_scrollbar_thumb_drag_and_track_click_reach_the_end() {
		reset_scroll_test_state()
		horizontal_scroll_test_pane()
		handle_touch_down(10, 94)
		assert get_touch_state().scrollbar_drag
		assert get_touch_state().scrollbar_horizontal
		handle_touch_move(74, 94)
		handle_touch_up(74, 94)
		assert scroll_horizontal_offset('columns') == 300
		assert scroll_offset('columns') == 0
		set_scroll_offset_x('columns', 0, 300)
		reset_scroll_frame()
		horizontal_scroll_test_pane()
		handle_touch_down(90, 94)
		handle_touch_up(90, 94)
		assert scroll_horizontal_offset('columns') == 300
	}

	fn test_strip_scrollbar_is_reachable_over_a_column_that_scrolls_beneath_it() {
		reset_scroll_test_state()
		clip := rect(0, 0, 300, 100)
		register_scroll_view('columns', clip, clip, 0, true, false, false)
		register_scroll_view_width('columns', 900, true, false, false)
		register_scroll_view_in_parent('column', 'columns', rect(0, 0, 150, 100), clip,
			400, true, true, false)
		// The press lands on the column, whose strip draws its scroller over it.
		handle_touch_down(20, 94)
		assert get_touch_state().scroll_chain == ['column', 'columns']
		assert get_touch_state().scrollbar_drag
		assert get_touch_state().scrollbar_horizontal
		assert get_touch_state().scroll_id == 'columns'
		handle_touch_move(120, 94)
		handle_touch_up(120, 94)
		assert scroll_horizontal_offset('columns') > 300
		assert scroll_offset('column') == 0
		// The column's own scroller still answers further up.
		handle_touch_down(144, 20)
		assert get_touch_state().scrollbar_drag
		assert !get_touch_state().scrollbar_horizontal
		assert get_touch_state().scroll_id == 'column'
		handle_touch_up(144, 20)
	}

	fn test_scroll_to_rect_brings_a_column_into_view_sideways() {
		reset_scroll_test_state()
		horizontal_scroll_test_pane()
		scroll_to_rect('columns', 350, 0, 50, 10)
		assert scroll_horizontal_offset('columns') == 300
		scroll_to_rect('columns', 120, 0, 50, 10)
		assert scroll_horizontal_offset('columns') == 120
		assert scroll_offset('columns') == 0
	}

	fn test_scroll_to_horizontal_offset_survives_until_the_view_exists() {
		reset_scroll_test_state()
		// Opening a folder asks for the far end before its column has been laid out.
		scroll_to_horizontal_offset('columns', 10_000)
		reset_scroll_frame()
		prune_unmounted_state()
		horizontal_scroll_test_pane()
		assert scroll_horizontal_offset('columns') == 300
		scroll_to_horizontal_offset('columns', 120)
		assert scroll_horizontal_offset('columns') == 120
		scroll_to_horizontal_offset('columns', -50)
		assert scroll_horizontal_offset('columns') == 0
	}

	fn test_scroll_to_horizontal_offset_reaches_a_column_added_by_the_same_event() {
		reset_scroll_test_state()
		horizontal_scroll_test_pane()
		// The event that adds a column asks for the far end before the frame that
		// lays the column out.
		scroll_to_horizontal_offset('columns', 10_000)
		assert scroll_horizontal_offset('columns') == 300
		reset_scroll_frame()
		frame := rect(0, 0, 100, 100)
		register_scroll_view('columns', frame, frame, 0, true, false, false)
		assert register_scroll_view_width('columns', 600, true, false, false) == 500
		// The request is spent, so a later frame leaves a position the user moved to alone.
		set_scroll_offset_x('columns', 40, scroll_maximum_x('columns'))
		reset_scroll_frame()
		register_scroll_view('columns', frame, frame, 0, true, false, false)
		assert register_scroll_view_width('columns', 600, true, false, false) == 40
		// One inside the range is taken at once and replaces what was still waiting.
		scroll_to_horizontal_offset('columns', 10_000)
		scroll_to_horizontal_offset('columns', 120)
		assert scroll_horizontal_offset('columns') == 120
		assert 'columns' !in get_pending_scroll_x()
	}

	fn test_sideways_state_goes_with_the_axis_and_with_the_pane() {
		reset_scroll_test_state()
		horizontal_scroll_test_pane()
		scroll_to_horizontal_offset('columns', 120)
		// Rebuilt without a sideways axis, the pane has nothing left to be scrolled to.
		reset_scroll_frame()
		frame := rect(0, 0, 100, 100)
		register_scroll_view('columns', frame, frame, 0, true, false, false)
		assert register_scroll_view_width('columns', 0, false, false, false) == 0
		assert 'columns' !in get_scrollbar_geometries_x()
		assert scroll_hit_test(50, 50) == ''
		reset_scroll_frame()
		horizontal_scroll_test_pane()
		scroll_to_horizontal_offset('columns', 120)
		clear_active_scrolls_for_test()
		reset_scroll_frame()
		prune_unmounted_state()
		assert 'columns' !in get_scroll_offsets_x()
		assert 'columns' !in get_scroll_content_w()
	}

fn test_text_area_line_ranges_follow_wrapped_source_runes() {
	lines := ['one two', 'three']
	assert text_area_line_rune_ranges('one two three', lines) == [
		TextAreaLineRange{
			start: 0
			end: 7
		},
		TextAreaLineRange{
			start: 8
			end: 13
		},
	]
}

fn test_text_area_line_ranges_keep_original_crlf_offsets() {
	assert text_area_line_rune_ranges('a\r\nbc', ['a', 'bc']) == [
		TextAreaLineRange{
			start: 0
			end: 1
		},
		TextAreaLineRange{
			start: 3
			end: 5
		},
	]
}

fn test_text_area_vertical_and_line_boundary_navigation() {
	reset_scroll_test_state()
	set_test_focused_field('notes')
	set_test_text_area_layout('notes', TextAreaLayout{
		text: 'one\ntwo\nthree'
		lines: ['one', 'two', 'three']
	})
	mut editor := text_editor('one\ntwo\nthree')
	editor.set_caret(6)
	assert move_focused_text_area_caret(mut editor, 1, false)
	assert editor.selection.caret == 10
	assert move_focused_text_area_caret(mut editor, -1, true)
	assert editor.selection == TextSelection{
		anchor: 10
		caret: 6
	}
	assert move_focused_text_area_line_boundary(mut editor, false, false)
	assert editor.selection.caret == 4
	assert move_focused_text_area_line_boundary(mut editor, true, true)
	assert editor.selection == TextSelection{
		anchor: 4
		caret: 7
	}
}

fn test_physical_clip_keeps_fractional_edges_outward() {
	x, y, width, height := physical_clip_edges(rect(0.2, 1.2, 1.2, 2.2), 1.25)
	assert x == 0 && y == 1 && width == 2 && height == 4
	left, top, w, h := physical_clip_edges(rect(4, 6, 20, 30), 2)
	assert left == 8 && top == 12 && w == 40 && h == 60
	_, _, empty_w, empty_h := physical_clip_edges(rect(0.2, 0.2, 0, 2), 1.25)
	assert empty_w == 0 && empty_h == 0
}

fn test_pointer_selection_offsets_match_wrapped_unicode_and_scrolling() {
	layout := TextAreaLayout{ text: 'αβ\r\nsecond line', lines: ['αβ', 'second', 'line'], width: 100, style: TextStyle{ size: 10 }, content: rect(10, 20, 100, 100) }
	height := font_line_height(10)
	assert text_area_pointer_offset(layout, 0, 10, 20, scroll_test_width) == 0
	assert text_area_pointer_offset(layout, 0, 30, 20, scroll_test_width) == 2
	assert text_area_pointer_offset(layout, 0, 10, 20 + height * 1.5, scroll_test_width) == 4
	assert text_area_pointer_offset(layout, 0, 30, 20 + height * 2.5, scroll_test_width) == 13
	assert text_area_pointer_offset(layout, height, 10, 20, scroll_test_width) == 4
	assert text_area_pointer_offset(layout, 0, 999, 999, scroll_test_width) == 15
}

fn test_readonly_area_mouse_drag_keeps_selection_and_does_not_scroll() {
	reset_scroll_test_state()
	set_test_text_value('lyrics', 'first\nsecond')
	replace_text_editor('lyrics', text_editor('first\nsecond'))
	set_test_text_readonly('lyrics', true)
	set_test_text_area_layout('lyrics', TextAreaLayout{ text: 'first\nsecond', lines: ['first', 'second'], width: 100, style: TextStyle{ size: 10 }, content: rect(4, 8, 100, 100) })
	set_test_hit_targets([HitTarget{ id: 'lyrics', text_area: true, w: 120, h: 120 }])
	handle_touch_down(4, 8)
	begin_text_area_selection(4, 8)
	assert embedded_focused_field() == 'lyrics'
	handle_touch_move(110, 8 + font_line_height(10))
	assert editor_selected_text(get_test_text_editor('lyrics') or { panic('missing editor') }) == 'first\nsecond'
	assert scroll_offset('lyrics') == 0
	assert text('lyrics') == 'first\nsecond'
	cancel_touch()
	assert get_touch_state().text_selection_id == ''
	// Shift-click extends the existing anchor, and touch scrolling alone
	// does not opt into the mouse selection gesture.
	set_test_key_modifiers(KeyModifiers{ shift: true })
	handle_touch_down(4, 8 + font_line_height(10))
	begin_text_area_selection(4, 8 + font_line_height(10))
	selected_editor := get_test_text_editor('lyrics') or { panic('missing editor') }
	assert selected_editor.selection == TextSelection{ anchor: 0, caret: 6 }
	cancel_touch()
	set_test_key_modifiers(KeyModifiers{})
	handle_touch_down(4, 8)
	assert get_touch_state().text_selection_id == ''
	// A thumb drag keeps its own gesture instead of selecting text.
	handle_touch_down(4, 8)
	set_test_scrollbar_drag(true)
	begin_text_area_selection(4, 8)
	assert get_touch_state().text_selection_id == ''
}
}
