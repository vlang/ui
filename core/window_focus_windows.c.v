module ui

#flag windows -luser32
#include <windows.h>

fn C.LockSetForegroundWindow(code u32) i32

fn windows_keep_application_focus(enabled bool) bool {
	// LSFW_LOCK and LSFW_UNLOCK. Only the foreground process can do this.
	return C.LockSetForegroundWindow(if enabled { u32(1) } else { u32(2) }) != 0
}
