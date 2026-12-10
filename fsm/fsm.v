// Module fsm provides a deterministic, validated finite state machine for UI workflows
// and agent-inspectable state transitions with static reachability/dead-end analysis and
// shortest-path planning, with zero imports and zero global mutable state.
module fsm

pub const max_states = 256
pub const max_transitions = 1024
pub const max_history = 1024
pub const max_guards = 128

// TransitionSpec declares one transition from `from` (a state name or '*' wildcard for
// any non-final state) on `event` to `to`, optionally gated by `guard` and tagged with `action`.
pub struct TransitionSpec {
pub:
	from   string
	event  string
	to     string
	guard  string
	action string
}

// MachineSpec defines the states, initial state, optional terminal final states,
// transitions, and bounded history length for new_machine.
pub struct MachineSpec {
pub:
	initial      string
	states       []string
	final_states []string
	transitions  []TransitionSpec
	max_history  int = 256
}

// TransitionRecord records one executed transition in Machine history.
pub struct TransitionRecord {
pub:
	step   u64
	from   string
	event  string
	to     string
	action string
}

// StepResult describes the outcome of Machine.send.
pub struct StepResult {
pub:
	from     string
	event    string
	to       string
	action   string
	changed  bool
	is_final bool
}

struct ResolvedTransition {
	matched bool
	tr      TransitionSpec
}

// Machine holds a validated state machine instance; mutations copy-on-write.
pub struct Machine {
	initial     string
	states      []string
	finals      map[string]bool
	transitions []TransitionSpec
	history_cap int
mut:
	cur  string
	step u64
	log  []TransitionRecord
}

// new_machine validates spec and returns an initialized Machine at spec.initial.
pub fn new_machine(spec MachineSpec) !Machine {
	if spec.states.len == 0 || spec.states.len > max_states {
		return error('fsm: states count must be in 1..${max_states}')
	}
	if spec.transitions.len > max_transitions {
		return error('fsm: transitions exceed ${max_transitions}')
	}
	if spec.max_history < 0 || spec.max_history > max_history {
		return error('fsm: max_history must be in 0..${max_history}')
	}
	mut state_set := map[string]bool{}
	mut states := []string{cap: spec.states.len}
	for s in spec.states {
		validate_ident(s, false)!
		if s in state_set { return error('fsm: duplicate state name') }
		state_set[s] = true
		states << s
	}
	if spec.initial !in state_set {
		return error('fsm: initial state is not declared in states')
	}
	mut finals := map[string]bool{}
	for f in spec.final_states {
		validate_ident(f, false)!
		if f !in state_set { return error('fsm: final state is not declared in states') }
		if f in finals { return error('fsm: duplicate final state') }
		finals[f] = true
	}
	mut seen_tr := map[string]bool{}
	mut transitions := []TransitionSpec{cap: spec.transitions.len}
	for t in spec.transitions {
		validate_ident(t.from, true)!
		validate_ident(t.event, false)!
		validate_ident(t.to, false)!
		if t.guard != '' { validate_ident(t.guard, false)! }
		if t.action != '' { validate_ident(t.action, false)! }
		if t.from != '*' && t.from !in state_set {
			return error('fsm: transition source state is not declared')
		}
		if t.from != '*' && t.from in finals {
			return error('fsm: final states cannot declare outgoing transitions')
		}
		if t.to !in state_set {
			return error('fsm: transition target state is not declared')
		}
		key := '${t.from}\x00${t.event}\x00${t.guard}'
		if key in seen_tr {
			return error('fsm: duplicate transition for (from, event, guard)')
		}
		seen_tr[key] = true
		transitions << t
	}
	return Machine{
		initial:     spec.initial
		states:      states
		finals:      finals
		transitions: transitions
		history_cap: spec.max_history
		cur:         spec.initial
	}
}

// state returns the current state name (empty for an uninitialized zero value).
pub fn (m &Machine) state() string {
	return m.cur
}

// is_final reports whether the current state is a declared terminal final state.
pub fn (m &Machine) is_final() bool {
	return m.cur != '' && m.cur in m.finals
}

// history returns an isolated copy of recorded transitions.
pub fn (m &Machine) history() []TransitionRecord {
	return m.log.clone()
}

