module wizard

import x.json2

// snapshot covers private state too, so aliasing through any slice is visible.
fn snapshot(w Wizard) string {
	return '${w.steps()}|${w.progress()}|${w.answers()}|${w.history}|${w.current}|${w.submitted}'
}

fn ids(steps []StepState) []string {
	mut out := []string{}
	for step in steps {
		out << step.id
	}
	return out
}

fn current(w Wizard) string {
	return w.progress().current_id
}

fn flow(specs []StepSpec) !Wizard {
	mut w := new()!
	for spec in specs {
		w.add_step(spec)!
	}
	return w
}

fn when(key string, op CondOp, value string) []Condition {
	return [Condition{key, op, value}]
}

fn optional(names []string) !Wizard {
	mut w := new()!
	for name in names {
		w.add_step(id: name, required: false)!
	}
	return w
}

fn rejects_step(mut w Wizard, spec StepSpec) bool {
	before := snapshot(w)
	w.add_step(spec) or { return snapshot(w) == before }
	return false
}

// refusals lists every mutator, so lock and zero-value tests cannot miss one.
fn refusals(mut w Wizard) int {
	mut count := 0
	w.add_step(id: 'late') or { count++ }
	if _ := w.set_answer('k', 'v') {
	} else {
		count++
	}
	if _ := w.clear_answer('k') {
	} else {
		count++
	}
	w.mark_complete('a', true) or { count++ }
	if _ := w.next() {
	} else {
		count++
	}
	if _ := w.back() {
	} else {
		count++
	}
	w.jump_to('a') or { count++ }
	w.submit() or { count++ }
	return count
}

fn test_options_limits() {
	assert default_max_steps == 64
	assert max_steps_limit == 256
	assert default_max_answers == 256
	assert max_answers_limit == 1024
	assert max_id_bytes == 128
	assert max_value_bytes == 512
	assert max_conditions_per_step == 16
	assert max_depends_per_step == 16
	for bad in [Options{0, 1}, Options{-1, 1}, Options{257, 1}, Options{1, 0}, Options{1, -1},
		Options{1, 1025}] {
		if _ := new(bad) {
			assert false
		}
	}
	new(max_steps: max_steps_limit, max_answers: max_answers_limit)!
	mut w := new(max_steps: 1, max_answers: 1)!
	w.add_step(id: 'a')!
	assert rejects_step(mut w, StepSpec{ id: 'b' })
	first := w.set_answer('k', '1')!
	assert first
	replaced := w.set_answer('k', '2')!
	assert replaced
	if _ := w.set_answer('other', '1') {
		assert false
	} else {
		assert err.msg() == 'wizard: answer limit reached'
	}
	assert w.answers() == [Answer{'k', '2'}]
}

fn test_full_capacity() {
	mut w := new(max_steps: max_steps_limit, max_answers: max_answers_limit)!
	for i in 0 .. max_steps_limit {
		w.add_step(id: 's${i}', required: false)!
	}
	assert rejects_step(mut w, StepSpec{ id: 'overflow' })
	for i in 0 .. max_answers_limit {
		added := w.set_answer('k${i}', 'v')!
		assert added
	}
	if _ := w.set_answer('overflow', 'v') {
		assert false
	} else {
		assert err.msg() == 'wizard: answer limit reached'
	}
	assert w.answers().len == max_answers_limit
	assert w.progress().active_count == max_steps_limit
}

fn test_first_active_step_becomes_current() {
	mut w := new()!
	assert w.progress() == Progress{}
	w.add_step(id: 'hidden', conditions: when('k', .present, ''))!
	assert current(w) == ''
	assert w.steps() == [StepState{'hidden', '', true, false, false, false}]
	w.add_step(id: 'a', title: 'First step')!
	assert w.steps()[1] == StepState{'a', 'First step', true, true, false, true}
	w.add_step(id: 'b')!
	assert current(w) == 'a'
	assert !w.steps()[2].visited
	assert w.progress() == Progress{'a', 0, 2, 0, 2, false, false}
}

