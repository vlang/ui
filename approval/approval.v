// Module approval decides which actions need a person's answer: it queues requests, keeps scoped
// allow and deny grants, and records what was decided. The caller passes in the time.
module approval

pub const max_pending_limit = 128 // Upper limit of PolicyConfig.max_pending.
pub const max_grants_limit = 256 // Upper limit of PolicyConfig.max_grants.
pub const max_history_limit = 512 // Upper limit of PolicyConfig.max_history.
pub const max_id_len = 128 // Bytes in an action or a scope.
pub const max_summary_len = 512 // Bytes in a summary.
pub const max_uses_limit = 1_000_000 // Upper limit of GrantOptions.max_uses.

// RiskLevel is the caller's judgment of an action. No grant ever allows .critical. The first value
// of each enum here allows nothing, because a field that was left out has that value.
pub enum RiskLevel {
	critical
	high
	medium
	low
}

// GateOutcome is the answer to submit.
pub enum GateOutcome {
	pending
	denied_by_grant
	allowed_by_grant
}

// Decision is a person's answer. The two scope decisions also answer later submissions.
pub enum Decision {
	deny_once
	deny_scope
	allow_once
	allow_scope
}

// AuditKind is what happened to a request, a submission or a grant.
pub enum AuditKind {
	denied
	denied_by_grant
	expired
	canceled
	grant_revoked
	allowed
	allowed_by_grant
}

// PolicyConfig bounds a gate. new_gate refuses values out of range.
pub struct PolicyConfig {
pub:
	max_pending            int       = 64     // 1 to max_pending_limit.
	max_grants             int       = 128    // 1 to max_grants_limit.
	max_history            int       = 256    // 0 to max_history_limit. The oldest entries go first.
	default_request_ttl_ms u64       = 60_000 // For requests without ttl_ms. 0 means no expiry.
	max_grant_risk         RiskLevel = .high  // The highest risk a grant allows, never .critical.
}

// ActionSpec is one action that wants to run. A grant applies to equal actions with equal scopes.
pub struct ActionSpec {
pub:
	action  string    // What it does, such as file.delete. UTF-8 without white space or controls.
	scope   string    // What it does that to, such as a folder or a host, under the same rules.
	risk    RiskLevel // .critical if left out.
	summary string    // One line of UTF-8 for the person who decides.
	ttl_ms  u64       // 0 means PolicyConfig.default_request_ttl_ms.
}

// GrantOptions limits the grant of a scope decision. The other decisions take GrantOptions{} only.
pub struct GrantOptions {
pub:
	ttl_ms   u64 // 0 means no expiry.
	max_uses int // 0 means no limit, otherwise 1 to max_uses_limit submissions.
}

// PendingRequest is a submission that waits for a decision.
pub struct PendingRequest {
pub:
	id            u64
	action        string
	scope         string
	risk          RiskLevel
	summary       string
	created_at_ms u64
	has_expiry    bool
	expires_at_ms u64 // Expired from this time on.
}

// PolicyGrant answers submissions of its action and scope. There is at most one for each pair.
pub struct PolicyGrant {
pub:
	id            u64
	action        string
	scope         string
	allow         bool      // false denies.
	max_risk      RiskLevel // The highest risk it answers: the request's own, or .critical to deny.
	created_at_ms u64
	has_expiry    bool
	expires_at_ms u64 // Expired from this time on.
	max_uses      int
	uses          int // Submissions answered so far. Stops at max_uses_limit.
}

// SubmitResult has a request_id if the outcome is .pending and a grant_id otherwise.
pub struct SubmitResult {
pub:
	outcome    GateOutcome
	request_id u64
	grant_id   u64
}

// AuditEntry records one event. An id that does not apply is 0.
pub struct AuditEntry {
pub:
	seq        u64
	kind       AuditKind
	action     string
	scope      string
	risk       RiskLevel // For .grant_revoked, the max_risk of the grant.
	request_id u64
	grant_id   u64
	at_ms      u64 // The now_ms of the call that recorded it.
}

