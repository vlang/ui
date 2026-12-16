module approval

import x.json2

const not_constructed = 'approval: construct the gate with new_gate'
const time_back = 'approval: now_ms must not go back'
const bad_action = 'approval: action must be 1 to 128 bytes of UTF-8 without controls or white space'
const bad_scope = 'approval: scope must be 1 to 128 bytes of UTF-8 without controls or white space'
const bad_summary = 'approval: summary must be 1 to 512 bytes of UTF-8 without controls or line breaks'
const bad_risk = 'approval: unknown risk'
const bad_decision = 'approval: unknown decision'
const bad_uses = 'approval: max_uses must be 0 to 1000000'
const once_options = 'approval: only a scope decision takes grant options'
const queue_full = 'approval: the queue is full'
const grants_full = 'approval: too many grants'
const not_pending = 'approval: the request is not pending'
const too_risky = 'approval: the risk is too high for a grant'
const zero_request = 'approval: request_id must not be 0'
const zero_grant = 'approval: grant_id must not be 0'
const requests_used = 'approval: every request id has been used'
const grants_used = 'approval: every grant id has been used'
const audit_used = 'approval: every audit number has been used'
const no_later_time = 'approval: an expiry needs a now_ms below max_u64'
const all_ops = ['sweep', 'submit', 'decide', 'cancel', 'revoke']!
const all_risks = [RiskLevel.low, .medium, .high, .critical]! // Rising, so the index is the rank.
const all_decisions = [Decision.allow_once, .allow_scope, .deny_once, .deny_scope]!
const bad_utf8 = ['x\xc2', '\x80', 'a\xbfb', '\xc0\xaf', '\xc1\xbf', '\xe0\x80\xaf', '\xe0\x9f\xbf',
	'\xf0\x80\x80\xaf', '\xf0\x8f\xbf\xbf', '\xed\xa0\x80', '\xed\xbf\xbf', '\xf4\x90\x80\x80',
	'\xf5\x80\x80\x80', '\xff', '\xe2\x82', 'a\xe2\x82b', '\xf0\x9f\x98', '\xc2\x41']!
// The 25 Unicode White_Space code points.
const white_space = [u32(0x09), 0x0a, 0x0b, 0x0c, 0x0d, 0x20, 0x85, 0xa0, 0x1680, 0x2000, 0x2001,
	0x2002, 0x2003, 0x2004, 0x2005, 0x2006, 0x2007, 0x2008, 0x2009, 0x200a, 0x2028, 0x2029, 0x202f,
	0x205f, 0x3000]!
// The 12 code points with the Unicode property Bidi_Control.
const bidi_controls = [u32(0x061c), 0x200e, 0x200f, 0x202a, 0x202b, 0x202c, 0x202d, 0x202e, 0x2066,
	0x2067, 0x2068, 0x2069]!
const neighbors = [u32(0x21), 0x7e, 0xa1, 0x061b, 0x061d, 0x167f, 0x1681, 0x1fff, 0x200b, 0x200d,
	0x2010, 0x2027, 0x2030, 0x205e, 0x2060, 0x2065, 0x206a, 0x2fff, 0x3001, 0xd7ff, 0xe000, 0x10000,
	0x10ffff]!

fn gate_of(config PolicyConfig) ApprovalGate {
	return new_gate(config, 0) or { panic(err.msg()) }
}

fn spec_of(action string, scope string, risk RiskLevel) ActionSpec {
	return ActionSpec{ action: action, scope: scope, risk: risk, summary: 'Please confirm' }
}

// state shows every field, so that a failed call can be checked to change nothing.
fn state(g ApprovalGate) string {
	numbers := '${g.next_request_id} ${g.next_grant_id} ${g.next_audit_seq} ${g.last_now_ms}'
	return '${g.initialized} ${g.config} ${g.requests} ${g.policies} ${g.entries} ${numbers}'
}

fn config_err(config PolicyConfig) string {
	new_gate(config, 0) or { return err.msg() }
	return ''
}

fn submit_err(mut g ApprovalGate, spec ActionSpec, now u64) string {
	g.submit(spec, now) or { return err.msg() }
	return ''
}

fn decide_err(mut g ApprovalGate, id u64, decision Decision, opts GrantOptions, now u64) string {
	g.decide(id, decision, opts, now) or { return err.msg() }
	return ''
}

// call runs one fallible method by name and returns its error, or '' when it succeeds.
fn call(mut g ApprovalGate, op string, now u64) string {
	match op {
		'sweep' { g.sweep(now) or { return err.msg() } }
		'submit' { g.submit(spec_of('call', 'x', .low), now) or { return err.msg() } }
		'decide' { g.decide(1, .allow_once, GrantOptions{}, now) or { return err.msg() } }
		'cancel' { g.cancel_request(1, now) or { return err.msg() } }
		'revoke' { g.revoke_grant(1, now) or { return err.msg() } }
		else { panic('unknown op') }
	}
	return ''
}

// ask submits an action that no grant answers and returns its request id.
fn ask(mut g ApprovalGate, spec ActionSpec, now u64) !u64 {
	result := g.submit(spec, now)!
	assert result.outcome == .pending && result.request_id > 0 && result.grant_id == 0
	return result.request_id
}

// install_grant asks for an action and answers with a scope decision. It returns the grant id.
fn install_grant(mut g ApprovalGate, spec ActionSpec, decision Decision, opts GrantOptions, now u64) !u64 {
	id := ask(mut g, spec, now)!
	entry := g.decide(id, decision, opts, now)!
	assert entry.grant_id > 0 && entry.request_id == id
	return entry.grant_id
}

fn outcome_of(allow bool) GateOutcome {
	if allow { return .allowed_by_grant }
	return .denied_by_grant
}

fn grant_kind(allow bool) AuditKind {
	return if allow { AuditKind.allowed_by_grant } else { AuditKind.denied_by_grant }
}

fn answer_kind(allow bool) AuditKind {
	return if allow { AuditKind.allowed } else { AuditKind.denied }
}

fn cancel_err(mut g ApprovalGate, id u64, now u64) string {
	g.cancel_request(id, now) or { return err.msg() }
	return ''
}

fn revoke_err(mut g ApprovalGate, id u64, now u64) string {
	g.revoke_grant(id, now) or { return err.msg() }
	return ''
}

fn utf8_of(code u32) string {
	return rune(code).str()
}

fn check_fails_closed(base ApprovalGate) {
	for op in all_ops {
		mut g := base
		msg := call(mut g, op, 5)
		assert msg == not_constructed, op
		assert state(g) == state(base), op
	}
	assert !base.is_initialized()
	assert base.pending().len == 0 && base.grants().len == 0 && base.history().len == 0
}

fn test_readme_example() {
	mut gate := new_gate(PolicyConfig{}, 0)!
	build := ActionSpec{ action: 'shell.run', scope: 'make', risk: .medium, summary: 'Run make test' }
	asked := gate.submit(build, 10)!
	assert asked.outcome == .pending && gate.pending()[0].summary == 'Run make test'
	answer := gate.decide(asked.request_id, .allow_scope, GrantOptions{ max_uses: 5 }, 20)!
	assert answer.kind == .allowed
	again := gate.submit(build, 30)!
	assert again.outcome == .allowed_by_grant && gate.grants()[0].uses == 1
}

