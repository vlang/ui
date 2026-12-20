#ifndef UI2_NATIVE_HELPERS_WINDOWS_H
#define UI2_NATIVE_HELPERS_WINDOWS_H

#ifndef UNICODE
#define UNICODE
#endif
#ifndef _UNICODE
#define _UNICODE
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0601
#endif
#ifndef WINVER
#define WINVER _WIN32_WINNT
#endif
#ifndef _WIN32_IE
#define _WIN32_IE 0x0600
#endif

#include <windows.h>
#include <windowsx.h>
#ifdef __TINYC__
// V's bundled tcc has no commctrl.h or oleacc.h: the names used are declared there.
#include "tcc_compat_windows.h"
#else
#include <commctrl.h>
#include <oleacc.h>
#endif
#include <oleauto.h>
#include <shellapi.h>
#include <stdint.h>
#include <stdlib.h>
#include <wchar.h>

// IAccessible's interface id, spelled here so no compiler needs uuid.lib for it
// (tcc has none; the other compilers would link it for this one GUID).
static const IID ui2_iid_iaccessible = { 0x618736e0, 0x3c3d, 0x11cf, { 0x81, 0x0c, 0x00, 0xaa, 0x00, 0x38, 0x9b, 0x71 } };

#define UI2_WM_REFRESH (WM_APP + 77)
#define UI2_WM_TRAY (WM_APP + 78)
#define UI2_WM_PAINT_BACKGROUND (WM_APP + 79)

enum {
	UI2_WIN_VIEW = 1,
	UI2_WIN_SCROLL = 2,
	UI2_WIN_LABEL = 3,
	UI2_WIN_IMAGE = 4,
	UI2_WIN_BUTTON = 5,
	UI2_WIN_DROPDOWN = 6,
	UI2_WIN_TEXT_FIELD = 7,
	UI2_WIN_TEXT_AREA = 8,
	UI2_WIN_CHECKBOX = 9,
	UI2_WIN_SLIDER = 10,
	UI2_WIN_SWITCH = 11,
	UI2_WIN_TOGGLE_BUTTON = 12
};

extern intptr_t ui2_windows_window_proc(void *hwnd, unsigned int message,
		uintptr_t wparam, intptr_t lparam);
extern int ui2_windows_edit_submit(void *hwnd);
extern int ui2_windows_control_key(void *hwnd, unsigned int virtual_key);
extern int ui2_windows_context_menu(void *hwnd, int screen_x, int screen_y);
extern int ui2_windows_cursor(void *hwnd);
extern void ui2_windows_control_pointer(void *hwnd, unsigned int message, int x, int y);
extern void ui2_windows_hover_changed(void);
extern void ui2_windows_control_border(void *hwnd);
extern int ui2_windows_is_transparent_button(void *hwnd);
extern int ui2_windows_paint_transparent_button(void *hwnd);
extern int ui2_windows_accessibility_activate(void *hwnd);

static inline void ui2_win_refresh_text_font(HWND hwnd);

static const wchar_t *ui2_win_placeholder_property(void) {
	return L"ui.placeholder";
}

static inline void ui2_win_store_placeholder(HWND hwnd, const wchar_t *placeholder) {
	wchar_t *previous = (wchar_t *)GetPropW(hwnd, ui2_win_placeholder_property());
	const wchar_t *value = placeholder == NULL ? L"" : placeholder;
	if (previous != NULL && wcscmp(previous, value) == 0) return;
	if (previous != NULL) {
		RemovePropW(hwnd, ui2_win_placeholder_property());
		HeapFree(GetProcessHeap(), 0, previous);
	}
	if (value[0] == 0) return;
	size_t bytes = (wcslen(value) + 1) * sizeof(wchar_t);
	wchar_t *copy = (wchar_t *)HeapAlloc(GetProcessHeap(), 0, bytes);
	if (copy == NULL) return;
	CopyMemory(copy, value, bytes);
	if (!SetPropW(hwnd, ui2_win_placeholder_property(), (HANDLE)copy)) {
		HeapFree(GetProcessHeap(), 0, copy);
	}
}

static inline void ui2_win_draw_placeholder(HWND hwnd) {
	const wchar_t *placeholder = (const wchar_t *)GetPropW(
		hwnd, ui2_win_placeholder_property());
	if (placeholder == NULL || placeholder[0] == 0 || GetFocus() == hwnd
		|| GetWindowTextLengthW(hwnd) != 0) return;
	HDC dc = GetDC(hwnd);
	if (dc == NULL) return;
	RECT rect;
	SendMessageW(hwnd, EM_GETRECT, 0, (LPARAM)&rect);
	HFONT font = (HFONT)SendMessageW(hwnd, WM_GETFONT, 0, 0);
	HGDIOBJ previous_font = font == NULL ? NULL : SelectObject(dc, font);
	int previous_mode = SetBkMode(dc, TRANSPARENT);
	COLORREF previous_color = SetTextColor(dc, GetSysColor(COLOR_GRAYTEXT));
	DrawTextW(dc, placeholder, -1, &rect,
		DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS | DT_NOPREFIX);
	SetTextColor(dc, previous_color);
	SetBkMode(dc, previous_mode);
	if (previous_font != NULL) SelectObject(dc, previous_font);
	ReleaseDC(hwnd, dc);
}

static inline void ui2_win_release_placeholder(HWND hwnd) {
	wchar_t *placeholder = (wchar_t *)RemovePropW(hwnd, ui2_win_placeholder_property());
	if (placeholder != NULL) HeapFree(GetProcessHeap(), 0, placeholder);
}

static inline int ui2_win_apply_cursor(void *hwnd) {
	int cursor = ui2_windows_cursor(hwnd);
	LPCWSTR identifier = NULL;
	switch (cursor) {
	case 1: identifier = IDC_HAND; break;
	case 2: identifier = IDC_SIZENWSE; break;
	case 3: identifier = IDC_SIZENESW; break;
	case 4: identifier = IDC_SIZEWE; break;
	case 5: identifier = IDC_SIZENS; break;
	case 6: identifier = IDC_CROSS; break;
	case 7: identifier = IDC_IBEAM; break;
	default: break;
	}
	if (identifier == NULL) return 0;
	SetCursor(LoadCursorW(NULL, identifier));
	return 1;
}

typedef struct ui2_win_tab_order {
	HWND current;
	HWND first;
	HWND last;
	HWND previous;
	HWND next;
	int found;
} ui2_win_tab_order;

static void ui2_win_visit_tab_order(HWND candidate, ui2_win_tab_order *order) {
	if (order->first == NULL) order->first = candidate;
	if (order->found && order->next == NULL) order->next = candidate;
	if (candidate == order->current) {
		order->found = 1;
		order->previous = order->last;
	}
	order->last = candidate;
}

static void ui2_win_collect_tab_order(HWND parent, ui2_win_tab_order *order) {
	for (HWND child = GetWindow(parent, GW_CHILD); child != NULL;
			child = GetWindow(child, GW_HWNDNEXT)) {
		if (!IsWindowVisible(child) || !IsWindowEnabled(child)) continue;
		LONG_PTR style = GetWindowLongPtrW(child, GWL_STYLE);
		LONG_PTR ex_style = GetWindowLongPtrW(child, GWL_EXSTYLE);
		if ((style & WS_TABSTOP) != 0) ui2_win_visit_tab_order(child, order);
		if ((ex_style & WS_EX_CONTROLPARENT) != 0) {
			ui2_win_collect_tab_order(child, order);
		}
	}
}

static inline int ui2_win_focus_next(void *hwnd_ptr, int backwards) {
	HWND hwnd = (HWND)hwnd_ptr;
	if (hwnd == NULL) return 0;
	HWND root = GetAncestor(hwnd, GA_ROOT);
	if (root == NULL) return 0;
	ui2_win_tab_order order;
	ZeroMemory(&order, sizeof(order));
	order.current = hwnd;
	ui2_win_collect_tab_order(root, &order);
	HWND next = backwards
		? (order.found && order.previous != NULL ? order.previous : order.last)
		: (order.found && order.next != NULL ? order.next : order.first);
	if (next == NULL || next == hwnd) return 0;
	SetFocus(next);
	return GetFocus() == next;
}

static const wchar_t *ui2_win_accessible_button_property(void) {
	return L"ui.accessible_button";
}

static inline int ui2_win_is_accessible_button(void *hwnd_ptr) {
	HWND hwnd = (HWND)hwnd_ptr;
	return hwnd != NULL
		&& GetPropW(hwnd, ui2_win_accessible_button_property()) != NULL;
}

static inline int ui2_win_text_matches(HWND hwnd, const wchar_t *expected) {
	const wchar_t *text = expected == NULL ? L"" : expected;
	int length = GetWindowTextLengthW(hwnd);
	if (length != (int)wcslen(text)) return 0;
	wchar_t *actual = (wchar_t *)malloc((size_t)(length + 1) * sizeof(wchar_t));
	if (actual == NULL) return length == 0;
	GetWindowTextW(hwnd, actual, length + 1);
	int matches = wcscmp(actual, text) == 0;
	free(actual);
	return matches;
}

static inline void ui2_win_configure_accessible_button(void *hwnd_ptr,
		const wchar_t *label, int active) {
	HWND hwnd = (HWND)hwnd_ptr;
	if (hwnd == NULL) return;
	int was_active = ui2_win_is_accessible_button(hwnd);
	if (was_active && !active) {
		NotifyWinEvent(EVENT_OBJECT_DESTROY, hwnd, OBJID_CLIENT, CHILDID_SELF);
	}
	if (active) {
		SetPropW(hwnd, ui2_win_accessible_button_property(), (HANDLE)1);
	} else {
		RemovePropW(hwnd, ui2_win_accessible_button_property());
	}
	LONG_PTR style = GetWindowLongPtrW(hwnd, GWL_STYLE);
	LONG_PTR next_style = active ? style | WS_TABSTOP : style & ~((LONG_PTR)WS_TABSTOP);
	if (style != next_style) {
		SetWindowLongPtrW(hwnd, GWL_STYLE, next_style);
		SetWindowPos(hwnd, NULL, 0, 0, 0, 0,
			SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
	}
	const wchar_t *caption = active && label != NULL ? label : L"";
	int name_changed = !ui2_win_text_matches(hwnd, caption);
	if (name_changed) {
		SetWindowTextW(hwnd, caption);
	}
	if (!was_active && active) {
		NotifyWinEvent(EVENT_OBJECT_CREATE, hwnd, OBJID_CLIENT, CHILDID_SELF);
	} else if (active && name_changed) {
		NotifyWinEvent(EVENT_OBJECT_NAMECHANGE, hwnd, OBJID_CLIENT, CHILDID_SELF);
	}
}

static inline void ui2_win_notify_invoked(void *hwnd_ptr) {
	HWND hwnd = (HWND)hwnd_ptr;
	if (hwnd != NULL && IsWindow(hwnd)) {
		NotifyWinEvent(EVENT_OBJECT_INVOKED, hwnd, OBJID_CLIENT, CHILDID_SELF);
	}
}

static inline LRESULT ui2_win_accessible_button_object(HWND hwnd, WPARAM wparam) {
	IAccessible *accessible = NULL;
	HRESULT result = CreateStdAccessibleProxyW(hwnd, L"BUTTON", OBJID_CLIENT,
		&ui2_iid_iaccessible, (void **)&accessible);
	if (FAILED(result) || accessible == NULL) return 0;
	LRESULT object = LresultFromObject(&ui2_iid_iaccessible, wparam, (IUnknown *)accessible);
	accessible->lpVtbl->Release(accessible);
	return object;
}

// The scroll bar a wheel message moves: the horizontal one for a tilt wheel, and for a
// plain wheel turned with Shift held. A window showing that bar is the one to scroll.
static inline DWORD ui2_win_wheel_scroll_style(UINT message, WPARAM wparam) {
	if (message == WM_MOUSEHWHEEL || (GET_KEYSTATE_WPARAM(wparam) & MK_SHIFT) != 0) {
		return WS_HSCROLL;
	}
	return WS_VSCROLL;
}

// The nearest window above this one that shows the bar for an axis: the pane that
// takes a scroll along it which this one has no use for.
static inline void *ui2_win_scroll_parent(void *hwnd_ptr, int horizontal) {
	DWORD bar = horizontal ? WS_HSCROLL : WS_VSCROLL;
	HWND parent = GetParent((HWND)hwnd_ptr);
	while (parent != NULL) {
		if ((GetWindowLongPtrW(parent, GWL_STYLE) & bar) != 0) return parent;
		parent = GetParent(parent);
	}
	return NULL;
}

// Hands a wheel message from a window with nothing to scroll that way to the nearest
// one above it that has, and says whether there was one.
static inline int ui2_win_forward_wheel(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) {
	HWND parent = (HWND)ui2_win_scroll_parent(hwnd,
		ui2_win_wheel_scroll_style(message, wparam) == WS_HSCROLL);
	if (parent == NULL) return 0;
	SendMessageW(parent, message, wparam, lparam);
	return 1;
}

// Hover is worked out from where the cursor is, not from which window got the
// message: moving onto a child window makes Win32 report leaving its parent, but
// CSS-style hover keeps the parent hovered. Asking for WM_MOUSELEAVE on each
// window the cursor moves over lets the pointer leaving the whole window be seen.
static void ui2_win_note_hover(HWND hwnd, UINT message) {
	if (message == WM_MOUSEMOVE) {
		TRACKMOUSEEVENT track = { sizeof(TRACKMOUSEEVENT), TME_LEAVE, hwnd, 0 };
		TrackMouseEvent(&track);
	}
	ui2_windows_hover_changed();
}

// Returns the deepest visible window of `root` under the cursor, or NULL when the
// cursor is outside it or over another top-level window. Unlike WindowFromPoint,
// descending with ChildWindowFromPointEx also finds static controls (labels and
// images), which answer hit tests as transparent. The cursor position in root
// client coordinates goes to *x and *y.
static inline void *ui2_win_hover_target(void *root, int *x, int *y) {
	POINT screen;
	if (root == NULL || !GetCursorPos(&screen)) return NULL;
	HWND root_window = (HWND)root;
	POINT local = screen;
	ScreenToClient(root_window, &local);
	*x = local.x;
	*y = local.y;
	RECT client;
	GetClientRect(root_window, &client);
	if (!PtInRect(&client, local)) return NULL;
	HWND top = WindowFromPoint(screen);
	if (top == NULL || GetAncestor(top, GA_ROOT) != GetAncestor(root_window, GA_ROOT)) return NULL;
	HWND current = root_window;
	for (int depth = 0; depth < 256; depth++) {
		POINT point = screen;
		ScreenToClient(current, &point);
		HWND child = ChildWindowFromPointEx(current, point, CWP_SKIPINVISIBLE);
		if (child == NULL || child == current) break;
		current = child;
	}
	return current;
}

static LRESULT CALLBACK ui2_win_control_subclass(HWND hwnd, UINT message, WPARAM wparam,
		LPARAM lparam, UINT_PTR subclass_id, DWORD_PTR reference_data) {
	(void)subclass_id;
	(void)reference_data;
	if (message == WM_KEYDOWN && wparam == VK_RETURN && ui2_windows_edit_submit(hwnd)) {
		return 0;
	}
	if (message == WM_KEYDOWN && ui2_windows_control_key(hwnd, (unsigned int)wparam)) {
		return 0;
	}
	if (message == WM_KEYDOWN && !IsWindow(hwnd)) return 0;
	if (message == WM_KEYDOWN && wparam == VK_TAB && ui2_win_focus_next(hwnd,
			(GetKeyState(VK_SHIFT) & 0x8000) != 0)) {
		return 0;
	}
	if (message == WM_SETCURSOR && LOWORD(lparam) == HTCLIENT && ui2_win_apply_cursor(hwnd)) {
		return TRUE;
	}
	if (message == WM_CONTEXTMENU
		&& ui2_windows_context_menu(hwnd, GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam))) {
		return 0;
	}
	if (message == WM_MOUSEMOVE || message == WM_MOUSELEAVE) {
		ui2_win_note_hover(hwnd, message);
	}
	if (message == WM_LBUTTONDOWN || message == WM_MOUSEMOVE || message == WM_LBUTTONUP) {
		ui2_windows_control_pointer(hwnd, message, GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam));
		if (!IsWindow(hwnd)) return 0;
	}
	if (message == WM_ERASEBKGND && ui2_windows_is_transparent_button(hwnd)) {
		return 1;
	}
	if (message == WM_PAINT) {
		if (ui2_windows_paint_transparent_button(hwnd)) return 0;
		LRESULT result = DefSubclassProc(hwnd, message, wparam, lparam);
		ui2_win_draw_placeholder(hwnd);
		ui2_windows_control_border(hwnd);
		return result;
	}
	if (message == WM_SETFOCUS || message == WM_KILLFOCUS || message == WM_SETTEXT) {
		LRESULT result = DefSubclassProc(hwnd, message, wparam, lparam);
		if (message == WM_SETTEXT && IsWindow(hwnd)) ui2_win_refresh_text_font(hwnd);
		InvalidateRect(hwnd, NULL, TRUE);
		return result;
	}
	if (message == WM_CHAR || message == WM_PASTE || message == EM_REPLACESEL) {
		LRESULT result = DefSubclassProc(hwnd, message, wparam, lparam);
		if (IsWindow(hwnd)) ui2_win_refresh_text_font(hwnd);
		return result;
	}
	if (message == WM_MOUSEWHEEL || message == WM_MOUSEHWHEEL) {
		DWORD bar = ui2_win_wheel_scroll_style(message, wparam);
		HWND parent = GetParent(hwnd);
		wchar_t class_name[64];
		while (parent != NULL) {
			class_name[0] = 0;
			GetClassNameW(parent, class_name, 64);
			if (wcscmp(class_name, L"UI2Container") == 0
				&& (GetWindowLongPtrW(parent, GWL_STYLE) & bar) != 0) {
				SendMessageW(parent, message, wparam, lparam);
				return 0;
			}
			parent = GetParent(parent);
		}
	}
	if (message == WM_NCDESTROY) {
		ui2_win_release_placeholder(hwnd);
		RemoveWindowSubclass(hwnd, ui2_win_control_subclass, 1);
	}
	return DefSubclassProc(hwnd, message, wparam, lparam);
}

