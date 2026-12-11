module validate

fn check_email(values map[string]string) string {
	email := values['email']
	if email == '' { return 'Email is required' }
	return if email.contains('@') { '' } else { 'Email needs an @' }
}

fn check_password(values map[string]string) string {
	return if values['password'].len < 8 { 'Use at least 8 characters' } else { '' }
}

fn check_confirm(values map[string]string) string {
	return if values['confirm'] == values['password'] { '' } else { 'Passwords do not match' }
}

fn accept(_ map[string]string) string {
	return ''
}

fn refuse_left(_ map[string]string) string {
	return 'left'
}

fn refuse_right(_ map[string]string) string {
	return 'right'
}

// list_inputs reports the exact fields a rule was given.
fn list_inputs(values map[string]string) string {
	return values.keys().join(',')
}

// echo_value turns the value into the message, so a test can produce any message.
fn echo_value(values map[string]string) string {
	return values['echo']
}

fn signup(policy RevealPolicy) !Form {
	mut f := new_form(policy: policy)
	for id in ['email', 'password', 'confirm', 'notes'] { f.register_field(id, '')! }
	f.add_rule(id: 'email', target_field: 'email', check: check_email)!
	f.add_rule(id: 'password', target_field: 'password', check: check_password)!
	f.add_rule(
		id:           'match'
		target_field: 'confirm'
		depends_on:   ['password', 'confirm', 'password']
		check:        check_confirm
	)!
	return f
}

fn due(f Form, id string) string {
	state := f.field_state(id) or { return 'no such field' }
	return state.due_error
}

fn shown(f Form, id string) string {
	state := f.field_state(id) or { return 'no such field' }
	return state.shown_error
}

fn evals(f Form, id string) u64 {
	state := f.field_state(id) or { return 999 }
	return state.eval_count
}

// The *_error helpers return the refusal message, or '' when the call succeeded.
fn register_error(mut f Form, id string) string {
	f.register_field(id, 'x') or { return err.msg() }
	return ''
}

fn rule_error(mut f Form, rule RuleSpec) string {
	f.add_rule(rule) or { return err.msg() }
	return ''
}

fn set_error(mut f Form, id string, value string) string {
	f.set_value(id, value) or { return err.msg() }
	return ''
}

fn blur_error(mut f Form, id string) string {
	f.blur(id) or { return err.msg() }
	return ''
}

fn submit_error(mut f Form) string {
	f.submit() or { return err.msg() }
	return ''
}

fn reset_error(mut f Form) string {
	f.reset_to_initial() or { return err.msg() }
	return ''
}

fn state_error(f Form, id string) string {
	f.field_state(id) or { return err.msg() }
	return ''
}

fn test_default_policy_rewards_early_and_punishes_late() {
	mut f := new_form()
	f.register_field('email', '')!
	f.add_rule(id: 'email', target_field: 'email', check: check_email)!

	// Typing an unfinished value is tracked but not shown.
	f.set_value('email', 'a')!
	typing := f.field_state('email')!
	assert typing.value == 'a' && typing.dirty && !typing.touched
	assert typing.due_error == 'Email needs an @' && typing.shown_error == ''

	f.blur('email')!
	assert shown(f, 'email') == 'Email needs an @'
	assert f.field_state('email')!.touched

	// A shown error changes with the value and clears on the edit that fixes it.
	f.set_value('email', '')!
	assert shown(f, 'email') == 'Email is required'
	f.set_value('email', 'a@b')!
	assert due(f, 'email') == '' && shown(f, 'email') == ''

	// Breaking a fixed field again stays quiet until the next blur, although it is touched.
	f.set_value('email', 'ab')!
	assert due(f, 'email') == 'Email needs an @' && shown(f, 'email') == ''
	f.blur('email')!
	assert shown(f, 'email') == 'Email needs an @'

	// Leaving a required field without typing evaluates and reveals it, once.
	mut skipped := signup(.on_blur_or_submit)!
	assert evals(skipped, 'email') == 0
	skipped.blur('email')!
	assert shown(skipped, 'email') == 'Email is required' && evals(skipped, 'email') == 1
	assert shown(skipped, 'password') == '' && evals(skipped, 'password') == 0
	skipped.blur('email')!
	assert evals(skipped, 'email') == 1
}