fn test_add_step_validation() {
	mut w := flow([StepSpec{ id: 'a' }])!
	long_id := 'i'.repeat(max_id_bytes)
	long_text := 't'.repeat(max_value_bytes)
	for spec in [StepSpec{
		id: 'a'
	}, StepSpec{}, StepSpec{
		id: long_id + 'i'
	}, StepSpec{
		id:    'b'
		title: long_text + 't'
	}, StepSpec{
		id:         'b'
		conditions: when('k', .always, '')
	}, StepSpec{
		id:         'b'
		conditions: when('', .always, 'v')
	}, StepSpec{
		id:         'b'
		conditions: when('k', .present, 'v')
	}, StepSpec{
		id:         'b'
		conditions: when('k', .absent, 'v')
	}, StepSpec{
		id:         'b'
		conditions: when('', .present, '')
	}, StepSpec{
		id:         'b'
		conditions: when('', .eq, 'v')
	}, StepSpec{
		id:         'b'
		conditions: when('k k', .neq, 'v')
	}, StepSpec{
		id:         'b'
		conditions: when('k', .eq, long_text + 't')
	}, StepSpec{
		id:         'b'
		conditions: []Condition{len: max_conditions_per_step + 1}
	}, StepSpec{
		id:         'b'
		depends_on: []string{len: max_depends_per_step + 1, init: 'k${index}'}
	}, StepSpec{
		id:         'b'
		depends_on: ['k', 'k']
	}, StepSpec{
		id:         'b'
		depends_on: ['']
	}] {
		assert rejects_step(mut w, spec)
	}
	w.add_step(
		id:         long_id
		title:      long_text
		conditions: []Condition{len: max_conditions_per_step}
		depends_on: []string{len: max_depends_per_step, init: 'k${index}'}
	)!
	w.add_step(id: 'empty-value', conditions: when('k', .eq, ''))!
	assert w.steps().len == 3
}

fn test_condition_operators() {
	mut w := flow([
		StepSpec{
			id:         'always'
			// The zero condition is `.always`.
			conditions: [Condition{}]
		},
		StepSpec{
			id:         'eq'
			conditions: when('k', .eq, 'v')
		},
		StepSpec{
			id:         'neq'
			conditions: when('k', .neq, 'v')
		},
		StepSpec{
			id:         'present'
			conditions: when('k', .present, '')
		},
		StepSpec{
			id:         'absent'
			conditions: when('k', .absent, '')
		},
		StepSpec{
			id:         'both'
			conditions: [Condition{'k', .eq, 'v'}, Condition{'j', .present, ''}]
		},
	])!
	assert ids(w.active_steps()) == ['always', 'neq', 'absent']
	w.set_answer('k', 'v')!
	assert ids(w.active_steps()) == ['always', 'eq', 'present']
	w.set_answer('j', '')!
	assert ids(w.active_steps()) == ['always', 'eq', 'present', 'both']
	w.set_answer('k', '')!
	assert ids(w.active_steps()) == ['always', 'neq', 'present']
}

fn test_conditional_branching_skips_closed_steps() {
	mut w := flow([
		StepSpec{
			id: 'kind'
		},
		StepSpec{
			id:         'company'
			conditions: when('kind', .eq, 'business')
		},
		StepSpec{
			id:         'person'
			conditions: when('kind', .eq, 'personal')
		},
		StepSpec{
			id:       'done'
			required: false
		},
	])!
	w.set_answer('kind', 'personal')!
	w.mark_complete('kind', true)!
	branch := w.next()!
	assert branch == 'person'
	assert w.progress() == Progress{'person', 1, 3, 1, 1, false, false}
	if _ := w.mark_complete('company', true) {
		assert false
	}
	if _ := w.jump_to('company') {
		assert false
	}
	if _ := w.mark_complete('missing', true) {
		assert false
	}
	w.mark_complete('person', true)!
	last := w.next()!
	assert last == 'done'
	assert w.progress() == Progress{'done', 2, 3, 2, 0, true, false}
}

fn test_depends_on_invalidation() {
	mut w := flow([
		StepSpec{
			id:         'a'
			depends_on: ['country', 'zip']
		},
		StepSpec{
			id: 'b'
		},
		StepSpec{
			id:         'c'
			conditions: when('country', .neq, 'nl')
			depends_on: ['country']
		},
	])!
	for id in ['a', 'b', 'c'] {
		w.mark_complete(id, true)!
	}
	changed := w.set_answer('country', 'nl')!
	assert changed
	// The closed step loses its mark too, so reopening it asks again.
	assert w.steps().map(it.completed) == [false, true, false]
	w.mark_complete('a', true)!
	repeated := w.set_answer('country', 'nl')!
	assert !repeated
	removed := w.clear_answer('zip')!
	assert !removed
	assert w.steps()[0].completed
	unrelated := w.set_answer('unrelated', 'x')!
	assert unrelated
	assert w.steps()[0].completed
	cleared := w.clear_answer('country')!
	assert cleared
	assert w.steps().map(it.completed) == [false, true, false]
	assert w.steps()[2].active
	w.mark_complete('b', false)!
	assert !w.steps()[1].completed
}

fn test_closed_step_keeps_completion() {
	mut w := optional(['a'])!
	w.add_step(id: 'b', conditions: when('skip', .absent, ''))!
	w.mark_complete('b', true)!
	w.set_answer('skip', '1')!
	closed := w.steps()[1]
	assert !closed.active
	assert closed.completed
	w.clear_answer('skip')!
	reopened := w.steps()[1]
	assert reopened.active
	assert reopened.completed
}