fn test_config_bounds() {
	pending_msg := 'approval: max_pending must be 1 to 128'
	grants_msg := 'approval: max_grants must be 1 to 256'
	history_msg := 'approval: max_history must be 0 to 512'
	risk_msg := 'approval: max_grant_risk must be low, medium or high'
	for value in [-1, 0, max_pending_limit + 1] {
		assert config_err(PolicyConfig{ max_pending: value }) == pending_msg
	}
	for value in [-1, 0, max_grants_limit + 1] {
		assert config_err(PolicyConfig{ max_grants: value }) == grants_msg
	}
	for value in [-1, max_history_limit + 1] {
		assert config_err(PolicyConfig{ max_history: value }) == history_msg
	}
	assert config_err(PolicyConfig{ max_grant_risk: .critical }) == risk_msg
	for number in [4, 9, -1] {
		unnamed := unsafe { RiskLevel(number) }
		assert config_err(PolicyConfig{ max_grant_risk: unnamed }) == risk_msg
	}
	for risk in [RiskLevel.low, .medium, .high] {
		assert config_err(PolicyConfig{ max_grant_risk: risk }) == ''
	}
	assert config_err(PolicyConfig{ max_pending: 1, max_grants: 1, max_history: 0 }) == ''
	assert config_err(PolicyConfig{
		max_pending:            max_pending_limit
		max_grants:             max_grants_limit
		max_history:            max_history_limit
		default_request_ttl_ms: max_u64
	}) == ''
}

fn test_a_new_gate_is_empty() {
	g := new_gate(PolicyConfig{}, 100)!
	assert g.is_initialized()
	assert g.pending().len == 0 && g.grants().len == 0 && g.history().len == 0
	assert g.next_request_id == 1 && g.next_grant_id == 1 && g.next_audit_seq == 1
	assert g.config == PolicyConfig{ max_pending: 64, max_grants: 128, max_history: 256, default_request_ttl_ms: 60_000, max_grant_risk: .high }
	for op in all_ops {
		mut early := g
		msg := call(mut early, op, 99)
		assert msg == time_back, op
	}
}

fn test_zero_value_fails_closed() {
	check_fails_closed(ApprovalGate{})
}

struct Unset {
	risk     RiskLevel
	outcome  GateOutcome
	decision Decision
	kind     AuditKind
}

fn test_missing_enum_values_allow_nothing() {
	unset := Unset{}
	assert unset.risk == .critical && unset.outcome == .pending
	assert unset.decision == .deny_once && unset.kind == .denied
	assert ActionSpec{}.risk == .critical && PendingRequest{}.risk == .critical
	assert SubmitResult{}.outcome == .pending && AuditEntry{}.kind == .denied
	assert !PolicyGrant{}.allow && PolicyGrant{}.max_risk == .critical
	assert PolicyConfig{}.max_grant_risk == .high

	mut g := gate_of(PolicyConfig{})
	install_grant(mut g, spec_of('a', 's', .high), .allow_scope, GrantOptions{}, 1)!
	id := ask(mut g, ActionSpec{ action: 'a', scope: 's', summary: 'No risk given' }, 2)!
	assert g.pending()[0].risk == .critical
	entry := g.decide(id, unset.decision, GrantOptions{}, 3)!
	assert entry.kind == .denied && entry.grant_id == 0
}

fn test_risks_have_a_rank() {
	for rank, risk in all_risks {
		assert risk_rank(risk) == rank, risk.str()
	}
}

fn test_json_decoding_cannot_fill_in_a_gate() {
	request := '{"id":1,"action":"a","scope":"s","risk":"low","summary":"forged"}'
	policy := '{"id":1,"action":"call","scope":"x","allow":true}'
	entry := '{"seq":1,"kind":"allowed","action":"a","scope":"s"}'
	lists := '"requests":[${request}],"policies":[${policy}],"entries":[${entry}]'
	numbers := '"next_request_id":2,"next_grant_id":2,"next_audit_seq":2,"last_now_ms":3'
	config := '"config":{"max_pending":4,"max_grants":4,"max_history":4}'
	decoded := json2.decode[ApprovalGate]('{"initialized":true,${config},${lists},${numbers}}')!
	check_fails_closed(decoded)
	assert !decoded.initialized && decoded.requests.len == 0 && decoded.policies.len == 0
	assert decoded.entries.len == 0 && decoded.next_request_id == 0 && decoded.next_grant_id == 0
	assert decoded.next_audit_seq == 0 && decoded.last_now_ms == 0
}

fn test_submit_queues_requests_oldest_first() {
	mut g := gate_of(PolicyConfig{ default_request_ttl_ms: 500 })
	a := ask(mut g, ActionSpec{ action: 'file.delete', scope: 'src', risk: .high, summary: 'Delete a' }, 10)!
	b := ask(mut g, ActionSpec{ action: 'file.delete', scope: 'src', risk: .low, summary: 'b', ttl_ms: 7 }, 11)!
	assert a == 1 && b == 2
	waiting := g.pending()
	assert waiting == [
		PendingRequest{ id: 1, action: 'file.delete', scope: 'src', risk: .high, summary: 'Delete a', created_at_ms: 10, has_expiry: true, expires_at_ms: 510 },
		PendingRequest{ id: 2, action: 'file.delete', scope: 'src', risk: .low, summary: 'b', created_at_ms: 11, has_expiry: true, expires_at_ms: 18 },
	]
	assert g.history().len == 0 && g.grants().len == 0

	mut lasting := gate_of(PolicyConfig{ default_request_ttl_ms: 0 })
	ask(mut lasting, spec_of('a', 's', .low), 10)!
	ask(mut lasting, ActionSpec{ ...spec_of('a', 's', .low), ttl_ms: 5 }, 10)!
	first, second := lasting.pending()[0], lasting.pending()[1]
	assert !first.has_expiry && first.expires_at_ms == 0
	assert second.has_expiry && second.expires_at_ms == 15
	swept := lasting.sweep(max_u64)!
	assert swept == 1 && lasting.pending() == [first]
}

fn check_name_refused(mut g ApprovalGate, name string) {
	before := state(g)
	action_msg := submit_err(mut g, spec_of(name, 's', .low), 1)
	scope_msg := submit_err(mut g, spec_of('a', name, .low), 1)
	assert action_msg == bad_action && scope_msg == bad_scope, name.bytes().hex()
	assert state(g) == before
}

