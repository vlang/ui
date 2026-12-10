module capabilities

import x.json2

const not_planner = 'capabilities: construct the planner with new_planner'
const not_profile = 'capabilities: construct the profile with new_profile'
const bad_reason = 'capabilities: reason must be at most 256 bytes of UTF-8 without controls or line breaks'
const full_profile = 'capabilities: a profile has at most 256 capabilities'
const listed_twice = 'capabilities: a capability is listed twice'
const bad_effective = 'capabilities: effective does not fit the resolution'
const unsupported_fidelity = 'capabilities: an unsupported rule has fidelity .degraded'
const unknown_resolution = 'capabilities: unknown resolution'
const unknown_fidelity = 'capabilities: unknown fidelity'
const too_many_required = 'capabilities: a rule requires at most 16 capabilities'
const long_audit = 'capabilities: an audit takes at most 4096 kinds'
const no_rule = 'no matching rule'
const caps_missing = 'missing required capabilities'
const cycle = 'downgrade cycle detected'
const too_deep = 'downgrade chain limit exceeded'
const all_resolutions = [ResolutionKind.unsupported, .semantic_downgrade, .custom_render, .native]!
const all_fidelities = [Fidelity.degraded, .fallback, .custom, .compatible, .exact]!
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

fn utf8_of(code u32) string {
	return rune(code).str()
}

fn id_msg(label string) string {
	return 'capabilities: ${label} must be 1 to 128 bytes of UTF-8 without controls or white space'
}

fn native(kind string) Rule {
	return Rule{ kind: kind, resolution: .native, fidelity: .exact }
}

fn down(kind string, effective string, fidelity Fidelity) Rule {
	return Rule{ kind: kind, effective: effective, resolution: .semantic_downgrade, fidelity: fidelity }
}

fn planner_of(cfg Config, rules []Rule) Planner {
	mut pl := new_planner(cfg) or { panic(err.msg()) }
	for rule in rules {
		pl.add_rule(rule) or { panic(err.msg()) }
	}
	return pl
}

fn profile_of(caps []string) Profile {
	return new_profile('target', caps) or { panic(err.msg()) }
}

// The two state functions show every field, so a failed call can be checked to change nothing.
fn plan_state(pl Planner) string {
	return '${pl.initialized} ${pl.config} ${pl.rules}'
}

fn prof_state(p Profile) string {
	return '${p.initialized} ${p.target} ${p.granted}'
}

fn config_err(cfg Config) string {
	new_planner(cfg) or { return err.msg() }
	return ''
}

fn profile_err(name string, caps []string) string {
	new_profile(name, caps) or { return err.msg() }
	return ''
}

fn add_err(mut pl Planner, rule Rule) string {
	pl.add_rule(rule) or { return err.msg() }
	return ''
}

fn grant_err(mut p Profile, cap string) string {
	p.grant(cap) or { return err.msg() }
	return ''
}

fn revoke_err(mut p Profile, cap string) string {
	p.revoke(cap) or { return err.msg() }
	return ''
}

fn clear_err(mut pl Planner) string {
	pl.clear_rules() or { return err.msg() }
	return ''
}

fn resolve_err(pl Planner, p Profile, kind string) string {
	pl.resolve(p, kind) or { return err.msg() }
	return ''
}

fn audit_err(pl Planner, p Profile, kinds []string) string {
	pl.audit(p, kinds) or { return err.msg() }
	return ''
}

fn test_readme_example() {
	terminal := new_profile('terminal', ['text', 'keyboard'])!
	mut planner := new_planner(Config{})!
	planner.add_rule(Rule{ kind: 'floating_panel', required_caps: ['pointer'], resolution: .native, fidelity: .exact })!
	planner.add_rule(Rule{ kind: 'floating_panel', effective: 'dialog', resolution: .semantic_downgrade, fidelity: .fallback, reason: 'no pointer' })!
	planner.add_rule(Rule{ kind: 'dialog', required_caps: ['text'], resolution: .custom_render, fidelity: .custom })!
	res := planner.resolve(terminal, 'floating_panel')!
	assert res.effective == 'dialog' && res.resolution == .semantic_downgrade && res.fidelity == .fallback
	assert res.chain == ['floating_panel', 'dialog'] && res.reason == 'no pointer'
	summary := planner.audit(terminal, ['floating_panel', 'dialog', 'canvas'])!
	assert summary.downgrade_count == 1 && summary.custom_count == 1 && summary.unsupported_count == 1
	assert summary.resolutions[2].reason == 'no matching rule' && summary.worst_fidelity == .degraded
}

fn test_config_bounds() {
	rules_msg := 'capabilities: max_rules must be 1 to 2048'
	chain_msg := 'capabilities: max_chain must be 1 to 16'
	for value in [-1, 0, max_rules_limit + 1] {
		assert config_err(Config{ max_rules: value }) == rules_msg
	}
	for value in [-1, 0, max_chain_depth + 1] {
		assert config_err(Config{ max_chain: value }) == chain_msg
	}
	assert config_err(Config{ max_rules: 0, max_chain: 0 }) == rules_msg
	for cfg in [Config{ max_rules: 1, max_chain: 1 }, Config{
		max_rules: max_rules_limit
		max_chain: max_chain_depth
	}] {
		assert config_err(cfg) == ''
	}
	assert Config{} == Config{ max_rules: 256, max_chain: 16 }
	pl := new_planner(Config{})!
	assert pl.is_initialized() && pl.rule_count() == 0 && pl.config == Config{}
}

