module ui

struct ValidationPhaseDefault {
	phase FormValidationPhase
}

fn test_form_validation_phase_zero_value_is_commit() {
	assert ValidationPhaseDefault{}.phase == .commit
}

fn test_form_validation_state_edit_and_commit_timing() {
	mut validation := FormValidationState{}
	// Edits on an unshown field never introduce an error mid-typing.
	mut shown := validation.record_error('email', 'Enter a valid email address.', .edit)
	assert shown == ''
	assert !validation.is_shown('email')
	assert validation.shown_error('email', 'Enter a valid email address.') == ''

	// A commit reveals the error.
	shown = validation.record_error('email', 'Enter a valid email address.', .commit)
	assert shown == 'Enter a valid email address.'
	assert validation.is_shown('email')
	assert validation.shown_error('email', 'Enter a valid email address.') == 'Enter a valid email address.'

	// Subsequent edits while still invalid keep the field visible and reflect updated messages.
	shown = validation.record_error('email', 'Email is required.', .edit)
	assert shown == 'Email is required.'
	assert validation.is_shown('email')

	// An edit that makes the field valid clears the error immediately.
	shown = validation.record_error('email', '', .edit)
	assert shown == ''
	assert !validation.is_shown('email')
	assert validation.shown_error('email', 'Enter a valid email address.') == ''

	// Once cleared, typing an invalid value again waits for the next commit.
	shown = validation.record_error('email', 'Enter a valid email address.', .edit)
	assert shown == ''
	assert !validation.is_shown('email')

	// Committing a valid value clears an already-shown field so later invalid edits wait.
	shown = validation.record_error('email', 'Enter a valid email address.', .commit)
	assert shown == 'Enter a valid email address.'
	shown = validation.record_error('email', '', .commit)
	assert shown == ''
	assert !validation.is_shown('email')
	shown = validation.record_error('email', 'Enter a valid email address.', .edit)
	assert shown == ''

	// Empty field identifiers are ignored and never stored.
	shown = validation.record_error('', 'Ignored.', .commit)
	assert shown == ''
	assert !validation.is_shown('')
	assert validation.shown_error('', 'Ignored.') == ''
}

fn test_form_validation_state_check_field_and_rules() {
	mut validation := FormValidationState{}
	rules := [form_required(), form_email()]

	mut checked := validation.check_field(FormValue{
		field: 'email'
		label: 'Email'
		value: 'a'
		rules: rules
	}, .edit)
	assert checked == ''

	checked = validation.check_field(FormValue{
		field: 'email'
		label: 'Email'
		value: 'a'
		rules: rules
	}, .commit)
	assert checked == 'Enter a valid email address.'

	checked = validation.check_field(FormValue{
		field: 'email'
		label: 'Email'
		value: ''
		rules: rules
	}, .edit)
	assert checked == 'Email is required.'

	checked = validation.check_field(FormValue{
		field: 'email'
		label: 'Email'
		value: 'ada@example.com'
		rules: rules
	}, .edit)
	assert checked == ''
	assert !validation.is_shown('email')

	checked = validation.check_field(FormValue{
		field: ''
		label: 'Email'
		value: ''
		rules: rules
	}, .commit)
	assert checked == ''
}

fn test_form_validation_state_validate_duplicates_and_isolation() {
	mut validation := FormValidationState{}
	// Duplicate field entries keep the first actual failure after any passing entry.
	first_submit := validation.validate([
		FormValue{
			field: 'email'
			label: 'Email'
			value: 'ada@example.com'
			rules: [form_required(), form_email()]
		},
		FormValue{
			field: 'email'
			label: 'Email'
			value: ''
			rules: [form_required().with_message('first email failure')]
		},
		FormValue{
			field: 'email'
			label: 'Email'
			value: 'bad'
			rules: [form_min_length(100).with_message('second email failure')]
		},
		FormValue{
			field: 'name'
			label: 'Name'
			value: 'Ada'
			rules: [form_required()]
		},
		FormValue{
			field: ''
			label: 'Blank id'
			value: ''
			rules: [form_required()]
		},
	], .commit)
	assert first_submit == {
		'email': 'first email failure'
	}
	assert validation.is_shown('email')
	assert !validation.is_shown('name')
	assert !validation.is_shown('')

	// Editing another field does not disturb email's revealed state.
	edit_other := validation.validate([
		FormValue{
			field: 'password'
			label: 'Password'
			value: '123'
			rules: [form_min_length(8)]
		},
	], .edit)
	assert edit_other.len == 0
	assert validation.is_shown('email')
	assert !validation.is_shown('password')

	// Fixing email on edit clears it while password stays hidden until committed.
	after_fix := validation.validate([
		FormValue{
			field: 'email'
			label: 'Email'
			value: 'ada@example.com'
			rules: [form_required(), form_email()]
		},
		FormValue{
			field: 'password'
			label: 'Password'
			value: '123'
			rules: [form_min_length(8)]
		},
	], .edit)
	assert after_fix.len == 0
	assert !validation.is_shown('email')
	assert !validation.is_shown('password')
}

