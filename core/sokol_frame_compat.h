#ifndef UI2_SOKOL_FRAME_COMPAT_H
#define UI2_SOKOL_FRAME_COMPAT_H
#include <stdbool.h>

/* Older Sokol releases have no on-demand hooks. Weak imports let Unix/macOS
   builds retain continuous presentation while newer builds sleep and wake. On
   Win32, newer Sokol defines SAPP_WIN32_PRESENT_ON_DEMAND so the hooks are
   called directly (COFF/PE has no weak symbols); older Sokol and unsupported
   backends keep the no-op fallback. */
#if defined(_WIN32) && defined(SAPP_WIN32_PRESENT_ON_DEMAND)
#define UI2_SAPP_OPTIONAL
#define UI2_HAS_SAPP_OPTIONAL 0
#define UI2_HAS_SAPP_DIRECT 1
#elif defined(__APPLE__) && (defined(__GNUC__) || defined(__clang__))
#define UI2_SAPP_OPTIONAL __attribute__((weak_import))
#define UI2_HAS_SAPP_OPTIONAL 1
#define UI2_HAS_SAPP_DIRECT 0
#elif defined(__unix__) && (defined(__GNUC__) || defined(__clang__) || defined(__TINYC__))
#define UI2_SAPP_OPTIONAL __attribute__((weak))
#define UI2_HAS_SAPP_OPTIONAL 1
#define UI2_HAS_SAPP_DIRECT 0
#else
#define UI2_SAPP_OPTIONAL
#define UI2_HAS_SAPP_OPTIONAL 0
#define UI2_HAS_SAPP_DIRECT 0
#endif

#if UI2_HAS_SAPP_OPTIONAL
extern bool sapp_set_present_on_demand(bool) UI2_SAPP_OPTIONAL;
extern void sapp_request_present(void) UI2_SAPP_OPTIONAL;
extern void sapp_set_frame_deadline_cb(double (*)(void)) UI2_SAPP_OPTIONAL;
extern void sapp_wake(void) UI2_SAPP_OPTIONAL;
#endif

#if defined(__linux__) && UI2_HAS_SAPP_OPTIONAL
extern bool sapp_isvalid(void) UI2_SAPP_OPTIONAL;
extern bool sapp_is_wayland_active(void) UI2_SAPP_OPTIONAL;
extern const void *sapp_wl_get_display(void) UI2_SAPP_OPTIONAL;
extern const void *sapp_wl_get_surface(void) UI2_SAPP_OPTIONAL;
extern const void *sapp_egl_get_display(void) UI2_SAPP_OPTIONAL;
extern const void *sapp_x11_get_display(void) UI2_SAPP_OPTIONAL;
extern void sapp_set_ime_cursor_rect(float x, float y, float w, float h) UI2_SAPP_OPTIONAL;
#endif

static inline bool ui2_sapp_set_present_on_demand(bool enabled) {
#if UI2_HAS_SAPP_DIRECT
    return sapp_set_present_on_demand(enabled);
#elif UI2_HAS_SAPP_OPTIONAL
    if (sapp_set_present_on_demand && sapp_request_present &&
        sapp_set_frame_deadline_cb && sapp_wake) {
        return sapp_set_present_on_demand(enabled);
    }
    return false;
#else
    (void)enabled;
    return false;
#endif
}

static inline void ui2_sapp_request_present(void) {
#if UI2_HAS_SAPP_DIRECT
    sapp_request_present();
#elif UI2_HAS_SAPP_OPTIONAL
    if (sapp_request_present) sapp_request_present();
#endif
}

static inline void ui2_sapp_set_frame_deadline_cb(double (*cb)(void)) {
#if UI2_HAS_SAPP_DIRECT
    sapp_set_frame_deadline_cb(cb);
#elif UI2_HAS_SAPP_OPTIONAL
    /* Install a sleeping loop only when it can also be woken by workers. */
    if (sapp_set_frame_deadline_cb && sapp_wake &&
        sapp_set_present_on_demand && sapp_request_present) {
        sapp_set_frame_deadline_cb(cb);
    }
#else
    (void)cb;
#endif
}

static inline void ui2_sapp_wake(void) {
#if UI2_HAS_SAPP_DIRECT
    sapp_wake();
#elif UI2_HAS_SAPP_OPTIONAL
    if (sapp_wake) sapp_wake();
#endif
}

static inline bool ui2_sapp_is_wayland_active(void) {
#if defined(__linux__) && UI2_HAS_SAPP_OPTIONAL
    if (sapp_isvalid && !sapp_isvalid()) {
        return false;
    }
    if (sapp_is_wayland_active) {
        return sapp_is_wayland_active();
    }
#if defined(SOKOL_WAYLAND) && !defined(SOKOL_X11)
    return sapp_egl_get_display && sapp_egl_get_display() != (void *)0 &&
           (!sapp_x11_get_display || sapp_x11_get_display() == (void *)0);
#endif
#endif
    return false;
}

static inline void *ui2_sapp_wl_get_display(void) {
#if defined(__linux__) && UI2_HAS_SAPP_OPTIONAL
    if (sapp_isvalid && !sapp_isvalid()) {
        return (void *)0;
    }
    if (sapp_wl_get_display) {
        return (void *)sapp_wl_get_display();
    }
#endif
    return (void *)0;
}

static inline void *ui2_sapp_wl_get_surface(void) {
#if defined(__linux__) && UI2_HAS_SAPP_OPTIONAL
    if (sapp_isvalid && !sapp_isvalid()) {
        return (void *)0;
    }
    if (sapp_wl_get_surface) {
        return (void *)sapp_wl_get_surface();
    }
#endif
    return (void *)0;
}

static inline void ui2_sapp_set_ime_cursor_rect(double x, double y, double w, double h) {
#if defined(__linux__) && UI2_HAS_SAPP_OPTIONAL
    if (sapp_isvalid && !sapp_isvalid()) {
        return;
    }
    if (sapp_set_ime_cursor_rect) {
        sapp_set_ime_cursor_rect((float)x, (float)y, (float)w, (float)h);
    }
#else
    (void)x;
    (void)y;
    (void)w;
    (void)h;
#endif
}
#endif