// ApprovalGate is the queue, the grants and the history. Construct it with new_gate:
// ApprovalGate{} fails closed, and so does one decoded from JSON, which skips every field.
pub struct ApprovalGate {
	initialized bool         @[skip]
	config      PolicyConfig @[skip]
mut:
	// All three are oldest first. Value copies share them, so no call changes them in place.
	requests        []PendingRequest @[skip]
	policies        []PolicyGrant    @[skip]
	entries         []AuditEntry     @[skip]
	next_request_id u64              @[skip] // This and the next two are 0 once max_u64 has been handed out.
	next_grant_id   u64              @[skip]
	next_audit_seq  u64              @[skip]
	last_now_ms     u64              @[skip]
}

// new_gate creates an empty gate whose clock starts at start_ms.
pub fn new_gate(config PolicyConfig, start_ms u64) !ApprovalGate {
	check_range('max_pending', config.max_pending, 1, max_pending_limit)!
	check_range('max_grants', config.max_grants, 1, max_grants_limit)!
	check_range('max_history', config.max_history, 0, max_history_limit)!
	if config.max_grant_risk !in [.low, .medium, .high]! {
		return error('approval: max_grant_risk must be low, medium or high')
	}
	return ApprovalGate{ initialized: true, config: config, next_request_id: 1, next_grant_id: 1, next_audit_seq: 1, last_now_ms: start_ms }
}

// sweep drops what has expired by now_ms and returns how many requests that were.
pub fn (mut g ApprovalGate) sweep(now_ms u64) !int {
	next := g.swept(now_ms)!
	count := g.requests.len - next.requests.len
	g = next
	return count
}

// submit answers an action from a matching grant, or else queues it for a decision. A deny grant
// answers every risk. An allow grant leaves a risk above its own limit or the gate's to a person.
pub fn (mut g ApprovalGate) submit(spec ActionSpec, now_ms u64) !SubmitResult {
	mut next := g.swept(now_ms)!
	check_text('action', spec.action, max_id_len, false)!
	check_text('scope', spec.scope, max_id_len, false)!
	check_text('summary', spec.summary, max_summary_len, true)!
	if spec.risk !in [.low, .medium, .high, .critical]! { return error('approval: unknown risk') }
	rank, gate_rank := risk_rank(spec.risk), risk_rank(next.config.max_grant_risk)
	for i, grant in next.policies {
		if grant.action != spec.action || grant.scope != spec.scope { continue }
		if grant.allow && (rank > risk_rank(grant.max_risk) || rank > gate_rank) { break }
		kind := if grant.allow { AuditKind.allowed_by_grant } else { AuditKind.denied_by_grant }
		next.record(AuditEntry{ kind: kind, action: spec.action, scope: spec.scope, risk: spec.risk, grant_id: grant.id })!
		next.use_grant(i)
		g = next
		if grant.allow { return SubmitResult{ outcome: .allowed_by_grant, grant_id: grant.id } }
		return SubmitResult{ outcome: .denied_by_grant, grant_id: grant.id }
	}
	if next.requests.len >= next.config.max_pending { return error('approval: the queue is full') }
	id := next.next_request_id
	if id == 0 { return error('approval: every request id has been used') }
	ttl_ms := if spec.ttl_ms > 0 { spec.ttl_ms } else { next.config.default_request_ttl_ms }
	expires_at_ms := deadline(now_ms, ttl_ms)!
	next.requests << PendingRequest{id, spec.action, spec.scope, spec.risk, spec.summary, now_ms, ttl_ms > 0, expires_at_ms}
	next.next_request_id++ // Wraps to 0 after max_u64, like the other two counters.
	g = next
	return SubmitResult{ outcome: .pending, request_id: id }
}

// decide answers a pending request and returns the recorded entry. A scope decision also installs
// a grant, in place of any earlier one for the same action and scope.
pub fn (mut g ApprovalGate) decide(request_id u64, decision Decision, opts GrantOptions, now_ms u64) !AuditEntry {
	mut next := g.swept(now_ms)!
	if decision !in [.allow_once, .allow_scope, .deny_once, .deny_scope]! {
		return error('approval: unknown decision')
	}
	scoped := decision in [.allow_scope, .deny_scope]!
	allow := decision in [.allow_once, .allow_scope]!
	if !scoped && (opts.ttl_ms != 0 || opts.max_uses != 0) {
		return error('approval: only a scope decision takes grant options')
	}
	check_range('max_uses', opts.max_uses, 0, max_uses_limit)!
	found := next.take_request(request_id)!
	if found.len == 0 { return error('approval: the request is not pending') }
	if scoped && allow && risk_rank(found[0].risk) > risk_rank(next.config.max_grant_risk) {
		return error('approval: the risk is too high for a grant')
	}
	grant_id := if scoped { next.install(found[0], allow, opts)! } else { u64(0) }
	kind := if allow { AuditKind.allowed } else { AuditKind.denied }
	entry := next.record_request(kind, found[0], grant_id)!
	g = next
	return entry
}