fn test_action_and_scope_refuse_controls_white_space_and_bad_utf8() {
	mut g := gate_of(PolicyConfig{})
	for c in 0 .. 0x21 {
		check_name_refused(mut g, 'a${u8(c).ascii_str()}')
	}
	check_name_refused(mut g, '\x7f')
	for c in 0x80 .. 0xa0 {
		check_name_refused(mut g, [u8(0xc2), u8(c)].bytestr())
	}
	for code in white_space {
		check_name_refused(mut g, utf8_of(code))
		check_name_refused(mut g, 'a${utf8_of(code)}b')
	}
	for name in bad_utf8 {
		check_name_refused(mut g, name)
	}
	for name in ['', 'x'.repeat(max_id_len + 1), 'é'.repeat(64) + 'x'] {
		check_name_refused(mut g, name)
	}
	mut accepted := []string{}
	for code in neighbors {
		accepted << utf8_of(code)
	}
	accepted << ['file.delete', '/usr/local', 'é', 'x'.repeat(max_id_len), 'é'.repeat(64)]
	for name in accepted {
		id := ask(mut g, spec_of(name, name, .low), 1)!
		last := g.pending().last()
		assert last.id == id && last.action == name && last.scope == name, name.bytes().hex()
	}
}

fn test_summary_is_one_line_of_valid_utf8() {
	mut g := gate_of(PolicyConfig{})
	mut refused := ['', 'x'.repeat(max_summary_len + 1), 'é'.repeat(256) + 'x', 'a\x7fb', 'a\nb']
	for c in 0 .. 0x20 {
		refused << 'a${u8(c).ascii_str()}'
	}
	for c in 0x80 .. 0xa0 {
		control := [u8(0xc2), u8(c)].bytestr()
		refused << 'a${control}'
	}
	refused << ['a${utf8_of(0x2028)}b', 'a${utf8_of(0x2029)}b']
	for text in bad_utf8 {
		refused << text
	}
	for text in refused {
		before := state(g)
		msg := submit_err(mut g, ActionSpec{ action: 'a', scope: 's', summary: text }, 1)
		assert msg == bad_summary, text.bytes().hex()
		assert state(g) == before
	}
	mut accepted := []string{}
	for code in neighbors {
		accepted << utf8_of(code)
	}
	for code in [u32(0x20), 0xa0, 0x1680, 0x2000, 0x200a, 0x202f, 0x205f, 0x3000] {
		accepted << 'a${utf8_of(code)}b'
	}
	accepted << ['Delete 3 files?', utf8_of(0x05d0) + utf8_of(0x0627), 'x'.repeat(max_summary_len),
		'é'.repeat(256)]
	for text in accepted {
		ask(mut g, ActionSpec{ action: 'a', scope: 's', summary: text }, 1)!
		assert g.pending().last().summary == text, text.bytes().hex()
	}
}

fn test_bidirectional_controls_are_refused_in_every_text() {
	mut g := gate_of(PolicyConfig{})
	for code in bidi_controls {
		control := utf8_of(code)
		for text in [control, 'a${control}b', 'a${control}', '${control}b'] {
			check_name_refused(mut g, text)
			before := state(g)
			msg := submit_err(mut g, ActionSpec{ action: 'a', scope: 's', summary: text }, 1)
			assert msg == bad_summary && state(g) == before, code.hex()
		}
	}
	// U+202F comes right after them. It is white space, which only a summary may have.
	narrow := 'a${utf8_of(0x202f)}b'
	check_name_refused(mut g, narrow)
	ask(mut g, ActionSpec{ action: 'a', scope: 's', summary: narrow }, 1)!
	assert g.pending().last().summary == narrow
}

fn test_errors_never_repeat_the_input() {
	mut g := gate_of(PolicyConfig{})
	secret := 'hunter2'
	for spec in [
		ActionSpec{ action: '${secret} x', scope: 's', summary: 'q' },
		ActionSpec{ action: 'a', scope: '${secret}\n', summary: 'q' },
		ActionSpec{ action: 'a', scope: 's', summary: '${secret}\x1b[2J' },
	] {
		msg := submit_err(mut g, spec, 1)
		assert msg != '' && !msg.contains(secret)
	}
}

fn test_once_decisions_answer_one_request() {
	for decision in [Decision.allow_once, .deny_once] {
		mut g := gate_of(PolicyConfig{})
		spec := spec_of('net.fetch', 'example.com', .critical)
		first := ask(mut g, spec, 1)!
		second := ask(mut g, spec, 2)!
		entry := g.decide(second, decision, GrantOptions{}, 3)!
		expected := AuditEntry{
			seq:        1
			kind:       answer_kind(decision == .allow_once)
			action:     'net.fetch'
			scope:      'example.com'
			risk:       .critical
			request_id: second
			at_ms:      3
		}
		assert entry == expected && g.history() == [expected]
		assert g.grants().len == 0 && g.pending().map(it.id) == [first]
		before := state(g)
		msg := decide_err(mut g, second, decision, GrantOptions{}, 4)
		assert msg == not_pending && state(g) == before
		third := ask(mut g, spec, 5)!
		assert third == 3
	}
}

fn test_grant_options_are_checked() {
	mut g := gate_of(PolicyConfig{})
	id := ask(mut g, spec_of('a', 's', .low), 1)!
	before := state(g)
	for decision in [Decision.allow_once, .deny_once] {
		for opts in [GrantOptions{ ttl_ms: 1 }, GrantOptions{ max_uses: 1 },
			GrantOptions{ max_uses: -1 }] {
			msg := decide_err(mut g, id, decision, opts, 2)
			assert msg == once_options && state(g) == before
		}
	}
	for decision in [Decision.allow_scope, .deny_scope] {
		for uses in [-1, max_uses_limit + 1] {
			msg := decide_err(mut g, id, decision, GrantOptions{ max_uses: uses }, 2)
			assert msg == bad_uses && state(g) == before
		}
		for uses in [0, 1, max_uses_limit] {
			mut fresh := g
			fresh.decide(id, decision, GrantOptions{ max_uses: uses }, 2)!
			assert fresh.grants()[0].max_uses == uses
		}
	}
}

fn test_a_grant_answers_later_submissions_of_its_pair() {
	for decision in [Decision.allow_scope, .deny_scope] {
		allow := decision == .allow_scope
		mut g := gate_of(PolicyConfig{})
		spec := spec_of('file.write', 'src', .medium)
		waiting := ask(mut g, spec, 1)!
		decided := ask(mut g, spec, 1)!
		entry := g.decide(decided, decision, GrantOptions{ ttl_ms: 100, max_uses: 9 }, 2)!
		assert entry.grant_id == 1 && entry.request_id == decided && entry.risk == .medium
		assert entry.kind == answer_kind(allow)
		top := if allow { RiskLevel.medium } else { RiskLevel.critical }
		installed := PolicyGrant{ id: 1, action: 'file.write', scope: 'src', allow: allow, max_risk: top, created_at_ms: 2, has_expiry: true, expires_at_ms: 102, max_uses: 9 }
		assert g.grants() == [installed]
		assert g.pending().map(it.id) == [waiting]

		result := g.submit(ActionSpec{ ...spec, risk: .low }, 3)!
		assert result.request_id == 0 && result.grant_id == 1
		assert result.outcome == outcome_of(allow)
		assert g.grants() == [PolicyGrant{ ...installed, uses: 1 }]
		assert g.pending().map(it.id) == [waiting]
		assert g.history().last() == AuditEntry{
			seq:      2
			kind:     grant_kind(allow)
			action:   'file.write'
			scope:    'src'
			risk:     .low
			grant_id: 1
			at_ms:    3
		}
		for other in [spec_of('file.write', 'docs', .low), spec_of('file.read', 'src', .low),
			spec_of('file.writes', 'rc', .low), spec_of('src', 'file.write', .low)] {
			ask(mut g, other, 4)!
		}
		assert g.grants()[0].uses == 1
	}
}

