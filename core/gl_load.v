module ui2

import os

// GlLoad selects which EGL vendor libraries glvnd may load when the window's
// GL context initializes. prefer_llvm_free pins a working vendor that can
// create the window's OpenGL context without libLLVM, when available.
// auto leaves vendor selection to glvnd. mesa_only and gpu_only try to pin
// Mesa and a non-Mesa vendor, respectively. If no candidate passes the probe,
// glvnd selects the driver as usual.
pub enum GlLoad {
	auto
	mesa_only
	gpu_only
	prefer_llvm_free
}

// ui2_gl_vendor_env_var names the environment variable that overrides the
// GlLoad an application compiled in. It lets the measurement harness, CI and
// packagers pick a GL stack without recompiling.
const ui2_gl_vendor_env_var = 'UI2_GL_VENDOR'

// egl_vendor_dirs lists the directories glvnd reads vendor ICD manifests
// from, in glvnd's own search order.
const egl_vendor_dirs = ['/etc/glvnd/egl_vendor.d', '/usr/share/glvnd/egl_vendor.d']

// gl_load_from_env parses ui2_gl_vendor_env_var. It accepts the enum names
// plus the shorter aliases software, mesa, gpu, nvidia and hardware. An unset
// or unrecognized value reports none, so the option's value stays in charge.
pub fn gl_load_from_env() ?GlLoad {
	value := os.getenv(ui2_gl_vendor_env_var).to_lower().trim_space()
	if value.len == 0 {
		return none
	}
	return match value {
		'auto' { GlLoad.auto }
		'mesa_only', 'mesa', 'software' { GlLoad.mesa_only }
		'gpu_only', 'gpu', 'nvidia', 'hardware' { GlLoad.gpu_only }
		'prefer_llvm_free' { GlLoad.prefer_llvm_free }
		else { none }
	}
}

// egl_vendor_jsons collects the ICD manifest files from dirs, sorted so the
// pick is stable whatever order the directory scans in.
fn egl_vendor_jsons(dirs []string) []string {
	mut files := []string{}
	for dir in dirs {
		if !os.is_dir(dir) {
			continue
		}
		entries := os.ls(dir) or { continue }
		mut manifests := []string{}
		for name in entries {
			if name.ends_with('.json') {
				manifests << os.join_path(dir, name)
			}
		}
		manifests.sort()
		files << manifests
	}
	return files
}

// egl_vendor_is_mesa reports whether a manifest loads the Mesa vendor. The
// name usually settles it; the contents decide when a packager renamed the
// file.
fn egl_vendor_is_mesa(path string) bool {
	name := path.all_after_last('/').to_lower()
	if name.contains('mesa') || name.contains('swrast') || name.contains('llvmpipe') {
		return true
	}
	data := os.read_file(path) or { return false }
	lower := data.to_lower()
	return lower.contains('mesa') || lower.contains('swrast') || lower.contains('llvmpipe')
}

// pick_egl_vendor_json returns the first manifest in dirs whose vendor
// matches want_mesa, or none when no installed manifest matches. Callers
// treat none as "no restriction": a wrong flag must never break rendering.
pub fn pick_egl_vendor_json(dirs []string, want_mesa bool) ?string {
	for path in egl_vendor_jsons(dirs) {
		if egl_vendor_is_mesa(path) == want_mesa {
			return path
		}
	}
	return none
}

// configure_gl_libraries applies load before the first EGL call. UI2_GL_VENDOR
// overrides load, and explicit glvnd vendor lists or directories take precedence.
pub fn configure_gl_libraries(load GlLoad) {
	configure_window_gl_libraries(load, 1)
}

fn select_egl_vendor(dirs []string, mode GlLoad, probe fn (string) bool) ?string {
	if mode == .auto {
		return none
	}
	manifests := egl_vendor_jsons(dirs)
	// A single installed vendor needs no pin. glvnd will only load that vendor.
	if mode == .prefer_llvm_free && manifests.len < 2 {
		return none
	}
	for path in manifests {
		if mode != .prefer_llvm_free && egl_vendor_is_mesa(path) != (mode == .mesa_only) {
			continue
		}
		if probe(path) {
			return path
		}
	}
	return none
}

fn configure_window_gl_libraries(load GlLoad, samples int) {
	$if linux && !ui2_headless ? {
		// An empty list is meaningful to glvnd, too.
		if os.getenv_opt('__EGL_VENDOR_LIBRARY_FILENAMES') != none
			|| os.getenv_opt('__EGL_VENDOR_LIBRARY_DIRS') != none {
			return
		}
		mode := gl_load_from_env() or { load }
		llvm_free := mode == .prefer_llvm_free
		manifest := select_egl_vendor(egl_vendor_dirs, mode, fn [samples, llvm_free] (path string) bool {
			return probe_egl_vendor(path, samples, llvm_free)
		}) or { return }
		os.setenv('__EGL_VENDOR_LIBRARY_FILENAMES', manifest, true)
	}
}