fn test_constants() {
	assert default_max_rules == 256 && max_rules_limit == 2048 && max_caps_per_target == 256
	assert max_required_caps == 16 && max_chain_depth == 16 && max_audit_requests == 4096
	assert max_id_bytes == 128 && max_reason_bytes == 256
}

fn test_zero_values_are_the_worst() {
	assert Rule{}.resolution == .unsupported && Rule{}.fidelity == .degraded
	assert Resolution{}.resolution == .unsupported && Resolution{}.fidelity == .degraded
	assert AuditSummary{}.worst_fidelity == .degraded
	for i, r in all_resolutions {
		assert int(r) == i
	}
	for i, f in all_fidelities {
		assert int(f) == i
	}
	// A rule with only a kind is a valid rule that refuses the kind.
	mut pl := planner_of(Config{}, [])
	pl.add_rule(Rule{ kind: 'video' })!
	res := pl.resolve(profile_of([]), 'video')!
	assert res.resolution == .unsupported && res.fidelity == .degraded && res.reason == ''
	assert res.chain == ['video'] && res.effective == '' && res.missing_caps.len == 0
}

fn test_profile_basics() {
	p := new_profile('web', ['pointer', 'text', 'clipboard'])!
	assert p.is_initialized() && p.name() == 'web' && p.len() == 3
	assert p.caps() == ['pointer', 'text', 'clipboard']
	assert p.has('text') && !p.has('touch') && !p.has('') && !p.has('te xt')
	empty := new_profile('bare', [])!
	assert empty.is_initialized() && empty.len() == 0 && empty.caps().len == 0
	assert profile_err('web', ['a', 'b', 'a']) == listed_twice
	assert profile_err('web', ['a', 'a']) == listed_twice
	mut caps := []string{}
	for i in 0 .. max_caps_per_target {
		caps << 'cap${i}'
	}
	full := new_profile('full', caps)!
	assert full.len() == max_caps_per_target && full.caps() == caps
	caps << 'one_more'
	assert profile_err('full', caps) == full_profile
	// The count is checked before the ids, so a long list of bad ids gets the count error.
	assert profile_err('x', []string{len: max_caps_per_target + 1, init: ''}) == full_profile
	assert profile_err('', ['a']) == id_msg('profile name')
	assert profile_err('x', ['a', '']) == id_msg('capability')
}

fn test_grant_and_revoke() {
	mut p := profile_of(['a'])
	new_b := p.grant('b')!
	assert new_b && p.caps() == ['a', 'b']
	old_a := p.grant('a')!
	old_b := p.grant('b')!
	assert !old_a && !old_b && p.caps() == ['a', 'b']
	gone_a := p.revoke('a')!
	assert gone_a && p.caps() == ['b'] && !p.has('a')
	again_a := p.revoke('a')!
	never := p.revoke('zz')!
	assert !again_a && !never && p.caps() == ['b']
	back_a := p.grant('a')!
	assert back_a && p.caps() == ['b', 'a']
	before := prof_state(p)
	empty_msg := grant_err(mut p, '')
	space_msg := revoke_err(mut p, 'a b')
	assert empty_msg == id_msg('capability') && space_msg == id_msg('capability')
	assert prof_state(p) == before
}

fn test_a_full_profile_refuses_only_new_capabilities() {
	mut caps := []string{}
	for i in 0 .. max_caps_per_target - 1 {
		caps << 'c${i}'
	}
	mut p := profile_of(caps)
	last := p.grant('last')!
	assert last && p.len() == max_caps_per_target
	before := prof_state(p)
	msg := grant_err(mut p, 'new')
	assert msg == full_profile && prof_state(p) == before
	repeat_last := p.grant('last')!
	repeat_first := p.grant('c0')!
	assert !repeat_last && !repeat_first && prof_state(p) == before
	freed := p.revoke('c0')!
	added := p.grant('new')!
	assert freed && added && p.len() == max_caps_per_target && p.caps().last() == 'new'
}

fn check_id_refused(text string) {
	mut pl := planner_of(Config{}, [native('a')])
	mut p := profile_of(['x'])
	before := '${plan_state(pl)} ${prof_state(p)}'
	mut got := []string{}
	got << profile_err(text, [])
	got << profile_err('t', [text])
	got << grant_err(mut p, text)
	got << revoke_err(mut p, text)
	got << add_err(mut pl, native(text))
	got << add_err(mut pl, Rule{ kind: 'a', required_caps: [text], resolution: .native, fidelity: .exact })
	got << add_err(mut pl, down('a', text, .fallback))
	got << resolve_err(pl, p, text)
	got << audit_err(pl, p, ['a', text])
	labels := ['profile name', 'capability', 'capability', 'capability', 'kind', 'required capability',
		'effective kind', 'kind', 'kind']
	assert got == labels.map(id_msg(it))
	assert '${plan_state(pl)} ${prof_state(p)}' == before
}

