// Module validate tracks form values, cross-field rules and the moment each error may be shown,
// re-evaluating only the fields an edit can affect. It has zero imports and zero global state.
module validate

pub const max_fields = 256
pub const max_rules = 512
// max_deps bounds the depends_on entries of one rule.
pub const max_deps = 32
// max_errors bounds the rules, and so the candidate errors, that can target one field.
pub const max_errors = 16

// RevealPolicy sets the earliest event that may show a new error. Later events always may:
// on_edit also reveals on blur and submit. A shown error follows every edit under any policy.
pub enum RevealPolicy {
	on_submit
	on_blur_or_submit
	on_edit
}

enum Phase {
	edit
	blur
	submit
}

// RuleFn returns '' when values are acceptable, or a single-line error message. It must be pure:
// values holds only the rule's target and declared dependencies, so a result cannot go stale
// through a field the form does not know the rule reads.
pub type RuleFn = fn (values map[string]string) string

// FormConfig holds the options of new_form.
@[params]
pub struct FormConfig {
pub:
	policy RevealPolicy = .on_blur_or_submit
}

// RuleSpec declares one rule. Its error belongs to target_field, which is always a dependency
// whether or not depends_on repeats it.
pub struct RuleSpec {
pub:
	id           string
	target_field string
	depends_on   []string
	check        RuleFn = unsafe { nil }
}

// FieldState is a snapshot of one field. due_error is the error found by the latest evaluation;
// shown_error is the part of it the reveal policy lets the user see.
pub struct FieldState {
pub:
	value       string
	dirty       bool // The value differs from the initial one.
	touched     bool // The field was blurred or submitted.
	due_error   string
	shown_error string
	eval_count  u64 // Evaluations since registration or reset_to_initial.
}

// SubmitResult reports a submit. first_invalid_id follows registration order, for moving focus.
pub struct SubmitResult {
pub:
	valid            bool
	first_invalid_id string
	errors           map[string]string
}

struct Field {
	id      string
	initial string
mut:
	value       string
	edited      bool
	touched     bool
	stale       bool = true
	due_error   string
	shown_error string
	eval_count  u64
}

// Rule stores field indexes, which stay valid because fields are never removed or reordered.
struct Rule {
	id     string
	target int
	deps   []int
	check  RuleFn = unsafe { nil }
}

// Form is a validation graph created by new_form. Mutators replace its arrays instead of writing
// into them, so a copied Form is independent.
pub struct Form {
	policy      RevealPolicy
	initialized bool
mut:
	fields []Field
	rules  []Rule
}

// new_form returns an empty form that reveals errors on blur or submit unless cfg says otherwise.
pub fn new_form(cfg FormConfig) Form {
	return Form{
		policy:      cfg.policy
		initialized: true
	}
}

// register_field adds a field whose value starts at initial.
pub fn (mut f Form) register_field(id string, initial string) ! {
	f.require_init()!
	require_id(id)!
	if f.fields.len >= max_fields {
		return error('validate: form already has ${max_fields} fields')
	}
	if f.fields.any(it.id == id) {
		return error('validate: duplicate field id')
	}
	mut fields := f.fields.clone()
	fields << Field{
		id:      id
		initial: initial
		value:   initial
	}
	f.fields = fields
}

// add_rule attaches a rule to registered fields. It can first run in is_valid or submit, when
// its target is edited or blurred, or when one of its dependencies is edited.
pub fn (mut f Form) add_rule(rule RuleSpec) ! {
	f.require_init()!
	require_id(rule.id)!
	if f.rules.len >= max_rules {
		return error('validate: form already has ${max_rules} rules')
	}
	if f.rules.any(it.id == rule.id) {
		return error('validate: duplicate rule id')
	}
	if rule.check == unsafe { nil } {
		return error('validate: rule has no check function')
	}
	if rule.depends_on.len > max_deps {
		return error('validate: rule has more than ${max_deps} dependencies')
	}
	target := f.locate(rule.target_field)!
	if f.rules.count(it.target == target) >= max_errors {
		return error('validate: field already has ${max_errors} rules')
	}
	mut deps := [target]
	for id in rule.depends_on {
		at := f.locate(id)!
		if at !in deps { deps << at }
	}
	mut rules := f.rules.clone()
	rules << Rule{
		id:     rule.id
		target: target
		deps:   deps
		check:  rule.check
	}
	mut fields := f.fields.clone()
	fields[target].stale = true
	f.rules = rules
	f.fields = fields
}

// set_value records an edit and returns the ids it re-evaluated in registration order: the field
// itself and the targets of rules depending on it. Setting the current value again does nothing.
pub fn (mut f Form) set_value(field_id string, value string) ![]string {
	at := f.locate(field_id)!
	if f.fields[at].value == value {
		return []string{}
	}
	return f.advance(.edit, at, value)!
}

// blur marks a field touched, evaluates it if needed and reveals its error unless the policy is
// on_submit.
pub fn (mut f Form) blur(field_id string) ! {
	at := f.locate(field_id)!
	f.advance(.blur, at, '')!
}

// submit marks every field touched, evaluates the stale ones and reveals every error.
pub fn (mut f Form) submit() !SubmitResult {
	f.require_init()!
	f.advance(.submit, -1, '')!
	mut first := ''
	mut errors := map[string]string{}
	for field in f.fields {
		if field.due_error == '' { continue }
		if first == '' { first = field.id }
		errors[field.id] = field.due_error
	}
	return SubmitResult{
		valid:            errors.len == 0
		first_invalid_id: first
		errors:           errors
	}
}

