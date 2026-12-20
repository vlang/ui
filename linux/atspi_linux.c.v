module ui

// Opt-in zero-GTK AT-SPI2 bridge for Linux custom-rendered widgets
// (`-d ui_linux_atspi`). Default builds have zero ATK/GLib/GTK dependencies.

$if linux && (ui_linux_atspi ?&& !ui_headless ?) {
	#pkgconfig atk atk-bridge-2.0 glib-2.0 gobject-2.0
	#include <atk/atk.h>
	#include <atk-bridge.h>

	@[typedef]
	struct C.AtkObject {
	mut:
		role int
	}

	@[typedef]
	struct C.AtkStateSet {}

	// Each callback has ATK's exact C type: i32 is C's int, and no return is const.
	@[typedef]
	struct C.AtkObjectClass {
	mut:
		get_n_children fn (&C.AtkObject) i32               = unsafe { nil }
		ref_child      fn (&C.AtkObject, i32) &C.AtkObject = unsafe { nil }
		ref_state_set  fn (&C.AtkObject) &C.AtkStateSet    = unsafe { nil }
	}

	@[typedef]
	struct C.AtkUtilClass {
	mut:
		get_root fn () &C.AtkObject = unsafe { nil }
	}

	fn C.atk_object_get_type() u64
	fn C.atk_util_get_type() u64
	fn C.g_type_register_static_simple(parent u64, name &char, class_size u32, class_init fn (voidptr, voidptr), instance_size u32, instance_init voidptr, flags int) u64
	fn C.g_type_class_ref(kind u64) voidptr
	fn C.g_type_class_unref(klass voidptr)
	fn C.g_object_new(kind u64, first_property &char, ...voidptr) voidptr
	fn C.g_object_ref(obj voidptr) voidptr
	fn C.g_object_unref(obj voidptr)
	fn C.g_object_notify(obj voidptr, property &char)
	fn C.g_signal_emit_by_name(obj voidptr, signal &char, index u32, child voidptr)
	fn C.g_main_context_iteration(context voidptr, may_block int) int
	fn C.g_get_monotonic_time() i64
	fn C.g_usleep(microseconds u64)
	fn C.atk_bridge_adaptor_init(argc voidptr, argv voidptr) int
	fn C.atk_bridge_adaptor_cleanup()
	fn C.atk_object_set_name(obj voidptr, name &char)
	fn C.atk_object_get_parent(obj voidptr) voidptr
	fn C.atk_object_notify_state_change(obj voidptr, state_type u64, value int)
	fn C.atk_object_set_parent(obj voidptr, parent voidptr)
	fn C.atk_object_add_relationship(obj voidptr, relationship int, target voidptr) int
	fn C.atk_object_remove_relationship(obj voidptr, relationship int, target voidptr) int
	fn C.atk_state_set_new() &C.AtkStateSet
	fn C.atk_state_set_add_state(states voidptr, state_type int) int

	// GObject allocates NativeAtkObject outside V's GC, so it holds only C-safe payload.
	// ATK's own fields keep the name and the role.
	struct NativeAtkObject {
	mut:
		parent     C.AtkObject
		state_mask u32
	}

	struct AtspiRuntime {
	mut:
		type_id       u64
		root          voidptr
		util          &C.AtkUtilClass    = unsafe { nil }
		previous_root fn () &C.AtkObject = unsafe { nil }
		// 0 before the first frame, 1 on the accessibility bus, -1 without one.
		bus_state int
		// Short sleeps left after the last answered request.
		hot               int
		tracker           AtspiTreeTracker
		objects           map[string]voidptr
		children          map[voidptr][]voidptr
		described_targets map[string]voidptr
		invalid_ids       map[string]bool
		described_by      map[string]string
	}

	const atspi_runtime_singleton = &AtspiRuntime{}

	fn atspi_cstr(text string) &char {
		return if text == '' { c'' } else { &char(text.str) }
	}

	// Every caller runs on the UI thread, so a plain check registers the type once.
	fn atspi_native_type() u64 {
		mut rt := unsafe { atspi_runtime_singleton }
		if rt.type_id == 0 {
			rt.type_id = C.g_type_register_static_simple(C.atk_object_get_type(), c'UiAtkObject',
				u32(sizeof(C.AtkObjectClass)), atspi_class_init, u32(sizeof(NativeAtkObject)),
				unsafe { nil }, 0)
		}
		return rt.type_id
	}

	fn atspi_class_init(klass voidptr, _ voidptr) {
		mut atk_class := unsafe { &C.AtkObjectClass(klass) }
		atk_class.get_n_children = atspi_n_children
		atk_class.ref_child = atspi_ref_child
		atk_class.ref_state_set = atspi_ref_state_set
	}

	fn atspi_n_children(obj &C.AtkObject) i32 {
		rt := unsafe { atspi_runtime_singleton }
		return i32(unsafe { rt.children[voidptr(obj)].len })
	}

	fn atspi_ref_child(obj &C.AtkObject, index i32) &C.AtkObject {
		rt := unsafe { atspi_runtime_singleton }
		unsafe {
			if index < 0 || index >= rt.children[voidptr(obj)].len {
				return nil
			}
			return &C.AtkObject(C.g_object_ref(rt.children[voidptr(obj)][index]))
		}
	}

	fn atspi_ref_state_set(obj &C.AtkObject) &C.AtkStateSet {
		states := C.atk_state_set_new()
		for state_id in atspi_states_from_mask(unsafe { (&NativeAtkObject(obj)).state_mask }) {
			C.atk_state_set_add_state(states, state_id)
		}
		return states
	}

	fn atspi_root() &C.AtkObject {
		return unsafe { &C.AtkObject(atspi_runtime_singleton.root) }
	}

	fn atspi_new_object(name string, role int, state_mask u32) voidptr {
		obj := C.g_object_new(atspi_native_type(), unsafe { nil })
		mut inst := unsafe { &NativeAtkObject(obj) }
		C.atk_object_set_name(obj, atspi_cstr(name))
		inst.parent.role = role
		inst.state_mask = state_mask
		return obj
	}

	// atspi_live_checked reads the value a mounted toggle shows: a click changes it in
	// the renderer before the application declares it.
	fn atspi_live_checked(id string) ?bool {
		if is_checkbox_active(id) || is_switch_active(id) || is_toggle_active(id) {
			return control_checked(id)
		}
		return none
	}

	// atspi_connect publishes the tree: ATK's root accessor, then the AT-SPI2 bridge.
	// A session without an accessibility bus keeps the objects in the process only.
	fn atspi_connect(mut rt AtspiRuntime) {
		if rt.bus_state != 0 {
			return
		}
		mut util := unsafe { &C.AtkUtilClass(C.g_type_class_ref(C.atk_util_get_type())) }
		rt.util = util
		rt.previous_root = util.get_root
		util.get_root = atspi_root
		on_bus := C.atk_bridge_adaptor_init(unsafe { nil }, unsafe { nil }) == 0
		rt.bus_state = if on_bus { 1 } else { -1 }
	}

	// The bridge's bus connection is a source on GLib's default main context, which
	// nothing else in this backend runs, and the X11 loop sleeps while nothing is
	// scheduled. atspi_frame_sleep caps that sleep while the application is on the
	// bus, so a frame runs atspi_pump: 50 ms, or 1 ms for 200 sleeps after an
	// answered request. Off the bus it returns -1 and the loop sleeps as before.
	fn atspi_frame_sleep() f64 {
		mut rt := unsafe { atspi_runtime_singleton }
		if rt.bus_state != 1 {
			return -1.0
		}
		if rt.hot > 0 {
			rt.hot--
			return 0.001
		}
		return 0.05
	}

	// atspi_pump answers pending AT-SPI2 requests. Frames are at least one swap
	// interval apart and a client asks one question at a time, so after an answer it
	// waits up to 2 ms for the next request, for at most 8 ms of one frame. It returns
	// whether the next frame has to run as well: on the bus, and until a window's
	// first frame has looked for one.
	fn atspi_pump() bool {
		mut rt := unsafe { atspi_runtime_singleton }
		if rt.bus_state != 1 {
			return rt.bus_state == 0
		}
		start := C.g_get_monotonic_time()
		mut answered := i64(0)
		for {
			now := C.g_get_monotonic_time()
			if C.g_main_context_iteration(unsafe { nil }, 0) != 0 {
				answered = now
			} else if answered == 0 || now - answered > 2000 {
				break
			} else {
				C.g_usleep(50)
			}
			if now - start > 8000 {
				break
			}
		}
		if answered != 0 {
			rt.hot = 200
		}
		return true
	}

	// atspi_relink rebuilds every child list in tree order, top-level objects under the
	// application root, reparents moved objects and reports each changed list.
	fn atspi_relink(mut rt AtspiRuntime) {
		mut next := map[voidptr][]voidptr{}
		for id, snap in rt.tracker.entries {
			obj := rt.objects[id] or { continue }
			parent := rt.objects[snap.parent_id] or { rt.root }
			unsafe {
				next[parent] << obj
			}
			if C.atk_object_get_parent(obj) != parent {
				C.atk_object_set_parent(obj, parent)
			}
		}
		prev := rt.children.move()
		// A listener may walk the new lists while a signal is emitted.
		rt.children = next.move()
		mut parents := prev.keys()
		parents << rt.children.keys().filter(it !in prev)
		for parent in parents {
			old := prev[parent] or { []voidptr{} }
			cur := rt.children[parent] or { []voidptr{} }
			if old == cur {
				continue
			}
			mut was := map[voidptr]bool{}
			for child in old {
				was[child] = true
			}
			mut now := map[voidptr]bool{}
			for child in cur {
				now[child] = true
			}
			// Kept children in a new order are reported as removed and added again.
			moved := old.filter(it in now) != cur.filter(it in was)
			for i := old.len - 1; i >= 0; i-- {
				if moved || old[i] !in now {
					C.g_signal_emit_by_name(parent, c'children-changed::remove', u32(i),
						old[i])
				}
			}
			for i, child in cur {
				if moved || child !in was {
					C.g_signal_emit_by_name(parent, c'children-changed::add', u32(i),
						child)
				}
			}
		}
	}

	fn atspi_sync_relation(mut rt AtspiRuntime, owner_id string, obj voidptr, target_id string) {
		if prev := rt.described_targets[owner_id] {
			C.atk_object_remove_relationship(obj, atk_relation_described_by, prev)
			rt.described_targets.delete(owner_id)
		}
		if target := rt.objects[target_id] {
			C.atk_object_add_relationship(obj, atk_relation_described_by, target)
			rt.described_targets[owner_id] = target
		}
	}

	fn atspi_detach_removed(mut rt AtspiRuntime, removed_id string) {
		removed_obj := rt.objects[removed_id] or { return }
		atspi_sync_relation(mut rt, removed_id, removed_obj, '')
		// Clear incoming DESCRIBED_BY links before unreffing removed_obj.
		for owner_id in rt.described_targets.keys() {
			if rt.described_targets[owner_id] or { unsafe { nil } } == removed_obj {
				atspi_sync_relation(mut rt, owner_id, rt.objects[owner_id] or { continue }, '')
			}
		}
		C.atk_object_set_parent(removed_obj, unsafe { nil })
		C.g_object_unref(removed_obj)
		rt.objects.delete(removed_id)
	}

	pub fn atspi_bridge_enabled() bool {
		return true
	}

	pub fn atspi_set_described_by(id string, target_id string) {
		mut rt := unsafe { atspi_runtime_singleton }
		if id == '' || target_id == '' {
			rt.described_by.delete(id)
		} else {
			rt.described_by[id] = target_id
		}
	}

	pub fn atspi_set_invalid(id string, invalid bool) {
		mut rt := unsafe { atspi_runtime_singleton }
		if id == '' || !invalid {
			rt.invalid_ids.delete(id)
		} else {
			rt.invalid_ids[id] = true
		}
	}

	pub fn atspi_sync_frame(root Element, focused_id string, open_dropdown_id string) {
		mut rt := unsafe { atspi_runtime_singleton }
		if isnil(rt.root) {
			rt.root = atspi_new_object(arguments()[0].all_after_last('/'), atk_role_application,
				atspi_state_mask(AtspiStateSnapshot{ visible: true, enabled: true }))
		}
		diff := rt.tracker.sync_tree(root, AtspiSyncState{
			focused_id:       focused_id
			open_dropdown_id: open_dropdown_id
			invalid_ids:      rt.invalid_ids
			described_by:     rt.described_by
			live_checked:     atspi_live_checked
		})
		for snap in diff.added {
			rt.objects[snap.id] = atspi_new_object(snap.name, snap.role, atspi_state_mask(snap))
		}
		for upd in diff.updated {
			obj := rt.objects[upd.id] or { continue }
			mut inst := unsafe { &NativeAtkObject(obj) }
			inst.state_mask = atspi_state_mask(upd.snapshot)
			if upd.name_changed {
				// ATK notifies accessible-name itself when a set name changes.
				C.atk_object_set_name(obj, atspi_cstr(upd.snapshot.name))
			}
			if upd.role_changed {
				inst.parent.role = upd.snapshot.role
				C.g_object_notify(obj, c'accessible-role')
			}
			if upd.described_by_changed {
				atspi_sync_relation(mut rt, upd.id, obj, upd.snapshot.described_by)
			}
			for change in upd.state_changes {
				C.atk_object_notify_state_change(obj, u64(change.state), int(change.value))
			}
		}
		// Removed objects stay alive until their parents have reported them.
		atspi_relink(mut rt)
		// Wire DESCRIBED_BY once every added owner and target exists in rt.objects.
		for owner_id, target_id in rt.described_by {
			if owner_id !in rt.described_targets && target_id in rt.objects {
				atspi_sync_relation(mut rt, owner_id, rt.objects[owner_id] or { continue }, target_id)
			}
		}
		for removed_id in diff.removed {
			atspi_detach_removed(mut rt, removed_id)
		}
		atspi_connect(mut rt)
	}

	pub fn atspi_clear_frame() {
		mut rt := unsafe { atspi_runtime_singleton }
		removed := rt.tracker.clear()
		atspi_relink(mut rt)
		for removed_id in removed {
			atspi_detach_removed(mut rt, removed_id)
		}
		rt.invalid_ids.clear()
		rt.described_by.clear()
		// Nothing answers requests once the window is gone, so leave the bus.
		if rt.bus_state == 1 {
			C.atk_bridge_adaptor_cleanup()
		}
		// The accessor belongs to the process, even when the bus was unavailable.
		// Leave a newer owner's callback alone.
		if !isnil(rt.util) {
			if voidptr(rt.util.get_root) == voidptr(atspi_root) {
				rt.util.get_root = rt.previous_root
			}
			C.g_type_class_unref(rt.util)
			rt.util = unsafe { nil }
			rt.previous_root = unsafe { nil }
		}
		rt.bus_state = 0
		rt.hot = 0
		// The next window gets a new root.
		if !isnil(rt.root) {
			C.g_object_unref(rt.root)
			rt.root = unsafe { nil }
		}
	}
}