fn check_id_accepted(text string) {
	mut pl := planner_of(Config{}, [native('a')])
	p := new_profile(text, [text]) or { panic('profile refused an accepted id') }
	mut q := profile_of(['x'])
	granted := q.grant(text) or { false }
	revoked := q.revoke(text) or { false }
	assert granted && revoked && q.caps() == ['x']
	kept := add_err(mut pl, Rule{ kind: text, required_caps: [text], resolution: .native, fidelity: .exact })
	downgraded := add_err(mut pl, down('a2', text, .fallback))
	assert kept == '' && downgraded == '' && pl.rule_count() == 3
	res := pl.resolve(p, text) or { panic('resolve refused an accepted id') }
	assert res.resolution == .native && res.effective == text
	assert audit_err(pl, p, [text, 'a2']) == ''
}

fn test_ids_refuse_controls_white_space_bidi_and_bad_utf8() {
	for c in 0 .. 0x20 {
		check_id_refused(u8(c).ascii_str())
		check_id_refused('a${u8(c).ascii_str()}b')
	}
	check_id_refused('\x7f')
	for c in 0x80 .. 0xa0 {
		check_id_refused([u8(0xc2), u8(c)].bytestr())
	}
	for code in white_space {
		check_id_refused(utf8_of(code))
		check_id_refused('a${utf8_of(code)}b')
	}
	for code in bidi_controls {
		check_id_refused('a${utf8_of(code)}b')
	}
	for text in bad_utf8 {
		check_id_refused(text)
	}
	for text in ['', 'x'.repeat(max_id_bytes + 1), 'é'.repeat(64) + 'x'] {
		check_id_refused(text)
	}
	for code in neighbors {
		check_id_accepted(utf8_of(code))
	}
	for text in ['x'.repeat(max_id_bytes), 'é'.repeat(64), 'floating_panel', 'ui.window/tab-1',
		'表', 'ك'] {
		check_id_accepted(text)
	}
}

fn test_reasons_are_one_line_of_valid_utf8() {
	mut pl := planner_of(Config{}, [])
	before := plan_state(pl)
	mut refused := []string{}
	for c in 0 .. 0x20 {
		refused << 'a${u8(c).ascii_str()}b'
	}
	refused << 'a\x7fb'
	for c in 0x80 .. 0xa0 {
		refused << [u8(0xc2), u8(c)].bytestr()
	}
	for code in bidi_controls {
		refused << 'a${utf8_of(code)}b'
	}
	refused << utf8_of(0x2028)
	refused << utf8_of(0x2029)
	refused << 'x'.repeat(max_reason_bytes + 1)
	refused << 'é'.repeat(128) + 'x'
	for text in bad_utf8 {
		refused << text
	}
	for text in refused {
		rule := Rule{ kind: 'k', resolution: .native, fidelity: .exact, reason: text }
		assert add_err(mut pl, rule) == bad_reason
		assert plan_state(pl) == before
	}
	mut accepted := ['', 'x'.repeat(max_reason_bytes), 'é'.repeat(128), 'no pointer; uses a dialog']
	for code in white_space {
		if code >= 0x20 && code != 0x85 && code != 0x2028 && code != 0x2029 {
			accepted << 'a${utf8_of(code)}b'
		}
	}
	for code in neighbors {
		accepted << utf8_of(code)
	}
	for text in accepted {
		pl.add_rule(Rule{ kind: 'k', resolution: .native, fidelity: .exact, reason: text })!
	}
	assert pl.rule_count() == accepted.len
}

fn test_errors_never_repeat_the_input() {
	secret := 'SECRET\x01'
	mut pl := planner_of(Config{}, [])
	mut p := profile_of([])
	mut msgs := [profile_err(secret, []), profile_err('t', [secret]), grant_err(mut p, secret),
		revoke_err(mut p, secret), add_err(mut pl, native(secret)),
		add_err(mut pl, down('k', secret, .fallback)), resolve_err(pl, p, secret),
		audit_err(pl, p, [secret])]
	msgs << add_err(mut pl, Rule{ kind: 'k', resolution: .native, fidelity: .exact, reason: secret })
	for msg in msgs {
		assert msg != '' && !msg.contains('SECRET'), msg
	}
}

fn test_effective_must_fit_the_resolution() {
	mut pl := planner_of(Config{}, [])
	before := plan_state(pl)
	for rule in [Rule{
		kind:      'a'
		effective: 'b'
		fidelity:  .degraded
	}, Rule{
		kind:      'a'
		effective: 'a'
		fidelity:  .degraded
	}, Rule{
		kind:       'a'
		effective:  'b'
		resolution: .native
		fidelity:   .exact
	}, Rule{
		kind:       'a'
		effective:  'b'
		resolution: .custom_render
		fidelity:   .custom
	}, down('a', 'a', .fallback)] {
		assert add_err(mut pl, rule) == bad_effective
		assert plan_state(pl) == before
	}
	assert add_err(mut pl, down('a', '', .fallback)) == id_msg('effective kind')
	for fidelity in [Fidelity.fallback, .custom, .compatible, .exact] {
		assert add_err(mut pl, Rule{ kind: 'a', fidelity: fidelity }) == unsupported_fidelity
	}
	assert plan_state(pl) == before
	// An empty effective of a rule that keeps the kind is stored as the kind.
	pl.add_rule(native('a'))!
	pl.add_rule(Rule{ kind: 'b', effective: 'b', resolution: .custom_render, fidelity: .custom })!
	pl.add_rule(Rule{ kind: 'c', resolution: .custom_render, fidelity: .compatible })!
	pl.add_rule(Rule{ kind: 'd', fidelity: .degraded })!
	pl.add_rule(down('e', 'a', .fallback))!
	assert pl.rules.map(it.effective) == ['a', 'b', 'c', '', 'a']
}