// cancel_request withdraws a pending request and reports whether it was still pending.
pub fn (mut g ApprovalGate) cancel_request(request_id u64, now_ms u64) !bool {
	mut next := g.swept(now_ms)!
	found := next.take_request(request_id)!
	for request in found { next.record_request(.canceled, request, 0)! }
	g = next
	return found.len > 0
}

// revoke_grant removes a grant and reports whether it was still there.
pub fn (mut g ApprovalGate) revoke_grant(grant_id u64, now_ms u64) !bool {
	mut next := g.swept(now_ms)!
	if grant_id == 0 { return error('approval: grant_id must not be 0') }
	found := next.policies.filter(it.id == grant_id)
	for grant in found {
		next.record(AuditEntry{ kind: .grant_revoked, action: grant.action, scope: grant.scope, risk: grant.max_risk, grant_id: grant_id })!
	}
	next.policies = next.policies.filter(it.id != grant_id)
	g = next
	return found.len > 0
}

// is_initialized reports whether new_gate made this gate.
pub fn (g &ApprovalGate) is_initialized() bool { return g.initialized }

// pending returns the waiting requests, oldest first, as of the last successful call with now_ms.
pub fn (g &ApprovalGate) pending() []PendingRequest { return g.requests.clone() }

// grants returns the grants, oldest first, as of the last successful call with now_ms.
pub fn (g &ApprovalGate) grants() []PolicyGrant { return g.policies.clone() }

// history returns the last max_history entries, oldest first.
pub fn (g &ApprovalGate) history() []AuditEntry { return g.entries.clone() }

// swept returns the gate as of now_ms, with new arrays. Every call works on this copy and stores it
// last, so that a failed call changes nothing and value copies stay independent.
fn (g ApprovalGate) swept(now_ms u64) !ApprovalGate {
	if !g.initialized { return error('approval: construct the gate with new_gate') }
	// Going back in time could bring an expired grant back.
	if now_ms < g.last_now_ms { return error('approval: now_ms must not go back') }
	mut next := ApprovalGate{
		...g
		requests:    g.requests.filter(!it.has_expiry || now_ms < it.expires_at_ms)
		policies:    g.policies.filter(!it.has_expiry || now_ms < it.expires_at_ms)
		entries:     g.entries.clone()
		last_now_ms: now_ms
	}
	for request in g.requests.filter(it.has_expiry && now_ms >= it.expires_at_ms) {
		next.record_request(.expired, request, 0)!
	}
	return next
}

// record numbers and dates an entry and drops the oldest one over max_history.
fn (mut g ApprovalGate) record(event AuditEntry) !AuditEntry {
	if g.next_audit_seq == 0 { return error('approval: every audit number has been used') }
	entry := AuditEntry{ ...event, seq: g.next_audit_seq, at_ms: g.last_now_ms }
	g.next_audit_seq++
	g.entries << entry
	if g.entries.len > g.config.max_history { g.entries.delete(0) }
	return entry
}

fn (mut g ApprovalGate) record_request(kind AuditKind, r PendingRequest, grant_id u64) !AuditEntry {
	return g.record(AuditEntry{ kind: kind, action: r.action, scope: r.scope, risk: r.risk, request_id: r.id, grant_id: grant_id })!
}

// take_request removes a request and returns it, or an empty array if it is not pending.
fn (mut g ApprovalGate) take_request(id u64) ![]PendingRequest {
	if id == 0 { return error('approval: request_id must not be 0') }
	found := g.requests.filter(it.id == id)
	g.requests = g.requests.filter(it.id != id)
	return found
}

