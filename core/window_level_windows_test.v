module ui

fn C.CreateWindowExW(ex_style u32, class_name &u16, title &u16, style u32, x i32, y i32, width i32, height i32, parent voidptr, menu voidptr, instance voidptr, param voidptr) voidptr
fn C.DestroyWindow(window voidptr) i32
fn C.GetActiveWindow() voidptr
fn C.GetWindowLongW(window voidptr, index i32) i32
fn C.IsWindowVisible(window voidptr) i32

const level_test_ws_popup = u32(0x80000000)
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
