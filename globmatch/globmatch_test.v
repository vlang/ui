module globmatch

import time
import x.json2

fn must(pat string, opts MatchOptions) Pattern {
	return compile(pat, opts) or { panic('compile failed: ${pat}') }
}

fn check(pat string, path string, want bool) {
	got := must(pat, MatchOptions{}).matches(path) or { panic('matches failed: ${pat} ${path}') }
	assert got == want
}

fn check_fold(pat string, path string, want bool) {
	got := must(pat, MatchOptions{ case_sensitive: false }).matches(path) or { panic('matches failed: ${pat} ${path}') }
	assert got == want
}

fn compile_msg(pat string) string {
	compile(pat, MatchOptions{}) or { return err.msg() }
	return 'no error'
}

fn matches_msg(p Pattern, path string) string {
	p.matches(path) or { return err.msg() }
	return 'no error'
}

fn enc(cp int) string {
	mut b := []u8{}
	if cp < 0x80 {
		b << u8(cp)
	} else if cp < 0x800 {
		b << u8(0xc0 | (cp >> 6))
		b << u8(0x80 | (cp & 0x3f))
	} else if cp < 0x10000 {
		b << u8(0xe0 | (cp >> 12))
		b << u8(0x80 | ((cp >> 6) & 0x3f))
		b << u8(0x80 | (cp & 0x3f))
	} else {
		b << u8(0xf0 | (cp >> 18))
		b << u8(0x80 | ((cp >> 12) & 0x3f))
		b << u8(0x80 | ((cp >> 6) & 0x3f))
		b << u8(0x80 | (cp & 0x3f))
	}
	return b.bytestr()
}

fn rules(specs []string, opts RuleOptions) RuleSet {
	mut rs := new_rule_set(opts) or { panic('new_rule_set failed') }
	for sp in specs {
		kind := if sp.starts_with('+') { RuleKind.include } else { RuleKind.exclude }
		rs.add_rule(Rule{ pattern: sp[1..], kind: kind }) or { panic('add_rule failed') }
	}
	return rs
}

fn expect_hit(rs RuleSet, path string, want bool) {
	got := rs.evaluate(path) or { panic('evaluate failed') }
	assert got.matched == want
}

fn expect_add_msg(mut rs RuleSet, pat string, want string) {
	mut msg := 'no error'
	rs.add_rule(Rule{ pattern: pat }) or { msg = err.msg() }
	assert msg == want
}

fn decide(rs RuleSet, path string) Decision {
	return rs.evaluate(path) or { panic('evaluate failed') }
}

fn test_star_and_question() {
	check('*.v', 'main.v', true)
	check('*.v', '.v', true)
	check('*.v', 'a/main.v', false)
	check('*', 'a', true)
	check('a*b', 'ab', true)
	check('a*b', 'a/b', false)
	check('a*b*c', 'aXbYc', true)
	check('a*b*c', 'aXcYb', false)
	check('a?c', 'abc', true)
	check('a?c', 'ac', false)
	check('a?c', 'a/c', false)
	check('?', 'é', false)
	check('?', 'é', true)
	check('a?', 'aé', true)
	check('a?', 'aéz', false)
	check('???', 'aé€', true)
	check('src/*/main.v', 'src/ui/main.v', true)
	check('src/*/main.v', 'src/main.v', false)
}

fn test_globstar_forms() {
	check('**', 'a', true)
	check('**', 'a/b/c', true)
	check('**/*.v', 'main.v', true)
	check('**/*.v', 'ui/foo/main.v', true)
	check('**/*.v', 'ui/foo/main.c', false)
	check('a/**/b', 'a/b', true)
	check('a/**/b', 'a/x/y/b', true)
	check('a/**/b', 'a/x/y/c', false)
	check('a/**/b', 'x/a/b', false)
	check('a/**/b', 'a/b/c', false)
	check('a/**', 'a', true)
	check('a/**', 'a/b', true)
	check('a/**', 'a/b/c/d', true)
	check('a/**', 'ab/c', false)
	check('a/**', 'b/a', false)
	check('**/a', 'a', true)
	check('**/a', 'x/y/a', true)
	check('**/a', 'x/y/ab', false)
	check('**/**', 'a', true)
	check('a/**/**/b', 'a/b', true)
	check('a/**/**/b', 'a/p/q/b', true)
	check('**/a/**', 'x/a/y', true)
	check('**/a/**', 'a', true)
	check('**/a/**', 'x/y', false)
	check('\\**', '*', true)
	check('\\**', '*x', true)
}

