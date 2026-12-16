module tui

@[heap]
struct FakeTerminal {
mut:
	calls   []string
	fail_at int = -1
}

fn (mut t FakeTerminal) record(call string) bool {
	failed := t.calls.len == t.fail_at
	t.calls << if failed { call + ' (failed)' } else { call }
	return !failed
}

fn fake_ops(mut t FakeTerminal) TermOps {
	return TermOps{
		set_raw:     fn [mut t] () bool {
			return t.record('raw on')
		}
		unset_raw:   fn [mut t] () bool {
			return t.record('raw off')
		}
		write:       fn [mut t] (s string) bool {
			return t.record(s)
		}
		reapply_raw: fn [mut t] () bool {
			return t.record('raw again')
		}
	}
}

fn enter_all(mut ledger ModeLedger, ops TermOps) {
	ledger.enter(.raw, ops)
	ledger.enter(.paste, ops)
	ledger.note(.cursor_hidden)
	ledger.note(.cursor_shape)
	ledger.note(.sync)
	ledger.note(.autowrap_off)
	ledger.enter(.alt_screen, ops)
}

const undo_all = ['\x1b[?1049l', '\x1b[?7h', '\x1b[?2026l', '\x1b[0 q', '\x1b[?25h', '\x1b[?2004l',
	'raw off']!

fn test_leaving_undoes_every_mode_newest_first() {
	mut t := &FakeTerminal{}
	ops := fake_ops(mut t)
	mut ledger := ModeLedger{}
	enter_all(mut ledger, ops)
	assert ledger.len() == 7
	assert ledger.has(.alt_screen)
	assert !ledger.has(.kitty_keys)
	assert t.calls == ['raw on', '\x1b[?2004h', '\x1b[?1049h']
	t.calls.clear()
	ledger.leave(ops)
	assert t.calls == undo_all[..]
	assert ledger.len() == 0
}

fn test_leaving_twice_undoes_once() {
	mut t := &FakeTerminal{}
	ops := fake_ops(mut t)
	mut ledger := ModeLedger{}
	enter_all(mut ledger, ops)
	ledger.leave(ops)
	t.calls.clear()
	ledger.leave(ops)
	assert t.calls.len == 0
}

fn test_failed_setup_step_is_never_undone() {
	setup := ['raw on', '\x1b[?2004h', '\x1b[?1049h']
	undo_of := {
		'raw on':      'raw off'
		'\x1b[?2004h': '\x1b[?2004l'
		'\x1b[?1049h': '\x1b[?1049l'
	}
	for step in 0 .. setup.len {
		mut t := &FakeTerminal{
			fail_at: step
		}
		ops := fake_ops(mut t)
		mut ledger := ModeLedger{}
		enter_all(mut ledger, ops)
		t.calls.clear()
		t.fail_at = -1
		ledger.leave(ops)
		mut expected := []string{}
		for i := setup.len - 1; i >= 0; i-- {
			if i == 2 {
				if step != 2 {
					expected << undo_of[setup[2]]
				}
				expected << ['\x1b[?7h', '\x1b[?2026l', '\x1b[0 q', '\x1b[?25h']
				continue
			}
			if i != step {
				expected << undo_of[setup[i]]
			}
		}
		assert t.calls == expected, 'setup step ${step} failed'
	}
}

fn test_failed_undo_does_not_stop_remaining_teardown() {
	for step in 0 .. undo_all.len {
		mut t := &FakeTerminal{}
		ops := fake_ops(mut t)
		mut ledger := ModeLedger{}
		enter_all(mut ledger, ops)
		t.calls.clear()
		t.fail_at = step
		ledger.leave(ops)
		assert t.calls.len == undo_all.len, 'teardown step ${step} failed'
		assert t.calls[step] == undo_all[step] + ' (failed)'
		assert ledger.len() == 0
	}
}

fn test_inline_never_leaves_alternate_screen() {
	mut t := &FakeTerminal{}
	ops := fake_ops(mut t)
	mut ledger := ModeLedger{}
	ledger.enter(.raw, ops)
	ledger.enter(.paste, ops)
	ledger.note(.cursor_hidden)
	ledger.note(.cursor_shape)
	ledger.note(.sync)
	ledger.note(.autowrap_off)
	t.calls.clear()
	ledger.leave(ops)
	assert t.calls == ['\x1b[?7h', '\x1b[?2026l', '\x1b[0 q', '\x1b[?25h', '\x1b[?2004l', 'raw off']
}

