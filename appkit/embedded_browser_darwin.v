// vfmt off
module ui

$if !ui_custom_rendering ? {
import macos

// Mount UI elements into an existing application window. Regions outside
// the mounted elements continue receiving the host application's native input.
pub fn mount_embedded_browser(parent voidptr, elements []Element, handler EventFn) ! {
	previous := enter_state(unsafe { nil })
	defer { leave_state(previous) }
	mut st := state()
	if !native_is_nil(st.window) {
		return error('embedded UI browser controls are already mounted')
	}
	ensure_runtime_classes()
	st.window = macos.msg_id(parent, 'window')
	st.root_view = parent
	mut callbacks := embedded_callbacks()
	callbacks.handler = handler
	st.event_handler = embedded_browser_event
	delegate := macos.msg_id(native_current_app(), 'delegate')
	if !native_is_nil(delegate) {
		macos.add_method(macos.msg_id(delegate, 'class'),
			'applicationShouldHandleReopen:hasVisibleWindows:',
			voidptr(ui2_embedded_application_reopen), 'B@:@B')
		// Refresh AppKit's optional-delegate-method cache after extending the host.
		macos.msg_void1(native_current_app(), 'setDelegate:', delegate)
	}
	st.button_handler = native_new_object('UI2ButtonHandler')
	update_embedded_browser(elements)
}

struct EmbeddedCallbacks {
mut:
	handler EventFn = unsafe { nil }
}
const embedded_callbacks_ = &EmbeddedCallbacks{}
fn embedded_callbacks() &EmbeddedCallbacks { return unsafe { embedded_callbacks_ } }

fn ui2_embedded_application_reopen(_self voidptr, _cmd voidptr, _app voidptr, _visible bool) bool {
	previous := enter_state(unsafe { nil })
	defer { leave_state(previous) }
	if native_is_nil(state().window) { return true }
	embedded_browser_event('host-reopen')
	return false
}

fn embedded_browser_event(event string) {
	mut normalized := event
	if event.starts_with('pointer:') && !macos.msg_bool(state().root_view, 'isFlipped') {
		mut parts := event.split(':')
		if parts.len == 5 {
			parts[4] = (native_bounds(state().root_view).height - parts[4].f64()).str()
			normalized = parts.join(':')
		}
	}
	callbacks := embedded_callbacks()
	if voidptr(callbacks.handler) != unsafe { nil } { callbacks.handler(normalized) }
}

pub fn update_embedded_browser(elements []Element) {
	previous := enter_state(unsafe { nil })
	defer { leave_state(previous) }
	st := state()
	if native_is_nil(st.root_view) { return }
	parent_height := native_bounds(st.root_view).height
	flipped := macos.msg_bool(st.root_view, 'isFlipped')
	mut active := map[string]bool{}
	for i, element in elements {
		frame := element.frame
		placed := Element{
			...element
			frame: Rect{
				...frame
				y: if flipped { frame.y } else { parent_height - frame.y - frame.height }
			}
		}
		key := reconciliation_child_key('', i, placed)
		render_element(st.root_view, placed, key, mut active)
	}
	reconcile_embedded_registrations(elements, mut active)
	remove_stale_nodes(active)
}

fn reconcile_embedded_registrations(elements []Element, mut active map[string]bool) {
	st := state()
	// Settings and panels share UI's control registry, but own separate
	// roots. Host reconciliation must retain those subtrees.
	for key, _ in st.nodes {
		if key == 'ui-embedded-settings' || key.starts_with('ui-embedded-settings/') || key.starts_with('ui-panel/') { active[key] = true }
	}
	mut ids := map[string]bool{}
	collect_embedded_control_ids(elements, mut ids)
	remove_stale_embedded_registrations(active, ids)
}

// UI removes native nodes separately from its control-ID registry. Dynamic
// strips and overflow rows must disappear from both, including after a resize
// moves a surviving ID into a different subtree.
fn collect_embedded_control_ids(elements []Element, mut ids map[string]bool) {
	for element in elements {
		if element.id != '' { ids[element.id] = true }
		collect_embedded_control_ids(element.children, mut ids)
	}
}
fn remove_stale_embedded_registrations(active map[string]bool, ids map[string]bool) {
	mut st := state()
	mut stale := []string{}
	for id, key in st.view_keys {
		if key !in active || (id !in ids && key != 'ui-embedded-settings' && !key.starts_with('ui-embedded-settings/') && !key.starts_with('ui-panel/')) { stale << id }
	}
	for id in stale {
		st.views.delete(id)
		st.view_keys.delete(id)
		st.view_kinds.delete(id)
		st.text_area_direct.delete(id)
		st.label_places.delete(id)
	}
}

// update_embedded_settings renders into a view of the host's. Like panels, settings
// belong to the main window, also when a secondary window's handler shows them.
pub fn update_embedded_settings(parent voidptr, element Element) {
	previous := enter_state(unsafe { nil })
	defer { leave_state(previous) }
	mut active := map[string]bool{}
	render_element(parent, element, 'ui-embedded-settings', mut active)
	remove_stale_nodes_below('ui-embedded-settings', active)
}

pub fn remove_embedded_settings() {
	previous := enter_state(unsafe { nil })
	defer { leave_state(previous) }
	st := state()
	// UI removes native nodes separately from its public control-ID registry.
	clear_subtree_registrations('ui-embedded-settings')
	mut active := map[string]bool{}
	for key, _ in st.nodes {
		if key != 'ui-embedded-settings' && !key.starts_with('ui-embedded-settings/') { active[key] = true }
	}
	// Include the root itself; remove_stale_nodes_below retains its root.
	remove_stale_nodes(active)
}

// embedded_browser_control looks in the window whose handler is running and then in
// the main one, which owns the embedded controls.
pub fn embedded_browser_control(id string) voidptr {
	return embedded_control_state(id).views[id] or { unsafe { nil } }
}

fn embedded_control_state(id string) &RuntimeState {
	st := state()
	return if id in st.views { st } else { main_state() }
}

pub fn embedded_control_attached(id string) bool {
	control := embedded_browser_control(id)
	return !native_is_nil(control) && !native_is_nil(macos.msg_id(control, 'window'))
}

pub fn copy_embedded_text(value string) {
	board := macos.msg_id(macos.get_class('NSPasteboard'), 'generalPasteboard')
	macos.msg_void(board, 'clearContents')
	macos.msg_void2(board, 'setString:forType:', macos.nsstring(value), macos.nsstring('public.utf8-plain-text'))
}

pub fn select_embedded_textbox(id string) {
	previous := enter_state(embedded_control_state(id))
	defer { leave_state(previous) }
	field := embedded_browser_control(id)
	focus(id)
	macos.msg_void1(field, 'selectText:', native_nil_view())
}

// Select a rune range of a focused embedded field, as address completion does.
// AppKit's field editor counts UTF-16 units; the browser counts runes.
pub fn select_embedded_text_range(id string, start int, end int) {
	field := embedded_browser_control(id)
	if native_is_nil(field) { return }
	editor := macos.msg_id(field, 'currentEditor')
	if native_is_nil(editor) { return }
	runes := native_text(field).runes()
	mut location := u64(0)
	mut length := u64(0)
	for index, character in runes {
		units := if u32(character) > 0xffff { u64(2) } else { u64(1) }
		if index < start { location += units } else if index < end { length += units }
	}
	darwin_msg_void_range(editor, 'setSelectedRange:', darwin_range(location, length))
}

// An input method is composing marked text in the field; leave its text alone.
pub fn embedded_text_composing(id string) bool {
	field := embedded_browser_control(id)
	if native_is_nil(field) { return false }
	editor := macos.msg_id(field, 'currentEditor')
	return !native_is_nil(editor) && macos.msg_bool(editor, 'hasMarkedText')
}

pub fn blur_embedded_textbox() {
	st := state()
	// AppKit can temporarily detach its field editor during a submit action.
	macos.msg_void1(st.window, 'makeFirstResponder:', st.root_view)
}

pub fn unmount_embedded_browser() {
	previous := enter_state(unsafe { nil })
	defer { leave_state(previous) }
	mut st := state()
	if native_is_nil(st.window) { return }
	remove_embedded_keys()
	blur_embedded_textbox()
	remove_stale_nodes(map[string]bool{})
	st.views.clear()
	st.view_keys.clear()
	st.view_kinds.clear()
	st.label_places.clear()
	macos.release(st.button_handler)
	st.button_handler = native_nil_view()
	st.window = native_nil_view()
	st.root_view = native_nil_view()
	st.event_handler = EventFn(unsafe { nil })
}

}
