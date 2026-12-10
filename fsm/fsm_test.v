module fsm

fn test_machine_transitions_guards_wildcard_precedence_and_finals() {
	mut m := new_machine(MachineSpec{
		initial:      'idle'
		states:       ['idle', 'loading', 'ready', 'error', 'done']
		final_states: ['done']
		transitions:  [
			TransitionSpec{ from: 'idle', event: 'fetch', to: 'loading', action: 'start_req' },
			TransitionSpec{ from: 'idle', event: 'ping', to: 'idle', action: 'noop' },
			TransitionSpec{ from: 'loading', event: 'finish', to: 'ready', guard: 'ok', action: 'render' },
			TransitionSpec{ from: 'loading', event: 'finish', to: 'error', guard: 'retryable' },
			TransitionSpec{ from: 'loading', event: 'finish', to: 'idle', action: 'fallback' },
			TransitionSpec{ from: 'loading', event: 'cancel', to: 'idle', action: 'abort' },
			TransitionSpec{ from: '*', event: 'cancel', to: 'done', action: 'force_close' },
			TransitionSpec{ from: '*', event: 'close', to: 'done', action: 'shutdown' },
		]
	})!

	assert m.state() == 'idle' && !m.is_final()
	assert m.available_events({})! == ['cancel', 'close', 'fetch', 'ping']
	assert m.can('fetch', {})!
	assert !m.can('finish', {})!

	// Self-loop sets changed == false.
	ping := m.send('ping', {})!
	assert ping.from == 'idle' && ping.to == 'idle' && !ping.changed && !ping.is_final
		&& ping.action == 'noop'

	// Normal transition.
	r1 := m.send('fetch', {})!
	assert r1.from == 'idle' && r1.to == 'loading' && r1.changed && r1.action == 'start_req'
	assert m.state() == 'loading'

	// Guarded transition beats unguarded fallback; multiple simultaneous true guards fail closed.
	assert m.can('finish', {
		'ok': true
	})!
	assert m.can('finish', {})!
	if _ := m.can('finish', {
		'ok':        true
		'retryable': true
	}) {
		assert false, 'expected ambiguous guards error on can'
	}
	if _ := m.available_events({
		'ok':        true
		'retryable': true
	}) {
		assert false, 'expected ambiguous guards error on available_events'
	}
	if _ := m.send('finish', {
		'ok':        true
		'retryable': true
	}) {
		assert false, 'expected ambiguous guards error on send'
	}
	assert m.state() == 'loading'

	// Exact `from == 'loading'` beats wildcard `from == '*'` for `cancel`.
	r_cancel := m.send('cancel', {})!
	assert r_cancel.to == 'idle' && r_cancel.action == 'abort'

	// Guarded branch takes 'ready'; unguarded fallback takes 'idle'.
	_ := m.send('fetch', {})!
	r_fb := m.send('finish', {})!
	assert r_fb.to == 'idle' && r_fb.action == 'fallback'
	_ := m.send('fetch', {})!
	r_ok := m.send('finish', {
		'ok': true
	})!
	assert r_ok.to == 'ready' && r_ok.action == 'render'

	// Wildcard moves to final state; once final, no transition (even wildcard) is allowed.
	r_done := m.send('close', {})!
	assert r_done.to == 'done' && r_done.is_final && m.is_final()
	assert !m.can('close', {})!
	assert m.available_events({})!.len == 0
	if _ := m.send('close', {}) {
		assert false, 'expected error transitioning out of final state'
	}
}

fn test_history_bounds_reset_and_copy_on_write_isolation() {
	mut states := ['a', 'b', 'c']
	mut trs := [
		TransitionSpec{ from: 'a', event: 'go', to: 'b', action: 'ab' },
		TransitionSpec{ from: 'b', event: 'go', to: 'c', action: 'bc' },
		TransitionSpec{ from: 'c', event: 'go', to: 'a', action: 'ca' },
	]
	mut m1 := new_machine(MachineSpec{
		initial:     'a'
		states:      states
		transitions: trs
		max_history: 2
	})!
	// Mutating caller's spec slices after new_machine does not affect machine.
	states[0] = 'tampered'
	trs[0] = TransitionSpec{ from: 'a', event: 'go', to: 'c' }
	assert m1.send('go', {})!.to == 'b'

	mut m2 := m1
	assert m2.send('go', {})!.to == 'c'
	assert m2.send('go', {})!.to == 'a'
	// Bounded history retains only the 2 newest records with monotonic step numbers.
	mut h2 := m2.history()
	assert h2.len == 2
	assert h2[0].step == 2 && h2[0].from == 'b' && h2[0].to == 'c'
	assert h2[1].step == 3 && h2[1].from == 'c' && h2[1].to == 'a'
	// Mutating returned history copy does not affect m2.
	h2[0] = TransitionRecord{ step: 999 }
	assert m2.history()[0].step == 2

	// Copy-on-write: m1 is completely unaffected by m2's transitions and reset.
	m2.reset()!
	assert m2.state() == 'a' && m2.history().len == 0
	assert m1.state() == 'b' && m1.history().len == 1 && m1.history()[0].step == 1

	// Copy-on-write under spare slice capacity (len=3, cap=4): divergent sends must not overwrite each other.
	mut c1 := new_machine(MachineSpec{
		initial:     'a'
		states:      ['a', 'b']
		transitions: [
			TransitionSpec{ from: 'a', event: 'go', to: 'b' },
			TransitionSpec{ from: 'b', event: 'go', to: 'a' },
			TransitionSpec{ from: 'b', event: 'stay', to: 'b' },
		]
		max_history: 4
	})!
	_ := c1.send('go', {})!
	_ := c1.send('go', {})!
	_ := c1.send('go', {})!
	mut c2 := c1
	_ := c2.send('stay', {})!
	_ := c1.send('go', {})!
	assert c2.history().len == 4 && c2.history()[3].event == 'stay'
	assert c1.history().len == 4 && c1.history()[3].event == 'go'

	// max_history == 0 records zero history entries.
	mut no_hist := new_machine(MachineSpec{
		initial:     'a'
		states:      ['a', 'b']
		transitions: [TransitionSpec{ from: 'a', event: 'go', to: 'b' }]
		max_history: 0
	})!
	assert no_hist.send('go', {})!.to == 'b'
	assert no_hist.history().len == 0
}

