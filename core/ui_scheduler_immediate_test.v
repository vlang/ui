// vtest vflags: -d ui_custom_rendering
@[has_globals]
module ui

$if (android || linux || freebsd || openbsd || netbsd || dragonfly || solaris || ((macos || windows) && ui_custom_rendering ?)) && !ui_headless ? {
	import gg

	// These tests check animation timelines, so they run with full motion
	// whatever the reduce-motion setting of the machine is.
	fn testsuite_begin() {
		set_reduced_motion_policy(.allow)
	}

	__global g_scheduler_immediate_events = []string{}

	fn scheduler_immediate_event(id string) {
		g_scheduler_immediate_events << id
	}

	fn scheduler_immediate_animation_event(event AnimationEvent) {
		if event.kind == .complete {
			g_scheduler_immediate_events << 'completed'
		}
	}

	fn scheduler_immediate_finish(mut app GgApp, now i64) FrameWork {
		work := app.scheduler.begin_frame(now) or { panic('expected custom renderer work') }
		app.scheduler.finish_frame(work)
		return work
	}

	fn test_custom_scheduler_horizontal_scroll_paints_and_handlers_request_build() {
		previous_app := g_gg_app
		previous_offsets := g_scroll_offsets_x.clone()
		previous_viewports := g_scroll_viewports.clone()
		previous_widths := g_scroll_content_w.clone()
		previous_pending := g_pending_scroll_x.clone()
		previous_handler := g_scroll_handler
		previous_events := g_scheduler_immediate_events.clone()
		defer {
			g_gg_app = previous_app
			g_scroll_offsets_x = previous_offsets.clone()
			g_scroll_viewports = previous_viewports.clone()
			g_scroll_content_w = previous_widths.clone()
			g_pending_scroll_x = previous_pending.clone()
			g_scroll_handler = previous_handler
			g_scheduler_immediate_events = previous_events.clone()
		}
		mut app := &GgApp{ scheduler: new_frame_coordinator() }
		g_gg_app = app
		g_scroll_offsets_x = map[string]f64{}
		g_scroll_viewports = {
			'pane': rect(0, 0, 100, 80)
		}
		g_scroll_content_w = {
			'pane': 400.0
		}
		g_pending_scroll_x = map[string]f64{}
		g_scroll_handler = unsafe { nil }
		g_scheduler_immediate_events = []string{}
		scheduler_immediate_finish(mut app, 0)
		scroll_to_horizontal_offset('pane', 120)
		assert scroll_horizontal_offset('pane') == 120
		paint := scheduler_immediate_finish(mut app, 1)
		assert paint.draw && !paint.build
		assert paint.reasons == [.paint]
		scroll_to_horizontal_offset('pane', 120)
		if _ := app.scheduler.begin_frame(2) {
			assert false, 'an unchanged scroll position must remain idle'
		}
		g_scroll_handler = scheduler_immediate_event
		scroll_to_horizontal_offset('pane', 240)
		assert g_scheduler_immediate_events == ['pane']
		build := scheduler_immediate_finish(mut app, 3)
		assert build.draw && build.build
		assert RenderReason.build in build.reasons
		g_scroll_handler = unsafe { nil }
		scroll_to_horizontal_offset('future', 75)
		assert g_pending_scroll_x['future'] == 75
		pending := scheduler_immediate_finish(mut app, 4)
		assert pending.draw && !pending.build
		assert pending.reasons == [.paint]
	}

	fn test_custom_scheduler_lifecycle_restores_surface_after_all_suspensions_end() {
		previous_app := g_gg_app
		previous_touch := g_touch
		previous_tooltip := g_tooltip
		previous_handler := g_event_handler
		previous_events := g_scheduler_immediate_events.clone()
		defer {
			g_gg_app = previous_app
			g_touch = previous_touch
			g_tooltip = previous_tooltip
			g_event_handler = previous_handler
			g_scheduler_immediate_events = previous_events.clone()
		}
		mut app := &GgApp{ scheduler: new_frame_coordinator() }
		g_gg_app = app
		g_event_handler = scheduler_immediate_event
		g_scheduler_immediate_events = []string{}
		scheduler_immediate_finish(mut app, 0)
		g_tooltip = TooltipState{ pointer_in: true, visible: true, key: 'hover' }
		g_touch = TouchState{
			down:           true
			current_x:      20
			current_y:      30
			pointer_target: HitTarget{ action_id: 'drag', draggable: true }
		}
		app.scheduler.set_deadline(500)
		on_event(&gg.Event{ typ: .iconified }, app)
		assert app.scheduler.stats().suspended
		assert app.scheduler.stats().next_deadline == -1
		assert !g_tooltip.pointer_in && !g_tooltip.visible
		assert !g_touch.down
		assert g_scheduler_immediate_events == [pointer_event_id('up', 'drag', 20, 30)]
		on_event(&gg.Event{ typ: .suspended }, app)
		on_event(&gg.Event{ typ: .restored }, app)
		assert app.scheduler.stats().suspended
		if _ := app.scheduler.begin_frame(1_000) {
			assert false, 'restoring an iconified window must not resume a suspended app'
		}
		on_event(&gg.Event{ typ: .resumed }, app)
		assert !app.scheduler.stats().suspended
		restored := scheduler_immediate_finish(mut app, 1_001)
		assert restored.build && restored.draw
		assert RenderReason.surface in restored.reasons
		if _ := app.scheduler.begin_frame(1_002) {
			assert false, 'the restored surface must return to idle'
		}
		on_event(&gg.Event{ typ: .resized }, app)
		resized := scheduler_immediate_finish(mut app, 1_003)
		assert resized.build && resized.draw
		assert RenderReason.surface in resized.reasons
	}

	fn test_custom_scheduler_stationary_tooltip_deadline_and_unmount_cancellation() {
		previous_app := g_gg_app
		previous_tooltip := g_tooltip
		previous_targets := g_tooltip_targets.clone()
		previous_touch := g_touch
		previous_dropdown := g_open_dropdown
		previous_menu := g_menu_open_path.clone()
		defer {
			g_gg_app = previous_app
			g_tooltip = previous_tooltip
			g_tooltip_targets = previous_targets.clone()
			g_touch = previous_touch
			g_open_dropdown = previous_dropdown
			g_menu_open_path = previous_menu.clone()
		}
		mut app := &GgApp{ scheduler: new_frame_coordinator() }
		g_gg_app = app
		g_tooltip = TooltipState{}
		g_touch = TouchState{}
		g_open_dropdown = ''
		g_menu_open_path = []int{}
		g_tooltip_targets = [TooltipTarget{
			key:   'help'
			text:  'Stationary pointer help'
			frame: rect(0, 0, 100, 40)
		}]
		scheduler_immediate_finish(mut app, 1_000)
		g_tooltip.pointer_moved(20, 20, 1_000)
		update_tooltip(1_000)
		assert custom_visual_deadline() == 1_500
		app.scheduler.set_deadline(custom_visual_deadline())
		if _ := app.scheduler.begin_frame(1_499) {
			assert false, 'a resting tooltip must wait until its deadline'
		}
		timer := app.scheduler.begin_frame(1_500) or { panic('tooltip deadline did not wake') }
		assert timer.reasons == [.timer]
		assert !timer.build && timer.draw
		update_tooltip(1_500)
		assert g_tooltip.visible
		assert g_tooltip.text == 'Stationary pointer help'
		app.scheduler.set_deadline(custom_visual_deadline())
		app.scheduler.finish_frame(timer)
		assert app.scheduler.stats().next_deadline == -1
		if _ := app.scheduler.begin_frame(1_501) {
			assert false, 'a visible tooltip must not keep requesting frames'
		}

		g_tooltip.pointer_left()
		g_tooltip.pointer_moved(20, 20, 2_000)
		update_tooltip(2_000)
		app.scheduler.set_deadline(custom_visual_deadline())
		assert app.scheduler.stats().next_deadline == 2_500
		g_tooltip_targets = []TooltipTarget{}
		update_tooltip(2_100)
		app.scheduler.set_deadline(custom_visual_deadline())
		assert app.scheduler.stats().next_deadline == -1
		if _ := app.scheduler.begin_frame(2_500) {
			assert false, 'an unmounted tooltip target must cancel its deadline'
		}
	}

	fn test_custom_scheduler_long_press_fires_once_and_cancels_after_movement() {
		previous_app := g_gg_app
		previous_touch := g_touch
		previous_tooltip := g_tooltip
		previous_targets := g_hit_targets.clone()
		previous_handler := g_event_handler
		previous_events := g_scheduler_immediate_events.clone()
		defer {
			g_gg_app = previous_app
			g_touch = previous_touch
			g_tooltip = previous_tooltip
			g_hit_targets = previous_targets.clone()
			g_event_handler = previous_handler
			g_scheduler_immediate_events = previous_events.clone()
		}
		mut app := &GgApp{ scheduler: new_frame_coordinator() }
		g_gg_app = app
		g_tooltip = TooltipState{}
		g_event_handler = scheduler_immediate_event
		g_scheduler_immediate_events = []string{}
		g_hit_targets = [HitTarget{
			action_id:  'hold'
			long_press: true
			x:          0
			y:          0
			w:          100
			h:          40
		}]
		g_touch = TouchState{ down: true, start_x: 20, start_y: 20, start_time: 1_000 }
		scheduler_immediate_finish(mut app, 1_000)
		assert custom_visual_deadline() == 1_450
		app.scheduler.set_deadline(custom_visual_deadline())
		if _ := app.scheduler.begin_frame(1_449) {
			assert false, 'long press must wait until its deadline'
		}
		g_touch.start_time = renderer_now_ms() - 450
		app.scheduler.set_deadline(custom_visual_deadline())
		timer := app.scheduler.begin_frame(renderer_now_ms()) or { panic('long press deadline did not wake') }
		assert timer.reasons == [.timer]
		check_long_press()
		check_long_press()
		assert g_scheduler_immediate_events == ['long:hold']
		assert custom_visual_deadline() == -1
		app.scheduler.set_deadline(custom_visual_deadline())
		app.scheduler.finish_frame(timer)
		// The application handler runs during the visual frame; its requested
		// model build must survive completion of that frame.
		assert app.scheduler.stats().pending_reasons == [.build]
		scheduler_immediate_finish(mut app, renderer_now_ms())
		if _ := app.scheduler.begin_frame(renderer_now_ms()) {
			assert false, 'a completed long press must return to idle'
		}
		g_touch = TouchState{ down: true, start_x: 20, start_y: 20, start_time: 3_000 }
		app.scheduler.set_deadline(custom_visual_deadline())
		g_touch.moved = true
		app.scheduler.set_deadline(custom_visual_deadline())
		assert app.scheduler.stats().next_deadline == -1
		if _ := app.scheduler.begin_frame(4_000) {
			assert false, 'moving a held pointer must cancel long press work'
		}
		on_event(&gg.Event{ typ: .touches_cancelled }, app)
		assert !g_touch.down
		assert custom_visual_deadline() == -1
		assert g_scheduler_immediate_events == ['long:hold']
	}

	fn test_custom_scheduler_setters_only_paint_and_preserve_editor_state() {
		previous_app := g_gg_app
		previous_values := g_text_values.clone()
		previous_editors := g_text_editors.clone()
		previous_active_fields := g_active_fields.clone()
		previous_focused := g_focused_field
		previous_offsets := g_scroll_offsets.clone()
		previous_sliders := g_slider_values.clone()
		previous_specs := g_slider_specs.clone()
		previous_active_sliders := g_active_sliders.clone()
		defer {
			free_owned_string(g_text_values['editor'])
			free_owned_string(g_text_editors['editor'].text)
			g_gg_app = previous_app
			g_text_values = previous_values.clone()
			g_text_editors = previous_editors.clone()
			g_active_fields = previous_active_fields.clone()
			g_focused_field = previous_focused
			g_scroll_offsets = previous_offsets.clone()
			g_slider_values = previous_sliders.clone()
			g_slider_specs = previous_specs.clone()
			g_active_sliders = previous_active_sliders.clone()
		}
		mut app := &GgApp{ scheduler: new_frame_coordinator() }
		g_gg_app = app
		g_text_values = map[string]string{}
		g_text_editors = map[string]TextEditor{}
		g_active_fields = {
			'editor': true
		}
		g_focused_field = 'editor'
		g_scroll_offsets = {
			'editor': 42.0
		}
		g_slider_values = {
			'volume': 0.0
		}
		g_slider_specs = {
			'volume': SliderSpec{ min: 0, max: 100 }
		}
		g_active_sliders = {
			'volume': true
		}
		replace_text_value('editor', 'local draft')
		replace_text_editor('editor', TextEditor{
			text:      'local draft'.clone()
			selection: TextSelection{ anchor: 1, caret: 5 }
		})
		scheduler_immediate_finish(mut app, 0)
		set_slider_value('volume', 75)
		assert text('editor') == 'local draft'
		assert g_text_editors['editor'].selection == TextSelection{ anchor: 1, caret: 5 }
		assert g_focused_field == 'editor'
		assert scroll_offset('editor') == 42
		paint := scheduler_immediate_finish(mut app, 1)
		assert paint.reasons == [.paint]
		assert !paint.build && paint.draw
		assert slider_value('volume') == 75
		set_text('editor', 'replacement')
		assert text('editor') == 'replacement'
		assert g_text_editors['editor'].selection == TextSelection{ anchor: 1, caret: 5 }
		assert g_focused_field == 'editor'
		assert scroll_offset('editor') == 42
		replacement := scheduler_immediate_finish(mut app, 2)
		assert !replacement.build && replacement.reasons == [.paint]
		set_text('missing', 'ignored')
		set_slider_value('missing', 25)
		if _ := app.scheduler.begin_frame(3) {
			assert false, 'setters on unmounted controls must not request work'
		}
	}

	fn test_custom_scheduler_completion_callback_requests_final_model_build() {
		previous_app := g_gg_app
		previous_events := g_scheduler_immediate_events.clone()
		runtime := g_animation_runtime
		runtime.mutex.lock()
		previous_callback := runtime.refresh_callback
		previous_drive_frames := runtime.drive_frames
		runtime.mutex.unlock()
		defer {
			reset_widget_animations()
			configure_animation_driver(previous_callback, previous_drive_frames)
			g_gg_app = previous_app
			g_scheduler_immediate_events = previous_events.clone()
		}
		reset_widget_animations()
		mut app := &GgApp{ scheduler: new_frame_coordinator() }
		g_gg_app = app
		g_scheduler_immediate_events = []string{}
		configure_animation_driver(request_refresh, false)
		root := screen(0xffffff, [view('animated', rect(0, 0, 40, 40), BoxStyle{}, [])])
		start_widget_animation_at('animated', animation(AnimationConfig{
			duration: 1
			x:        100
			on_event: scheduler_immediate_animation_event
		}), 1_000, false)
		initial := app.scheduler.begin_frame(1_000) or { panic('missing initial frame') }
		apply_custom_widget_animations_at(root, 1_000)
		app.scheduler.set_animation_active(custom_animations_need_frame(root))
		app.scheduler.finish_frame(initial)
		terminal := app.scheduler.begin_frame(2_000) or { panic('missing terminal frame') }
		assert terminal.build
		assert g_scheduler_immediate_events.len == 0
		apply_custom_widget_animations_at(root, 2_000)
		assert g_scheduler_immediate_events == ['completed']
		app.scheduler.set_animation_active(custom_animations_need_frame(root))
		assert !app.scheduler.stats().animation_active
		app.scheduler.finish_frame(terminal)
		// The model changed after the terminal frame's build. Its callback must
		// request another build even though the animation no longer needs frames.
		follow_up := app.scheduler.begin_frame(2_001) or { panic('completion lost its model update') }
		assert follow_up.build
		assert follow_up.reasons == [.build]
		apply_custom_widget_animations_at(root, 2_001)
		app.scheduler.finish_frame(follow_up)
		assert g_scheduler_immediate_events == ['completed']
		if _ := app.scheduler.begin_frame(2_002) {
			assert false, 'completion callback follow-up must return to idle'
		}
	}

	fn test_custom_scheduler_hidden_repeating_callbacks_cannot_keep_drawing() {
		previous_app := g_gg_app
		previous_events := g_scheduler_immediate_events.clone()
		runtime := g_animation_runtime
		runtime.mutex.lock()
		previous_callback := runtime.refresh_callback
		previous_drive_frames := runtime.drive_frames
		runtime.mutex.unlock()
		defer {
			reset_widget_animations()
			configure_animation_driver(previous_callback, previous_drive_frames)
			g_gg_app = previous_app
			g_scheduler_immediate_events = previous_events.clone()
		}
		reset_widget_animations()
		mut app := &GgApp{ scheduler: new_frame_coordinator() }
		g_gg_app = app
		g_scheduler_immediate_events = []string{}
		configure_animation_driver(request_refresh, false)
		root := screen(0xffffff, [view('animated', rect(0, 0, 40, 40), BoxStyle{}, [])])
		start_widget_animation_at('animated', animation(AnimationConfig{
			duration: 1
			x:        100
			repeat:   true
			on_event: scheduler_immediate_animation_event
		}), 1_000, false)
		initial := app.scheduler.begin_frame(1_500) or { panic('missing initial frame') }
		apply_custom_widget_animations_at(root, 1_500)
		assert animation_info('animated').progress == 0.5
		app.scheduler.finish_frame(initial)
		hidden := Element{ ...root, hidden: true }
		hiding := app.scheduler.begin_frame(1_750) or { panic('missing callback follow-up') }
		apply_custom_widget_animations_at(hidden, 1_750)
		app.scheduler.set_animation_active(custom_animations_need_frame(hidden))
		app.scheduler.finish_frame(hiding)
		assert animation_info('animated').status == .running
		assert animation_info('animated').progress == 0.5
		if _ := app.scheduler.begin_frame(1_900) {
			assert false, 'hidden progress callbacks must not invalidate forever'
		}
		// Showing the subtree samples the retained timeline again.
		apply_custom_widget_animations_at(root, 2_750)
		assert animation_info('animated').progress == 0.75
		assert custom_animations_need_frame(root)
	}

	fn test_label_layout_cache_hits_invalidations_and_bounds() {
		previous_cache := g_label_layout_cache.clone()
		previous_cursor := g_label_layout_cursor
		g_label_layout_cache.clear()
		g_label_layout_cursor = 0
		defer {
			g_label_layout_cache = previous_cache.clone()
			g_label_layout_cursor = previous_cursor
		}

		fake_fons := voidptr(uint(0x1234))
		store_label_layout(LabelLayoutEntry{
			text:             'Untrusted configuration'
			font_family:      ''
			bold:             true
			italic:           false
			size:             18
			width_q:          800
			limit:            10000
			fit:              true
			single_line_path: false
			fons:             fake_fons
			lines:            ['Untrusted', 'configuration']
			fitted_truncated: false
		})
		hit := cached_label_layout('Untrusted configuration', '', true, false, 18, 800, 10000,
			true, false, fake_fons) or { panic('expected label layout cache hit') }
		assert hit.lines == ['Untrusted', 'configuration']
		assert !hit.fitted_truncated

		// Width, size, text, and FT pointer changes must miss cleanly.
		assert cached_label_layout('Untrusted configuration', '', true, false, 18, 600, 10000,
			true, false, fake_fons) == none
		assert cached_label_layout('Untrusted configuration', '', true, false, 20, 800, 10000,
			true, false, fake_fons) == none
		assert cached_label_layout('Other text', '', true, false, 18, 800, 10000, true, false,
			fake_fons) == none
		assert cached_label_layout('Untrusted configuration', '', true, false, 18, 800, 10000,
			true, false, voidptr(uint(0x5678))) == none

		// Cache remains strictly bounded by label_layout_cache_limit.
		for i in 0 .. label_layout_cache_limit + 25 {
			store_label_layout(LabelLayoutEntry{
				text:  'entry-${i}'
				size:  13
				fons:  fake_fons
				lines: ['entry-${i}']
			})
		}
		assert g_label_layout_cache.len == label_layout_cache_limit
	}

	fn test_ui2_frame_deadline_returns_negative_when_idle() {
		previous_app := g_gg_app
		mut app := &GgApp{
			scheduler: new_frame_coordinator()
		}
		g_gg_app = app
		defer {
			g_gg_app = previous_app
		}
		assert ui2_frame_deadline_cb() < 0.0
	}

	fn test_initial_screen_setup_fires_window_ready_before_first_build() {
		previous_app := g_gg_app
		previous_build := g_build_screen
		previous_ready := g_window_ready_handler
		mut app := &GgApp{
			scheduler: new_frame_coordinator()
		}
		g_gg_app = app
		defer {
			g_gg_app = previous_app
			g_build_screen = previous_build
			g_window_ready_handler = previous_ready
		}

		mut events := []string{}
		mut surface_ready := false
		mut events_ptr := &events
		mut surface_ready_ptr := &surface_ready

		on_window_ready(fn [mut events_ptr, mut surface_ready_ptr] (_ voidptr) {
			unsafe {
				(*events_ptr) << 'window_ready'
				*surface_ready_ptr = true
			}
		})
		g_build_screen = fn [mut events_ptr, surface_ready_ptr] () Element {
			ready_now := unsafe { *surface_ready_ptr }
			unsafe {
				(*events_ptr) << if ready_now { 'build:ready' } else { 'build:empty' }
			}
			return screen(0x112233, if ready_now {
				[opengl('surface-1', rect(0, 0, 800, 600))]
			} else {
				[]Element{}
			})
		}

		run_initial_screen_setup()
		assert events == ['window_ready', 'build:ready']
		assert app.scheduler.stats().builds == 1

		// When no build callback is registered, window_ready still runs.
		events.clear()
		g_build_screen = BuildFn(unsafe { nil })
		run_initial_screen_setup()
		assert events == ['window_ready']
	}

	fn test_prepare_root_gl_surfaces_populates_first_frame_when_renderer_set() {
		previous_renderer := g_gl_surface_renderer
		previous_frames := g_opengl_surface_frames.clone()
		defer {
			set_gl_surface_renderer(previous_renderer)
			g_opengl_surface_frames = previous_frames.clone()
		}

		g_opengl_surface_frames.clear()
		set_gl_surface_renderer(fn (_ string, _ Rect, _ f64, _ f64) {})

		root := screen(0x000000, [
			opengl('pane-1', rect(0, 0, 640, 480)),
			Element{
				...opengl('hidden-pane', rect(0, 0, 100, 100))
				hidden: true
			},
			opengl('', rect(0, 0, 50, 50)),
		])

		app_default := &GgApp{
			scheduler: new_frame_coordinator()
		}
		prepare_root_gl_surfaces(app_default, root)
		assert g_opengl_surface_frames.len == 1
		assert 'pane-1' in g_opengl_surface_frames
		assert 'hidden-pane' !in g_opengl_surface_frames
		assert g_opengl_surface_frames['pane-1'] or { Rect{} } == rect(0, 0, 640, 480)
	}

	fn test_prune_unmounted_state_keeps_active_and_drops_stale_ids() {
		prev_sliders := g_slider_values.clone()
		prev_active_sliders := g_active_sliders.clone()
		prev_scroll_offsets := g_scroll_offsets.clone()
		prev_active_scrolls := g_active_scrolls.clone()
		prev_scroll_order := g_scroll_order.clone()
		defer {
			g_slider_values = prev_sliders.clone()
			g_active_sliders = prev_active_sliders.clone()
			g_scroll_offsets = prev_scroll_offsets.clone()
			g_active_scrolls = prev_active_scrolls.clone()
			g_scroll_order = prev_scroll_order.clone()
		}

		g_slider_values = {
			'keep-slider':  0.4
			'stale-slider': 0.9
		}
		g_active_sliders = {
			'keep-slider': true
		}
		g_scroll_offsets = {
			'keep-scroll':  12.0
			'stale-scroll': 45.0
		}
		g_active_scrolls = {
			'keep-scroll': true
		}
		g_scroll_order = ['keep-scroll', 'stale-scroll']

		prune_unmounted_state()

		assert 'keep-slider' in g_slider_values
		assert 'stale-slider' !in g_slider_values
		assert 'keep-scroll' in g_scroll_offsets
		assert 'stale-scroll' !in g_scroll_offsets
		assert g_scroll_order == ['keep-scroll']

		// Second pass with only active entries preserves g_scroll_order cleanly.
		prune_unmounted_state()
		assert g_scroll_order == ['keep-scroll']
	}
}