static LRESULT CALLBACK ui2_win_window_proc(HWND hwnd, UINT message, WPARAM wparam,
		LPARAM lparam) {
	if (message == WM_GETOBJECT && ui2_win_is_accessible_button(hwnd)
		&& (DWORD)lparam == (DWORD)OBJID_CLIENT) {
		return ui2_win_accessible_button_object(hwnd, wparam);
	}
	if (message == BM_CLICK && ui2_win_is_accessible_button(hwnd)) {
		ui2_windows_accessibility_activate(hwnd);
		return 0;
	}
	if ((message == WM_SETFOCUS || message == WM_KILLFOCUS)
		&& ui2_win_is_accessible_button(hwnd)) {
		InvalidateRect(hwnd, NULL, FALSE);
	}
	if ((message == WM_MOUSEWHEEL || message == WM_MOUSEHWHEEL)
		&& (GetWindowLongPtrW(hwnd, GWL_STYLE) & ui2_win_wheel_scroll_style(message, wparam)) == 0
		&& ui2_win_forward_wheel(hwnd, message, wparam, lparam)) {
		return 0;
	}
	if (message == WM_CONTEXTMENU
		&& ui2_windows_context_menu(hwnd, GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam))) {
		return 0;
	}
	if (message == WM_SETCURSOR && LOWORD(lparam) == HTCLIENT && ui2_win_apply_cursor(hwnd)) {
		return TRUE;
	}
	if (message == WM_MOUSEMOVE || message == WM_MOUSELEAVE) {
		ui2_win_note_hover(hwnd, message);
	}
	if (message == WM_LBUTTONDOWN || message == WM_MOUSEMOVE || message == WM_LBUTTONUP) {
		ui2_windows_control_pointer(hwnd, message, GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam));
		if (!IsWindow(hwnd)) return 0;
	}
	if (message == WM_NCDESTROY) {
		RemovePropW(hwnd, ui2_win_accessible_button_property());
	}
	return (LRESULT)ui2_windows_window_proc(hwnd, message, (uintptr_t)wparam,
		(intptr_t)lparam);
}

static inline COLORREF ui2_win_color(unsigned int rgb) {
	return RGB((rgb >> 16) & 0xff, (rgb >> 8) & 0xff, rgb & 0xff);
}

static HANDLE ui2_win_visual_styles_context = INVALID_HANDLE_VALUE;
static ULONG_PTR ui2_win_visual_styles_cookie = 0;
static int ui2_win_visual_styles_initialized = 0;

static inline int ui2_win_enable_visual_styles(void) {
	if (ui2_win_visual_styles_initialized) {
		return ui2_win_visual_styles_context != INVALID_HANDLE_VALUE;
	}
	ui2_win_visual_styles_initialized = 1;

	wchar_t directory[MAX_PATH + 1];
	wchar_t path[MAX_PATH + 1];
	DWORD directory_length = GetTempPathW(MAX_PATH, directory);
	if (directory_length == 0 || directory_length > MAX_PATH
		|| GetTempFileNameW(directory, L"ui", 0, path) == 0) {
		return 0;
	}

	static const char manifest[] =
		"<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>"
		"<assembly xmlns=\"urn:schemas-microsoft-com:asm.v1\" manifestVersion=\"1.0\">"
		"<assemblyIdentity name=\"ui.runtime\" processorArchitecture=\"*\" "
			"version=\"1.0.0.0\" type=\"win32\"/>"
		"<dependency><dependentAssembly><assemblyIdentity type=\"win32\" "
			"name=\"Microsoft.Windows.Common-Controls\" version=\"6.0.0.0\" "
			"processorArchitecture=\"*\" publicKeyToken=\"6595b64144ccf1df\" "
			"language=\"*\"/></dependentAssembly></dependency></assembly>";

	HANDLE file = CreateFileW(path, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS,
		FILE_ATTRIBUTE_TEMPORARY, NULL);
	if (file == INVALID_HANDLE_VALUE) {
		DeleteFileW(path);
		return 0;
	}
	DWORD written = 0;
	BOOL wrote_manifest = WriteFile(file, manifest, (DWORD)(sizeof(manifest) - 1),
		&written, NULL);
	CloseHandle(file);
	if (!wrote_manifest || written != sizeof(manifest) - 1) {
		DeleteFileW(path);
		return 0;
	}

	ACTCTXW activation;
	ZeroMemory(&activation, sizeof(activation));
	activation.cbSize = sizeof(activation);
	activation.lpSource = path;
	ui2_win_visual_styles_context = CreateActCtxW(&activation);
	DeleteFileW(path);
	if (ui2_win_visual_styles_context == INVALID_HANDLE_VALUE) return 0;
	if (!ActivateActCtx(ui2_win_visual_styles_context, &ui2_win_visual_styles_cookie)) {
		ReleaseActCtx(ui2_win_visual_styles_context);
		ui2_win_visual_styles_context = INVALID_HANDLE_VALUE;
		return 0;
	}
	return 1;
}

static inline int ui2_win_visual_styles_enabled(void) {
	return ui2_win_visual_styles_context != INVALID_HANDLE_VALUE;
}

static inline HFONT ui2_win_system_font(void) {
	static HFONT font = NULL;
	if (font != NULL) return font;
	NONCLIENTMETRICSW metrics;
	ZeroMemory(&metrics, sizeof(metrics));
	metrics.cbSize = sizeof(metrics);
	if (SystemParametersInfoW(SPI_GETNONCLIENTMETRICS, sizeof(metrics), &metrics, 0)) {
		// The message font is reported with the locale charset, which switches
		// GDI font association off and paints a box for anything the face is
		// missing. DEFAULT_CHARSET lets GDI link to other installed fonts.
		metrics.lfMessageFont.lfCharSet = DEFAULT_CHARSET;
		font = CreateFontIndirectW(&metrics.lfMessageFont);
	}
	return font == NULL ? (HFONT)GetStockObject(DEFAULT_GUI_FONT) : font;
}

static int ui2_win_accessibility_com_attempted = 0;
static int ui2_win_accessibility_com_owned = 0;

static inline void ui2_win_initialize_accessibility(void) {
	if (ui2_win_accessibility_com_attempted) return;
	ui2_win_accessibility_com_attempted = 1;
	HRESULT result = CoInitializeEx(NULL, COINIT_APARTMENTTHREADED);
	ui2_win_accessibility_com_owned = SUCCEEDED(result);
}

static inline void ui2_win_shutdown_accessibility(void) {
	if (ui2_win_accessibility_com_owned) CoUninitialize();
	ui2_win_accessibility_com_attempted = 0;
	ui2_win_accessibility_com_owned = 0;
}

static inline int ui2_win_register_classes(void) {
	ui2_win_initialize_accessibility();
	// Common Controls v6 supplies the current Windows button bezel and native
	// hover/pressed states. Activate it before registering or creating controls.
	ui2_win_enable_visual_styles();
	INITCOMMONCONTROLSEX controls;
	ZeroMemory(&controls, sizeof(controls));
	controls.dwSize = sizeof(controls);
	controls.dwICC = ICC_STANDARD_CLASSES | ICC_WIN95_CLASSES;
	InitCommonControlsEx(&controls);

	HINSTANCE instance = GetModuleHandleW(NULL);
	WNDCLASSEXW cls;
	ZeroMemory(&cls, sizeof(cls));
	cls.cbSize = sizeof(cls);
	cls.style = CS_HREDRAW | CS_VREDRAW | CS_DBLCLKS;
	cls.lpfnWndProc = ui2_win_window_proc;
	cls.hInstance = instance;
	cls.hCursor = LoadCursorW(NULL, IDC_ARROW);
	cls.lpszClassName = L"UI2Window";
	if (RegisterClassExW(&cls) == 0 && GetLastError() != ERROR_CLASS_ALREADY_EXISTS) {
		return 0;
	}
	cls.lpszClassName = L"UI2Container";
	if (RegisterClassExW(&cls) == 0 && GetLastError() != ERROR_CLASS_ALREADY_EXISTS) {
		return 0;
	}
	return 1;
}

static inline void *ui2_win_create_main_window(const wchar_t *title, int width, int height) {
	RECT frame = {0, 0, width, height};
	AdjustWindowRectEx(&frame, WS_OVERLAPPEDWINDOW, FALSE, 0);
	HWND hwnd = CreateWindowExW(0, L"UI2Window", title == NULL ? L"App" : title,
		WS_OVERLAPPEDWINDOW | WS_CLIPCHILDREN, CW_USEDEFAULT, CW_USEDEFAULT,
		frame.right - frame.left, frame.bottom - frame.top, NULL, NULL,
		GetModuleHandleW(NULL), NULL);
	if (hwnd != NULL) {
		DragAcceptFiles(hwnd, TRUE);
	}
	return hwnd;
}

static inline void ui2_win_apply_min_size(void *hwnd_ptr, intptr_t lparam,
		int width, int height) {
	if (lparam == 0 || (width <= 0 && height <= 0)) return;
	HWND hwnd = (HWND)hwnd_ptr;
	RECT frame = {0, 0, width > 0 ? width : 0, height > 0 ? height : 0};
	AdjustWindowRectEx(&frame, (DWORD)GetWindowLongPtrW(hwnd, GWL_STYLE),
		GetMenu(hwnd) != NULL, (DWORD)GetWindowLongPtrW(hwnd, GWL_EXSTYLE));
	MINMAXINFO *info = (MINMAXINFO *)lparam;
	if (width > 0) info->ptMinTrackSize.x = frame.right - frame.left;
	if (height > 0) info->ptMinTrackSize.y = frame.bottom - frame.top;
}

