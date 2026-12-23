module wizard

pub const default_max_steps = 64
pub const max_steps_limit = 256
pub const default_max_answers = 256
pub const max_answers_limit = 1024
pub const max_id_bytes = 128
pub const max_value_bytes = 512
pub const max_conditions_per_step = 16
pub const max_depends_per_step = 16
const min_code_points = [u32(0), 0x80, 0x800, 0x10000]!
// Bidi controls can disguise text, and blanks make look-alike identifiers.
const bidi_controls = [u32(0x061c), 0x200e, 0x200f, 0x202a, 0x202b, 0x202c, 0x202d, 0x202e, 0x2066,
	0x2067, 0x2068, 0x2069]!
const white_space = [u32(0x09), 0x0a, 0x0b, 0x0c, 0x0d, 0x20, 0x85, 0xa0, 0x1680, 0x2000, 0x2001,
	0x2002, 0x2003, 0x2004, 0x2005, 0x2006, 0x2007, 0x2008, 0x2009, 0x200a, 0x2028, 0x2029, 0x202f,
	0x205f, 0x3000]!

pub enum CondOp {
	always
	eq
	neq
	present
	absent
}

pub struct Condition {
pub:
	key   string
	op    CondOp
	value string
}

pub struct StepSpec {
pub:
	id         string
	title      string
	required   bool = true
	conditions []Condition
	depends_on []string
}

pub struct StepState {
pub:
	id        string
	title     string
	required  bool
	active    bool
	completed bool
	visited   bool
}

pub struct Progress {
pub:
	current_id         string
	current_index      int // among active steps; 0 when current_id is empty
	active_count       int
	completed_active   int
	required_remaining int
	can_submit         bool
	submitted          bool
}

pub struct Answer {
pub:
	key   string
	value string
}

@[params]
pub struct Options {
pub:
	max_steps   int = default_max_steps
	max_answers int = default_max_answers
}

// Copies evolve independently because mutators reallocate whatever slices they change.
pub struct Wizard {
mut:
	initialized bool       @[skip]
	limits      Options    @[skip]
	specs       []StepSpec @[skip]
	done        []int      @[skip] // indexes of completed steps
	seen        []int      @[skip] // indexes of visited steps
	entries     []Answer   @[skip]
	history     []int      @[skip]
	current     int = -1   @[skip]
	submitted   bool       @[skip]
}

// new is the only source of usable values, so limits cannot be bypassed.
pub fn new(opts Options) !Wizard {
	if opts.max_steps < 1 || opts.max_steps > max_steps_limit || opts.max_answers < 1
		|| opts.max_answers > max_answers_limit {
		return error('wizard: limit out of range')
	}
	return Wizard{
		initialized: true
		limits:      opts
	}
}

// add_step appends a step; declaration order is navigation order.
pub fn (mut w Wizard) add_step(spec StepSpec) ! {
	w.writable()!
	check_text(spec.id, true)!
	check_text(spec.title, false)!
	if spec.conditions.len > max_conditions_per_step || spec.depends_on.len > max_depends_per_step {
		return error('wizard: too many conditions or dependencies')
	}
	for c in spec.conditions {
		if int(c.op) < int(CondOp.always) || int(c.op) > int(CondOp.absent) {
			return error('wizard: unknown condition operator')
		}
		if c.op != .always {
			check_text(c.key, true)!
		}
		if c.op in [.eq, .neq] {
			check_text(c.value, false)!
		} else if c.value != '' || (c.op == .always && c.key != '') {
			return error('wizard: operator takes no such argument')
		}
	}
	for i, key in spec.depends_on {
		check_text(key, true)!
		if key in spec.depends_on[..i] {
			return error('wizard: duplicate dependency')
		}
	}
	if w.specs.len >= w.limits.max_steps || w.specs.any(it.id == spec.id) {
		return error('wizard: step limit reached or duplicate step id')
	}
	w.specs = w.specs.clone()
	w.specs << StepSpec{spec.id, spec.title, spec.required, spec.conditions.clone(), spec.depends_on.clone()}
	w.settle('')
}

// set_answer ignores an unchanged value so that re-saving a field keeps completed work.
pub fn (mut w Wizard) set_answer(key string, value string) !bool {
	w.writable()!
	check_text(key, true)!
	check_text(value, false)!
	if w.entries.any(it.key == key && it.value == value) {
		return false
	}
	mut entries := w.entries.filter(it.key != key)
	if entries.len >= w.limits.max_answers {
		return error('wizard: answer limit reached')
	}
	entries << Answer{key, value}
	entries.sort(a.key < b.key)
	w.entries = entries
	w.settle(key)
	return true
}

// clear_answer returns false when there was nothing to remove.
pub fn (mut w Wizard) clear_answer(key string) !bool {
	w.writable()!
	check_text(key, true)!
	entries := w.entries.filter(it.key != key)
	if entries.len == w.entries.len {
		return false
	}
	w.entries = entries
	w.settle(key)
	return true
}

// mark_complete records the caller's own validation verdict.
pub fn (mut w Wizard) mark_complete(step_id string, done bool) ! {
	w.writable()!
	i := w.active_index(step_id)!
	w.done = w.done.filter(it != i)
	if done {
		w.done << i
	}
}

// next enforces the gate of the step being left.
pub fn (mut w Wizard) next() !string {
	w.writable()!
	if w.current < 0 || (w.specs[w.current].required && w.current !in w.done) {
		return error('wizard: no active step or current step is incomplete')
	}
	for i in w.current + 1 .. w.specs.len {
		if w.is_active(i) {
			w.move_to(i, true)
			return w.specs[i].id
		}
	}
	return error('wizard: already on the last active step')
}