fn test_current_step_relocation() {
	mut w := flow([
		StepSpec{
			id:         'a'
			conditions: when('a', .neq, 'off')
		},
		StepSpec{
			id:         'b'
			conditions: when('b', .neq, 'off')
		},
		StepSpec{
			id:         'c'
			conditions: when('c', .neq, 'off')
		},
	])!
	w.mark_complete('a', true)!
	w.next()!
	w.set_answer('b', 'off')!
	assert current(w) == 'c'
	assert w.steps()[2].visited
	w.set_answer('c', 'off')!
	assert current(w) == 'a'
	w.set_answer('a', 'off')!
	assert w.progress() == Progress{}
	if _ := w.next() {
		assert false
	}
	if _ := w.back() {
		assert false
	}
	if _ := w.submit() {
		assert false
	}
	w.clear_answer('c')!
	assert current(w) == 'c'
	w.clear_answer('a')!
	assert current(w) == 'c'
}

fn test_next_gates() {
	mut w := flow([StepSpec{ id: 'a' }, StepSpec{
		id:       'b'
		required: false
	}, StepSpec{
		id: 'c'
	}])!
	before := snapshot(w)
	if _ := w.next() {
		assert false
	}
	assert snapshot(w) == before
	w.mark_complete('a', true)!
	second := w.next()!
	assert second == 'b'
	third := w.next()!
	assert third == 'c'
	w.mark_complete('c', true)!
	if _ := w.next() {
		assert false
	} else {
		assert err.msg() == 'wizard: already on the last active step'
	}
	assert current(w) == 'c'
	mut empty := new()!
	if _ := empty.next() {
		assert false
	}
}

fn test_back_skips_inactive_entries() {
	mut w := flow([
		StepSpec{
			id:       'a'
			required: false
		},
		StepSpec{
			id:         'b'
			required:   false
			conditions: when('skip', .absent, '')
		},
		StepSpec{
			id:       'c'
			required: false
		},
	])!
	if _ := w.back() {
		assert false
	}
	w.next()!
	w.next()!
	w.set_answer('skip', '1')!
	earlier := w.back()!
	assert earlier == 'a'
	assert w.history.len == 0
	if _ := w.back() {
		assert false
	}
	w.clear_answer('skip')!
	w.next()!
	assert current(w) == 'b'
	w.set_answer('skip', '1')!
	assert current(w) == 'c'
	w.jump_to('a')!
	later := w.back()!
	assert later == 'c'
	origin := w.back()!
	assert origin == 'a'
}

fn test_back_passes_over_the_current_entry() {
	mut w := optional(['a', 'b'])!
	w.add_step(id: 'c', required: false, conditions: when('skip', .absent, ''))!
	w.next()!
	w.next()!
	assert current(w) == 'c'
	// Falling back to "b" leaves the current step on top of the trail.
	w.set_answer('skip', '1')!
	assert current(w) == 'b'
	assert w.history == [0, 1]
	reached := w.back()!
	assert reached == 'a'
	assert w.history.len == 0

	mut one := optional(['a'])!
	one.add_step(id: 'b', required: false, conditions: when('skip', .absent, ''))!
	one.next()!
	one.set_answer('skip', '1')!
	assert current(one) == 'a'
	assert one.history == [0]
	before := snapshot(one)
	if _ := one.back() {
		assert false
	}
	assert snapshot(one) == before
}

fn test_refused_back_keeps_trail() {
	mut w := flow([
		StepSpec{
			id:         'a'
			required:   false
			conditions: when('hide', .absent, '')
		},
		StepSpec{
			id:       'b'
			required: false
		},
	])!
	w.next()!
	w.set_answer('hide', '1')!
	before := snapshot(w)
	if _ := w.back() {
		assert false
	}
	assert snapshot(w) == before
	w.clear_answer('hide')!
	reached := w.back()!
	assert reached == 'a'
}

fn test_history_is_bounded() {
	mut w := optional(['a', 'b'])!
	for _ in 0 .. 400 {
		w.jump_to('b')!
		w.jump_to('a')!
	}
	assert w.history.len == max_steps_limit
	w.jump_to('a')!
	assert w.history.len == max_steps_limit
	reached := w.back()!
	assert reached == 'b'
	assert w.history.len == max_steps_limit - 1
}