fn test_classes() {
	check('[abc]', 'b', true)
	check('[abc]', 'd', false)
	check('[a-c]x', 'bx', true)
	check('[a-c]x', 'dx', false)
	check('[!a-c]x', 'dx', true)
	check('[!a-c]x', 'bx', false)
	check('[^a-c]x', 'dx', true)
	check('[^a-c]x', 'ax', false)
	check('a[!x]b', 'a/b', false)
	check('[!a]', 'é', true)
	check('[à-ÿ]', 'é', true)
	check('[à-ÿ]', 'e', false)
	check('[a-]', '-', true)
	check('[a-]', 'a', true)
	check('[a-]', 'b', false)
	check('[-a]', '-', true)
	check('[a\\-c]', 'b', false)
	check('[a\\-c]', '-', true)
	check('[\\]]', ']', true)
	check('[[]', '[', true)
	check('[!\\]a]', ']', false)
	check('[!\\]a]', 'b', true)
	check('[a-a]', 'a', true)
	check('[a-cx-z]', 'y', true)
	check('[a-cx-z]', 'm', false)
	// The complement of every allowed code point compiles and never matches.
	full := must('[! -\xf4\x8f\xbf\xbf]', MatchOptions{})
	for path in ['a', ' ', 'é', '\xf4\x8f\xbf\xbf'] {
		got := full.matches(path) or { true }
		assert !got
	}
	// A range spanning '/' is accepted; segments never contain '/'.
	check('[+-0]', ',', true)
	check('a[+-0]b', 'a/b', false)
}

fn test_other_dialect_syntax() {
	for pat in ['[[:alpha:]]', '[a[:digit:]]', '[!a[:x]', '[a-[:]', 'x/[[:space:]]', '[[=a=]]',
		'[[.a.]]', '[a[=x=]b]', '[a[.ch.]b]'] {
		assert compile_msg(pat) == 'globmatch: POSIX bracket form not supported'
	}
	mut rs := rules(['-keep'], RuleOptions{})
	expect_add_msg(mut rs, '[[:alpha:]]', 'globmatch: POSIX bracket form not supported')
	expect_add_msg(mut rs, '[a[:digit:]]', 'globmatch: POSIX bracket form not supported')
	expect_add_msg(mut rs, '[[=a=]]', 'globmatch: POSIX bracket form not supported')
	expect_add_msg(mut rs, '[[.a.]]', 'globmatch: POSIX bracket form not supported')
	assert rs.len() == 1
	expect_hit(rs, 'a]', false)
	check('[\\[:]', ':', true)
	check('[\\[:]', '[', true)
	check('[\\[.]', '.', true)
	check('[\\[.]', '[', true)
	check('[\\[=]', '=', true)
	check('[\\[=]', '[', true)
	check('[:alpha:]', 'a', true)
	check('{a,b}', '{a,b}', true)
	check('{a,b}', 'a', false)
	check('!keep.log', '!keep.log', true)
	check('!keep.log', 'keep.log', false)
	check('!keep.log', 'other.log', false)
	check('@(a|b)', '@(a|b)', true)
	check('@(a|b)', 'a', false)
	check('C:/dir', 'C:/dir', true)
	check('C:/dir', 'dir', false)
	check('C:dir', 'C:dir', true)
	check('C:/dir', '/C://dir/', true)
	check_fold('!keep.log', '!KEEP.LOG', true)
	check('**', 'C:/dir', true)
	check('*/dir', 'C:/dir', true)
}

fn test_case_insensitive() {
	check_fold('*.V', 'main.v', true)
	check_fold('MAIN.v', 'main.V', true)
	check_fold('[a-c]', 'B', true)
	check_fold('[A-C]', 'b', true)
	check_fold('[!a-c]', 'B', false)
	check_fold('[!a-c]', 'D', true)
	check_fold('[!A-C]', 'd', true)
	check_fold('a', 'á', false)
	check_fold('É', 'é', false)
	check_fold('@', '`', false)
	check_fold('\\[', '{', false)
	check_fold('\\{', '[', false)
	check_fold('[\\[]', '{', false)
	check_fold('Z', 'z', true)
	check_fold('a', '`', false)
	check_fold('[`-a]', 'A', true)
	check('MAIN.v', 'main.V', false)
	check('[a-c]', 'B', false)
}

fn test_escapes() {
	check('\\*', '*', true)
	check('\\*', 'a', false)
	check('\\?', '?', true)
	check('\\?', 'a', false)
	check('\\[a]', '[a]', true)
	check('\\[a]', 'a', false)
	assert compile_msg('\\\\') == 'globmatch: escaped backslash'
	assert compile_msg('[a\\\\]') == 'globmatch: escaped backslash'
	check('\\a', 'a', true)
	check('a\\*b', 'a*b', true)
	check('a\\*b', 'axb', false)
	check('\\é', 'é', true)
	check('*\\*', 'ab*', true)
	check('*\\*', 'ab', false)
}