fn test_leaving_unparks_caret_first() {
	mut t := &FakeTerminal{}
	ops := fake_ops(mut t)
	mut ledger := ModeLedger{}
	ledger.enter(.raw, ops)
	ledger.parked = 3
	t.calls.clear()
	ledger.leave(ops)
	assert t.calls == ['\x1b[3B\r', 'raw off']
	assert ledger.parked == 0
	ledger.parked = 70
	t.calls.clear()
	ledger.leave(ops)
	assert t.calls == ['\x1b[63B\r', '\x1b[7B\r']
}

fn test_suspend_and_resume_lifecycle() {
	mut t := &FakeTerminal{}
	ops := fake_ops(mut t)
	mut ledger := ModeLedger{}
	enter_all(mut ledger, ops)
	ledger.parked = 2
	t.calls.clear()
	ledger.suspend(ops)
	mut stopped := ['\x1b[2B\r']
	stopped << undo_all[..]
	assert t.calls == stopped
	t.calls.clear()
	ledger.suspend(ops)
	assert t.calls.len == 0
	ledger.resume(ops)
	assert t.calls == ['raw again', '\x1b[?2004h', '\x1b[?1049h']
	t.calls.clear()
	ledger.resume(ops)
	assert t.calls == ['raw again']
	ledger.suspend(ops)
	t.calls.clear()
	ledger.leave(ops)
	assert t.calls.len == 0
	assert ledger.len() == 0
}

fn test_kitty_keys_and_reflow_guard_sequences() {
	assert mode_on(.kitty_keys) == '\x1b[>1u'
	assert mode_off(.kitty_keys) == '\x1b[<u'
	assert mode_on(.rewrap_off) == ''
	assert mode_off(.rewrap_off) == '\x1b[?7723h'
}

fn test_zero_term_ops_callbacks_are_safe_noops() {
	mut ledger := ModeLedger{}
	empty := TermOps{}
	// A -prod build drops an assert that wraps a mutating call, so bind first.
	mut ok := ledger.enter(.raw, empty)
	assert !ok
	ok = ledger.enter(.paste, empty)
	assert !ok
	assert ledger.len() == 0
	ledger.note(.sync)
	ledger.parked = 2
	ledger.suspend(empty)
	ledger.resume(empty)
	ledger.leave(empty)
	assert ledger.len() == 0
	assert ledger.parked == 0
}

fn test_note_deduplicates_and_full_or_invalid_enter_refuses_before_touching_terminal() {
	mut t := &FakeTerminal{}
	ops := fake_ops(mut t)
	mut ledger := ModeLedger{}
	// A -prod build drops an assert that wraps a mutating call, so bind first.
	mut ok := ledger.enter(.raw, ops)
	assert ok
	for _ in 0 .. 11 {
		ledger.note(.sync)
	}
	assert ledger.len() == 2
	ok = ledger.enter(.kitty_keys, ops)
	assert ok
	t.calls.clear()
	ledger.leave(ops)
	assert '\x1b[<u' in t.calls

	// Frame-only modes are refused by enter() without writing to the terminal.
	t.calls.clear()
	ok = ledger.enter(.cursor_hidden, ops)
	assert !ok
	ok = ledger.enter(.sync, ops)
	assert !ok
	ok = ledger.enter(.rewrap_off, ops)
	assert !ok
	assert t.calls.len == 0

	// Filling all 12 slots with stackable kitty_keys makes a 13th enter refuse cleanly.
	for _ in 0 .. 12 {
		ok = ledger.enter(.kitty_keys, ops)
		assert ok
	}
	t.calls.clear()
	ok = ledger.enter(.paste, ops)
	assert !ok
	assert t.calls.len == 0
	ledger.leave(ops)
	assert !('\x1b[?2004l' in t.calls)
}