fn test_jump_to_gating() {
	mut w := flow([
		StepSpec{
			id: 'a'
		},
		StepSpec{
			id:       'b'
			required: false
		},
		StepSpec{
			id:         'gate'
			conditions: when('gate', .present, '')
		},
		StepSpec{
			id: 'c'
		},
		StepSpec{
			id: 'd'
		},
	])!
	if _ := w.jump_to('b') {
		assert false
	}
	if _ := w.jump_to('d') {
		assert false
	}
	w.mark_complete('d', true)!
	w.jump_to('d')!
	assert current(w) == 'd'
	assert w.history == [0]
	w.jump_to('a')!
	w.mark_complete('a', true)!
	// An optional gap never blocks, and a closed required step is not a gate.
	w.jump_to('c')!
	w.set_answer('gate', '1')!
	w.jump_to('c')!
	w.mark_complete('a', false)!
	// Visited steps stay reachable, while unvisited ones are gated again.
	if _ := w.jump_to('b') {
		assert false
	}
	w.jump_to('a')!
	w.jump_to('c')!
	assert current(w) == 'c'
	w.mark_complete('d', false)!
	w.jump_to('d')!
	assert current(w) == 'd'
}

fn test_submit_locks_until_reopen() {
	mut w := flow([StepSpec{ id: 'a' }, StepSpec{
		id:       'b'
		required: false
	}])!
	if _ := w.submit() {
		assert false
	}
	early := w.reopen()!
	assert !early
	w.set_answer('k', 'v')!
	w.mark_complete('a', true)!
	w.next()!
	assert w.progress().can_submit
	w.submit()!
	assert w.progress() == Progress{'b', 1, 2, 1, 0, false, true}
	before := snapshot(w)
	assert refusals(mut w) == 8
	assert snapshot(w) == before
	assert w.answer('k') or { '' } == 'v'
	lifted := w.reopen()!
	assert lifted
	again := w.reopen()!
	assert !again
	assert w.progress().can_submit
	reached := w.back()!
	assert reached == 'a'
}

fn test_submit_needs_an_active_step() {
	mut w := new()!
	if _ := w.submit() {
		assert false
	}
	w.add_step(id: 'a', required: false)!
	w.submit()!
	assert w.progress().submitted
}

fn test_answers_are_sorted_by_bytes() {
	mut w := new()!
	for key in ['b', '\u00e9', 'a', 'B', 'aa', '\U0001F600', '\uffff'] {
		w.set_answer(key, 'v ${key}')!
	}
	assert w.answers().map(it.key) == ['B', 'a', 'aa', 'b', '\u00e9', '\uffff', '\U0001F600']
	assert w.answer('aa') or { '' } == 'v aa'
	if _ := w.answer('missing') {
		assert false
	}
	if _ := w.answer('') {
		assert false
	}
	w.set_answer('empty', '')!
	assert w.answer('empty') or { 'none' } == ''
}

fn test_caller_slices_are_isolated() {
	mut conditions := when('k', .absent, '')
	mut depends := ['k']
	mut w := new()!
	w.add_step(id: 'a', conditions: conditions, depends_on: depends)!
	conditions[0] = Condition{'k', .present, ''}
	depends[0] = 'other'
	assert w.steps()[0].active
	w.mark_complete('a', true)!
	w.set_answer('j', '1')!
	mut steps := w.steps()
	steps[0] = StepState{}
	mut active := w.active_steps()
	active.clear()
	mut answers := w.answers()
	answers[0] = Answer{'x', 'y'}
	assert w.steps()[0].id == 'a'
	assert w.active_steps().len == 1
	assert w.answers() == [Answer{'j', '1'}]
	w.set_answer('k', '1')!
	assert !w.steps()[0].completed
}

fn mutate(mut w Wizard, op int) ! {
	match op {
		0 { w.add_step(id: 'extra')! }
		1 { w.set_answer('k', 'changed')! }
		2 { w.clear_answer('k')! }
		3 { w.mark_complete('b', false)! }
		4 { w.next()! }
		5 { w.back()! }
		6 { w.jump_to('a')! }
		7 { w.submit()! }
		else { w.reopen()! }
	}
}

fn test_copy_isolation_across_every_mutator() {
	mut base := flow([StepSpec{ id: 'a' }, StepSpec{
		id:         'b'
		depends_on: ['k']
	}, StepSpec{
		id:       'c'
		required: false
	}])!
	base.set_answer('j', '1')!
	base.set_answer('k', '1')!
	base.mark_complete('a', true)!
	base.mark_complete('b', true)!
	base.next()!
	for op in 0 .. 9 {
		mut original := base
		if op == 8 {
			original.submit()!
		}
		mut copy := original
		before := snapshot(original)
		mutate(mut copy, op)!
		assert snapshot(copy) != before
		assert snapshot(original) == before
		changed := snapshot(copy)
		mutate(mut original, op)!
		assert snapshot(original) == changed
		assert snapshot(copy) == changed
	}
}