static inline void ui2_win_set_window_title(void *hwnd, const wchar_t *title) {
	if (hwnd != NULL) SetWindowTextW((HWND)hwnd, title == NULL ? L"" : title);
}

// SS_NOPREFIX because a label's text is text. Without it a static reads an ampersand
// as the marker before an accelerator key, swallowing it and underlining whatever
// follows, and the measurement below — which counts the ampersand as the character it
// is, as every other backend draws it — would wrap at a different width than the
// control does and place the block at the wrong height.
static inline DWORD ui2_win_label_style(int alignment) {
	DWORD alignment_style = SS_LEFT;
	if (alignment == 1) alignment_style = SS_CENTER;
	if (alignment == 2) alignment_style = SS_RIGHT;
	return alignment_style | SS_NOPREFIX;
}

// Height the control's own text needs, in the font the control is using.
// SS_CENTERIMAGE centres a single line of static text and nothing more, so a label is
// measured and moved rather than styled.
//
// One line is the font's own height, which the text metrics give straight away. Only
// a label allowed to wrap is laid out to find where its lines broke, so a screenful
// of ordinary labels does not pay for a layout each.
static inline int ui2_win_label_content_height(void *hwnd_ptr, int width, int lines) {
	HWND hwnd = (HWND)hwnd_ptr;
	if (hwnd == NULL || width <= 0) return 0;
	HDC hdc = GetDC(hwnd);
	if (hdc == NULL) return 0;
	HFONT font = (HFONT)SendMessageW(hwnd, WM_GETFONT, 0, 0);
	HFONT previous = NULL;
	if (font != NULL) previous = (HFONT)SelectObject(hdc, font);
	int height = 0;
	TEXTMETRICW metrics;
	int line_height = GetTextMetricsW(hdc, &metrics) ? (int)metrics.tmHeight : 0;
	if (lines > 1) {
		int length = GetWindowTextLengthW(hwnd);
		wchar_t *text = length > 0
			? (wchar_t *)malloc((size_t)(length + 1) * sizeof(wchar_t))
			: NULL;
		if (text != NULL) {
			GetWindowTextW(hwnd, text, length + 1);
			RECT rc;
			rc.left = 0;
			rc.top = 0;
			rc.right = width;
			rc.bottom = 0;
			DrawTextW(hdc, text, length, &rc, DT_CALCRECT | DT_WORDBREAK | DT_NOPREFIX);
			height = (int)(rc.bottom - rc.top);
			free(text);
			// A static control shows as many lines as its rectangle holds, so text that
			// wraps past the caller's budget must not stretch the rectangle to fit: the
			// block is only ever as tall as the lines that were asked for.
			if (line_height > 0 && height > line_height * lines) height = line_height * lines;
		}
	} else {
		height = line_height;
	}
	if (previous != NULL) SelectObject(hdc, previous);
	ReleaseDC(hwnd, hdc);
	return height;
}

static inline DWORD ui2_win_edit_style(int alignment) {
	if (alignment == 1) return ES_CENTER;
	if (alignment == 2) return ES_RIGHT;
	return ES_LEFT;
}

static inline void *ui2_win_create_widget(int kind, void *parent_ptr, int x, int y,
		int width, int height, const wchar_t *text, int alignment, int secure,
		int readonly, int disable_scroll, int vertical) {
	HWND parent = (HWND)parent_ptr;
	DWORD style = WS_CHILD | WS_VISIBLE;
	DWORD ex_style = 0;
	const wchar_t *class_name = L"STATIC";
	switch (kind) {
	case UI2_WIN_VIEW:
		class_name = L"UI2Container";
		style |= WS_CLIPCHILDREN | WS_CLIPSIBLINGS;
		ex_style = WS_EX_CONTROLPARENT;
		break;
	case UI2_WIN_SCROLL:
		class_name = L"UI2Container";
		style |= WS_CLIPCHILDREN | WS_CLIPSIBLINGS | WS_VSCROLL;
		ex_style = WS_EX_CONTROLPARENT;
		break;
	case UI2_WIN_LABEL:
		class_name = L"STATIC";
		style |= ui2_win_label_style(alignment) | SS_NOTIFY;
		ex_style = WS_EX_TRANSPARENT;
		break;
	case UI2_WIN_IMAGE:
		class_name = L"STATIC";
		style |= SS_BITMAP | SS_CENTERIMAGE | SS_NOTIFY;
		break;
	case UI2_WIN_BUTTON:
		class_name = L"BUTTON";
		style |= BS_PUSHBUTTON | BS_CENTER | BS_VCENTER | WS_TABSTOP;
		break;
	case UI2_WIN_CHECKBOX:
		class_name = L"BUTTON";
		style |= BS_AUTOCHECKBOX | BS_LEFT | BS_VCENTER | WS_TABSTOP;
		break;
	case UI2_WIN_SWITCH:
		class_name = L"BUTTON";
		style |= BS_AUTOCHECKBOX | BS_PUSHLIKE | BS_CENTER | BS_VCENTER | WS_TABSTOP;
		break;
	case UI2_WIN_TOGGLE_BUTTON:
		class_name = L"BUTTON";
		style |= BS_AUTOCHECKBOX | BS_PUSHLIKE | BS_CENTER | BS_VCENTER | WS_TABSTOP;
		break;
	case UI2_WIN_DROPDOWN:
		class_name = L"COMBOBOX";
		style |= CBS_DROPDOWNLIST | CBS_HASSTRINGS | WS_VSCROLL | WS_TABSTOP;
		ex_style = WS_EX_CLIENTEDGE;
		break;
	case UI2_WIN_TEXT_FIELD:
		class_name = L"EDIT";
		style |= ui2_win_edit_style(alignment) | ES_AUTOHSCROLL | WS_TABSTOP;
		if (secure) style |= ES_PASSWORD;
		if (readonly) style |= ES_READONLY;
		ex_style = WS_EX_CLIENTEDGE;
		break;
	case UI2_WIN_TEXT_AREA:
		class_name = L"EDIT";
		style |= ui2_win_edit_style(alignment) | ES_MULTILINE | ES_AUTOVSCROLL
			| ES_WANTRETURN | WS_TABSTOP;
		if (!disable_scroll) style |= WS_VSCROLL;
		if (readonly) style |= ES_READONLY;
		ex_style = WS_EX_CLIENTEDGE;
		break;
	case UI2_WIN_SLIDER:
		class_name = TRACKBAR_CLASSW;
		style |= WS_TABSTOP | (vertical ? TBS_VERT : TBS_HORZ);
		break;
	default:
		return NULL;
	}
	HWND hwnd = CreateWindowExW(ex_style, class_name, text == NULL ? L"" : text, style,
		x, y, width, height, parent, NULL, GetModuleHandleW(NULL), NULL);
	if (hwnd != NULL && kind != UI2_WIN_VIEW && kind != UI2_WIN_SCROLL) {
		SendMessageW(hwnd, WM_SETFONT, (WPARAM)ui2_win_system_font(), TRUE);
		SetWindowSubclass(hwnd, ui2_win_control_subclass, 1, 0);
	}
	return hwnd;
}

#define UI2_WIN_SLIDER_STEPS 10000

static inline void ui2_win_slider_set_normalized(void *hwnd_ptr,
		double normalized, int vertical) {
	if (hwnd_ptr == NULL) return;
	if (normalized < 0.0) normalized = 0.0;
	if (normalized > 1.0) normalized = 1.0;
	double position = vertical ? 1.0 - normalized : normalized;
	HWND hwnd = (HWND)hwnd_ptr;
	SendMessageW(hwnd, TBM_SETRANGEMIN, FALSE, 0);
	SendMessageW(hwnd, TBM_SETRANGEMAX, FALSE, UI2_WIN_SLIDER_STEPS);
	SendMessageW(hwnd, TBM_SETPAGESIZE, 0, UI2_WIN_SLIDER_STEPS / 10);
	SendMessageW(hwnd, TBM_SETPOS, TRUE,
		(LPARAM)(int)(position * UI2_WIN_SLIDER_STEPS + 0.5));
}

static inline double ui2_win_slider_normalized(void *hwnd_ptr, int vertical) {
	if (hwnd_ptr == NULL) return 0.0;
	double position = (double)SendMessageW((HWND)hwnd_ptr, TBM_GETPOS, 0, 0)
		/ (double)UI2_WIN_SLIDER_STEPS;
	return vertical ? 1.0 - position : position;
}

static inline void ui2_win_show_main_window(void *hwnd_ptr) {
	HWND hwnd = (HWND)hwnd_ptr;
	ShowWindow(hwnd, SW_SHOWDEFAULT);
	UpdateWindow(hwnd);
}

static inline void ui2_win_set_checked(void *hwnd_ptr, int checked) {
	if (hwnd_ptr != NULL) {
		SendMessageW((HWND)hwnd_ptr, BM_SETCHECK,
			checked ? BST_CHECKED : BST_UNCHECKED, 0);
	}
}

static inline int ui2_win_get_checked(void *hwnd_ptr) {
	if (hwnd_ptr == NULL) return 0;
	return SendMessageW((HWND)hwnd_ptr, BM_GETCHECK, 0, 0) == BST_CHECKED;
}

#define UI2_WIN_MAX_ACCELERATORS 128

static ACCEL ui2_win_accel_entries[UI2_WIN_MAX_ACCELERATORS];
static int ui2_win_accel_count = 0;
static HACCEL ui2_win_accel_table = NULL;
static HWND ui2_win_accel_window = NULL;

static inline int ui2_win_message_loop(void) {
	MSG message;
	while (GetMessageW(&message, NULL, 0, 0) > 0) {
		if (ui2_win_accel_table != NULL && ui2_win_accel_window != NULL
			&& TranslateAcceleratorW(ui2_win_accel_window, ui2_win_accel_table, &message)) {
			continue;
		}
		TranslateMessage(&message);
		DispatchMessageW(&message);
	}
	return (int)message.wParam;
}

static inline intptr_t ui2_win_default_proc(void *hwnd, unsigned int message,
		uintptr_t wparam, intptr_t lparam) {
	return (intptr_t)DefWindowProcW((HWND)hwnd, message, (WPARAM)wparam, (LPARAM)lparam);
}

static inline void ui2_win_post_quit(int code) {
	PostQuitMessage(code);
}

static inline void ui2_win_post_refresh(void *hwnd) {
	if (hwnd != NULL) PostMessageW((HWND)hwnd, UI2_WM_REFRESH, 0, 0);
}

static inline void ui2_win_close(void *hwnd) {
	if (hwnd != NULL) PostMessageW((HWND)hwnd, WM_CLOSE, 0, 0);
}

static inline void ui2_win_destroy(void *hwnd) {
	if (hwnd != NULL && IsWindow((HWND)hwnd)) DestroyWindow((HWND)hwnd);
}

static inline int ui2_win_is_window(void *hwnd) {
	return hwnd != NULL && IsWindow((HWND)hwnd);
}

static inline int ui2_win_is_enabled(void *hwnd) {
	return hwnd != NULL && IsWindowEnabled((HWND)hwnd);
}

static inline void *ui2_win_parent(void *hwnd) {
	return hwnd == NULL ? NULL : GetParent((HWND)hwnd);
}

static inline void ui2_win_set_parent(void *hwnd, void *parent) {
	if (hwnd != NULL) SetParent((HWND)hwnd, (HWND)parent);
}

static inline void ui2_win_set_frame(void *hwnd, int x, int y, int width, int height) {
	if (hwnd != NULL) {
		SetWindowPos((HWND)hwnd, NULL, x, y, width, height,
			SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOCOPYBITS);
	}
}

static inline void ui2_win_set_widget_frame(void *hwnd, int kind, int x, int y,
		int width, int height) {
	// Win32 uses the combo box window height for both the closed control and its
	// drop-down list. Give the list room without changing the visible row height.
	ui2_win_set_frame(hwnd, x, y, width,
		kind == UI2_WIN_DROPDOWN ? height + 240 : height);
}