fn test_suspend_and_resume_failures_preserve_exact_active_teardown() {
	// If paste-off fails during suspend, leave() still sends paste-off once terminal recovers.
	mut t := &FakeTerminal{}
	ops := fake_ops(mut t)
	mut ledger := ModeLedger{}
	// A -prod build drops an assert that wraps a mutating call, so bind first.
	mut ok := ledger.enter(.paste, ops)
	assert ok
	t.calls.clear()
	t.fail_at = 0
	ledger.suspend(ops)
	// Entering new modes while suspended is refused without touching the terminal.
	t.calls.clear()
	t.fail_at = -1
	ok = ledger.enter(.alt_screen, ops)
	assert !ok
	assert t.calls.len == 0
	ledger.leave(ops)
	assert t.calls == ['\x1b[?2004l']

	// If kitty re-entry fails on resume, leave() never sends an extra unmatched pop.
	mut t2 := &FakeTerminal{}
	ops2 := fake_ops(mut t2)
	mut ledger2 := ModeLedger{}
	ok = ledger2.enter(.kitty_keys, ops2)
	assert ok
	ledger2.suspend(ops2)
	t2.fail_at = t2.calls.len
	ledger2.resume(ops2)
	t2.fail_at = -1
	ledger2.leave(ops2)
	pushes := t2.calls.filter(it == '\x1b[>1u').len
	pops := t2.calls.filter(it == '\x1b[<u').len
	assert pushes == 1
	assert pops == 1

	// If paste re-entry fails on resume, the entry is compacted out so leave()
	// never sends a paste-off for a mode the terminal no longer has.
	mut t3 := &FakeTerminal{}
	ops3 := fake_ops(mut t3)
	mut ledger3 := ModeLedger{}
	ok = ledger3.enter(.raw, ops3)
	assert ok
	ok = ledger3.enter(.paste, ops3)
	assert ok
	ledger3.suspend(ops3)
	t3.fail_at = t3.calls.len + 1
	ledger3.resume(ops3)
	assert ledger3.len() == 1
	assert !ledger3.has(.paste)
	t3.calls.clear()
	t3.fail_at = -1
	ledger3.leave(ops3)
	assert t3.calls == ['raw off']
}

@[heap]
struct ScreenStackTerminal {
mut:
	screen int
	depth  [2]int = [1, 1]!
	fail   string
}

fn (mut t ScreenStackTerminal) ops() TermOps {
	return TermOps{
		write: fn [mut t] (s string) bool {
			if t.fail == s {
				return false
			}
			match s {
				'\x1b[?1049h' { t.screen = 1 }
				'\x1b[?1049l' { t.screen = 0 }
				'\x1b[>1u' { t.depth[t.screen]++ }
				'\x1b[<u' { t.depth[t.screen]-- }
				else {}
			}
			return true
		}
	}
}

fn test_alt_screen_suspend_and_resume_failures_preserve_per_screen_kitty_stacks() {
	// Failed alt-screen exit during suspend must not pop main-screen Kitty on alt screen.
	mut t1 := &ScreenStackTerminal{}
	ops1 := t1.ops()
	mut l1 := ModeLedger{}
	// A -prod build drops an assert that wraps a mutating call, so bind first.
	mut ok := l1.enter(.kitty_keys, ops1)
	assert ok
	ok = l1.enter(.alt_screen, ops1)
	assert ok
	t1.fail = '\x1b[?1049l'
	l1.suspend(ops1)
	t1.fail = ''
	l1.leave(ops1)
	assert t1.screen == 0
	assert t1.depth == [1, 1]!

	// Failed alt-screen re-entry during resume must not push alt-screen Kitty onto main screen,
	// and retrying enter(.alt_screen) afterward must still tear down cleanly.
	mut t2 := &ScreenStackTerminal{}
	ops2 := t2.ops()
	mut l2 := ModeLedger{}
	ok = l2.enter(.alt_screen, ops2)
	assert ok
	ok = l2.enter(.kitty_keys, ops2)
	assert ok
	l2.suspend(ops2)
	t2.fail = '\x1b[?1049h'
	l2.resume(ops2)
	t2.fail = ''
	ok = l2.enter(.alt_screen, ops2)
	assert ok
	l2.leave(ops2)
	assert t2.screen == 0
	assert t2.depth == [1, 1]!

	// After failed alt-screen resume, entering Kitty on main then entering alt-screen
	// keeps LIFO order so leave() exits alt-screen before popping main-screen Kitty.
	mut t3 := &ScreenStackTerminal{}
	ops3 := t3.ops()
	mut l3 := ModeLedger{}
	ok = l3.enter(.alt_screen, ops3)
	assert ok
	ok = l3.enter(.kitty_keys, ops3)
	assert ok
	l3.suspend(ops3)
	t3.fail = '\x1b[?1049h'
	l3.resume(ops3)
	t3.fail = ''
	ok = l3.enter(.kitty_keys, ops3)
	assert ok
	ok = l3.enter(.alt_screen, ops3)
	assert ok
	l3.leave(ops3)
	assert t3.screen == 0
	assert t3.depth == [1, 1]!

	// Combined failure, then a clean leave().
	mut t4 := &ScreenStackTerminal{}
	mut l4 := combined_failure_ledger(mut t4)
	l4.leave(t4.ops())
	assert t4.screen == 0
	assert t4.depth == [1, 1]!
}