fn test_copies_never_share_appended_capacity() {
	mut a := new()!
	for i in 0 .. 5 {
		a.add_step(id: 's${i}', required: false)!
		a.set_answer('k${i}', 'v')!
		a.mark_complete('s${i}', i % 2 == 0)!
		if i > 0 {
			a.next()!
		}
	}
	mut b := a
	a.add_step(id: 'left')!
	b.add_step(id: 'right')!
	a.set_answer('z', 'left')!
	b.set_answer('z', 'right')!
	a.jump_to('s0')!
	b.jump_to('s1')!
	a.mark_complete('s1', true)!
	b.mark_complete('s3', true)!
	assert a.steps()[5].id == 'left'
	assert b.steps()[5].id == 'right'
	assert a.answer('z') or { '' } == 'left'
	assert b.answer('z') or { '' } == 'right'
	assert current(a) == 's0'
	assert current(b) == 's1'
	assert a.steps()[1].completed
	assert !a.steps()[3].completed
	assert !b.steps()[1].completed
	assert b.steps()[3].completed
}

fn assert_fails_closed(w Wizard) {
	mut m := w
	assert refusals(mut m) == 8
	if _ := m.reopen() {
		assert false
	}
	assert m.progress() == Progress{}
	assert m.steps() == []
	assert m.active_steps() == []
	assert m.answers() == []
	if _ := m.answer('k') {
		assert false
	}
}

fn test_zero_value_fails_closed() {
	assert_fails_closed(Wizard{})
}

fn test_json_decoded_value_fails_closed() {
	assert_fails_closed(json2.decode[Wizard]('{}')!)
	forged := '{"initialized":true,"limits":{"max_steps":5,"max_answers":5},"specs":[{"id":"a"}],"done":[0],"seen":[0],"entries":[{"key":"k","value":"v"}],"history":[0],"current":0,"submitted":true}'
	assert_fails_closed(json2.decode[Wizard](forged)!)
}

fn encode(cp u32) string {
	if cp < 0x80 {
		return [u8(cp)].bytestr()
	}
	if cp < 0x800 {
		return [u8(0xc0 | (cp >> 6)), u8(0x80 | (cp & 0x3f))].bytestr()
	}
	if cp < 0x10000 {
		return [u8(0xe0 | (cp >> 12)), u8(0x80 | ((cp >> 6) & 0x3f)), u8(0x80 | (cp & 0x3f))].bytestr()
	}
	return [u8(0xf0 | (cp >> 18)), u8(0x80 | ((cp >> 12) & 0x3f)), u8(0x80 | ((cp >> 6) & 0x3f)),
		u8(0x80 | (cp & 0x3f))].bytestr()
}

fn accepts(s string, is_id bool) bool {
	check_text(s, is_id) or { return false }
	return true
}

const bidi = [u32(0x061c), 0x200e, 0x200f, 0x202a, 0x202b, 0x202c, 0x202d, 0x202e, 0x2066, 0x2067,
	0x2068, 0x2069]!

const blanks = [u32(0x09), 0x0a, 0x0b, 0x0c, 0x0d, 0x20, 0x85, 0xa0, 0x1680, 0x2000, 0x2001, 0x2002,
	0x2003, 0x2004, 0x2005, 0x2006, 0x2007, 0x2008, 0x2009, 0x200a, 0x2028, 0x2029, 0x202f, 0x205f,
	0x3000]!

fn text_allows(cp u32) bool {
	control := cp < 0x20 || (cp >= 0x7f && cp <= 0x9f)
	surrogate := cp >= 0xd800 && cp <= 0xdfff
	return !control && !surrogate && cp != 0x2028 && cp != 0x2029 && cp !in bidi
}

fn test_every_code_point() {
	assert bidi.len == 12
	assert blanks.len == 25
	mut wrong := 0
	for n in 0 .. 0x110000 {
		cp := u32(n)
		s := 'a' + encode(cp) + 'z'
		allowed := text_allows(cp)
		if accepts(s, false) != allowed || accepts(s, true) != (allowed && cp !in blanks) {
			wrong++
		}
	}
	assert wrong == 0
}

fn test_every_one_and_two_byte_string() {
	mut wrong := 0
	for a in 0 .. 256 {
		one := [u8(a)].bytestr()
		if accepts(one, false) != (a >= 0x20 && a < 0x7f) {
			wrong++
		}
		for b in 0 .. 256 {
			mut valid := a >= 0x20 && a < 0x7f && b >= 0x20 && b < 0x7f
			if a >= 0xc2 && a <= 0xdf && b >= 0x80 && b <= 0xbf {
				valid = text_allows(u32((a & 0x1f) << 6 | (b & 0x3f)))
			}
			if accepts([u8(a), u8(b)].bytestr(), false) != valid {
				wrong++
			}
		}
	}
	assert wrong == 0
}