// reset returns the machine to its initial state and clears its transition history.
pub fn (mut m Machine) reset() ! {
	if m.cur == '' { return error('fsm: machine must be created with new_machine') }
	m.cur = m.initial
	m.step = 0
	m.log = []TransitionRecord{}
}

// can reports whether event has a unique enabled transition from the current state under guards.
pub fn (m &Machine) can(event string, guards map[string]bool) !bool {
	if m.cur == '' { return error('fsm: machine must be created with new_machine') }
	validate_ident(event, false)!
	validate_guards(guards)!
	if m.cur in m.finals { return false }
	res := m.resolve_transition(event, guards)!
	return res.matched
}

// available_events returns the sorted deduplicated events valid from the current state under guards.
pub fn (m &Machine) available_events(guards map[string]bool) ![]string {
	if m.cur == '' { return error('fsm: machine must be created with new_machine') }
	validate_guards(guards)!
	if m.cur in m.finals { return []string{} }
	mut seen := map[string]bool{}
	mut events := []string{}
	for t in m.transitions {
		if (t.from == m.cur || t.from == '*') && t.event !in seen {
			seen[t.event] = true
			res := m.resolve_transition(t.event, guards)!
			if res.matched { events << t.event }
		}
	}
	events.sort()
	return events
}

// send applies event under guards, updates state and bounded history copy-on-write, and returns StepResult.
pub fn (mut m Machine) send(event string, guards map[string]bool) !StepResult {
	if m.cur == '' { return error('fsm: machine must be created with new_machine') }
	validate_ident(event, false)!
	validate_guards(guards)!
	if m.cur in m.finals {
		return error('fsm: cannot transition out of a final state')
	}
	res := m.resolve_transition(event, guards)!
	if !res.matched {
		return error('fsm: no enabled transition for event from current state')
	}
	tr := res.tr
	from := m.cur
	m.cur = tr.to
	m.step++
	if m.history_cap > 0 {
		mut next := m.log.clone()
		next << TransitionRecord{ step: m.step, from: from, event: event, to: tr.to, action: tr.action }
		if next.len > m.history_cap {
			next = next[next.len - m.history_cap..].clone()
		}
		m.log = next
	}
	return StepResult{
		from:     from
		event:    event
		to:       tr.to
		action:   tr.action
		changed:  from != tr.to
		is_final: tr.to in m.finals
	}
}

// reachable_states returns all states reachable from the initial state in BFS order.
pub fn (m &Machine) reachable_states() ![]string {
	if m.cur == '' { return error('fsm: machine must be created with new_machine') }
	mut visited := {
		m.initial: true
	}
	mut queue := [m.initial]
	mut head := 0
	for head < queue.len {
		s := queue[head]
		head++
		if s in m.finals { continue }
		for t in m.transitions {
			if t.to !in visited
				&& (t.from == s || (t.from == '*' && !m.is_wildcard_shadowed(s, t.event, t.guard))) {
				visited[t.to] = true
				queue << t.to
			}
		}
	}
	return queue
}

// dead_end_states returns declared non-final states that have no outgoing transitions.
pub fn (m &Machine) dead_end_states() ![]string {
	if m.cur == '' { return error('fsm: machine must be created with new_machine') }
	has_wildcard := m.transitions.any(it.from == '*')
	mut out := []string{}
	for s in m.states {
		if s in m.finals { continue }
		if !has_wildcard && !m.transitions.any(it.from == s) {
			out << s
		}
	}
	return out
}

