// Module capabilities resolves requested UI kinds against what a target declares, by rules that
// keep a kind, draw it custom or downgrade it. It reads no backend, so tools can audit any target.
module capabilities

pub const default_max_rules = 256 // Default of Config.max_rules.
pub const max_rules_limit = 2048 // Upper limit of Config.max_rules.
pub const max_caps_per_target = 256 // Capabilities in one Profile.
pub const max_required_caps = 16 // Capabilities that one Rule may require.
pub const max_chain_depth = 16 // Upper limit of Config.max_chain, in downgrade steps.
pub const max_audit_requests = 4096 // Kinds in one audit call.
pub const max_id_bytes = 128 // Bytes in a kind, a capability or a profile name.
pub const max_reason_bytes = 256 // Bytes in the reason of a rule.

const profile_full = 'capabilities: a profile has at most ${max_caps_per_target} capabilities'
const repeated_cap = 'capabilities: a capability is listed twice'

// ResolutionKind runs from worst to best. A field that was left out is .unsupported, and the
// outcome of a chain is the lowest value met on it.
pub enum ResolutionKind {
	unsupported
	semantic_downgrade
	custom_render
	native
}

// Fidelity runs from worst to best for the same reasons.
pub enum Fidelity {
	degraded
	fallback
	custom
	compatible
	exact
}

// Profile is the set of capabilities of one target. Only new_profile makes a usable one: fields are
// private and skipped by JSON, and value copies share `granted`, so no call changes it in place.
pub struct Profile {
	initialized bool   @[skip]
	target      string @[skip]
mut:
	granted []string @[skip]
}

// Rule says how a target handles `kind` when it has every capability in `required_caps`.
pub struct Rule {
pub:
	kind          string
	required_caps []string
	effective     string
	resolution    ResolutionKind
	fidelity      Fidelity
	reason        string
}

// Resolution is the outcome for one requested kind. `chain` lists the kinds visited, first the
// requested one.
pub struct Resolution {
pub:
	requested    string
	effective    string
	resolution   ResolutionKind
	fidelity     Fidelity
	chain        []string
	missing_caps []string
	reason       string
}

// AuditSummary counts the resolutions of an audit by their outcome.
pub struct AuditSummary {
pub:
	total             int
	native_count      int
	custom_count      int
	downgrade_count   int
	unsupported_count int
	worst_fidelity    Fidelity
	resolutions       []Resolution
}

pub struct Config {
pub:
	max_rules int = default_max_rules
	max_chain int = max_chain_depth
}

// Planner holds the rules in the order they were added. Only new_planner makes a usable one: fields
// are private and skipped by JSON, and value copies share `rules`, so no call changes it in place.
pub struct Planner {
	initialized bool   @[skip]
	config      Config @[skip]
mut:
	rules []Rule @[skip]
}

// new_profile refuses a repeated capability, which is more often a mistake than a wish.
pub fn new_profile(name string, caps []string) !Profile {
	check_id('profile name', name)!
	if caps.len > max_caps_per_target { return error(profile_full) }
	for i, cap in caps {
		check_id('capability', cap)!
		if cap in caps[..i] { return error(repeated_cap) }
	}
	return Profile{ initialized: true, target: name, granted: caps.clone() }
}

// grant returns false when the profile already has `cap`.
pub fn (mut p Profile) grant(cap string) !bool {
	p.ready()!
	check_id('capability', cap)!
	if cap in p.granted { return false }
	if p.granted.len >= max_caps_per_target { return error(profile_full) }
	mut caps := p.granted.clone()
	caps << cap
	p.granted = caps
	return true
}

// revoke returns false when the profile does not have `cap`.
pub fn (mut p Profile) revoke(cap string) !bool {
	p.ready()!
	check_id('capability', cap)!
	if cap !in p.granted { return false }
	p.granted = p.granted.filter(it != cap)
	return true
}

// is_initialized is false for a profile that new_profile did not make.
pub fn (p &Profile) is_initialized() bool { return p.initialized }

// name is the name given to new_profile.
pub fn (p &Profile) name() string { return p.target }

// has needs no check of `cap`, because every stored capability passed one.
pub fn (p &Profile) has(cap string) bool { return cap in p.granted }