fn test_submit_and_edit_policies() {
	mut late := signup(.on_submit)!
	late.set_value('email', 'a')!
	late.blur('email')!
	assert due(late, 'email') == 'Email needs an @' && shown(late, 'email') == ''
	assert late.field_state('email')!.touched
	late.submit()!
	assert shown(late, 'email') == 'Email needs an @'
	late.set_value('email', 'a@b')!
	assert shown(late, 'email') == ''
	late.set_value('email', 'ab')!
	late.blur('email')!
	assert shown(late, 'email') == ''

	mut live := signup(.on_edit)!
	live.set_value('email', 'a')!
	assert shown(live, 'email') == 'Email needs an @'

	// Editing the password must not flag a confirmation the user has not reached.
	live.set_value('password', 'longenough')!
	assert due(live, 'confirm') == 'Passwords do not match' && shown(live, 'confirm') == ''
	live.set_value('confirm', 'longenough')!
	assert shown(live, 'confirm') == ''
	live.set_value('password', 'longenough2')!
	assert shown(live, 'confirm') == 'Passwords do not match'

	// on_edit also reveals on blur, and a blurred dependent counts as reached.
	mut tabbed := signup(.on_edit)!
	tabbed.blur('confirm')!
	assert shown(tabbed, 'confirm') == ''
	tabbed.set_value('password', 'longenough')!
	assert shown(tabbed, 'confirm') == 'Passwords do not match'
	tabbed.blur('email')!
	assert shown(tabbed, 'email') == 'Email is required'

	// An edited dependent stays reached when its value returns to the initial one.
	mut reverted := signup(.on_edit)!
	reverted.set_value('confirm', 'x')!
	reverted.set_value('confirm', '')!
	assert !reverted.field_state('confirm')!.dirty && shown(reverted, 'confirm') == ''
	reverted.set_value('password', 'longenough')!
	assert due(reverted, 'confirm') == 'Passwords do not match'
	assert shown(reverted, 'confirm') == 'Passwords do not match'

	// A reset forgets the edit, so the dependent counts as not reached again.
	reverted.reset_to_initial()!
	reverted.set_value('password', 'longenough')!
	assert due(reverted, 'confirm') == 'Passwords do not match' && shown(reverted, 'confirm') == ''
}

fn test_edits_evaluate_only_affected_fields() {
	mut f := signup(.on_blur_or_submit)!
	assert f.rules[2].deps == [2, 1]
	assert f.set_value('email', 'a@b')! == ['email']
	assert f.set_value('password', 'longenough')! == ['password', 'confirm']
	assert f.set_value('confirm', 'longenough')! == ['confirm']
	assert f.set_value('notes', 'hi')! == ['notes']
	assert evals(f, 'email') == 1 && evals(f, 'password') == 1
	assert evals(f, 'confirm') == 2 && evals(f, 'notes') == 1

	// Setting the current value again is not an edit.
	assert f.set_value('password', 'longenough')!.len == 0
	assert evals(f, 'password') == 1 && evals(f, 'confirm') == 2

	// A dependent error already on screen follows edits to the other field.
	f.set_value('confirm', 'other')!
	f.blur('confirm')!
	assert shown(f, 'confirm') == 'Passwords do not match'
	assert f.set_value('password', 'other')! == ['password', 'confirm']
	assert shown(f, 'confirm') == ''

	// Submit reuses results that are still current.
	assert !f.submit()!.valid
	assert evals(f, 'email') == 1 && evals(f, 'password') == 2
	assert evals(f, 'confirm') == 4 && evals(f, 'notes') == 1

	// A rule sees its target and declared dependencies, and nothing else.
	mut seen := new_form()
	for id in ['a', 'b', 'c', 'd'] { seen.register_field(id, '')! }
	seen.add_rule(id: 'seen', target_field: 'c', depends_on: ['a'], check: list_inputs)!
	assert seen.set_value('b', '1')! == ['b']
	assert seen.set_value('a', '1')! == ['a', 'c']
	assert due(seen, 'c') == 'c,a' && due(seen, 'a') == ''

	// Rules run in the order they were added, and a late rule makes its target stale again.
	mut order := new_form()
	order.register_field('a', '')!
	order.add_rule(id: 'ok', target_field: 'a', check: accept)!
	order.blur('a')!
	assert shown(order, 'a') == '' && order.is_valid()
	order.add_rule(id: 'left', target_field: 'a', check: refuse_left)!
	order.add_rule(id: 'right', target_field: 'a', check: refuse_right)!
	assert !order.is_valid() && evals(order, 'a') == 1
	order.blur('a')!
	assert shown(order, 'a') == 'left' && evals(order, 'a') == 2
}