fn test_a_grant_goes_after_its_last_use() {
	for decision in [Decision.allow_scope, .deny_scope] {
		for uses in [1, 3] {
			mut g := gate_of(PolicyConfig{})
			spec := spec_of('a', 's', .low)
			id := install_grant(mut g, spec, decision, GrantOptions{ max_uses: uses }, 1)!
			for n in 1 .. uses + 1 {
				result := g.submit(spec, 2)!
				assert result.outcome != .pending && result.grant_id == id
				left := if n < uses { [n] } else { []int{} }
				assert g.grants().map(it.uses) == left
			}
			ask(mut g, spec, 2)!
		}
	}
}

fn test_the_use_count_of_an_unlimited_grant_stops() {
	mut g := gate_of(PolicyConfig{ max_history: 1 })
	spec := spec_of('a', 's', .low)
	install_grant(mut g, spec, .allow_scope, GrantOptions{}, 1)!
	g.policies[0] = PolicyGrant{ ...g.policies[0], uses: max_uses_limit - 1 }
	for _ in 0 .. 3 {
		result := g.submit(spec, 2)!
		assert result.outcome == .allowed_by_grant && g.grants()[0].uses == max_uses_limit
	}
	// A limited grant still ends exactly at the largest limit.
	g.policies[0] = PolicyGrant{ ...g.policies[0], max_uses: max_uses_limit, uses: max_uses_limit - 2 }
	g.submit(spec, 2)!
	assert g.grants().len == 1
	g.submit(spec, 2)!
	assert g.grants().len == 0
}

// check_stops_at submits every risk to grant id and expects answers up to rank top only.
fn check_stops_at(mut g ApprovalGate, id u64, top int) ! {
	for rank, risk in all_risks {
		result := g.submit(spec_of('a', 's', risk), 2)!
		if rank <= top {
			assert result.outcome == .allowed_by_grant && result.grant_id == id
		} else {
			assert result.outcome == .pending && result.grant_id == 0 && result.request_id > 0
			assert g.pending().last().risk == risk
		}
	}
	assert g.grants()[0].uses == top + 1 && g.pending().len == 3 - top
}

fn test_an_allow_grant_stops_at_the_risk_of_its_request() {
	for top in 0 .. 3 {
		mut g := gate_of(PolicyConfig{})
		id := install_grant(mut g, spec_of('a', 's', all_risks[top]), .allow_scope, GrantOptions{}, 1)!
		assert g.grants()[0].max_risk == all_risks[top]
		check_stops_at(mut g, id, top)!
	}
}

// decide never installs a grant above max_grant_risk, so the test raises one by hand.
fn test_max_grant_risk_stops_a_grant_with_a_higher_max_risk() {
	for top in 0 .. 3 {
		mut g := gate_of(PolicyConfig{ max_grant_risk: all_risks[top] })
		id := install_grant(mut g, spec_of('a', 's', .low), .allow_scope, GrantOptions{}, 1)!
		g.policies[0] = PolicyGrant{ ...g.policies[0], max_risk: .critical }
		check_stops_at(mut g, id, top)!
	}
}

fn test_allow_scope_is_refused_above_max_grant_risk() {
	for top in 0 .. 3 {
		for rank, risk in all_risks {
			mut g := gate_of(PolicyConfig{ max_grant_risk: all_risks[top] })
			id := ask(mut g, spec_of('a', 's', risk), 1)!
			before := state(g)
			msg := decide_err(mut g, id, .allow_scope, GrantOptions{}, 2)
			if rank <= top {
				assert msg == '' && g.grants().len == 1
				continue
			}
			assert msg == too_risky && state(g) == before
			entry := g.decide(id, .allow_once, GrantOptions{}, 2)!
			assert entry.kind == .allowed && g.grants().len == 0
		}
	}
}

fn test_the_latest_allow_decision_sets_the_risk() {
	mut g := gate_of(PolicyConfig{})
	early := ask(mut g, spec_of('a', 's', .low), 1)!
	install_grant(mut g, spec_of('a', 's', .medium), .allow_scope, GrantOptions{}, 2)!
	install_grant(mut g, spec_of('a', 's', .high), .allow_scope, GrantOptions{}, 3)!
	raised := g.submit(spec_of('a', 's', .high), 4)!
	assert raised.outcome == .allowed_by_grant && raised.grant_id == 2
	g.decide(early, .allow_scope, GrantOptions{}, 5)!
	assert g.grants().len == 1 && g.grants()[0].max_risk == .low
	ask(mut g, spec_of('a', 's', .medium), 6)!
}

fn test_a_deny_grant_from_any_risk_answers_every_risk() {
	for asked in all_risks {
		mut g := gate_of(PolicyConfig{ max_grant_risk: .low })
		id := install_grant(mut g, spec_of('a', 's', asked), .deny_scope, GrantOptions{}, 1)!
		assert !g.grants()[0].allow && g.grants()[0].max_risk == .critical
		for risk in all_risks {
			result := g.submit(spec_of('a', 's', risk), 2)!
			assert result.outcome == .denied_by_grant && result.grant_id == id && result.request_id == 0
		}
		assert g.grants()[0].uses == 4 && g.pending().len == 0
	}
}

fn test_a_deny_grant_replaces_an_allow_grant() {
	mut g := gate_of(PolicyConfig{ max_grant_risk: .low })
	allowed := install_grant(mut g, spec_of('a', 's', .low), .allow_scope, GrantOptions{}, 1)!
	install_grant(mut g, spec_of('b', 's', .low), .allow_scope, GrantOptions{}, 1)!
	g.submit(spec_of('a', 's', .low), 2)!
	denied := install_grant(mut g, spec_of('a', 's', .critical), .deny_scope, GrantOptions{}, 3)!
	assert allowed == 1 && denied == 3
	assert g.grants().map('${it.id} ${it.action} ${it.allow} ${it.uses}') == [
		'2 b true 0',
		'3 a false 0',
	]
	result := g.submit(spec_of('a', 's', .low), 4)!
	assert result.outcome == .denied_by_grant && result.grant_id == denied
}

fn test_an_allow_decision_replaces_a_deny_grant() {
	mut g := gate_of(PolicyConfig{})
	spec := spec_of('a', 's', .low)
	first := ask(mut g, spec, 1)!
	second := ask(mut g, spec, 1)!
	g.decide(first, .deny_scope, GrantOptions{ ttl_ms: 5, max_uses: 2 }, 2)!
	g.decide(second, .allow_scope, GrantOptions{}, 3)!
	assert g.grants() == [PolicyGrant{ id: 2, action: 'a', scope: 's', allow: true, max_risk: .low, created_at_ms: 3 }]
	result := g.submit(spec, 100)!
	assert result.outcome == .allowed_by_grant && result.grant_id == 2
}

