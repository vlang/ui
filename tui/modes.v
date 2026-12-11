module tui

// Mode is one terminal mode an interactive TUI loop changes. Teardown undoes
// active modes newest first so terminal state does not leak back to the shell.
pub enum Mode {
	raw           // termios without echo or line editing
	paste         // bracketed paste, DEC private mode 2004
	alt_screen    // alternate screen buffer, DEC private mode 1049
	cursor_hidden // frame with no caret hides the cursor, mode 25
	cursor_shape  // caret in an input field uses a steady bar, DECSCUSR 6
	sync          // synchronized frame output, DEC private mode 2026
	kitty_keys    // Kitty keyboard protocol disambiguate flag, pushed
	autowrap_off  // frame rows drawn with autowrap off, DECAWM 7
	rewrap_off    // mintty: prevent frame row reflow, mode 7723
}

// mode_on returns the escape sequence that enables m, or '' for raw mode
// (configured through termios) and per-frame modes recorded with note().
pub fn mode_on(m Mode) string {
	return match m {
		.paste { '\x1b[?2004h' }
		.alt_screen { '\x1b[?1049h' }
		.kitty_keys { '\x1b[>1u' }
		.raw, .cursor_hidden, .cursor_shape, .sync, .autowrap_off, .rewrap_off { '' }
	}
}

// mode_off returns the escape sequence that restores m, or '' for raw mode
// (restored through termios).
pub fn mode_off(m Mode) string {
	return match m {
		.raw { '' }
		.paste { '\x1b[?2004l' }
		.alt_screen { '\x1b[?1049l' }
		.cursor_hidden { '\x1b[?25h' }
		.cursor_shape { '\x1b[0 q' }
		.sync { '\x1b[?2026l' }
		.autowrap_off { '\x1b[?7h' }
		.rewrap_off { '\x1b[?7723h' }
		.kitty_keys { '\x1b[<u' }
	}
}

// TermOps supplies the low-level terminal hooks ModeLedger drives. Callers
// running teardown from signal handlers must provide async-signal-safe hooks.
pub struct TermOps {
pub:
	set_raw     fn () bool       = unsafe { nil }
	unset_raw   fn () bool       = unsafe { nil }
	write       fn (string) bool = unsafe { nil }
	reapply_raw fn () bool       = unsafe { nil }
}

const unpark_seq = []string{len: 64, init: if index == 0 { '' } else { '\x1b[${index}B\r' }}

// ModeLedger tracks entered terminal modes in a fixed-size array so ledger
// bookkeeping and caret unparking allocate nothing during teardown.
pub struct ModeLedger {
pub mut:
	parked int
mut:
	entered   [12]Mode
	active    [12]bool
	on_alt    [12]bool
	count     int
	suspended bool
	in_alt    bool
}

// len reports how many mode entries are currently recorded in the ledger.
pub fn (l &ModeLedger) len() int {
	return l.count
}

// has reports whether m is currently recorded in the ledger.
pub fn (l &ModeLedger) has(m Mode) bool {
	for i in 0 .. l.count {
		if l.entered[i] == m {
			return true
		}
	}
	return false
}

// enter enables m through ops and records it on success. It returns false
// without touching the terminal when suspended, when the ledger has no free
// slot for a new entry, or when m is a frame-only mode (use note() instead).
pub fn (mut l ModeLedger) enter(m Mode, ops TermOps) bool {
	if l.suspended {
		return false
	}
	if m != .raw && mode_on(m) == '' {
		return false
	}
	duplicate := m != .kitty_keys && l.has(m)
	if !duplicate && l.count >= l.entered.len {
		return false
	}
	ok := if m == .raw { ops.call_set_raw() } else { ops.call_write(mode_on(m)) }
	if ok {
		l.record(m)
	}
	return ok
}

// note records a per-frame mode (such as hidden cursor or synchronized update)
// so teardown restores it regardless of where drawing stopped; call it before
// changing the terminal and skip the change when it returns false. It returns
// false without recording anything for a mode enter() owns, or when a mode not
// yet recorded would need a 13th slot. A recorded mode keeps its one slot.
pub fn (mut l ModeLedger) note(m Mode) bool {
	if m == .raw || mode_on(m) != '' {
		return false
	}
	if !l.has(m) && l.count >= l.entered.len {
		return false
	}
	l.record(m)
	return true
}

