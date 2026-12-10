module ui2

$if !ui2_headless ? {
	#flag linux -D_GNU_SOURCE
	$if sokol_wayland ? {
		#flag linux -DUI2_EGL_WAYLAND
	}
	#include "@DIR/gl_load_linux.h"

	fn C.ui2_probe_egl_vendor(manifest &char, samples int, llvm_free bool) bool

	fn probe_egl_vendor(manifest string, samples int, llvm_free bool) bool {
		return C.ui2_probe_egl_vendor(&char(manifest.str), samples, llvm_free)
	}
}
