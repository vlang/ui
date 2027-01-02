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
#include <stdlib.h>

typedef struct {
	HWND *items;
	size_t count;
	size_t capacity;
} ui2_level_list;

// Owned windows (dialogs, tooltips) already stay above their owner. Hidden
// windows are included, so one in the tray comes back at the right level.
static BOOL CALLBACK ui2_level_collect(HWND window, LPARAM list_ptr) {
	ui2_level_list *list = (ui2_level_list *)list_ptr;
	DWORD process_id = 0;
	GetWindowThreadProcessId(window, &process_id);
	if (process_id != GetCurrentProcessId()
		|| GetWindow(window, GW_OWNER) != NULL) return TRUE;
	if (list->count == list->capacity) {
		size_t capacity = list->capacity == 0 ? 16 : list->capacity * 2;
		HWND *items = (HWND *)realloc(list->items, capacity * sizeof(HWND));
		// Out of memory: stop here, the caller levels the windows found so far.
		if (items == NULL) return FALSE;
		list->items = items;
		list->capacity = capacity;
	}
	list->items[list->count++] = window;
	return TRUE;
}

// Each window goes in front of the others on its level, so the list, which
// runs front to back, is applied from its end to keep the windows' order.
// Returns 0 when not every window could be listed.
static int ui2_set_windows_on_top(int on_top) {
	ui2_level_list list = {NULL, 0, 0};
	BOOL complete = EnumWindows(ui2_level_collect, (LPARAM)&list);
	while (list.count > 0) {
		// SWP_ASYNCWINDOWPOS keeps a busy thread's window from blocking this one.
		SetWindowPos(list.items[--list.count], on_top ? HWND_TOPMOST : HWND_NOTOPMOST,
			0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_ASYNCWINDOWPOS);
	}
	free(list.items);
	return complete ? 1 : 0;
}

#endif