fn test_slash_handling() {
	check('a/b', 'a/b', true)
	check('a/b', '/a/b/', true)
	check('a/b', 'a//b', true)
	check('/a//b/', 'a/b', true)
	check('a/b', 'a', false)
	check('a', 'a/b', false)
	check('a/b', 'a/b/c', false)
	check('//a', 'a', true)
	check('a b', 'a b', true)
	check('a/../b', 'b', false)
	check('a/../b', 'a/../b', true)
	check('..', '..', true)
	check('./a', 'a', false)
	check('*', '.env', true)
	check('?v', '.v', true)
}

fn test_invalid_patterns() {
	bad := ['***', 'a**b', '**a', 'a**', '**a/b', 'a/**b', '*a**', '****', '[', '[abc', '[]', '[!]',
		'[^]', '[z-a]', '[a/b]', '[/]', 'a\\', '\\', '\\/', 'a/\\/b', '[a\\', '[a-/]', '[a\\/]',
		'', '/', '//', '[a-', '[a-z', '[\\']
	mut refused := 0
	for pat in bad {
		compile(pat, MatchOptions{}) or {
			refused++
			continue
		}
	}
	assert refused == bad.len
	assert bad.len == 29
}

fn test_limits() {
	long := '?'.repeat(max_pattern_bytes)
	p := must(long, MatchOptions{})
	assert p.tokens.len == max_pattern_bytes
	assert compile_msg(long + '?') == 'globmatch: pattern too long'
	mixed := must('a/'.repeat(max_pattern_bytes / 2), MatchOptions{})
	assert mixed.tokens.len == 255
	pat := must('**', MatchOptions{})
	edge := 'a'.repeat(max_path_bytes)
	ok := pat.matches(edge) or { false }
	assert ok
	assert matches_msg(pat, edge + 'a') == 'globmatch: path too long'
	slashes := '/'.repeat(max_path_bytes)
	assert matches_msg(pat, slashes) == 'globmatch: empty path'
	assert matches_msg(pat, slashes + '/') == 'globmatch: path too long'
	// Two-byte code points reach the byte limits with half as many characters.
	wide := 'é'.repeat(max_pattern_bytes / 2)
	assert must(wide, MatchOptions{}).tokens.len == 128
	assert compile_msg(wide + 'é') == 'globmatch: pattern too long'
	wide_path := 'é'.repeat(max_path_bytes / 2)
	wide_ok := pat.matches(wide_path) or { false }
	assert wide_ok
	assert matches_msg(pat, wide_path + 'a') == 'globmatch: path too long'
	assert max_pattern_bytes == 256
	assert max_path_bytes == 1024
	assert max_rules_limit == 512
	assert default_max_rules == 128
}

fn test_utf8_refusals() {
	raw := ['\xc0\xaf', '\xc1\xbf', '\xe0\x80\xaf', '\xf0\x80\x80\xaf', '\xed\xa0\x80', '\xed\xbf\xbf',
		'\xf4\x90\x80\x80', '\xf5\x80\x80\x80', '\xf8\x88\x80\x80\x80', '\xf9\x80\x80\x80', '\xfe',
		'\xff', '\x80', '\xbf', 'id\xc2', '\xc3\xc3', '\xe2\x82', '\xf0\x9f\x98', '\xe2\x28\xa1',
		'\xc2', '\xf0\x9f\x98\x28', '\xe0\x9f\xbf', '\xf0\x8f\xbf\xbf', '\xf8\x90\x80\x80', '\xfc\x80\x80\x80',
		'\xc1\x81']
	for s in raw {
		assert compile_msg('a' + s + 'b') == 'globmatch: invalid pattern text'
		assert compile_msg(s) == 'globmatch: invalid pattern text'
		assert matches_msg(must('**', MatchOptions{}), 'a' + s + 'b') == 'globmatch: invalid path text'
		assert matches_msg(must('**', MatchOptions{}), s) == 'globmatch: invalid path text'
	}
	assert raw.len == 26
}

