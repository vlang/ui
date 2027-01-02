module ui

$if !ui_custom_rendering ? {
	import macos
	import os
	import time

	@[heap]
	struct WindowProbe {
	mut:
		events []string
		builds int
		width  f64
		text   string
	}

	@[heap]
	struct OpenedWindow {
	mut:
		window Window
	}

	fn probe_window(mut probe WindowProbe, label string) WindowConfig {
		return WindowConfig{
			title:  label
			width:  320
			height: 200
			build:  fn [mut probe, label] () Element {
				probe.builds++
				probe.width = bounds().width
				return screen(0xffffff, [
					button('go', label, rect(0, 0, 80, 30), BoxStyle{}, TextStyle{}),
					text_field('name', '', label, rect(0, 40, 120, 30), BoxStyle{}, TextStyle{},
						0),
				])
			}
			event:  fn [mut probe] (action string) {
				probe.events << action
				probe.text = text('name')
			}
			closed: fn [mut probe] () {
				probe.events << 'closed'
			}
		}
	}

	// The tests have no application loop, so stand in for the part of it that opens
	// the main window.
	fn open_test_host(mut probe WindowProbe) {
		mut st := main_state()
		config := probe_window(mut probe, 'main')
		st.build_screen = config.build
		st.event_handler = config.event
		ensure_runtime_classes()
		if native_is_nil(st.window) {
			native_current_app()
			st.app_delegate = native_new_object('UI2AppDelegate')
			st.window = native_new_window(native_rect(0, 0, 500, 400), 'main')
			macos.msg_void1(st.window, 'setDelegate:', st.app_delegate)
			st.root_view = native_new_flipped_view(native_rect(0, 0, 500, 400), BoxStyle{})
			native_set_content_view(st.window, st.root_view)
			st.button_handler = native_new_object('UI2ButtonHandler')
		}
		refresh()
	}

	fn tap(id u64) {
		st := if id == 0 { main_state() } else { window_state(id) or { panic('window closed') } }
		sender := st.views['go'] or { panic('button missing') }
		ui2_button_tap(voidptr(st.button_handler), unsafe { nil }, voidptr(sender))
	}

	fn test_windows_keep_their_trees_and_events_apart() {
		pool := macos.autorelease_pool_new()
		defer { macos.release(pool) }
		mut main_probe := &WindowProbe{}
		mut a := &WindowProbe{}
		mut b := &WindowProbe{}
		open_test_host(mut main_probe)
		first := open_window(probe_window(mut a, 'first')) or { panic('no window') }
		second := open_window(probe_window(mut b, 'second')) or { panic('no window') }
		assert a.width == 320 && main_probe.width == 500
		assert state().window_id == 0

		tap(first.id)
		tap(second.id)
		tap(0)
		assert a.events == ['go'] && a.text == 'first'
		assert b.events == ['go'] && b.text == 'second'
		assert main_probe.events == ['go'] && main_probe.text == 'main'

		// A refresh of one window leaves the others alone.
		builds := [main_probe.builds, a.builds, b.builds]
		first.refresh()
		refresh_pending_windows()
		assert [main_probe.builds, a.builds, b.builds] == [builds[0], builds[1] + 1, builds[2]]

		first.close()
		assert !first.is_open() && second.is_open()
		assert a.events == ['go', 'closed']
		release_closed_windows()
		first.close()
		first.refresh()
		refresh_pending_windows()
		tap(second.id)
		assert b.events == ['go', 'go']

		// Closing the main window takes the rest with it.
		ui2_main_window_will_close(unsafe { nil }, unsafe { nil }, unsafe { nil })
		assert !second.is_open()
		release_closed_windows()
		assert window_registry().windows.len == 0
	}

	fn test_close_window_closes_only_the_window_whose_handler_runs() {
		mut main_probe := &WindowProbe{}
		mut probe := &WindowProbe{}
		open_test_host(mut main_probe)
		window := open_window(WindowConfig{
			...probe_window(mut probe, 'dialog')
			event: fn (_ string) {
				close_window()
			}
		}) or { panic('no window') }
		tap(window.id)
		assert !window.is_open()
		assert probe.events == ['closed']
		release_closed_windows()
	}

	fn test_the_closed_handler_finds_its_window_closed_but_still_readable() {
		mut main_probe := &WindowProbe{}
		mut probe := &WindowProbe{}
		open_test_host(mut main_probe)
		mut opened := &OpenedWindow{}
		opened.window = open_window(WindowConfig{
			...probe_window(mut probe, 'dialog')
			closed: fn [mut probe, opened] () {
				probe.events << if opened.window.is_open() { 'open' } else { 'closed' }
				probe.text = text('name')
				probe.width = bounds().width
				opened.window.close()
				// Were this to act on the main window, it would end the test.
				close_window()
			}
		}) or { panic('no window') }
		probe.width = 0
		opened.window.close()
		assert probe.events == ['closed']
		assert probe.text == 'dialog' && probe.width == 320
		release_closed_windows()
	}

	// What a dialog's loop does while the handler that opened it waits.
	fn run_queued_callbacks() {
		previous := enter_state(unsafe { nil })
		defer { leave_state(previous) }
		release_closed_windows()
	}

	fn test_a_closed_window_outlives_its_suspended_handler() {
		mut main_probe := &WindowProbe{}
		mut probe := &WindowProbe{}
		open_test_host(mut main_probe)
		window := open_window(WindowConfig{
			...probe_window(mut probe, 'dialog')
			event: fn [mut probe] (_ string) {
				close_window()
				run_queued_callbacks()
				probe.text = text('name')
				probe.width = bounds().width
			}
		}) or { panic('no window') }
		mut st := window_state(window.id) or { panic('no state') }
		probe.width = 0
		tap(window.id)
		assert probe.text == 'dialog' && probe.width == 320
		assert st.active == 0 && window_registry().windows.len == 1

		release_closed_windows()
		assert window_registry().windows.len == 0
		assert native_is_nil(st.window) && native_is_nil(st.root_view) && st.views.len == 0
	}

	fn test_a_view_outside_any_window_keeps_the_count_balanced() {
		mut main_probe := &WindowProbe{}
		mut probe := &WindowProbe{}
		open_test_host(mut main_probe)
		window := open_window(probe_window(mut probe, 'second')) or { panic('no window') }
		st := window_state(window.id) or { panic('no state') }
		loose := native_new_flipped_view(native_rect(0, 0, 10, 10), BoxStyle{})
		defer { macos.release(loose) }
		outer := enter_state(st)
		inner := enter_view(loose)
		assert state().window_id == window.id && st.active == 2
		leave_state(inner)
		leave_state(outer)
		assert state().window_id == 0 && st.active == 0
		window.close()
		release_closed_windows()
	}

	@[heap]
	struct ModalProbe {
	mut:
		outer  Window
		inner  Window
		events []string
	}

	const modal_probe_singleton = &ModalProbe{}

	fn modal_probe() &ModalProbe {
		return unsafe { modal_probe_singleton }
	}

	fn log_modal_event(event string) {
		mut probe := modal_probe()
		probe.events << event
	}

	fn open_inner_modal() {
		run_modal_window(WindowConfig{
			title:  'inner'
			build:  fn () Element {
				return screen(0xffffff, [])
			}
			ready:  fn () {
				mut probe := modal_probe()
				probe.inner = Window{
					id: state().window_id
				}
				cb := close_outer_modal
				native_dispatch_main(cb)
			}
			closed: fn () {
				log_modal_event('inner closed')
			}
		})
		log_modal_event('inner returned')
	}

	fn close_outer_modal() {
		modal_probe().outer.close()
		cb := close_inner_modal
		native_dispatch_main(cb)
	}

	fn close_inner_modal() {
		modal_probe().inner.close()
	}

	fn test_a_modal_window_closed_under_another_ends_after_it() {
		// A loop that never ends must not hang the test run.
		spawn fn () {
			time.sleep(30 * time.second)
			eprintln('a modal loop did not end')
			exit(1)
		}()
		mut main_probe := &WindowProbe{}
		open_test_host(mut main_probe)
		shown := run_modal_window(WindowConfig{
			title:  'outer'
			build:  fn () Element {
				return screen(0xffffff, [])
			}
			ready:  fn () {
				mut probe := modal_probe()
				probe.outer = Window{
					id: state().window_id
				}
				cb := open_inner_modal
				native_dispatch_main(cb)
			}
			closed: fn () {
				log_modal_event('outer closed')
			}
		})
		assert shown
		assert modal_probe().events == ['outer closed', 'inner closed', 'inner returned']
		assert native_is_nil(NativeView(macos.msg_id(native_current_app(), 'modalWindow')))
		release_closed_windows()
		assert window_registry().windows.len == 0
	}

	fn test_a_secondary_window_takes_drops() {
		mut main_probe := &WindowProbe{}
		mut probe := &WindowProbe{}
		open_test_host(mut main_probe)
		window := open_window(WindowConfig{
			...probe_window(mut probe, 'second')
			ready: fn () {
				on_drop(fn (_ DropEvent) {})
			}
		}) or { panic('no window') }
		root := (window_state(window.id) or { panic('no state') }).root_view
		types := macos.msg_id(root, 'registeredDraggedTypes')
		assert macos.msg_u64(types, 'count') == 2
		assert ui2_dragging_entered(voidptr(root), unsafe { nil }, unsafe { nil }) == 1
		assert voidptr(main_state().drop_handler) == unsafe { nil }
		window.close()
		release_closed_windows()
	}

	fn test_main_window_names_the_main_window_from_any_handler() {
		mut main_probe := &WindowProbe{}
		mut probe := &WindowProbe{}
		open_test_host(mut main_probe)
		window := open_window(probe_window(mut probe, 'second')) or { panic('no window') }
		st := window_state(window.id) or { panic('no state') }
		previous := enter_state(st)
		assert main_window().is_open() && main_window() != window
		assert (native_handle_state(main_window()) or { panic('no main window') }).window_id == 0
		assert state().window_id == window.id
		leave_state(previous)
		if _ := native_handle_state(Window{}) {
			assert false, 'the zero window names one'
		}
		window.close()
		release_closed_windows()
	}

	fn test_window_chrome_acts_on_the_main_window_and_a_drag_on_the_pressed_one() {
		mut main_probe := &WindowProbe{}
		mut probe := &WindowProbe{}
		open_test_host(mut main_probe)
		window := open_window(probe_window(mut probe, 'second')) or { panic('no window') }
		st := window_state(window.id) or { panic('no state') }
		host := main_state().window
		previous := enter_state(st)
		assert NativeView(chrome_main_window()) == host
		assert NativeView(chrome_pressed_window()) == st.window
		assert set_window_chrome(.hidden_titlebar)
		leave_state(previous)
		assert NativeView(chrome_pressed_window()) == host
		assert macos.msg_bool(host, 'titlebarAppearsTransparent')
		assert !macos.msg_bool(st.window, 'titlebarAppearsTransparent')
		assert set_window_chrome(.native)
		window.close()
		release_closed_windows()
	}

	fn panel_tree() Element {
		return view('panel_root', rect(0, 0, 200, 80), BoxStyle{}, [
			button('panel_go', 'Go', rect(0, 0, 80, 30), BoxStyle{}, TextStyle{}),
			text_field('panel_name', '', 'draft', rect(0, 40, 120, 30), BoxStyle{}, TextStyle{}, 0),
		])
	}

	fn embedded_keys(st &RuntimeState) []string {
		return st.nodes.keys().filter(it.starts_with('ui-panel/')
			|| it.starts_with('ui-embedded-settings'))
	}

	fn test_a_panel_shown_by_a_secondary_window_belongs_to_the_main_one() {
		mut main_probe := &WindowProbe{}
		mut probe := &WindowProbe{}
		open_test_host(mut main_probe)
		host := main_state()
		window := open_window(probe_window(mut probe, 'second')) or { panic('no window') }
		st := window_state(window.id) or { panic('no state') }
		previous := enter_state(st)
		show_embedded_panel('tools', 'Tools', 200, 80, panel_tree())
		keys := embedded_keys(host)
		field := embedded_browser_control('panel_name')
		assert keys.len > 0 && embedded_keys(st) == []
		assert !native_is_nil(field) && embedded_control_attached('panel_name')
		// The next update finds the same controls, whoever makes it.
		leave_state(previous)
		show_embedded_panel('tools', 'Tools', 200, 80, panel_tree())
		assert embedded_keys(host) == keys && embedded_browser_control('panel_name') == field
		// A tap ends up where the panel's controls are.
		pressed := embedded_browser_control('panel_go')
		ui2_button_tap(voidptr(host.button_handler), unsafe { nil }, pressed)
		assert main_probe.events == ['panel_go'] && probe.events == []

		window.close()
		release_closed_windows()
		assert embedded_keys(host) == keys
		assert embedded_browser_control('panel_name') == field && text('panel_name') == 'draft'

		// A close button pressed while another window's handler runs still tells the main one.
		other := open_window(probe_window(mut probe, 'other')) or { panic('no window') }
		outer := enter_state(window_state(other.id) or { panic('no state') })
		panel := embedded_panels().panels['tools'] or { panic('no panel') }
		assert ui2_embedded_panel_close(unsafe { nil }, unsafe { nil }, voidptr(panel.window))
		assert main_probe.events.last() == 'panel-close:tools'
		remove_embedded_panel('tools')
		leave_state(outer)
		assert embedded_keys(host) == [] && embedded_panels().panels.len == 0
		assert native_is_nil(embedded_browser_control('panel_name'))
		assert u64(pressed) !in host.control_ids && u64(field) !in host.control_change_ids
		other.close()
		release_closed_windows()
	}

	fn test_settings_shown_by_a_secondary_window_belong_to_the_main_one() {
		mut main_probe := &WindowProbe{}
		mut probe := &WindowProbe{}
		open_test_host(mut main_probe)
		host := main_state()
		root := native_new_flipped_view(native_rect(0, 0, 200, 80), BoxStyle{})
		defer { macos.release(root) }
		window := open_window(probe_window(mut probe, 'second')) or { panic('no window') }
		st := window_state(window.id) or { panic('no state') }
		previous := enter_state(st)
		update_embedded_settings(root, panel_tree())
		assert embedded_keys(host).len > 0 && embedded_keys(st) == []
		remove_embedded_settings()
		leave_state(previous)
		assert embedded_keys(host) == []
		window.close()
		release_closed_windows()
	}

	// Stands for the NSEvent of a middle click at the window's origin.
	fn middle_click_event() voidptr {
		if macos.get_class('UI2TestMiddleClick') == unsafe { nil } {
			cls := macos.allocate_class_pair(macos.get_class('NSObject'), 'UI2TestMiddleClick')
			macos.add_method(cls, 'buttonNumber', voidptr(middle_button_number), 'q@:')
			macos.add_method(cls, 'locationInWindow', voidptr(middle_click_location), '{CGPoint=dd}@:')
			macos.register_class_pair(cls)
		}
		return voidptr(native_new_object('UI2TestMiddleClick'))
	}

	fn middle_button_number(_self voidptr, _cmd voidptr) i64 {
		return 2
	}

	fn middle_click_location(_self voidptr, _cmd voidptr) C.ui2_darwin_point {
		return C.ui2_darwin_point{
			x: 0
			y: 0
		}
	}

	fn test_middle_clicks_reach_a_secondary_window() {
		mut main_probe := &WindowProbe{}
		mut probe := &WindowProbe{}
		open_test_host(mut main_probe)
		config := probe_window(mut probe, 'second')
		window := open_window(WindowConfig{
			...config
			build: fn () Element {
				return screen(0xffffff, [
					Element{
						...view('canvas', rect(0, 0, 320, 200), BoxStyle{}, [])
						clickable: true
					},
				])
			}
		}) or { panic('no window') }
		st := window_state(window.id) or { panic('no state') }
		view := st.views['canvas'] or { panic('no canvas') }
		ui2_embedded_pointer_other(voidptr(view), unsafe { nil }, middle_click_event())
		assert probe.events.len == 1 && probe.events[0].starts_with('pointer:middle:canvas:')
		assert main_probe.events == []
		window.close()
		release_closed_windows()
	}

	fn test_timers_found_due_by_a_secondary_window_act_on_the_main_one() {
		mut main_probe := &WindowProbe{}
		mut probe := &WindowProbe{}
		open_test_host(mut main_probe)
		window := open_window(probe_window(mut probe, 'second')) or { panic('no window') }
		mut seen := &WindowProbe{}
		after(0, fn [mut seen] () {
			seen.width = bounds().width
		})
		refresh_window(window.id)
		assert seen.width == 0
		run_frame_callbacks()
		assert seen.width == 500
		window.close()
		release_closed_windows()
	}

	// The first callback stands for one that waits in a modal window: it runs what that
	// window's loop would.
	fn test_frame_callbacks_leave_the_window_free_to_draw() {
		mut probe := &WindowProbe{}
		open_test_host(mut probe)
		after(0, fn [mut probe] () {
			builds := probe.builds
			refresh()
			assert probe.builds == builds + 1
			probe.events << 'first'
			drain_frame_callbacks()
			probe.events << 'first returned'
		})
		after(0, fn [mut probe] () {
			probe.events << 'second'
		})
		refresh()
		assert probe.events == []
		run_frame_callbacks()
		assert probe.events == ['first', 'second', 'first returned']
		assert window_registry().frame_callbacks.len == 0
	}

	// The timer sets itself again each time, which must not put the capture off.
	fn test_a_screenshot_waits_for_the_callbacks_of_one_frame() {
		mut probe := &WindowProbe{}
		open_test_host(mut probe)
		mut st := main_state()
		captured := st.screenshot_captured
		path := os.getenv('UI_SCREENSHOT_PATH')
		os.setenv('UI_SCREENSHOT_PATH', os.join_path(os.temp_dir(), 'ui_frame_callbacks.png'),
			true)
		defer {
			os.setenv('UI_SCREENSHOT_PATH', path, true)
			st.screenshot_pending = false
			st.screenshot_captured = captured
		}
		st.screenshot_pending = false
		st.screenshot_captured = false
		mut next := &RepeatingTimer{}
		next.start()
		refresh()
		assert !st.screenshot_pending
		run_frame_callbacks()
		assert st.screenshot_pending
		drain_frame_callbacks()
		assert next.starts == 2, 'the timer ran again without a frame'
		cancel_timer(next.id)

		// A frame without callbacks asks for it itself.
		st.screenshot_pending = false
		refresh()
		assert st.screenshot_pending
	}

	@[heap]
	struct RepeatingTimer {
	mut:
		id     TimerId
		starts int
	}

	fn (mut timer RepeatingTimer) start() {
		timer.starts++
		timer.id = after(0, fn [mut timer] () {
			timer.start()
		})
	}

	fn test_animation_events_reach_the_window_they_belong_to() {
		mut main_probe := &WindowProbe{}
		mut probe := &WindowProbe{}
		open_test_host(mut main_probe)
		window := open_window(probe_window(mut probe, 'second')) or { panic('no window') }
		st := window_state(window.id) or { panic('no state') }
		mut seen := &WindowProbe{}
		previous := enter_state(st)
		animation(
			duration: 0
			x:        5
			on_event: fn [mut seen] (event AnimationEvent) {
				if event.kind == .complete {
					seen.width = bounds().width
				}
			}
		).start('go')
		leave_state(previous)
		refresh_window(window.id)
		assert seen.width == 0
		run_frame_callbacks()
		assert seen.width == 320
		window.close()
		release_closed_windows()
	}

	fn test_windows_stay_on_screen() {
		assert clamp_window_origin(50, 0, 1000, 400) == 50
		assert clamp_window_origin(900, 0, 1000, 400) == 600
		assert clamp_window_origin(-20, 0, 1000, 400) == 0
	}
}