fn test_submit_reset_and_queries() {
	ids := ['email', 'password', 'confirm', 'notes']
	mut f := signup(.on_blur_or_submit)!
	assert f.field_count() == 4 && !f.is_dirty()
	// is_valid checks stale fields without recording an evaluation.
	assert !f.is_valid() && evals(f, 'email') == 0

	first := f.submit()!
	assert !first.valid && first.first_invalid_id == 'email' && first.errors.len == 2
	assert first.errors['email'] == 'Email is required'
	assert first.errors['password'] == 'Use at least 8 characters'
	assert shown(f, 'email') == 'Email is required'
	assert shown(f, 'password') == 'Use at least 8 characters'
	for id in ids {
		assert f.field_state(id)!.touched && evals(f, id) == 1
	}

	// Changing a copy of the returned errors leaves the form alone.
	mut errors := first.errors.clone()
	errors.delete('email')
	assert f.submit()!.errors.len == 2 && due(f, 'email') == 'Email is required'

	f.set_value('email', 'a@b')!
	f.set_value('password', 'longenough')!
	assert f.submit()!.first_invalid_id == 'confirm'
	f.set_value('confirm', 'longenough')!
	assert f.is_valid() && f.is_dirty()
	done := f.submit()!
	assert done.valid && done.first_invalid_id == '' && done.errors.len == 0

	f.reset_to_initial()!
	assert !f.is_dirty() && !f.is_valid() && f.field_count() == 4
	for id in ids {
		state := f.field_state(id)!
		assert state == FieldState{}
	}
	f.blur('email')!
	assert shown(f, 'email') == 'Email is required'

	// Values that start valid need no event, and returning to the initial value is not dirty.
	mut filled := new_form()
	filled.register_field('email', 'a@b')!
	filled.add_rule(id: 'email', target_field: 'email', check: check_email)!
	assert filled.is_valid() && evals(filled, 'email') == 0
	filled.set_value('email', 'a')!
	assert filled.is_dirty() && !filled.is_valid()
	filled.set_value('email', 'a@b')!
	assert !filled.is_dirty() && !filled.field_state('email')!.dirty && filled.is_valid()
	filled.set_value('email', 'a')!
	filled.reset_to_initial()!
	assert filled.field_state('email')!.value == 'a@b'

	mut empty := new_form()
	assert empty.is_valid() && empty.submit()!.valid
}