// shortest_path computes a shortest structural transition path from the current state to target.
pub fn (m &Machine) shortest_path(target string) ![]TransitionSpec {
	if m.cur == '' { return error('fsm: machine must be created with new_machine') }
	validate_ident(target, false)!
	if target !in m.states { return error('fsm: target state is not declared') }
	if target == m.cur { return []TransitionSpec{} }
	mut visited := {
		m.cur: true
	}
	mut prev_state := map[string]string{}
	mut prev_tr := map[string]TransitionSpec{}
	mut queue := [m.cur]
	mut head := 0
	mut found := false
	for head < queue.len && !found {
		s := queue[head]
		head++
		if s in m.finals { continue }
		for pass in 0 .. 2 {
			want := if pass == 0 { s } else { '*' }
			for t in m.transitions {
				if t.from == want && t.to !in visited
					&& (want != '*' || !m.is_wildcard_shadowed(s, t.event, t.guard)) {
					visited[t.to] = true
					prev_state[t.to] = s
					prev_tr[t.to] = t
					if t.to == target {
						found = true
						break
					}
					queue << t.to
				}
			}
			if found { break }
		}
	}
	if !found { return error('fsm: target state is not reachable from current state') }
	mut rev := []TransitionSpec{}
	mut cur := target
	for cur != m.cur {
		rev << prev_tr[cur]
		cur = prev_state[cur]
	}
	mut path := []TransitionSpec{cap: rev.len}
	for i := rev.len - 1; i >= 0; i-- { path << rev[i] }
	return path
}

fn (m &Machine) is_wildcard_shadowed(s string, event string, guard string) bool {
	for t in m.transitions {
		if t.from == s && t.event == event && (t.guard == '' || t.guard == guard) { return true }
	}
	return false
}

fn (m &Machine) resolve_transition(event string, guards map[string]bool) !ResolvedTransition {
	for pass in 0 .. 2 {
		want := if pass == 0 { m.cur } else { '*' }
		mut guarded := []TransitionSpec{}
		mut has_fb := false
		mut fb := TransitionSpec{}
		for t in m.transitions {
			if t.from != want || t.event != event { continue }
			if t.guard == '' {
				has_fb = true
				fb = t
			} else if guards[t.guard] or { false } {
				guarded << t
			}
		}
		if guarded.len > 1 {
			return error('fsm: multiple guarded transitions matched simultaneously')
		}
		if guarded.len == 1 { return ResolvedTransition{ matched: true, tr: guarded[0] } }
		if has_fb { return ResolvedTransition{ matched: true, tr: fb } }
	}
	return ResolvedTransition{}
}

fn validate_guards(guards map[string]bool) ! {
	if guards.len > max_guards {
		return error('fsm: guards exceed ${max_guards} entries')
	}
	for k, _ in guards { validate_ident(k, false)! }
}

fn validate_ident(s string, allow_wildcard bool) ! {
	if s == '*' && allow_wildcard { return }
	if s == '' || s == '*' || !utf8_no_ws_ctrl(s) {
		return error('fsm: identifier must be non-empty valid UTF-8 without whitespace, controls, or reserved wildcard')
	}
}

fn utf8_no_ws_ctrl(s string) bool {
	mut i := 0
	for i < s.len {
		c := s[i]
		if c <= 0x20 || c == 0x7f { return false }
		if c == 0xc2 && i + 1 < s.len && s[i + 1] >= 0x80 && s[i + 1] <= 0x9f { return false }
		n := if c < 0x80 { 0 } else { utf8_char_len(c) - 1 }
		b := if n > 0 && i + 1 < s.len { s[i + 1] } else { u8(0x80) }
		if (c >= 0x80 && c < 0xc2) || c > 0xf4 || i + n >= s.len || (c == 0xe0 && b < 0xa0)
			|| (c == 0xed && b > 0x9f) || (c == 0xf0 && b < 0x90) || (c == 0xf4 && b > 0x8f)
			|| (n > 0 && s[i + 1..i + n + 1].bytes().any(it & 0xc0 != 0x80)) {
			return false
		}
		if (n == 1 && c == 0xc2 && b == 0xa0) || (n == 2 && is_unicode_ws3(c, b, s[i + 2])) {
			return false
		}
		i += n + 1
	}
	return true
}

fn is_unicode_ws3(c u8, b u8, b2 u8) bool {
	return (c == 0xe1 && b == 0x9a && b2 == 0x80) || (c == 0xe2 && b == 0x81 && b2 == 0x9f)
		|| (c == 0xe3 && b == 0x80 && b2 == 0x80)
		|| (c == 0xe2 && b == 0x80 && ((b2 >= 0x80 && b2 <= 0x8a) || b2 in [u8(0xa8), 0xa9, 0xaf]))
}