fn test_required_caps_are_bounded_and_distinct() {
	mut pl := planner_of(Config{}, [])
	mut caps := []string{}
	for i in 0 .. max_required_caps {
		caps << 'c${i}'
	}
	pl.add_rule(Rule{ kind: 'k', required_caps: caps, resolution: .native, fidelity: .exact })!
	assert pl.resolve(profile_of(caps), 'k')!.resolution == .native
	before := plan_state(pl)
	mut more := caps.clone()
	more << 'c99'
	assert add_err(mut pl, Rule{ kind: 'k', required_caps: more, resolution: .native, fidelity: .exact }) == too_many_required
	assert add_err(mut pl, Rule{ kind: 'k', required_caps: ['a', 'b', 'a'], resolution: .native, fidelity: .exact }) == listed_twice
	assert plan_state(pl) == before
}

fn test_unnamed_enum_values_are_refused() {
	mut pl := planner_of(Config{}, [])
	before := plan_state(pl)
	// ResolutionKind ends at 3 and Fidelity at 4, so 4 is a named Fidelity.
	bad := [42, -1, 4, 5]
	for i in 0 .. bad.len {
		resolution := unsafe { ResolutionKind(bad[i]) }
		assert add_err(mut pl, Rule{ kind: 'k', resolution: resolution, fidelity: .exact }) == unknown_resolution
		if bad[i] != 4 {
			fidelity := unsafe { Fidelity(bad[i]) }
			assert add_err(mut pl, Rule{ kind: 'k', resolution: .native, fidelity: fidelity }) == unknown_fidelity
		}
	}
	assert plan_state(pl) == before
}

fn test_the_first_rule_that_applies_wins() {
	pl := planner_of(Config{}, [
		Rule{ kind: 'menu', required_caps: ['pointer', 'native_menus'], resolution: .native, fidelity: .exact, reason: 'native' },
		Rule{ kind: 'menu', required_caps: ['pointer'], resolution: .custom_render, fidelity: .custom, reason: 'drawn' },
		Rule{ kind: 'menu', resolution: .semantic_downgrade, effective: 'list', fidelity: .fallback, reason: 'as a list' },
		Rule{ kind: 'menu', resolution: .native, fidelity: .exact, reason: 'never reached' },
		Rule{ kind: 'list', resolution: .native, fidelity: .compatible },
	])
	desktop := pl.resolve(profile_of(['native_menus', 'pointer']), 'menu')!
	assert desktop.resolution == .native && desktop.fidelity == .exact && desktop.reason == 'native'
	assert desktop.effective == 'menu' && desktop.chain == ['menu'] && desktop.requested == 'menu'
	drawn := pl.resolve(profile_of(['pointer']), 'menu')!
	assert drawn.resolution == .custom_render && drawn.fidelity == .custom && drawn.reason == 'drawn'
	assert drawn.effective == 'menu' && drawn.missing_caps.len == 0
	listed := pl.resolve(profile_of([]), 'menu')!
	assert listed.resolution == .semantic_downgrade && listed.effective == 'list'
	assert listed.fidelity == .fallback && listed.chain == ['menu', 'list'] && listed.reason == 'as a list'
	direct := pl.resolve(profile_of([]), 'list')!
	assert direct.resolution == .native && direct.fidelity == .compatible && direct.reason == ''
}

fn test_a_kind_without_rules_is_unsupported() {
	pl := planner_of(Config{}, [native('label')])
	res := pl.resolve(profile_of(['text']), 'canvas')!
	assert res.requested == 'canvas' && res.effective == '' && res.chain == ['canvas']
	assert res.resolution == .unsupported && res.fidelity == .degraded && res.reason == no_rule
	assert res.missing_caps.len == 0
	empty := planner_of(Config{}, [])
	assert empty.resolve(profile_of([]), 'label')!.reason == no_rule
}

fn test_missing_caps_come_from_the_first_rule_for_the_kind() {
	pl := planner_of(Config{}, [
		Rule{ kind: 'other', required_caps: ['z'], resolution: .native, fidelity: .exact },
		Rule{ kind: 'video', required_caps: ['gpu', 'audio', 'decode'], resolution: .native, fidelity: .exact },
		Rule{ kind: 'video', required_caps: ['net'], resolution: .custom_render, fidelity: .custom },
	])
	res := pl.resolve(profile_of(['audio', 'q']), 'video')!
	assert res.resolution == .unsupported && res.fidelity == .degraded && res.reason == caps_missing
	assert res.missing_caps == ['gpu', 'decode'] && res.chain == ['video'] && res.effective == ''
	all_missing := pl.resolve(profile_of([]), 'video')!
	assert all_missing.missing_caps == ['gpu', 'audio', 'decode']
	second := pl.resolve(profile_of(['net']), 'video')!
	assert second.resolution == .custom_render && second.missing_caps.len == 0
}

