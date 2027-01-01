// vfmt off
@[has_globals]
module ui

// Real-tool tests for the nix clipboard shims, opt-in because a copy reaches
// the user's actual system clipboard: run with ui2_clipboard_real_test=1.
// The interesting assertion after the daemonized-owner fix is TIME: each
// write answers from the first child only, so a copy answers in a moment
// even though the selection server lives on until another claimant arrives.

import os
import time

fn test_native_clipboard_write_answers_with_a_daemon_alive() ! {
	if os.getenv('ui2_clipboard_real_test').len == 0 {
		eprintln('skipped: set ui2_clipboard_real_test=1 to exercise the real tools')
		return
	}
	probe := 'ui native clipboard ${time.sys_mono_now()}'
	mut t0 := time.sys_mono_now()
	assert native_set_primary_text(probe), 'first primary write failed'
	eprintln('first primary: ${f64(time.sys_mono_now() - t0) / 1_000_000.0:.1f}ms')
	t0 = time.sys_mono_now()
	assert native_set_clipboard_text(probe), 'first clipboard write failed'
	eprintln('clipboard write: ${f64(time.sys_mono_now() - t0) / 1_000_000.0:.1f}ms')
	t0 = time.sys_mono_now()
	assert native_set_primary_text(probe), 'second primary write failed'
	eprintln('second primary: ${f64(time.sys_mono_now() - t0) / 1_000_000.0:.1f}ms')
}

fn test_native_clipboard_write_quotes_paths_and_reports_copy_failure() ! {
	$if linux || freebsd || openbsd || netbsd || dragonfly || solaris {
		dir := os.join_path(os.temp_dir(), 'ui-copy-test-${os.getpid()}-${time.sys_mono_now()}')
		os.mkdir_all(dir)!
		defer { os.rmdir_all(dir) or {} }
		script := os.join_path(dir, "wl-copy 'fixture.sh")
		output := os.join_path(dir, "copy 'result.txt")
		os.write_file(script, 'cat > "$1"')!
		assert native_clipboard_write(['/bin/sh', script, output], 'quoted clipboard contents')
		assert os.read_file(output)! == 'quoted clipboard contents'
		os.write_file(script, 'exit 7')!
		assert !native_clipboard_write(['/bin/sh', script], 'must fail')
	}
}

fn test_native_clipboard_write_reports_wayland_launcher_failure() ! {
	$if linux || freebsd || openbsd || netbsd || dragonfly || solaris {
		dir := os.join_path(os.temp_dir(), 'ui-copy-failure-${os.getpid()}-${time.sys_mono_now()}')
		os.mkdir_all(dir)!
		defer { os.rmdir_all(dir) or {} }
		script := os.join_path(dir, 'wl-copy')
		os.write_file(script, '#!/bin/sh\nexit 7\n')!
		os.chmod(script, 0o755)!
		assert !native_clipboard_write([script], 'must fail')
		assert !native_clipboard_write([]string{}, 'no tool')
	}
}

fn test_native_clipboard_write_does_not_wait_for_owner_output_pipes() ! {
	$if linux || freebsd || openbsd || netbsd || dragonfly || solaris {
		dir := os.join_path(os.temp_dir(), 'ui-copy-owner-${os.getpid()}-${time.sys_mono_now()}')
		os.mkdir_all(dir)!
		defer { os.rmdir_all(dir) or {} }
		script := os.join_path(dir, 'wl-copy')
		output := os.join_path(dir, 'contents.txt')
		// The descendant keeps both output descriptors open, just as a
		// selection owner can do. It exits on its own even if the test fails.
		os.write_file(script, '#!/bin/sh\ncat > "$1"\nsleep 3 &\n')!
		os.chmod(script, 0o755)!
		start := time.sys_mono_now()
		assert native_clipboard_write([script, output], 'owned clipboard contents')
		assert time.sys_mono_now() - start < 2 * time.second
		// Success must also mean the launcher has already consumed stdin.
		assert os.read_file(output)! == 'owned clipboard contents'
	}
}

fn test_linux_clipboard_falls_back_from_wayland_to_xclip_and_xsel() ! {
	$if linux || freebsd || openbsd || netbsd || dragonfly || solaris {
		dir := os.join_path(os.temp_dir(), 'ui-clip-fallback-${os.getpid()}-${time.sys_mono_now()}')
		bin_dir := os.join_path(dir, 'bin')
		clip_out := os.join_path(dir, 'clip.txt')
		prim_out := os.join_path(dir, 'prim.txt')
		xsel_out := os.join_path(dir, 'xsel.txt')
		os.mkdir_all(bin_dir)!
		defer { os.rmdir_all(dir) or {} }

		// Fake Wayland tools fail (e.g. compositor without wlr-data-control),
		// while xclip handles clipboard and primary and xsel handles fallback.
		wl_copy := os.join_path(bin_dir, 'wl-copy')
		wl_paste := os.join_path(bin_dir, 'wl-paste')
		xclip := os.join_path(bin_dir, 'xclip')
		xsel := os.join_path(bin_dir, 'xsel')

		os.write_file(wl_copy, '#!/bin/sh\nexit 1\n')!
		os.write_file(wl_paste, '#!/bin/sh\nexit 1\n')!
		os.write_file(xclip, '#!/bin/sh\nsel=""\nmode=""\nwhile [ $# -gt 0 ]; do\n  case "$1" in\n    -selection) sel="$2"; shift 2 ;;\n    -in) mode="in"; shift ;;\n    -out) mode="out"; shift ;;\n    *) shift ;;\n  esac\ndone\nif [ "$mode" = "in" ]; then\n  if [ "$sel" = "primary" ]; then\n    cat > "${prim_out}"\n  else\n    cat > "${clip_out}"\n  fi\nelse\n  if [ "$sel" = "primary" ]; then\n    cat "${prim_out}"\n  else\n    cat "${clip_out}"\n  fi\nfi\n')!
		os.write_file(xsel, '#!/bin/sh\ncat > "${xsel_out}"\n')!
		os.chmod(wl_copy, 0o755)!
		os.chmod(wl_paste, 0o755)!
		os.chmod(xclip, 0o755)!
		os.chmod(xsel, 0o755)!

		old_path := os.getenv_opt('PATH')
		old_wl := os.getenv_opt('WAYLAND_DISPLAY')
		old_disp := os.getenv_opt('DISPLAY')
		os.setenv('PATH', '${bin_dir}:${old_path or { "/usr/bin:/bin" }}', true)
		os.setenv('WAYLAND_DISPLAY', 'wayland-0', true)
		os.setenv('DISPLAY', ':0', true)
		defer {
			if v := old_path { os.setenv('PATH', v, true) } else { os.unsetenv('PATH') }
			if v := old_wl { os.setenv('WAYLAND_DISPLAY', v, true) } else { os.unsetenv('WAYLAND_DISPLAY') }
			if v := old_disp { os.setenv('DISPLAY', v, true) } else { os.unsetenv('DISPLAY') }
		}

		assert native_clipboard_supported()
		assert native_set_clipboard_text('x11 fallback clipboard')
		assert (native_clipboard_text() or { '' }) == 'x11 fallback clipboard'
		assert native_set_primary_text('x11 fallback primary')
		assert (native_primary_text() or { '' }) == 'x11 fallback primary'

		// Now simulate xclip failing too; write should fall back to xsel.
		os.write_file(xclip, '#!/bin/sh\nexit 1\n')!
		assert native_set_clipboard_text('xsel fallback clipboard')
		assert os.read_file(xsel_out)! == 'xsel fallback clipboard'
	}
}
