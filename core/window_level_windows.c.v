// vfmt off
// Like window_chrome_windows.c.v, this file stays outside the
// ui_custom_rendering switch: it only needs the process's top-level windows.
module ui

#flag windows -luser32
#flag windows -I @VMODROOT/windows

#insert "@VMODROOT/windows/window_level_windows.h"

fn C.ui2_set_windows_on_top(on_top int) int

fn native_set_windows_on_top(on_top bool) bool {
	return C.ui2_set_windows_on_top(if on_top { 1 } else { 0 }) != 0
}