fn test_an_unsupported_rule_stops_with_its_reason() {
	pl := planner_of(Config{}, [
		Rule{ kind: 'tooltip', effective: 'badge', resolution: .semantic_downgrade, fidelity: .compatible, reason: 'inline' },
		Rule{ kind: 'badge', required_caps: ['color'], resolution: .native, fidelity: .exact },
		Rule{ kind: 'badge', reason: 'needs color' },
		Rule{ kind: 'beep' },
	])
	res := pl.resolve(profile_of([]), 'tooltip')!
	assert res.resolution == .unsupported && res.fidelity == .degraded && res.effective == ''
	assert res.chain == ['tooltip', 'badge'] && res.reason == 'inline; needs color'
	assert res.missing_caps.len == 0 && res.requested == 'tooltip'
	alone := pl.resolve(profile_of([]), 'beep')!
	assert alone.resolution == .unsupported && alone.reason == '' && alone.chain == ['beep']
	colored := pl.resolve(profile_of(['color']), 'tooltip')!
	assert colored.resolution == .semantic_downgrade && colored.fidelity == .compatible
	assert colored.effective == 'badge' && colored.reason == 'inline'
}

fn test_a_chain_keeps_the_lowest_fidelity_and_every_reason() {
	pl := planner_of(Config{}, [
		Rule{ kind: 'floating_panel', effective: 'dialog', resolution: .semantic_downgrade, fidelity: .compatible, reason: 'no windows' },
		Rule{ kind: 'dialog', effective: 'column', resolution: .semantic_downgrade, fidelity: .exact },
		Rule{ kind: 'column', required_caps: ['text'], resolution: .custom_render, fidelity: .custom, reason: 'drawn' },
		Rule{ kind: 'column', resolution: .native, fidelity: .exact, reason: 'plain' },
		Rule{ kind: 'hud', effective: 'column', resolution: .semantic_downgrade, fidelity: .fallback, reason: 'stacked' },
	])
	res := pl.resolve(profile_of(['text']), 'floating_panel')!
	assert res.chain == ['floating_panel', 'dialog', 'column'] && res.effective == 'column'
	assert res.resolution == .semantic_downgrade && res.fidelity == .custom
	assert res.reason == 'no windows; drawn' && res.requested == 'floating_panel'
	plain := pl.resolve(profile_of([]), 'floating_panel')!
	assert plain.resolution == .semantic_downgrade && plain.fidelity == .compatible
	assert plain.reason == 'no windows; plain'
	hud := pl.resolve(profile_of(['text']), 'hud')!
	assert hud.fidelity == .fallback && hud.reason == 'stacked; drawn'
	assert hud.chain == ['hud', 'column']
	direct := pl.resolve(profile_of(['text']), 'column')!
	assert direct.resolution == .custom_render && direct.chain == ['column']
}

fn test_unsupported_after_a_downgrade_keeps_the_chain() {
	pl := planner_of(Config{}, [
		down('table', 'list', .fallback),
		Rule{ kind: 'list', required_caps: ['scroll', 'text'], resolution: .native, fidelity: .exact },
		down('chart', 'image', .fallback),
	])
	res := pl.resolve(profile_of(['text']), 'table')!
	assert res.resolution == .unsupported && res.fidelity == .degraded && res.effective == ''
	assert res.chain == ['table', 'list'] && res.missing_caps == ['scroll'] && res.reason == caps_missing
	chart := pl.resolve(profile_of([]), 'chart')!
	assert chart.chain == ['chart', 'image'] && chart.reason == no_rule && chart.missing_caps.len == 0
}

fn test_a_downgrade_cycle_is_unsupported() {
	pl := planner_of(Config{}, [
		Rule{ kind: 'a', effective: 'b', resolution: .semantic_downgrade, fidelity: .compatible, reason: 'one' },
		down('b', 'c', .fallback),
		down('c', 'b', .fallback),
		down('x', 'y', .fallback),
		down('y', 'x', .fallback),
	])
	res := pl.resolve(profile_of([]), 'a')!
	assert res.resolution == .unsupported && res.fidelity == .degraded && res.effective == ''
	assert res.chain == ['a', 'b', 'c'] && res.reason == 'one; ${cycle}' && res.missing_caps.len == 0
	back := pl.resolve(profile_of([]), 'x')!
	assert back.chain == ['x', 'y'] && back.reason == cycle
}

fn chain_planner(cfg Config, steps int) Planner {
	mut rules := []Rule{}
	for i in 0 .. steps {
		rules << down('k${i}', 'k${i + 1}', .fallback)
	}
	rules << native('k${steps}')
	return planner_of(cfg, rules)
}