fn test_forbidden_code_points_and_neighbors() {
	banned := [0x00, 0x01, 0x09, 0x0a, 0x0d, 0x1b, 0x1f, 0x7f, 0x80, 0x85, 0x9f, 0x61c, 0x200e,
		0x200f, 0x2028, 0x2029, 0x202a, 0x202b, 0x202c, 0x202d, 0x202e, 0x2066, 0x2067, 0x2068,
		0x2069]
	for cp in banned {
		s := 'a' + enc(cp) + 'b'
		assert compile_msg(s) == 'globmatch: invalid pattern text'
		assert matches_msg(must('**', MatchOptions{}), s) == 'globmatch: invalid path text'
	}
	assert banned.len == 25
	allowed_cps := [0x20, 0x7e, 0xa0, 0xa1, 0xff, 0x61b, 0x61d, 0x167f, 0x1681, 0x1fff, 0x200b,
		0x200c, 0x200d, 0x2010, 0x2027, 0x202f, 0x2030, 0x2065, 0x206a, 0x3000, 0x3001, 0x7ff,
		0x800, 0xfffd, 0xffff, 0x10000, 0x1f600, 0x10ffff, 0xd7ff, 0xe000]
	for cp in allowed_cps {
		s := 'a' + enc(cp) + 'b'
		p := must(s, MatchOptions{})
		ok := p.matches(s) or { false }
		assert ok
		assert p.source() == s
	}
	assert allowed_cps.len == 30
	for cp in [0xd800, 0xdbff, 0xdc00, 0xdfff, 0x110000, 0x1fffff] {
		assert compile_msg('a' + enc(cp)) == 'globmatch: invalid pattern text'
	}
}

fn test_backslash_in_path_refused() {
	p := must('**', MatchOptions{})
	assert matches_msg(p, 'a\\b') == 'globmatch: invalid path text'
	assert matches_msg(p, '\\') == 'globmatch: invalid path text'
}

fn test_adversarial_is_fast() {
	pat := must('*a'.repeat(12) + '*b', MatchOptions{})
	subject := 'a'.repeat(500)
	mut best := u64(1000000000)
	for _ in 0 .. 5 {
		t0 := time.sys_mono_now()
		got := pat.matches(subject) or { true }
		took := time.sys_mono_now() - t0
		assert got == false
		if took < best {
			best = took
		}
	}
	// A backtracking matcher needs far longer than this; the DP needs microseconds.
	assert best < 500000000
	deep := must('**/' + '*a'.repeat(6) + '*/**/x', MatchOptions{})
	got := deep.matches('a/'.repeat(500)) or { true }
	assert got == false
	star_heavy := must('**/a*a*a*a*a*a*a*a*a*a*b', MatchOptions{})
	got2 := star_heavy.matches('a'.repeat(300) + '/' + 'a'.repeat(300)) or { true }
	assert got2 == false
}

fn test_rule_set_last_match_wins() {
	rs := rules(['-*.log', '+keep.log', '-**/scratch/**', '-keep.log'], RuleOptions{})
	assert rs.len() == 4
	d1 := decide(rs, 'a.log')
	assert d1.matched && d1.excluded && d1.rule_index == 0
	d2 := decide(rs, 'keep.log')
	assert d2.matched && d2.excluded && d2.rule_index == 3
	d3 := decide(rs, 'x/scratch/y')
	assert d3.matched && d3.excluded && d3.rule_index == 2
	d4 := decide(rs, 'main.v')
	assert !d4.matched && !d4.excluded && d4.rule_index == -1
	rs2 := rules(['-*.log', '+keep.log'], RuleOptions{})
	d5 := decide(rs2, 'keep.log')
	assert d5.matched && !d5.excluded && d5.rule_index == 1
	d6 := decide(rs2, 'other.log')
	assert d6.matched && d6.excluded && d6.rule_index == 0
	rs3 := rules(['+*.v', '-*'], RuleOptions{})
	d7 := decide(rs3, 'a.v')
	assert d7.excluded && d7.rule_index == 1
	zero := Rule{
		pattern: 'x'
	}
	assert zero.kind == .exclude
	empty := rules([], RuleOptions{})
	d8 := decide(empty, 'anything')
	assert !d8.matched && d8.rule_index == -1
	assert empty.len() == 0
}

fn test_filter_paths() {
	rs := rules(['-**/*.log', '+important.log', '-build/**'], RuleOptions{})
	out := rs.filter_paths(['a.log', 'important.log', 'src/main.v', 'build/x/y.o', '/src//util.v',
		'build', 'x/important.log']) or {
		panic('filter failed')
	}
	assert out == ['important.log', 'src/main.v', '/src//util.v']
	none_left := rs.filter_paths([]) or { panic('filter failed') }
	assert none_left.len == 0
	mut failed := false
	rs.filter_paths(['src/main.v', 'ok/x', 'bad\\path', 'z']) or { failed = true }
	assert failed
	mut empty_failed := false
	rs.filter_paths(['a', '']) or { empty_failed = true }
	assert empty_failed
	ci := rules(['-*.LOG'], RuleOptions{ case_sensitive: false })
	kept := ci.filter_paths(['a.log', 'b.Log', 'c.txt']) or { panic('filter failed') }
	assert kept == ['c.txt']
}

