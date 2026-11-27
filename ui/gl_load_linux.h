#pragma once

#include <EGL/egl.h>
#include <X11/Xlib.h>
#ifdef UI2_EGL_WAYLAND
#include <wayland-client.h>
#endif
#include <errno.h>
#include <link.h>
#include <signal.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

static int ui2_is_llvm_library(struct dl_phdr_info *info, size_t size, void *data) {
    (void)size;
    (void)data;
    const char *basename = strrchr(info->dlpi_name, '/');
    basename = basename ? basename + 1 : info->dlpi_name;
    return strncmp(basename, "libLLVM", sizeof("libLLVM") - 1) == 0;
}

static EGLDisplay ui2_egl_display(void) {
#ifdef UI2_EGL_WAYLAND
    // WAYLAND_SOCKET is a connection owned by the parent. Leave vendor
    // selection to EGL in that case so the probe cannot consume its traffic.
    if (getenv("WAYLAND_SOCKET")) {
        return EGL_NO_DISPLAY;
    }
    struct wl_display *wayland = wl_display_connect(NULL);
    if (wayland) {
        return eglGetDisplay((EGLNativeDisplayType)wayland);
    }
#endif
    Display *x11 = XOpenDisplay(NULL);
    return x11 ? eglGetDisplay((EGLNativeDisplayType)x11) : EGL_NO_DISPLAY;
}

static bool ui2_egl_context_available(int samples) {
    if (!eglBindAPI(EGL_OPENGL_API)) {
        return false;
    }
    EGLDisplay display = ui2_egl_display();
    if (display == EGL_NO_DISPLAY || !eglInitialize(display, NULL, NULL)) {
        return false;
    }
    // Match the window-capable framebuffer and core profile requested by Sokol.
    const EGLint config_attrs[] = {
        EGL_SURFACE_TYPE, EGL_WINDOW_BIT,
        EGL_RENDERABLE_TYPE, EGL_OPENGL_BIT,
        EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8,
        EGL_DEPTH_SIZE, 24, EGL_STENCIL_SIZE, 8,
        EGL_SAMPLE_BUFFERS, samples > 1 ? 1 : 0,
        EGL_SAMPLES, samples > 1 ? samples : 0,
        EGL_NONE,
    };
    const EGLint context_attrs[] = {
        EGL_CONTEXT_MAJOR_VERSION, 4,
        EGL_CONTEXT_MINOR_VERSION, 1,
        EGL_CONTEXT_OPENGL_PROFILE_MASK, EGL_CONTEXT_OPENGL_CORE_PROFILE_BIT,
        EGL_NONE,
    };
    EGLConfig config;
    EGLint count;
    return eglChooseConfig(display, config_attrs, &config, 1, &count) && count > 0 &&
           eglCreateContext(display, config, EGL_NO_CONTEXT, context_attrs) != EGL_NO_CONTEXT;
}

static bool ui2_probe_egl_vendor(const char *manifest, int samples, bool llvm_free) {
    // EGL caches the vendor list and can load drivers while probing. Keep all
    // of that in the child, including crashes and stalled driver initialization.
    pid_t pid = fork();
    if (pid < 0) {
        return false;
    }
    if (pid == 0) {
        sigset_t timeout_signal;
        sigemptyset(&timeout_signal);
        sigaddset(&timeout_signal, SIGALRM);
        signal(SIGALRM, SIG_DFL);
        sigprocmask(SIG_UNBLOCK, &timeout_signal, NULL);
        alarm(3);
        if (setenv("__EGL_VENDOR_LIBRARY_FILENAMES", manifest, 1) != 0 ||
            !ui2_egl_context_available(samples) ||
            (llvm_free && dl_iterate_phdr(ui2_is_llvm_library, NULL) != 0)) {
            _exit(1);
        }
        _exit(0);
    }
    int status;
    pid_t result;
    do {
        result = waitpid(pid, &status, 0);
    } while (result < 0 && errno == EINTR);
    return result == pid && WIFEXITED(status) && WEXITSTATUS(status) == 0;
}