fn test_the_chain_limit_counts_downgrades() {
	for limit in [1, 2, 5, max_chain_depth] {
		at_limit := chain_planner(Config{ max_chain: limit }, limit)
		ok := at_limit.resolve(profile_of([]), 'k0')!
		assert ok.resolution == .semantic_downgrade && ok.effective == 'k${limit}'
		assert ok.chain.len == limit + 1 && ok.chain.last() == 'k${limit}'
		over := chain_planner(Config{ max_chain: limit }, limit + 1)
		res := over.resolve(profile_of([]), 'k0')!
		assert res.resolution == .unsupported && res.reason == too_deep && res.effective == ''
		assert res.chain.len == limit + 1 && res.chain.last() == 'k${limit}'
		later := over.resolve(profile_of([]), 'k1')!
		assert later.resolution == .semantic_downgrade && later.chain.len == limit + 1
	}
	deepest := chain_planner(Config{}, max_chain_depth)
	assert deepest.resolve(profile_of([]), 'k0')!.chain.len == max_chain_depth + 1
	too_long := chain_planner(Config{}, max_chain_depth + 1)
	assert too_long.resolve(profile_of([]), 'k0')!.reason == too_deep
}

fn test_a_cycle_at_the_limit_is_reported_as_a_cycle() {
	pl := planner_of(Config{ max_chain: 2 }, [down('a', 'b', .fallback), down('b', 'c', .fallback),
		down('c', 'a', .fallback), down('c2', 'd', .fallback), down('d', 'e', .fallback),
		down('e', 'f', .fallback)])
	res := pl.resolve(profile_of([]), 'a')!
	assert res.chain == ['a', 'b', 'c'] && res.reason == cycle
	deep := pl.resolve(profile_of([]), 'c2')!
	assert deep.chain == ['c2', 'd', 'e'] && deep.reason == too_deep
}

fn test_max_rules_and_clear_rules() {
	mut pl := planner_of(Config{ max_rules: 3 }, [native('a'), native('b'), native('c')])
	before := plan_state(pl)
	assert add_err(mut pl, native('d')) == 'capabilities: the planner holds at most 3 rules'
	assert plan_state(pl) == before
	cleared := pl.clear_rules()!
	assert cleared == 3 && pl.rule_count() == 0
	assert pl.resolve(profile_of([]), 'a')!.reason == no_rule
	cleared_again := pl.clear_rules()!
	assert cleared_again == 0
	pl.add_rule(native('d'))!
	assert pl.rule_count() == 1 && pl.resolve(profile_of([]), 'd')!.resolution == .native
	mut big := planner_of(Config{ max_rules: max_rules_limit }, [])
	for i in 0 .. max_rules_limit {
		big.add_rule(native('r${i}'))!
	}
	assert big.rule_count() == max_rules_limit
	assert add_err(mut big, native('x')) == 'capabilities: the planner holds at most 2048 rules'
	assert big.resolve(profile_of([]), 'r2047')!.resolution == .native
}

fn test_audit_counts_every_outcome() {
	pl := planner_of(Config{}, [
		native('button'),
		Rule{ kind: 'slider', resolution: .custom_render, fidelity: .compatible },
		down('table', 'list', .fallback),
		native('list'),
		Rule{ kind: 'video', required_caps: ['gpu'], resolution: .native, fidelity: .exact },
	])
	kinds := ['button', 'slider', 'table', 'video', 'canvas', 'button', 'list']
	sum := pl.audit(profile_of([]), kinds)!
	assert sum.total == 7 && sum.native_count == 3 && sum.custom_count == 1
	assert sum.downgrade_count == 1 && sum.unsupported_count == 2
	assert sum.worst_fidelity == .degraded && sum.resolutions.len == 7
	assert sum.resolutions.map(it.requested) == kinds
	assert sum.resolutions.map(it.reason) == ['', '', '', caps_missing, no_rule, '', '']
	for i, kind in kinds {
		assert '${sum.resolutions[i]}' == '${pl.resolve(profile_of([]), kind)!}'
	}
	no_unsupported := pl.audit(profile_of(['gpu']), ['slider', 'video', 'table'])!
	assert no_unsupported.worst_fidelity == .fallback && no_unsupported.unsupported_count == 0
	compatible := pl.audit(profile_of([]), ['button', 'slider'])!
	assert compatible.worst_fidelity == .compatible
	exact := pl.audit(profile_of([]), ['button'])!
	assert exact.worst_fidelity == .exact && exact.native_count == 1
	empty := pl.audit(profile_of([]), [])!
	assert empty.total == 0 && empty.worst_fidelity == .exact && empty.resolutions.len == 0
	assert empty.native_count + empty.custom_count + empty.downgrade_count + empty.unsupported_count == 0
}

fn test_audit_limits_and_checks_every_kind_first() {
	pl := planner_of(Config{}, [native('a')])
	p := profile_of([])
	most := []string{len: max_audit_requests, init: 'a'}
	sum := pl.audit(p, most)!
	assert sum.total == max_audit_requests && sum.native_count == max_audit_requests
	mut over := most.clone()
	over << 'a'
	assert audit_err(pl, p, over) == long_audit
	mut late_bad := most.clone()
	late_bad[max_audit_requests - 1] = 'bad kind'
	assert audit_err(pl, p, late_bad) == id_msg('kind')
	// The length is checked before any kind.
	assert audit_err(pl, p, []string{len: max_audit_requests + 1, init: ''}) == long_audit
}