// caps returns a copy of the capabilities, in the order they were added.
pub fn (p &Profile) caps() []string { return p.granted.clone() }

// len is the number of capabilities.
pub fn (p &Profile) len() int { return p.granted.len }

fn (p &Profile) ready() ! {
	if !p.initialized { return error('capabilities: construct the profile with new_profile') }
}

// new_planner checks both limits of `cfg`.
pub fn new_planner(cfg Config) !Planner {
	if cfg.max_rules < 1 || cfg.max_rules > max_rules_limit {
		return error('capabilities: max_rules must be 1 to ${max_rules_limit}')
	}
	if cfg.max_chain < 1 || cfg.max_chain > max_chain_depth {
		return error('capabilities: max_chain must be 1 to ${max_chain_depth}')
	}
	return Planner{ initialized: true, config: cfg }
}

// add_rule stores a copy, so a later change to the caller's `required_caps` changes nothing here.
pub fn (mut pl Planner) add_rule(rule Rule) ! {
	pl.ready()!
	stored := checked_rule(rule)!
	if pl.rules.len >= pl.config.max_rules {
		return error('capabilities: the planner holds at most ${pl.config.max_rules} rules')
	}
	mut rules := pl.rules.clone()
	rules << stored
	pl.rules = rules
}

// clear_rules returns how many rules there were.
pub fn (mut pl Planner) clear_rules() !int {
	pl.ready()!
	count := pl.rules.len
	pl.rules = []Rule{}
	return count
}

// is_initialized is false for a planner that new_planner did not make.
pub fn (pl &Planner) is_initialized() bool { return pl.initialized }

// rule_count is the number of rules.
pub fn (pl &Planner) rule_count() int { return pl.rules.len }

// resolve is an audit of one kind, so both check their arguments in the same order.
pub fn (pl &Planner) resolve(profile &Profile, kind string) !Resolution {
	return pl.audit(profile, [kind])!.resolutions[0]
}

// audit borrows the profile so callers can reuse it in later audits. Validating every kind first
// ensures that a bad kind returns an error before resolution begins.
pub fn (pl &Planner) audit(profile &Profile, kinds []string) !AuditSummary {
	pl.ready()!
	profile.ready()!
	mut have := map[string]bool{}
	for cap in profile.granted { have[cap] = true }
	if kinds.len > max_audit_requests {
		return error('capabilities: an audit takes at most ${max_audit_requests} kinds')
	}
	for kind in kinds { check_id('kind', kind)! }
	resolutions := kinds.map(pl.walk(have, it))
	mut worst := Fidelity.exact
	for r in resolutions { if int(r.fidelity) < int(worst) { worst = r.fidelity } }
	return AuditSummary{
		total:             kinds.len
		native_count:      resolutions.filter(it.resolution == .native).len
		custom_count:      resolutions.filter(it.resolution == .custom_render).len
		downgrade_count:   resolutions.filter(it.resolution == .semantic_downgrade).len
		unsupported_count: resolutions.filter(it.resolution == .unsupported).len
		worst_fidelity:    worst
		resolutions:       resolutions
	}
}

fn (pl &Planner) ready() ! {
	if !pl.initialized { return error('capabilities: construct the planner with new_planner') }
}