fn test_two_copy_isolation_on_add() {
	mut a := rules(['-one', '-two', '-three'], RuleOptions{})
	mut p := a
	mut q := a
	p.add_rule(Rule{ pattern: 'from_p' }) or { panic('add failed') }
	q.add_rule(Rule{ pattern: 'from_q', kind: .include }) or { panic('add failed') }
	assert a.len() == 3
	assert p.len() == 4
	assert q.len() == 4
	dp := decide(p, 'from_p')
	dq := decide(q, 'from_q')
	assert dp.matched && dp.excluded && dp.rule_index == 3
	assert dq.matched && !dq.excluded && dq.rule_index == 3
	expect_hit(p, 'from_q', false)
	expect_hit(q, 'from_p', false)
	expect_hit(a, 'from_p', false)
	expect_hit(a, 'from_q', false)
	a.add_rule(Rule{ pattern: 'from_a' }) or { panic('add failed') }
	expect_hit(p, 'from_a', false)
	expect_hit(q, 'from_a', false)
	expect_hit(a, 'from_a', true)
}

fn test_two_copy_isolation_on_clear() {
	mut a := rules(['-one', '-two'], RuleOptions{})
	mut b := a
	b.clear() or { panic('clear failed') }
	assert a.len() == 2
	assert b.len() == 0
	expect_hit(a, 'one', true)
	expect_hit(b, 'one', false)
	b.add_rule(Rule{ pattern: 'fresh' }) or { panic('add failed') }
	expect_hit(b, 'fresh', true)
	expect_hit(a, 'fresh', false)
	assert a.len() == 2
	a.clear() or { panic('clear failed') }
	assert b.len() == 1
}

fn test_clear_keeps_capacity_and_case_mode() {
	mut rs := new_rule_set(RuleOptions{ max_rules: 3, case_sensitive: false }) or { panic('new failed') }
	for round in 0 .. 2 {
		for k in 0 .. 3 {
			rs.add_rule(Rule{ pattern: 'R${round}${k}' }) or { panic('add failed') }
		}
		assert rs.len() == 3
		expect_add_msg(mut rs, 'x', 'globmatch: rule limit reached')
		assert rs.len() == 3
		expect_hit(rs, 'r${round}0', true)
		rs.clear() or { panic('clear failed') }
		assert rs.len() == 0
	}
}

fn test_rule_set_options() {
	for bad in [0, -1, max_rules_limit + 1, 100000] {
		mut msg := ''
		new_rule_set(RuleOptions{ max_rules: bad }) or { msg = err.msg() }
		assert msg == 'globmatch: invalid max_rules'
	}
	lo := new_rule_set(RuleOptions{ max_rules: 1 }) or { panic('one failed') }
	assert lo.len() == 0
	hi := new_rule_set(RuleOptions{ max_rules: max_rules_limit }) or { panic('limit failed') }
	assert hi.len() == 0
	mut def := new_rule_set(RuleOptions{}) or { panic('default failed') }
	for k in 0 .. default_max_rules {
		def.add_rule(Rule{ pattern: 'p${k}' }) or { panic('add failed') }
	}
	assert def.len() == 128
	cs := rules(['-*.LOG'], RuleOptions{})
	assert !decide(cs, 'a.log').matched
	assert decide(cs, 'a.LOG').excluded
	expect_add_msg(mut def, 'extra', 'globmatch: rule limit reached')
	assert def.len() == 128
	expect_hit(def, 'extra', false)
	mut big := new_rule_set(RuleOptions{ max_rules: max_rules_limit }) or { panic('limit failed') }
	for k in 0 .. max_rules_limit {
		big.add_rule(Rule{ pattern: 'p${k}' }) or { panic('add failed') }
	}
	assert big.len() == 512
	expect_add_msg(mut big, 'extra', 'globmatch: rule limit reached')
	assert big.len() == 512
	mut tiny := new_rule_set(RuleOptions{ max_rules: 1 }) or { panic('one failed') }
	tiny.add_rule(Rule{ pattern: 'only' }) or { panic('add failed') }
	expect_add_msg(mut tiny, 'two', 'globmatch: rule limit reached')
	assert tiny.len() == 1
	expect_hit(tiny, 'only', true)
}

fn test_int_extremes_are_refused() {
	for bad in [min_int, max_int, min_int + 1, max_int - 1] {
		mut msg := ''
		new_rule_set(RuleOptions{ max_rules: bad }) or { msg = err.msg() }
		assert msg == 'globmatch: invalid max_rules'
	}
}

fn test_failed_add_leaves_state_unchanged() {
	mut rs := rules(['-keep'], RuleOptions{})
	for bad in ['[', '***', '', 'a\\', '[z-a]'] {
		mut msg := ''
		rs.add_rule(Rule{ pattern: bad }) or { msg = err.msg() }
		assert msg != ''
		assert rs.len() == 1
	}
	bad_kind := [42]
	mut kind_msg := ''
	rs.add_rule(Rule{ pattern: 'x', kind: unsafe { RuleKind(bad_kind[0]) } }) or { kind_msg = err.msg() }
	assert kind_msg == 'globmatch: invalid rule kind'
	assert rs.len() == 1
	neg := [-1]
	mut neg_msg := ''
	rs.add_rule(Rule{ pattern: 'x', kind: unsafe { RuleKind(neg[0]) } }) or { neg_msg = err.msg() }
	assert neg_msg == 'globmatch: invalid rule kind'
	assert rs.len() == 1
	expect_hit(rs, 'x', false)
}