fn test_malformed_utf8() {
	for bytes in [
		// Overlong forms.
		[u8(0xc0), 0xaf],
		[u8(0xc1), 0xbf],
		[u8(0xe0), 0x80, 0xaf],
		[u8(0xe0), 0x9f, 0xbf],
		[u8(0xf0), 0x80, 0x80, 0xaf],
		[u8(0xf0), 0x8f, 0xbf, 0xbf],
		// Surrogates and values beyond U+10FFFF.
		[u8(0xed), 0xa0, 0x80],
		[u8(0xed), 0xbf, 0xbf],
		[u8(0xf4), 0x90, 0x80, 0x80],
		[u8(0xf5), 0x80, 0x80, 0x80],
		[u8(0xf8), 0x88, 0x80, 0x80, 0x80],
		[u8(0xff)],
		// Truncated tails and stray continuations.
		[u8(0xc3)],
		[u8(0xe2), 0x82],
		[u8(0xf0), 0x9f, 0x98],
		[u8(0xe2), 0x41, 0x41],
		[u8(0xf0), 0x9f, 0x41, 0x80],
		[u8(0x80)],
		[u8(0xc3), 0xa9, 0xa9],
	] {
		s := bytes.bytestr()
		assert !accepts(s, false)
		assert !accepts(s, true)
		assert !accepts('ok' + s, false)
		assert !accepts(s + 'ok', false)
	}
}

fn test_every_input_position_is_checked() {
	mut forbidden := [u32(0), 0x1f, 0x7f, 0x80, 0x9f, 0x2028, 0x2029]
	for cp in bidi {
		forbidden << cp
	}
	mut w := flow([StepSpec{ id: 'a' }])!
	for cp in forbidden {
		bad := 'x' + encode(cp)
		assert rejects_step(mut w, StepSpec{ id: bad })
		assert rejects_step(mut w, StepSpec{ id: 'b', title: bad })
		assert rejects_step(mut w, StepSpec{ id: 'b', conditions: when(bad, .present, '') })
		assert rejects_step(mut w, StepSpec{ id: 'b', conditions: when('k', .eq, bad) })
		assert rejects_step(mut w, StepSpec{ id: 'b', depends_on: [bad] })
		if _ := w.set_answer(bad, 'v') {
			assert false
		}
		if _ := w.set_answer('k', bad) {
			assert false
		}
		if _ := w.clear_answer(bad) {
			assert false
		}
	}
	for cp in blanks {
		bad := 'x' + encode(cp)
		assert rejects_step(mut w, StepSpec{ id: bad })
		assert rejects_step(mut w, StepSpec{ id: 'b', conditions: when(bad, .absent, '') })
		assert rejects_step(mut w, StepSpec{ id: 'b', depends_on: [bad] })
		if _ := w.set_answer(bad, 'v') {
			assert false
		}
	}
	accepted := w.set_answer('k', 'two words\u00a0and\u3000more')!
	assert accepted
	w.add_step(id: 'b', title: 'Spaced title')!
}

fn test_errors_never_echo_input() {
	secret := 'hunter2 secret'
	mut w := flow([StepSpec{ id: 'a' }])!
	mut messages := []string{}
	w.add_step(id: secret) or { messages << err.msg() }
	if _ := w.set_answer(secret, 'v') {
	} else {
		messages << err.msg()
	}
	if _ := w.set_answer('k', secret + '\n') {
	} else {
		messages << err.msg()
	}
	if _ := w.clear_answer(secret) {
	} else {
		messages << err.msg()
	}
	w.mark_complete(secret, true) or { messages << err.msg() }
	w.jump_to(secret) or { messages << err.msg() }
	assert messages.len == 6
	for message in messages {
		assert message.starts_with('wizard: ')
		assert !message.contains('hunter2')
	}
}

fn test_unnamed_condition_operator() {
	mut w := new()!
	for raw in [-1, 5, 42] {
		bad := [raw]
		op := unsafe { CondOp(bad[0]) }
		assert rejects_step(mut w, StepSpec{ id: 'a', conditions: when('k', op, '') })
		assert rejects_step(mut w, StepSpec{ id: 'a', conditions: when('', op, '') })
	}
	assert w.steps() == []
}

fn test_readme_example() {
	mut w := new()!
	w.add_step(id: 'plan', title: 'Choose a plan', depends_on: ['plan'])!
	team := [Condition{'plan', .eq, 'team'}]
	w.add_step(id: 'team', title: 'Name your team', conditions: team)!
	w.add_step(id: 'confirm', title: 'Confirm', depends_on: ['plan'])!
	w.set_answer('plan', 'team')!
	w.mark_complete('plan', true)!
	step := w.next()!
	assert step == 'team'
	w.set_answer('plan', 'solo')! // closes "team" and reopens "plan"
	assert w.progress().current_id == 'confirm'
	w.mark_complete('plan', true)!
	w.mark_complete('confirm', true)!
	w.submit()!
}

