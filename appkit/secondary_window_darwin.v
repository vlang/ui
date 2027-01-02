// vfmt off
module ui

$if !ui_custom_rendering ? {
import macos
import sync

// Every window has a RuntimeState of its own. `state()` answers with the one whose
// callback is running and with the main window's otherwise, so the rest of the
// backend does not have to know that there can be several.
@[heap]
struct WindowRegistry {
	mutex &sync.Mutex = sync.new_mutex()
mut:
	current &RuntimeState = unsafe { nil } // nil is the main window
	windows []&RuntimeState
	last_id u64
	pending map[u64]bool // windows waiting for a refresh, guarded by mutex
	frame_callbacks []FrameCallback // found due by a frame, oldest first
	frame_callbacks_due bool // run_frame_callbacks has been asked for and has not finished
}

const window_registry_singleton = &WindowRegistry{
	pending: map[u64]bool{}
}

fn window_registry() &WindowRegistry {
	return unsafe { window_registry_singleton }
}

// enter_state makes a window the current one and returns the previous, which the
// caller hands back to leave_state. The calls nest: every one that enters leaves.
fn enter_state(st &RuntimeState) &RuntimeState {
	mut registry := window_registry()
	previous := registry.current
	registry.current = unsafe { st }
	mut entered := state()
	entered.active++
	set_window_scope(entered.window_id)
	return previous
}

fn leave_state(previous &RuntimeState) {
	mut left := state()
	left.active--
	mut registry := window_registry()
	registry.current = unsafe { previous }
	set_window_scope(state().window_id)
	if left.closing && left.active == 0 {
		cb := release_closed_windows
		native_dispatch_idle(cb)
	}
	stop_closed_modal_window()
}

// stop_closed_modal_window ends the innermost modal loop if its window has closed. A
// window that closes under a dialog it is waiting for cannot end its loop yet, since
// stopModal would end the dialog's. Every callback asks again as it returns, among
// them the one that opened the dialog, whichever kind of dialog it was.
fn stop_closed_modal_window() {
	closed := window_registry().windows.filter(it.modal_running && it.closing)
	if closed.len == 0 { return }
	app := native_current_app()
	innermost := NativeView(macos.msg_id(app, 'modalWindow'))
	if closed.any(it.window == innermost) {
		macos.msg_void(app, 'stopModal')
		C.ui2_macos_post_empty_event(app)
	}
}

fn enter_window(window NativeView) &RuntimeState {
	for st in window_registry().windows {
		if st.window == window { return enter_state(st) }
	}
	return enter_state(unsafe { nil })
}

// A view keeps the current window when it is not in one, as while being built.
fn enter_view(view voidptr) &RuntimeState {
	registry := window_registry()
	if registry.windows.len == 0 { return enter_state(registry.current) }
	window := macos.msg_id(macos.Id(view), 'window')
	if native_is_nil(window) { return enter_state(registry.current) }
	return enter_window(window)
}

// Controls, menu rows and text views all report through the handler object of the
// window they were made for. A menu row belongs to no window, so this is the one
// thing they have in common.
fn enter_handler(handler voidptr) &RuntimeState {
	for st in window_registry().windows {
		if voidptr(st.button_handler) == handler { return enter_state(st) }
	}
	return enter_state(unsafe { nil })
}

fn window_state(id u64) ?&RuntimeState {
	for st in window_registry().windows {
		if st.window_id == id && !st.closing { return st }
	}
	return none
}

fn native_is_main_thread() bool {
	return macos.msg_bool(macos.get_class('NSThread'), 'isMainThread')
}

fn ensure_secondary_window_class() {
	if macos.get_class('UI2SecondaryWindowDelegate') != unsafe { nil } { return }
	cls := macos.allocate_class_pair(macos.get_class('NSObject'), 'UI2SecondaryWindowDelegate')
	macos.add_method(cls, 'windowDidResize:', voidptr(ui2_window_did_resize), 'v@:@')
	macos.add_method(cls, 'windowWillClose:', voidptr(ui2_secondary_window_will_close), 'v@:@')
	macos.register_class_pair(cls)
}

fn native_open_window(config WindowConfig, modal bool) ?Window {
	host := main_state()
	if voidptr(config.build) == unsafe { nil } || native_is_nil(host.window) { return none }
	ensure_runtime_classes()
	ensure_secondary_window_class()
	mut registry := window_registry()
	registry.last_id++
	mut st := &RuntimeState{}
	st.window_id = registry.last_id
	st.build_screen = config.build
	st.event_handler = config.event
	st.key_event_handler = config.key_event
	st.scroll_handler = config.scroll
	st.closed_handler = config.closed
	st.run_config = RunConfig{
		title: config.title
		width: config.width
		height: config.height
	}
	// A window is captured by the screenshot hooks only when it is the main one.
	st.screenshot_captured = true
	frame := secondary_window_frame(host.window, config.width, config.height, registry.windows.len)
	st.window = native_new_window(frame, config.title)
	native_set_content_min_size(st.window, config.min_width, config.min_height)
	st.app_delegate = native_new_object('UI2SecondaryWindowDelegate')
	macos.msg_void1(st.window, 'setDelegate:', st.app_delegate)
	st.button_handler = native_new_object('UI2ButtonHandler')
	st.root_view = native_new_flipped_view(native_rect(0, 0, config.width, config.height), BoxStyle{ bg: 0xffffff })
	C.ui2_macos_add_tracking_area(st.root_view)
	native_register_drop_types(st.root_view)
	native_set_content_view(st.window, st.root_view)
	macos.release(st.root_view)
	registry.windows << st
	previous := enter_state(st)
	defer { leave_state(previous) }
	native_make_key_and_order_front(st.window)
	refresh()
	if voidptr(config.ready) != unsafe { nil } { config.ready() }
	if modal && !st.closing {
		// Callbacks that arrive while the loop runs choose their own window.
		opened := enter_state(unsafe { nil })
		st.modal_running = true
		macos.msg_void1(native_current_app(), 'runModalForWindow:', st.window)
		st.modal_running = false
		leave_state(opened)
		if !st.closing {
			// AppKit returns at once when asked from inside a drawing pass.
			native_close_window(st.window_id)
			return none
		}
	}
	return Window{ id: st.window_id }
}

// Windows open centered over the main one, each a little further down and to the
// right so that several do not hide one another.
fn secondary_window_frame(host NativeView, width int, height int, open int) NativeRect {
	frame := macos.msg_rect(host, 'frame')
	shift := f64(open % 8) * 24
	mut x := frame.x + (frame.width - width) / 2 + shift
	mut y := frame.y + (frame.height - height) / 2 - shift
	screen := macos.msg_id(host, 'screen')
	if !native_is_nil(screen) {
		visible := macos.msg_rect(screen, 'visibleFrame')
		// Keep the title bar reachable when the window is larger than the screen.
		x = clamp_window_origin(x, visible.x, visible.width, width)
		y = clamp_window_origin(y, visible.y, visible.height, height + 28)
	}
	return native_rect(x, y, width, height)
}

fn clamp_window_origin(origin f64, start f64, available f64, size f64) f64 {
	last := start + available - size
	if origin > last { return last }
	return if origin < start { start } else { origin }
}

fn native_handle_state(window Window) ?&RuntimeState {
	if !window.main { return window_state(window.id) }
	st := main_state()
	return if native_is_nil(st.window) { none } else { st }
}

fn native_window_is_open(window Window) bool {
	_ := native_handle_state(window) or { return false }
	return true
}

fn native_show_window(window Window) {
	st := native_handle_state(window) or { return }
	if macos.msg_bool(st.window, 'isMiniaturized') {
		macos.msg_void1(st.window, 'deminiaturize:', native_nil_view())
	}
	native_make_key_and_order_front(st.window)
}

fn native_request_main_refresh() {
	cb := refresh_on_main
	native_dispatch_main(cb)
}

fn native_close_window(id u64) {
	st := window_state(id) or { return }
	macos.msg_void(st.window, 'close')
}

fn native_close_current_window() {
	mut st := state()
	// The shortcut that closes a window must not go on to the application's menu,
	// which would apply it to the main window.
	st.key_consumed = true
	if st.window_id == 0 {
		quit()
		return
	}
	native_close_window(st.window_id)
}

fn native_request_window_refresh(id u64) {
	if id == 0 { return }
	mut registry := window_registry()
	registry.mutex.lock()
	registry.pending[id] = true
	registry.mutex.unlock()
	cb := refresh_pending_windows
	native_dispatch_main(cb)
}

fn refresh_pending_windows() {
	mut registry := window_registry()
	registry.mutex.lock()
	ids := registry.pending.keys()
	registry.pending = map[u64]bool{}
	registry.mutex.unlock()
	for id in ids { refresh_window(id) }
}

fn refresh_window(id u64) {
	st := window_state(id) or { return }
	previous := enter_state(st)
	defer { leave_state(previous) }
	refresh()
}

// The animation driver does not know which window an animation is in.
fn request_refresh_all_windows() {
	cb := refresh_all_windows
	native_dispatch_main(cb)
}

fn refresh_all_windows() {
	refresh()
	for id in window_registry().windows.map(it.window_id) { refresh_window(id) }
}

// A closed window is taken apart only once none of its callbacks is on the stack.
// One may be waiting in a dialog, whose loop runs other callbacks, and goes on to
// use the window afterwards.
fn release_closed_windows() {
	mut registry := window_registry()
	closed := registry.windows.filter(it.closing && it.active == 0)
	registry.windows = registry.windows.filter(!it.closing || it.active > 0)
	for window_state in closed {
		mut st := unsafe { window_state }
		id := st.window_id
		previous := enter_state(st)
		remove_stale_nodes(map[string]bool{})
		macos.msg_void1(st.window, 'setDelegate:', native_nil_view())
		macos.release(st.window)
		macos.release(st.button_handler)
		macos.release(st.app_delegate)
		// Nothing may find the views again.
		unsafe { *st = RuntimeState{} }
		leave_state(previous)
		drop_window_scope(id)
	}
}

@[export: 'ui2_secondary_window_will_close']
fn ui2_secondary_window_will_close(_self voidptr, _cmd voidptr, notification voidptr) {
	window := NativeView(macos.msg_id(macos.Id(notification), 'object'))
	previous := enter_window(window)
	defer { leave_state(previous) }
	mut st := state()
	if st.window_id == 0 || st.closing { return }
	// Set first, so that the handler finds the window closed and cannot close it again.
	st.closing = true
	if voidptr(st.closed_handler) != unsafe { nil } { st.closed_handler() }
}

// Without its main window the application would linger with only these open.
@[export: 'ui2_main_window_will_close']
fn ui2_main_window_will_close(_self voidptr, _cmd voidptr, _notification voidptr) {
	for id in window_registry().windows.map(it.window_id) { native_close_window(id) }
}

// Opening the application again, or clicking its Dock icon, asks for the
// application rather than for whichever of its windows was used last.
@[export: 'ui2_app_should_handle_reopen']
fn ui2_app_should_handle_reopen(_self voidptr, _cmd voidptr, _app voidptr, _visible bool) bool {
	if window_registry().windows.len == 0 || !main_window().is_open() { return true }
	main_window().show()
	return false
}

fn native_event_in_secondary_window(event voidptr) bool {
	registry := window_registry()
	if registry.windows.len == 0 { return false }
	window := NativeView(macos.msg_id(macos.Id(event), 'window'))
	return registry.windows.any(it.window == window)
}
}