fn test_static_analysis_reachable_dead_ends_and_shortest_path() {
	mut m := new_machine(MachineSpec{
		initial:      'start'
		states:       ['start', 'mid', 'stuck', 'done', 'island']
		final_states: ['done']
		transitions:  [
			TransitionSpec{ from: 'start', event: 'next', to: 'mid' },
			TransitionSpec{ from: 'mid', event: 'trap', to: 'stuck' },
			TransitionSpec{ from: 'mid', event: 'finish', to: 'done' },
			TransitionSpec{ from: 'island', event: 'loop', to: 'island' },
		]
	})!

	assert m.reachable_states()! == ['start', 'mid', 'stuck', 'done']
	assert m.dead_end_states()! == ['stuck']
	assert m.shortest_path('start')!.len == 0
	p := m.shortest_path('done')!
	assert p.len == 2 && p[0].event == 'next' && p[1].event == 'finish'

	if _ := m.shortest_path('island') {
		assert false, 'expected unreachable state error'
	}
	if _ := m.shortest_path('unknown') {
		assert false, 'expected undeclared state error'
	}

	// Wildcard transition eliminates dead ends and allows 1-hop path, but does not leave final states.
	mut wm := new_machine(MachineSpec{
		initial:      'start'
		states:       ['start', 'end', 'other']
		final_states: ['end']
		transitions:  [
			TransitionSpec{ from: 'start', event: 'go', to: 'end' },
			TransitionSpec{ from: '*', event: 'jump', to: 'other' },
		]
	})!
	assert wm.dead_end_states()!.len == 0
	assert wm.shortest_path('other')!.len == 1
	_ := wm.send('go', {})!
	if _ := wm.shortest_path('other') {
		assert false, 'expected unreachable error from final state even with wildcard'
	}

	// Unguarded exact transition shadows same-event wildcard in both reachable_states and shortest_path.
	mut shad := new_machine(MachineSpec{
		initial:      'a'
		states:       ['a', 'b', 'c']
		final_states: ['b']
		transitions:  [
			TransitionSpec{ from: 'a', event: 'go', to: 'b' },
			TransitionSpec{ from: '*', event: 'go', to: 'c' },
		]
	})!
	assert shad.reachable_states()! == ['a', 'b']
	if _ := shad.shortest_path('c') {
		assert false, 'expected shadowed wildcard target to be unreachable'
	}

	// Exact transition with the same guard shadows a same-guard wildcard, while a different guard stays reachable.
	mut same_g := new_machine(MachineSpec{
		initial:      'a'
		states:       ['a', 'b', 'c']
		final_states: ['b']
		transitions:  [
			TransitionSpec{ from: 'a', event: 'go', to: 'b', guard: 'g' },
			TransitionSpec{ from: '*', event: 'go', to: 'c', guard: 'g' },
		]
	})!
	assert same_g.reachable_states()! == ['a', 'b']
	if _ := same_g.shortest_path('c') {
		assert false, 'expected same-guard shadowed wildcard target to be unreachable'
	}
	assert !same_g.can('go', {
		'g': false
	})!
	assert same_g.send('go', {
		'g': true
	})!.to == 'b'

	mut diff_g := new_machine(MachineSpec{
		initial:      'a'
		states:       ['a', 'b', 'c']
		final_states: ['b']
		transitions:  [
			TransitionSpec{ from: 'a', event: 'go', to: 'b', guard: 'g' },
			TransitionSpec{ from: '*', event: 'go', to: 'c', guard: 'h' },
		]
	})!
	assert diff_g.reachable_states()! == ['a', 'b', 'c']
	assert diff_g.shortest_path('c')!.len == 1
	assert diff_g.send('go', {
		'g': false
		'h': true
	})!.to == 'c'
}