// suspend undoes every active recorded mode for a stop signal (SIGTSTP),
// newest first, after unparking the caret, trying each undo once. Entries
// whose undo fails remain active so a subsequent leave() still attempts to
// restore them. Kitty keyboard pops run only while the terminal is on the
// screen that owns them, so suspend stays on the alternate screen while a
// Kitty entry pushed there could not be popped.
pub fn (mut l ModeLedger) suspend(ops TermOps) {
	if l.suspended {
		return
	}
	l.return_from_caret(ops)
	mut alt_kitty_left := false
	if l.in_alt {
		for i := l.count - 1; i >= 0; i-- {
			if l.active[i] && l.entered[i] == .kitty_keys && l.on_alt[i] {
				if ops.call_write(mode_off(.kitty_keys)) {
					l.active[i] = false
				} else {
					alt_kitty_left = true
				}
			}
		}
	}
	for i := l.count - 1; i >= 0; i-- {
		if !l.active[i] {
			continue
		}
		m := l.entered[i]
		if m == .kitty_keys && (l.on_alt[i] || l.in_alt) {
			continue
		}
		if m == .alt_screen && alt_kitty_left {
			continue
		}
		ok := if m == .raw { ops.call_unset_raw() } else { ops.call_write(mode_off(m)) }
		if ok {
			l.active[i] = false
			if m == .alt_screen {
				l.in_alt = false
			}
		}
	}
	l.suspended = true
}

// resume re-enters recorded modes after a stop (SIGCONT), oldest first. Raw
// mode is reapplied from the saved termios even when suspend could not undo
// it; other modes are re-entered only when deactivated by suspend and marked
// active only when re-entry succeeds. Kitty keyboard entries are re-entered
// only on the screen that owns them; entries that remain inactive after resume
// are compacted out.
pub fn (mut l ModeLedger) resume(ops TermOps) {
	for i in 0 .. l.count {
		m := l.entered[i]
		if m == .raw {
			if ops.call_reapply_raw() {
				l.active[i] = true
			}
		} else if l.suspended && !l.active[i] && mode_on(m) != '' {
			if m == .kitty_keys && l.on_alt[i] != l.in_alt {
				continue
			}
			if ops.call_write(mode_on(m)) {
				l.active[i] = true
				if m == .alt_screen {
					l.in_alt = true
				}
			}
		}
	}
	l.suspended = false
	mut write_idx := 0
	for i in 0 .. l.count {
		if l.active[i] {
			l.entered[write_idx] = l.entered[i]
			l.active[write_idx] = true
			l.on_alt[write_idx] = l.on_alt[i]
			write_idx++
		}
	}
	l.count = write_idx
}

// leave unparks any caret and undoes every still-active recorded mode newest
// first, popping each entry before undoing it so re-entrant teardown never
// repeats a step. Alt-screen Kitty pushes pop before leaving the alternate
// screen, and a failed undo does not stop remaining teardowns.
pub fn (mut l ModeLedger) leave(ops TermOps) {
	l.suspended = false
	l.return_from_caret(ops)
	if l.in_alt {
		for i := l.count - 1; i >= 0; i-- {
			if l.active[i] && l.entered[i] == .kitty_keys && l.on_alt[i] {
				l.active[i] = false
				ops.call_write(mode_off(.kitty_keys))
			}
		}
	}
	for l.count > 0 {
		l.count--
		if !l.active[l.count] {
			continue
		}
		m := l.entered[l.count]
		owned_alt := l.on_alt[l.count]
		l.active[l.count] = false
		if m == .kitty_keys && owned_alt != l.in_alt {
			continue
		}
		if m == .raw {
			ops.call_unset_raw()
		} else if ops.call_write(mode_off(m)) && m == .alt_screen {
			l.in_alt = false
		}
	}
	l.in_alt = false
}

fn (mut l ModeLedger) return_from_caret(ops TermOps) {
	mut n := l.parked
	l.parked = 0
	for n > 0 {
		step := if n < unpark_seq.len { n } else { unpark_seq.len - 1 }
		ops.call_write(unpark_seq[step])
		n -= step
	}
}

fn (mut l ModeLedger) record(m Mode) {
	if m == .alt_screen {
		l.in_alt = true
	}
	if m != .kitty_keys {
		for i in 0 .. l.count {
			if l.entered[i] == m {
				l.active[i] = true
				return
			}
		}
	}
	if l.count < l.entered.len {
		l.entered[l.count] = m
		l.active[l.count] = true
		l.on_alt[l.count] = l.in_alt
		l.count++
	}
}

fn (ops TermOps) call_set_raw() bool {
	return if voidptr(ops.set_raw) != unsafe { nil } { ops.set_raw() } else { false }
}

fn (ops TermOps) call_unset_raw() bool {
	return if voidptr(ops.unset_raw) != unsafe { nil } { ops.unset_raw() } else { false }
}

fn (ops TermOps) call_reapply_raw() bool {
	return if voidptr(ops.reapply_raw) != unsafe { nil } { ops.reapply_raw() } else { false }
}

fn (ops TermOps) call_write(s string) bool {
	return if voidptr(ops.write) != unsafe { nil } { ops.write(s) } else { false }
}
