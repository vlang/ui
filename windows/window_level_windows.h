#ifndef UI2_WINDOW_LEVEL_WINDOWS_H
#define UI2_WINDOW_LEVEL_WINDOWS_H

#ifndef UNICODE
#define UNICODE
#endif
#ifndef _UNICODE
#define _UNICODE
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>

// Owned windows (dialogs, tooltips) already stay above their owner. Hidden
// windows are included, so one in the tray comes back at the right level.
// SWP_ASYNCWINDOWPOS keeps a busy thread's window from blocking this one.
static BOOL CALLBACK ui2_level_window(HWND window, LPARAM on_top) {
	DWORD process_id = 0;
	GetWindowThreadProcessId(window, &process_id);
	if (process_id != GetCurrentProcessId()
		|| GetWindow(window, GW_OWNER) != NULL) return TRUE;
	SetWindowPos(window, on_top ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0, 0, 0,
		SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_ASYNCWINDOWPOS);
	return TRUE;
}

static void ui2_set_windows_on_top(int on_top) {
	EnumWindows(ui2_level_window, (LPARAM)on_top);
}

#endif