fn test_validation_bounds_zero_value_white_space_and_utf8() {
	// Zero-value Machine fails closed on all operations.
	mut zero := Machine{}
	assert zero.state() == '' && !zero.is_final() && zero.history().len == 0
	if _ := zero.send('e', {}) {
		assert false
	}
	if _ := zero.can('e', {}) {
		assert false
	}
	if _ := zero.available_events({}) {
		assert false
	}
	if _ := zero.reset() {
		assert false
	}
	if _ := zero.reachable_states() {
		assert false
	}
	if _ := zero.dead_end_states() {
		assert false
	}
	if _ := zero.shortest_path('a') {
		assert false
	}

	// Spec validation failures.
	bad_specs := [
		MachineSpec{ initial: 'a', states: [] },
		MachineSpec{ initial: 'missing', states: ['a'] },
		MachineSpec{ initial: 'a', states: ['a', 'a'] },
		MachineSpec{ initial: 'a', states: ['a'], final_states: ['missing'] },
		MachineSpec{ initial: 'a', states: ['a'], final_states: ['a', 'a'] },
		MachineSpec{ initial: 'a', states: ['a'], max_history: -1 },
		MachineSpec{ initial: 'a', states: ['a'], max_history: max_history + 1 },
		MachineSpec{ initial: '*', states: ['*'] },
		MachineSpec{
			initial:     'a'
			states:      ['a']
			transitions: [TransitionSpec{ from: 'a', event: '*', to: 'a' }]
		},
		MachineSpec{
			initial:     'a'
			states:      ['a']
			transitions: [TransitionSpec{ from: 'nope', event: 'go', to: 'a' }]
		},
		MachineSpec{
			initial:     'a'
			states:      ['a']
			transitions: [TransitionSpec{ from: 'a', event: 'go', to: 'nope' }]
		},
		MachineSpec{
			initial:      'a'
			states:       ['a', 'b']
			final_states: ['b']
			transitions:  [TransitionSpec{ from: 'b', event: 'go', to: 'a' }]
		},
		MachineSpec{
			initial:     'a'
			states:      ['a', 'b']
			transitions: [
				TransitionSpec{ from: 'a', event: 'go', to: 'b', guard: 'g' },
				TransitionSpec{ from: 'a', event: 'go', to: 'a', guard: 'g' },
			]
		},
	]
	mut bad_spec_rejected := 0
	for sp in bad_specs {
		if _ := new_machine(sp) {
			assert false
		} else {
			bad_spec_rejected++
		}
	}
	assert bad_spec_rejected == bad_specs.len

	// Bounds: max_states, max_transitions, max_guards.
	mut too_many_states := []string{cap: max_states + 1}
	for i in 0 .. max_states + 1 { too_many_states << 's${i}' }
	if _ := new_machine(MachineSpec{ initial: 's0', states: too_many_states }) {
		assert false
	}

	mut too_many_trs := []TransitionSpec{cap: max_transitions + 1}
	for i in 0 .. max_transitions + 1 {
		too_many_trs << TransitionSpec{ from: 'a', event: 'e${i}', to: 'a' }
	}
	if _ := new_machine(MachineSpec{ initial: 'a', states: ['a'], transitions: too_many_trs }) {
		assert false
	}

	mut valid := new_machine(MachineSpec{ initial: 'a', states: ['a'] })!
	mut too_many_guards := map[string]bool{}
	for i in 0 .. max_guards + 1 { too_many_guards['g${i}'] = true }
	if _ := valid.can('e', too_many_guards) {
		assert false
	}

	// All 25 Unicode White_Space code points, DEL, C0/C1, and malformed UTF-8 rejected in identifiers.
	mut spaces := [rune(0x20), rune(0x85), rune(0xa0), rune(0x1680), rune(0x2028), rune(0x2029),
		rune(0x202f), rune(0x205f), rune(0x3000)]
	for cp in 0x09 .. 0x0e { spaces << rune(cp) }
	for cp in 0x2000 .. 0x200b { spaces << rune(cp) }
	assert spaces.len == 25
	mut ws_rejected := 0
	for r in spaces {
		s := 'a' + r.str() + 'b'
		if _ := new_machine(MachineSpec{ initial: s, states: [s] }) {
			assert false
		} else {
			assert !err.msg().contains('\n') && !err.msg().contains('\r')
			ws_rejected++
		}
		if _ := valid.can(s, {}) {
			assert false
		} else {
			ws_rejected++
		}
		if _ := valid.can('e', {
			s: true
		}) {
			assert false
		} else {
			ws_rejected++
		}
	}
	assert ws_rejected == 75

	bad_ids := ['', 'a\x00b', 'a\x1fb', 'a\x7fb', 'a\xc2\x80b', 'a\xc2\x9fb', '\xc3', '\xe2\x82',
		'\x80', '\xc0\xaf', '\xe0\x80\x80', '\xed\xa0\x80', '\xf0\x80\x80\x80', '\xf4\x90\x80\x80']
	mut id_rejected := 0
	for b in bad_ids {
		if _ := valid.can(b, {}) {
			assert false
		} else {
			assert !err.msg().contains('\n') && !err.msg().contains('\r')
			id_rejected++
		}
	}
	assert id_rejected == bad_ids.len
}