fn test_zero_values_fail_closed() {
	p := Pattern{}
	assert matches_msg(p, 'a') == 'globmatch: uninitialized pattern'
	assert matches_msg(p, '') == 'globmatch: uninitialized pattern'
	assert p.source() == ''
	mut rs := RuleSet{}
	assert rs.len() == 0
	mut m1 := ''
	rs.add_rule(Rule{ pattern: 'a' }) or { m1 = err.msg() }
	assert m1 == 'globmatch: uninitialized rule set'
	mut m2 := ''
	rs.clear() or { m2 = err.msg() }
	assert m2 == 'globmatch: uninitialized rule set'
	mut m3 := ''
	rs.evaluate('a') or { m3 = err.msg() }
	assert m3 == 'globmatch: uninitialized rule set'
	mut m4 := ''
	rs.filter_paths([]) or { m4 = err.msg() }
	assert m4 == 'globmatch: uninitialized rule set'
	assert rs.len() == 0
}

fn test_forged_json_fails_closed() {
	mut decoded := 0
	for src in ['{}', '{"initialized":true}',
		'{"initialized":true,"raw":"**","case_sensitive":true,"tokens":[]}', '[1,2]'] {
		p := json2.decode[Pattern](src) or { continue }
		assert matches_msg(p, 'a') == 'globmatch: uninitialized pattern'
		assert p.source() == ''
		mut rs := json2.decode[RuleSet](src) or { continue }
		decoded++
		assert rs.len() == 0
		expect_add_msg(mut rs, 'a', 'globmatch: uninitialized rule set')
		mut m := ''
		rs.clear() or { m = err.msg() }
		assert m == 'globmatch: uninitialized rule set'
		mut m2 := ''
		rs.evaluate('a') or { m2 = err.msg() }
		assert m2 == 'globmatch: uninitialized rule set'
		mut m3 := ''
		rs.filter_paths(['a']) or { m3 = err.msg() }
		assert m3 == 'globmatch: uninitialized rule set'
	}
	// The three objects must decode, or the checks in the loop never ran on forged fields.
	assert decoded >= 3
	mut pat_failed := false
	json2.decode[Pattern]('[1,2]') or { pat_failed = true }
	assert pat_failed
	mut set_failed := false
	json2.decode[RuleSet]('[1,2]') or { set_failed = true }
	assert set_failed
}

fn test_error_text_is_fixed() {
	long_pat := 'SENTINEL' + '?'.repeat(max_pattern_bytes)
	long_path := 'SENTINEL' + 'a'.repeat(max_path_bytes)
	any := must('**', MatchOptions{})
	cases := [
		[compile_msg(''), 'globmatch: empty pattern'],
		[compile_msg('///'), 'globmatch: empty pattern'],
		[compile_msg(long_pat), 'globmatch: pattern too long'],
		[compile_msg('SENTINEL\xff'), 'globmatch: invalid pattern text'],
		[compile_msg('SENTINEL\x00'), 'globmatch: invalid pattern text'],
		[compile_msg('SENTINEL***'), 'globmatch: misplaced star run'],
		[compile_msg('SENTINEL**'), 'globmatch: misplaced star run'],
		[compile_msg('SENTINEL[abc'), 'globmatch: unclosed character class'],
		[compile_msg('SENTINEL[]'), 'globmatch: empty character class'],
		[compile_msg('SENTINEL[!]'), 'globmatch: empty character class'],
		[compile_msg('SENTINEL[z-a]'), 'globmatch: reversed character range'],
		[compile_msg('SENTINEL[a/b]'), 'globmatch: separator in character class'],
		[compile_msg('SENTINEL\\'), 'globmatch: trailing escape'],
		[compile_msg('SENTINEL[a\\'), 'globmatch: trailing escape'],
		[compile_msg('SENTINEL\\/'), 'globmatch: escaped separator'],
		[compile_msg('SENTINEL[\\/]'), 'globmatch: escaped separator'],
		[compile_msg('SENTINEL\\\\'), 'globmatch: escaped backslash'],
		[matches_msg(any, long_path), 'globmatch: path too long'],
		[matches_msg(any, 'SENTINEL\xff'), 'globmatch: invalid path text'],
		[matches_msg(any, 'SENTINEL\\x'), 'globmatch: invalid path text'],
		[matches_msg(any, ''), 'globmatch: empty path'],
		[matches_msg(Pattern{}, 'SENTINEL'), 'globmatch: uninitialized pattern'],
	]
	for c in cases {
		assert c[0] == c[1]
		assert !c[0].contains('SENTINEL')
	}
	assert cases.len == 22
	rs := rules(['-SENTINEL'], RuleOptions{ max_rules: 1 })
	mut full := rs
	expect_add_msg(mut full, 'SENTINEL2', 'globmatch: rule limit reached')
	mut open := rules([], RuleOptions{})
	expect_add_msg(mut open, 'SENTINEL[', 'globmatch: unclosed character class')
	bad_kind := [7]
	mut kind_msg := ''
	open.add_rule(Rule{ pattern: 'SENTINEL', kind: unsafe { RuleKind(bad_kind[0]) } }) or { kind_msg = err.msg() }
	assert kind_msg == 'globmatch: invalid rule kind'
	mut eval_msg := ''
	rs.evaluate('SENTINEL\\x') or { eval_msg = err.msg() }
	assert eval_msg == 'globmatch: invalid path text'
	mut filter_msg := ''
	rs.filter_paths(['ok', 'SENTINEL\xff']) or { filter_msg = err.msg() }
	assert filter_msg == 'globmatch: invalid path text'
	mut empty_msg := ''
	rs.evaluate('') or { empty_msg = err.msg() }
	assert empty_msg == 'globmatch: empty path'
	mut max_msg := ''
	new_rule_set(RuleOptions{ max_rules: 0 }) or { max_msg = err.msg() }
	assert max_msg == 'globmatch: invalid max_rules'
	for m in [kind_msg, eval_msg, filter_msg, empty_msg, max_msg] {
		assert !m.contains('SENTINEL')
	}
}