// walk takes the first rule for the current kind whose capabilities are all present. The loop
// condition bounds the downgrade steps at max_chain.
fn (pl &Planner) walk(have map[string]bool, kind string) Resolution {
	mut chain := []string{}
	mut reasons := []string{}
	mut fidelity := Fidelity.exact
	mut next := kind
	for chain.len <= pl.config.max_chain {
		cur := next
		chain << cur
		mut first := -1
		mut found := -1
		for i, r in pl.rules {
			if r.kind != cur { continue }
			if first < 0 { first = i }
			if r.required_caps.all(have[it]) {
				found = i
				break
			}
		}
		if first < 0 { return stopped(chain, reasons, 'no matching rule', []) }
		if found < 0 {
			missing := pl.rules[first].required_caps.filter(!have[it])
			return stopped(chain, reasons, 'missing required capabilities', missing)
		}
		rule := pl.rules[found]
		if rule.reason != '' { reasons << rule.reason }
		if rule.resolution == .unsupported { return stopped(chain, reasons, '', []) }
		if int(rule.fidelity) < int(fidelity) { fidelity = rule.fidelity }
		if rule.resolution != .semantic_downgrade {
			// A downgrade earlier in the chain is worse than any terminal outcome but .unsupported.
			mut outcome := rule.resolution
			if chain.len > 1 { outcome = .semantic_downgrade }
			return Resolution{
				requested:  kind
				effective:  cur
				resolution: outcome
				fidelity:   fidelity
				chain:      chain
				reason:     reasons.join('; ')
			}
		}
		if rule.effective in chain {
			return stopped(chain, reasons, 'downgrade cycle detected', [])
		}
		next = rule.effective
	}
	return stopped(chain, reasons, 'downgrade chain limit exceeded', [])
}

// stopped reports .unsupported with the reasons of the rules used so far and the planner's own.
fn stopped(chain []string, reasons []string, why string, missing []string) Resolution {
	mut parts := reasons.clone()
	if why != '' { parts << why }
	return Resolution{
		requested:    chain[0]
		resolution:   .unsupported
		fidelity:     .degraded
		chain:        chain
		missing_caps: missing
		reason:       parts.join('; ')
	}
}

// checked_rule returns the rule with `effective` filled in for .native and .custom_render.
fn checked_rule(rule Rule) !Rule {
	check_id('kind', rule.kind)!
	if rule.required_caps.len > max_required_caps {
		return error('capabilities: a rule requires at most ${max_required_caps} capabilities')
	}
	for i, cap in rule.required_caps {
		check_id('required capability', cap)!
		if cap in rule.required_caps[..i] { return error(repeated_cap) }
	}
	if int(rule.resolution) < 0 || int(rule.resolution) > int(ResolutionKind.native) {
		return error('capabilities: unknown resolution')
	}
	if int(rule.fidelity) < 0 || int(rule.fidelity) > int(Fidelity.exact) {
		return error('capabilities: unknown fidelity')
	}
	downgrade := rule.resolution == .semantic_downgrade
	if downgrade { check_id('effective kind', rule.effective)! }
	effective := match rule.resolution {
		.unsupported { '' }
		.semantic_downgrade { rule.effective }
		else { rule.kind }
	}
	if rule.effective !in ['', effective] || (downgrade && effective == rule.kind) {
		return error('capabilities: effective does not fit the resolution')
	}
	if rule.resolution == .unsupported && rule.fidelity != .degraded {
		return error('capabilities: an unsupported rule has fidelity .degraded')
	}
	if rule.reason.len > max_reason_bytes || !valid_text(rule.reason, true) {
		return error('capabilities: reason must be at most ${max_reason_bytes} bytes of UTF-8 without controls or line breaks')
	}
	return Rule{ ...rule, required_caps: rule.required_caps.clone(), effective: effective }
}

// check_id never repeats the text it refuses, which may come from an untrusted caller.
fn check_id(label string, text string) ! {
	if text == '' || text.len > max_id_bytes || !valid_text(text, false) {
		return error('capabilities: ${label} must be 1 to ${max_id_bytes} bytes of UTF-8 without controls or white space')
	}
}

// valid_text accepts UTF-8 (RFC 3629) without C0, DEL, C1, U+2028, U+2029 or the 12 bidirectional
// controls, which can disguise text. Without spaces_ok it refuses all 25 White_Space characters too.
fn valid_text(text string, spaces_ok bool) bool {
	mut i := 0
	for i < text.len {
		code, width := decode_at(text, i)
		is_control := code < 0x20 || (code >= 0x7f && code <= 0x9f) || code == 0x2028
			|| code == 0x2029
		is_space := (code >= 0x2000 && code <= 0x200a)
			|| code in [u32(0x20), 0xa0, 0x1680, 0x202f, 0x205f, 0x3000]!
		is_bidi := code in [u32(0x061c), 0x200e, 0x200f]! || (code >= 0x202a && code <= 0x202e)
			|| (code >= 0x2066 && code <= 0x2069)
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