fn test_copies_are_independent() {
	base := signup(.on_blur_or_submit)!
	fields := base.fields.clone()

	mut edited := base
	edited.set_value('password', 'longenough')!
	assert base.fields == fields
	assert due(edited, 'confirm') == 'Passwords do not match'

	mut blurred := base
	blurred.blur('email')!
	assert base.fields == fields

	mut submitted := base
	submitted.submit()!
	assert base.fields == fields
	submitted_fields := submitted.fields.clone()

	mut restored := submitted
	restored.reset_to_initial()!
	assert submitted.fields == submitted_fields
	assert shown(submitted, 'email') == 'Email is required' && shown(restored, 'email') == ''

	// Adding a rule makes only the copy's target stale.
	mut ruled := submitted
	ruled.add_rule(id: 'left', target_field: 'notes', check: refuse_left)!
	assert submitted.fields == submitted_fields && submitted.rules.len == 3
	assert ruled.submit()!.errors['notes'] == 'left'
	assert submitted.submit()!.errors['notes'] == ''

	// Two copies appending to the same three-element array must not share its spare capacity.
	mut three := new_form()
	for id in ['a', 'b', 'c'] { three.register_field(id, '')! }
	mut left := three
	mut right := three
	left.register_field('left', 'l')!
	right.register_field('right', 'r')!
	assert three.field_count() == 3
	assert state_error(left, 'left') == '' && state_error(right, 'right') == ''
	assert state_error(left, 'right') != '' && state_error(right, 'left') != ''

	for id in ['a', 'b', 'c'] { three.add_rule(id: id, target_field: id, check: accept)! }
	mut rule_left := three
	mut rule_right := three
	rule_left.add_rule(id: 'x', target_field: 'a', check: refuse_left)!
	rule_right.add_rule(id: 'x', target_field: 'a', check: refuse_right)!
	assert rule_left.submit()!.errors['a'] == 'left'
	assert rule_right.submit()!.errors['a'] == 'right'
	assert three.submit()!.valid
}

fn test_zero_value_and_unknown_ids_fail_closed() {
	mut zero := Form{}
	assert !zero.is_valid() && !zero.is_dirty() && zero.field_count() == 0
	assert register_error(mut zero, 'a') != ''
	assert rule_error(mut zero, id: 'r', target_field: 'a', check: accept) != ''
	assert set_error(mut zero, 'a', 'b') != ''
	assert blur_error(mut zero, 'a') != ''
	assert submit_error(mut zero) != ''
	assert reset_error(mut zero) != ''
	assert state_error(zero, 'a') != ''
	assert zero.field_count() == 0

	mut f := signup(.on_blur_or_submit)!
	fields := f.fields.clone()
	mut messages := []string{}
	messages << register_error(mut f, 'email')
	messages << set_error(mut f, 'secret', 'x')
	messages << blur_error(mut f, 'secret')
	messages << state_error(f, 'secret')
	for rule in [
		RuleSpec{ id: 'email', target_field: 'email', check: accept },
		RuleSpec{ id: 'new', target_field: 'email' },
		RuleSpec{ id: 'new', target_field: '', check: accept },
		RuleSpec{ id: 'new', target_field: 'secret', check: accept },
		RuleSpec{ id: 'new', target_field: 'email', depends_on: ['secret'], check: accept },
		RuleSpec{ id: '', target_field: 'email', check: accept },
	] {
		messages << rule_error(mut f, rule)
	}
	assert messages.len == 10
	for message in messages {
		assert message.starts_with('validate: ') && !message.contains('secret')
	}
	assert f.fields == fields && f.rules.len == 3
}

fn test_bounds_accept_the_limit_and_refuse_one_more() {
	// The README documents these values, and the loops below only prove they are enforced.
	assert max_fields == 256 && max_rules == 512 && max_deps == 32 && max_errors == 16
	mut f := new_form()
	for i in 0 .. max_fields { f.register_field('f${i}', '')! }
	assert f.field_count() == max_fields
	assert register_error(mut f, 'extra') != ''
	assert f.field_count() == max_fields

	mut deps := []string{cap: max_deps + 1}
	for i in 1 .. max_deps + 1 { deps << 'f${i}' }
	f.add_rule(id: 'deps', target_field: 'f0', depends_on: deps, check: accept)!
	assert f.set_value('f${max_deps}', 'x')! == ['f0', 'f${max_deps}']
	deps << 'f${max_deps + 1}'
	assert rule_error(mut f, id: 'wide', target_field: 'f0', depends_on: deps, check: accept) != ''
	assert f.rules.len == 1

	for i in 1 .. max_errors { f.add_rule(id: 'e${i}', target_field: 'f0', check: accept)! }
	assert f.rules.len == max_errors
	assert rule_error(mut f, id: 'extra', target_field: 'f0', check: accept) != ''
	assert f.rules.len == max_errors

	for i in max_errors .. max_rules {
		target := 1 + i % (max_fields - 1)
		f.add_rule(id: 'r${i}', target_field: 'f${target}', check: accept)!
	}
	assert f.rules.len == max_rules
	assert rule_error(mut f, id: 'extra', target_field: 'f1', check: accept) != ''
	assert f.rules.len == max_rules && f.submit()!.valid
}