fn test_a_grant_expires_at_its_deadline() {
	for decision in [Decision.allow_scope, .deny_scope] {
		mut base := gate_of(PolicyConfig{})
		spec := spec_of('a', 's', .low)
		install_grant(mut base, spec, decision, GrantOptions{ ttl_ms: 50 }, 10)!
		mut alive := base
		result := alive.submit(spec, 59)!
		assert result.outcome != .pending && alive.grants().len == 1
		mut gone := base
		ask(mut gone, spec, 60)!
		assert gone.grants().len == 0 && gone.history().len == 1
		mut swept := base
		count := swept.sweep(60)!
		assert count == 0 && swept.grants().len == 0
	}
}

fn test_a_request_expires_at_its_deadline() {
	mut base := gate_of(PolicyConfig{ default_request_ttl_ms: 50 })
	a := ask(mut base, spec_of('a', 's', .high), 10)!
	b := ask(mut base, spec_of('b', 's', .low), 20)!
	mut early := base
	entry := early.decide(a, .allow_once, GrantOptions{}, 59)!
	assert entry.request_id == a && early.pending().map(it.id) == [b]

	mut late := base
	before := state(late)
	for decision in all_decisions {
		msg := decide_err(mut late, a, decision, GrantOptions{}, 60)
		assert msg == not_pending && state(late) == before
	}
	assert late.pending().map(it.id) == [a, b]
	count := late.sweep(60)!
	assert count == 1 && late.pending().map(it.id) == [b]
	assert late.history() == [AuditEntry{ seq: 1, kind: .expired, action: 'a', scope: 's', risk: .high, request_id: a, at_ms: 60 }]

	mut both := base
	all := both.sweep(1000)!
	assert all == 2 && both.pending().len == 0
	assert both.history().map('${it.seq} ${it.request_id} ${it.at_ms}') == ['1 1 1000', '2 2 1000']
	none_left := both.sweep(1000)!
	assert none_left == 0 && both.history().len == 2
}

fn test_deadlines_stop_at_max_u64() {
	start := max_u64 - 10
	mut g := new_gate(PolicyConfig{}, start)!
	spec := ActionSpec{ ...spec_of('a', 's', .low), ttl_ms: max_u64 }
	install_grant(mut g, spec, .allow_scope, GrantOptions{ ttl_ms: 11 }, start)!
	ask(mut g, ActionSpec{ ...spec_of('b', 's', .low), ttl_ms: 11 }, start)!
	ask(mut g, ActionSpec{ ...spec_of('c', 's', .low), ttl_ms: 10 }, start)!
	ask(mut g, ActionSpec{ ...spec_of('d', 's', .low), ttl_ms: 9 }, start)!
	assert g.pending().map(it.expires_at_ms) == [max_u64, max_u64, max_u64 - 1]
	assert g.grants()[0].expires_at_ms == max_u64
	swept := g.sweep(max_u64 - 1)!
	assert swept == 1 && g.grants().len == 1
	rest := g.sweep(max_u64)!
	assert rest == 2 && g.grants().len == 0
}

fn test_submit_refuses_an_expiry_at_max_u64() {
	for default_ttl in [u64(0), 1, max_u64] {
		mut g := new_gate(PolicyConfig{ default_request_ttl_ms: default_ttl }, max_u64 - 1)!
		install_grant(mut g, spec_of('ok', 's', .low), .allow_scope, GrantOptions{}, max_u64 - 1)!
		ask(mut g, ActionSpec{ ...spec_of('a', 's', .low), ttl_ms: 1 }, max_u64 - 1)!
		before, waiting, granted, recorded := state(g), g.pending(), g.grants(), g.history()
		assert waiting.len == 1 && waiting[0].expires_at_ms == max_u64
		assert granted.len == 1 && recorded.len == 1
		for ttl in [u64(0), 1, max_u64] {
			if ttl == 0 && default_ttl == 0 { continue }
			msg := submit_err(mut g, ActionSpec{ ...spec_of('b', 's', .low), ttl_ms: ttl }, max_u64)
			assert msg == no_later_time && state(g) == before
			assert g.pending() == waiting && g.grants() == granted && g.history() == recorded
		}
		// An answer by a grant creates no request, so the ttl does not matter.
		result := g.submit(ActionSpec{ ...spec_of('ok', 's', .low), ttl_ms: 1 }, max_u64)!
		assert result.outcome == .allowed_by_grant && g.pending().len == 0
		assert g.history().map(it.kind) == [.allowed, .expired, .allowed_by_grant]
	}
}

fn test_decide_refuses_a_grant_with_an_expiry_at_max_u64() {
	mut base := new_gate(PolicyConfig{ default_request_ttl_ms: 0 }, max_u64)!
	first := ask(mut base, spec_of('a', 's', .low), max_u64)!
	second := ask(mut base, spec_of('a', 's', .low), max_u64)!
	base.decide(first, .deny_scope, GrantOptions{}, max_u64)!
	before, waiting, granted, recorded := state(base), base.pending(), base.grants(), base.history()
	assert waiting.len == 1 && waiting[0].id == second && granted.len == 1 && recorded.len == 1
	for decision in [Decision.allow_scope, .deny_scope] {
		mut g := base
		for opts in [GrantOptions{ ttl_ms: 1 }, GrantOptions{ ttl_ms: max_u64, max_uses: 1 }] {
			msg := decide_err(mut g, second, decision, opts, max_u64)
			assert msg == no_later_time && state(g) == before
			assert g.pending() == waiting && g.grants() == granted && g.history() == recorded
		}
		entry := g.decide(second, decision, GrantOptions{}, max_u64)!
		assert entry.grant_id == 2 && g.pending().len == 0 && g.history().len == 2
		assert g.grants().map(it.id) == [u64(2)]
	}
}

fn test_entries_without_an_expiry_are_accepted_at_max_u64() {
	mut g := new_gate(PolicyConfig{ default_request_ttl_ms: 0 }, max_u64)!
	for i, decision in all_decisions {
		spec := spec_of('a${i}', 's', .low)
		id := ask(mut g, spec, max_u64)!
		assert g.pending().len == 1 && !g.pending()[0].has_expiry && g.pending()[0].expires_at_ms == 0
		count := g.sweep(max_u64)!
		assert count == 0 && g.pending().len == 1
		entry := g.decide(id, decision, GrantOptions{}, max_u64)!
		assert entry.at_ms == max_u64 && g.pending().len == 0
	}
	count := g.sweep(max_u64)!
	assert count == 0 && g.grants().map(it.action) == ['a1', 'a3']
	assert g.grants().all(!it.has_expiry && it.expires_at_ms == 0)
	assert g.history().map(it.kind) == [.allowed, .allowed, .denied, .denied]
}

fn test_a_full_queue_refuses_new_requests() {
	mut g := gate_of(PolicyConfig{ max_pending: 2, default_request_ttl_ms: 0 })
	install_grant(mut g, spec_of('ok', 's', .low), .allow_scope, GrantOptions{}, 1)!
	ask(mut g, ActionSpec{ ...spec_of('a', 's', .low), ttl_ms: 10 }, 1)!
	ask(mut g, spec_of('b', 's', .low), 1)!
	before := state(g)
	msg := submit_err(mut g, spec_of('c', 's', .low), 10)
	assert msg == queue_full && state(g) == before
	result := g.submit(spec_of('ok', 's', .low), 10)!
	assert result.outcome == .allowed_by_grant && g.pending().len == 2
	id := ask(mut g, spec_of('c', 's', .low), 11)! // The request from 1 has expired.
	assert id == 4 && g.pending().map(it.action) == ['b', 'c']
}