// combined_failure_ledger fails the alt-screen Kitty pop on suspend, so the
// ledger stays on the alternate screen with that push still on, then fails any
// alt-screen re-entry on resume and enters the alternate screen once more.
fn combined_failure_ledger(mut t ScreenStackTerminal) ModeLedger {
	ops := t.ops()
	mut l := ModeLedger{}
	// A -prod build drops an assert that wraps a mutating call, so bind first.
	mut ok := l.enter(.alt_screen, ops)
	assert ok
	ok = l.enter(.kitty_keys, ops)
	assert ok
	t.fail = '\x1b[<u'
	l.suspend(ops)
	t.fail = '\x1b[?1049h'
	l.resume(ops)
	t.fail = ''
	ok = l.enter(.alt_screen, ops)
	assert ok
	assert t.screen == 1
	assert t.depth == [1, 2]!
	return l
}

fn test_combined_alt_screen_failures_keep_kitty_stacks_balanced_on_suspend_and_failed_exit() {
	// A second suspend pops the Kitty entry the first one left pushed before it
	// leaves the alternate screen, so the stopped shell never inherits it.
	mut t1 := &ScreenStackTerminal{}
	ops1 := t1.ops()
	mut l1 := combined_failure_ledger(mut t1)
	l1.suspend(ops1)
	assert t1.screen == 0
	assert t1.depth == [1, 1]!
	l1.resume(ops1)
	assert t1.screen == 1
	l1.leave(ops1)
	assert t1.screen == 0
	assert t1.depth == [1, 1]!

	// A failed alt-screen exit during leave() must not pop that Kitty entry twice.
	mut t2 := &ScreenStackTerminal{}
	ops2 := t2.ops()
	mut l2 := combined_failure_ledger(mut t2)
	t2.fail = '\x1b[?1049l'
	l2.leave(ops2)
	assert t2.screen == 1
	assert t2.depth == [1, 1]!
	assert l2.len() == 0
}

fn test_resume_pushes_alt_owned_kitty_entry_back_after_the_switch() {
	mut t := &ScreenStackTerminal{}
	ops := t.ops()
	mut ledger := combined_failure_ledger(mut t)
	ledger.suspend(ops)
	assert t.screen == 0
	assert t.depth == [1, 1]!
	ledger.resume(ops)
	assert t.screen == 1
	assert t.depth == [1, 2]!
	assert ledger.has(.kitty_keys)
	ledger.leave(ops)
	assert t.screen == 0
	assert t.depth == [1, 1]!
}

fn test_resume_keeps_each_kitty_entry_on_its_own_screen() {
	// resume() compacts the ledger, and each Kitty entry must keep the screen it
	// was pushed on, or leave() pops a main-screen entry on the alternate screen.
	mut t := &ScreenStackTerminal{}
	ops := t.ops()
	mut ledger := ModeLedger{}
	// A -prod build drops an assert that wraps a mutating call, so bind first.
	mut ok := ledger.enter(.kitty_keys, ops)
	assert ok
	ok = ledger.enter(.alt_screen, ops)
	assert ok
	ok = ledger.enter(.kitty_keys, ops)
	assert ok
	assert t.depth == [2, 2]!
	ledger.suspend(ops)
	assert t.screen == 0
	assert t.depth == [1, 1]!
	ledger.resume(ops)
	assert t.screen == 1
	assert t.depth == [2, 2]!
	ledger.leave(ops)
	assert t.screen == 0
	assert t.depth == [1, 1]!
}