fn test_source_roundtrip() {
	p := must('/src//**/*.v/', MatchOptions{})
	assert p.source() == '/src//**/*.v/'
	ok := p.matches('src/a/b.v') or { false }
	assert ok
}

// Independent reference: a memoized recursive matcher that works on a
// structured description of the pattern instead of the compiled tokens.
struct GItem {
	kind int // 0 literal, 1 any, 2 star, 3 set
	cp   rune
	neg  bool
	los  []rune
	his  []rune
}

struct GSeg {
	deep  bool
	items []GItem
}

struct Rng {
mut:
	s u64
}

fn (mut r Rng) below(n int) int {
	r.s = r.s * 6364136223846793005 + 1442695040888963407
	return int((r.s >> 33) % u64(n))
}

fn fold1(c rune, fold bool) rune {
	return if fold && c >= `A` && c <= `Z` { c + 32 } else { c }
}

fn ref_in_set(it GItem, c rune, fold bool) bool {
	mut hit := false
	for k in 0 .. it.los.len {
		for ch := it.los[k]; ch <= it.his[k]; ch++ {
			if fold1(ch, fold) == fold1(c, fold) {
				hit = true
			}
		}
	}
	return hit != it.neg
}

fn ref_seg(items []GItem, i int, rs []rune, j int, fold bool, mut memo map[int]bool) bool {
	if i == items.len {
		return j == rs.len
	}
	key := i * 100 + j
	if key in memo {
		return memo[key]
	}
	it := items[i]
	mut res := false
	if it.kind == 2 {
		res = ref_seg(items, i + 1, rs, j, fold, mut memo)
			|| (j < rs.len && ref_seg(items, i, rs, j + 1, fold, mut memo))
	} else if j < rs.len {
		fits := match it.kind {
			0 { fold1(rs[j], fold) == fold1(it.cp, fold) }
			1 { true }
			else { ref_in_set(it, rs[j], fold) }
		}
		res = fits && ref_seg(items, i + 1, rs, j + 1, fold, mut memo)
	}
	memo[key] = res
	return res
}

fn ref_path(segs []GSeg, a int, q [][]rune, b int, fold bool, mut memo map[int]bool) bool {
	if a == segs.len {
		return b == q.len
	}
	key := a * 1000 + b
	if key in memo {
		return memo[key]
	}
	mut res := false
	if segs[a].deep {
		res = ref_path(segs, a + 1, q, b, fold, mut memo)
			|| (b < q.len && ref_path(segs, a, q, b + 1, fold, mut memo))
	} else if b < q.len {
		mut seg_memo := map[int]bool{}
		res = ref_seg(segs[a].items, 0, q[b], 0, fold, mut seg_memo)
			&& ref_path(segs, a + 1, q, b + 1, fold, mut memo)
	}
	memo[key] = res
	return res
}

const alphabet = [`a`, `b`, `c`, `A`, `B`, `.`, `*`, `[`, `é`, `€`]!