fn test_full_grants_refuse_a_new_pair() {
	mut base := gate_of(PolicyConfig{ max_grants: 2 })
	install_grant(mut base, spec_of('a', 's', .low), .allow_scope, GrantOptions{ ttl_ms: 10 }, 1)!
	b := ask(mut base, spec_of('b', 's', .low), 1)!
	again := ask(mut base, spec_of('b', 's', .low), 1)!
	base.decide(b, .allow_scope, GrantOptions{}, 1)!
	c := ask(mut base, spec_of('c', 's', .low), 1)!
	before := state(base)
	for decision in [Decision.allow_scope, .deny_scope] {
		mut g := base
		msg := decide_err(mut g, c, decision, GrantOptions{}, 10)
		assert msg == grants_full && state(g) == before
		g.decide(again, decision, GrantOptions{}, 10)!
		assert g.grants().map(it.action) == ['a', 'b'] && g.grants()[1].id == 3
		g.decide(c, decision, GrantOptions{}, 11)! // The grant for a has expired.
		assert g.grants().map(it.action) == ['b', 'c']
	}
}

fn test_the_largest_gate_holds_its_limits() {
	mut g := gate_of(PolicyConfig{
		max_pending: max_pending_limit
		max_grants:  max_grants_limit
		max_history: max_history_limit
	})
	for i in 0 .. max_grants_limit {
		install_grant(mut g, spec_of('a${i}', 's', .low), .allow_scope, GrantOptions{}, 1)!
	}
	assert g.grants().len == max_grants_limit && g.history().len == max_grants_limit
	for i in 0 .. max_pending_limit {
		ask(mut g, spec_of('w${i}', 's', .low), 1)!
	}
	before := state(g)
	full := submit_err(mut g, spec_of('more', 's', .low), 1)
	assert full == queue_full && state(g) == before
	last := g.pending().last().id
	over := decide_err(mut g, last, .allow_scope, GrantOptions{}, 1)
	assert over == grants_full && state(g) == before
	for i in 0 .. max_grants_limit + 1 {
		g.submit(spec_of('a${i % max_grants_limit}', 's', .low), 1)!
	}
	kept := g.history()
	assert kept.len == max_history_limit && kept[0].seq == 2 && kept.last().seq == u64(max_history_limit + 1)
}

fn test_history_keeps_the_newest_entries() {
	mut g := gate_of(PolicyConfig{ max_history: 3, default_request_ttl_ms: 10 })
	for i in 0 .. 5 {
		ask(mut g, spec_of('a${i}', 's', .low), 1)!
	}
	g.decide(5, .deny_once, GrantOptions{}, 2)!
	assert g.history().map(it.seq) == [u64(1)]
	g.sweep(11)!
	assert g.history().map('${it.seq} ${it.action}') == ['3 a1', '4 a2', '5 a3']

	mut off := gate_of(PolicyConfig{ max_history: 0 })
	spec := spec_of('a', 's', .low)
	for n in 1 .. 4 {
		id := ask(mut off, spec, 1)!
		entry := off.decide(id, .allow_once, GrantOptions{}, 1)!
		assert entry.seq == u64(n) && entry.request_id == id && off.history().len == 0
	}
}

fn test_cancel_request() {
	mut g := gate_of(PolicyConfig{ default_request_ttl_ms: 0 })
	a := ask(mut g, spec_of('a', 's', .critical), 1)!
	b := ask(mut g, ActionSpec{ ...spec_of('b', 's', .low), ttl_ms: 10 }, 1)!
	c := ask(mut g, spec_of('c', 's', .low), 1)!
	canceled := g.cancel_request(a, 5)!
	assert canceled && g.pending().map(it.id) == [b, c]
	assert g.history() == [AuditEntry{ seq: 1, kind: .canceled, action: 'a', scope: 's', risk: .critical, request_id: a, at_ms: 5 }]
	again := g.cancel_request(a, 6)!
	assert !again && g.history().len == 1 && g.last_now_ms == 6
	// The request has expired by then, which is what gets recorded.
	expired := g.cancel_request(b, 11)!
	assert !expired && g.pending().map(it.id) == [c]
	assert g.history().map(it.kind) == [AuditKind.canceled, .expired]
	before := state(g)
	mut msg := cancel_err(mut g, 0, 12)
	assert msg == zero_request && state(g) == before
	msg = decide_err(mut g, 0, .allow_once, GrantOptions{}, 12)
	assert msg == zero_request && state(g) == before
	msg = decide_err(mut g, 99, .allow_once, GrantOptions{}, 12)
	assert msg == not_pending && state(g) == before
}

fn test_revoke_grant() {
	mut g := gate_of(PolicyConfig{})
	a := install_grant(mut g, spec_of('a', 's', .low), .allow_scope, GrantOptions{}, 1)!
	b := install_grant(mut g, spec_of('b', 's', .low), .deny_scope, GrantOptions{ ttl_ms: 10 }, 1)!
	c := install_grant(mut g, spec_of('c', 't', .high), .allow_scope, GrantOptions{}, 1)!
	revoked := g.revoke_grant(c, 5)!
	assert revoked && g.grants().map(it.id) == [a, b]
	assert g.history().last() == AuditEntry{ seq: 4, kind: .grant_revoked, action: 'c', scope: 't', risk: .high, grant_id: c, at_ms: 5 }
	again := g.revoke_grant(c, 6)!
	assert !again && g.history().len == 4 && g.last_now_ms == 6
	ask(mut g, spec_of('c', 't', .high), 7)!
	expired := g.revoke_grant(b, 11)!
	assert !expired && g.history().len == 4
	assert g.grants().map(it.id) == [a]
	before := state(g)
	msg := revoke_err(mut g, 0, 12)
	assert msg == zero_grant && state(g) == before
}

fn test_time_must_not_go_back() {
	mut base := gate_of(PolicyConfig{})
	install_grant(mut base, spec_of('a', 's', .low), .allow_scope, GrantOptions{}, 1)!
	for op in all_ops {
		mut g := base
		g.sweep(50)!
		before := state(g)
		for now in [u64(0), 49] {
			msg := call(mut g, op, now)
			assert msg == time_back, op
			assert state(g) == before, op
		}
		msg := call(mut g, op, 50)
		expected := if op == 'decide' { not_pending } else { '' }
		assert msg == expected, op
	}
}