fn test_checks_run_in_order() {
	pl := planner_of(Config{}, [native('a')])
	p := profile_of([])
	assert resolve_err(Planner{}, Profile{}, '') == not_planner
	assert resolve_err(pl, Profile{}, '') == not_profile
	assert resolve_err(pl, p, '') == id_msg('kind')
	assert audit_err(Planner{}, Profile{}, ['']) == not_planner
	assert audit_err(pl, Profile{}, []string{len: max_audit_requests + 1, init: ''}) == not_profile
	mut zero := Planner{}
	assert add_err(mut zero, Rule{}) == not_planner
	mut zp := Profile{}
	assert grant_err(mut zp, '') == not_profile
}

fn check_planner_fails_closed(base Planner) {
	mut pl := base
	p := profile_of(['a'])
	assert add_err(mut pl, native('a')) == not_planner
	assert clear_err(mut pl) == not_planner
	assert resolve_err(pl, p, 'a') == not_planner
	assert audit_err(pl, p, []) == not_planner
	assert !pl.is_initialized() && pl.rule_count() == 0
	assert plan_state(pl) == plan_state(base)
}

fn check_profile_fails_closed(base Profile) {
	mut p := base
	assert grant_err(mut p, 'a') == not_profile
	assert revoke_err(mut p, 'a') == not_profile
	assert !p.is_initialized() && p.name() == '' && !p.has('a') && p.caps().len == 0
	assert p.len() == 0 && prof_state(p) == prof_state(base)
	pl := planner_of(Config{}, [native('a')])
	assert resolve_err(pl, p, 'a') == not_profile
	assert audit_err(pl, p, ['a']) == not_profile
}

fn test_zero_values_fail_closed() {
	check_planner_fails_closed(Planner{})
	check_profile_fails_closed(Profile{})
}

fn test_json_decoding_cannot_make_a_usable_planner_or_profile() {
	rules := '"rules":[{"kind":"a","resolution":"native","fidelity":"exact"}]'
	planner := json2.decode[Planner]('{"initialized":true,"config":{"max_rules":5,"max_chain":3},${rules}}')!
	check_planner_fails_closed(planner)
	assert planner.config != Config{ max_rules: 5, max_chain: 3 } && planner.rules.len == 0
	profile := json2.decode[Profile]('{"initialized":true,"target":"web","granted":["a","b"]}')!
	check_profile_fails_closed(profile)
	assert profile.target == '' && profile.granted.len == 0
}

fn test_profile_copies_are_independent() {
	base := profile_of(['a', 'b'])
	mut granted := base
	granted.grant('c')!
	assert base.caps() == ['a', 'b'] && granted.caps() == ['a', 'b', 'c']
	mut revoked := base
	revoked.revoke('a')!
	assert base.caps() == ['a', 'b'] && revoked.caps() == ['b']
	// Appending in place would leave spare capacity after these grants, which two copies would share.
	mut roomy := profile_of(['a'])
	for cap in ['b', 'c', 'd', 'e'] {
		roomy.grant(cap)!
	}
	mut one := roomy
	mut two := roomy
	one.grant('x')!
	two.grant('y')!
	assert one.caps() == ['a', 'b', 'c', 'd', 'e', 'x'] && two.caps().last() == 'y'
	assert roomy.caps() == ['a', 'b', 'c', 'd', 'e'] && !roomy.has('x') && !one.has('y')
	mut input := ['p', 'q']
	made := new_profile('t', input)!
	input[0] = 'changed'
	assert made.caps() == ['p', 'q'] && made.has('p')
	mut out := made.caps()
	out[0] = 'changed'
	assert made.caps() == ['p', 'q']
}

fn test_planner_copies_are_independent() {
	base := planner_of(Config{}, [native('a')])
	p := profile_of([])
	mut added := base
	added.add_rule(native('b'))!
	assert base.rule_count() == 1 && added.rule_count() == 2
	assert base.resolve(p, 'b')!.reason == no_rule
	mut cleared := base
	count := cleared.clear_rules()!
	assert count == 1 && cleared.rule_count() == 0
	assert base.rule_count() == 1 && base.resolve(p, 'a')!.resolution == .native
	// Appending in place would leave spare capacity after five rules, which two copies would share.
	mut grown := planner_of(Config{}, ['a', 'b', 'c', 'd', 'e'].map(native(it)))
	mut one := grown
	mut two := grown
	one.add_rule(native('x'))!
	two.add_rule(down('x', 'a', .fallback))!
	assert one.resolve(p, 'x')!.resolution == .native
	assert two.resolve(p, 'x')!.resolution == .semantic_downgrade
	assert grown.resolve(p, 'x')!.reason == no_rule
	grown.add_rule(native('z'))!
	assert one.rule_count() == 6 && two.rule_count() == 6 && grown.rule_count() == 6
	assert one.resolve(p, 'x')!.resolution == .native && one.resolve(p, 'z')!.reason == no_rule
}

fn test_add_rule_keeps_its_own_copy_of_required_caps() {
	mut pl := planner_of(Config{}, [])
	mut need := ['gpu', 'audio']
	pl.add_rule(Rule{ kind: 'video', required_caps: need, resolution: .native, fidelity: .exact })!
	need[0] = 'audio2'
	need << 'net'
	res := pl.resolve(profile_of(['audio']), 'video')!
	assert res.missing_caps == ['gpu'] && pl.rules[0].required_caps == ['gpu', 'audio']
	assert pl.resolve(profile_of(['gpu', 'audio']), 'video')!.resolution == .native
}