fn test_identifiers_refuse_white_space_controls_and_malformed_utf8() {
	mut spaces := [rune(0x20), rune(0x85), rune(0xa0), rune(0x1680), rune(0x2028), rune(0x2029),
		rune(0x202f), rune(0x205f), rune(0x3000)]
	for cp in 0x09 .. 0x0e { spaces << rune(cp) }
	for cp in 0x2000 .. 0x200b { spaces << rune(cp) }
	assert spaces.len == 25
	mut refused := spaces.clone()
	for cp in 0x01 .. 0x20 { refused << rune(cp) }
	for cp in 0x7f .. 0xa0 { refused << rune(cp) }
	// '\xf8\x90\x80\x80' would decode to U+10000 if leads above 0xf4 were not refused first.
	mut bad := ['', 'a\x00b', '\x80', '\xc0\xaf', '\xc1\xbf', '\xe0\x80\x80', '\xe0\x9f\xbf', '\xed\xa0\x80',
		'\xed\xbf\xbf', '\xf0\x80\x80\x80', '\xf0\x8f\xbf\xbf', '\xf4\x90\x80\x80', '\xf5\x80\x80\x80',
		'\xff', 'id\xc2', 'id\xe2\x82', 'id\xf0\x9f\x98', '\xc3z', '\xe2\x82z', '\xc3\xc3', '\xf8\x90\x80\x80']
	for r in refused {
		id := 'a' + r.str() + 'b'
		bad << id
	}

	mut f := new_form()
	f.register_field('ok', '')!
	for id in bad {
		message := register_error(mut f, id)
		assert message != '' && (id == '' || !message.contains(id))
		assert rule_error(mut f, id: id, target_field: 'ok', check: accept) == message
	}
	assert f.field_count() == 1 && f.rules.len == 0

	// The neighbors of every refused range stay usable.
	good := ['!', '~', '\xc2\xa1', '\xdf\xbf', '\xe0\xa0\x80', '\xe2\x80\x8b', '\xed\x9f\xbf',
		'\xee\x80\x80', '\xf0\x90\x80\x80', '\xf4\x8f\xbf\xbf', 'user.email-1']
	for id in good { f.register_field(id, '')! }
	assert f.field_count() == 1 + good.len
}

fn test_malformed_rule_messages_change_nothing() {
	mut f := new_form()
	f.register_field('echo', '')!
	f.register_field('copy', '')!
	f.add_rule(id: 'echo', target_field: 'echo', check: echo_value)!
	f.add_rule(id: 'copy', target_field: 'copy', depends_on: ['echo'], check: echo_value)!
	// Messages may hold spaces and non-ASCII text.
	f.set_value('echo', 'Plain caf\xc3\xa9\xc2\xa0message')!
	f.blur('echo')!
	assert shown(f, 'echo') == 'Plain caf\xc3\xa9\xc2\xa0message'
	fields := f.fields.clone()
	for value in ['two\nlines', 'a\rb', 'a\tb', 'a\x7fb', 'a\xc2\x85b', 'a\xe2\x80\xa8b', 'a\xe2\x80\xa9b',
		'a\xc2'] {
		message := set_error(mut f, 'echo', value)
		assert message.starts_with('validate: ') && !message.contains(value)
		assert f.fields == fields
	}

	// A message that is malformed at the initial value fails blur and submit the same way.
	mut initial := new_form()
	initial.register_field('ok', '')!
	initial.register_field('echo', 'a\nb')!
	initial.add_rule(id: 'echo', target_field: 'echo', check: echo_value)!
	before := initial.fields.clone()
	assert blur_error(mut initial, 'echo') != '' && submit_error(mut initial) != ''
	assert initial.fields == before && !initial.is_valid()
}