fn test_unnamed_enum_values_are_refused() {
	mut g := gate_of(PolicyConfig{})
	id := ask(mut g, spec_of('a', 's', .low), 1)!
	install_grant(mut g, spec_of('b', 's', .low), .deny_scope, GrantOptions{}, 1)!
	before := state(g)
	for number in [4, 9, -1] {
		risk := unsafe { RiskLevel(number) }
		fresh := submit_err(mut g, spec_of('c', 's', risk), 2)
		matched := submit_err(mut g, spec_of('b', 's', risk), 2)
		assert fresh == bad_risk && matched == bad_risk && state(g) == before
		decision := unsafe { Decision(number) }
		msg := decide_err(mut g, id, decision, GrantOptions{}, 2)
		assert msg == bad_decision && state(g) == before
	}
}

fn test_ids_run_out_without_wrapping() {
	mut g := gate_of(PolicyConfig{})
	g.next_request_id = max_u64 - 1
	g.next_grant_id = max_u64
	spec := spec_of('a', 's', .low)
	first := ask(mut g, spec, 1)!
	second := ask(mut g, spec_of('b', 's', .low), 1)!
	assert first == max_u64 - 1 && second == max_u64 && g.next_request_id == 0
	mut before := state(g)
	mut msg := submit_err(mut g, spec_of('c', 's', .low), 2)
	assert msg == requests_used && state(g) == before
	entry := g.decide(first, .allow_scope, GrantOptions{}, 2)!
	assert entry.grant_id == max_u64 && g.next_grant_id == 0
	before = state(g)
	msg = decide_err(mut g, second, .deny_scope, GrantOptions{}, 3)
	assert msg == grants_used && state(g) == before
	result := g.submit(spec, 3)!
	assert result.outcome == .allowed_by_grant

	g.next_audit_seq = max_u64
	last := g.submit(spec, 4)!
	assert last.grant_id == max_u64 && g.history().last().seq == max_u64 && g.next_audit_seq == 0
	before = state(g)
	msg = submit_err(mut g, spec, 5)
	assert msg == audit_used && state(g) == before
	msg = decide_err(mut g, second, .deny_once, GrantOptions{}, 5)
	assert msg == audit_used && state(g) == before
	msg = revoke_err(mut g, max_u64, 5)
	assert msg == audit_used && state(g) == before
}

// populated has request 1 (expiring at 101), request 3, grant 1 for 'g' and one entry.
fn populated() !ApprovalGate {
	mut g := gate_of(PolicyConfig{ default_request_ttl_ms: 0, max_history: 2 })
	ask(mut g, ActionSpec{ ...spec_of('a', 's', .low), ttl_ms: 100 }, 1)!
	install_grant(mut g, spec_of('g', 's', .low), .allow_scope, GrantOptions{ max_uses: 2 }, 2)!
	ask(mut g, spec_of('b', 's', .low), 3)!
	return g
}

// Each change gets a fresh copy, so no earlier change has already separated its storage.
fn test_every_change_leaves_the_original_alone() {
	base := populated()!
	before := state(base)

	mut queuing := base
	ask(mut queuing, spec_of('c', 's', .low), 5)!
	assert state(base) == before && queuing.pending().len == 3

	mut using := base
	using.submit(spec_of('g', 's', .low), 5)!
	assert state(base) == before && using.grants()[0].uses == 1 && using.history().len == 2

	mut sweeping := base
	swept := sweeping.sweep(101)!
	assert state(base) == before && swept == 1 && sweeping.pending().len == 1

	for decision in all_decisions {
		mut deciding := base
		deciding.decide(1, decision, GrantOptions{}, 5)!
		assert state(base) == before && deciding.pending().len == 1
	}

	mut canceling := base
	canceled := canceling.cancel_request(3, 5)!
	assert state(base) == before && canceled && canceling.pending().len == 1

	mut revoking := base
	revoked := revoking.revoke_grant(1, 5)!
	assert state(base) == before && revoked && revoking.grants().len == 0
}

fn test_two_copies_that_grow_stay_apart() {
	mut base := gate_of(PolicyConfig{})
	for action in ['a', 'b', 'c', 'left', 'right'] {
		ask(mut base, spec_of(action, 's', .low), 1)!
	}
	// Three entries in an array that grows by doubling leave spare capacity for a fourth.
	for id in [u64(1), 2, 3] {
		base.decide(id, .allow_scope, GrantOptions{}, 2)!
	}
	mut left := base
	mut right := base
	left.decide(4, .allow_scope, GrantOptions{}, 3)!
	right.decide(5, .deny_scope, GrantOptions{}, 3)!
	assert left.history().last().action == 'left' && right.history().last().action == 'right'
	assert left.grants().last().action == 'left' && right.grants().last().action == 'right'
	ask(mut left, spec_of('x', 's', .low), 4)!
	ask(mut right, spec_of('y', 's', .low), 4)!
	assert left.pending().map(it.action) == ['right', 'x']
	assert right.pending().map(it.action) == ['left', 'y']
	assert base.history().len == 3 && base.grants().len == 3 && base.pending().len == 2
}

fn test_returned_arrays_are_copies() {
	base := populated()!
	before := state(base)
	mut requests := base.pending()
	requests[0] = PendingRequest{}
	mut policies := base.grants()
	policies[0] = PolicyGrant{}
	mut entries := base.history()
	entries[0] = AuditEntry{}
	assert state(base) == before
}

struct Lcg {
mut:
	state u64
}

fn (mut r Lcg) below(n int) int {
	r.state = r.state * u64(6364136223846793005) + u64(1442695040888963407)
	return int((r.state >> 33) % u64(n))
}

// pick returns a listed id, or sometimes any id up to one that was never handed out.
fn (mut r Lcg) pick(listed []u64, issued int) u64 {
	if listed.len > 0 && r.below(4) > 0 { return listed[r.below(listed.len)] }
	return u64(1 + r.below(issued + 1))
}

// The model never deletes anything. What is live follows from the recorded facts and the time,
// where the gate removes requests and grants as it goes.
struct ModelRequest {
	action   string
	risk     int
	deadline u64 // 0 for never.
mut:
	closed bool
}

struct ModelGrant {
	action   string
	allow    bool
	deadline u64 // 0 for never.
	max_risk int // Its index in all_risks.
	max_uses int // 0 for no limit.
mut:
	uses   int
	closed bool
}

struct Model {
	config PolicyConfig
mut:
	requests []ModelRequest // Request n is at n - 1, and so are grants.
	grants   []ModelGrant
	events   []string
}

fn (m &Model) live_requests(now u64) []u64 {
	mut ids := []u64{}
	for i, r in m.requests {
		if !r.closed && (r.deadline == 0 || r.deadline > now) {
			ids << u64(i + 1)
		}
	}
	return ids
}

fn (m &Model) live_grants(now u64) []u64 {
	mut ids := []u64{}
	for i, p in m.grants {
		used_up := p.max_uses > 0 && p.uses == p.max_uses
		if !p.closed && !used_up && (p.deadline == 0 || p.deadline > now) {
			ids << u64(i + 1)
		}
	}
	return ids
}

fn (m &Model) grant_for(action string, now u64) u64 {
	for id in m.live_grants(now) {
		if m.grants[id - 1].action == action {
			return id
		}
	}
	return 0
}

fn (mut m Model) event(kind AuditKind, action string, risk int, request_id u64, grant_id u64, now u64) {
	seq := m.events.len + 1
	m.events << '${seq} ${kind} ${action} ${all_risks[risk]} ${request_id} ${grant_id} ${now}'
}