struct Lcg {
mut:
	state u64
}

fn (mut r Lcg) below(n int) int {
	r.state = r.state * u64(6364136223846793005) + u64(1442695040888963407)
	return int((r.state >> 33) % u64(n))
}

const pool_kinds = ['a', 'b', 'c', 'd', 'e']!
const pool_caps = ['p', 'q', 'r']!
// Downgrades are drawn three times as often, so that cycles and long chains occur.
const weighted = [ResolutionKind.unsupported, .semantic_downgrade, .semantic_downgrade,
	.semantic_downgrade, .custom_render, .native]!

fn random_rule(mut r Lcg, n int) Rule {
	at := r.below(pool_kinds.len)
	kind := pool_kinds[at]
	mut need := []string{}
	for cap in pool_caps {
		if r.below(4) == 0 { need << cap }
	}
	resolution := weighted[r.below(weighted.len)]
	mut fidelity := all_fidelities[r.below(all_fidelities.len)]
	reason := if r.below(2) == 0 { '' } else { 'rule ${n}' }
	mut effective := ''
	if resolution == .semantic_downgrade {
		effective = pool_kinds[(at + 1 + r.below(pool_kinds.len - 1)) % pool_kinds.len]
	} else if resolution == .unsupported {
		fidelity = .degraded
	} else if r.below(2) == 0 {
		effective = kind
	}
	return Rule{
		kind:          kind
		required_caps: need
		effective:     effective
		resolution:    resolution
		fidelity:      fidelity
		reason:        reason
	}
}

fn has_all(need []string, have []string) bool {
	for cap in need {
		if cap !in have { return false }
	}
	return true
}

fn model_stop(chain []string, reasons []string, why string, lacking []string) Resolution {
	mut parts := reasons.clone()
	if why != '' { parts << why }
	return Resolution{
		requested:    chain[0]
		resolution:   .unsupported
		fidelity:     .degraded
		chain:        chain
		missing_caps: lacking
		reason:       parts.join('; ')
	}
}

// model follows the rules recursively over filtered lists, in a different shape from walk.
fn model(rules []Rule, have []string, limit int, chain []string, reasons []string, low Fidelity) Resolution {
	kind := chain.last()
	mine := rules.filter(it.kind == kind)
	if mine.len == 0 { return model_stop(chain, reasons, no_rule, []) }
	applies := mine.filter(has_all(it.required_caps, have))
	if applies.len == 0 {
		return model_stop(chain, reasons, caps_missing, mine[0].required_caps.filter(it !in have))
	}
	rule := applies[0]
	mut seen := reasons.clone()
	if rule.reason != '' { seen << rule.reason }
	if rule.resolution == .unsupported { return model_stop(chain, seen, '', []) }
	lowest := if int(rule.fidelity) < int(low) { rule.fidelity } else { low }
	if rule.resolution != .semantic_downgrade {
		return Resolution{
			requested:  chain[0]
			effective:  kind
			resolution: if chain.len == 1 {
				rule.resolution
			} else {
				ResolutionKind.semantic_downgrade
			}
			fidelity:   lowest
			chain:      chain
			reason:     seen.join('; ')
		}
	}
	if rule.effective in chain { return model_stop(chain, seen, cycle, []) }
	if chain.len - 1 == limit { return model_stop(chain, seen, too_deep, []) }
	mut next := chain.clone()
	next << rule.effective
	return model(rules, have, limit, next, seen, lowest)
}

fn test_random_rules_match_a_recursive_model() {
	mut seen := map[string]int{}
	for round in 0 .. 400 {
		mut r := Lcg{
			state: u64(round + 1)
		}
		limit := 1 + r.below(3)
		mut rules := []Rule{}
		// Drawn before the loop, because V 0.5.2 evaluates the bound of a range on every pass.
		rule_total := 2 + r.below(14)
		for n in 0 .. rule_total {
			rules << random_rule(mut r, n)
		}
		mut have := []string{}
		for cap in pool_caps {
			if r.below(2) == 0 { have << cap }
		}
		pl := planner_of(Config{ max_chain: limit }, rules)
		profile := profile_of(have)
		mut kinds := []string{}
		for kind in pool_kinds {
			want := model(rules, have, limit, [kind], [], .exact)
			got := pl.resolve(profile, kind)!
			assert '${got}' == '${want}', 'round ${round} kind ${kind}'
			key := if want.resolution == .unsupported {
				want.reason.all_after_last('; ')
			} else {
				want.resolution.str()
			}
			seen[key]++
			kinds << kind
			kinds << kind
		}
		sum := pl.audit(profile, kinds)!
		assert sum.total == kinds.len
		assert sum.native_count + sum.custom_count + sum.downgrade_count + sum.unsupported_count == kinds.len
		for i, res in sum.resolutions {
			assert '${res}' == '${pl.resolve(profile, kinds[i])!}'
		}
	}
	for key in ['native', 'custom_render', 'semantic_downgrade', no_rule, caps_missing, cycle,
		too_deep] {
		assert seen[key] >= 20, key
	}
}
