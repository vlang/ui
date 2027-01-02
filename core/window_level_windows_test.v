module ui

fn C.CreateWindowExW(ex_style u32, class_name &u16, title &u16, style u32, x i32, y i32, width i32, height i32, parent voidptr, menu voidptr, instance voidptr, param voidptr) voidptr
fn C.DestroyWindow(window voidptr) i32
fn C.GetActiveWindow() voidptr
fn C.GetWindow(window voidptr, command u32) voidptr
fn C.GetWindowLongW(window voidptr, index i32) i32
fn C.IsWindowVisible(window voidptr) i32

const level_test_ws_popup = u32(0x80000000)
const level_test_ws_visible = u32(0x10000000)
const level_test_gw_hwndnext = u32(2)
const level_test_gwl_exstyle = i32(-20)
const level_test_ws_ex_topmost = i32(8)

// A window hidden in the tray has to come back at the level last asked for.
fn test_always_on_top_reaches_a_hidden_window() {
	class_name := 'STATIC'.to_wide()
	window := C.CreateWindowExW(0, class_name, class_name, level_test_ws_popup, 0, 0, 200, 100,
		unsafe { nil }, unsafe { nil }, unsafe { nil }, unsafe { nil })
	assert window != unsafe { nil }
	defer {
		C.DestroyWindow(window)
	}
	active := C.GetActiveWindow()
	for on_top in [true, false] {
		assert set_window_always_on_top(on_top)
		topmost := C.GetWindowLongW(window, level_test_gwl_exstyle) & level_test_ws_ex_topmost != 0
		assert topmost == on_top
		assert C.IsWindowVisible(window) == 0
		assert C.GetActiveWindow() == active
	}
}

fn test_always_on_top_keeps_the_order_of_the_windows() {
	class_name := 'STATIC'.to_wide()
	mut windows := []voidptr{}
	// More windows than the native list first has room for.
	for _ in 0 .. 20 {
		windows << C.CreateWindowExW(0, class_name, class_name, level_test_ws_popup | level_test_ws_visible,
			0, 0, 200, 100, unsafe { nil }, unsafe { nil }, unsafe { nil }, unsafe { nil })
	}
	defer {
		for window in windows {
			C.DestroyWindow(window)
		}
	}
	before := level_test_front_to_back(windows)
	assert before.len == windows.len
	for on_top in [true, true, false, false] {
		assert set_window_always_on_top(on_top)
		for window in windows {
			topmost := C.GetWindowLongW(window, level_test_gwl_exstyle) & level_test_ws_ex_topmost != 0
			assert topmost == on_top
		}
		assert level_test_front_to_back(windows) == before
	}
}

// Lists the indexes of windows from the front of the desktop to the back.
fn level_test_front_to_back(windows []voidptr) []int {
	mut order := []int{}
	mut window := C.GetWindow(windows[0], 0) // GW_HWNDFIRST
	for window != unsafe { nil } {
		index := windows.index(window)
		if index >= 0 {
			order << index
		}
		window = C.GetWindow(window, level_test_gw_hwndnext)
	}
	return order
}