// The oracle below is a deliberately naive second implementation keyed by ids.
struct Rng {
mut:
	state u64
}

fn (mut r Rng) below(n int) int {
	r.state ^= r.state << 13
	r.state ^= r.state >> 7
	r.state ^= r.state << 17
	return int(r.state % u64(n))
}

struct ModelStep {
	spec StepSpec
mut:
	done bool
	seen bool
}

struct Model {
mut:
	steps     []ModelStep
	answers   map[string]string
	current   string
	trail     []string
	submitted bool
}

fn (m Model) find(id string) int {
	for i, step in m.steps {
		if step.spec.id == id {
			return i
		}
	}
	return -1
}

fn (m Model) active(i int) bool {
	for c in m.steps[i].spec.conditions {
		has := c.key in m.answers
		same := has && m.answers[c.key] == c.value
		ok := match c.op {
			.always { true }
			.eq { same }
			.neq { !same }
			.present { has }
			.absent { !has }
		}
		if !ok {
			return false
		}
	}
	return true
}

fn (m Model) open() []int {
	mut out := []int{}
	for i in 0 .. m.steps.len {
		if m.active(i) {
			out << i
		}
	}
	return out
}

fn (mut m Model) enter(i int) {
	m.current = m.steps[i].spec.id
	m.steps[i].seen = true
}

fn (mut m Model) push() {
	m.trail << m.current
	if m.trail.len > max_steps_limit {
		m.trail.delete(0)
	}
}

fn (mut m Model) relocate() {
	at := m.find(m.current)
	open := m.open()
	if at in open {
		return
	}
	m.current = ''
	for i in open {
		if i > at {
			m.enter(i)
			return
		}
	}
	if open.len > 0 {
		m.enter(open.last())
	}
}

fn (mut m Model) changed(key string) {
	for mut step in m.steps {
		if key in step.spec.depends_on {
			step.done = false
		}
	}
	m.relocate()
}

fn (m Model) states() []StepState {
	mut out := []StepState{}
	for i, step in m.steps {
		out << StepState{step.spec.id, step.spec.title, step.spec.required, m.active(i), step.done, step.seen}
	}
	return out
}

fn (m Model) progress() Progress {
	mut index := 0
	mut completed := 0
	mut remaining := 0
	open := m.open()
	for n, i in open {
		if m.steps[i].spec.id == m.current {
			index = n
		}
		if m.steps[i].done {
			completed++
		} else if m.steps[i].spec.required {
			remaining++
		}
	}
	ready := !m.submitted && open.len > 0 && remaining == 0
	return Progress{m.current, index, open.len, completed, remaining, ready, m.submitted}
}

// apply returns whether the operation must succeed.
fn (mut m Model) apply(op int, id string, key string, value string, flag bool, spec StepSpec) bool {
	if op == 8 {
		m.submitted = false
		return true
	}
	if m.submitted {
		return false
	}
	match op {
		0 {
			if m.steps.len >= 6 || m.find(spec.id) >= 0 {
				return false
			}
			m.steps << ModelStep{
				spec: spec
			}
			m.relocate()
		}
		1 {
			if key.contains(' ') || (key !in m.answers && m.answers.len >= 3) {
				return false
			}
			if key !in m.answers || m.answers[key] != value {
				m.answers[key] = value
				m.changed(key)
			}
		}
		2 {
			if key.contains(' ') {
				return false
			}
			if key in m.answers {
				m.answers.delete(key)
				m.changed(key)
			}
		}
		3 {
			i := m.find(id)
			if i < 0 || !m.active(i) {
				return false
			}
			m.steps[i].done = flag
		}
		4 {
			at := m.find(m.current)
			if at < 0 || (m.steps[at].spec.required && !m.steps[at].done) {
				return false
			}
			later := m.open().filter(it > at)
			if later.len == 0 {
				return false
			}
			m.push()
			m.enter(later[0])
		}
		5 {
			for n := m.trail.len - 1; n >= 0; n-- {
				i := m.find(m.trail[n])
				if m.trail[n] != m.current && m.active(i) {
					m.trail = m.trail[..n].clone()
					m.enter(i)
					return true
				}
			}
			return false
		}
		6 {
			target := m.find(id)
			if target < 0 || !m.active(target) {
				return false
			}
			if !m.steps[target].seen && !m.steps[target].done {
				for i in m.open() {
					if i < target && m.steps[i].spec.required && !m.steps[i].done {
						return false
					}
				}
			}
			if id != m.current {
				m.push()
				m.enter(target)
			}
		}
		else {
			open := m.open()
			if open.len == 0 || open.any(m.steps[it].spec.required && !m.steps[it].done) {
				return false
			}
			m.submitted = true
		}
	}
	return true
}