fn test_resume_skips_entries_whose_undo_failed() {
	// An entry whose undo failed during suspend is still on, so resume must not
	// send its enable again; a second Kitty push would unbalance the stack.
	mut t := &FakeTerminal{}
	ops := fake_ops(mut t)
	mut ledger := ModeLedger{}
	// A -prod build drops an assert that wraps a mutating call, so bind first.
	mut ok := ledger.enter(.paste, ops)
	assert ok
	ok = ledger.enter(.kitty_keys, ops)
	assert ok
	t.calls.clear()
	t.fail_at = 1
	ledger.suspend(ops)
	assert t.calls == ['\x1b[<u', '\x1b[?2004l (failed)']
	t.calls.clear()
	t.fail_at = -1
	ledger.resume(ops)
	assert t.calls == ['\x1b[>1u']
	t.calls.clear()
	ledger.leave(ops)
	assert t.calls == ['\x1b[<u', '\x1b[?2004l']

	mut t2 := &ScreenStackTerminal{}
	ops2 := t2.ops()
	mut ledger2 := ModeLedger{}
	ok = ledger2.enter(.kitty_keys, ops2)
	assert ok
	t2.fail = '\x1b[<u'
	ledger2.suspend(ops2)
	t2.fail = ''
	ledger2.resume(ops2)
	assert t2.depth == [2, 1]!
	ledger2.leave(ops2)
	assert t2.depth == [1, 1]!
}

fn test_note_refuses_modes_enter_owns_and_a_thirteenth_slot() {
	// note() records nothing for a mode enter() owns: no slot, no undo in
	// leave() and no change to the screen later Kitty entries belong to.
	mut t := &FakeTerminal{}
	ops := fake_ops(mut t)
	mut ledger := ModeLedger{}
	// A -prod build drops an assert that wraps a mutating call, so bind first.
	for m in [Mode.raw, .paste, .alt_screen, .kitty_keys] {
		refused := !ledger.note(m)
		assert refused
	}
	assert ledger.len() == 0
	ledger.leave(ops)
	assert t.calls.len == 0

	mut s := &ScreenStackTerminal{}
	sops := s.ops()
	mut l2 := ModeLedger{}
	mut ok := l2.note(.kitty_keys)
	assert !ok
	l2.leave(sops)
	assert s.depth == [1, 1]!
	for _ in 0 .. 12 {
		ok = l2.enter(.kitty_keys, sops)
		assert ok
	}
	ok = l2.note(.alt_screen)
	assert !ok
	l2.leave(sops)
	assert s.depth == [1, 1]!

	// A full ledger refuses a per-frame mode it has not recorded yet and keeps
	// accepting one it already holds.
	mut l3 := ModeLedger{}
	ok = l3.enter(.raw, ops)
	assert ok
	ok = l3.note(.sync)
	assert ok
	for _ in 0 .. 10 {
		ok = l3.enter(.kitty_keys, ops)
		assert ok
	}
	assert l3.len() == 12
	ok = l3.note(.cursor_hidden)
	assert !ok
	ok = l3.note(.sync)
	assert ok
	assert l3.len() == 12
	assert !l3.has(.cursor_hidden)
}

fn test_suspend_keeps_the_alt_screen_while_its_kitty_pop_is_pending() {
	// A failed alt-screen Kitty pop is tried once, and suspend then stays on
	// the alternate screen so leave() can pop that entry on its own screen.
	mut t := &FakeTerminal{}
	ops := fake_ops(mut t)
	mut ledger := ModeLedger{}
	// A -prod build drops an assert that wraps a mutating call, so bind first.
	mut ok := ledger.enter(.alt_screen, ops)
	assert ok
	ok = ledger.enter(.kitty_keys, ops)
	assert ok
	t.calls.clear()
	t.fail_at = 0
	ledger.suspend(ops)
	assert t.calls == ['\x1b[<u (failed)']
	t.calls.clear()
	t.fail_at = -1
	ledger.resume(ops)
	assert t.calls.len == 0
	ledger.leave(ops)
	assert t.calls == ['\x1b[<u', '\x1b[?1049l']

	for with_resume in [false, true] {
		mut s := &ScreenStackTerminal{}
		sops := s.ops()
		mut l := ModeLedger{}
		ok = l.enter(.alt_screen, sops)
		assert ok
		ok = l.enter(.kitty_keys, sops)
		assert ok
		s.fail = '\x1b[<u'
		l.suspend(sops)
		assert s.screen == 1
		if with_resume {
			s.fail = '\x1b[?1049h'
			l.resume(sops)
		}
		s.fail = ''
		l.leave(sops)
		assert s.screen == 0
		assert s.depth == [1, 1]!, 'with_resume=${with_resume}'
	}
}