// back follows the path actually taken, skipping branches that have since closed.
pub fn (mut w Wizard) back() !string {
	w.writable()!
	for n := w.history.len - 1; n >= 0; n-- {
		i := w.history[n]
		if i != w.current && w.is_active(i) {
			w.history = w.history[..n].clone()
			w.move_to(i, false)
			return w.specs[i].id
		}
	}
	return error('wizard: no earlier step')
}

// jump_to allows revisiting freely but never skipping ahead past a required gate.
pub fn (mut w Wizard) jump_to(step_id string) ! {
	w.writable()!
	target := w.active_index(step_id)!
	if target !in w.seen && target !in w.done
		&& []int{len: target, init: index}.any(w.specs[it].required && it !in w.done && w.is_active(it)) {
		return error('wizard: an earlier required step is incomplete')
	}
	w.move_to(target, true)
}

// submit freezes the flow so that submitted answers cannot drift afterwards.
pub fn (mut w Wizard) submit() ! {
	if !w.progress().can_submit {
		return error('wizard: already submitted, incomplete or no step is active')
	}
	w.submitted = true
}

// reopen lifts the submit lock and reports whether there was one.
pub fn (mut w Wizard) reopen() !bool {
	if !w.initialized {
		return error('wizard: not initialized')
	}
	was_submitted := w.submitted
	w.submitted = false
	return was_submitted
}

// progress counts active steps only, because closed branches must not block submit.
pub fn (w Wizard) progress() Progress {
	active := w.active_steps()
	current_id := w.specs.map(it.id)[w.current] or { '' }
	index := int_max(0, active.map(it.id).index(current_id))
	remaining := active.filter(it.required && !it.completed).len
	ready := !w.submitted && active.len > 0 && remaining == 0
	return Progress{current_id, index, active.len, active.filter(it.completed).len, remaining, ready, w.submitted}
}

// steps includes inactive steps so that a UI may show closed branches.
pub fn (w Wizard) steps() []StepState {
	mut out := []StepState{cap: w.specs.len}
	for i, spec in w.specs {
		out << StepState{spec.id, spec.title, spec.required, w.is_active(i), i in w.done, i in w.seen}
	}
	return out
}

// active_steps is the path a stepper should draw.
pub fn (w Wizard) active_steps() []StepState {
	return w.steps().filter(it.active)
}

// answer distinguishes a missing answer from an empty one.
pub fn (w Wizard) answer(key string) ?string {
	entry := w.entries.filter(it.key == key)[0] or { return none }
	return entry.value
}

// answers is ordered by key bytes so that serialized output is reproducible.
pub fn (w Wizard) answers() []Answer {
	return w.entries.clone()
}

fn (w Wizard) writable() ! {
	if !w.initialized || w.submitted {
		return error('wizard: not initialized or already submitted')
	}
}

fn (w Wizard) is_active(index int) bool {
	for c in w.specs[index].conditions {
		found := w.entries.any(it.key == c.key)
		equal := w.entries.any(it.key == c.key && it.value == c.value)
		// Indexed by CondOp, whose range add_step has already checked.
		if ![true, equal, !equal, found, !found][int(c.op)] {
			return false
		}
	}
	return true
}

fn (w Wizard) active_index(step_id string) !int {
	i := w.specs.map(it.id).index(step_id)
	if i < 0 || !w.is_active(i) {
		return error('wizard: unknown or inactive step')
	}
	return i
}

fn (mut w Wizard) settle(changed string) {
	w.done = w.done.filter(changed !in w.specs[it].depends_on)
	// Forward is preferred because falling back would repeat ground already covered.
	previous := w.current
	w.current = -1
	for i in 0 .. w.specs.len {
		if w.is_active(i) {
			w.current = i
			if i >= previous {
				break
			}
		}
	}
	if w.current >= 0 {
		w.move_to(w.current, false)
	}
}

fn (mut w Wizard) move_to(target int, remember bool) {
	if remember && target != w.current {
		// Repeated jumps would otherwise grow the trail without bound.
		w.history = w.history[int(w.history.len >= max_steps_limit)..].clone()
		w.history << w.current
	}
	w.current = target
	w.seen = w.seen.filter(it != target)
	w.seen << target
}

fn check_text(s string, is_id bool) ! {
	bad := error('wizard: invalid identifier or text')
	if (is_id && s == '') || s.len > if is_id { max_id_bytes } else { max_value_bytes } {
		return bad
	}
	mut i := 0
	for i < s.len {
		lead := s[i]
		tail := int(lead >= 0xc0) + int(lead >= 0xe0) + int(lead >= 0xf0)
		if (lead >= 0x80 && lead < 0xc0) || lead >= 0xf8 || tail >= s.len - i {
			return bad
		}
		mut cp := u32(lead) & (u32(0x7f) >> tail)
		for k in 1 .. tail + 1 {
			if s[i + k] & 0xc0 != 0x80 {
				return bad
			}
			cp = (cp << 6) | u32(s[i + k] & 0x3f)
		}
		if cp < min_code_points[tail] || (cp >= 0xd800 && cp <= 0xdfff) || cp > 0x10ffff
			|| cp < 0x20 || (cp >= 0x7f && cp <= 0x9f) || cp == 0x2028 || cp == 0x2029
			|| cp in bidi_controls || (is_id && cp in white_space) {
			return bad
		}
		i += tail + 1
	}
}