// expire records the requests that a successful call finds expired.
fn (mut m Model) expire(now u64) int {
	live := m.live_requests(now)
	mut count := 0
	for i in 0 .. m.requests.len {
		id := u64(i + 1)
		if !m.requests[i].closed && id !in live {
			m.requests[i].closed = true
			m.event(.expired, m.requests[i].action, m.requests[i].risk, id, 0, now)
			count++
		}
	}
	return count
}

fn (mut m Model) check_submit(mut g ApprovalGate, mut r Lcg, now u64) ! {
	action := 'a${r.below(5)}'
	risk := r.below(4)
	ttl := u64(r.below(3) * r.below(40))
	spec := ActionSpec{ ...spec_of(action, 's', all_risks[risk]), ttl_ms: ttl }
	id := m.grant_for(action, now)
	answered := id > 0 && (!m.grants[id - 1].allow || risk <= m.grants[id - 1].max_risk)
	if !answered && m.live_requests(now).len == m.config.max_pending {
		before := state(g)
		msg := submit_err(mut g, spec, now)
		assert msg == queue_full && state(g) == before
		return
	}
	result := g.submit(spec, now)!
	m.expire(now)
	if answered {
		allow := m.grants[id - 1].allow
		m.grants[id - 1].uses++
		m.event(grant_kind(allow), action, risk, 0, id, now)
		assert result.outcome == outcome_of(allow)
		assert result.grant_id == id && result.request_id == 0
		return
	}
	wait := if ttl > 0 { ttl } else { m.config.default_request_ttl_ms }
	m.requests << ModelRequest{
		action:   action
		risk:     risk
		deadline: if wait > 0 {
			now + wait
		} else {
			u64(0)
		}
	}
	assert result.outcome == .pending && result.request_id == u64(m.requests.len) && result.grant_id == 0
}

fn (mut m Model) check_decide(mut g ApprovalGate, mut r Lcg, now u64) ! {
	pick := r.pick(g.pending().map(it.id), m.requests.len)
	decision := all_decisions[r.below(4)]
	scoped := decision == .allow_scope || decision == .deny_scope
	allow := decision == .allow_once || decision == .allow_scope
	ttl := if scoped { u64(r.below(2) * r.below(60)) } else { u64(0) }
	uses := if scoped { r.below(4) } else { 0 }
	opts := GrantOptions{ ttl_ms: ttl, max_uses: uses }
	mut expected := ''
	if pick !in m.live_requests(now) {
		expected = not_pending
	} else if decision == .allow_scope && m.requests[pick - 1].risk > all_risks.index(m.config.max_grant_risk) {
		expected = too_risky
	} else if scoped && m.grant_for(m.requests[pick - 1].action, now) == 0
		&& m.live_grants(now).len == m.config.max_grants {
		expected = grants_full
	}
	if expected != '' {
		before := state(g)
		msg := decide_err(mut g, pick, decision, opts, now)
		assert msg == expected && state(g) == before
		return
	}
	entry := g.decide(pick, decision, opts, now)!
	m.expire(now)
	asked := m.requests[pick - 1]
	m.requests[pick - 1].closed = true
	mut grant_id := u64(0)
	if scoped {
		replaced := m.grant_for(asked.action, now)
		if replaced > 0 {
			m.grants[replaced - 1].closed = true
		}
		m.grants << ModelGrant{
			action:   asked.action
			allow:    allow
			max_risk: if allow { asked.risk } else { 3 }
			max_uses: uses
			deadline: if ttl > 0 {
				now + ttl
			} else {
				u64(0)
			}
		}
		grant_id = u64(m.grants.len)
	}
	m.event(answer_kind(allow), asked.action, asked.risk, pick, grant_id, now)
	assert line_of(entry) == m.events.last()
}

fn (mut m Model) check_removal(mut g ApprovalGate, mut r Lcg, now u64) ! {
	if r.below(2) == 0 {
		id := r.pick(g.pending().map(it.id), m.requests.len)
		found := id in m.live_requests(now)
		canceled := g.cancel_request(id, now)!
		m.expire(now)
		if found {
			m.requests[id - 1].closed = true
			m.event(.canceled, m.requests[id - 1].action, m.requests[id - 1].risk, id, 0, now)
		}
		assert canceled == found
		return
	}
	id := r.pick(g.grants().map(it.id), m.grants.len)
	found := id in m.live_grants(now)
	revoked := g.revoke_grant(id, now)!
	m.expire(now)
	if found {
		m.grants[id - 1].closed = true
		m.event(.grant_revoked, m.grants[id - 1].action, m.grants[id - 1].max_risk, 0, id, now)
	}
	assert revoked == found
}

fn line_of(e AuditEntry) string {
	return '${e.seq} ${e.kind} ${e.action} ${e.risk} ${e.request_id} ${e.grant_id} ${e.at_ms}'
}

// check_same compares everything the gate shows with the model as of its last successful call.
fn (m &Model) check_same(g ApprovalGate) {
	now := g.last_now_ms
	assert g.pending().map(it.id) == m.live_requests(now)
	assert g.grants().map(it.id) == m.live_grants(now)
	for p in g.grants() {
		same := m.grants[p.id - 1]
		assert p.action == same.action && p.allow == same.allow && p.uses == same.uses
		assert p.max_risk == all_risks[same.max_risk] && p.max_uses == same.max_uses
		assert p.expires_at_ms == same.deadline && p.has_expiry == (same.deadline > 0)
	}
	first := if m.events.len > m.config.max_history {
		m.events.len - m.config.max_history
	} else {
		0
	}
	assert g.history().map(line_of(it)) == m.events[first..]
}

fn test_random_operations_match_a_model_that_never_deletes() {
	mut kinds := map[string]int{}
	histories := [0, 1, 7, 40]
	ttls := [u64(0), 25, 60]
	for round in 0 .. 12 {
		config := PolicyConfig{
			max_pending:            2 + round % 5
			max_grants:             1 + round % 4
			max_history:            histories[round % 4]
			default_request_ttl_ms: ttls[round % 3]
			max_grant_risk:         all_risks[round % 3]
		}
		mut r := Lcg{ state: u64(round + 1) }
		mut g := gate_of(config)
		mut m := Model{ config: config }
		mut now := u64(0)
		for _ in 0 .. 500 {
			// A failed call leaves the gate's clock alone, so now can run ahead of it.
			now += u64(r.below(6))
			op := r.below(10)
			if op < 5 {
				m.check_submit(mut g, mut r, now)!
			} else if op < 8 {
				m.check_decide(mut g, mut r, now)!
			} else if op == 8 {
				m.check_removal(mut g, mut r, now)!
			} else {
				swept := g.sweep(now)!
				expired := m.expire(now)
				assert swept == expired
			}
			m.check_same(g)
		}
		for line in m.events {
			kinds[line.split(' ')[1]]++
		}
	}
	for kind in ['allowed', 'allowed_by_grant', 'denied', 'denied_by_grant', 'expired', 'canceled',
		'grant_revoked'] {
		assert kinds[kind] >= 20, kind
	}
}