fn test_form_validation_state_record_errors_visible_clear_and_reset() {
	mut validation := FormValidationState{}
	raw := {
		'name':     'Enter your first and last name.'
		'password': 'Add at least one number.'
		'empty':    ''
		'':         'Ignored.'
	}
	assert validation.visible_errors(raw).len == 0

	committed := validation.record_errors(['name', 'name', '', 'password', 'optional'], raw, .commit)
	assert committed == {
		'name':     'Enter your first and last name.'
		'password': 'Add at least one number.'
	}
	// visible_errors is read-only: omitting name or passing '' for a shown field hides it without mutating state.
	assert validation.visible_errors({
		'name':     ''
		'password': 'Add at least one number.'
		'empty':    ''
		'':         'Ignored.'
	}) == {
		'password': 'Add at least one number.'
	}
	assert validation.is_shown('name')
	assert validation.visible_errors({
		'name': ''
	}).len == 0
	assert validation.is_shown('name')

	// clear hides only one field; missing/empty clear calls are safe no-ops.
	validation.clear('')
	validation.clear('missing')
	validation.clear('name')
	assert !validation.is_shown('name')
	assert validation.is_shown('password')
	// A single revealed field must still surface, so the empty-state shortcut cannot hide it.
	assert validation.visible_errors(raw) == {
		'password': 'Add at least one number.'
	}

	// Editing password with an absent or empty entry in raw clears it.
	mut remaining := validation.record_errors(['password'], {
		'password': ''
	}, .edit)
	assert remaining.len == 0
	assert !validation.is_shown('password')
	validation.record_error('password', 'Add at least one number.', .commit)
	remaining = validation.record_errors(['password'], map[string]string{}, .edit)
	assert remaining.len == 0
	assert !validation.is_shown('password')

	// Empty validate input is a no-op that leaves existing state alone.
	validation.record_error('name', 'Required.', .commit)
	remaining = validation.validate([]FormValue{}, .commit)
	assert remaining.len == 0
	assert validation.is_shown('name')

	// reset clears everything.
	validation.record_error('password', 'Required.', .commit)
	validation.reset()
	assert !validation.is_shown('name')
	assert !validation.is_shown('password')
	assert validation.visible_errors(raw).len == 0
}

fn validate_test_box(id string) FormSlotFn {
	return fn [id] (frame Rect) !Element {
		return view(id, frame, BoxStyle{}, []Element{})
	}
}

fn test_form_validation_state_integrates_with_form_and_first_error() {
	mut validation := FormValidationState{}
	build_config := fn (errors map[string]string) FormConfig {
		return FormConfig{
			id:                   'signup'
			frame:                rect(0, 0, 360, 0)
			reserve_descriptions: true
			fields:               [
				FormField{
					id:          'email'
					label:       'Email'
					description: 'Used for sign-in.'
					error:       errors['email'] or { '' }
					control:     validate_test_box('email_input')
				},
				FormField{
					id:      'password'
					label:   'Password'
					error:   errors['password'] or { '' }
					control: validate_test_box('password_input')
				},
			]
		}
	}
	values := fn (email string, password string) []FormValue {
		return [
			FormValue{
				field: 'email'
				label: 'Email'
				value: email
				rules: [form_required(), form_email()]
			},
			FormValue{
				field: 'password'
				label: 'Password'
				value: password
				rules: [form_required(), form_min_length(8)]
			},
		]
	}

	// Typing an invalid email before commit produces no form error.
	before_commit := build_config(validation.validate(values('ada@', ''), .edit))
	if _ := form_first_error(before_commit) {
		assert false, 'edit before commit should not expose an error'
	}
	before_el := form(before_commit) or { panic(err) }
	assert before_el.children.any(it.text == 'Used for sign-in.')

	// Submitting reveals both errors; form_first_error picks email first.
	after_submit := build_config(validation.validate(values('ada@', 'short'), .commit))
	assert form_first_error(after_submit) or { '' } == 'email'
	after_el := form(after_submit) or { panic(err) }
	assert after_el.children.any(it.text == 'Enter a valid email address.')
	assert after_el.children.any(it.text == 'Password must be at least 8 characters.')

	// Fixing email live clears its error so form_first_error moves to password.
	after_email_fix := build_config(validation.validate(values('ada@example.com', 'short'), .edit))
	assert form_first_error(after_email_fix) or { '' } == 'password'

	// Fixing password live leaves the form error-free.
	after_all_fixed := build_config(validation.validate(values('ada@example.com', 'longenough'), .edit))
	if _ := form_first_error(after_all_fixed) {
		assert false, 'fixed form should have no error'
	}
}