fn gen_char(mut r Rng) rune {
	return alphabet[r.below(alphabet.len)]
}

fn gen_item(mut r Rng) GItem {
	roll := r.below(10)
	if roll < 4 {
		return GItem{
			kind: 0
			cp:   gen_char(mut r)
		}
	}
	if roll < 5 {
		return GItem{
			kind: 1
		}
	}
	if roll < 7 {
		return GItem{
			kind: 2
		}
	}
	mut los := []rune{}
	mut his := []rune{}
	count := 1 + r.below(2)
	for _ in 0 .. count {
		lo := gen_char(mut r)
		span := r.below(3)
		mut hi := lo
		if span == 0 && lo >= `a` && lo <= `b` {
			hi = lo + 1
		} else if span == 1 && lo == `A` {
			hi = `B`
		}
		los << lo
		his << hi
	}
	return GItem{
		kind: 3
		neg:  r.below(3) == 0
		los:  los
		his:  his
	}
}

fn esc_char(c rune) string {
	s := c.str()
	return if c == `*` || c == `?` || c == `[` || c == `]` || c == `\\` || c == `-` || c == `!` || c == `^` {
		'\\' + s
	} else {
		s
	}
}

fn render(segs []GSeg) string {
	mut parts := []string{}
	for sg in segs {
		if sg.deep {
			parts << '**'
			continue
		}
		mut s := ''
		for it in sg.items {
			if it.kind == 0 {
				s += esc_char(it.cp)
			} else if it.kind == 1 {
				s += '?'
			} else if it.kind == 2 {
				s += '*'
			} else {
				s += if it.neg { '[!' } else { '[' }
				for k in 0 .. it.los.len {
					s += esc_char(it.los[k])
					if it.his[k] != it.los[k] {
						s += '-' + esc_char(it.his[k])
					}
				}
				s += ']'
			}
		}
		parts << s
	}
	return parts.join('/')
}

fn gen_pattern(mut r Rng) []GSeg {
	mut segs := []GSeg{}
	nseg := 1 + r.below(3)
	for _ in 0 .. nseg {
		if r.below(5) == 0 {
			segs << GSeg{
				deep: true
			}
			continue
		}
		mut items := []GItem{}
		n := 1 + r.below(4)
		for _ in 0 .. n {
			it := gen_item(mut r)
			if it.kind == 2 && items.len > 0 && items.last().kind == 2 {
				continue
			}
			items << it
		}
		segs << GSeg{
			items: items
		}
	}
	return segs
}

fn gen_path(segs []GSeg, mut r Rng, fold bool) [][]rune {
	mut q := [][]rune{}
	if r.below(2) == 0 {
		nq := 1 + r.below(4)
		for _ in 0 .. nq {
			mut one := []rune{}
			nr := 1 + r.below(4)
			for _ in 0 .. nr {
				one << gen_char(mut r)
			}
			q << one
		}
		return q
	}
	for sg in segs {
		if sg.deep {
			extra := r.below(3)
			for _ in 0 .. extra {
				q << [gen_char(mut r)]
			}
			continue
		}
		mut one := []rune{}
		for it in sg.items {
			if it.kind == 0 {
				one << if fold && r.below(2) == 0 && it.cp >= `a` && it.cp <= `z` {
					it.cp - 32
				} else {
					it.cp
				}
			} else if it.kind == 2 {
				extra := r.below(3)
				for _ in 0 .. extra {
					one << gen_char(mut r)
				}
			} else {
				mut pick := gen_char(mut r)
				for _ in 0 .. 10 {
					if it.kind == 1 || ref_in_set(it, pick, fold) {
						break
					}
					pick = gen_char(mut r)
				}
				one << pick
			}
		}
		if one.len == 0 {
			one << `a`
		}
		q << one
	}
	if q.len == 0 {
		q << [`a`]
	}
	return q
}

fn path_string(q [][]rune) string {
	mut parts := []string{}
	for one in q {
		parts << one.string()
	}
	return parts.join('/')
}

fn test_oracle_agrees_with_reference_matcher() {
	mut r := Rng{
		s: 20260109
	}
	mut positives := 0
	mut negatives := 0
	for n in 0 .. 3000 {
		fold := n % 2 == 1
		segs := gen_pattern(mut r)
		q := gen_path(segs, mut r, fold)
		pat_text := render(segs)
		path_text := path_string(q)
		p := compile(pat_text, MatchOptions{ case_sensitive: !fold }) or { panic('oracle pattern rejected') }
		got := p.matches(path_text) or { panic('oracle path rejected') }
		mut memo := map[int]bool{}
		want := ref_path(segs, 0, q, 0, fold, mut memo)
		assert got == want
		if got {
			positives++
		} else {
			negatives++
		}
	}
	assert positives > 600
	assert negatives > 600
}
