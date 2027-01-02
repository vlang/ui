// vfmt off
// Keep native imports and declarations inside the backend switch. Hoisting
// them makes AppKit's MRC bridge conflict with gg/Sokol's ARC build.
module ui

$if !ui_custom_rendering ? {

import encoding.base64
import math
import macos
import os
import time

#flag darwin -framework Cocoa

#flag darwin -framework QuartzCore

#flag darwin -framework CoreGraphics

#include "@VMODROOT/appkit/ui_macos_geometry_darwin.h"

struct C.ui2_macos_rect {
	x      f64
	y      f64
	width  f64
	height f64
}

fn C.ui2_macos_msg_rect_rect(obj voidptr, sel voidptr, rect C.ui2_macos_rect) C.ui2_macos_rect

fn C.ui2_macos_msg_super_void_id(obj voidptr, superclass voidptr, sel voidptr, arg voidptr)

fn C.ui2_macos_msg_super_rect_rect(obj voidptr, superclass voidptr, sel voidptr, rect C.ui2_macos_rect) C.ui2_macos_rect

fn C.ui2_macos_msg_super_cell_edit(obj voidptr, superclass voidptr, sel voidptr, rect C.ui2_macos_rect, view voidptr, editor voidptr, delegate voidptr, event voidptr)

fn C.ui2_macos_msg_super_cell_select(obj voidptr, superclass voidptr, sel voidptr, rect C.ui2_macos_rect, view voidptr, editor voidptr, delegate voidptr, start i64, length i64)

fn C.ui2_macos_superclass(obj voidptr) voidptr

fn C.ui2_macos_msg_id_point(obj voidptr, sel voidptr, x f64, y f64) voidptr

fn C.ui2_macos_add_tracking_area(view voidptr)

fn C.ui2_macos_post_empty_event(app voidptr)

fn C.ui2_macos_perform_when_idle(obj voidptr, sel voidptr, arg voidptr)

fn C.ui2_macos_msg_void_float(obj voidptr, sel voidptr, value f32)

fn C.ui2_macos_set_shadow_path(layer voidptr, x f64, y f64, width f64, height f64, radius f64)

fn C.ui2_macos_set_shape_path(layer voidptr, commands &f64, count int)

const ns_window_style_titled = u64(1)
const ns_window_style_closable = u64(2)
const ns_window_style_miniaturizable = u64(4)
const ns_window_style_resizable = u64(8)
const ns_backing_store_buffered = u64(2)
const ns_button_type_momentary_change = i64(5)
const ns_button_type_momentary_push_in = i64(7)
const ns_button_type_switch = i64(3)
const ns_button_type_push_on_push_off = i64(1)

type NativeView = voidptr

struct NativeRect {
	x      f64
	y      f64
	width  f64
	height f64
}

struct RunConfig {
	title  string = 'App'
	width  int = 400
	height int = 800
	min_width  int
	min_height int
}

struct RefreshDebug {
mut:
	active           bool
	nodes_visited    int
	nodes_created    int
	nodes_updated    int
	tooltips_set     int
	native_create_ns u64
	native_update_ns u64
	label_update_ns  u64
	view_update_ns   u64
	other_update_ns  u64
}

@[heap]
struct RuntimeState {
mut:
	window_id           u64 // 0 for the main window
	active              int // callbacks of this window on the stack, suspended ones too
	modal_running       bool
	closing             bool // closed, and waiting for release_closed_windows
	closed_handler      TimerFn = unsafe { nil }
	build_screen        BuildFn = BuildFn(unsafe { nil })
	event_handler       EventFn = EventFn(unsafe { nil })
	key_handler         KeyFn = KeyFn(unsafe { nil })
	key_event_handler   KeyEventFn = KeyEventFn(unsafe { nil })
	key_consumed        bool
	text_key_consumed   bool
	scroll_handler      ScrollFn = ScrollFn(unsafe { nil })
	drop_handler        DropFn = DropFn(unsafe { nil })
	window_ready_fn     WindowReadyFn = WindowReadyFn(unsafe { nil })
	window_resize_fn    WindowResizeFn = WindowResizeFn(unsafe { nil })
	window              NativeView
	root_view           NativeView
	button_handler      NativeView
	app_delegate        NativeView
	measure_label       NativeView // off-screen label measure_text_width asks
	views               map[string]NativeView
	view_keys           map[string]string
	view_kinds          map[string]Kind
	text_area_direct    map[string]bool
	label_places        map[string]LabelPlacement
	nodes               map[string]NativeView
	node_visual_inputs map[string]EmbeddedNativeVisualInputs
	node_kinds          map[string]Kind
	node_text_direct    map[string]bool
	node_interactive    map[string]bool
	node_label_boxed    map[string]bool
	node_secure         map[string]bool
	node_declared_text  map[string]string
	node_content_sig    map[string]TextAreaContent
	node_tooltips       map[string]string
	node_shortened      map[string]ShortenedText
	label_line_heights  map[string]f64 // font name and size -> one laid-out line of ASCII
	node_menu_sig       map[string]string
	node_menu_items     map[string][]u64
	textview_ids        map[u64]string // NSTextView pointer -> lookup id (no tag on NSView)
	textview_action_ids map[u64]string // NSTextView pointer -> change event id
	undo_managers       map[u64]voidptr // NSTextView pointer -> its own NSUndoManager (see ui2_text_view_undo_manager)
	scroll_ids          map[u64]string // NSClipView pointer -> Scroll element id
	pointer_ids         map[u64]string // NSView pointer -> element id
	hover_ids           map[u64]string // NSView pointer -> action of a hoverable element
	rendering           bool // refresh is building or applying the tree
	refresh_pending     bool // a refresh was asked for while one was rendering
	image_symbols       map[u64]string // NSImageView pointer -> the symbol and tint it shows
	hovered             []string       // hovered actions, outermost first
	hover_window_point  DarwinPoint    // last pointer location, window coordinates
	hover_root_point    DarwinPoint    // the same in the root view's coordinates
	hover_inside        bool
	pointer_clickable   map[u64]bool
	pointer_buttons     map[u64]bool
	pointer_draggable   map[u64]bool
	pointer_button_down u64
	pointer_button_x    f64
	pointer_button_y    f64
	pointer_button_moved bool
	pointer_button_id   string
	cursor_ids          map[u64]string // NSView pointer -> cursor name
	control_ids         map[u64]string // NSControl pointer -> action event id
	checkbox_controls   map[u64]bool // NSButton pointers whose state is persistent
	toggle_groups       map[u64]string
	toggle_allow_no_selection map[u64]bool
	toggle_ids          map[u64]string
	toggle_views        map[u64]NativeView
	slider_specs        map[u64]SliderSpec // NSSlider pointer -> range behavior
	control_change_ids  map[u64]string // NSTextField pointer -> change event id
	observed            map[u64]bool // clip views we already observe for scroll changes
	pending_scroll      map[string]f64 // Scroll element id -> offset to apply once it exists
	pending_scroll_x    map[string]f64 // the same, for the sideways axis
	scroll_modes        map[u64]ScrollMode // NSScrollView pointer -> the axes its element scrolls, scrollers shown or not
	scroll_forwarding   map[u64]bool // NSScrollView pointer -> the gesture under way belongs to an enclosing Scroll
	run_config          RunConfig
	screenshot_pending  bool
	screenshot_captured bool
	refresh_debug       RefreshDebug
}

const runtime_state_singleton = &RuntimeState{
	views: map[string]NativeView{}
	view_keys: map[string]string{}
	view_kinds: map[string]Kind{}
	label_places: map[string]LabelPlacement{}
	text_area_direct: map[string]bool{}
	nodes: map[string]NativeView{}
	node_kinds: map[string]Kind{}
	node_text_direct: map[string]bool{}
	node_interactive: map[string]bool{}
	node_label_boxed: map[string]bool{}
	node_secure: map[string]bool{}
	node_declared_text: map[string]string{}
	node_content_sig: map[string]TextAreaContent{}
	node_tooltips: map[string]string{}
	node_shortened: map[string]ShortenedText{}
	node_menu_sig: map[string]string{}
	node_menu_items: map[string][]u64{}
	textview_ids: map[u64]string{}
	textview_action_ids: map[u64]string{}
	undo_managers: map[u64]voidptr{}
	scroll_ids: map[u64]string{}
	pending_scroll: map[string]f64{}
	pending_scroll_x: map[string]f64{}
	scroll_modes: map[u64]ScrollMode{}
	scroll_forwarding: map[u64]bool{}
	pointer_ids: map[u64]string{}
	pointer_clickable: map[u64]bool{}
	pointer_buttons: map[u64]bool{}
	pointer_draggable: map[u64]bool{}
	cursor_ids: map[u64]string{}
	control_ids: map[u64]string{}
	checkbox_controls: map[u64]bool{}
	toggle_groups: map[u64]string{}
	toggle_allow_no_selection: map[u64]bool{}
	toggle_ids: map[u64]string{}
	toggle_views: map[u64]NativeView{}
	slider_specs: map[u64]SliderSpec{}
	control_change_ids: map[u64]string{}
	observed: map[u64]bool{}
}

// state is the window whose callback is running, and the main one otherwise.
fn state() &RuntimeState {
	current := window_registry().current
	return if voidptr(current) != unsafe { nil } { current } else { main_state() }
}

fn main_state() &RuntimeState {
	return unsafe { runtime_state_singleton }
}

pub fn bounds() Rect {
	st := state()
	if native_is_nil(st.root_view) {
		return Rect{
			width: f64(st.run_config.width)
			height: f64(st.run_config.height)
		}
	}
	b := native_bounds(st.root_view)
	return Rect{
		x: b.x
		y: b.y
		width: b.width
		height: b.height
	}
}

pub fn run(build_fn BuildFn, event_fn EventFn) {
	run_window('App', 400, 800, build_fn, event_fn)
}

pub fn run_window(title string, width int, height int, build_fn BuildFn, event_fn EventFn) {
	run_window_with_min_size(title, width, height, 0, 0, build_fn, event_fn)
}

fn run_window_with_min_size(title string, width int, height int, min_width int, min_height int, build_fn BuildFn, event_fn EventFn) {
	mut st := state()
	st.build_screen = build_fn
	st.event_handler = event_fn
	configure_animation_driver(request_refresh_all_windows, true)
	configure_text_measurer(native_measure_text_width)
	st.run_config = RunConfig{
		title: title
		width: width
		height: height
		min_width: min_width
		min_height: min_height
	}
	publish_menu_context(event_fn, title, unsafe { nil })
	ensure_runtime_classes()
	native_set_dock_icon_visible(!dock_icon_state.hidden)
	delegate := native_new_object('UI2AppDelegate')
	st.app_delegate = delegate
	native_set_delegate(delegate)
	native_run_app()
}

pub fn refresh() {
	mut st := state()
	if native_is_nil(st.root_view) || voidptr(st.build_screen) == unsafe { nil } {
		return
	}
	// Moving and resizing views posts notifications (a scroll view's bounds, for
	// one) whose handlers may ask for a refresh. Rendering again inside a render
	// tore the tree it was in the middle of updating, so such a request waits for
	// the render to finish.
	if st.rendering {
		st.refresh_pending = true
		return
	}
	st.rendering = true
	root := stylesheet_apply_frame(stylesheet_frame_build(st.build_screen), stylesheet_appkit_env())
	render_root(root)
	st.rendering = false
	if st.refresh_pending {
		st.refresh_pending = false
		request_refresh()
	}
	schedule_screenshot_capture()
}

// FrameCallback is an animation event or an `after` callback, whichever is set.
struct FrameCallback {
	window_id u64
	event     PendingAnimationEvent
	timer     TimerFn = unsafe { nil }
}

// native_defer_frame_callbacks puts off the callbacks a frame found due until it has
// been rendered. Run from inside it, one that opens a modal window or a dialog would
// keep this window from drawing until that closed.
fn native_defer_frame_callbacks(events []PendingAnimationEvent, now i64) bool {
	st := state()
	if !st.rendering { return false }
	mut registry := window_registry()
	for event in events {
		registry.frame_callbacks << FrameCallback{ window_id: st.window_id, event: event }
	}
	if events.len > 0 || timer_is_due(now) {
		registry.frame_callbacks_due = true
		cb := run_frame_callbacks
		native_dispatch_main(cb)
	}
	return true
}

fn run_frame_callbacks() {
	mut registry := window_registry()
	for timer in take_due_timers(animation_now_ms()) {
		registry.frame_callbacks << FrameCallback{ timer: timer }
	}
	drain_frame_callbacks()
}

// Takes no timers itself: one that keeps setting itself again waits for the next frame.
fn drain_frame_callbacks() {
	mut registry := window_registry()
	count := registry.frame_callbacks.len
	if count > 0 {
		// When one of them waits in a modal loop, this goes on with the rest there.
		cb := drain_frame_callbacks
		native_dispatch_main(cb)
	}
	// Those queued meanwhile wait for the turn that was asked for with them.
	for _ in 0 .. count {
		if registry.frame_callbacks.len == 0 { break }
		callback := registry.frame_callbacks[0]
		registry.frame_callbacks.delete(0)
		if voidptr(callback.event.callback) == unsafe { nil } {
			run_timer_callback(callback.timer)
			continue
		}
		st := if callback.window_id == 0 { main_state() } else { window_state(callback.window_id) or { continue } }
		previous := enter_state(st)
		callback.event.callback(callback.event.event)
		leave_state(previous)
	}
	if count > 0 { request_animation_refresh() }
	registry.frame_callbacks_due = false
	// Behind the rebuild, which shows what the callbacks changed.
	schedule_screenshot_capture()
}

// refresh_element reconciles one existing keyed subtree without rebuilding the
// rest of the window. It is intended for high-frequency virtualized content
// such as a spreadsheet surface during native scrollbar tracking.
pub fn refresh_element(id string, element Element) {
	mut st := state()
	key := st.view_keys[id] or { return }
	native := st.nodes[key] or { return }
	parent := NativeView(macos.msg_id(native, 'superview'))
	if native_is_nil(parent) {
		return
	}
	validate_refresh_element_identity(key, element) or {
		eprintln('ui: ${err}')
		return
	}
	// A callback that ran now could replace the views this is about to update.
	rendering := st.rendering
	st.rendering = true
	animated := apply_widget_animations_for_visibility(element, animation_now_ms(), false, false)
	st.rendering = rendering
	started := time.sys_mono_now()
	st.refresh_debug = RefreshDebug{
		active: true
	}
	old_ids := clear_subtree_registrations(key)
	cleared := time.sys_mono_now()
	mut active := map[string]bool{}
	render_element(parent, animated, key, mut active)
	rendered := time.sys_mono_now()
	remove_stale_nodes_below(key, active)
	discard_reverted_reduced_runs(old_ids.filter(it !in st.view_keys))
	finished := time.sys_mono_now()
	st.refresh_debug.active = false
	schedule_screenshot_capture()
	total_ns := finished - started
	budget := if total_ns > u64(16_666_667) { 'OVER' } else { 'ok' }
	if os.getenv('UI_DEBUG_REFRESH') == '1' {
		println('[ui subtree] id=${id} total=${debug_milliseconds(total_ns):.2f}ms ${budget} clear=${debug_milliseconds(cleared - started):.2f}ms render=${debug_milliseconds(rendered - cleared):.2f}ms stale=${debug_milliseconds(finished - rendered):.2f}ms nodes=${st.refresh_debug.nodes_visited} create=${st.refresh_debug.nodes_created}/${debug_milliseconds(st.refresh_debug.native_create_ns):.2f}ms update=${st.refresh_debug.nodes_updated}/${debug_milliseconds(st.refresh_debug.native_update_ns):.2f}ms labels=${debug_milliseconds(st.refresh_debug.label_update_ns):.2f}ms views=${debug_milliseconds(st.refresh_debug.view_update_ns):.2f}ms other=${debug_milliseconds(st.refresh_debug.other_update_ns):.2f}ms tooltips=${st.refresh_debug.tooltips_set}')
	}
}

fn validate_refresh_element_identity(root_key string, element Element) ! {
	validate_element_tree(element)!
	st := state()
	prefix := root_key + '/'
	mut ids := []string{}
	collect_element_ids(element, mut ids)
	for id in ids {
		existing_key := st.view_keys[id] or { continue }
		if existing_key != root_key && !existing_key.starts_with(prefix) {
			return error('duplicate element id `${id}` outside refreshed subtree')
		}
	}
}

fn collect_element_ids(element Element, mut ids []string) {
	if element.id.len > 0 {
		ids << element.id
	}
	for child in element.children {
		collect_element_ids(child, mut ids)
	}
}

fn debug_milliseconds(nanoseconds u64) f64 {
	return f64(nanoseconds) / 1_000_000.0
}

// on_key registers a handler for key events that reach the window, plus
// intercepted editing commands such as Tab. Keys arrive normalized:
// 'up', 'forward_delete', 'escape', 'cmd+shift+r', 'f5', ...
pub fn on_key(handler KeyFn) {
	mut st := state()
	st.key_handler = handler
}

// on_key_event registers a typed, layout-independent physical-key handler.
pub fn on_key_event(handler KeyEventFn) {
	mut st := state()
	st.key_event_handler = handler
}

// on_scroll registers a handler called with a Scroll element's id whenever
// its scroll position changes (used for list virtualization).
pub fn on_scroll(handler ScrollFn) {
	mut st := state()
	st.scroll_handler = handler
}

// on_drop registers a handler for files or plain text dropped on the window.
pub fn on_drop(handler DropFn) {
	mut st := state()
	st.drop_handler = handler
}

// on_window_ready registers a handler called with the NSWindow after the
// application has finished launching, the window has been ordered front and
// the first frame has been rendered. An embedder creates its child view
// inside it.
pub fn on_window_ready(handler WindowReadyFn) {
	mut st := state()
	st.window_ready_fn = handler
}

// fire_window_ready notifies the embedder registered through on_window_ready,
// if any.
fn fire_window_ready() {
	st := state()
	if voidptr(st.window_ready_fn) == unsafe { nil } {
		return
	}
	st.window_ready_fn(st.window)
}

// on_window_resize registers a handler called with the content size in
// points (AppKit logical units, which differ from pixels on Retina displays)
// whenever the window is resized, so an embedder can size its child view to
// match.
pub fn on_window_resize(handler WindowResizeFn) {
	mut st := state()
	st.window_resize_fn = handler
}

// fire_window_resize notifies the embedder registered through
// on_window_resize, if any.
fn fire_window_resize() {
	st := state()
	if voidptr(st.window_resize_fn) == unsafe { nil } {
		return
	}
	if native_is_nil(st.root_view) {
		return
	}
	b := native_bounds(st.root_view)
	st.window_resize_fn(int(b.width), int(b.height))
}

// set_window_title updates the current AppKit window title.
pub fn set_window_title(title string) {
	st := state()
	if !native_is_nil(st.window) {
		macos.msg_void1(st.window, 'setTitle:', macos.nsstring(title))
	}
}

fn refresh_on_main() {
	refresh()
}

// request_refresh schedules a rebuild on the main thread; safe to call from
// background threads (sync loops, network fetches). Called while a secondary
// window's handler runs, it rebuilds that window instead of the main one.
pub fn request_refresh() {
	if native_is_main_thread() {
		id := state().window_id
		if id != 0 {
			native_request_window_refresh(id)
			return
		}
	}
	native_request_main_refresh()
}

// refresh_on_demand reports whether the window redraws only when asked. The
// AppKit backend redraws on the run loop's own pacing and has no on_demand
// mode yet.
pub fn refresh_on_demand() bool {
	return false
}

// scroll_offset returns the current vertical scroll position of a Scroll element.
pub fn scroll_offset(id string) f64 {
	st := state()
	scrollv := st.views[id] or { return 0 }
	r := macos.msg_rect(scrollv, 'documentVisibleRect')
	return r.y
}

// scroll_horizontal_offset returns how far a Scroll element is scrolled sideways. It
// stays zero for one whose scroll_mode leaves the horizontal axis out.
pub fn scroll_horizontal_offset(id string) f64 {
	st := state()
	scrollv := st.views[id] or { return 0 }
	if !scroll_view_has_axis(scrollv, true) {
		return 0
	}
	r := macos.msg_rect(scrollv, 'documentVisibleRect')
	return r.x
}

// scroll_to_rect scrolls a Scroll element so the given document rect is visible. Along
// an axis the element does not scroll, the rect is taken to be what already shows from
// the start, so bringing it into view never moves the element that way.
pub fn scroll_to_rect(id string, x f64, y f64, width f64, height f64) {
	st := state()
	scrollv := st.views[id] or { return }
	doc := macos.msg_id(scrollv, 'documentView')
	if native_is_nil(doc) {
		return
	}
	visible := macos.msg_rect(macos.msg_id(scrollv, 'contentView'), 'bounds')
	across := scroll_view_has_axis(scrollv, true)
	down := scroll_view_has_axis(scrollv, false)
	macos.msg_void_rect(doc, 'scrollRectToVisible:', macos.rect(if across { x } else { 0.0 },
		if down { y } else { 0.0 }, if across { width } else { visible.width }, if down {
		height
	} else {
		visible.height
	}))
}

// scroll_view_has_axis reports whether a scroll view's mode scrolls an axis. One it
// leaves out can still have a range in AppKit's eyes: a scroller that takes room of
// its own leaves the document that much longer than what shows of it. That is not
// somewhere to scroll to, so no position along such an axis is reported or asked for.
//
// A scroll whose scrollers are hidden (`disable_scroll`) has none to ask, so the
// mode it was given is kept and asked first: hiding the bars does not stop it
// scrolling, by wheel or by scroll_to_offset.
fn scroll_view_has_axis(scroll NativeView, horizontal bool) bool {
	if mode := state().scroll_modes[u64(scroll)] {
		return if horizontal { mode != .vertical_only } else { mode != .horizontal_only }
	}
	return macos.msg_bool(scroll, if horizontal { 'hasHorizontalScroller' } else { 'hasVerticalScroller' })
}

// scroll_to_offset puts a Scroll element at the given vertical offset. Asking for a
// position before the element exists is the ordinary case — a screen that opens where
// it was last left knows the offset while it is still building its first tree — so the
// request is kept and carried out when the element is created.
pub fn scroll_to_offset(id string, offset f64) {
	mut st := state()
	if id.len == 0 {
		return
	}
	st.pending_scroll[id] = offset
	apply_scroll_offset(mut st, id)
}

// scroll_to_horizontal_offset is scroll_to_offset for the sideways axis, with the same
// promise: an offset asked for before the element exists is kept until it does.
pub fn scroll_to_horizontal_offset(id string, offset f64) {
	mut st := state()
	if id.len == 0 {
		return
	}
	st.pending_scroll_x[id] = offset
	apply_scroll_offset(mut st, id)
}

fn apply_scroll_offset(mut st RuntimeState, id string) {
	if id !in st.pending_scroll && id !in st.pending_scroll_x {
		return
	}
	scrollv := st.views[id] or { return }
	doc := macos.msg_id(scrollv, 'documentView')
	if native_is_nil(doc) {
		return
	}
	clip := macos.msg_id(scrollv, 'contentView')
	visible := macos.msg_rect(clip, 'bounds')
	// A rect the size of the visible area lands its corner at the corner of the view,
	// which is the offset that was asked for. The scroll view clamps it to the
	// document, so an offset past the end settles at the end. An axis nothing was
	// asked of keeps the position it is at, and one the element does not scroll stays
	// at its start whatever was asked.
	x := if scroll_view_has_axis(scrollv, true) { st.pending_scroll_x[id] or { visible.x } } else { 0.0 }
	y := if scroll_view_has_axis(scrollv, false) { st.pending_scroll[id] or { visible.y } } else { 0.0 }
	macos.msg_void_rect(doc, 'scrollRectToVisible:', macos.rect(x, y, visible.width, visible.height))
	st.pending_scroll.delete(id)
	st.pending_scroll_x.delete(id)
}

pub fn text(id string) string {
	st := state()
	native := st.views[id] or { return '' }
	kind := st.view_kinds[id] or { Kind.view }
	if kind == .text_area {
		tv := text_area_text_view(native, st.text_area_direct[id] or { false })
		return macos.utf8_string(macos.msg_id(tv, 'string'))
	}
	if kind == .dropdown {
		return native_dropdown_text(native)
	}
	if kind == .label {
		// A label is its text field, or the view holding one.
		return native_text(label_text_field(native))
	}
	return native_text(native)
}

pub fn set_text(id string, t string) {
	st := state()
	native := st.views[id] or { return }
	kind := st.view_kinds[id] or { Kind.view }
	if kind == .text_area {
		tv := text_area_text_view(native, st.text_area_direct[id] or { false })
		macos.msg_void1(tv, 'setString:', macos.nsstring(t))
		return
	}
	if kind == .dropdown {
		native_select_dropdown_item(native, t)
		return
	}
	if kind == .label {
		// A label is its text field, or the view holding one.
		field := label_text_field(native)
		native_set_text(field, t)
		if place := st.label_places[id] {
			native_place_label_text(field, place.frame, place.lines, place.valign, place.boxed)
		}
		return
	}
	native_set_text(native, t)
}

pub fn slider_value(id string) f64 {
	st := state()
	native := st.views[id] or { return 0 }
	if (st.view_kinds[id] or { Kind.view }) != .slider {
		return 0
	}
	spec := st.slider_specs[u64(voidptr(native))] or { return 0 }
	return native_snap_slider_value(native, spec)
}

pub fn set_slider_value(id string, value f64) {
	st := state()
	native := st.views[id] or { return }
	if (st.view_kinds[id] or { Kind.view }) != .slider {
		return
	}
	spec := st.slider_specs[u64(voidptr(native))] or { return }
	macos.msg_void_f64(native, 'setDoubleValue:', slider_clamped_value(value, spec.min,
		spec.max))
}

pub fn switch_active(id string) bool {
	st := state()
	native := st.views[id] or { return false }
	if (st.view_kinds[id] or { Kind.view }) != .switch_control {
		return false
	}
	return macos.msg_i64(native, 'state') != 0
}

pub fn set_switch_active(id string, active bool) {
	st := state()
	native := st.views[id] or { return }
	if (st.view_kinds[id] or { Kind.view }) != .switch_control {
		return
	}
	macos.msg_void_i64(native, 'setState:', if active { i64(1) } else { i64(0) })
}

pub fn toggle_button_pressed(id string) bool {
	st := state()
	native := st.views[id] or { return false }
	if (st.view_kinds[id] or { Kind.view }) != .toggle_button {
		return false
	}
	return macos.msg_i64(native, 'state') != 0
}

pub fn set_toggle_button_pressed(id string, pressed bool) {
	st := state()
	native := st.views[id] or { return }
	if (st.view_kinds[id] or { Kind.view }) != .toggle_button {
		return
	}
	if pressed {
		release_macos_toggle_group(u64(voidptr(native)))
	}
	macos.msg_void_i64(native, 'setState:', if pressed { i64(1) } else { i64(0) })
}

pub fn toggle_button_group_members(id string) []string {
	st := state()
	native := st.views[id] or { return [] }
	pointer := u64(voidptr(native))
	group := st.toggle_groups[pointer] or { return [id] }
	if group.len == 0 {
		return [id]
	}
	mut members := []string{}
	for member_pointer, member_group in st.toggle_groups {
		if member_group == group {
			member_id := st.toggle_ids[member_pointer] or { continue }
			if member_id.len > 0 {
				members << member_id
			}
		}
	}
	return members
}

pub fn focus(id string) {
	st := state()
	native := st.views[id] or { return }
	if (st.view_kinds[id] or { Kind.view }) == .text_area {
		tv := text_area_text_view(native, st.text_area_direct[id] or { false })
		if !native_focus(tv) {
			return
		}
		return
	}
	if !native_focus(native) {
		return
	}
}

// stylesheet_appkit_env reads this frame's interaction state for the
// stylesheet cascade. AppKit tracks hover and focus; it has no press-target
// tracking, so :pressed stays unmatched here.
fn stylesheet_appkit_env() StyleMatchEnv {
	st := state()
	hovered := if st.hovered.len > 0 { st.hovered.last() } else { '' }
	env := stylesheet_frame_env(hovered, '', focused_id())
	return StyleMatchEnv{
		...env
		dpi: native_device_scale()
	}
}

// native_device_scale reports the window's backing-store scale.
fn native_device_scale() f64 {
	st := state()
	if native_is_nil(st.window) {
		return 1.0
	}
	scale := macos.msg_f64(st.window, 'backingScaleFactor')
	if scale <= 0 {
		return 1.0
	}
	return scale
}

// native_safe_insets reports the display safe area. Desktop windows are
// full rectangles, so there is none and env() uses its fallback.
fn native_safe_insets() ?SafeInsets {
	return none
}

// focused_id returns the declarative id of the control that currently owns
// keyboard focus. NSTextField edits through a shared field editor, so compare
// that responder with each field's currentEditor as well as direct responders.
pub fn focused_id() string {
	st := state()
	if native_is_nil(st.window) {
		return ''
	}
	responder := macos.msg_id(st.window, 'firstResponder')
	if native_is_nil(NativeView(responder)) {
		return ''
	}
	if id := st.textview_ids[u64(voidptr(responder))] {
		return id
	}
	for id, native in st.views {
		if native == NativeView(responder) {
			return id
		}
		if (st.view_kinds[id] or { Kind.view }) == .text_field
			&& macos.msg_id(native, 'currentEditor') == responder {
			return id
		}
	}
	return ''
}

// focused_text_area_id returns the id of the text area that currently holds
// keyboard focus (is the window's first responder), or '' when no registered
// text view is focused. Clicking or selecting inside a text view emits no app
// event, so this lets callers target the editor the user is actually editing
// instead of tracking focus changes manually.
pub fn focused_text_area_id() string {
	st := state()
	if native_is_nil(st.window) {
		return ''
	}
	responder := macos.msg_id(st.window, 'firstResponder')
	if native_is_nil(NativeView(responder)) {
		return ''
	}
	return st.textview_ids[u64(voidptr(responder))] or { '' }
}

// text_area_set_selection selects a UTF-16 range, matching NSTextView's native
// selection storage and the offsets exposed by text_area_caret.
pub fn text_area_set_selection(id string, location int, length int) {
	tv := text_area_document_view(id) or { return }
	start := if location < 0 { u64(0) } else { u64(location) }
	selection_length := if length < 0 { u64(0) } else { u64(length) }
	native_text_view_set_selected_range(tv, start, selection_length)
}

// text_area_set_caret positions and collapses the selection at a UTF-16 offset.
pub fn text_area_set_caret(id string, pos int) {
	text_area_set_selection(id, pos, 0)
}

pub fn text_area_caret(id string) int {
	tv := text_area_document_view(id) or { return 0 }
	return int(native_text_view_selected_range(tv).location)
}

pub fn text_area_selection_length(id string) int {
	tv := text_area_document_view(id) or { return 0 }
	return int(native_text_view_selected_range(tv).length)
}

pub fn insert_text_area_text(id string, text string) {
	tv := text_area_document_view(id) or { return }
	native_text_view_insert_text(tv, text)
}

// consume_text_key tells the current text-view key delegate call that the app
// handled the key and native NSTextView deletion should not also run.
pub fn consume_text_key() {
	mut st := state()
	st.text_key_consumed = true
}

// consume_key tells the current key handler dispatch that the app handled the
// key and ui should not run its default native command.
pub fn consume_key() {
	mut st := state()
	st.key_consumed = true
}

pub fn clipboard_has_image() bool {
	return native_pasteboard_has_image()
}

pub fn save_clipboard_image_png(path string) bool {
	return native_pasteboard_write_image_png(path)
}

pub fn dismiss_keyboard() {
	st := state()
	if !native_is_nil(st.root_view) {
		native_end_editing(st.root_view)
	}
}

pub fn quit() {
	native_terminate_app()
}



pub fn start_barcode_scan() {
	st := state()
	if voidptr(st.event_handler) != unsafe { nil } {
		st.event_handler('scan_error:barcode scanner unavailable')
	}
}

fn screenshot_path() string {
	office_path := os.getenv('OFFICE_SCREENSHOT_PATH')
	if office_path.trim_space() != '' {
		return office_path
	}
	return os.getenv('UI_SCREENSHOT_PATH')
}

fn screenshot_should_exit() bool {
	return (os.getenv_opt('OFFICE_EXIT_AFTER_SCREENSHOT') or { '0' }) == '1' || (os.getenv_opt('UI_EXIT_AFTER_SCREENSHOT') or {
		'0'
	}) == '1'
}

fn schedule_screenshot_capture() {
	mut st := state()
	if st.screenshot_captured || st.screenshot_pending || screenshot_path().trim_space() == '' {
		return
	}
	// run_frame_callbacks asks again once they have run.
	if window_registry().frame_callbacks_due { return }
	st.screenshot_pending = true
	// UI_SCREENSHOT_DELAY waits this many seconds after launch, for content
	// that loads asynchronously. Capture then happens even without a render.
	remaining := screenshot_delay() - time.since(screenshot_start)
	if remaining > 0 {
		spawn delayed_screenshot_capture(remaining)
		return
	}
	cb := capture_screenshot_on_main
	native_dispatch_main(cb)
}

const screenshot_start = time.now()

fn screenshot_delay() time.Duration {
	seconds := os.getenv('UI_SCREENSHOT_DELAY').f64()
	if seconds <= 0 || seconds != seconds {
		return 0
	}
	return time.Duration(i64(seconds * f64(time.second)))
}

fn delayed_screenshot_capture(wait time.Duration) {
	time.sleep(wait)
	cb := capture_screenshot_on_main
	native_dispatch_main(cb)
}

fn capture_screenshot_on_main() {
	mut st := state()
	st.screenshot_pending = false
	if st.screenshot_captured || native_is_nil(st.root_view) {
		return
	}
	path := screenshot_path().trim_space()
	if path == '' {
		return
	}
	if !native_view_save_png(st.root_view, path) {
		eprintln('ui screenshot failed: ${path}')
		return
	}
	st.screenshot_captured = true
	if screenshot_should_exit() {
		native_terminate_app()
	}
}

pub fn toggle_text_area_format(id string, format TextFormat) TextFormatState {
	tv := text_area_document_view(id) or { return TextFormatState{} }
	native_text_view_toggle_format(tv, int(format))
	return text_area_format_state(id)
}

pub fn set_text_area_font_family(id string, family string) TextFormatState {
	tv := text_area_document_view(id) or { return TextFormatState{} }
	native_text_view_set_font_family(tv, family)
	return text_area_format_state(id)
}

pub fn set_text_area_font_size(id string, size f64) TextFormatState {
	tv := text_area_document_view(id) or { return TextFormatState{} }
	native_text_view_set_font_size(tv, size)
	return text_area_format_state(id)
}

pub fn set_text_area_color(id string, color u32) TextFormatState {
	tv := text_area_document_view(id) or { return TextFormatState{} }
	native_text_view_set_color(tv, color)
	return text_area_format_state(id)
}

pub fn set_text_area_background_color(id string, color u32) TextFormatState {
	tv := text_area_document_view(id) or { return TextFormatState{} }
	native_text_view_set_background_color(tv, color)
	return text_area_format_state(id)
}

pub fn set_text_area_effect(id string, effect string) TextFormatState {
	tv := text_area_document_view(id) or { return TextFormatState{} }
	native_text_view_set_effect(tv, text_effect_value(effect))
	return text_area_format_state(id)
}

fn text_effect_value(effect string) int {
	return match effect {
		'shadow' { 1 }
		'outline' { 2 }
		else { 0 }
	}
}

pub fn toggle_text_area_superscript(id string) TextFormatState {
	return toggle_text_area_vertical_align(id, 'superscript')
}

pub fn toggle_text_area_subscript(id string) TextFormatState {
	return toggle_text_area_vertical_align(id, 'subscript')
}

pub fn toggle_text_area_vertical_align(id string, align string) TextFormatState {
	tv := text_area_document_view(id) or { return TextFormatState{} }
	native_text_view_toggle_vertical_align(tv, vertical_align_value(align))
	return text_area_format_state(id)
}

fn vertical_align_value(align string) int {
	return match align {
		'superscript' { 1 }
		'subscript' { -1 }
		else { 0 }
	}
}

pub fn text_area_runs(id string) []TextRun {
	tv := text_area_document_view(id) or { return []TextRun{} }
	return native_text_view_runs(tv)
}

fn parse_text_area_runs(raw string) []TextRun {
	mut runs := []TextRun{}
	for line in raw.split_into_lines() {
		if line.len == 0 {
			continue
		}
		parts := line.split('\t')
		if parts.len < 6 {
			continue
		}
		run_text := base64.decode_str(parts[0])
		if run_text.len == 0 {
			continue
		}
		runs << TextRun{
			text: run_text
			style: TextStyle{
				font_family: base64.decode_str(parts[1])
				size: parts[2].f64()
				bold: parts[3] == '1'
				italic: parts[4] == '1'
				underline: parts[5] == '1'
				vertical_align: text_run_vertical_align(if parts.len > 6 { parts[6] } else { '' })
				strikethrough: parts.len > 7 && parts[7] == '1'
				color: if parts.len > 8 { u32(parts[8].u64()) } else { u32(0x111111) }
				background_color: if parts.len > 9 { u32(parts[9].u64()) } else { u32(0) }
				shadow: parts.len > 10 && (parts[10].int() & 1) != 0
				outline: parts.len > 10 && (parts[10].int() & 2) != 0
				link: if parts.len > 11 { base64.decode_str(parts[11]) } else { '' }
			}
		}
	}
	return runs
}

fn text_run_vertical_align(value string) string {
	return match value {
		'superscript', 'subscript' { value }
		else { '' }
	}
}

pub fn text_area_format_state(id string) TextFormatState {
	tv := text_area_document_view(id) or { return TextFormatState{} }
	vertical := native_text_view_vertical_align_active(tv)
	effect := native_text_view_effect_active(tv)
	return TextFormatState{
		bold: native_text_view_format_active(tv, int(TextFormat.bold))
		italic: native_text_view_format_active(tv, int(TextFormat.italic))
		underline: native_text_view_format_active(tv, int(TextFormat.underline))
		strikethrough: native_text_view_format_active(tv, int(TextFormat.strikethrough))
		shadow: (effect & 1) != 0
		outline: (effect & 2) != 0
		subscript: vertical < 0
		superscript: vertical > 0
	}
}

fn text_area_document_view(id string) ?NativeView {
	st := state()
	native := st.views[id] or { return none }
	if (st.view_kinds[id] or { Kind.view }) != .text_area {
		return none
	}
	tv := text_area_text_view(native, st.text_area_direct[id] or { false })
	if native_is_nil(tv) {
		return none
	}
	return tv
}

fn text_area_text_view(native NativeView, direct bool) NativeView {
	if direct {
		return native
	}
	return macos.msg_id(native, 'documentView')
}

fn ensure_runtime_classes() {
	if macos.get_class('UI2FlippedView') == unsafe { nil } {
		cls := macos.allocate_class_pair(macos.get_class('NSView'), 'UI2FlippedView')
		macos.add_method(cls, 'isFlipped', voidptr(ui2_view_is_flipped), 'B@:')
		// Only the root view carries a tracking area, so only it receives these.
		macos.add_method(cls, 'mouseEntered:', voidptr(ui2_root_mouse_moved), 'v@:@')
		macos.add_method(cls, 'mouseMoved:', voidptr(ui2_root_mouse_moved), 'v@:@')
		macos.add_method(cls, 'mouseExited:', voidptr(ui2_root_mouse_exited), 'v@:@')
		macos.add_method(cls, 'draggingEntered:', voidptr(ui2_dragging_entered), 'Q@:@')
		macos.add_method(cls, 'performDragOperation:', voidptr(ui2_perform_drag_operation), 'B@:@')
		macos.register_class_pair(cls)
	}
	if macos.get_class('UI2ScrollView') == unsafe { nil } {
		cls := macos.allocate_class_pair(macos.get_class('NSScrollView'), 'UI2ScrollView')
		macos.add_method(cls, 'scrollWheel:', voidptr(ui2_scroll_view_scroll_wheel), 'v@:@')
		macos.register_class_pair(cls)
	}
	if macos.get_class('UI2PointerView') == unsafe { nil } {
		cls := macos.allocate_class_pair(macos.get_class('NSView'), 'UI2PointerView')
		macos.add_method(cls, 'isFlipped', voidptr(ui2_view_is_flipped), 'B@:')
		macos.add_method(cls, 'mouseDown:', voidptr(ui2_pointer_mouse_down), 'v@:@')
		macos.add_method(cls, 'mouseDragged:', voidptr(ui2_pointer_mouse_dragged), 'v@:@')
		macos.add_method(cls, 'mouseUp:', voidptr(ui2_pointer_mouse_up), 'v@:@')
		macos.add_method(cls, 'otherMouseDown:', voidptr(ui2_embedded_pointer_other), 'v@:@')
		macos.add_method(cls, 'accessibilityPerformPress', voidptr(ui2_pointer_accessibility_press),
			'B@:')
		macos.add_method(cls, 'resetCursorRects', voidptr(ui2_pointer_reset_cursor_rects), 'v@:')
		macos.register_class_pair(cls)
	}
	if macos.get_class('UI2PointerChildView') == unsafe { nil } {
		cls := macos.allocate_class_pair(macos.get_class('UI2FlippedView'), 'UI2PointerChildView')
		macos.add_method(cls, 'mouseDown:', voidptr(ui2_pointer_mouse_down), 'v@:@')
		macos.add_method(cls, 'mouseDragged:', voidptr(ui2_pointer_mouse_dragged), 'v@:@')
		macos.add_method(cls, 'mouseUp:', voidptr(ui2_pointer_mouse_up), 'v@:@')
		macos.add_method(cls, 'otherMouseDown:', voidptr(ui2_embedded_pointer_other), 'v@:@')
		macos.register_class_pair(cls)
	}
	if macos.get_class('UI2PointerImageView') == unsafe { nil } {
		cls := macos.allocate_class_pair(macos.get_class('NSImageView'), 'UI2PointerImageView')
		macos.add_method(cls, 'mouseDown:', voidptr(ui2_pointer_mouse_down), 'v@:@')
		macos.add_method(cls, 'mouseDragged:', voidptr(ui2_pointer_mouse_dragged), 'v@:@')
		macos.add_method(cls, 'mouseUp:', voidptr(ui2_pointer_mouse_up), 'v@:@')
		macos.add_method(cls, 'otherMouseDown:', voidptr(ui2_embedded_pointer_other), 'v@:@')
		macos.add_method(cls, 'resetCursorRects', voidptr(ui2_pointer_reset_cursor_rects), 'v@:')
		macos.register_class_pair(cls)
	}
	if macos.get_class('UI2PointerLabel') == unsafe { nil } {
		cls := macos.allocate_class_pair(macos.get_class('NSTextField'), 'UI2PointerLabel')
		macos.add_method(cls, 'mouseDown:', voidptr(ui2_pointer_mouse_down), 'v@:@')
		macos.add_method(cls, 'mouseDragged:', voidptr(ui2_pointer_mouse_dragged), 'v@:@')
		macos.add_method(cls, 'mouseUp:', voidptr(ui2_pointer_mouse_up), 'v@:@')
		macos.add_method(cls, 'otherMouseDown:', voidptr(ui2_embedded_pointer_other), 'v@:@')
		macos.register_class_pair(cls)
	}
	// Text field cells that can draw without a bezel: a field whose box draws its
	// own border shows its text centered on one line and moved in by its
	// padding_left (see native_text_cell_rect).
	rect_type := '{CGRect={CGPoint=dd}{CGSize=dd}}'
	for name, base in {
		'UI2TextFieldCell':       'NSTextFieldCell'
		'UI2SecureTextFieldCell': 'NSSecureTextFieldCell'
	} {
		if macos.get_class(name) == unsafe { nil } {
			cls := macos.allocate_class_pair(macos.get_class(base), name)
			macos.add_method(cls, 'drawingRectForBounds:', voidptr(ui2_text_cell_drawing_rect),
				'${rect_type}@:${rect_type}')
			macos.add_method(cls, 'editWithFrame:inView:editor:delegate:event:', voidptr(ui2_text_cell_edit),
				'v@:${rect_type}@@@@')
			macos.add_method(cls, 'selectWithFrame:inView:editor:delegate:start:length:',
				voidptr(ui2_text_cell_select), 'v@:${rect_type}@@@qq')
			macos.register_class_pair(cls)
		}
	}
	if macos.get_class('UI2AppDelegate') == unsafe { nil } {
		cls := macos.allocate_class_pair(macos.get_class('NSObject'), 'UI2AppDelegate')
		macos.add_method(cls, 'applicationDidFinishLaunching:', voidptr(ui2_app_did_finish_launching), 'v@:@')
		macos.add_method(cls, 'applicationShouldTerminateAfterLastWindowClosed:', voidptr(ui2_app_should_terminate_after_last_window_closed), 'B@:@')
		macos.add_method(cls, 'windowDidResize:', voidptr(ui2_window_did_resize), 'v@:@')
		macos.add_method(cls, 'windowWillClose:', voidptr(ui2_main_window_will_close), 'v@:@')
		macos.add_method(cls, 'applicationShouldHandleReopen:hasVisibleWindows:', voidptr(ui2_app_should_handle_reopen), 'B@:@B')
		macos.register_class_pair(cls)
	}
	if macos.get_class('UI2ButtonHandler') == unsafe { nil } {
		cls := macos.allocate_class_pair(macos.get_class('NSObject'), 'UI2ButtonHandler')
		macos.add_method(cls, 'handleTap:', voidptr(ui2_button_tap), 'v@:@')
		macos.add_method(cls, 'controlTextDidChange:', voidptr(ui2_control_text_changed), 'v@:@')
		macos.add_method(cls, 'control:textView:doCommandBySelector:', voidptr(ui2_control_do_command), 'B@:@@:')
		macos.add_method(cls, 'textDidChange:', voidptr(ui2_text_view_changed), 'v@:@')
		macos.add_method(cls, 'textView:doCommandBySelector:', voidptr(ui2_text_view_do_command), 'B@:@:')
		macos.add_method(cls, 'undoManagerForTextView:', voidptr(ui2_text_view_undo_manager), '@@:@')
		macos.add_method(cls, 'textView:clickedOnLink:atIndex:', voidptr(ui2_text_view_clicked_on_link), 'B@:@@Q')
		macos.add_method(cls, 'ui2BoundsChanged:', voidptr(ui2_bounds_changed), 'v@:@')
		macos.register_class_pair(cls)
	}
	if macos.get_class('UI2Window') == unsafe { nil } {
		cls := macos.allocate_class_pair(macos.get_class('NSWindow'), 'UI2Window')
		macos.add_method(cls, 'keyDown:', voidptr(ui2_window_key_down), 'v@:@')
		macos.add_method(cls, 'performKeyEquivalent:', voidptr(ui2_window_perform_key_equiv), 'B@:@')
		macos.register_class_pair(cls)
	}
	if macos.get_class('UI2MainDispatcher') == unsafe { nil } {
		cls := macos.allocate_class_pair(macos.get_class('NSObject'), 'UI2MainDispatcher')
		macos.add_method(cls, 'runCallback:', voidptr(ui2_dispatch_callback), 'v@:@')
		macos.register_class_pair(cls)
	}
}

fn align_value(a Align) int {
	return match a {
		.left { 0 }
		.center { 1 }
		.right { 2 }
	}
}

fn element_rect(r Rect) NativeRect {
	return native_rect(r.x, r.y, r.width, r.height)
}

fn reset_window_registrations() {
	mut st := state()
	st.views = map[string]NativeView{}
	st.view_keys = map[string]string{}
	st.label_places = map[string]LabelPlacement{}
	st.view_kinds = map[string]Kind{}
	st.text_area_direct = map[string]bool{}
	st.pointer_ids = map[u64]string{}
	st.hover_ids = map[u64]string{}
	st.pointer_clickable = map[u64]bool{}
	st.pointer_buttons = map[u64]bool{}
	st.pointer_draggable = map[u64]bool{}
	st.cursor_ids = map[u64]string{}
	st.control_ids = map[u64]string{}
	st.checkbox_controls = map[u64]bool{}
	st.toggle_groups = map[u64]string{}
	st.toggle_allow_no_selection = map[u64]bool{}
	st.toggle_ids = map[u64]string{}
	st.toggle_views = map[u64]NativeView{}
	st.slider_specs = map[u64]SliderSpec{}
	st.control_change_ids = map[u64]string{}
	st.textview_ids = map[u64]string{}
	st.textview_action_ids = map[u64]string{}
	st.scroll_ids = map[u64]string{}
}

fn render_root(declared Element) {
	root := apply_widget_animations(declared)
	validate_element_tree(root) or {
		eprintln('ui: ${err}')
		return
	}
	st := state()
	// Panels and settings share the control registry but have their own native
	// roots. A host refresh must leave their controls and editing state alone.
	has_embedded := embedded_panels().panels.len > 0 || 'ui-embedded-settings' in st.nodes
	if !has_embedded {
		reset_window_registrations()
	}
	native_set_box_background(st.root_view, root.box)
	mut active := map[string]bool{}
	render_children(st.root_view, root.children, '', mut active)
	if has_embedded {
		reconcile_embedded_registrations(root.children, mut active)
	}
	remove_stale_nodes(active)
	// Content can move under a pointer that stays put: a dialog that opens
	// under it needs its hover and its cursor without waiting for a move.
	native_update_hover()
	window := macos.msg_id(st.root_view, 'window')
	if st.hover_inside && !objc_is_nil(window) {
		// Drags do not update hover_window_point, so ask the window.
		native_update_cursor_after_render(darwin_msg_point(window,
			'mouseLocationOutsideOfEventStream'), macos.msg_u64(macos.get_class('NSEvent'),
			'pressedMouseButtons'))
	}
}

fn render_children(parent NativeView, children []Element, parent_key string, mut active map[string]bool) {
	mut previous := native_nil_view()
	for i, child in children {
		key := reconciliation_child_key(parent_key, i, child)
		native := render_element(parent, child, key, mut active)
		if child.kind == .screen {
			continue
		}
		native_place_subview(parent, native, previous)
		previous = native
	}
}

fn render_element(parent NativeView, source Element, key string, mut active map[string]bool) NativeView {
	el := embedded_button_image_element(source)
	active[key] = true
	mut st := state()
	visual_changed := embedded_native_visual_changed(mut st, key, el)
	if st.refresh_debug.active {
		st.refresh_debug.nodes_visited++
	}
	mut native := st.nodes[key] or { native_nil_view() }
	existing_kind := st.node_kinds[key] or { Kind.screen }
	existing_direct := st.node_text_direct[key] or { false }
	existing_interactive := st.node_interactive[key] or { false }
	existing_secure := st.node_secure[key] or { false }
	interactive := element_interactive(el)
	text_area_mode_changed := el.kind == .text_area && existing_kind == .text_area
		&& existing_direct != el.disable_scroll
	interactive_changed := (el.kind == .view || el.kind == .image) && existing_kind == el.kind
		&& existing_interactive != interactive
	label_boxed_changed := el.kind == .label && existing_kind == .label
		&& (st.node_label_boxed[key] or { false }) != label_needs_container(el)
	secure_changed := el.kind == .text_field && existing_kind == .text_field
		&& existing_secure != el.secure
	declared_text_changed := key !in st.node_declared_text || (st.node_declared_text[key] or { '' }) != el.text
	content_sig := text_area_content_signature(el)
	content_changed := key !in st.node_content_sig || (st.node_content_sig[key] or { TextAreaContent{} }) != content_sig
	if native_is_nil(native) || existing_kind != el.kind || text_area_mode_changed
		|| interactive_changed || secure_changed || label_boxed_changed {
		old_native := native
		mut create_el := el
		mut restore_editing := false
		mut restore_location := u64(0)
		mut restore_length := u64(0)
		if !native_is_nil(old_native) && existing_kind == .text_field && el.kind == .text_field {
			current := native_text(old_native)
			if !declared_text_changed {
				create_el = Element{
					...el
					text: current
				}
			}
			restore_editing = native_control_is_editing(old_native)
			selected := native_control_selected_range(old_native)
			restore_location = selected.location
			restore_length = selected.length
		} else if !native_is_nil(old_native) && existing_kind == .text_area
			&& el.kind == .text_area {
			old_tv := text_area_text_view(old_native, existing_direct)
			if !declared_text_changed {
				create_el = Element{
					...el
					text: macos.utf8_string(macos.msg_id(old_tv, 'string'))
				}
			}
			restore_editing = native_is_first_responder(old_tv)
			selected := native_text_view_selected_range(old_tv)
			restore_location = selected.location
			restore_length = selected.length
		}
		if !native_is_nil(old_native) {
			unregister_node(key, old_native, existing_kind, existing_direct)
			if !interactive_changed && existing_kind in [.view, .scroll] {
				forget_descendant_nodes(key)
			}
		}
		st.node_tooltips.delete(key)
		st.node_shortened.delete(key)
		create_started := if st.refresh_debug.active { time.sys_mono_now() } else { u64(0) }
		native = native_create_element(create_el)
		apply_embedded_text_font(native, create_el)
		if st.refresh_debug.active {
			st.refresh_debug.nodes_created++
			st.refresh_debug.native_create_ns += time.sys_mono_now() - create_started
		}
		st.nodes[key] = native
		st.node_kinds[key] = el.kind
		st.node_interactive[key] = interactive
		st.node_label_boxed[key] = label_needs_container(el)
		st.node_secure[key] = el.secure
		if el.kind == .text_area {
			st.node_text_direct[key] = el.disable_scroll
		} else {
			st.node_text_direct.delete(key)
		}
		if el.kind != .screen {
			native_add_subview(parent, native)
			if interactive_changed && !native_is_nil(old_native) {
				reparent_direct_children(key, native)
			}
			macos.release(native)
		}
		if !native_is_nil(old_native) {
			native_remove_from_superview(old_native)
		}
		if restore_editing {
			if el.kind == .text_field {
				native_restore_control_selection(native, restore_location, restore_length)
			} else if el.kind == .text_area {
				tv := text_area_text_view(native, el.disable_scroll)
				if native_focus(tv) {
					native_text_view_set_selected_range(tv, restore_location, restore_length)
				}
			}
		}
	} else {
		update_started := if st.refresh_debug.active { time.sys_mono_now() } else { u64(0) }
		if visual_changed {
			native_update_element(native, el, declared_text_changed, content_changed)
			apply_embedded_button_image(native, el)
		}
		if st.refresh_debug.active {
			elapsed := time.sys_mono_now() - update_started
			st.refresh_debug.nodes_updated++
			st.refresh_debug.native_update_ns += elapsed
			match el.kind {
				.label {
					st.refresh_debug.label_update_ns += elapsed
				}
				.view {
					st.refresh_debug.view_update_ns += elapsed
				}
				else {
					st.refresh_debug.other_update_ns += elapsed
				}
			}
		}
	}
	if el.kind != .screen {
		register_hover(native, el)
		border_box := if el.kind == .toggle_button && el.checked {
			el.toggle_down_box
		} else {
			el.box
		}
		native_set_box_borders(native, border_box)
		if el.kind == .view {
			native_set_view_shape(native, el)
		}
	}

	match el.kind {
		.screen {
			native = parent
			render_children(parent, el.children, key, mut active)
		}
		.view, .opengl {
			register_pointer(native, el)
			render_children(native, el.children, key, mut active)
		}
		.scroll {
			// Observe scroll position changes for virtualized lists
			clip := macos.msg_id(native, 'contentView')
			st.scroll_ids.delete(u64(voidptr(clip)))
			if el.id.len > 0 {
				st.scroll_ids[u64(voidptr(clip))] = el.id
				// Sizing the document below can move the clip view, and the scroll it
				// reports is read back by id, so the id has to lead to this view from
				// here, not only once the element is done: a scroll that changed its
				// id read back 0 for that first report.
				st.views[el.id] = native
				st.view_keys[el.id] = key
				st.view_kinds[el.id] = el.kind
			}
			if u64(voidptr(clip)) !in st.observed {
				st.observed[u64(voidptr(clip))] = true
				macos.msg_void_bool(clip, 'setPostsBoundsChangedNotifications:', true)
				native_observe_bounds(st.button_handler, clip)
			}
			doc_key := key + '/document'
			active[doc_key] = true
			mut doc := st.nodes[doc_key] or { native_nil_view() }
			if native_is_nil(doc) {
				doc = native_new_flipped_view(native_rect(0, 0, el.frame.width, el.frame.height),
					el.box)
				st.nodes[doc_key] = doc
				st.node_kinds[doc_key] = .view
				native_size_scroll_document(native, doc, el)
				native_set_document_view(native, doc)
				macos.release(doc)
			} else {
				native_set_box_background(doc, el.box)
			}
			// Attaching a document lays the scrollers out, so what shows of a new one is
			// only settled from here.
			native_size_scroll_document(native, doc, el)
			render_children(doc, el.children, doc_key, mut active)
		}
		.button {
			register_button(native, element_action_id(el))
		}
		.checkbox {
			register_checkbox(native, element_action_id(el))
		}
		.switch_control {
			register_checkbox(native, element_action_id(el))
		}
		.toggle_button {
			register_toggle_button(native, el)
		}
		.dropdown {
			register_action_control(native, element_action_id(el))
		}
		.slider {
			register_slider(native, el)
		}
		.text_field {
			macos.msg_void_bool(native, 'setUsesSingleLineMode:', true)
			macos.msg_void_bool(macos.msg_id(native, 'cell'), 'setScrollable:', true)
			macos.msg_void_bool(native, 'setEditable:', el.enabled && !el.readonly)
			macos.msg_void_bool(native, 'setSelectable:', true)
			register_control(native, element_action_id(el), el.submit_id, el.emit_change)
		}
		.text_area {
			tv := text_area_text_view(native, el.disable_scroll)
			st.textview_ids.delete(u64(voidptr(tv)))
			st.textview_action_ids.delete(u64(voidptr(tv)))
			if el.id.len > 0 {
				st.textview_ids[u64(voidptr(tv))] = el.id
				st.text_area_direct[el.id] = el.disable_scroll
			}
			if element_action_id(el).len > 0 {
				st.textview_action_ids[u64(voidptr(tv))] = element_action_id(el)
			}
		}
		.label {
			// Labels are updated by native_update_element.
		}
		.image {
			register_pointer(native, el)
		}
	}

	if el.kind != .dropdown && el.enabled {
		reconcile_menu(key, native, el.menu)
	} else if el.kind != .dropdown {
		clear_menu(key, native)
	}
	if el.kind != .screen {
		tooltip := native_hover_text(key, native, el)
		previous_tooltip := st.node_tooltips[key] or { '' }
		if previous_tooltip != tooltip {
			macos.msg_void1(native, 'setToolTip:', macos.nsstring(tooltip))
			if st.refresh_debug.active {
				st.refresh_debug.tooltips_set++
			}
		}
		if tooltip.len > 0 {
			st.node_tooltips[key] = tooltip
		} else {
			// Do not cache the default empty value. Apart from avoiding a map entry
			// per node, this keeps newly-created views from installing thousands of
			// empty AppKit tooltip tracking areas during virtual-list refreshes.
			st.node_tooltips.delete(key)
		}
	}

	if el.id.len > 0 {
		st.views[el.id] = native
		st.view_keys[el.id] = key
		st.view_kinds[el.id] = el.kind
		if el.kind == .label {
			st.label_places[el.id] = LabelPlacement{
				frame:  element_rect(el.frame)
				lines:  el.text_style.lines
				valign: el.text_style.valign
				boxed:  label_needs_container(el)
			}
		}
		if el.kind == .scroll {
			// The element exists now, so a position asked for before it did can finally
			// be taken up.
			apply_scroll_offset(mut st, el.id)
		}
	}
	st.node_declared_text[key] = el.text
	if content_changed {
		// The runs belong to the app, which may refill the same buffer next time.
		st.node_content_sig[key] = TextAreaContent{
			...content_sig
			runs: content_sig.runs.clone()
		}
	}
	apply_common_native_state(native, el)
	apply_embedded_vector_path(native, el)
	apply_embedded_button_image(native, el)
	return native
}

fn menu_signature(entries []MenuEntry) string {
	mut signature := ''
	for entry in entries {
		signature += '${entry.id.len}:${entry.id}${entry.title.len}:${entry.title};'
	}
	return signature
}

fn clear_menu(key string, native NativeView) {
	mut st := state()
	for pointer in st.node_menu_items[key] or { []u64{} } {
		st.control_ids.delete(pointer)
	}
	st.node_menu_items.delete(key)
	st.node_menu_sig.delete(key)
	macos.msg_void1(native, 'setMenu:', native_nil_view())
}

fn reconcile_menu(key string, native NativeView, entries []MenuEntry) {
	signature := menu_signature(entries)
	mut st := state()
	if (st.node_menu_sig[key] or { '' }) == signature {
		pointers := st.node_menu_items[key] or { []u64{} }
		for index, pointer in pointers {
			if index < entries.len {
				st.control_ids[pointer] = entries[index].id
			}
		}
		return
	}
	clear_menu(key, native)
	if entries.len == 0 {
		return
	}
	attach_menu(key, native, entries, signature)
}

// attach_menu uses sender-pointer bindings, so a retained old item can never
// dispatch through a refresh-local positional tag.
fn attach_menu(key string, native NativeView, entries []MenuEntry, signature string) {
	mut st := state()
	menu := macos.msg_id(macos.alloc('NSMenu'), 'init')
	mut pointers := []u64{cap: entries.len}
	for e in entries {
		item := macos.msg_id3(macos.alloc('NSMenuItem'), 'initWithTitle:action:keyEquivalent:', macos.nsstring(e.title), macos.Id(voidptr(macos.sel('handleTap:'))), macos.nsstring(''))
		macos.msg_void1(item, 'setTarget:', st.button_handler)
		pointer := u64(voidptr(item))
		st.control_ids[pointer] = e.id
		pointers << pointer
		macos.msg_void1(menu, 'addItem:', item)
		macos.release(item)
	}
	macos.msg_void1(native, 'setMenu:', menu)
	macos.release(menu)
	st.node_menu_items[key] = pointers
	st.node_menu_sig[key] = signature
}

fn native_create_element(el Element) NativeView {
	return match el.kind {
		.screen {
			native_nil_view()
		}
		.view, .opengl {
			native_new_view(element_rect(el.frame), el.box, element_interactive(el))
		}
		.scroll {
			native_new_scroll(element_rect(el.frame), el.box, el.persistent_scrollbars,
				el.scroll_mode, el.disable_scroll)
		}
		.label {
			native_new_label(element_rect(el.frame), el.text, el.text_style.color, el.text_style.size, el.text_style.font_family, el.text_style.bold, el.text_style.italic, el.text_style.underline, align_value(el.text_style.align), el.text_style.lines, el.text_style.valign, label_needs_container(el))
		}
		.image {
			native_new_image(element_rect(el.frame), el.image_path, el.rotation, el.text_style.color)
		}
		.button {
			native_new_button(element_rect(el.frame), el.text, el.box, el.text_style.color, el.text_style.size, el.text_style.bold, el.text_style.italic, el.text_style.underline, el.text_style.lines, el.image_path, el.native_style)
		}
		.checkbox {
			native_new_checkbox(el)
		}
		.switch_control {
			native_new_switch_control(el)
		}
		.toggle_button {
			native_new_toggle_button(el)
		}
		.dropdown {
			native_new_dropdown(el)
		}
		.text_field {
			native_new_text_field(el)
		}
		.text_area {
			native_new_text_area(el)
		}
		.slider {
			native_new_slider(el)
		}
	}
}

fn native_update_element(native NativeView, el Element, declared_text_changed bool, content_changed bool) {
	match el.kind {
		.screen {}
		.view, .opengl {
			native_set_frame(native, element_rect(el.frame))
			native_set_box_background(native, el.box)
			native_set_box_corners(native, el.box)
		}
		.scroll {
			native_set_frame(native, element_rect(el.frame))
			native_set_scroll_background(native, el.box)
			native_set_scroll_axes(native, el.scroll_mode, el.disable_scroll)
			native_set_scrollbar_mode(native, el.persistent_scrollbars)
			native_match_scroll_appearance(native, el.box)
		}
		.label {
			native_update_label(native, element_rect(el.frame), el.text, el.text_style.color, el.text_style.size, el.text_style.font_family, el.text_style.bold, el.text_style.italic, el.text_style.underline, align_value(el.text_style.align), el.text_style.lines, el.text_style.valign, label_needs_container(el))
			apply_embedded_text_font(native, el)
		}
		.image {
			native_update_image(native, element_rect(el.frame), el.image_path, el.rotation,
				el.text_style.color)
		}
		.button {
			native_update_button(native, element_rect(el.frame), el.text, el.box, el.text_style.color, el.text_style.size, el.text_style.bold, el.text_style.italic, el.text_style.underline, el.text_style.lines, el.image_path, el.native_style)
			apply_embedded_text_font(native, el)
		}
		.checkbox {
			native_update_checkbox(native, el)
		}
		.switch_control {
			native_update_switch_control(native, el)
		}
		.toggle_button {
			native_update_toggle_button(native, el)
		}
		.dropdown {
			native_update_dropdown(native, el)
		}
		.text_field {
			native_update_text_field(native, element_rect(el.frame), el.placeholder, el.text,
				el.box, el.text_style.color, el.text_style.size,
				declared_text_changed, el.readonly, el.enabled, el.text_style.align, el.padding_left)
		}
		.text_area {
			native_update_text_area(native, el, declared_text_changed, content_changed)
		}
		.slider {
			native_update_slider(native, el)
		}
	}
}

fn element_interactive(el Element) bool {
	return el.clickable || (el.kind == .view && el.button_behavior) || el.draggable
		|| el.cursor.len > 0
}

fn register_pointer(native NativeView, el Element) {
	mut st := state()
	key := u64(voidptr(native))
	st.pointer_ids.delete(key)
	st.pointer_clickable.delete(key)
	st.pointer_buttons.delete(key)
	st.pointer_draggable.delete(key)
	st.cursor_ids.delete(key)
	if el.enabled && !el.hidden && element_action_id(el).len > 0
		&& (el.clickable || (el.kind == .view && el.button_behavior) || el.draggable) {
		st.pointer_ids[key] = element_action_id(el)
		st.pointer_clickable[key] = el.clickable
		st.pointer_buttons[key] = el.kind == .view && el.button_behavior
		st.pointer_draggable[key] = el.draggable
	}
	if el.cursor.len > 0 {
		st.cursor_ids[key] = el.cursor
	}
	if element_interactive(el) {
		native_invalidate_cursor_rects(native)
	}
}

fn register_hover(native NativeView, el Element) {
	mut st := state()
	st.hover_ids.delete(u64(voidptr(native)))
	if el.hoverable && !el.hidden && element_action_id(el).len > 0 {
		st.hover_ids[u64(voidptr(native))] = element_action_id(el)
	}
}

@[export: 'ui2_root_mouse_moved']
fn ui2_root_mouse_moved(self voidptr, _cmd voidptr, event voidptr) {
	previous := enter_view(self)
	defer { leave_state(previous) }
	mut st := state()
	if NativeView(self) != st.root_view {
		return
	}
	st.hover_window_point = darwin_msg_point(event, 'locationInWindow')
	st.hover_root_point = native_event_point(st.root_view, event)
	st.hover_inside = true
	native_update_hover()
	native_update_cursor(st.hover_window_point)
}

@[export: 'ui2_root_mouse_exited']
fn ui2_root_mouse_exited(self voidptr, _cmd voidptr, event voidptr) {
	previous := enter_view(self)
	defer { leave_state(previous) }
	mut st := state()
	if NativeView(self) != st.root_view {
		return
	}
	st.hover_root_point = native_event_point(st.root_view, event)
	st.hover_inside = false
	native_update_hover()
}

// native_hovered_chain returns the hoverable elements at a window point, outermost
// first: the topmost view there and its superviews, as CSS :hover counts them.
// hitTest: skips hidden views and the parts of a scroll view's content clipped away.
fn native_hovered_chain(window_point DarwinPoint) []string {
	st := state()
	if st.hover_ids.len == 0 || native_is_nil(st.root_view) {
		return []string{}
	}
	// hitTest: takes a point in the receiver's superview, which for the window's
	// content view shares the window's coordinates.
	superview := macos.msg_id(st.root_view, 'superview')
	point := if objc_is_nil(superview) {
		window_point
	} else {
		darwin_msg_point_point_id(superview, 'convertPoint:fromView:', window_point, objc_nil())
	}
	mut hit_view := NativeView(C.ui2_macos_msg_id_point(st.root_view, macos.sel('hitTest:'), point.x,
		point.y))
	mut inner_first := []string{}
	for !native_is_nil(hit_view) {
		if action := st.hover_ids[u64(voidptr(hit_view))] {
			inner_first << action
		}
		if hit_view == st.root_view {
			break
		}
		hit_view = NativeView(macos.msg_id(hit_view, 'superview'))
	}
	return inner_first.reverse()
}

// native_update_cursor_after_render updates the cursor for content that moved
// under the pointer. While a button is held the cursor belongs to the drag or
// the window resize in progress, whatever view the pointer is over.
fn native_update_cursor_after_render(window_point DarwinPoint, pressed_buttons u64) {
	if pressed_buttons == 0 {
		native_update_cursor(window_point)
	}
}

// native_update_cursor sets the cursor from the topmost view under the
// pointer: its own cursor, or the nearest enclosing one's; AppKit's own
// for text that can be edited or selected; the arrow anywhere else. Cursor
// rectangles alone are not enough: where views overlap, as a dialog over
// an editor does, AppKit may pick the rectangle of a view underneath (the
// editor's I-beam over the dialog's buttons), or a new one only once the
// rectangles are rebuilt.
fn native_update_cursor(window_point DarwinPoint) {
	st := state()
	if native_is_nil(st.root_view) {
		return
	}
	superview := macos.msg_id(st.root_view, 'superview')
	point := if objc_is_nil(superview) {
		window_point
	} else {
		darwin_msg_point_point_id(superview, 'convertPoint:fromView:', window_point, objc_nil())
	}
	mut view := NativeView(C.ui2_macos_msg_id_point(st.root_view, macos.sel('hitTest:'), point.x,
		point.y))
	if native_is_nil(view) {
		return // outside the root, where the cursor is not ui's to set
	}
	name := native_cursor_for_view(view)
	if name.len > 0 {
		macos.msg_void(native_cursor(name), 'set')
	}
}

// native_cursor_for_view is the cursor for the pointer over `view`: the
// cursor of the view or the nearest one enclosing it that names one, '' for
// text that can be edited or selected (AppKit shows its I-beam) and for a
// view an embedder put in the window, as a webview, which sets its own, and
// the arrow otherwise.
fn native_cursor_for_view(start NativeView) string {
	st := state()
	text_view := macos.get_class('NSTextView')
	text_field := macos.get_class('NSTextField')
	mut view := start
	mut top := native_nil_view() // the root's direct child that holds `start`
	for !native_is_nil(view) {
		if name := st.cursor_ids[u64(voidptr(view))] {
			if name.len > 0 {
				return name
			}
		}
		if darwin_msg_bool_id(view, 'isKindOfClass:', text_view) {
			return ''
		}
		if darwin_msg_bool_id(view, 'isKindOfClass:', text_field)
			&& (macos.msg_bool(view, 'isEditable') || macos.msg_bool(view, 'isSelectable')) {
			return ''
		}
		if view == st.root_view {
			if !native_is_nil(top) && !native_is_node(top) {
				return ''
			}
			break
		}
		top = view
		view = NativeView(macos.msg_id(view, 'superview'))
	}
	return 'arrow'
}

// native_is_node reports whether `view` was created for an element.
fn native_is_node(view NativeView) bool {
	for _, native in state().nodes {
		if native == view {
			return true
		}
	}
	return false
}

fn native_update_hover() {
	mut st := state()
	current := if st.hover_inside { native_hovered_chain(st.hover_window_point) } else { []string{} }
	left, entered := hover_transitions(st.hovered, current)
	st.hovered = current
	if voidptr(st.event_handler) == unsafe { nil } {
		return
	}
	handler := st.event_handler
	point := st.hover_root_point
	for action in left {
		handler('pointer:leave:${action}:${point.x}:${point.y}')
	}
	for action in entered {
		handler('pointer:enter:${action}:${point.x}:${point.y}')
	}
}

fn register_button(native NativeView, id string) {
	mut st := state()
	pointer := u64(voidptr(native))
	st.control_ids[pointer] = id
	st.checkbox_controls.delete(pointer)
	native_set_button_target(native, st.button_handler)
	native_set_associated_object(native, assoc_handler_key(), st.button_handler)
}

fn register_checkbox(native NativeView, id string) {
	mut st := state()
	pointer := u64(voidptr(native))
	st.control_ids[pointer] = id
	st.checkbox_controls[pointer] = true
	native_set_button_target(native, st.button_handler)
	native_set_associated_object(native, assoc_handler_key(), st.button_handler)
}

fn register_toggle_button(native NativeView, el Element) {
	register_checkbox(native, element_action_id(el))
	mut st := state()
	pointer := u64(voidptr(native))
	st.toggle_groups[pointer] = el.toggle_group
	st.toggle_allow_no_selection[pointer] = el.toggle_allow_no_selection
	st.toggle_ids[pointer] = el.id
	st.toggle_views[pointer] = native
	if macos.msg_i64(native, 'state') != 0 {
		release_macos_toggle_group(pointer)
	}
}

fn release_macos_toggle_group(pointer u64) {
	st := state()
	group := st.toggle_groups[pointer] or { return }
	if group.len == 0 {
		return
	}
	for member_pointer, member_group in st.toggle_groups {
		if member_pointer == pointer || member_group != group {
			continue
		}
		native := st.toggle_views[member_pointer] or { continue }
		macos.msg_void_i64(native, 'setState:', i64(0))
	}
}

fn commit_macos_toggle_button(pointer u64, native NativeView) {
	st := state()
	group := st.toggle_groups[pointer] or { return }
	if group.len == 0 {
		return
	}
	if macos.msg_i64(native, 'state') != 0 {
		release_macos_toggle_group(pointer)
	} else if !(st.toggle_allow_no_selection[pointer] or { true }) {
		macos.msg_void_i64(native, 'setState:', i64(1))
	}
}

fn register_action_control(native NativeView, id string) {
	mut st := state()
	pointer := u64(voidptr(native))
	st.control_ids[pointer] = id
	native_set_control_target(native, st.button_handler)
	native_set_associated_object(native, assoc_handler_key(), st.button_handler)
}

fn register_slider(native NativeView, el Element) {
	mut st := state()
	pointer := u64(voidptr(native))
	st.slider_specs[pointer] = slider_spec(el)
	register_action_control(native, element_action_id(el))
}

fn register_control(native NativeView, id string, submit_id string, emit_change bool) {
	mut st := state()
	pointer := u64(voidptr(native))
	st.control_ids.delete(pointer)
	st.control_change_ids.delete(pointer)
	native_set_associated_object(native, assoc_handler_key(), native_nil_view())
	if submit_id.len > 0 {
		st.control_ids[pointer] = submit_id
	}
	if emit_change {
		st.control_change_ids[pointer] = id
	}
	if submit_id.len > 0 {
		native_set_control_target(native, st.button_handler)
	} else {
		native_clear_control_target(native)
	}
	if emit_change {
		// Delegate delivers controlTextDidChange: for per-keystroke events.
		macos.msg_void1(native, 'setDelegate:', st.button_handler)
	} else {
		macos.msg_void1(native, 'setDelegate:', native_nil_view())
	}
	if emit_change || submit_id.len > 0 {
		native_set_associated_object(native, assoc_handler_key(), st.button_handler)
	} else {
		native_set_associated_object(native, assoc_handler_key(), native_nil_view())
	}
}

fn unregister_node(key string, native NativeView, kind Kind, text_direct bool) {
	mut st := state()
	pointer := u64(voidptr(native))
	if st.pointer_button_down == pointer {
		st.pointer_button_down = 0
		st.pointer_button_moved = false
		st.pointer_button_id = ''
	}
	st.pointer_ids.delete(pointer)
	st.hover_ids.delete(pointer)
	st.image_symbols.delete(pointer)
	st.pointer_clickable.delete(pointer)
	st.pointer_buttons.delete(pointer)
	st.pointer_draggable.delete(pointer)
	st.cursor_ids.delete(pointer)
	st.control_ids.delete(pointer)
	st.checkbox_controls.delete(pointer)
	st.toggle_groups.delete(pointer)
	st.toggle_allow_no_selection.delete(pointer)
	st.toggle_ids.delete(pointer)
	st.toggle_views.delete(pointer)
	st.slider_specs.delete(pointer)
	st.control_change_ids.delete(pointer)
	if kind == .text_field {
		native_clear_control_target(native)
		macos.msg_void1(native, 'setDelegate:', native_nil_view())
	}
	if kind == .text_area {
		tv := text_area_text_view(native, text_direct)
		if !native_is_nil(tv) {
			st.textview_ids.delete(u64(voidptr(tv)))
			st.textview_action_ids.delete(u64(voidptr(tv)))
			macos.msg_void1(tv, 'setDelegate:', native_nil_view())
			// Its undo history goes with it: left on a shared undo stack, the
			// typing it recorded pointed at a freed view, and Cmd+Z crashed.
			if um := st.undo_managers[u64(voidptr(tv))] {
				macos.msg_void(macos.Id(um), 'removeAllActions')
				macos.release(macos.Id(um))
				st.undo_managers.delete(u64(voidptr(tv)))
			}
		}
	}
	if kind == .scroll {
		st.scroll_forwarding.delete(u64(voidptr(native)))
		st.scroll_modes.delete(u64(voidptr(native)))
		clip := macos.msg_id(native, 'contentView')
		clip_pointer := u64(voidptr(clip))
		st.scroll_ids.delete(clip_pointer)
		if clip_pointer in st.observed {
			native_unobserve_bounds(st.button_handler, clip)
			st.observed.delete(clip_pointer)
		}
	}
	clear_menu(key, native)
}

fn reparent_direct_children(key string, new_parent NativeView) {
	st := state()
	prefix := key + '/'
	for child_key_, child in st.nodes {
		if !child_key_.starts_with(prefix) {
			continue
		}
		remainder := child_key_[prefix.len..]
		if !remainder.contains('/') {
			native_add_subview(new_parent, child)
		}
	}
}

fn forget_descendant_nodes(key string) {
	mut st := state()
	prefix := key + '/'
	mut descendants := []string{}
	for child_key_, _ in st.nodes {
		if child_key_.starts_with(prefix) {
			descendants << child_key_
		}
	}
	for child_key_ in descendants {
		child := st.nodes[child_key_] or { continue }
		unregister_node(child_key_, child, st.node_kinds[child_key_] or { Kind.view }, st.node_text_direct[child_key_] or { false })
		st.nodes.delete(child_key_)
		st.node_kinds.delete(child_key_)
		st.node_text_direct.delete(child_key_)
		st.node_interactive.delete(child_key_)
		st.node_label_boxed.delete(child_key_)
		st.node_secure.delete(child_key_)
		st.node_declared_text.delete(child_key_)
		st.node_content_sig.delete(child_key_)
		st.node_tooltips.delete(child_key_)
		st.node_shortened.delete(child_key_)
	}
}

fn native_is_first_responder(view NativeView) bool {
	st := state()
	if native_is_nil(st.window) || native_is_nil(view) {
		return false
	}
	return macos.msg_id(st.window, 'firstResponder') == view
}

// TextAreaContent is what a text area's styling was last rendered from.
// Comparing it field by field is cheap; formatting it into a string, as was
// done before, took ~100 ms per refresh for a syntax-coloured file with a
// couple of thousand runs.
struct TextAreaContent {
	style TextStyle
	runs  []TextRun
}

fn text_area_content_signature(el Element) TextAreaContent {
	if el.kind != .text_area {
		return TextAreaContent{}
	}
	return TextAreaContent{
		style: el.text_style
		runs:  el.text_runs
	}
}

fn apply_common_native_state(native NativeView, el Element) {
	if native_is_nil(native) || el.kind == .screen {
		return
	}
	macos.msg_void1(native, 'setIdentifier:', macos.nsstring(el.id))
	native_apply_common_view_state(native, el.hidden, el.enabled, el.accessibility_role, el.accessibility_label, el.accessibility_value)
}

fn remove_stale_nodes(active map[string]bool) {
	mut st := state()
	mut stale := []string{}
	mut stale_set := map[string]bool{}
	for key, _ in st.nodes {
		if key !in active {
			stale << key
			stale_set[key] = true
		}
	}
	for key in stale {
		native := st.nodes[key] or { continue }
		kind := st.node_kinds[key] or { Kind.view }
		direct := st.node_text_direct[key] or { false }
		unregister_node(key, native, kind, direct)
	}
	for key in stale {
		native := st.nodes[key] or { continue }
		if !node_has_ancestor_in_set(key, stale_set) {
			// Removing a native parent already removes its whole subtree. Avoid
			// making the same AppKit call again for every stale descendant.
			native_remove_from_superview(native)
		}
	}
	for key in stale {
		st.nodes.delete(key)
		st.node_visual_inputs.delete(key)
		st.node_kinds.delete(key)
		st.node_text_direct.delete(key)
		st.node_interactive.delete(key)
		st.node_label_boxed.delete(key)
		st.node_secure.delete(key)
		st.node_declared_text.delete(key)
		st.node_content_sig.delete(key)
		st.node_tooltips.delete(key)
		st.node_shortened.delete(key)
	}
}

fn clear_subtree_registrations(root_key string) []string {
	mut st := state()
	prefix := root_key + '/'
	for key, native in st.nodes {
		if key == root_key || key.starts_with(prefix) {
			unregister_node(key, native, st.node_kinds[key] or { Kind.view }, st.node_text_direct[key] or { false })
		}
	}
	mut ids := []string{}
	for id, key in st.view_keys {
		if key == root_key || key.starts_with(prefix) {
			ids << id
		}
	}
	for id in ids {
		st.views.delete(id)
		st.view_keys.delete(id)
		st.view_kinds.delete(id)
		st.text_area_direct.delete(id)
		st.label_places.delete(id)
	}
	return ids
}

fn remove_stale_nodes_below(root_key string, active map[string]bool) {
	mut st := state()
	prefix := root_key + '/'
	mut stale := []string{}
	mut stale_set := map[string]bool{}
	for key, _ in st.nodes {
		if key.starts_with(prefix) && key !in active {
			stale << key
			stale_set[key] = true
		}
	}
	for key in stale {
		native := st.nodes[key] or { continue }
		kind := st.node_kinds[key] or { Kind.view }
		direct := st.node_text_direct[key] or { false }
		unregister_node(key, native, kind, direct)
	}
	for key in stale {
		native := st.nodes[key] or { continue }
		if !node_has_ancestor_in_set(key, stale_set) {
			native_remove_from_superview(native)
		}
	}
	for key in stale {
		st.nodes.delete(key)
		st.node_visual_inputs.delete(key)
		st.node_kinds.delete(key)
		st.node_text_direct.delete(key)
		st.node_interactive.delete(key)
		st.node_label_boxed.delete(key)
		st.node_secure.delete(key)
		st.node_declared_text.delete(key)
		st.node_content_sig.delete(key)
		st.node_tooltips.delete(key)
		st.node_shortened.delete(key)
	}
}

fn node_has_ancestor_in_set(key string, keys map[string]bool) bool {
	mut ancestor := key
	for {
		slash := ancestor.last_index('/') or { return false }
		ancestor = ancestor[..slash]
		if ancestor in keys {
			return true
		}
	}
	return false
}

fn content_height(children []Element) f64 {
	mut h := f64(0)
	for child in children {
		bottom := child.frame.y + child.frame.height
		if bottom > h {
			h = bottom
		}
	}
	return h
}

// native_size_scroll_document gives a Scroll element's document the size its content
// and what shows of it call for. The mask goes on first: sizing the document can bring
// a scroller in or take one away, which changes what shows, and a side held to that
// has to follow it rather than keep the length measured a moment earlier.
fn native_size_scroll_document(scroll NativeView, doc NativeView, el Element) {
	shown := macos.msg_rect(macos.msg_id(scroll, 'contentView'), 'bounds')
	document := scroll_document_size(el, shown.width, shown.height)
	macos.msg_void_u64(doc, 'setAutoresizingMask:', document.autoresizing_mask())
	native_set_frame(doc, native_rect(0, 0, document.width, document.height))
}

// ScrollDocument is the size of the view a Scroll element scrolls over, and which of
// its sides are as long as what shows rather than as long as the content.
struct ScrollDocument {
	width          f64
	height         f64
	follows_width  bool
	follows_height bool
}

fn (document ScrollDocument) autoresizing_mask() u64 {
	mut mask := u64(0)
	if document.follows_width {
		mask |= ns_view_width_sizable
	}
	if document.follows_height {
		mask |= ns_view_height_sizable
	}
	return mask
}

// scroll_document_size sizes the view a Scroll element scrolls over. An axis its mode
// scrolls covers the content and is never shorter than what shows; one it leaves out
// is held to what shows, so there is nothing along it to scroll to. What shows is
// measured from the scroll view rather than taken from the frame, because a scroller
// that takes room of its own makes it less, and a document sized to the frame would
// then have a range the width of that scroller: one a wheel could push the element
// into along an axis it is not meant to scroll.
fn scroll_document_size(el Element, visible_width f64, visible_height f64) ScrollDocument {
	shown_width := if visible_width > 0 { visible_width } else { el.frame.width }
	shown_height := if visible_height > 0 { visible_height } else { el.frame.height }
	scrolls_x := el.scroll_mode != .vertical_only
	scrolls_y := el.scroll_mode != .horizontal_only
	content_width := if scrolls_x { scroll_content_width(el.children) } else { 0.0 }
	fits_across := content_width <= shown_width
	return ScrollDocument{
		width:          if fits_across { shown_width } else { content_width }
		height:         if scrolls_y { content_height(el.children) + 16 } else { shown_height }
		follows_width:  fits_across
		follows_height: !scrolls_y
	}
}

fn assoc_handler_key() voidptr {
	return voidptr(macos.sel('ui2_button_handler_assoc'))
}

fn native_border_key(side string) voidptr {
	return voidptr(macos.sel('ui2_border_${side}_assoc'))
}

fn native_rect(x f64, y f64, width f64, height f64) NativeRect {
	return NativeRect{
		x: x
		y: y
		width: width
		height: height
	}
}

fn appkit_rect(r NativeRect) macos.Rect {
	return macos.rect(r.x, r.y, r.width, r.height)
}

fn native_nil_view() NativeView {
	return NativeView(unsafe { nil })
}

fn native_is_nil(v NativeView) bool {
	return voidptr(v) == unsafe { nil }
}

fn native_color(hex u32) macos.Id {
	return native_color_from_hex(hex)
}

fn native_run_app() {
	macos.msg_void(native_current_app(), 'run')
}

fn native_current_app() macos.Id {
	return macos.msg_id(macos.get_class('NSApplication'), 'sharedApplication')
}

fn native_activate() {
	macos.msg_void_bool(native_current_app(), 'activateIgnoringOtherApps:', true)
}

fn native_set_delegate(delegate NativeView) {
	macos.msg_void1(native_current_app(), 'setDelegate:', delegate)
}

fn native_new_window(frame NativeRect, title string) NativeView {
	style := ns_window_style_titled | ns_window_style_closable | ns_window_style_miniaturizable | ns_window_style_resizable
	window := darwin_msg_id_rect_u64_u64_bool(macos.alloc('UI2Window'), 'initWithContentRect:styleMask:backing:defer:', appkit_rect(frame), style, ns_backing_store_buffered, false)
	macos.msg_void1(window, 'setTitle:', macos.nsstring(title))
	macos.msg_void_bool(window, 'setReleasedWhenClosed:', false)
	return window
}

fn native_make_key_and_order_front(window NativeView) {
	macos.msg_void1(window, 'makeKeyAndOrderFront:', native_nil_view())
}

fn native_set_content_view(window NativeView, view NativeView) {
	macos.msg_void1(window, 'setContentView:', view)
}

fn native_set_content_min_size(window NativeView, width f64, height f64) {
	darwin_msg_void_point(window, 'setContentMinSize:', darwin_point(width, height))
}

fn native_bounds(view NativeView) NativeRect {
	b := macos.msg_rect(view, 'bounds')
	return native_rect(b.x, b.y, b.width, b.height)
}

fn native_add_subview(parent NativeView, child NativeView) {
	macos.msg_void1(parent, 'addSubview:', child)
}

fn native_place_subview(parent NativeView, child NativeView, previous NativeView) {
	if native_is_nil(parent) || native_is_nil(child) {
		return
	}
	objc_place_subview(parent, child, previous)
}

fn native_remove_from_superview(view NativeView) {
	if native_is_nil(view) {
		return
	}
	macos.msg_void(view, 'removeFromSuperview')
}

fn native_invalidate_cursor_rects(view NativeView) {
	if native_is_nil(view) {
		return
	}
	objc_invalidate_cursor_rects(view)
}

fn native_new_object(class_name string) NativeView {
	return macos.msg_id(macos.alloc(class_name), 'init')
}

// native_set_view_shape draws a view's path (see `shape`) with a CAShapeLayer
// beneath its children, above a gradient fill, and takes the layer away again
// when the view stops drawing one.
fn native_set_view_shape(view NativeView, el Element) {
	key := voidptr(macos.sel('ui2_shape_assoc'))
	mut layer := NativeView(macos.get_associated_object(view, key))
	if !element_has_shape(el) {
		if !native_is_nil(layer) {
			macos.msg_void(layer, 'removeFromSuperlayer')
			native_set_associated_object(view, key, NativeView(objc_nil()))
		}
		return
	}
	macos.msg_void_bool(view, 'setWantsLayer:', true)
	parent := macos.msg_id(view, 'layer')
	if native_is_nil(layer) {
		layer = macos.msg_id(macos.alloc('CAShapeLayer'), 'init')
		native_set_associated_object(view, key, layer)
		macos.release(layer)
		macos.msg_void_f64(layer, 'setZPosition:', -999)
		// What falls outside the frame is clipped, as in the custom renderer.
		macos.msg_void_bool(layer, 'setMasksToBounds:', true)
	}
	if macos.msg_id(layer, 'superlayer') != parent {
		macos.msg_void1(parent, 'addSublayer:', layer)
	}
	transaction := macos.Id(macos.get_class('CATransaction'))
	macos.msg_void(transaction, 'begin')
	macos.msg_void_bool(transaction, 'setDisableActions:', true)
	macos.msg_void_rect(layer, 'setFrame:', macos.msg_rect(view, 'bounds'))
	mut commands := []f64{cap: el.path.len * 7}
	for cmd in el.path {
		commands << f64(int(cmd.verb))
		commands << cmd.x
		commands << cmd.y
		commands << cmd.cx1
		commands << cmd.cy1
		commands << cmd.cx2
		commands << cmd.cy2
	}
	C.ui2_macos_set_shape_path(layer, commands.data, el.path.len)
	style := el.shape_style
	fill := if hex := style.fill {
		native_cg_color(hex, style.fill_opacity)
	} else {
		objc_nil()
	}
	macos.msg_void1(layer, 'setFillColor:', fill)
	stroke := if hex := style.stroke {
		native_cg_color(hex, if style.stroke_width > 0 { style.stroke_opacity } else { 0.0 })
	} else {
		objc_nil()
	}
	macos.msg_void1(layer, 'setStrokeColor:', stroke)
	macos.msg_void_f64(layer, 'setLineWidth:', style.stroke_width)
	macos.msg_void1(layer, 'setLineJoin:', macos.nsstring(match style.line_join {
		.round { 'round' }
		.miter { 'miter' }
		.bevel { 'bevel' }
	}))
	macos.msg_void1(layer, 'setLineCap:', macos.nsstring(match style.line_cap {
		.round { 'round' }
		.butt { 'butt' }
		.square { 'square' }
	}))
	macos.msg_void1(layer, 'setFillRule:', macos.nsstring(if style.fill_rule == .even_odd {
		'even-odd'
	} else {
		'non-zero'
	}))
	macos.msg_void(transaction, 'commit')
}

fn native_cg_color(hex u32, opacity f64) macos.Id {
	color := macos.msg_id_f64(native_color(hex), 'colorWithAlphaComponent:', unit_clamp(opacity))
	return macos.msg_id(color, 'CGColor')
}

fn native_set_associated_object(obj NativeView, key voidptr, value NativeView) {
	macos.set_associated_object(obj, key, value, macos.assoc_retain_nonatomic)
}

fn native_new_flipped_view(frame NativeRect, box BoxStyle) NativeView {
	native := macos.msg_id_rect(macos.alloc('UI2FlippedView'), 'initWithFrame:', appkit_rect(frame))
	native_set_box_background(native, box)
	return native
}

fn native_new_view(frame NativeRect, box BoxStyle, interactive bool) NativeView {
	class_name := if interactive {
		'UI2PointerView'
	} else if macos.get_class('UI2PointerChildView') == unsafe { nil } {
		'UI2FlippedView'
	} else {
		'UI2PointerChildView'
	}
	native := macos.msg_id_rect(macos.alloc(class_name), 'initWithFrame:', appkit_rect(frame))
	native_set_box_background(native, box)
	native_set_box_corners(native, box)
	return native
}

fn native_new_scroll(frame NativeRect, box BoxStyle, persistent_scrollbars bool, mode ScrollMode, hidden bool) NativeView {
	scroll_view := macos.msg_id_rect(macos.alloc('UI2ScrollView'), 'initWithFrame:', appkit_rect(frame))
	native_set_scroll_axes(scroll_view, mode, hidden)
	native_set_scrollbar_mode(scroll_view, persistent_scrollbars)
	native_set_scroll_background(scroll_view, box)
	native_match_scroll_appearance(scroll_view, box)
	return scroll_view
}

// native_set_scroll_axes gives a scroll view a scroller for each axis its mode
// scrolls, or none at all when the element hides them (`disable_scroll`).
fn native_set_scroll_axes(scroll NativeView, mode ScrollMode, hidden bool) {
	mut st := state()
	st.scroll_modes[u64(scroll)] = mode
	macos.msg_void_bool(scroll, 'setHasVerticalScroller:', !hidden && mode != .horizontal_only)
	macos.msg_void_bool(scroll, 'setHasHorizontalScroller:', !hidden && mode != .vertical_only)
}

// native_match_scroll_appearance gives a scroll view's scrollers the light or
// dark look of what they sit on: the scroll's fill, or the color a transparent
// scroll names as its background.
fn native_match_scroll_appearance(scroll NativeView, box BoxStyle) {
	native_match_appearance(scroll, box, if native_color_is_light(box.bg) {
		u32(0x000000)
	} else {
		u32(0xffffff)
	})
}

fn native_set_scrollbar_mode(scroll NativeView, persistent bool) {
	// NSScrollerStyleLegacy is 0 and overlay is 1.
	macos.msg_void_i64(scroll, 'setScrollerStyle:', if persistent { i64(0) } else { i64(1) })
	macos.msg_void_bool(scroll, 'setAutohidesScrollers:', !persistent)
}

fn native_set_document_view(scroll NativeView, view NativeView) {
	macos.msg_void1(scroll, 'setDocumentView:', view)
}

fn native_set_scroll_background(scroll NativeView, box BoxStyle) {
	draws_background := box_draws_fill(box)
	macos.msg_void_bool(scroll, 'setDrawsBackground:', draws_background)
	if draws_background {
		macos.msg_void1(scroll, 'setBackgroundColor:', native_color(box.bg))
	}
}

fn native_new_image(frame NativeRect, path string, rotation f64, tint u32) NativeView {
	image_view := macos.msg_id_rect(macos.alloc('UI2PointerImageView'), 'initWithFrame:', appkit_rect(frame))
	native_update_image(image_view, frame, path, rotation, tint)
	return image_view
}

// A `symbol:` path draws that SF Symbol, scaled to the frame and tinted with the
// element's text color the way the other backends tint its glyph; a file image
// keeps its own colors.
fn native_update_image(image_view NativeView, frame NativeRect, path string, rotation f64, tint u32) {
	rotated := rotation < -0.001 || rotation > 0.001
	native_view_reset_transform(image_view)
	native_set_frame(image_view, frame)
	macos.msg_void_i64(image_view, 'setImageScaling:', 3)
	if rotated {
		native_view_set_rotation(image_view, rotation)
	} else {
		native_view_clear_rotation(image_view)
	}
	if path.trim_space() == '' {
		macos.msg_void1(image_view, 'setImage:', macos.Id(unsafe { nil }))
		return
	}
	tints := darwin_responds_to(image_view, 'setContentTintColor:')
	mut st := state()
	pointer := u64(voidptr(image_view))
	if path.starts_with('symbol:') {
		// Looking a symbol up and tinting it again on every refresh cost half the
		// main thread while an animation kept the window refreshing.
		symbol_sig := '${path}:${tint}'
		if (st.image_symbols[pointer] or { '' }) == symbol_sig {
			return
		}
		st.image_symbols[pointer] = symbol_sig
		macos.msg_void1(image_view, 'setImage:', native_image_from_name(path))
		if tints {
			macos.msg_void1(image_view, 'setContentTintColor:', native_color(tint))
		}
		return
	}
	st.image_symbols.delete(pointer)
	if tints {
		macos.msg_void1(image_view, 'setContentTintColor:', macos.Id(unsafe { nil }))
	}
	img := macos.msg_id1(macos.alloc('NSImage'), 'initWithContentsOfFile:', macos.nsstring(path))
	macos.msg_void1(image_view, 'setImage:', img)
	if !native_is_nil(img) {
		macos.release(img)
	}
}

fn native_new_label(frame NativeRect, text string, text_hex u32, size f64, family string, bold bool, italic bool, underline bool, align int, lines int, valign VAlign, boxed bool) NativeView {
	inner := if boxed {
		NativeRect{
			width:  frame.width
			height: frame.height
		}
	} else {
		frame
	}
	label_class := if macos.get_class('UI2PointerLabel') == unsafe { nil } {
		'NSTextField'
	} else {
		'UI2PointerLabel'
	}
	field := macos.msg_id_rect(macos.alloc(label_class), 'initWithFrame:', appkit_rect(inner))
	if !boxed {
		native_update_label(field, frame, text, text_hex, size, family, bold, italic,
			underline, align, lines, valign, boxed)
		return field
	}
	container := macos.msg_id_rect(macos.alloc('UI2FlippedView'), 'initWithFrame:', appkit_rect(frame))
	native_add_subview(container, field)
	macos.release(field)
	native_update_label(container, frame, text, text_hex, size, family, bold, italic, underline,
		align, lines, valign, boxed)
	return container
}

// What a label's text was last laid out against, kept for the labels that can be
// written to by id so setting their text can place the new text the same way the
// layout would have. Only those labels are kept: a grid of thousands of unnamed ones
// pays nothing for a setter it can never be the target of.
struct LabelPlacement {
	frame  NativeRect
	lines  int
	valign VAlign
	boxed  bool
}

// The text field a label draws with: the view itself, or the one it holds.
fn label_text_field(view NativeView) NativeView {
	if darwin_msg_bool_id(view, 'isKindOfClass:', macos.get_class('NSTextField')) {
		return view
	}
	subviews := macos.msg_id(view, 'subviews')
	if native_is_nil(subviews) || macos.msg_u64(subviews, 'count') == 0 {
		return view
	}
	return NativeView(macos.msg_id_u64(subviews, 'objectAtIndex:', 0))
}

fn native_update_label(view NativeView, frame NativeRect, text string, text_hex u32, size f64, family string, bold bool, italic bool, underline bool, align int, lines int, valign VAlign, boxed bool) {
	native_set_frame(view, frame)
	label_view := if boxed { label_text_field(view) } else { view }
	macos.msg_void1(label_view, 'setStringValue:', macos.nsstring(text))
	macos.msg_void_bool(label_view, 'setEditable:', false)
	macos.msg_void_bool(label_view, 'setSelectable:', false)
	macos.msg_void_bool(label_view, 'setBordered:', false)
	macos.msg_void_bool(label_view, 'setBezeled:', false)
	macos.msg_void_bool(label_view, 'setDrawsBackground:', false)
	macos.msg_void1(label_view, 'setTextColor:', native_color(text_hex))
	macos.msg_void1(label_view, 'setFont:', native_text_style_font(TextStyle{
		size:        size
		font_family: family
		bold:        bold
		italic:      italic
	}))
	if italic || underline {
		native_control_set_attributed_title(label_view, text, text_hex, size, family, bold, italic,
			underline, align, lines)
	}
	macos.msg_void_i64(label_view, 'setAlignment:', native_text_alignment(align))
	native_apply_line_limit(label_view, lines)
	// Only NSTextField carries a line budget; an NSButton has none to set. Zero
	// is no limit, for both NSTextField and ui.
	macos.msg_void_i64(label_view, 'setMaximumNumberOfLines:', i64(if lines > 0 {
		lines
	} else {
		0
	}))
	native_place_label_text(label_view, frame, lines, valign, boxed)
}

// native_measure_text_width asks an off-screen label, set up as native_update_label
// sets labels up, for the size of its cell: the text's width plus the inset an
// NSTextField draws it with.
fn native_measure_text_width(text string, style TextStyle) f64 {
	mut st := main_state() // one label serves every window
	if native_is_nil(st.measure_label) {
		st.measure_label = macos.msg_id_rect(macos.alloc('NSTextField'), 'initWithFrame:',
			appkit_rect(native_rect(0, 0, 100, 20)))
		macos.msg_void_bool(st.measure_label, 'setEditable:', false)
		macos.msg_void_bool(st.measure_label, 'setSelectable:', false)
		macos.msg_void_bool(st.measure_label, 'setBordered:', false)
		macos.msg_void_bool(st.measure_label, 'setBezeled:', false)
		macos.msg_void_bool(st.measure_label, 'setDrawsBackground:', false)
		native_apply_line_limit(st.measure_label, 1)
	}
	field := st.measure_label
	macos.msg_void1(field, 'setFont:', native_text_style_font(TextStyle{
		size:        style.size
		font_family: style.font_family
		bold:        style.bold
		italic:      style.italic
	}))
	macos.msg_void1(field, 'setStringValue:', macos.nsstring(text))
	return darwin_msg_point(macos.msg_id(field, 'cell'), 'cellSize').x
}

// Put the text field back over the whole area the label was laid out with, then move
// its drawing to where this text wants to sit. Going back first is what lets text
// that has changed be measured against the label's real width and given all the room
// the label has, rather than the strip the text before it happened to need.
fn native_place_label_text(label_view NativeView, frame NativeRect, lines int, valign VAlign, boxed bool) {
	native_set_frame(label_view, if boxed {
		NativeRect{
			width:  frame.width
			height: frame.height
		}
	} else {
		frame
	})
	mut drawn_lines := lines
	if lines != 1 && native_label_fits_one_line(label_view, frame) {
		// Text that may wrap but needs one line at this width is drawn as one line.
		// Left to wrap, a centered field barely wider than its text drew it twice,
		// at two letter spacings, as if laid out once wrapped and once not.
		native_apply_line_limit(label_view, 1)
		macos.msg_void_i64(label_view, 'setMaximumNumberOfLines:', 1)
		drawn_lines = 1
	}
	native_apply_label_valign(label_view, frame, drawn_lines, valign, boxed)
	if drawn_lines == 1 && macos.msg_i64(label_view, 'alignment') == native_text_alignment(1) {
		// A centered line cut to the width measure_text_width reports came out
		// shortened to an ellipsis, though the same field fits it left or right
		// aligned. The field is widened by a few points on each side, which keeps
		// the text where it was and gives AppKit the room it wants.
		field_frame := macos.msg_rect(label_view, 'frame')
		macos.msg_void_rect(label_view, 'setFrame:', macos.rect(field_frame.x - native_centered_label_slack,
			field_frame.y, field_frame.width + native_centered_label_slack * 2, field_frame.height))
	}
}

const native_centered_label_slack = 4.0

fn native_label_fits_one_line(label_view NativeView, frame NativeRect) bool {
	wrapped := native_label_content_height(label_view, frame, 0)
	single := native_label_content_height(label_view, frame, 1)
	return wrapped > 0 && single > 0 && wrapped <= single + 0.5
}

// A text field draws its content from the top of its frame however tall that frame
// is, so a label given a box taller than its text needs the text block moved to sit
// in the middle or at the bottom.
//
// The drawing is moved, not the field. The field keeps the frame it was given, so the
// tooltip, the context menu and any pointer attached to the label still answer over
// the whole area the caller laid out, not just the strip the text ended up on.
fn native_apply_label_valign(label_view NativeView, frame NativeRect, lines int, valign VAlign, boxed bool) {
	if valign == .top || frame.height <= 0 {
		return
	}
	content := native_label_content_height(label_view, frame, lines)
	if content <= 0 || content >= frame.height {
		return
	}
	offset := if valign == .middle { (frame.height - content) / 2 } else { frame.height - content }
	// Inside the holding view when there is one, so that view keeps the declared frame.
	native_set_frame(label_view, if boxed {
		NativeRect{
			y:      offset
			width:  frame.width
			height: content
		}
	} else {
		NativeRect{
			x:      frame.x
			y:      frame.y + offset
			width:  frame.width
			height: content
		}
	})
}

// How tall the field's text is.
//
// Wrapped text is only as tall as the lines it broke into, which depends on the width
// it had to break against. Telling the field that width makes its intrinsic size the
// size the text really wants, so that is what a wrapping label is measured by.
//
// One line is not the font's ascender, descender and leading: the cell lays it out a
// little taller, and some faces (Helvetica) much taller, so a field cut to those
// metrics clips descenders. A line of ASCII is as tall as its font makes it, so that
// is measured once per font and a grid of labels pays no layout pass for it. Other
// text may draw with a taller fallback face and is measured each time.
fn native_label_content_height(label_view NativeView, frame NativeRect, lines int) f64 {
	if lines != 1 {
		macos.msg_void_f64(label_view, 'setPreferredMaxLayoutWidth:', frame.width)
		// Point carries a Cocoa size as well as a point; y is the height.
		return darwin_msg_point(label_view, 'intrinsicContentSize').y
	}
	font := macos.msg_id(label_view, 'font')
	if native_is_nil(font) {
		return 0
	}
	label_text := macos.utf8_string(macos.msg_id(label_view, 'stringValue'))
	if label_text.len == 0 {
		return 0
	}
	if !label_text.is_ascii() {
		return native_single_line_height(label_view)
	}
	key := '${macos.utf8_string(macos.msg_id(font, 'fontName'))}:${macos.msg_f64(font, 'pointSize')}'
	mut st := state()
	if height := st.label_line_heights[key] {
		return height
	}
	height := native_single_line_height(label_view)
	st.label_line_heights[key] = height
	return height
}

// A width left over from when the label wrapped would make it measure as wrapped.
fn native_single_line_height(label_view NativeView) f64 {
	macos.msg_void_f64(label_view, 'setPreferredMaxLayoutWidth:', 0)
	return darwin_msg_point(label_view, 'intrinsicContentSize').y
}

// NSLineBreakMode values.
const ns_line_break_by_word_wrapping = 0
const ns_line_break_by_truncating_tail = 4

// Give a control its line budget. One line means whatever does not fit is truncated,
// which is what a button title and an ordinary label want. More than one line only
// means anything if the text may flow onto them, so the break mode has to change with
// it: left at truncate-tail, a multi-line label still laid its text out on one line
// and clipped the rest, and asking for more lines did nothing.
// A budget of 0 (or less) wraps as many lines as the frame shows. The build pass
// normally turns it into a large budget first, but an element styled after that
// pass must not collapse onto one line.
fn native_apply_line_limit(view NativeView, lines int) {
	single := lines == 1
	cell := macos.msg_id(view, 'cell')
	macos.msg_void_i64(cell, 'setLineBreakMode:', if single {
		ns_line_break_by_truncating_tail
	} else {
		ns_line_break_by_word_wrapping
	})
	macos.msg_void_bool(cell, 'setUsesSingleLineMode:', single)
	// Wrapped text that outgrows its budget ends in an ellipsis rather than being cut
	// off mid-line.
	macos.msg_void_bool(cell, 'setTruncatesLastVisibleLine:', !single)
}

// What a control was last measured with, and whether its text had to be cut short.
// A refresh visits every node, so a control is measured again only when something the
// measurement depends on has changed.
struct ShortenedText {
	text      string
	width     f64
	height    f64
	size      f64
	family    string
	bold      bool
	italic    bool
	image     string
	shortened bool
}

// What a control shows when the pointer rests on it: the help its caller gave it, or
// else, when its text did not fit and ends in an ellipsis, the whole of that text.
// Without it the rest of a shortened title can only be read by resizing something.
fn native_hover_text(key string, native NativeView, el Element) string {
	if el.tooltip.len > 0 {
		return el.tooltip
	}
	full_text := shortenable_text(el)
	if full_text.len == 0 || el.frame.width <= 0 || native_is_nil(native) {
		return ''
	}
	if text_surely_fits(full_text, el) {
		return ''
	}
	mut st := state()
	if cached := st.node_shortened[key] {
		if cached.text == full_text && cached.width == el.frame.width
			&& cached.height == el.frame.height && cached.size == el.text_style.size
			&& cached.family == el.text_style.font_family && cached.bold == el.text_style.bold && cached.italic == el.text_style.italic
			&& cached.image == el.image_path {
			return if cached.shortened { full_text } else { '' }
		}
	}
	shortened := native_text_shortened(native, el)
	st.node_shortened[key] = ShortenedText{
		text:      full_text
		width:     el.frame.width
		height:    el.frame.height
		size:      el.text_style.size
		family:    el.text_style.font_family
		bold:      el.text_style.bold
		italic:    el.text_style.italic
		image:     el.image_path
		shortened: shortened
	}
	return if shortened { full_text } else { '' }
}

// The text AppKit truncates with an ellipsis: a one-line label, a button or check box
// title, and the selected entry of a dropdown. Editable text scrolls rather than being
// shortened, and wrapped text is left to the lines it was given.
fn shortenable_text(el Element) string {
	return match el.kind {
		.label, .button, .toggle_button, .checkbox {
			if el.text_style.lines != 1 { '' } else { el.text }
		}
		.dropdown {
			el.text
		}
		else {
			''
		}
	}
}

// No glyph in a UI font is much wider than the font is tall, so text that would fit
// with every character that wide, beside whatever the control draws next to it, needs
// no measuring. Most labels in a grid are short numbers and stop here.
fn text_surely_fits(text string, el Element) bool {
	size := if el.text_style.size > 0 { el.text_style.size } else { 13.0 }
	reserve := match el.kind {
		.label { 6.0 }
		.checkbox { 28.0 }
		.dropdown { 44.0 }
		else { if el.image_path.len > 0 { 36.0 } else { 16.0 } }
	}
	return f64(text.len_utf8()) * size * 1.3 + reserve <= el.frame.width
}

// Whether AppKit has had to shorten the control's text. A label's cell reports the
// width its whole text needs; a button's title is measured against the part of the
// frame its cell leaves for the title once the image, check box or arrows are drawn.
fn native_text_shortened(native NativeView, el Element) bool {
	if el.kind == .label {
		field := if label_needs_container(el) { label_text_field(native) } else { native }
		cell := macos.msg_id(field, 'cell')
		if native_is_nil(cell) {
			return false
		}
		return darwin_msg_point(cell, 'cellSize').x > el.frame.width + 0.01
	}
	cell := macos.msg_id(native, 'cell')
	if native_is_nil(cell) {
		return false
	}
	title := macos.msg_id(cell, 'attributedTitle')
	if native_is_nil(title) {
		return false
	}
	frame := macos.msg_rect(native, 'bounds')
	title_rect := C.ui2_macos_msg_rect_rect(cell, macos.sel('titleRectForBounds:'), C.ui2_macos_rect{
		x:      frame.x
		y:      frame.y
		width:  frame.width
		height: frame.height
	})
	return darwin_msg_point(title, 'size').x > title_rect.width + 0.5
}

fn native_new_button(frame NativeRect, title string, box BoxStyle, text_hex u32, size f64, bold bool, italic bool, underline bool, lines int, image_name string, native_style bool) NativeView {
	native_button := macos.msg_id_rect(macos.alloc('NSButton'), 'initWithFrame:', appkit_rect(frame))
	native_update_button(native_button, frame, title, box, text_hex, size, bold, italic, underline,
		lines, image_name, native_style)
	return native_button
}

fn native_update_button(button_view NativeView, frame NativeRect, title string, box BoxStyle, text_hex u32, size f64, bold bool, italic bool, underline bool, lines int, image_name string, native_style bool) {
	native_set_frame(button_view, frame)
	macos.msg_void1(button_view, 'setTitle:', macos.nsstring(title))
	apply_embedded_button_bezel(button_view, native_style && !box.transparent && !box_draws_fill(box))
	if native_style && !box.transparent && !box_draws_fill(box) {
		macos.msg_void_i64(button_view, 'setButtonType:', ns_button_type_momentary_push_in)
		if disable_embedded_button_bezel_coalescing {
			macos.msg_void_u64(button_view, 'setBezelStyle:', 13)
		}
		macos.msg_void_bool(button_view, 'setBordered:', true)
		if disable_embedded_button_bezel_coalescing {
			macos.msg_void_bool(button_view, 'setShowsBorderOnlyWhileMouseInside:', true)
		}
		macos.msg_void_bool(button_view, 'setWantsLayer:', false)
		macos.msg_void1(button_view, 'setFont:', native_font(size, bold, italic))
		native_button_set_attributed_title(button_view, title, text_hex, size, bold, italic, underline,
			lines)
	} else if native_style && box_draws_fill(box) {
		macos.msg_void_i64(button_view, 'setButtonType:', ns_button_type_momentary_push_in)
		macos.msg_void_bool(button_view, 'setBordered:', true)
		macos.msg_void_bool(button_view, 'setWantsLayer:', false)
	} else {
		macos.msg_void_i64(button_view, 'setButtonType:', ns_button_type_momentary_change)
		macos.msg_void_bool(button_view, 'setBordered:', false)
		macos.msg_void1(button_view, 'setFont:', native_font(size, bold, italic))
		native_button_set_attributed_title(button_view, title, text_hex, size, bold, italic, underline,
			lines)
		native_set_box_background(button_view, box)
		native_set_box_corners(button_view, box)
	}
	native_apply_line_limit(button_view, lines)
	native_update_button_image(button_view, frame, image_name)
	native_clear_control_state(button_view)
}

fn native_new_checkbox(el Element) NativeView {
	checkbox_view := macos.msg_id_rect(macos.alloc('NSButton'), 'initWithFrame:', appkit_rect(element_rect(el.frame)))
	native_update_checkbox(checkbox_view, el)
	return checkbox_view
}

fn native_update_checkbox(checkbox_view NativeView, el Element) {
	native_set_frame(checkbox_view, element_rect(el.frame))
	macos.msg_void_i64(checkbox_view, 'setButtonType:', ns_button_type_switch)
	macos.msg_void1(checkbox_view, 'setTitle:', macos.nsstring(el.text))
	macos.msg_void_i64(checkbox_view, 'setState:', if el.checked { i64(1) } else { i64(0) })
	macos.msg_void_bool(checkbox_view, 'setAllowsMixedState:', false)
	macos.msg_void1(checkbox_view, 'setFont:', native_font(el.text_style.size, el.text_style.bold, el.text_style.italic))
	native_checkbox_set_title(checkbox_view, el.text, el.text_style)
	native_match_appearance(checkbox_view, el.box, el.text_style.color)
}

fn native_new_switch_control(el Element) NativeView {
	class_name := if macos.get_class('NSSwitch') == unsafe { nil } { 'NSButton' } else { 'NSSwitch' }
	switch_view := macos.msg_id_rect(macos.alloc(class_name), 'initWithFrame:', appkit_rect(element_rect(el.frame)))
	native_update_switch_control(switch_view, el)
	return switch_view
}

fn native_update_switch_control(view NativeView, el Element) {
	native_set_frame(view, element_rect(el.frame))
	if darwin_msg_bool_id(view, 'isKindOfClass:', macos.get_class('NSButton')) {
		macos.msg_void_i64(view, 'setButtonType:', ns_button_type_switch)
		macos.msg_void1(view, 'setTitle:', macos.nsstring(''))
		macos.msg_void_bool(view, 'setAllowsMixedState:', false)
	}
	macos.msg_void_i64(view, 'setState:', if el.checked { i64(1) } else { i64(0) })
}

fn native_new_toggle_button(el Element) NativeView {
	native := native_new_button(element_rect(el.frame), el.text, el.box, el.text_style.color,
		el.text_style.size, el.text_style.bold, el.text_style.italic, el.text_style.underline,
		el.text_style.lines, el.image_path, el.native_style)
	native_update_toggle_button(native, el)
	return native
}

fn native_update_toggle_button(native NativeView, el Element) {
	box := if el.checked { el.toggle_down_box } else { el.box }
	style := if el.checked { el.toggle_down_text_style } else { el.text_style }
	native_update_button(native, element_rect(el.frame), el.text, box, style.color, style.size,
		style.bold, style.italic, style.underline, style.lines, el.image_path,
		el.native_style)
	macos.msg_void_i64(native, 'setButtonType:', ns_button_type_push_on_push_off)
	macos.msg_void_i64(native, 'setState:', if el.checked { i64(1) } else { i64(0) })
}

fn native_new_slider(el Element) NativeView {
	slider_view := macos.msg_id_rect(macos.alloc('NSSlider'), 'initWithFrame:', appkit_rect(element_rect(el.frame)))
	native_update_slider(slider_view, el)
	return slider_view
}

fn native_update_slider(slider_view NativeView, el Element) {
	native_set_frame(slider_view, element_rect(el.frame))
	maximum := if el.max_value > el.min_value { el.max_value } else { el.min_value }
	macos.msg_void_f64(slider_view, 'setMinValue:', el.min_value)
	macos.msg_void_f64(slider_view, 'setMaxValue:', maximum)
	macos.msg_void_f64(slider_view, 'setDoubleValue:', slider_clamped_value(el.value,
		el.min_value, el.max_value))
	macos.msg_void_bool(slider_view, 'setContinuous:', true)
	if darwin_responds_to(slider_view, 'setVertical:') {
		macos.msg_void_bool(slider_view, 'setVertical:', el.orientation == .vertical)
	}
}

fn native_snap_slider_value(slider_view NativeView, spec SliderSpec) f64 {
	raw := macos.msg_f64(slider_view, 'doubleValue')
	normalized := slider_value_normalized(raw, spec.min, spec.max)
	value := slider_value_from_normalized(normalized, spec.min, spec.max, spec.step)
	if value != raw {
		macos.msg_void_f64(slider_view, 'setDoubleValue:', value)
	}
	return value
}

fn native_update_button_image(button_view NativeView, frame NativeRect, image_name string) {
	if image_name.trim_space() == '' {
		if !objc_is_nil(macos.msg_id(button_view, 'image')) {
			macos.msg_void1(button_view, 'setImage:', macos.Id(unsafe { nil }))
		}
		if macos.msg_i64(button_view, 'imagePosition') != 0 {
			macos.msg_void_i64(button_view, 'setImagePosition:', 0)
		}
		return
	}
	icon_size := if frame.height >= 42 {
		if frame.height - 12 < 46.0 { frame.height - 12 } else { 46.0 }
	} else {
		13.0
	}
	icon_image := native_image_from_name_sized(image_name, icon_size, icon_size)
	macos.msg_void1(button_view, 'setImage:', icon_image)
	macos.msg_void_i64(button_view, 'setImagePosition:', if frame.height >= 42 {
		i64(5)
	} else {
		i64(2)
	})
	macos.msg_void_i64(button_view, 'setImageScaling:', 3)
}

fn native_new_dropdown(el Element) NativeView {
	dropdown_view := macos.msg_id_rect(macos.alloc('NSPopUpButton'), 'initWithFrame:', appkit_rect(element_rect(el.frame)))
	native_update_dropdown(dropdown_view, el)
	return dropdown_view
}

fn native_update_dropdown(popup NativeView, el Element) {
	native_set_frame(popup, element_rect(el.frame))
	macos.msg_void(popup, 'removeAllItems')
	for item in el.menu {
		macos.msg_void1(popup, 'addItemWithTitle:', macos.nsstring(item.title))
	}
	native_select_dropdown_item(popup, el.text)
	macos.msg_void1(popup, 'setFont:', native_font(el.text_style.size, el.text_style.bold, el.text_style.italic))
	macos.msg_void_bool(popup, 'setBordered:', box_draws_fill(el.box))
	macos.msg_void_u64(popup, 'setBezelStyle:', 1)
	native_match_appearance(popup, el.box, el.text_style.color)
}

fn native_new_text_field(el Element) NativeView {
	frame := element_rect(el.frame)
	cls := if el.secure { 'NSSecureTextField' } else { 'NSTextField' }
	field := macos.msg_id_rect(macos.alloc(cls), 'initWithFrame:', appkit_rect(frame))
	cell_class := if el.secure { 'UI2SecureTextFieldCell' } else { 'UI2TextFieldCell' }
	if macos.get_class(cell_class) != unsafe { nil } {
		cell := macos.msg_id1(macos.alloc(cell_class), 'initTextCell:', macos.nsstring(''))
		macos.msg_void_bool(cell, 'setScrollable:', true)
		macos.msg_void_bool(cell, 'setWraps:', false)
		macos.msg_void_bool(cell, 'setUsesSingleLineMode:', true)
		macos.msg_void1(field, 'setCell:', cell)
		macos.release(cell)
	}
	native_update_text_field(field, frame, el.placeholder, el.text, el.box, el.text_style.color,
		el.text_style.size, true, el.readonly, el.enabled, el.text_style.align, el.padding_left)
	return field
}

fn native_update_text_field(field NativeView, frame NativeRect, placeholder string, text string, box BoxStyle, text_hex u32, size f64, declared_text_changed bool, readonly bool, enabled bool, align Align, padding_left f64) {
	native_set_frame(field, frame)
	// Unrelated refreshes preserve native edits. A changed declaration remains
	// controlled and is applied explicitly.
	if declared_text_changed && native_text(field) != text {
		macos.msg_void1(field, 'setStringValue:', macos.nsstring(text))
	}
	macos.msg_void1(field, 'setPlaceholderString:', macos.nsstring(placeholder))
	macos.msg_void1(field, 'setTextColor:', native_color(text_hex))
	macos.msg_void1(field, 'setFont:', native_font(size, false, false))
	macos.msg_void_i64(field, 'setAlignment:', native_text_alignment(align_value(align)))
	// A box that draws its own border styles the field: the native bezel would
	// draw a second frame inside it, so the field goes without one and shows
	// the box's fill, corners and border. Otherwise AppKit's rounded bezel is
	// the field's look.
	styled := box_draws_border(box)
	macos.msg_void_bool(field, 'setBordered:', !styled)
	macos.msg_void_bool(field, 'setBezeled:', !styled)
	if !styled {
		macos.msg_void_u64(field, 'setBezelStyle:', 1)
	}
	native_text_cell_set_padding(field, padding_left)
	draws_background := box_draws_fill(box)
	if styled {
		// Without a bezel the cell fills only the line of text it draws, so the
		// view's layer paints the box: fill and corners, under the border.
		macos.msg_void_bool(field, 'setDrawsBackground:', false)
		native_set_box_background(field, box)
		native_set_box_corners(field, box)
	} else {
		macos.msg_void_bool(field, 'setDrawsBackground:', draws_background)
		if draws_background {
			macos.msg_void1(field, 'setBackgroundColor:', native_color(box.bg))
		}
		if macos.msg_bool(field, 'wantsLayer') {
			// It was styled before: its layer no longer paints a box.
			native_set_box_background(field, BoxStyle{
				transparent: true
			})
		}
	}
	native_match_appearance(field, box, text_hex)
	macos.msg_void_bool(field, 'setEditable:', !readonly && enabled)
	macos.msg_void_bool(field, 'setSelectable:', true)
	macos.msg_void_bool(field, 'setEnabled:', enabled)
}

// The superclass of a ui text field cell, which its overrides pass on to.
fn native_text_cell_superclass(cell voidptr) voidptr {
	return C.ui2_macos_superclass(cell)
}

fn native_text_cell_padding_key() voidptr {
	return voidptr(macos.sel('ui2_cell_padding_assoc'))
}

fn native_text_cell_set_padding(field NativeView, padding f64) {
	cell := macos.msg_id(field, 'cell')
	if native_is_nil(cell) {
		return
	}
	number := macos.msg_id_f64(macos.get_class('NSNumber'), 'numberWithDouble:', padding)
	native_set_associated_object(cell, native_text_cell_padding_key(), number)
}

// native_text_cell_rect is where a field without a bezel draws and edits its
// text: one line tall, centered in the field, and moved in by its
// padding_left. A bezeled field keeps the rectangle AppKit gives it.
fn native_text_cell_rect(cell voidptr, rect C.ui2_macos_rect) C.ui2_macos_rect {
	if macos.msg_bool(macos.Id(cell), 'isBezeled') {
		return rect
	}
	number := macos.get_associated_object(macos.Id(cell), native_text_cell_padding_key())
	padding := if native_is_nil(number) { 0.0 } else { macos.msg_f64(number, 'doubleValue') }
	mut height := rect.height
	font := macos.msg_id(macos.Id(cell), 'font')
	if !native_is_nil(font) {
		line := math.ceil(macos.msg_f64(font, 'ascender') - macos.msg_f64(font, 'descender') +
			macos.msg_f64(font, 'leading'))
		if line > 0 && line < rect.height {
			height = line
		}
	}
	return C.ui2_macos_rect{
		x:      rect.x + padding
		y:      rect.y + (rect.height - height) / 2
		width:  math.max(rect.width - padding * 2, 0)
		height: height
	}
}

@[export: 'ui2_text_cell_drawing_rect']
fn ui2_text_cell_drawing_rect(cell voidptr, cmd voidptr, bounds C.ui2_macos_rect) C.ui2_macos_rect {
	base := C.ui2_macos_msg_super_rect_rect(cell, native_text_cell_superclass(cell), cmd,
		bounds)
	return native_text_cell_rect(cell, base)
}

// Editing starts in the rectangle the text is drawn in, so the caret and the
// text do not jump when the field takes focus.
@[export: 'ui2_text_cell_edit']
fn ui2_text_cell_edit(cell voidptr, cmd voidptr, frame C.ui2_macos_rect, view voidptr, editor voidptr, delegate voidptr, event voidptr) {
	C.ui2_macos_msg_super_cell_edit(cell, native_text_cell_superclass(cell), cmd, native_text_cell_edit_frame(cell,
		frame), view, editor, delegate, event)
}

@[export: 'ui2_text_cell_select']
fn ui2_text_cell_select(cell voidptr, cmd voidptr, frame C.ui2_macos_rect, view voidptr, editor voidptr, delegate voidptr, start i64, length i64) {
	C.ui2_macos_msg_super_cell_select(cell, native_text_cell_superclass(cell), cmd, native_text_cell_edit_frame(cell,
		frame), view, editor, delegate, start, length)
}

// The frame editing is given is the rectangle the text is drawn in: the field
// editor is placed on it as it is, so the text does not move when editing
// starts.
fn native_text_cell_edit_frame(cell voidptr, frame C.ui2_macos_rect) C.ui2_macos_rect {
	return native_text_cell_rect(cell, frame)
}

// native_match_appearance gives a native control the light or dark system
// appearance its declared colors call for, so its bezel, check box, placeholder
// and insertion point suit a light or dark ui theme whatever the system's own
// appearance is. A filled control goes by its fill, an unfilled one by its text:
// light text on an unfilled field would otherwise sit on a light bezel.
fn native_match_appearance(view NativeView, box BoxStyle, text_hex u32) {
	dark := if box_draws_fill(box) {
		!native_color_is_light(box.bg)
	} else {
		native_color_is_light(text_hex)
	}
	name := if dark { 'NSAppearanceNameDarkAqua' } else { 'NSAppearanceNameAqua' }
	appearance := macos.msg_id1(macos.get_class('NSAppearance'), 'appearanceNamed:',
		macos.nsstring(name))
	macos.msg_void1(view, 'setAppearance:', appearance)
}

// native_color_is_light reports whether a 0xRRGGBB color's relative luminance
// is above the middle.
fn native_color_is_light(hex u32) bool {
	r := f64((hex >> 16) & 0xff) / 255.0
	g := f64((hex >> 8) & 0xff) / 255.0
	b := f64(hex & 0xff) / 255.0
	return 0.2126 * r + 0.7152 * g + 0.0722 * b > 0.5
}

// native_new_text_area builds an NSScrollView wrapping an NSTextView —
// native multi-line editing with wrapping, selection, clipboard and undo.
fn native_new_text_area(el Element) NativeView {
	frame := element_rect(el.frame)
	if el.disable_scroll {
		tv := native_new_text_view(appkit_rect(frame), el)
		native_match_appearance(tv, el.box, el.text_style.color)
		return tv
	}
	scroll_view := macos.msg_id_rect(macos.alloc('NSScrollView'), 'initWithFrame:', appkit_rect(frame))
	macos.msg_void_bool(scroll_view, 'setHasVerticalScroller:', true)
	macos.msg_void_bool(scroll_view, 'setAutohidesScrollers:', true)
	native_set_scroll_background(scroll_view, el.box)
	tv := native_new_text_view(macos.rect(0, 0, frame.width, frame.height), el)
	macos.msg_void1(scroll_view, 'setDocumentView:', tv)
	macos.release(tv)
	native_set_corner_radius(scroll_view, el.box.radius)
	native_match_appearance(scroll_view, el.box, el.text_style.color)
	return scroll_view
}

fn native_new_text_view(frame macos.Rect, el Element) NativeView {
	tv := macos.msg_id_rect(macos.alloc('NSTextView'), 'initWithFrame:', frame)
	macos.msg_void1(tv, 'setFont:', native_text_style_font(el.text_style))
	macos.msg_void_bool(tv, 'setRichText:', el.text_runs.len > 0)
	macos.msg_void_bool(tv, 'setAllowsUndo:', true)
	macos.msg_void_bool(tv, 'setVerticallyResizable:', true)
	macos.msg_void_bool(tv, 'setHorizontallyResizable:', false)
	macos.msg_void_u64(tv, 'setAutoresizingMask:', 2) // NSViewWidthSizable
	macos.msg_void_bool(tv, 'setDrawsBackground:', box_draws_fill(el.box))
	if box_draws_fill(el.box) {
		macos.msg_void1(tv, 'setBackgroundColor:', native_color(el.box.bg))
	}
	macos.msg_void1(tv, 'setTextColor:', native_color(el.text_style.color))
	macos.msg_void_bool(tv, 'setEditable:', !el.readonly && el.enabled)
	macos.msg_void_bool(tv, 'setSelectable:', true)
	native_set_text_area_content(tv, el)
	native_text_view_set_paragraph_style(tv, align_value(el.text_style.align), el.text_style.head_indent, el.text_style.first_line_indent, el.text_style.hyphenation_factor)
	st := state()
	macos.msg_void1(tv, 'setDelegate:', st.button_handler)
	return tv
}

fn native_update_text_area(native NativeView, el Element, declared_text_changed bool, content_changed bool) {
	frame := element_rect(el.frame)
	native_set_frame(native, frame)
	if !el.disable_scroll {
		macos.msg_void_bool(native, 'setHasVerticalScroller:', true)
		macos.msg_void_bool(native, 'setAutohidesScrollers:', true)
		native_set_scroll_background(native, el.box)
	}
	tv := text_area_text_view(native, el.disable_scroll)
	if native_is_nil(tv) {
		return
	}
	macos.msg_void_bool(tv, 'setEditable:', !el.readonly && el.enabled)
	macos.msg_void_bool(tv, 'setSelectable:', true)
	if el.text_runs.len == 0 {
		// Both apply to all of the text, so a rich text area keeps the fonts and
		// colors its runs gave it; its base style goes in with its content.
		macos.msg_void1(tv, 'setFont:', native_text_style_font(el.text_style))
		macos.msg_void1(tv, 'setTextColor:', native_color(el.text_style.color))
	}
	macos.msg_void_bool(tv, 'setDrawsBackground:', box_draws_fill(el.box))
	if box_draws_fill(el.box) {
		macos.msg_void1(tv, 'setBackgroundColor:', native_color(el.box.bg))
	}
	native_match_appearance(native, el.box, el.text_style.color)
	current := macos.utf8_string(macos.msg_id(tv, 'string'))
	replace_text := declared_text_changed && current != el.text
	if replace_text {
		// The text was replaced from code: the typing recorded before it
		// no longer fits the text, so it cannot be undone.
		if um := state().undo_managers[u64(voidptr(tv))] {
			macos.msg_void(macos.Id(um), 'removeAllActions')
		}
	}
	if replace_text || content_changed {
		was_editing := native_is_first_responder(tv)
		selection := native_text_view_selected_range(tv)
		native_set_text_area_content(tv, Element{
			...el
			text: if replace_text { el.text } else { current }
		})
		native_text_view_restore_selected_range(tv, selection.location, selection.length, was_editing)
	}
	native_text_view_set_paragraph_style(tv, align_value(el.text_style.align), el.text_style.head_indent, el.text_style.first_line_indent, el.text_style.hyphenation_factor)
}

fn native_set_text_area_content(tv NativeView, el Element) {
	if el.text_runs.len == 0 {
		macos.msg_void_bool(tv, 'setRichText:', false)
		macos.msg_void1(tv, 'setString:', macos.nsstring(el.text))
		return
	}
	selection := native_text_view_selected_range(tv)
	macos.msg_void_bool(tv, 'setRichText:', true)
	native_text_view_set_attributed_string(tv, el.text, el.text_style.color, el.text_style.background_color, el.text_style.size, el.text_style.font_family, el.text_style.bold, el.text_style.italic, el.text_style.underline, el.text_style.strikethrough, el.text_style.vertical_align)
	// The text was just replaced, so it has no shadow or outline: only runs
	// that ask for one need an effect. Adding a "none" effect moved the
	// selection twice per run, and with every change made outside one
	// beginEditing/endEditing, a syntax-coloured file of a few thousand runs
	// took most of a second to show.
	storage := macos.msg_id(tv, 'textStorage')
	macos.msg_void(storage, 'beginEditing')
	base_length := native_utf16_length(el.text)
	base_effect := text_style_effect_value(el.text_style)
	if base_length > 0 && base_effect != 0 {
		native_text_view_add_effect(tv, 0, base_length, base_effect)
	}
	mut location := u64(0)
	for run in el.text_runs {
		length := native_utf16_length(run.text)
		if length > 0 {
			native_text_view_add_style(tv, location, length, run.style.color, run.style.background_color, run.style.size, run.style.font_family, run.style.bold, run.style.italic, run.style.underline, run.style.strikethrough, run.style.vertical_align)
			effect := text_style_effect_value(run.style)
			if effect != 0 || base_effect != 0 {
				native_text_view_add_effect(tv, location, length, effect)
			}
			if run.style.link.len > 0 {
				native_text_view_add_link(tv, location, length, run.style.link)
			}
		}
		location += length
	}
	macos.msg_void(storage, 'endEditing')
	// Applying effects changes the selected range; rendering must preserve it.
	native_text_view_restore_selected_range(tv, selection.location, selection.length, false)
}

fn text_style_effect_value(style TextStyle) int {
	return (if style.shadow {
		1
	} else {
		0
	}) | (if style.outline {
		2
	} else {
		0
	})
}

fn native_set_button_target(button NativeView, target NativeView) {
	macos.msg_void1(button, 'setTarget:', target)
	macos.msg_void1(button, 'setAction:', macos.sel('handleTap:'))
}

fn native_set_control_target(control NativeView, target NativeView) {
	macos.msg_void1(control, 'setTarget:', target)
	macos.msg_void1(control, 'setAction:', macos.sel('handleTap:'))
}

fn native_clear_control_target(control NativeView) {
	macos.msg_void1(control, 'setTarget:', native_nil_view())
	macos.msg_void1(control, 'setAction:', macos.Id(unsafe { nil }))
}

fn native_clear_control_state(control NativeView) {
	objc_clear_control_state(control)
}

fn native_finish_button_action(control NativeView, persistent_state bool) {
	if !persistent_state {
		native_clear_control_state(control)
	}
}

fn native_text(view NativeView) string {
	return macos.utf8_string(macos.msg_id(view, 'stringValue'))
}

fn native_dropdown_text(view NativeView) string {
	item := macos.msg_id(view, 'selectedItem')
	if native_is_nil(item) {
		return ''
	}
	return macos.utf8_string(macos.msg_id(item, 'title'))
}

fn native_set_text(view NativeView, text string) {
	macos.msg_void1(view, 'setStringValue:', macos.nsstring(text))
}

fn native_select_dropdown_item(view NativeView, text string) {
	macos.msg_void1(view, 'selectItemWithTitle:', macos.nsstring(text))
}

fn native_focus(view NativeView) bool {
	return native_focus_view(view)
}

fn native_end_editing(view NativeView) {
	window := macos.msg_id(view, 'window')
	native_end_window_editing(window)
}

fn native_terminate_app() {
	macos.msg_void1(native_current_app(), 'terminate:', macos.Id(unsafe { nil }))
}

fn native_set_frame(view NativeView, frame NativeRect) {
	macos.msg_void_rect(view, 'setFrame:', appkit_rect(frame))
}

fn native_set_background(view NativeView, hex u32) {
	macos.msg_void_bool(view, 'setWantsLayer:', true)
	layer := macos.msg_id(view, 'layer')
	macos.msg_void1(layer, 'setBackgroundColor:', macos.msg_id(native_color(hex), 'CGColor'))
}

// native_set_box_background paints what a BoxStyle puts beneath its borders: the
// solid fill at its opacity or a CAGradientLayer, and the drop shadow.
fn native_set_box_background(view NativeView, box BoxStyle) {
	macos.msg_void_bool(view, 'setWantsLayer:', true)
	layer := macos.msg_id(view, 'layer')
	transaction := macos.Id(macos.get_class('CATransaction'))
	macos.msg_void(transaction, 'begin')
	macos.msg_void_bool(transaction, 'setDisableActions:', true)
	opacity := box_fill_opacity(box)
	// A control draws its title in its own layer, beneath any sublayer, so only
	// views take a gradient; a button keeps its solid fill.
	gradient := box_has_gradient(box)
		&& !darwin_msg_bool_id(view, 'isKindOfClass:', macos.get_class('NSControl'))
	if gradient {
		macos.msg_void1(layer, 'setBackgroundColor:', macos.Id(unsafe { nil }))
		native_set_gradient_layer(view, layer, box, opacity)
	} else {
		native_hide_gradient_layer(view)
		fill := if opacity <= 0 {
			macos.Id(unsafe { nil })
		} else if opacity < 1 {
			macos.msg_id(macos.msg_id_f64(native_color(box.bg), 'colorWithAlphaComponent:',
				opacity), 'CGColor')
		} else {
			macos.msg_id(native_color(box.bg), 'CGColor')
		}
		macos.msg_void1(layer, 'setBackgroundColor:', fill)
	}
	native_set_layer_shadow(view, layer, box)
	macos.msg_void(transaction, 'commit')
}

fn native_gradient_key() voidptr {
	return voidptr(macos.sel('ui2_gradient_assoc'))
}

// The gradient is a sublayer kept behind the subviews' layers and the borders by
// its z position, sized to the view and rounded like it, since a shadowed box
// cannot clip its sublayers.
fn native_set_gradient_layer(view NativeView, layer macos.Id, box BoxStyle, opacity f64) {
	mut gradient := NativeView(macos.get_associated_object(view, native_gradient_key()))
	if native_is_nil(gradient) {
		gradient = macos.msg_id(macos.alloc('CAGradientLayer'), 'init')
		macos.msg_void_f64(gradient, 'setZPosition:', -1000)
		native_set_associated_object(view, native_gradient_key(), gradient)
		macos.release(gradient)
	}
	if macos.msg_id(gradient, 'superlayer') != layer {
		macos.msg_void1(layer, 'addSublayer:', gradient)
	}
	layer_bounds := macos.msg_rect(view, 'bounds')
	macos.msg_void_rect(gradient, 'setFrame:', layer_bounds)
	macos.msg_void_f64(gradient, 'setCornerRadius:', box.radius)
	stops := gradient_sorted_stops(box.gradient)
	colors := macos.msg_id(macos.alloc('NSMutableArray'), 'init')
	locations := macos.msg_id(macos.alloc('NSMutableArray'), 'init')
	for stop in stops {
		color := macos.msg_id_f64(native_color(stop.color), 'colorWithAlphaComponent:', stop.opacity * opacity)
		macos.msg_void1(colors, 'addObject:', macos.msg_id(color, 'CGColor'))
		macos.msg_void1(locations, 'addObject:', macos.msg_id_f64(macos.get_class('NSNumber'),
			'numberWithDouble:', stop.position))
	}
	macos.msg_void1(gradient, 'setColors:', colors)
	macos.msg_void1(gradient, 'setLocations:', locations)
	macos.release(colors)
	macos.release(locations)
	// The gradient runs along a line in the box's top-left based points; the layer
	// takes its ends as fractions of its bounds, with y up unless the view flips it.
	line := gradient_line(box.gradient.angle, layer_bounds.width, layer_bounds.height)
	w := if layer_bounds.width > 0 { layer_bounds.width } else { 1.0 }
	h := if layer_bounds.height > 0 { layer_bounds.height } else { 1.0 }
	sx, sy, ex, ey := gradient_unit_points(line, w, h)
	flipped := macos.msg_bool(view, 'isFlipped')
	y0 := if flipped { sy } else { 1 - sy }
	y1 := if flipped { ey } else { 1 - ey }
	darwin_msg_void_point(gradient, 'setStartPoint:', darwin_point(sx, y0))
	darwin_msg_void_point(gradient, 'setEndPoint:', darwin_point(ex, y1))
	macos.msg_void_bool(gradient, 'setHidden:', false)
}

fn native_hide_gradient_layer(view NativeView) {
	gradient := NativeView(macos.get_associated_object(view, native_gradient_key()))
	if !native_is_nil(gradient) {
		macos.msg_void_bool(gradient, 'setHidden:', true)
	}
}

// A layer-backed view owns its layer's shadow through its NSShadow and resets the
// layer's shadow opacity whenever it has none, so the shadow is given to the view.
// The rounded shadow path then lets CoreAnimation draw it from the box's shape
// rather than from its rendered content, which a transparent box does not have.
fn native_set_layer_shadow(view NativeView, layer macos.Id, box BoxStyle) {
	if !box_has_shadow(box) {
		if !objc_is_nil(macos.msg_id(view, 'shadow')) {
			macos.msg_void1(view, 'setShadow:', objc_nil())
		}
		return
	}
	shadow := box.shadow
	ns_shadow := macos.msg_id(macos.alloc('NSShadow'), 'init')
	macos.msg_void1(ns_shadow, 'setShadowColor:', macos.msg_id_f64(native_color(shadow.color),
		'colorWithAlphaComponent:', unit_clamp(shadow.opacity)))
	// AppKit hands the blur radius to CoreAnimation, whose radius is the blur's
	// standard deviation: about half the CSS-style blur the box declares.
	macos.msg_void_f64(ns_shadow, 'setShadowBlurRadius:', if shadow.blur > 0 { shadow.blur / 2 } else { 0.0 })
	// NSShadow measures its offset upward, whatever the view's flipping.
	darwin_msg_void_point(ns_shadow, 'setShadowOffset:', darwin_point(shadow.x, -shadow.y))
	macos.msg_void1(view, 'setShadow:', ns_shadow)
	macos.release(ns_shadow)
	layer_bounds := macos.msg_rect(view, 'bounds')
	C.ui2_macos_set_shadow_path(layer, -shadow.spread, -shadow.spread, layer_bounds.width + 2 * shadow.spread,
		layer_bounds.height + 2 * shadow.spread, box.radius + shadow.spread)
}

// A rounded box clips its subviews to its corners, except when it casts a shadow:
// a layer that masks to its bounds masks its own shadow away too.
fn native_box_clips(box BoxStyle) bool {
	return box.radius > 0 && !box_has_shadow(box)
}

fn native_set_corner_radius(view NativeView, radius f64) {
	macos.msg_void_bool(view, 'setWantsLayer:', true)
	layer := macos.msg_id(view, 'layer')
	macos.msg_void_f64(layer, 'setCornerRadius:', radius)
	macos.msg_void_bool(layer, 'setMasksToBounds:', radius > 0)
}

fn native_set_box_corners(view NativeView, box BoxStyle) {
	macos.msg_void_bool(view, 'setWantsLayer:', true)
	layer := macos.msg_id(view, 'layer')
	macos.msg_void_f64(layer, 'setCornerRadius:', box.radius)
	macos.msg_void_bool(layer, 'setMasksToBounds:', native_box_clips(box))
}

fn native_set_border_layer(view NativeView, side string, frame NativeRect, color u32, visible bool) {
	key := native_border_key(side)
	mut border := NativeView(macos.get_associated_object(view, key))
	if !visible {
		if !native_is_nil(border) {
			macos.msg_void_bool(border, 'setHidden:', true)
		}
		return
	}
	parent_layer := macos.msg_id(view, 'layer')
	if native_is_nil(border) {
		border = macos.msg_id(macos.alloc('CALayer'), 'init')
		native_set_associated_object(view, key, border)
		macos.release(border)
	}
	// A native control can replace its backing layer while its style changes.
	// Attach only when needed so routine refreshes do not reorder sublayers.
	if macos.msg_id(border, 'superlayer') != parent_layer {
		macos.msg_void1(parent_layer, 'addSublayer:', border)
	}
	macos.msg_void_rect(border, 'setFrame:', appkit_rect(frame))
	macos.msg_void1(border, 'setBackgroundColor:', macos.msg_id(native_color(color), 'CGColor'))
	macos.msg_void_bool(border, 'setHidden:', false)
}

fn native_set_box_borders(view NativeView, box BoxStyle) {
	view_bounds := macos.msg_rect(view, 'bounds')
	left := box_border_width(box.border_left, view_bounds.width)
	top := box_border_width(box.border_top, view_bounds.height)
	right := box_border_width(box.border_right, view_bounds.width)
	bottom := box_border_width(box.border_bottom, view_bounds.height)
	rounded := box_rounded_border(box)
	if (left <= 0 && top <= 0 && right <= 0 && bottom <= 0) || rounded > 0 {
		for side in ['left', 'top', 'right', 'bottom'] {
			native_set_border_layer(view, side, NativeRect{}, box.border_color, false)
		}
	}
	if left <= 0 && top <= 0 && right <= 0 && bottom <= 0 {
		macos.msg_void_f64(macos.msg_id(view, 'layer'), 'setBorderWidth:', 0)
		return
	}
	macos.msg_void_bool(view, 'setWantsLayer:', true)
	layer := macos.msg_id(view, 'layer')
	if box.radius > 0 {
		macos.msg_void_f64(layer, 'setCornerRadius:', box.radius)
		macos.msg_void_bool(layer, 'setMasksToBounds:', native_box_clips(box))
	}
	// An even border on a rounded box is the layer's own, which follows the
	// corners; straight side layers would leave them bare.
	if rounded > 0 {
		macos.msg_void_f64(layer, 'setBorderWidth:', rounded)
		macos.msg_void1(layer, 'setBorderColor:', macos.msg_id(native_color(box.border_color), 'CGColor'))
		return
	}
	macos.msg_void_f64(layer, 'setBorderWidth:', 0)
	transaction := macos.Id(macos.get_class('CATransaction'))
	macos.msg_void(transaction, 'begin')
	macos.msg_void_bool(transaction, 'setDisableActions:', true)
	flipped := macos.msg_bool(view, 'isFlipped')
	top_y := if flipped { 0.0 } else { view_bounds.height - top }
	bottom_y := if flipped { view_bounds.height - bottom } else { 0.0 }
	native_set_border_layer(view, 'left', native_rect(0, 0, left, view_bounds.height),
		box.border_color, left > 0)
	native_set_border_layer(view, 'top', native_rect(0, top_y, view_bounds.width, top),
		box.border_color, top > 0)
	native_set_border_layer(view, 'right', native_rect(view_bounds.width - right, 0, right,
		view_bounds.height), box.border_color, right > 0)
	native_set_border_layer(view, 'bottom', native_rect(0, bottom_y, view_bounds.width, bottom),
		box.border_color, bottom > 0)
	macos.msg_void(transaction, 'commit')
}

fn native_font(size f64, bold bool, italic bool) NativeView {
	return NativeView(native_font_object(size, bold, italic))
}

// Native text areas used to ignore TextStyle.font_family and always install
// the system face. Keep the same weight/italic base, then resolve the declared
// family through the text formatting helper used by rich text operations.
fn native_text_style_font(style TextStyle) NativeView {
	base := macos.Id(native_font(style.size, style.bold, style.italic))
	return NativeView(native_font_with_family(base, style.font_family, style.size))
}

@[export: 'ui2_view_is_flipped']
fn ui2_view_is_flipped(_self voidptr, _cmd voidptr) bool {
	return true
}

@[export: 'ui2_app_should_terminate_after_last_window_closed']
fn ui2_app_should_terminate_after_last_window_closed(_self voidptr, _cmd voidptr, _sender voidptr) bool {
	return true
}

@[export: 'ui2_app_did_finish_launching']
fn ui2_app_did_finish_launching(_self voidptr, _cmd voidptr, _notification voidptr) {
	mut st := state()
	// The menu bar and the tray can be declared before the app is up; install
	// whatever was declared now that AppKit can accept it. The menu bar goes in
	// either way, since macOS needs its application menu to handle Cmd+Q.
	install_declared_menus()
	frame := native_rect(120, 120, f64(st.run_config.width), f64(st.run_config.height))
	st.window = native_new_window(frame, st.run_config.title)
	// The handle published by run_window is nil on macOS because the window
	// only exists once the app has finished launching; publish the real
	// NSWindow now so native_window_handle() reports it to embedders.
	menu_update_window(st.window)
	native_set_content_min_size(st.window, f64(st.run_config.min_width),
		f64(st.run_config.min_height))
	// The app delegate doubles as window delegate for windowDidResize:
	macos.msg_void1(st.window, 'setDelegate:', st.app_delegate)
	root_frame := native_rect(0, 0, f64(st.run_config.width), f64(st.run_config.height))
	st.root_view = native_new_flipped_view(root_frame, BoxStyle{
		bg: 0xffffff
	})
	C.ui2_macos_add_tracking_area(st.root_view)
	native_register_drop_types(st.root_view)
	native_set_content_view(st.window, st.root_view)
	macos.release(st.root_view)
	if native_is_nil(st.button_handler) {
		st.button_handler = native_new_object('UI2ButtonHandler')
	}
	native_make_key_and_order_front(st.window)
	apply_window_level()
	native_activate()
	refresh()
	// Before the window is first shown, so that one which hides the title bar does it
	// without the bar flashing up.
	run_frame_callbacks()
	fire_window_ready()
}

fn fire_pointer_event(native NativeView, phase string, event voidptr) {
	mut st := state()
	pressed := st.pointer_button_down
	button_moved := st.pointer_button_moved
	pressed_id := st.pointer_button_id
	if phase == 'up' {
		st.pointer_button_down = 0
		st.pointer_button_moved = false
		st.pointer_button_id = ''
	}
	// A non-interactive child (e.g. a label or icon image) sits on top of its pointer
	// view and receives the click first. Walk up the view hierarchy to the
	// nearest registered pointer target so the enclosing button still fires.
	mut target := NativeView(voidptr(native))
	mut id := st.pointer_ids[u64(voidptr(target))] or { '' }
	for id.len == 0 {
		target = NativeView(macos.msg_id(target, 'superview'))
		if native_is_nil(target) {
			return
		}
		id = st.pointer_ids[u64(voidptr(target))] or { '' }
	}
	target_key := u64(voidptr(target))
	button_behavior := st.pointer_buttons[target_key] or { false }
	if phase == 'down' {
		st.pointer_button_down = if button_behavior { target_key } else { 0 }
		st.pointer_button_moved = false
		st.pointer_button_id = if button_behavior { id } else { '' }
		if button_behavior {
			start := native_event_point(st.root_view, event)
			st.pointer_button_x = start.x
			st.pointer_button_y = start.y
		}
	}
	if phase == 'drag' && button_behavior && pressed == target_key {
		current := native_event_point(st.root_view, event)
		dx := current.x - st.pointer_button_x
		dy := current.y - st.pointer_button_y
		if dx * dx + dy * dy > 100 {
			st.pointer_button_moved = true
		}
	}
	if phase == 'drag' && !(st.pointer_draggable[target_key] or { false }) {
		return
	}
	if voidptr(st.event_handler) == unsafe { nil } {
		return
	}
	mut should_activate := false
	if phase == 'up' && button_behavior && pressed == target_key && !button_moved {
		point := native_event_point(target, event)
		target_bounds := macos.msg_rect(target, 'bounds')
		should_activate = point.x >= target_bounds.x
			&& point.x <= target_bounds.x + target_bounds.width && point.y >= target_bounds.y
			&& point.y <= target_bounds.y + target_bounds.height
	}
	handler := st.event_handler
	emit_pointer := (st.pointer_clickable[target_key] or { false })
		|| (st.pointer_draggable[target_key] or { false })
	if emit_pointer {
		point := native_event_point(st.root_view, event)
		handler('pointer:${phase}:${id}:${point.x}:${point.y}')
	}
	if should_activate && pressed_id.len > 0 {
		handler(pressed_id)
	}
}

@[export: 'ui2_pointer_mouse_down']
fn ui2_pointer_mouse_down(self voidptr, _cmd voidptr, event voidptr) {
	previous := enter_view(self)
	defer { leave_state(previous) }
	fire_pointer_event(NativeView(self), 'down', event)
}

@[export: 'ui2_pointer_mouse_dragged']
fn ui2_pointer_mouse_dragged(self voidptr, _cmd voidptr, event voidptr) {
	previous := enter_view(self)
	defer { leave_state(previous) }
	fire_pointer_event(NativeView(self), 'drag', event)
}

@[export: 'ui2_pointer_mouse_up']
fn ui2_pointer_mouse_up(self voidptr, _cmd voidptr, event voidptr) {
	previous := enter_view(self)
	defer { leave_state(previous) }
	fire_pointer_event(NativeView(self), 'up', event)
}

@[export: 'ui2_pointer_accessibility_press']
fn ui2_pointer_accessibility_press(self voidptr, _cmd voidptr) bool {
	previous := enter_view(self)
	defer { leave_state(previous) }
	st := state()
	pointer := u64(self)
	if (!(st.pointer_buttons[pointer] or { false }) && !(st.pointer_draggable[pointer] or { false })) || voidptr(st.event_handler) == unsafe { nil } {
		return false
	}
	id := st.pointer_ids[pointer] or { return false }
	st.event_handler(id)
	return true
}

@[export: 'ui2_pointer_reset_cursor_rects']
fn ui2_pointer_reset_cursor_rects(self voidptr, _cmd voidptr) {
	previous := enter_view(self)
	defer { leave_state(previous) }
	st := state()
	cursor := st.cursor_ids[u64(self)] or { return }
	if cursor.len == 0 {
		return
	}
	native_add_cursor_rect(self, cursor)
}

@[export: 'ui2_dragging_entered']
fn ui2_dragging_entered(self voidptr, _cmd voidptr, _dragging_info voidptr) u64 {
	previous := enter_view(self)
	defer { leave_state(previous) }
	st := state()
	return if voidptr(st.drop_handler) == unsafe { nil } { u64(0) } else { u64(1) }
}

@[export: 'ui2_perform_drag_operation']
fn ui2_perform_drag_operation(self voidptr, _cmd voidptr, dragging_info voidptr) bool {
	previous := enter_view(self)
	defer { leave_state(previous) }
	st := state()
	if voidptr(st.drop_handler) == unsafe { nil } {
		return false
	}
	paths := native_dragging_file_paths(dragging_info, 256)
	dropped_text := native_dragging_text(dragging_info)
	point := native_dragging_point(self, dragging_info)
	st.drop_handler(DropEvent{
		paths: paths
		text: dropped_text
		x: point.x
		y: point.y
	})
	return paths.len > 0 || dropped_text.len > 0
}

@[export: 'ui2_button_tap']
fn ui2_button_tap(self voidptr, _cmd voidptr, sender voidptr) {
	previous := enter_handler(self)
	defer { leave_state(previous) }
	st := state()
	native := NativeView(sender)
	pointer := u64(voidptr(native))
	commit_macos_toggle_button(pointer, native)
	if voidptr(st.event_handler) == unsafe { nil } {
		return
	}
	id := st.control_ids[pointer] or { '' }
	if id.len > 0 {
		if spec := st.slider_specs[pointer] {
			native_snap_slider_value(native, spec)
		}
		native_finish_button_action(native, st.checkbox_controls[pointer] or { false })
		st.event_handler(id)
		return
	}
}

@[export: 'ui2_control_text_changed']
fn ui2_control_text_changed(self voidptr, _cmd voidptr, notification voidptr) {
	previous := enter_handler(self)
	defer { leave_state(previous) }
	st := state()
	if voidptr(st.event_handler) == unsafe { nil } {
		return
	}
	field := macos.msg_id(macos.Id(notification), 'object')
	id := st.control_change_ids[u64(voidptr(field))] or { '' }
	if id.len > 0 {
		st.event_handler(id)
	}
}

@[export: 'ui2_control_do_command']
fn ui2_control_do_command(self voidptr, _cmd voidptr, control voidptr, _text_view voidptr, command voidptr) bool {
	previous := enter_handler(self)
	defer { leave_state(previous) }
	mut st := state()
	if u64(control) !in st.control_change_ids {
		return false
	}
	modifiers := native_current_event_modifier_flags()
	key := text_command_key(command, modifiers) or { return false }
	// The field editor turns Backspace and Delete into commands before any key
	// handler sees them, so on_key_event is offered the key here, and a handler
	// that consumes it (moving back from an empty code cell, say) keeps the field
	// from acting on it.
	if key in ['backspace', 'forward_delete'] {
		if voidptr(st.key_event_handler) == unsafe { nil } {
			return false
		}
		st.key_consumed = false
		st.key_event_handler(KeyEvent{
			code:  if key == 'backspace' { KeyCode.backspace } else { KeyCode.delete }
			shift: modifiers & 0x20000 != 0
			ctrl:  modifiers & 0x40000 != 0
			alt:   modifiers & 0x80000 != 0
			cmd:   modifiers & 0x100000 != 0
		})
		consumed := st.key_consumed
		st.key_consumed = false
		return consumed
	}
	if voidptr(st.key_handler) == unsafe { nil } || (key != 'tab' && key != 'shift+tab') {
		return false
	}
	st.key_consumed = false
	st.key_handler(key)
	consumed := st.key_consumed
	st.key_consumed = false
	return consumed
}

// ui2_text_view_undo_manager gives each text view an undo manager of its own,
// instead of the window's shared one. Views come and go as the tree is
// rebuilt (a code editor per open file, say), and an undo stack shared by
// the window kept the typing of views already freed: Cmd+Z then undid into
// freed memory. A view's own manager is released with the view.
@[export: 'ui2_text_view_undo_manager']
fn ui2_text_view_undo_manager(self voidptr, _cmd voidptr, tv voidptr) voidptr {
	previous := enter_handler(self)
	defer { leave_state(previous) }
	mut st := state()
	key := u64(tv)
	if um := st.undo_managers[key] {
		return um
	}
	um := voidptr(native_new_object('NSUndoManager'))
	st.undo_managers[key] = um
	return um
}

// native_text_view_undo undoes (or redoes) the last change in a text view
// that has its own undo manager. It returns false for any other view, so
// the caller can send the action on as before.
fn native_text_view_undo(view voidptr, redo bool) bool {
	if view == unsafe { nil } {
		return false
	}
	um := state().undo_managers[u64(view)] or { return false }
	if redo {
		if macos.msg_bool(macos.Id(um), 'canRedo') {
			macos.msg_void(macos.Id(um), 'redo')
		}
	} else if macos.msg_bool(macos.Id(um), 'canUndo') {
		macos.msg_void(macos.Id(um), 'undo')
	}
	return true
}

@[export: 'ui2_text_view_changed']
fn ui2_text_view_changed(self voidptr, _cmd voidptr, notification voidptr) {
	previous := enter_handler(self)
	defer { leave_state(previous) }
	st := state()
	if voidptr(st.event_handler) == unsafe { nil } {
		return
	}
	tv := macos.msg_id(macos.Id(notification), 'object')
	id := st.textview_action_ids[u64(voidptr(tv))] or { return }
	st.event_handler(id)
}

@[export: 'ui2_text_view_do_command']
fn ui2_text_view_do_command(self voidptr, _cmd voidptr, text_view voidptr, command voidptr) bool {
	previous := enter_handler(self)
	defer { leave_state(previous) }
	mut st := state()
	if voidptr(st.key_handler) == unsafe { nil } {
		return false
	}
	key := text_command_key(command, native_current_event_modifier_flags()) or { return false }
	id := st.textview_ids[u64(text_view)] or { return false }
	boundary_noop := text_command_boundary_noop(text_view, key)
	st.text_key_consumed = false
	st.key_handler('text:${id}:${key}')
	consumed := st.text_key_consumed || boundary_noop
	st.text_key_consumed = false
	return consumed
}

@[export: 'ui2_text_view_clicked_on_link']
fn ui2_text_view_clicked_on_link(self voidptr, _cmd voidptr, text_view voidptr, link voidptr, _char_index u64) bool {
	previous := enter_handler(self)
	defer { leave_state(previous) }
	st := state()
	if voidptr(st.event_handler) == unsafe { nil } {
		return false
	}
	id := st.textview_ids[u64(text_view)] or { return false }
	target := macos.utf8_string(macos.msg_id(macos.Id(link), 'description'))
	if target.len == 0 {
		return false
	}
	st.event_handler('link:${id}:${base64.encode_str(target)}')
	return true
}

fn text_command_key(command voidptr, modifiers u64) ?string {
	selector := macos.Sel(command)
	shift := modifiers & 0x20000 != 0
	if selector == macos.sel('deleteBackward:') {
		return 'backspace'
	}
	if selector == macos.sel('deleteForward:') {
		return 'forward_delete'
	}
	if selector == macos.sel('insertLineBreak:') {
		return 'line_break'
	}
	if selector == macos.sel('insertNewline:') || selector == macos.sel('insertParagraphSeparator:') {
		return if shift { 'line_break' } else { 'enter' }
	}
	if selector == macos.sel('insertTab:') {
		return if shift { 'shift+tab' } else { 'tab' }
	}
	if selector == macos.sel('insertBacktab:') {
		return 'shift+tab'
	}
	return none
}

fn text_command_boundary_noop(text_view voidptr, key string) bool {
	selected := native_text_view_selected_range(text_view)
	if selected.length > 0 {
		return false
	}
	text_length := native_text_view_text_length(text_view)
	return match key {
		'backspace' { selected.location == 0 }
		'forward_delete' { selected.location >= text_length }
		else { false }
	}
}

@[export: 'ui2_bounds_changed']
fn ui2_bounds_changed(self voidptr, _cmd voidptr, notification voidptr) {
	previous := enter_handler(self)
	defer { leave_state(previous) }
	st := state()
	if voidptr(st.scroll_handler) == unsafe { nil } {
		return
	}
	clip := macos.msg_id(macos.Id(notification), 'object')
	id := st.scroll_ids[u64(voidptr(clip))] or { return }
	st.scroll_handler(id)
}

const ns_event_phase_began = u64(1)
const ns_view_width_sizable = u64(2)
const ns_view_height_sizable = u64(16)

// A scroll view takes every wheel event it is under, including one it has no way to
// follow: along an axis it does not scroll, or further in a direction it is already at
// the end of. That leaves a strip of columns stuck whenever the pointer is over a
// column that scrolls the other way, and a list stalled wherever a list inside it has
// run out. The view a gesture starts on therefore decides once, from the direction the
// gesture sets off in, whether an enclosing Scroll element is the one to move, and
// hands it the whole gesture if so.
@[export: 'ui2_scroll_view_scroll_wheel']
fn ui2_scroll_view_scroll_wheel(self voidptr, _cmd voidptr, event voidptr) {
	previous := enter_view(self)
	defer { leave_state(previous) }
	mut st := state()
	scroll_view := NativeView(self)
	wheel := macos.Id(event)
	handle := u64(self)
	// A wheel click stands alone and is decided each time. A trackpad gesture is decided
	// where it begins and keeps that answer through the momentum that follows it, even
	// once this view has run out partway: scrolling stays with the view it began on, as
	// it does elsewhere on macOS. AppKit follows a gesture from its beginning to its end,
	// so handing the rest of one over would give the view around this one a gesture with
	// no beginning and leave this one without the end that settles its rubber band.
	phase := macos.msg_u64(wheel, 'phase')
	click := phase == 0 && macos.msg_u64(wheel, 'momentumPhase') == 0
	if phase == ns_event_phase_began || click {
		dx := macos.msg_f64(wheel, 'scrollingDeltaX')
		dy := macos.msg_f64(wheel, 'scrollingDeltaY')
		sideways := dx * dx > dy * dy
		st.scroll_forwarding[handle] = dx * dx != dy * dy
			&& scroll_view_passes_gesture(scroll_view, sideways, if sideways { dx } else { dy })
	}
	if st.scroll_forwarding[handle] or { false } {
		next := macos.msg_id(scroll_view, 'nextResponder')
		if !native_is_nil(next) {
			macos.msg_void1(next, 'scrollWheel:', wheel)
		}
		return
	}
	if click {
		scroll_view_pass_on_unused(scroll_view, wheel)
	}
	C.ui2_macos_msg_super_void_id(self, voidptr(macos.get_class('NSScrollView')), voidptr(macos.sel('scrollWheel:')),
		event)
}

// scroll_view_scrolls_axis reports whether a scroll view has anywhere to go along an
// axis: its mode scrolls that axis, and its document is longer than what shows of it.
fn scroll_view_scrolls_axis(scroll NativeView, horizontal bool) bool {
	if !scroll_view_has_axis(scroll, horizontal) {
		return false
	}
	document_view := macos.msg_id(scroll, 'documentView')
	if native_is_nil(document_view) {
		return false
	}
	document := macos.msg_rect(document_view, 'frame')
	visible := macos.msg_rect(macos.msg_id(scroll, 'contentView'), 'bounds')
	return if horizontal {
		document.width > visible.width + 0.5
	} else {
		document.height > visible.height + 0.5
	}
}

// scroll_view_room is how much of a distance along an axis a scroll view has room for:
// all of it, what is left before the end it heads for, or none. The distance is a
// change in offset, positive towards the end of the content. Documents are flipped
// views, so the vertical offset grows downwards the way the horizontal one grows to
// the right.
fn scroll_view_room(scroll NativeView, horizontal bool, distance f64) f64 {
	if !scroll_view_scrolls_axis(scroll, horizontal) {
		return 0
	}
	document := macos.msg_rect(macos.msg_id(scroll, 'documentView'), 'frame')
	visible := macos.msg_rect(macos.msg_id(scroll, 'contentView'), 'bounds')
	offset := if horizontal { visible.x } else { visible.y }
	maximum := if horizontal {
		document.width - visible.width
	} else {
		document.height - visible.height
	}
	room := if distance > 0 { maximum - offset } else { offset }
	if room <= 0.5 {
		return 0
	}
	if distance > 0 {
		return if distance < room { distance } else { room }
	}
	return if -distance < room { distance } else { -room }
}

// scroll_view_can_move reports whether a scroll view can follow a wheel delta along an
// axis: it has a range there, and is not already at the end the delta pushes towards.
// A positive delta carries the content with it, back towards its start.
fn scroll_view_can_move(scroll NativeView, horizontal bool, delta f64) bool {
	return scroll_view_room(scroll, horizontal, -delta) != 0
}

fn scroll_view_enclosing(scroll NativeView) NativeView {
	return macos.msg_id(macos.msg_id(scroll, 'superview'), 'enclosingScrollView')
}

// scroll_view_passes_gesture reports whether a gesture starting on a scroll view
// belongs to a scroll view around it: this one cannot follow it and one of those can.
// Content that fits counts as unable to follow, the same as an axis the mode leaves
// out, and so does a view already at the end the gesture heads for, so a pane does
// not hold on to a gesture the pane around it could use. With no one to take it the
// gesture stays where it began.
fn scroll_view_passes_gesture(scroll NativeView, horizontal bool, delta f64) bool {
	if scroll_view_can_move(scroll, horizontal, delta) {
		return false
	}
	mut parent := scroll_view_enclosing(scroll)
	for !native_is_nil(parent) {
		if scroll_view_can_move(parent, horizontal, delta) {
			return true
		}
		parent = scroll_view_enclosing(parent)
	}
	return false
}

// scroll_view_pass_on_unused gives the views around a scroll view the part of a wheel
// click that it has no room for. AppKit moves the view itself once the click is handed
// to it, as far as its end, and the rest of the step would be dropped there. How far a
// click goes is the distance the device reports, or that many of the view's own lines
// when it reports lines. Each view around it that can still move takes what it has
// room for in turn, the way the custom renderer walks its scroll chain.
fn scroll_view_pass_on_unused(scroll NativeView, wheel macos.Id) {
	precise := macos.msg_bool(wheel, 'hasPreciseScrollingDeltas')
	for horizontal in [true, false] {
		delta := macos.msg_f64(wheel, if horizontal { 'scrollingDeltaX' } else { 'scrollingDeltaY' })
		if delta == 0 {
			continue
		}
		line := if precise {
			1.0
		} else {
			macos.msg_f64(scroll, if horizontal { 'horizontalLineScroll' } else { 'verticalLineScroll' })
		}
		// A positive delta carries the content with it, back towards its start.
		mut remaining := -delta * line
		remaining -= scroll_view_room(scroll, horizontal, remaining)
		mut parent := scroll_view_enclosing(scroll)
		for remaining != 0 && !native_is_nil(parent) {
			taken := scroll_view_room(parent, horizontal, remaining)
			if taken != 0 {
				scroll_view_move(parent, horizontal, taken)
				remaining -= taken
			}
			parent = scroll_view_enclosing(parent)
		}
	}
}

// scroll_view_move shifts a scroll view along an axis by a distance it has room for.
fn scroll_view_move(scroll NativeView, horizontal bool, distance f64) {
	visible := macos.msg_rect(macos.msg_id(scroll, 'contentView'), 'bounds')
	macos.msg_void_rect(macos.msg_id(scroll, 'documentView'), 'scrollRectToVisible:', macos.rect(visible.x +
		if horizontal { distance } else { 0.0 }, visible.y + if horizontal { 0.0 } else { distance },
		visible.width, visible.height))
}

@[export: 'ui2_window_did_resize']
fn ui2_window_did_resize(_self voidptr, _cmd voidptr, notification voidptr) {
	previous := enter_window(NativeView(macos.msg_id(macos.Id(notification), 'object')))
	defer { leave_state(previous) }
	refresh()
	fire_window_resize()
}

@[export: 'ui2_window_key_down']
fn ui2_window_key_down(self voidptr, _cmd voidptr, event voidptr) {
	previous := enter_window(NativeView(self))
	defer { leave_state(previous) }
	if dispatch_typed_key_event(macos.Id(event)) {
		return
	}
	st := state()
	if voidptr(st.key_handler) == unsafe { nil } {
		return
	}
	st.key_handler(key_event_string(macos.Id(event)))
}

@[export: 'ui2_window_perform_key_equiv']
fn ui2_window_perform_key_equiv(self voidptr, _cmd voidptr, event voidptr) bool {
	previous := enter_window(NativeView(self))
	defer { leave_state(previous) }
	if dispatch_typed_key_event(macos.Id(event)) {
		return true
	}
	s := key_event_string(macos.Id(event))
	if s == 'cmd+v' && native_pasteboard_has_image() {
		st := state()
		if voidptr(st.key_handler) != unsafe { nil } {
			st.key_handler(s)
			return true
		}
	}
	return dispatch_command_key(s)
}

// dispatch_command_key offers a command key to the app and to the focused
// native control, and reports whether either took it.
fn dispatch_command_key(s string) bool {
	if dispatch_pre_native_command_key(s) {
		return true
	}
	if handle_native_edit_key(s) {
		return true
	}
	st := state()
	if voidptr(st.key_handler) == unsafe { nil } || !s.starts_with('cmd+') || s == 'cmd+q' {
		return false
	}
	// The app already had its look at a copy, before the native control. It
	// still counts as taken: passed on, it would come back as a key down.
	if s != 'cmd+c' {
		st.key_handler(s)
	}
	return true
}

fn dispatch_typed_key_event(event macos.Id) bool {
	mut st := state()
	if voidptr(st.key_event_handler) == unsafe { nil } {
		return false
	}
	st.key_consumed = false
	st.key_event_handler(appkit_key_event(event))
	consumed := st.key_consumed
	st.key_consumed = false
	return consumed
}

// dispatch_pre_native_command_key gives the app the first look at keys a
// focused field would otherwise take: undo and redo, quitting, and copying,
// so an app can copy a selection of its own (a text view's, say) while a
// text field has the focus. The app calls consume_key when it handled one.
fn dispatch_pre_native_command_key(key string) bool {
	if key !in ['cmd+z', 'cmd+shift+z', 'cmd+y', 'cmd+q', 'cmd+c'] {
		return false
	}
	mut st := state()
	if voidptr(st.key_handler) == unsafe { nil } {
		return false
	}
	st.key_consumed = false
	st.key_handler(key)
	consumed := st.key_consumed
	st.key_consumed = false
	return consumed
}

fn handle_native_edit_key(key string) bool {
	// A text view keeps its typing in an undo manager of its own (see
	// ui2_text_view_undo_manager), but undo: sent up the responder chain is
	// answered by the window, with the window's manager: Cmd+Z found
	// nothing to undo. Undo in the focused text view's own manager.
	if key in ['cmd+z', 'cmd+y', 'cmd+shift+z'] {
		st := state()
		if !native_is_nil(st.window) {
			focused := macos.msg_id(st.window, 'firstResponder')
			if native_text_view_undo(focused, key != 'cmd+z') {
				return true
			}
		}
	}
	command := match key {
		'cmd+a' { 0 }
		'cmd+x' { 1 }
		'cmd+c' { 2 }
		'cmd+v' { 3 }
		'cmd+z' { 4 }
		'cmd+y', 'cmd+shift+z' { 5 }
		else {
			return false
		}
	}

	return native_app_send_edit_command(command)
}

fn appkit_key_code(native_code u64) KeyCode {
	return match native_code {
		0x00 { .a }
		0x01 { .s }
		0x02 { .d }
		0x03 { .f }
		0x04 { .h }
		0x05 { .g }
		0x06 { .z }
		0x07 { .x }
		0x08 { .c }
		0x09 { .v }
		0x0a { .world_1 }
		0x0b { .b }
		0x0c { .q }
		0x0d { .w }
		0x0e { .e }
		0x0f { .r }
		0x10 { .y }
		0x11 { .t }
		0x12 { ._1 }
		0x13 { ._2 }
		0x14 { ._3 }
		0x15 { ._4 }
		0x16 { ._6 }
		0x17 { ._5 }
		0x18 { .equal }
		0x19 { ._9 }
		0x1a { ._7 }
		0x1b { .minus }
		0x1c { ._8 }
		0x1d { ._0 }
		0x1e { .right_bracket }
		0x1f { .o }
		0x20 { .u }
		0x21 { .left_bracket }
		0x22 { .i }
		0x23 { .p }
		0x24 { .enter }
		0x25 { .l }
		0x26 { .j }
		0x27 { .apostrophe }
		0x28 { .k }
		0x29 { .semicolon }
		0x2a { .backslash }
		0x2b { .comma }
		0x2c { .slash }
		0x2d { .n }
		0x2e { .m }
		0x2f { .period }
		0x30 { .tab }
		0x31 { .space }
		0x32 { .grave_accent }
		0x33 { .backspace }
		0x35 { .escape }
		0x41 { .kp_decimal }
		0x43 { .kp_multiply }
		0x45 { .kp_add }
		0x4b { .kp_divide }
		0x4c { .kp_enter }
		0x4e { .kp_subtract }
		0x51 { .kp_equal }
		0x52 { .kp_0 }
		0x53 { .kp_1 }
		0x54 { .kp_2 }
		0x55 { .kp_3 }
		0x56 { .kp_4 }
		0x57 { .kp_5 }
		0x58 { .kp_6 }
		0x59 { .kp_7 }
		0x5b { .kp_8 }
		0x5c { .kp_9 }
		0x60 { .f5 }
		0x61 { .f6 }
		0x62 { .f7 }
		0x63 { .f3 }
		0x64 { .f8 }
		0x65 { .f9 }
		0x67 { .f11 }
		0x69 { .f13 }
		0x6a { .f16 }
		0x6b { .f14 }
		0x6d { .f10 }
		0x6f { .f12 }
		0x71 { .f15 }
		0x72 { .insert }
		0x73 { .home }
		0x74 { .page_up }
		0x75 { .delete }
		0x76 { .f4 }
		0x77 { .end }
		0x78 { .f2 }
		0x79 { .page_down }
		0x7a { .f1 }
		0x7b { .left }
		0x7c { .right }
		0x7d { .down }
		0x7e { .up }
		else { .invalid }
	}
}

fn appkit_key_event(event macos.Id) KeyEvent {
	mods := macos.msg_u64(event, 'modifierFlags')
	return KeyEvent{
		code: appkit_key_code(macos.msg_u64(event, 'keyCode'))
		shift: mods & 0x20000 != 0
		ctrl: mods & 0x40000 != 0
		alt: mods & 0x80000 != 0
		cmd: mods & 0x100000 != 0
	}
}

// key_event_string normalizes an NSEvent into 'cmd+shift+r' style strings.
// Known keys come from the physical AppKit key code, not layout-dependent
// charactersIgnoringModifiers.
fn key_event_string(event macos.Id) string {
	key_event := appkit_key_event(event)
	mut name := key_event.code.name()
	if name.len == 0 {
		name = macos.utf8_string(macos.msg_id(event, 'charactersIgnoringModifiers')).to_lower()
	}
	mut prefix := ''
	if key_event.cmd {
		prefix += 'cmd+'
	}
	if key_event.ctrl {
		prefix += 'ctrl+'
	}
	if key_event.alt {
		prefix += 'alt+'
	}
	if key_event.shift {
		prefix += 'shift+'
	}
	return prefix + name
}
}