static inline void ui2_win_place_after(void *hwnd, void *previous) {
	if (hwnd == NULL) return;
	(void)previous;
	// Rendering visits siblings from back to front. Moving each visited child to
	// the top gives later declarative siblings the same stacking priority used
	// by the other backends.
	SetWindowPos((HWND)hwnd, HWND_TOP,
		0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
}

static inline void ui2_win_show(void *hwnd, int visible) {
	if (hwnd != NULL) ShowWindow((HWND)hwnd, visible ? SW_SHOWNA : SW_HIDE);
}

static inline void ui2_win_enable(void *hwnd, int enabled) {
	if (hwnd != NULL) EnableWindow((HWND)hwnd, enabled);
}

typedef struct ui2_win_tooltip_binding {
	HWND tooltip;
	wchar_t *text;
} ui2_win_tooltip_binding;

// Give a tooltip one more window to appear over. TTF_SUBCLASS has the tooltip watch
// that window's own mouse messages, so a window the pointer can land on has to be a
// target in its own right: a window with a child over it never sees the mouse there.
static inline int ui2_win_tooltip_add_target(void *binding_ptr, void *target_ptr) {
	ui2_win_tooltip_binding *binding = (ui2_win_tooltip_binding *)binding_ptr;
	HWND target = (HWND)target_ptr;
	if (binding == NULL || binding->tooltip == NULL || target == NULL) return 0;
	TOOLINFOW tool;
	ZeroMemory(&tool, sizeof(tool));
	tool.cbSize = sizeof(tool);
	tool.uFlags = TTF_IDISHWND | TTF_SUBCLASS;
	tool.hwnd = GetAncestor(target, GA_ROOT);
	tool.uId = (UINT_PTR)target;
	tool.lpszText = binding->text;
	return SendMessageW(binding->tooltip, TTM_ADDTOOLW, 0, (LPARAM)&tool) ? 1 : 0;
}

static inline void *ui2_win_create_tooltip(void *target_ptr, const wchar_t *text) {
	HWND target = (HWND)target_ptr;
	if (target == NULL || text == NULL || text[0] == 0) return NULL;
	ui2_win_tooltip_binding *binding = (ui2_win_tooltip_binding *)HeapAlloc(
		GetProcessHeap(), HEAP_ZERO_MEMORY, sizeof(ui2_win_tooltip_binding));
	if (binding == NULL) return NULL;
	size_t bytes = (wcslen(text) + 1) * sizeof(wchar_t);
	binding->text = (wchar_t *)HeapAlloc(GetProcessHeap(), 0, bytes);
	if (binding->text == NULL) {
		HeapFree(GetProcessHeap(), 0, binding);
		return NULL;
	}
	CopyMemory(binding->text, text, bytes);
	HWND owner = GetAncestor(target, GA_ROOT);
	binding->tooltip = CreateWindowExW(WS_EX_TOPMOST, TOOLTIPS_CLASSW, NULL,
		WS_POPUP | TTS_ALWAYSTIP | TTS_NOPREFIX, CW_USEDEFAULT, CW_USEDEFAULT,
		CW_USEDEFAULT, CW_USEDEFAULT, owner, NULL, GetModuleHandleW(NULL), NULL);
	if (binding->tooltip == NULL) {
		HeapFree(GetProcessHeap(), 0, binding->text);
		HeapFree(GetProcessHeap(), 0, binding);
		return NULL;
	}
	if (!ui2_win_tooltip_add_target(binding, target)) {
		DestroyWindow(binding->tooltip);
		HeapFree(GetProcessHeap(), 0, binding->text);
		HeapFree(GetProcessHeap(), 0, binding);
		return NULL;
	}
	SendMessageW(binding->tooltip, TTM_SETMAXTIPWIDTH, 0, 480);
	SetWindowPos(binding->tooltip, HWND_TOPMOST, 0, 0, 0, 0,
		SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
	return binding;
}

static inline void ui2_win_destroy_tooltip(void *binding_ptr) {
	ui2_win_tooltip_binding *binding = (ui2_win_tooltip_binding *)binding_ptr;
	if (binding == NULL) return;
	if (binding->tooltip != NULL && IsWindow(binding->tooltip)) {
		DestroyWindow(binding->tooltip);
	}
	if (binding->text != NULL) HeapFree(GetProcessHeap(), 0, binding->text);
	HeapFree(GetProcessHeap(), 0, binding);
}

static inline void ui2_win_focus(void *hwnd) {
	if (hwnd != NULL) SetFocus((HWND)hwnd);
}

static inline void ui2_win_draw_focus_rect(void *hwnd_ptr) {
	HWND hwnd = (HWND)hwnd_ptr;
	if (hwnd == NULL || GetFocus() != hwnd) return;
	RECT rect;
	if (!GetClientRect(hwnd, &rect)) return;
	InflateRect(&rect, -3, -3);
	if (rect.right <= rect.left || rect.bottom <= rect.top) return;
	HDC dc = GetDC(hwnd);
	if (dc == NULL) return;
	DrawFocusRect(dc, &rect);
	ReleaseDC(hwnd, dc);
}

static inline void *ui2_win_focus_handle(void) {
	return GetFocus();
}

static inline void ui2_win_clear_focus(void *root) {
	if (root != NULL) SetFocus((HWND)root);
}

static inline int ui2_win_client_width(void *hwnd) {
	RECT rect;
	if (hwnd == NULL || !GetClientRect((HWND)hwnd, &rect)) return 0;
	return rect.right - rect.left;
}

static inline int ui2_win_client_height(void *hwnd) {
	RECT rect;
	if (hwnd == NULL || !GetClientRect((HWND)hwnd, &rect)) return 0;
	return rect.bottom - rect.top;
}

static inline int ui2_win_text_length(void *hwnd) {
	return hwnd == NULL ? 0 : GetWindowTextLengthW((HWND)hwnd);
}

static inline int ui2_win_get_text(void *hwnd, wchar_t *buffer, int capacity) {
	if (hwnd == NULL || buffer == NULL || capacity <= 0) return 0;
	return GetWindowTextW((HWND)hwnd, buffer, capacity);
}

static inline void ui2_win_set_text(void *hwnd, const wchar_t *text) {
	if (hwnd != NULL) SetWindowTextW((HWND)hwnd, text == NULL ? L"" : text);
}

static inline void ui2_win_set_edit_options(void *hwnd, const wchar_t *placeholder,
		int readonly, int padding_left) {
	if (hwnd == NULL) return;
	SendMessageW((HWND)hwnd, EM_SETREADONLY, readonly ? TRUE : FALSE, 0);
#ifdef EM_SETCUEBANNER
	// Draw cue text in the control subclass. This remains reliable under Wine,
	// where EM_SETCUEBANNER may report support without painting anything.
	SendMessageW((HWND)hwnd, EM_SETCUEBANNER, TRUE, (LPARAM)L"");
#endif
	ui2_win_store_placeholder((HWND)hwnd, placeholder);
	SendMessageW((HWND)hwnd, EM_SETMARGINS, EC_LEFTMARGIN,
		MAKELPARAM(padding_left < 0 ? 0 : padding_left, 0));
	InvalidateRect((HWND)hwnd, NULL, TRUE);
}

static inline int ui2_win_placeholder_matches(void *hwnd, const wchar_t *expected) {
	if (hwnd == NULL) return 0;
	const wchar_t *placeholder = (const wchar_t *)GetPropW(
		(HWND)hwnd, ui2_win_placeholder_property());
	const wchar_t *value = expected == NULL ? L"" : expected;
	return placeholder != NULL && wcscmp(placeholder, value) == 0;
}

static inline uintptr_t ui2_win_widget_style(void *hwnd) {
	return hwnd == NULL ? 0 : (uintptr_t)GetWindowLongPtrW((HWND)hwnd, GWL_STYLE);
}

static inline void ui2_win_click(void *hwnd) {
	if (hwnd != NULL) SendMessageW((HWND)hwnd, BM_CLICK, 0, 0);
}

enum {
	UI2_WIN_ACCESSIBLE_ROLE_BUTTON = 1,
	UI2_WIN_ACCESSIBLE_NAME = 2,
	UI2_WIN_ACCESSIBLE_DEFAULT_ACTION = 4,
	UI2_WIN_ACCESSIBLE_FOCUSABLE = 8,
	UI2_WIN_ACCESSIBLE_UNAVAILABLE = 16
};

static inline unsigned int ui2_win_accessible_button_info(void *hwnd_ptr,
		const wchar_t *expected_name) {
	HWND hwnd = (HWND)hwnd_ptr;
	if (hwnd == NULL) return 0;
	IAccessible *accessible = NULL;
	if (FAILED(AccessibleObjectFromWindow(hwnd, OBJID_CLIENT, &ui2_iid_iaccessible,
			(void **)&accessible)) || accessible == NULL) {
		return 0;
	}
	VARIANT child;
	VARIANT role;
	VARIANT state;
	VariantInit(&child);
	VariantInit(&role);
	VariantInit(&state);
	child.vt = VT_I4;
	child.lVal = CHILDID_SELF;
	BSTR name = NULL;
	BSTR action = NULL;
	unsigned int info = 0;
	if (SUCCEEDED(accessible->lpVtbl->get_accRole(accessible, child, &role))
		&& role.vt == VT_I4 && role.lVal == ROLE_SYSTEM_PUSHBUTTON) {
		info |= UI2_WIN_ACCESSIBLE_ROLE_BUTTON;
	}
	if (SUCCEEDED(accessible->lpVtbl->get_accName(accessible, child, &name))
		&& name != NULL && expected_name != NULL && wcscmp(name, expected_name) == 0) {
		info |= UI2_WIN_ACCESSIBLE_NAME;
	}
	if (SUCCEEDED(accessible->lpVtbl->get_accDefaultAction(accessible, child, &action))
		&& action != NULL && SysStringLen(action) > 0) {
		info |= UI2_WIN_ACCESSIBLE_DEFAULT_ACTION;
	}
	if (SUCCEEDED(accessible->lpVtbl->get_accState(accessible, child, &state))
		&& state.vt == VT_I4) {
		if ((state.lVal & STATE_SYSTEM_FOCUSABLE) != 0) {
			info |= UI2_WIN_ACCESSIBLE_FOCUSABLE;
		}
		if ((state.lVal & STATE_SYSTEM_UNAVAILABLE) != 0) {
			info |= UI2_WIN_ACCESSIBLE_UNAVAILABLE;
		}
	}
	if (name != NULL) SysFreeString(name);
	if (action != NULL) SysFreeString(action);
	VariantClear(&role);
	VariantClear(&state);
	accessible->lpVtbl->Release(accessible);
	return info;
}

static inline int ui2_win_accessible_button_invoke(void *hwnd_ptr) {
	HWND hwnd = (HWND)hwnd_ptr;
	if (hwnd == NULL) return 0;
	IAccessible *accessible = NULL;
	if (FAILED(AccessibleObjectFromWindow(hwnd, OBJID_CLIENT, &ui2_iid_iaccessible,
			(void **)&accessible)) || accessible == NULL) {
		return 0;
	}
	VARIANT child;
	VariantInit(&child);
	child.vt = VT_I4;
	child.lVal = CHILDID_SELF;
	HRESULT result = accessible->lpVtbl->accDoDefaultAction(accessible, child);
	accessible->lpVtbl->Release(accessible);
	return SUCCEEDED(result);
}

static inline void ui2_win_dispatch_pending_messages(void) {
	MSG message;
	while (PeekMessageW(&message, NULL, 0, 0, PM_REMOVE)) {
		TranslateMessage(&message);
		DispatchMessageW(&message);
	}
}

static inline void ui2_win_get_selection(void *hwnd, unsigned int *start, unsigned int *end) {
	DWORD from = 0;
	DWORD to = 0;
	if (hwnd != NULL) SendMessageW((HWND)hwnd, EM_GETSEL, (WPARAM)&from, (LPARAM)&to);
	if (start != NULL) *start = from;
	if (end != NULL) *end = to;
}

static inline void ui2_win_set_selection(void *hwnd, unsigned int start, unsigned int end,
		int focus) {
	if (hwnd == NULL) return;
	if (focus) SetFocus((HWND)hwnd);
	SendMessageW((HWND)hwnd, EM_SETSEL, start, end);
	SendMessageW((HWND)hwnd, EM_SCROLLCARET, 0, 0);
}

static inline void ui2_win_replace_selection(void *hwnd, const wchar_t *text) {
	if (hwnd != NULL) SendMessageW((HWND)hwnd, EM_REPLACESEL, TRUE,
		(LPARAM)(text == NULL ? L"" : text));
}

static inline void ui2_win_combo_reset(void *hwnd) {
	if (hwnd != NULL) SendMessageW((HWND)hwnd, CB_RESETCONTENT, 0, 0);
}

static inline void ui2_win_combo_add(void *hwnd, const wchar_t *text) {
	if (hwnd != NULL) SendMessageW((HWND)hwnd, CB_ADDSTRING, 0,
		(LPARAM)(text == NULL ? L"" : text));
}

static inline void ui2_win_combo_select_text(void *hwnd, const wchar_t *text) {
	if (hwnd == NULL) return;
	LRESULT index = SendMessageW((HWND)hwnd, CB_FINDSTRINGEXACT, (WPARAM)-1,
		(LPARAM)(text == NULL ? L"" : text));
	SendMessageW((HWND)hwnd, CB_SETCURSEL, index == CB_ERR ? (WPARAM)-1 : (WPARAM)index, 0);
}

// Segoe UI, the Windows UI font, has no dingbats, no arrows and no emoji, so
// GDI paints a .notdef box for a check mark or a smiley. These families cover
// those ranges and keep the Segoe design for the rest of the string.
typedef struct {
	const wchar_t *family;
	int covers_astral;
} ui2_win_font_fallback;

static const ui2_win_font_fallback ui2_win_font_fallbacks[] = {
	{L"Segoe UI Symbol", 0},
	{L"Segoe UI Emoji", 1},
	{L"Segoe UI Historic", 0},
};

#define UI2_WIN_FONT_FALLBACK_COUNT \
	((int)(sizeof(ui2_win_font_fallbacks) / sizeof(ui2_win_font_fallbacks[0])))
// Control text is short; stop scanning long text area documents.
#define UI2_WIN_GLYPH_SCAN_LIMIT 1024

// Missing from some of the leaner Windows headers shipped with C compilers.
#ifndef GGI_MARK_NONEXISTING_GLYPHS
#define GGI_MARK_NONEXISTING_GLYPHS 1
#endif

// Characters that carry no glyph of their own, such as the variation selector
// that follows an emoji, are missing from every font by design.
static inline int ui2_win_glyph_optional(unsigned int unit) {
	if (unit < 0x20 || unit == 0x7f) return 1;
	if (unit >= 0x200b && unit <= 0x200f) return 1;
	if (unit >= 0x202a && unit <= 0x202e) return 1;
	if (unit >= 0xfe00 && unit <= 0xfe0f) return 1;
	return unit == 0xfeff;
}

// Counts the characters of `text` that `font` has no glyph for, or -1 when the
// font is unusable. `family`, when given, rejects a font the GDI mapper
// substituted because the requested family is not installed. `astral` reports
// characters above the BMP: GDI resolves glyphs per UTF-16 unit, so it always
// reports the surrogate halves of an emoji as missing.
static int ui2_win_font_gaps(HFONT font, const wchar_t *text, const wchar_t *family,
		int *astral) {
	if (astral != NULL) *astral = 0;
	if (font == NULL) return -1;
	HDC dc = CreateCompatibleDC(NULL);
	if (dc == NULL) return -1;
	HGDIOBJ previous = SelectObject(dc, font);
	int gaps = 0;
	if (family != NULL) {
		wchar_t face[LF_FACESIZE];
		face[0] = 0;
		if (GetTextFaceW(dc, LF_FACESIZE, face) == 0 || wcscmp(face, family) != 0) gaps = -1;
	}
	int index = 0;
	while (gaps >= 0 && text != NULL && text[index] != 0 && index < UI2_WIN_GLYPH_SCAN_LIMIT) {
		WORD glyphs[64];
		int count = 0;
		while (count < 64 && text[index + count] != 0) count++;
		if (GetGlyphIndicesW(dc, text + index, count, glyphs, GGI_MARK_NONEXISTING_GLYPHS)
			== GDI_ERROR) break;
		for (int i = 0; i < count; i++) {
			unsigned int unit = (unsigned int)text[index + i];
			if (unit >= 0xd800 && unit <= 0xdfff) {
				if (astral != NULL) *astral = 1;
			} else if (!ui2_win_glyph_optional(unit) && glyphs[i] == 0xffff) {
				gaps++;
			}
		}
		index += count;
	}
	SelectObject(dc, previous);
	DeleteDC(dc);
	return gaps;
}

static HFONT ui2_win_font_with_family(const LOGFONTW *base, const wchar_t *family) {
	LOGFONTW description = *base;
	description.lfCharSet = DEFAULT_CHARSET;
	lstrcpynW(description.lfFaceName, family, LF_FACESIZE);
	return CreateFontIndirectW(&description);
}

// Returns the family that can draw all of `text`, or NULL when `font` already
// can. A family is only picked when it has a glyph for every character, so the
// emoji font, which carries no letters, never takes over a mixed string.
static const wchar_t *ui2_win_fallback_family(HFONT font, const wchar_t *text) {
	if (text == NULL || text[0] == 0) return NULL;
	int astral = 0;
	int gaps = ui2_win_font_gaps(font, text, NULL, &astral);
	if (gaps <= 0 && !astral) return NULL;
	LOGFONTW base;
	if (GetObjectW(font, sizeof(base), &base) == 0) return NULL;
	const wchar_t *best = NULL;
	for (int i = 0; i < UI2_WIN_FONT_FALLBACK_COUNT; i++) {
		const ui2_win_font_fallback *candidate = &ui2_win_font_fallbacks[i];
		HFONT probe = ui2_win_font_with_family(&base, candidate->family);
		if (probe == NULL) continue;
		int probe_gaps = ui2_win_font_gaps(probe, text, candidate->family, NULL);
		DeleteObject(probe);
		if (probe_gaps != 0) continue;
		if (!astral || candidate->covers_astral) return candidate->family;
		if (gaps > 0 && best == NULL) best = candidate->family;
	}
	return best;
}

static inline void *ui2_win_create_font(void *hwnd, double point_size,
		const wchar_t *family, int bold, int italic, int underline, int strikeout,
		const wchar_t *text) {
	UINT dpi = 96;
	if (hwnd != NULL) {
		HDC dc = GetDC((HWND)hwnd);
		if (dc != NULL) {
			dpi = (UINT)GetDeviceCaps(dc, LOGPIXELSY);
			ReleaseDC((HWND)hwnd, dc);
		}
	}
	double size = point_size > 0 ? point_size : 15.0;
	int height = -MulDiv((int)(size * 10.0), (int)dpi, 720);
	HFONT font = CreateFontW(height, 0, 0, 0, bold ? FW_BOLD : FW_NORMAL,
		italic ? TRUE : FALSE, underline ? TRUE : FALSE, strikeout ? TRUE : FALSE,
		DEFAULT_CHARSET,
		OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, CLEARTYPE_QUALITY,
		DEFAULT_PITCH | FF_DONTCARE,
		family == NULL || family[0] == 0 ? L"Segoe UI" : family);
	if (font == NULL) return NULL;
	const wchar_t *fallback = ui2_win_fallback_family(font, text);
	if (fallback == NULL) return font;
	LOGFONTW base;
	if (GetObjectW(font, sizeof(base), &base) == 0) return font;
	HFONT replacement = ui2_win_font_with_family(&base, fallback);
	if (replacement == NULL) return font;
	DeleteObject(font);
	return replacement;
}

// Measures one line of text in the font a label with this style is given, so
// layout can size a label to its text.
static inline double ui2_win_measure_text(void *hwnd, double point_size,
		const wchar_t *family, int bold, int italic, const wchar_t *text) {
	HFONT font = (HFONT)ui2_win_create_font(hwnd, point_size, family, bold, italic, 0, 0, text);
	HDC dc = GetDC((HWND)hwnd);
	if (dc == NULL) {
		if (font != NULL) DeleteObject(font);
		return 0;
	}
	HGDIOBJ previous = font != NULL ? SelectObject(dc, font) : NULL;
	SIZE size = { 0, 0 };
	GetTextExtentPoint32W(dc, text, (int)wcslen(text), &size);
	if (previous != NULL) SelectObject(dc, previous);
	ReleaseDC((HWND)hwnd, dc);
	if (font != NULL) DeleteObject(font);
	return (double)size.cx;
}

// Reports how many characters of `text` the font cannot draw, so tests can
// assert that a control ended up with a font that covers its text.
static inline int ui2_win_font_missing_glyphs(void *font, const wchar_t *text) {
	return ui2_win_font_gaps((HFONT)font, text, NULL, NULL);
}

static inline void ui2_win_font_family(void *font, wchar_t *buffer, int capacity) {
	if (buffer == NULL || capacity <= 0) return;
	buffer[0] = 0;
	LOGFONTW description;
	if (font == NULL || GetObjectW((HFONT)font, sizeof(description), &description) == 0) return;
	lstrcpynW(buffer, description.lfFaceName, capacity);
}

static inline void *ui2_win_widget_font(void *hwnd) {
	return hwnd == NULL ? NULL : (void *)SendMessageW((HWND)hwnd, WM_GETFONT, 0, 0);
}

static inline void ui2_win_apply_font(void *hwnd, void *font) {
	if (hwnd != NULL && font != NULL) SendMessageW((HWND)hwnd, WM_SETFONT, (WPARAM)font, TRUE);
}

// Fallbacks are shared by every control that borrows them and are never
// destroyed, so a control can keep one for as long as it lives.
#define UI2_WIN_FONT_VARIANT_LIMIT 32

static HFONT ui2_win_font_variant(HFONT base, const wchar_t *family) {
	static LOGFONTW descriptions[UI2_WIN_FONT_VARIANT_LIMIT];
	static HFONT fonts[UI2_WIN_FONT_VARIANT_LIMIT];
	static int count = 0;
	LOGFONTW description;
	if (base == NULL || GetObjectW(base, sizeof(description), &description) == 0) return NULL;
	description.lfCharSet = DEFAULT_CHARSET;
	ZeroMemory(description.lfFaceName, sizeof(description.lfFaceName));
	lstrcpynW(description.lfFaceName, family, LF_FACESIZE);
	for (int i = 0; i < count; i++) {
		if (memcmp(&descriptions[i], &description, sizeof(LOGFONTW)) == 0) return fonts[i];
	}
	if (count == UI2_WIN_FONT_VARIANT_LIMIT) return NULL;
	HFONT font = CreateFontIndirectW(&description);
	if (font == NULL) return NULL;
	descriptions[count] = description;
	fonts[count] = font;
	count++;
	return font;
}

// Keeps the native system font on controls that render with the platform look,
// switching to a fallback family only for text the message font cannot draw.
static inline void ui2_win_apply_text_font(void *hwnd_ptr, const wchar_t *text) {
	HWND hwnd = (HWND)hwnd_ptr;
	if (hwnd == NULL) return;
	HFONT font = ui2_win_system_font();
	const wchar_t *family = ui2_win_fallback_family(font, text);
	if (family != NULL) {
		HFONT variant = ui2_win_font_variant(font, family);
		if (variant != NULL) font = variant;
	}
	if ((HFONT)SendMessageW(hwnd, WM_GETFONT, 0, 0) != font) {
		SendMessageW(hwnd, WM_SETFONT, (WPARAM)font, TRUE);
	}
}

// Text typed or pasted into an edit control never passes through the element
// tree, so the control picks its own fallback family for what it now holds.
static inline void ui2_win_refresh_text_font(HWND hwnd) {
	int length = GetWindowTextLengthW(hwnd);
	if (length <= 0 || length > UI2_WIN_GLYPH_SCAN_LIMIT) return;
	wchar_t text[UI2_WIN_GLYPH_SCAN_LIMIT + 1];
	if (GetWindowTextW(hwnd, text, length + 1) <= 0) return;
	HFONT base = (HFONT)SendMessageW(hwnd, WM_GETFONT, 0, 0);
	if (base == NULL) base = ui2_win_system_font();
	const wchar_t *family = ui2_win_fallback_family(base, text);
	if (family == NULL) return;
	HFONT variant = ui2_win_font_variant(base, family);
	if (variant != NULL && variant != base) {
		SendMessageW(hwnd, WM_SETFONT, (WPARAM)variant, TRUE);
	}
}

static inline void *ui2_win_create_brush(unsigned int color) {
	return CreateSolidBrush(ui2_win_color(color));
}

static inline void ui2_win_delete_object(void *object) {
	if (object != NULL) DeleteObject((HGDIOBJ)object);
}

static inline intptr_t ui2_win_apply_control_colors(void *dc_ptr, unsigned int foreground,
		unsigned int background, int transparent, void *brush) {
	HDC dc = (HDC)dc_ptr;
	if (dc == NULL) return 0;
	SetTextColor(dc, ui2_win_color(foreground));
	if (transparent) {
		SetBkMode(dc, TRANSPARENT);
		return (intptr_t)GetStockObject(HOLLOW_BRUSH);
	}
	SetBkMode(dc, OPAQUE);
	SetBkColor(dc, ui2_win_color(background));
	return (intptr_t)brush;
}

static inline int ui2_win_border_width(double width, int extent) {
	if (width <= 0.0 || extent <= 0) return 0;
	int pixels = (int)(width + 0.5);
	if (pixels < 1) pixels = 1;
	return pixels < extent ? pixels : extent;
}

static inline void ui2_win_draw_borders(HDC dc, const RECT *rect, unsigned int color,
		double left_width, double top_width, double right_width, double bottom_width) {
	if (dc == NULL || rect == NULL) return;
	int width = rect->right - rect->left;
	int height = rect->bottom - rect->top;
	int left = ui2_win_border_width(left_width, width);
	int top = ui2_win_border_width(top_width, height);
	int right = ui2_win_border_width(right_width, width);
	int bottom = ui2_win_border_width(bottom_width, height);
	if (left == 0 && top == 0 && right == 0 && bottom == 0) return;
	HBRUSH brush = CreateSolidBrush(ui2_win_color(color));
	if (brush == NULL) return;
	RECT edge;
	if (left > 0) {
		edge = (RECT){rect->left, rect->top, rect->left + left, rect->bottom};
		FillRect(dc, &edge, brush);
	}
	if (top > 0) {
		edge = (RECT){rect->left, rect->top, rect->right, rect->top + top};
		FillRect(dc, &edge, brush);
	}
	if (right > 0) {
		edge = (RECT){rect->right - right, rect->top, rect->right, rect->bottom};
		FillRect(dc, &edge, brush);
	}
	if (bottom > 0) {
		edge = (RECT){rect->left, rect->bottom - bottom, rect->right, rect->bottom};
		FillRect(dc, &edge, brush);
	}
	DeleteObject(brush);
}

// An even border on a rounded box is stroked as one rounded rectangle so it
// follows the corners; anything else is drawn side by side.
static inline void ui2_win_draw_box_borders(HDC dc, const RECT *rect, unsigned int color,
		double left_width, double top_width, double right_width, double bottom_width,
		double radius) {
	if (dc == NULL || rect == NULL) return;
	if (radius <= 0.5 || left_width <= 0 || left_width != top_width
		|| left_width != right_width || left_width != bottom_width) {
		ui2_win_draw_borders(dc, rect, color, left_width, top_width, right_width, bottom_width);
		return;
	}
	int width = (int)(left_width + 0.5);
	if (width < 1) width = 1;
	HPEN pen = CreatePen(PS_INSIDEFRAME, width, ui2_win_color(color));
	if (pen == NULL) return;
	HGDIOBJ old_pen = SelectObject(dc, pen);
	HGDIOBJ old_brush = SelectObject(dc, GetStockObject(NULL_BRUSH));
	int diameter = (int)(radius * 2.0 + 0.5);
	RoundRect(dc, rect->left, rect->top, rect->right, rect->bottom, diameter, diameter);
	SelectObject(dc, old_brush);
	SelectObject(dc, old_pen);
	DeleteObject(pen);
}

static inline void ui2_win_paint_control_border(void *hwnd_ptr, unsigned int color,
		double radius, double left, double top, double right, double bottom) {
	HWND hwnd = (HWND)hwnd_ptr;
	if (hwnd == NULL) return;
	HDC dc = GetDC(hwnd);
	if (dc == NULL) return;
	RECT rect;
	GetClientRect(hwnd, &rect);
	HRGN clip = NULL;
	if (radius > 0.5) {
		int diameter = (int)(radius * 2.0 + 0.5);
		clip = CreateRoundRectRgn(rect.left, rect.top, rect.right + 1, rect.bottom + 1,
			diameter, diameter);
		if (clip != NULL) SelectClipRgn(dc, clip);
	}
	ui2_win_draw_box_borders(dc, &rect, color, left, top, right, bottom, radius);
	if (clip != NULL) {
		SelectClipRgn(dc, NULL);
		DeleteObject(clip);
	}
	ReleaseDC(hwnd, dc);
}

static inline void ui2_win_fill_background(HDC dc, const RECT *rect,
		unsigned int background, double radius) {
	HBRUSH brush = CreateSolidBrush(ui2_win_color(background));
	if (brush == NULL) return;
	if (radius > 0.5) {
		HPEN pen = CreatePen(PS_NULL, 0, ui2_win_color(background));
		HGDIOBJ old_brush = SelectObject(dc, brush);
		HGDIOBJ old_pen = SelectObject(dc, pen);
		int diameter = (int)(radius * 2.0 + 0.5);
		RoundRect(dc, rect->left, rect->top, rect->right, rect->bottom, diameter, diameter);
		SelectObject(dc, old_pen);
		SelectObject(dc, old_brush);
		DeleteObject(pen);
	} else {
		FillRect(dc, rect, brush);
	}
	DeleteObject(brush);
}

// One vertex of a gradient mesh: a point in the box and its color there.
typedef struct ui2_win_mesh_vertex {
	int x;
	int y;
	unsigned int color;
} ui2_win_mesh_vertex;

// Fills a box with a solid color or a gradient mesh at `opacity`, over whatever
// the DC already holds (the parent's backdrop). Translucency and gradients are
// drawn into an offscreen bitmap and blended in, clipped to the rounded corners.
// GradientFill writes colors without blending, so a gradient's own stop opacity
// is not drawn; the box's fill opacity is.
static inline void ui2_win_fill_box(HDC dc, const RECT *rect, unsigned int background,
		double radius, double opacity, const ui2_win_mesh_vertex *vertices, int vertex_count,
		const unsigned int *triangles, int triangle_count) {
	if (opacity <= 0.0) return;
	int width = rect->right - rect->left;
	int height = rect->bottom - rect->top;
	if (width <= 0 || height <= 0) return;
	if (opacity >= 1.0 && vertex_count == 0) {
		ui2_win_fill_background(dc, rect, background, radius);
		return;
	}
	HDC memory = CreateCompatibleDC(dc);
	HBITMAP bitmap = CreateCompatibleBitmap(dc, width, height);
	if (memory == NULL || bitmap == NULL) {
		if (bitmap != NULL) DeleteObject(bitmap);
		if (memory != NULL) DeleteDC(memory);
		ui2_win_fill_background(dc, rect, background, radius);
		return;
	}
	HGDIOBJ old_bitmap = SelectObject(memory, bitmap);
	RECT local = { 0, 0, width, height };
	if (vertex_count > 0 && triangle_count > 0) {
		TRIVERTEX *mesh = (TRIVERTEX *)HeapAlloc(GetProcessHeap(), 0,
			(size_t)vertex_count * sizeof(TRIVERTEX));
		if (mesh != NULL) {
			for (int i = 0; i < vertex_count; i++) {
				unsigned int color = vertices[i].color;
				mesh[i].x = vertices[i].x;
				mesh[i].y = vertices[i].y;
				mesh[i].Red = (COLOR16)(((color >> 16) & 0xff) << 8);
				mesh[i].Green = (COLOR16)(((color >> 8) & 0xff) << 8);
				mesh[i].Blue = (COLOR16)((color & 0xff) << 8);
				mesh[i].Alpha = 0xff00;
			}
			GradientFill(memory, mesh, (ULONG)vertex_count, (PVOID)triangles, (ULONG)triangle_count,
				GRADIENT_FILL_TRIANGLE);
			HeapFree(GetProcessHeap(), 0, mesh);
		}
	} else {
		HBRUSH brush = CreateSolidBrush(ui2_win_color(background));
		if (brush != NULL) {
			FillRect(memory, &local, brush);
			DeleteObject(brush);
		}
	}
	HRGN clip = NULL;
	if (radius > 0.5) {
		int diameter = (int)(radius * 2.0 + 0.5);
		POINT origin = { 0, 0 };
		GetViewportOrgEx(dc, &origin);
		clip = CreateRoundRectRgn(rect->left + origin.x, rect->top + origin.y,
			rect->right + origin.x + 1, rect->bottom + origin.y + 1, diameter, diameter);
		if (clip != NULL) ExtSelectClipRgn(dc, clip, RGN_AND);
	}
	if (opacity >= 1.0) {
		BitBlt(dc, rect->left, rect->top, width, height, memory, 0, 0, SRCCOPY);
	} else {
		BLENDFUNCTION blend = { AC_SRC_OVER, 0, (BYTE)(opacity * 255.0 + 0.5), 0 };
		AlphaBlend(dc, rect->left, rect->top, width, height, memory, 0, 0, width, height, blend);
	}
	if (clip != NULL) {
		SelectClipRgn(dc, NULL);
		DeleteObject(clip);
	}
	SelectObject(memory, old_bitmap);
	DeleteObject(bitmap);
	DeleteDC(memory);
}

static inline void ui2_win_paint_parent_background(HWND hwnd, HDC dc) {
	HWND parent = GetParent(hwnd);
	if (parent == NULL) return;
	POINT parent_origin = {0, 0};
	MapWindowPoints(parent, hwnd, &parent_origin, 1);
	int saved = SaveDC(dc);
	OffsetViewportOrgEx(dc, parent_origin.x, parent_origin.y, NULL);
	SendMessageW(parent, UI2_WM_PAINT_BACKGROUND, (WPARAM)dc, 0);
	if (saved != 0) {
		RestoreDC(dc, saved);
	} else {
		OffsetViewportOrgEx(dc, -parent_origin.x, -parent_origin.y, NULL);
	}
}

// A view's vector path (ui `shape`), packed seven doubles per command: verb
// (move, line, quad, cubic, close), x, y and the control points.
typedef struct ui2_win_shape {
	const double *commands;
	int count;
	int has_fill;
	unsigned int fill;
	double fill_opacity;
	int has_stroke;
	unsigned int stroke;
	double stroke_opacity;
	double stroke_width;
	int join;  /* round, miter, bevel */
	int cap;   /* round, butt, square */
	int even_odd;
} ui2_win_shape;

// GDI+ draws shapes antialiased, which GDI cannot. Its flat API is looked up
// in gdiplus.dll at run time, so applications need no extra library to link.
typedef struct ui2_gdip_startup_input {
	UINT32 version;
	void *debug_callback;
	BOOL suppress_background_thread;
	BOOL suppress_external_codecs;
} ui2_gdip_startup_input;

typedef int (WINAPI *ui2_gdip_startup_fn)(ULONG_PTR *, const ui2_gdip_startup_input *, void *);
typedef int (WINAPI *ui2_gdip_from_hdc_fn)(HDC, void **);
typedef int (WINAPI *ui2_gdip_set_int_fn)(void *, int);
typedef int (WINAPI *ui2_gdip_create_path_fn)(int, void **);
typedef int (WINAPI *ui2_gdip_path_fn)(void *);
typedef int (WINAPI *ui2_gdip_add_line_fn)(void *, float, float, float, float);
typedef int (WINAPI *ui2_gdip_add_bezier_fn)(void *, float, float, float, float, float, float, float, float);
typedef int (WINAPI *ui2_gdip_solid_fill_fn)(unsigned int, void **);
typedef int (WINAPI *ui2_gdip_fill_path_fn)(void *, void *, void *);
typedef int (WINAPI *ui2_gdip_create_pen_fn)(unsigned int, float, int, void **);
typedef int (WINAPI *ui2_gdip_set_float_fn)(void *, float);
typedef int (WINAPI *ui2_gdip_draw_path_fn)(void *, void *, void *);

typedef struct ui2_gdip_api {
	int loaded;
	int ok;
	ui2_gdip_from_hdc_fn from_hdc;
	ui2_gdip_set_int_fn smoothing;
	ui2_gdip_set_int_fn pixel_offset;
	ui2_gdip_create_path_fn create_path;
	ui2_gdip_path_fn start_figure;
	ui2_gdip_path_fn close_figure;
	ui2_gdip_add_line_fn add_line;
	ui2_gdip_add_bezier_fn add_bezier;
	ui2_gdip_solid_fill_fn solid_fill;
	ui2_gdip_fill_path_fn fill_path;
	ui2_gdip_create_pen_fn create_pen;
	ui2_gdip_set_int_fn pen_join;
	ui2_gdip_set_int_fn pen_start_cap;
	ui2_gdip_set_int_fn pen_end_cap;
	ui2_gdip_set_float_fn pen_miter_limit;
	ui2_gdip_draw_path_fn draw_path;
	ui2_gdip_path_fn delete_path;
	ui2_gdip_path_fn delete_brush;
	ui2_gdip_path_fn delete_pen;
	ui2_gdip_path_fn delete_graphics;
} ui2_gdip_api;

static inline ui2_gdip_api *ui2_gdip(void) {
	static ui2_gdip_api api;
	if (api.loaded) return api.ok ? &api : NULL;
	api.loaded = 1;
	HMODULE module = LoadLibraryW(L"gdiplus.dll");
	if (module == NULL) return NULL;
#define UI2_GDIP(field, type, name) api.field = (type)(void *)GetProcAddress(module, name); \
	if (api.field == NULL) return NULL;
	ui2_gdip_startup_fn startup = (ui2_gdip_startup_fn)(void *)GetProcAddress(module, "GdiplusStartup");
	if (startup == NULL) return NULL;
	UI2_GDIP(from_hdc, ui2_gdip_from_hdc_fn, "GdipCreateFromHDC")
	UI2_GDIP(smoothing, ui2_gdip_set_int_fn, "GdipSetSmoothingMode")
	UI2_GDIP(pixel_offset, ui2_gdip_set_int_fn, "GdipSetPixelOffsetMode")
	UI2_GDIP(create_path, ui2_gdip_create_path_fn, "GdipCreatePath")
	UI2_GDIP(start_figure, ui2_gdip_path_fn, "GdipStartPathFigure")
	UI2_GDIP(close_figure, ui2_gdip_path_fn, "GdipClosePathFigure")
	UI2_GDIP(add_line, ui2_gdip_add_line_fn, "GdipAddPathLine")
	UI2_GDIP(add_bezier, ui2_gdip_add_bezier_fn, "GdipAddPathBezier")
	UI2_GDIP(solid_fill, ui2_gdip_solid_fill_fn, "GdipCreateSolidFill")
	UI2_GDIP(fill_path, ui2_gdip_fill_path_fn, "GdipFillPath")
	UI2_GDIP(create_pen, ui2_gdip_create_pen_fn, "GdipCreatePen1")
	UI2_GDIP(pen_join, ui2_gdip_set_int_fn, "GdipSetPenLineJoin")
	UI2_GDIP(pen_start_cap, ui2_gdip_set_int_fn, "GdipSetPenStartCap")
	UI2_GDIP(pen_end_cap, ui2_gdip_set_int_fn, "GdipSetPenEndCap")
	UI2_GDIP(pen_miter_limit, ui2_gdip_set_float_fn, "GdipSetPenMiterLimit")
	UI2_GDIP(draw_path, ui2_gdip_draw_path_fn, "GdipDrawPath")
	UI2_GDIP(delete_path, ui2_gdip_path_fn, "GdipDeletePath")
	UI2_GDIP(delete_brush, ui2_gdip_path_fn, "GdipDeleteBrush")
	UI2_GDIP(delete_pen, ui2_gdip_path_fn, "GdipDeletePen")
	UI2_GDIP(delete_graphics, ui2_gdip_path_fn, "GdipDeleteGraphics")
#undef UI2_GDIP
	ULONG_PTR token = 0;
	ui2_gdip_startup_input input = { 1, NULL, FALSE, FALSE };
	if (startup(&token, &input, NULL) != 0) return NULL;
	api.ok = 1;
	return &api;
}

static inline unsigned int ui2_gdip_argb(unsigned int rgb, double opacity) {
	double a = opacity < 0 ? 0 : (opacity > 1 ? 1 : opacity);
	return ((unsigned int)(a * 255.0 + 0.5) << 24) | (rgb & 0xffffff);
}

static inline void ui2_win_draw_shape(HDC dc, const ui2_win_shape *shape) {
	if (shape == NULL || shape->commands == NULL || shape->count <= 0) return;
	ui2_gdip_api *gdip = ui2_gdip();
	if (gdip == NULL) return;
	void *graphics = NULL;
	if (gdip->from_hdc(dc, &graphics) != 0 || graphics == NULL) return;
	gdip->smoothing(graphics, 4 /* SmoothingModeAntiAlias */);
	gdip->pixel_offset(graphics, 4 /* PixelOffsetModeHalf */);
	void *path = NULL;
	if (gdip->create_path(shape->even_odd ? 0 : 1, &path) != 0 || path == NULL) {
		gdip->delete_graphics(graphics);
		return;
	}
	double cx = 0, cy = 0;
	int started = 0;
	for (int i = 0; i < shape->count; i++) {
		const double *c = shape->commands + i * 7;
		int verb = (int)c[0];
		if (verb == 0) {
			gdip->start_figure(path);
			cx = c[1];
			cy = c[2];
			started = 1;
			continue;
		}
		if (verb == 4) {
			if (started) gdip->close_figure(path);
			continue;
		}
		if (!started) {
			cx = c[1];
			cy = c[2];
			started = 1;
			if (verb == 1) continue;
		}
		if (verb == 1) {
			gdip->add_line(path, (float)cx, (float)cy, (float)c[1], (float)c[2]);
		} else if (verb == 2) {
			/* A quadratic as the cubic with controls two thirds of the way in. */
			double c1x = cx + 2.0 / 3.0 * (c[3] - cx), c1y = cy + 2.0 / 3.0 * (c[4] - cy);
			double c2x = c[1] + 2.0 / 3.0 * (c[3] - c[1]), c2y = c[2] + 2.0 / 3.0 * (c[4] - c[2]);
			gdip->add_bezier(path, (float)cx, (float)cy, (float)c1x, (float)c1y, (float)c2x,
				(float)c2y, (float)c[1], (float)c[2]);
		} else if (verb == 3) {
			gdip->add_bezier(path, (float)cx, (float)cy, (float)c[3], (float)c[4], (float)c[5],
				(float)c[6], (float)c[1], (float)c[2]);
		}
		cx = c[1];
		cy = c[2];
	}
	if (shape->has_fill) {
		void *brush = NULL;
		if (gdip->solid_fill(ui2_gdip_argb(shape->fill, shape->fill_opacity), &brush) == 0) {
			gdip->fill_path(graphics, brush, path);
			gdip->delete_brush(brush);
		}
	}
	if (shape->has_stroke && shape->stroke_width > 0) {
		void *pen = NULL;
		if (gdip->create_pen(ui2_gdip_argb(shape->stroke, shape->stroke_opacity),
				(float)shape->stroke_width, 2 /* UnitPixel */, &pen) == 0) {
			static const int joins[] = { 2 /* round */, 0 /* miter */, 1 /* bevel */ };
			static const int caps[] = { 2 /* round */, 0 /* flat */, 1 /* square */ };
			gdip->pen_join(pen, joins[shape->join % 3]);
			gdip->pen_start_cap(pen, caps[shape->cap % 3]);
			gdip->pen_end_cap(pen, caps[shape->cap % 3]);
			gdip->pen_miter_limit(pen, 4.0f);
			gdip->draw_path(graphics, pen, path);
			gdip->delete_pen(pen);
		}
	}
	gdip->delete_path(path);
	gdip->delete_graphics(graphics);
}

static inline void ui2_win_paint_background_into_fx(void *hwnd_ptr, void *dc_ptr,
		unsigned int background, double radius, int transparent,
		unsigned int border_color, double border_left, double border_top,
		double border_right, double border_bottom, double opacity,
		const ui2_win_mesh_vertex *vertices, int vertex_count,
		const unsigned int *triangles, int triangle_count, const ui2_win_shape *shape) {
	HWND hwnd = (HWND)hwnd_ptr;
	HDC dc = (HDC)dc_ptr;
	if (hwnd == NULL || dc == NULL) return;

	// UI2Container parents paint with WS_CLIPCHILDREN, so a child cannot leave
	// clear pixels untouched. Rebuild the ancestor backdrop in this DC first;
	// this preserves both color-key pixels and rounded ancestor boundaries.
	HWND parent = GetParent(hwnd);
	ui2_win_paint_parent_background(hwnd, dc);

	RECT rect;
	GetClientRect(hwnd, &rect);
	if (parent == NULL && transparent) {
		// A top-level window has no native surface to inherit from. Its declared
		// background is the deterministic clear color (and may be a color key).
		ui2_win_fill_background(dc, &rect, background, 0.0);
	}
	if (!transparent) {
		ui2_win_fill_box(dc, &rect, background, radius, opacity, vertices, vertex_count,
			triangles, triangle_count);
	}
	ui2_win_draw_shape(dc, shape);
	HRGN clip = NULL;
	if (radius > 0.5) {
		int diameter = (int)(radius * 2.0 + 0.5);
		clip = CreateRoundRectRgn(rect.left, rect.top, rect.right + 1, rect.bottom + 1,
			diameter, diameter);
		if (clip != NULL) SelectClipRgn(dc, clip);
	}
	ui2_win_draw_box_borders(dc, &rect, border_color, border_left, border_top,
		border_right, border_bottom, radius);
	if (clip != NULL) {
		SelectClipRgn(dc, NULL);
		DeleteObject(clip);
	}
}

static inline void ui2_win_paint_background_into(void *hwnd_ptr, void *dc_ptr,
		unsigned int background, double radius, int transparent,
		unsigned int border_color, double border_left, double border_top,
		double border_right, double border_bottom) {
	ui2_win_paint_background_into_fx(hwnd_ptr, dc_ptr, background, radius, transparent,
		border_color, border_left, border_top, border_right, border_bottom, 1.0, NULL, 0, NULL, 0,
		NULL);
}

static inline void ui2_win_paint_background_fx(void *hwnd_ptr, unsigned int background,
		double radius, int transparent, unsigned int border_color, double border_left,
		double border_top, double border_right, double border_bottom, double opacity,
		const ui2_win_mesh_vertex *vertices, int vertex_count, const unsigned int *triangles,
		int triangle_count, const ui2_win_shape *shape) {
	HWND hwnd = (HWND)hwnd_ptr;
	PAINTSTRUCT paint;
	HDC dc = BeginPaint(hwnd, &paint);
	if (dc != NULL) {
		ui2_win_paint_background_into_fx(hwnd, dc, background, radius, transparent,
			border_color, border_left, border_top, border_right, border_bottom, opacity,
			vertices, vertex_count, triangles, triangle_count, shape);
	}
	EndPaint(hwnd, &paint);
}

static inline void ui2_win_paint_background(void *hwnd_ptr, unsigned int background,
		double radius, int transparent, unsigned int border_color, double border_left,
		double border_top, double border_right, double border_bottom) {
	ui2_win_paint_background_fx(hwnd_ptr, background, radius, transparent, border_color,
		border_left, border_top, border_right, border_bottom, 1.0, NULL, 0, NULL, 0, NULL);
}

static inline void ui2_win_paint_transparent_button(void *hwnd_ptr,
		unsigned int foreground, double radius, unsigned int border_color,
		double border_left, double border_top, double border_right,
		double border_bottom) {
	HWND hwnd = (HWND)hwnd_ptr;
	if (hwnd == NULL) return;
	PAINTSTRUCT paint;
	HDC dc = BeginPaint(hwnd, &paint);
	if (dc != NULL) {
		ui2_win_paint_parent_background(hwnd, dc);
		RECT rect;
		GetClientRect(hwnd, &rect);
		HRGN clip = NULL;
		if (radius > 0.5) {
			int diameter = (int)(radius * 2.0 + 0.5);
			clip = CreateRoundRectRgn(rect.left, rect.top, rect.right + 1,
				rect.bottom + 1, diameter, diameter);
			if (clip != NULL) SelectClipRgn(dc, clip);
		}
		ui2_win_draw_box_borders(dc, &rect, border_color, border_left, border_top,
			border_right, border_bottom, radius);
		if (clip != NULL) {
			SelectClipRgn(dc, NULL);
			DeleteObject(clip);
		}

		int length = GetWindowTextLengthW(hwnd);
		wchar_t *text = (wchar_t *)HeapAlloc(GetProcessHeap(), HEAP_ZERO_MEMORY,
			(size_t)(length + 1) * sizeof(wchar_t));
		if (text != NULL) {
			GetWindowTextW(hwnd, text, length + 1);
			HFONT font = (HFONT)SendMessageW(hwnd, WM_GETFONT, 0, 0);
			HGDIOBJ old_font = font == NULL ? NULL : SelectObject(dc, font);
			int old_mode = SetBkMode(dc, TRANSPARENT);
			COLORREF old_color = SetTextColor(dc, IsWindowEnabled(hwnd)
				? ui2_win_color(foreground) : GetSysColor(COLOR_GRAYTEXT));
			RECT text_rect = rect;
			if ((SendMessageW(hwnd, BM_GETSTATE, 0, 0) & BST_PUSHED) != 0) {
				OffsetRect(&text_rect, 1, 1);
			}
			DrawTextW(dc, text, length, &text_rect, DT_CENTER | DT_VCENTER
				| DT_SINGLELINE | DT_END_ELLIPSIS | DT_NOPREFIX);
			SetTextColor(dc, old_color);
			SetBkMode(dc, old_mode);
			if (old_font != NULL) SelectObject(dc, old_font);
			HeapFree(GetProcessHeap(), 0, text);
		}
		if (GetFocus() == hwnd) {
			RECT focus = rect;
			InflateRect(&focus, -3, -3);
			DrawFocusRect(dc, &focus);
		}
	}
	EndPaint(hwnd, &paint);
}

static inline void ui2_win_invalidate(void *hwnd) {
	if (hwnd != NULL) InvalidateRect((HWND)hwnd, NULL, TRUE);
}

static inline void ui2_win_invalidate_parent(void *hwnd) {
	if (hwnd != NULL) {
		HWND parent = GetParent((HWND)hwnd);
		if (parent != NULL) InvalidateRect(parent, NULL, TRUE);
	}
}

static inline void *ui2_win_set_bitmap(void *hwnd_ptr, const wchar_t *path,
		int width, int height) {
	HWND hwnd = (HWND)hwnd_ptr;
	if (hwnd == NULL) return NULL;
	HBITMAP image = NULL;
	if (path != NULL && path[0] != 0) {
		image = (HBITMAP)LoadImageW(NULL, path, IMAGE_BITMAP,
			width > 0 ? width : 0, height > 0 ? height : 0,
			LR_LOADFROMFILE | LR_CREATEDIBSECTION);
	}
	HBITMAP old = (HBITMAP)SendMessageW(hwnd, STM_SETIMAGE, IMAGE_BITMAP, (LPARAM)image);
	if (old != NULL && old != image) DeleteObject(old);
	return image;
}

static inline void ui2_win_clear_bitmap(void *hwnd_ptr) {
	HWND hwnd = (HWND)hwnd_ptr;
	if (hwnd == NULL) return;
	HBITMAP old = (HBITMAP)SendMessageW(hwnd, STM_SETIMAGE, IMAGE_BITMAP, 0);
	if (old != NULL) DeleteObject(old);
}

// Each axis of a Scroll element is kept on a standard scroll bar of its window, which
// the system shows while the content is longer than what the window shows of it.
static inline int ui2_win_scroll_bar(int horizontal) {
	return horizontal ? SB_HORZ : SB_VERT;
}

static inline int ui2_win_set_scroll_page(HWND hwnd, int bar, int content, int page, int position) {
	SCROLLINFO info;
	ZeroMemory(&info, sizeof(info));
	info.cbSize = sizeof(info);
	info.fMask = SIF_RANGE | SIF_PAGE | SIF_POS;
	info.nMin = 0;
	info.nMax = content > 0 ? content - 1 : 0;
	info.nPage = (UINT)(page > 0 ? page : 0);
	info.nPos = position;
	SetScrollInfo(hwnd, bar, &info, TRUE);
	info.fMask = SIF_POS;
	GetScrollInfo(hwnd, bar, &info);
	return info.nPos;
}

static inline int ui2_win_set_scroll(void *hwnd_ptr, int content, int position, int horizontal) {
	HWND hwnd = (HWND)hwnd_ptr;
	RECT rect;
	GetClientRect(hwnd, &rect);
	return ui2_win_set_scroll_page(hwnd, ui2_win_scroll_bar(horizontal), content,
		horizontal ? rect.right - rect.left : rect.bottom - rect.top, position);
}

// Settles how much of each axis a Scroll element shows once its bars are in place.
// Each bar takes room from the axis the other one pages over, so neither page can be
// read off the client area while the other bar may still come or go. Which bars are
// needed follows from the area the window has with neither: a vertical bar when the
// content is taller than that, a horizontal one when it is wider than what the
// vertical bar leaves, and a vertical one after all when the horizontal bar is what
// makes the content too tall.
static inline void ui2_win_scroll_pages(int width, int height, int content_width,
		int content_height, int bar_width, int bar_height, int *page_width, int *page_height) {
	int vertical = content_height > height;
	int horizontal = content_width > width - (vertical ? bar_width : 0);
	if (horizontal && !vertical) vertical = content_height > height - bar_height;
	*page_width = width - (vertical ? bar_width : 0);
	*page_height = height - (horizontal ? bar_height : 0);
}

// Makes a standard bar show exactly when it is needed. A range that outgrows its page
// brings the bar in and one that fits takes it away, so this normally finds nothing to
// do. Asking outright keeps the horizontal bar from resting on that alone: the window
// is created with the style for the vertical bar only.
static inline void ui2_win_ensure_scroll_bar(HWND hwnd, int bar, int needed) {
	DWORD style = bar == SB_HORZ ? WS_HSCROLL : WS_VSCROLL;
	int showing = (GetWindowLongPtrW(hwnd, GWL_STYLE) & style) != 0;
	if (showing != (needed != 0)) ShowScrollBar(hwnd, bar, needed ? TRUE : FALSE);
}

// Sets both bars of a Scroll element together, for one that scrolls sideways. Setting
// them one after the other leaves whichever went first paging over room the other bar
// has since taken, and the content under that bar out of reach.
static inline void ui2_win_set_scroll_both(void *hwnd_ptr, int content_width, int content_height,
		int position_x, int position_y) {
	HWND hwnd = (HWND)hwnd_ptr;
	RECT rect;
	// The window has no border, so its own rectangle is the client area together
	// with whichever bars are showing.
	GetWindowRect(hwnd, &rect);
	int page_width = 0;
	int page_height = 0;
	ui2_win_scroll_pages(rect.right - rect.left, rect.bottom - rect.top, content_width,
		content_height, GetSystemMetrics(SM_CXVSCROLL), GetSystemMetrics(SM_CYHSCROLL),
		&page_width, &page_height);
	ui2_win_set_scroll_page(hwnd, SB_VERT, content_height, page_height, position_y);
	ui2_win_set_scroll_page(hwnd, SB_HORZ, content_width, page_width, position_x);
	ui2_win_ensure_scroll_bar(hwnd, SB_VERT, content_height > page_height);
	ui2_win_ensure_scroll_bar(hwnd, SB_HORZ, content_width > page_width);
}

static inline int ui2_win_scroll_position(void *hwnd_ptr, int horizontal) {
	SCROLLINFO info;
	ZeroMemory(&info, sizeof(info));
	info.cbSize = sizeof(info);
	info.fMask = SIF_POS;
	GetScrollInfo((HWND)hwnd_ptr, ui2_win_scroll_bar(horizontal), &info);
	return info.nPos;
}

// The line, page and end codes of WM_HSCROLL share their values with WM_VSCROLL's.
static inline int ui2_win_scroll_message(void *hwnd_ptr, uintptr_t wparam, int horizontal) {
	HWND hwnd = (HWND)hwnd_ptr;
	int bar = ui2_win_scroll_bar(horizontal);
	SCROLLINFO info;
	ZeroMemory(&info, sizeof(info));
	info.cbSize = sizeof(info);
	info.fMask = SIF_ALL;
	GetScrollInfo(hwnd, bar, &info);
	int position = info.nPos;
	switch (LOWORD(wparam)) {
	case SB_TOP: position = info.nMin; break;
	case SB_BOTTOM: position = info.nMax; break;
	case SB_LINEUP: position -= 24; break;
	case SB_LINEDOWN: position += 24; break;
	case SB_PAGEUP: position -= (int)info.nPage; break;
	case SB_PAGEDOWN: position += (int)info.nPage; break;
	case SB_THUMBTRACK:
	case SB_THUMBPOSITION: position = info.nTrackPos; break;
	default: break;
	}
	info.fMask = SIF_POS;
	info.nPos = position;
	SetScrollInfo(hwnd, bar, &info, TRUE);
	GetScrollInfo(hwnd, bar, &info);
	return info.nPos;
}

// How far a wheel message asks to scroll, positive towards the end of the content. A
// wheel rolled away from the user is the positive one and scrolls back. A tilt wheel
// reports a push to the right as positive, which scrolls on.
//
// A precision wheel or a touchpad reports steps smaller than WHEEL_DELTA, many to a
// notch. The step is scaled before it is divided, and what the division leaves over
// is kept for the next message, so those steps add up to the same distance a whole
// notch covers instead of each rounding away to nothing. What is left over belongs to
// the axis being scrolled, not to the kind of message: a plain wheel scrolls
// sideways with Shift held, and must not finish there a step it began vertically.
static inline int ui2_win_wheel_distance(uintptr_t wparam, int tilt, int horizontal) {
	static int leftover[2];
	int *rest = &leftover[horizontal ? 1 : 0];
	int delta = GET_WHEEL_DELTA_WPARAM(wparam);
	int step = (tilt ? delta : -delta) * 48;
	// A wheel turned back the other way starts afresh rather than working off what
	// the last direction left.
	if ((*rest > 0 && step < 0) || (*rest < 0 && step > 0)) *rest = 0;
	int scaled = step + *rest;
	int distance = scaled / WHEEL_DELTA;
	*rest = scaled - distance * WHEEL_DELTA;
	return distance;
}

// Moves a scroll bar by a distance and reports where it settled, which is short of
// what was asked at either end of its range.
static inline int ui2_win_scroll_by(void *hwnd_ptr, int distance, int horizontal) {
	HWND hwnd = (HWND)hwnd_ptr;
	int bar = ui2_win_scroll_bar(horizontal);
	SCROLLINFO info;
	ZeroMemory(&info, sizeof(info));
	info.cbSize = sizeof(info);
	info.fMask = SIF_ALL;
	GetScrollInfo(hwnd, bar, &info);
	info.fMask = SIF_POS;
	info.nPos += distance;
	SetScrollInfo(hwnd, bar, &info, TRUE);
	GetScrollInfo(hwnd, bar, &info);
	return info.nPos;
}

static inline int ui2_win_wheel_is_shifted(uintptr_t wparam) {
	return (GET_KEYSTATE_WPARAM(wparam) & MK_SHIFT) != 0;
}

// Scrolls the least distance that brings the span from start to end into view.
static inline int ui2_win_scroll_to_rect(void *hwnd_ptr, int start, int end, int horizontal) {
	HWND hwnd = (HWND)hwnd_ptr;
	int bar = ui2_win_scroll_bar(horizontal);
	SCROLLINFO info;
	ZeroMemory(&info, sizeof(info));
	info.cbSize = sizeof(info);
	info.fMask = SIF_ALL;
	GetScrollInfo(hwnd, bar, &info);
	int position = info.nPos;
	if (start < position) position = start;
	if (end > position + (int)info.nPage) position = end - (int)info.nPage;
	info.fMask = SIF_POS;
	info.nPos = position;
	SetScrollInfo(hwnd, bar, &info, TRUE);
	GetScrollInfo(hwnd, bar, &info);
	return info.nPos;
}

// Put a scroll bar at a position rather than scrolling the least amount that brings
// a rect into view. SetScrollInfo clamps to the range the element currently has, and
// reading back reports where it settled.
static inline int ui2_win_set_scroll_position(void *hwnd_ptr, int position, int horizontal) {
	HWND hwnd = (HWND)hwnd_ptr;
	int bar = ui2_win_scroll_bar(horizontal);
	SCROLLINFO info;
	ZeroMemory(&info, sizeof(info));
	info.cbSize = sizeof(info);
	info.fMask = SIF_POS;
	info.nPos = position;
	SetScrollInfo(hwnd, bar, &info, TRUE);
	GetScrollInfo(hwnd, bar, &info);
	return info.nPos;
}

// The static control a label draws with: the child of the view holding it, or the
// control itself when the label is not held in one.
static inline void *ui2_win_label_text_hwnd(void *hwnd_ptr) {
	HWND hwnd = (HWND)hwnd_ptr;
	if (hwnd == NULL) return NULL;
	HWND child = GetWindow(hwnd, GW_CHILD);
	return child != NULL ? (void *)child : (void *)hwnd;
}

static inline void ui2_win_capture_mouse(void *hwnd) {
	if (hwnd != NULL) SetCapture((HWND)hwnd);
}

static inline void ui2_win_release_mouse(void) {
	ReleaseCapture();
}

static inline unsigned long long ui2_win_ticks(void) {
	return GetTickCount64();
}

static inline void ui2_win_point_to_root(void *hwnd_ptr, void *root_ptr, int *x, int *y) {
	POINT point;
	point.x = x == NULL ? 0 : *x;
	point.y = y == NULL ? 0 : *y;
	MapWindowPoints((HWND)hwnd_ptr, (HWND)root_ptr, &point, 1);
	if (x != NULL) *x = point.x;
	if (y != NULL) *y = point.y;
}

static inline int ui2_win_root_point_in_client(void *root_ptr, void *target_ptr, int x, int y) {
	if (root_ptr == NULL || target_ptr == NULL) return 0;
	POINT point = {x, y};
	RECT bounds;
	MapWindowPoints((HWND)root_ptr, (HWND)target_ptr, &point, 1);
	if (!GetClientRect((HWND)target_ptr, &bounds)) return 0;
	return PtInRect(&bounds, point) != 0;
}

static inline void *ui2_win_menu_create(void) {
	return CreatePopupMenu();
}

static inline void ui2_win_menu_add(void *menu, unsigned int command, const wchar_t *title,
		int enabled) {
	if (menu != NULL) AppendMenuW((HMENU)menu, MF_STRING | (enabled ? 0 : MF_GRAYED),
		command, title == NULL ? L"" : title);
}

static inline unsigned int ui2_win_menu_track(void *menu, void *hwnd, int x, int y) {
	if (menu == NULL || hwnd == NULL) return 0;
	if (x == -1 && y == -1) {
		RECT rect;
		GetWindowRect((HWND)hwnd, &rect);
		x = rect.left + (rect.right - rect.left) / 2;
		y = rect.top + (rect.bottom - rect.top) / 2;
	}
	return TrackPopupMenu((HMENU)menu, TPM_RETURNCMD | TPM_RIGHTBUTTON,
		x, y, 0, (HWND)hwnd, NULL);
}

static inline void ui2_win_menu_destroy(void *menu) {
	if (menu != NULL) DestroyMenu((HMENU)menu);
}

static inline void *ui2_win_menubar_create(void) {
	return CreateMenu();
}

static inline void ui2_win_menu_add_item(void *menu, unsigned int command,
		const wchar_t *title, int enabled, int checked) {
	if (menu == NULL) return;
	AppendMenuW((HMENU)menu, MF_STRING | (enabled ? MF_ENABLED : MF_GRAYED)
		| (checked ? MF_CHECKED : MF_UNCHECKED), command, title == NULL ? L"" : title);
}

static inline void ui2_win_menu_add_separator(void *menu) {
	if (menu != NULL) AppendMenuW((HMENU)menu, MF_SEPARATOR, 0, NULL);
}

// The parent menu takes ownership of the submenu, so only the outermost menu
// is ever destroyed by hand.
static inline void ui2_win_menu_add_submenu(void *menu, void *submenu,
		const wchar_t *title) {
	if (menu == NULL || submenu == NULL) return;
	AppendMenuW((HMENU)menu, MF_POPUP | MF_ENABLED, (UINT_PTR)(HMENU)submenu,
		title == NULL ? L"" : title);
}

static inline void ui2_win_set_menubar(void *hwnd, void *menu) {
	if (hwnd == NULL) return;
	HMENU previous = GetMenu((HWND)hwnd);
	SetMenu((HWND)hwnd, (HMENU)menu);
	if (previous != NULL) DestroyMenu(previous);
	DrawMenuBar((HWND)hwnd);
}

static inline void ui2_win_accel_reset(void) {
	ui2_win_accel_count = 0;
}

static inline void ui2_win_accel_add(int virtual_key, int control, int alt, int shift,
		unsigned int command) {
	if (virtual_key == 0 || ui2_win_accel_count >= UI2_WIN_MAX_ACCELERATORS) return;
	ACCEL *entry = &ui2_win_accel_entries[ui2_win_accel_count++];
	entry->fVirt = (BYTE)(FVIRTKEY | (control ? FCONTROL : 0) | (alt ? FALT : 0)
		| (shift ? FSHIFT : 0));
	entry->key = (WORD)virtual_key;
	entry->cmd = (WORD)command;
}

static inline void ui2_win_accel_install(void *hwnd) {
	if (ui2_win_accel_table != NULL) {
		DestroyAcceleratorTable(ui2_win_accel_table);
		ui2_win_accel_table = NULL;
	}
	ui2_win_accel_window = (HWND)hwnd;
	if (ui2_win_accel_count > 0) {
		ui2_win_accel_table = CreateAcceleratorTableW(ui2_win_accel_entries,
			ui2_win_accel_count);
	}
}

static NOTIFYICONDATAW ui2_win_tray_data;
static int ui2_win_tray_added = 0;
// Only an icon this layer loaded from a file is its to destroy; the stock
// application icon is shared.
static HICON ui2_win_tray_loaded_icon = NULL;

static inline unsigned int ui2_win_tray_message(void) {
	return UI2_WM_TRAY;
}

static inline void ui2_win_tray_set(void *hwnd, const wchar_t *tooltip,
		const wchar_t *icon_path) {
	if (hwnd == NULL) return;
	HICON icon = NULL;
	if (icon_path != NULL && icon_path[0] != L'\0') {
		icon = (HICON)LoadImageW(NULL, icon_path, IMAGE_ICON,
			GetSystemMetrics(SM_CXSMICON), GetSystemMetrics(SM_CYSMICON), LR_LOADFROMFILE);
	}
	HICON previous = ui2_win_tray_loaded_icon;
	ui2_win_tray_loaded_icon = icon;
	if (icon == NULL) icon = LoadIconW(NULL, IDI_APPLICATION);

	ZeroMemory(&ui2_win_tray_data, sizeof(ui2_win_tray_data));
	ui2_win_tray_data.cbSize = sizeof(ui2_win_tray_data);
	ui2_win_tray_data.hWnd = (HWND)hwnd;
	ui2_win_tray_data.uID = 1;
	ui2_win_tray_data.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
	ui2_win_tray_data.uCallbackMessage = UI2_WM_TRAY;
	ui2_win_tray_data.hIcon = icon;
	if (tooltip != NULL) {
		size_t capacity = sizeof(ui2_win_tray_data.szTip) / sizeof(wchar_t);
		wcsncpy(ui2_win_tray_data.szTip, tooltip, capacity - 1);
		ui2_win_tray_data.szTip[capacity - 1] = L'\0';
	}
	Shell_NotifyIconW(ui2_win_tray_added ? NIM_MODIFY : NIM_ADD, &ui2_win_tray_data);
	ui2_win_tray_added = 1;
	if (previous != NULL) DestroyIcon(previous);
}

static inline void ui2_win_tray_remove(void) {
	if (!ui2_win_tray_added) return;
	Shell_NotifyIconW(NIM_DELETE, &ui2_win_tray_data);
	ui2_win_tray_added = 0;
	if (ui2_win_tray_loaded_icon != NULL) {
		DestroyIcon(ui2_win_tray_loaded_icon);
		ui2_win_tray_loaded_icon = NULL;
	}
}

// A notification area menu only dismisses when its owner is foreground, and
// the trailing WM_NULL is the documented workaround for the first click after
// it closes being swallowed.
static inline unsigned int ui2_win_tray_popup(void *hwnd, void *menu) {
	if (hwnd == NULL || menu == NULL) return 0;
	POINT point;
	GetCursorPos(&point);
	SetForegroundWindow((HWND)hwnd);
	unsigned int command = (unsigned int)TrackPopupMenu((HMENU)menu,
		TPM_RETURNCMD | TPM_RIGHTBUTTON | TPM_NONOTIFY, point.x, point.y, 0, (HWND)hwnd,
		NULL);
	PostMessageW((HWND)hwnd, WM_NULL, 0, 0);
	return command;
}

static inline unsigned int ui2_win_drop_count(void *drop) {
	return DragQueryFileW((HDROP)drop, 0xffffffff, NULL, 0);
}

static inline unsigned int ui2_win_drop_path_length(void *drop, unsigned int index) {
	return DragQueryFileW((HDROP)drop, index, NULL, 0);
}

static inline void ui2_win_drop_path(void *drop, unsigned int index, wchar_t *buffer,
		unsigned int capacity) {
	DragQueryFileW((HDROP)drop, index, buffer, capacity);
}

static inline void ui2_win_drop_point(void *drop, int *x, int *y) {
	POINT point;
	point.x = 0;
	point.y = 0;
	DragQueryPoint((HDROP)drop, &point);
	if (x != NULL) *x = point.x;
	if (y != NULL) *y = point.y;
}

static inline void ui2_win_drop_finish(void *drop) {
	DragFinish((HDROP)drop);
}

static inline int ui2_win_key_down(int virtual_key) {
	return (GetKeyState(virtual_key) & 0x8000) != 0;
}

#endif
