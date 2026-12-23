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

// Owned windows (dialogs, tooltips) already stay above their owner.
static BOOL CALLBACK ui2_level_window(HWND window, LPARAM on_top) {
	DWORD process_id = 0;
	GetWindowThreadProcessId(window, &process_id);
	if (process_id != GetCurrentProcessId() || !IsWindowVisible(window)
		|| GetWindow(window, GW_OWNER) != NULL) return TRUE;
	SetWindowPos(window, on_top ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0, 0, 0,
		SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
	return TRUE;
}

static void ui2_set_windows_on_top(int on_top) {
	EnumWindows(ui2_level_window, (LPARAM)on_top);
}

#endif