// reset_to_initial restores every field to its state at registration and keeps the rules.
pub fn (mut f Form) reset_to_initial() ! {
	f.require_init()!
	mut fields := []Field{cap: f.fields.len}
	for field in f.fields {
		fields << Field{
			id:      field.id
			initial: field.initial
			value:   field.initial
		}
	}
	f.fields = fields
}

// field_state returns a snapshot of one field.
pub fn (f &Form) field_state(field_id string) !FieldState {
	at := f.locate(field_id)!
	field := f.fields[at]
	return FieldState{
		value:       field.value
		dirty:       field.value != field.initial
		touched:     field.touched
		due_error:   field.due_error
		shown_error: field.shown_error
		eval_count:  field.eval_count
	}
}

// is_valid reports whether the current values pass every rule. Stale fields are checked without
// recording the result, so a form that starts valid reads as valid before its first event.
pub fn (f &Form) is_valid() bool {
	if !f.initialized { return false }
	for i, field in f.fields {
		mut message := field.due_error
		if field.stale {
			message = f.first_error(f.fields, i) or { return false }
		}
		if message != '' { return false }
	}
	return true
}

// is_dirty reports whether any value differs from its initial one.
pub fn (f &Form) is_dirty() bool {
	return f.fields.any(it.value != it.initial)
}

// field_count returns the number of registered fields.
pub fn (f &Form) field_count() int {
	return f.fields.len
}

// advance applies one event to a copy of the fields and commits it only after every rule message
// passed, so a failed call leaves the form unchanged. at is ignored for a submit.
fn (mut f Form) advance(phase Phase, at int, value string) ![]string {
	mut fields := f.fields.clone()
	mut scope := []bool{len: fields.len, init: phase == .submit}
	if phase != .submit {
		scope[at] = true
	}
	if phase == .edit {
		fields[at].value = value
		fields[at].edited = true
		fields[at].stale = true
		for rule in f.rules {
			if at in rule.deps {
				fields[rule.target].stale = true
				scope[rule.target] = true
			}
		}
	}
	mut evaluated := []string{}
	for i in 0 .. fields.len {
		if !scope[i] { continue }
		if fields[i].stale {
			message := f.first_error(fields, i)!
			fields[i].due_error = message
			fields[i].stale = false
			fields[i].eval_count++
			evaluated << fields[i].id
		}
		if phase != .edit {
			fields[i].touched = true
		}
		// An edit must not reveal errors on dependents the user has not reached yet.
		reached := fields[i].edited || fields[i].touched
		reveal := match phase {
			.submit { true }
			.blur { f.policy != .on_submit }
			.edit { f.policy == .on_edit && reached }
		}
		if reveal || fields[i].shown_error != '' {
			fields[i].shown_error = fields[i].due_error
		}
	}
	f.fields = fields
	return evaluated
}

// first_error runs the rules of one field in the order they were added, up to the first failure.
// Each rule gets its own map, so no callback can reach the form or another rule's input.
fn (f &Form) first_error(fields []Field, target int) !string {
	for rule in f.rules {
		if rule.target != target { continue }
		mut values := map[string]string{}
		for dep in rule.deps {
			values[fields[dep].id] = fields[dep].value
		}
		message := rule.check(values)
		if !is_clean_text(message, true) {
			return error('validate: rule message must be single-line UTF-8 without controls')
		}
		if message != '' { return message }
	}
	return ''
}

fn (f &Form) require_init() ! {
	if !f.initialized {
		return error('validate: form must be created with new_form')
	}
}

fn (f &Form) locate(id string) !int {
	f.require_init()!
	for i, field in f.fields {
		if field.id == id { return i }
	}
	return error('validate: unknown field id')
}

// The message never repeats the id, which may carry control characters into a log or terminal.
fn require_id(id string) ! {
	if id == '' || !is_clean_text(id, false) {
		return error('validate: id must be non-empty UTF-8 without whitespace or controls')
	}
}

// is_clean_text accepts RFC 3629 UTF-8 without C0, DEL, C1 or Unicode line separators, and
// without any other Unicode White_Space unless allow_space is set.
fn is_clean_text(s string, allow_space bool) bool {
	mut i := 0
	for i < s.len {
		lead := s[i]
		if (lead >= 0x80 && lead < 0xc2) || lead > 0xf4 { return false }
		extra := if lead < 0x80 { 0 } else { utf8_char_len(lead) - 1 }
		if i + extra >= s.len { return false }
		mut cp := if extra == 0 { u32(lead) } else { u32(lead) & (u32(0x3f) >> u32(extra)) }
		for k in 1 .. extra + 1 {
			if (s[i + k] & 0xc0) != 0x80 { return false }
			cp = (cp << 6) | u32(s[i + k] & 0x3f)
		}
		if (extra == 2 && cp < 0x800) || (extra == 3 && cp < 0x10000) || cp > 0x10ffff
			|| (cp >= 0xd800 && cp <= 0xdfff) {
			return false
		}
		if cp < 0x20 || (cp >= 0x7f && cp <= 0x9f) || cp == 0x2028 || cp == 0x2029 {
			return false
		}
		if !allow_space && is_space(cp) { return false }
		i += extra + 1
	}
	return true
}

// is_space covers the White_Space code points is_clean_text has not already refused.
fn is_space(cp u32) bool {
	return cp == 0x20 || cp == 0xa0 || cp == 0x1680 || (cp >= 0x2000 && cp <= 0x200a)
		|| cp == 0x202f || cp == 0x205f || cp == 0x3000
}
