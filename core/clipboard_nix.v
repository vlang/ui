// An X11 or Wayland clipboard belongs to a client that has to stay around to
// hand its contents over. The standard command-line clients — wl-copy, xclip and
// xsel — do exactly that from the background, so driving them gives custom-
// rendered windows on Linux and the BSDs a real system clipboard without
// taking over the event loop sokol owns. The _nix file suffix keeps the file
// out of Windows builds only, so the desktop scope is spelled out: macOS and
// iOS have their own bridge files, and Android the default fallback.
module ui

import time

$if linux || freebsd || openbsd || netbsd || dragonfly || solaris {
	import os

	struct LinuxClipboardTool {
		copy  []string // arguments of the tool reading the text from its stdin
		paste []string
	}

	fn linux_has_executable(name string) bool {
		return (os.find_abs_path_of_executable(name) or { '' }).len > 0
	}

	fn linux_clipboard_tools() []LinuxClipboardTool {
		mut tools := []LinuxClipboardTool{cap: 3}
		if os.getenv('WAYLAND_DISPLAY').len > 0 && linux_has_executable('wl-copy')
			&& linux_has_executable('wl-paste') {
			tools << LinuxClipboardTool{
				copy:  ['wl-copy']
				paste: ['wl-paste', '--no-newline', '--type', 'text']
			}
		}
		if os.getenv('DISPLAY').len > 0 {
			if linux_has_executable('xclip') {
				tools << LinuxClipboardTool{
					copy:  ['xclip', '-selection', 'clipboard', '-in']
					paste: ['xclip', '-selection', 'clipboard', '-out']
				}
			}
			if linux_has_executable('xsel') {
				tools << LinuxClipboardTool{
					copy:  ['xsel', '--clipboard', '--input']
					paste: ['xsel', '--clipboard', '--output']
				}
			}
		}
		return tools
	}

	fn linux_clipboard_tool() ?LinuxClipboardTool {
		tools := linux_clipboard_tools()
		if tools.len > 0 {
			return tools[0]
		}
		return none
	}

	fn linux_clipboard_copy_candidates() [][]string {
		mut candidates := [][]string{cap: 3}
		if os.getenv('WAYLAND_DISPLAY').len > 0 && linux_has_executable('wl-copy') {
			candidates << ['wl-copy']
		}
		if os.getenv('DISPLAY').len > 0 {
			if linux_has_executable('xclip') {
				candidates << ['xclip', '-selection', 'clipboard', '-in']
			}
			if linux_has_executable('xsel') {
				candidates << ['xsel', '--clipboard', '--input']
			}
		}
		return candidates
	}

	fn linux_clipboard_paste_candidates() [][]string {
		mut candidates := [][]string{cap: 3}
		if os.getenv('WAYLAND_DISPLAY').len > 0 && linux_has_executable('wl-paste') {
			candidates << ['wl-paste', '--no-newline', '--type', 'text']
		}
		if os.getenv('DISPLAY').len > 0 {
			if linux_has_executable('xclip') {
				candidates << ['xclip', '-selection', 'clipboard', '-out']
			}
			if linux_has_executable('xsel') {
				candidates << ['xsel', '--clipboard', '--output']
			}
		}
		return candidates
	}

	fn linux_primary_copy_candidates() [][]string {
		mut candidates := [][]string{cap: 3}
		if os.getenv('WAYLAND_DISPLAY').len > 0 && linux_has_executable('wl-copy') {
			candidates << ['wl-copy', '--primary']
		}
		if os.getenv('DISPLAY').len > 0 {
			if linux_has_executable('xclip') {
				candidates << ['xclip', '-selection', 'primary', '-in']
			}
			if linux_has_executable('xsel') {
				candidates << ['xsel', '--primary', '--input']
			}
		}
		return candidates
	}

	fn linux_primary_paste_candidates() [][]string {
		mut candidates := [][]string{cap: 3}
		if os.getenv('WAYLAND_DISPLAY').len > 0 && linux_has_executable('wl-paste') {
			candidates << ['wl-paste', '--no-newline', '--primary', '--type', 'text']
		}
		if os.getenv('DISPLAY').len > 0 {
			if linux_has_executable('xclip') {
				candidates << ['xclip', '-selection', 'primary', '-out']
			}
			if linux_has_executable('xsel') {
				candidates << ['xsel', '--primary', '--output']
			}
		}
		return candidates
	}

	fn native_clipboard_supported() bool {
		linux_clipboard_tool() or { return false }
		return true
	}

	// The tools fork a selection owner after acquiring the clipboard. Wait for
	// the initial process so failures reach the caller, and redirect both output
	// streams so the owner cannot keep a captured pipe open. File-backed stdin
	// stays available until the initial process has consumed it and exited.
	fn native_clipboard_write(copy_args []string, text string) bool {
		if copy_args.len == 0 {
			return false
		}
		path := os.join_path(os.temp_dir(), 'ui-clipboard-${os.getpid()}-${time.sys_mono_now()}.txt')
		os.write_file(path, text) or { return false }
		defer {
			os.rm(path) or {}
		}
		$if clipboard_stage_probe ? {
			eprintln('KW stage: file ${time.sys_mono_now()}')
		}
		// Pass paths and tool arguments as positional parameters. The shell
		// supplies redirection only; it must not interpret any of their contents.
		mut args := ['/bin/sh', '-c', 'input=$1; shift; exec "$@" < "$input" > /dev/null 2>&1',
			'ui-clipboard', path]
		args << copy_args
		result := os.exec(args)
		$if clipboard_stage_probe ? {
			eprintln('KW stage: post-wait ${time.sys_mono_now()}')
		}
		return result.exit_code == 0
	}

	fn native_clipboard_write_candidates(candidates [][]string, text string) bool {
		for args in candidates {
			if native_clipboard_write(args, text) {
				return true
			}
		}
		return false
	}

	fn native_clipboard_read_candidates(candidates [][]string) ?string {
		for args in candidates {
			if args.len == 0 {
				continue
			}
			result := os.exec(args)
			if result.exit_code == 0 {
				return result.output
			}
		}
		return none
	}

	fn native_set_clipboard_text(text string) bool {
		return native_clipboard_write_candidates(linux_clipboard_copy_candidates(), text)
	}

	fn native_set_clipboard_image(_ string) bool {
		return false
	}

	fn native_clipboard_text() ?string {
		return native_clipboard_read_candidates(linux_clipboard_paste_candidates())
	}

	// native_set_primary_text publishes X11-style primary selection text (the
	// one the middle button pastes): select with the mouse, paste with the
	// middle button. The same background tools drive it through their
	// primary-service arguments, falling back to X11 tools when Wayland fails.
	fn native_set_primary_text(text string) bool {
		return native_clipboard_write_candidates(linux_primary_copy_candidates(), text)
	}

	fn native_primary_text() ?string {
		return native_clipboard_read_candidates(linux_primary_paste_candidates())
	}
}