// use_grant counts one use and removes the grant after its last one.
fn (mut g ApprovalGate) use_grant(at int) {
	grant := g.policies[at]
	uses := if grant.uses < max_uses_limit { grant.uses + 1 } else { grant.uses }
	g.policies[at] = PolicyGrant{ ...grant, uses: uses }
	if grant.max_uses > 0 && uses >= grant.max_uses { g.policies.delete(at) }
}

// install adds a grant for the request's action and scope in place of any earlier one.
fn (mut g ApprovalGate) install(r PendingRequest, allow bool, opts GrantOptions) !u64 {
	id, now_ms := g.next_grant_id, g.last_now_ms
	if id == 0 { return error('approval: every grant id has been used') }
	g.policies = g.policies.filter(it.action != r.action || it.scope != r.scope)
	if g.policies.len >= g.config.max_grants { return error('approval: too many grants') }
	max_risk := if allow { r.risk } else { RiskLevel.critical }
	expires_at_ms := deadline(now_ms, opts.ttl_ms)!
	g.policies << PolicyGrant{id, r.action, r.scope, allow, max_risk, now_ms, opts.ttl_ms > 0, expires_at_ms, opts.max_uses, 0}
	g.next_grant_id++
	return id
}

// risk_rank orders the levels, which RiskLevel lists for its zero value and not by rank.
fn risk_rank(r RiskLevel) int {
	return match r {
		.low { 0 }
		.medium { 1 }
		.high { 2 }
		.critical { 3 }
	}
}

// deadline stops at max_u64, and is 0 without a ttl. With one it is after now_ms or an error, so
// that nothing is stored already expired.
fn deadline(now_ms u64, ttl_ms u64) !u64 {
	if ttl_ms == 0 { return 0 }
	if now_ms == max_u64 { return error('approval: an expiry needs a now_ms below max_u64') }
	return if ttl_ms > max_u64 - now_ms { max_u64 } else { now_ms + ttl_ms }
}

fn check_range(label string, value int, low int, high int) ! {
	if value < low || value > high { return error('approval: ${label} must be ${low} to ${high}') }
}

// check_text never repeats the text it refuses, which may come from an untrusted caller.
fn check_text(label string, text string, max_len int, spaces_ok bool) ! {
	if text == '' || text.len > max_len || !valid_text(text, spaces_ok) {
		refused := if spaces_ok { 'line breaks' } else { 'white space' }
		return error('approval: ${label} must be 1 to ${max_len} bytes of UTF-8 without controls or ${refused}')
	}
}

// valid_text accepts UTF-8 (RFC 3629) without C0, DEL, C1, U+2028, U+2029 or the 12 bidirectional
// controls, which can disguise text. Without spaces_ok it refuses all 25 White_Space characters too.
fn valid_text(text string, spaces_ok bool) bool {
	mut i := 0
	for i < text.len {
		code, width := decode_at(text, i)
		is_control := code < 0x20 || (code >= 0x7f && code <= 0x9f) || code == 0x2028 || code == 0x2029
		is_space := (code >= 0x2000 && code <= 0x200a)
			|| code in [u32(0x20), 0xa0, 0x1680, 0x202f, 0x205f, 0x3000]!
		is_bidi := code in [u32(0x061c), 0x200e, 0x200f]! || (code >= 0x202a && code <= 0x202e) || (code >= 0x2066 && code <= 0x2069)
		if width == 0 || is_control || is_bidi || (is_space && !spaces_ok) { return false }
		i += width
	}
	return true
}

// decode_at returns the code point at byte i and its width, or width 0 when malformed.
fn decode_at(text string, i int) (u32, int) {
	lead := u32(text[i])
	if lead < 0x80 { return lead, 1 }
	width := utf8_char_len(text[i])
	if lead < 0xc2 || lead > 0xf4 || width > text.len - i { return 0, 0 }
	mut code := lead & (u32(0x7f) >> u32(width))
	for k in i + 1 .. i + width {
		if (text[k] & 0xc0) != 0x80 { return 0, 0 }
		code = (code << 6) | u32(text[k] & 0x3f)
	}
	if (width == 3 && code < 0x800) || (width == 4 && code < 0x10000) { return 0, 0 }
	if code > 0x10ffff || (code >= 0xd800 && code <= 0xdfff) { return 0, 0 }
	return code, width
}