fn random_spec(mut r Rng, id string) StepSpec {
	keys := ['k0', 'k1', 'k2', 'k3']
	values := ['', 'x']
	ops := [CondOp.eq, .neq, .present, .absent]
	mut conditions := []Condition{}
	count := [0, 0, 0, 1, 1, 2][r.below(6)]
	for _ in 0 .. count {
		op := ops[r.below(ops.len)]
		mut value := ''
		if op in [.eq, .neq] {
			value = values[r.below(values.len)]
		}
		conditions << Condition{keys[r.below(keys.len)], op, value}
	}
	mut depends := []string{}
	if r.below(3) == 0 {
		depends << keys[r.below(keys.len)]
	}
	return StepSpec{
		id:         id
		title:      'Title ${id}'
		required:   r.below(3) > 0
		conditions: conditions
		depends_on: depends
	}
}

fn apply_real(mut w Wizard, op int, id string, key string, value string, flag bool, spec StepSpec) ! {
	match op {
		0 { w.add_step(spec)! }
		1 { w.set_answer(key, value)! }
		2 { w.clear_answer(key)! }
		3 { w.mark_complete(id, flag)! }
		4 { w.next()! }
		5 { w.back()! }
		6 { w.jump_to(id)! }
		7 { w.submit()! }
		else { w.reopen()! }
	}
}

fn test_random_state_machine_oracle() {
	mut r := Rng{0x9e3779b97f4a7c15}
	mut w := new(max_steps: 6, max_answers: 3)!
	mut m := Model{}
	mut passed := []int{len: 9}
	mut failed := []int{len: 9}
	// Weights favor completing and moving, so flows get deep enough to submit.
	weighted := [0, 0, 1, 1, 1, 2, 3, 3, 3, 3, 3, 3, 4, 4, 4, 5, 5, 6, 6, 7, 7, 8]
	names := ['a', 'b', 'c', 'd', 'e', 'f', 'g']
	keys := ['k0', 'k1', 'k2', 'k3', 'not valid']
	values := ['', 'x', 'y']
	for turn in 0 .. 6000 {
		if r.below(120) == 0 {
			w = new(max_steps: 6, max_answers: 3)!
			m = Model{}
		}
		mut op := weighted[r.below(weighted.len)]
		if m.steps.len < 3 && turn % 2 == 0 {
			op = 0
		}
		id := names[r.below(names.len)]
		key := keys[r.below(keys.len)]
		value := values[r.below(values.len)]
		flag := r.below(5) > 0
		spec := random_spec(mut r, id)
		before := w
		frozen := snapshot(before)
		expected := m.apply(op, id, key, value, flag, spec)
		mut ok := true
		apply_real(mut w, op, id, key, value, flag, spec) or { ok = false }
		assert ok == expected, 'turn ${turn} op ${op}'
		if ok {
			passed[op]++
		} else {
			failed[op]++
			assert snapshot(w) == frozen, 'turn ${turn}: refusal changed state'
		}
		assert snapshot(before) == frozen, 'turn ${turn}: copy was aliased'
		assert w.steps() == m.states(), 'turn ${turn} op ${op}'
		assert w.progress() == m.progress(), 'turn ${turn} op ${op}'
		mut sorted := m.answers.keys()
		sorted.sort()
		mut answers := []Answer{}
		for name in sorted {
			answers << Answer{name, m.answers[name]}
		}
		assert w.answers() == answers, 'turn ${turn} op ${op}'
		mut trail := []string{}
		for i in w.history {
			trail << w.specs[i].id
		}
		assert trail == m.trail, 'turn ${turn} op ${op}'
	}
	// Guard against a vacuous run: every operation must have been exercised.
	for op in 0 .. 9 {
		assert passed[op] > 20, 'op ${op} passed ${passed}'
	}
	for op in 0 .. 8 {
		assert failed[op] > 20, 'op ${op} failed ${failed}'
	}
}

fn test_copies_never_share_history_capacity() {
	mut a := new()!
	for i in 0 .. 5 {
		a.add_step(id: 's${i}', required: false)!
	}
	a.add_step(id: 'last', required: false, conditions: when('k', .absent, ''))!
	for _ in 0 .. 5 {
		a.next()!
	}
	mut b := a
	a.set_answer('k', '1')! // closes "last", so the cursor falls back to s4
	a.jump_to('s0')!
	b.jump_to('s0')!
	assert a.history == [0, 1, 2, 3, 4, 4]
	assert b.history == [0, 1, 2, 3, 4, 5]
	b.back()!
	assert a.history == [0, 1, 2, 3, 4, 4]
	assert current(a) == 's0'
	assert current(b) == 'last'
}
