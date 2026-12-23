module globmatch

// Glob and ordered path-rule matching; a dynamic program, so no backtracking.
// '/' is the only separator, empty segments are dropped from patterns and
// paths, a backslash in a path is refused, and '.' / '..' are not resolved.
pub const max_pattern_bytes = 256
pub const max_path_bytes = 1024
pub const max_rules_limit = 512
pub const default_max_rules = 128

const err_uninit_rules = 'globmatch: uninitialized rule set'
const err_path_text = 'globmatch: invalid path text'

// MatchOptions: case folding is ASCII only so it never depends on locale.
pub struct MatchOptions {
pub:
	case_sensitive bool = true
}

pub struct RuleOptions {
pub:
	max_rules      int  = default_max_rules
	case_sensitive bool = true
}

enum TokenKind {
	set
	star
	sep
	globstar
}

struct Token {
	kind   TokenKind @[skip]
	neg    bool      @[skip]
	ranges []rune    @[skip]
}

// Pattern is an immutable compiled glob. The zero value and any decoded value
// are uninitialized and refuse to match, so forged input fails closed.
pub struct Pattern {
	initialized    bool    @[skip]
	raw            string  @[skip]
	case_sensitive bool    @[skip]
	tokens         []Token @[skip]
}

// RuleKind lists exclude first so a zero Rule is the restrictive choice.
pub enum RuleKind {
	exclude
	include
}

pub struct Rule {
pub:
	pattern string
	kind    RuleKind = .exclude
}

// Decision reports the winning rule; rule_index is -1 when none matched.
pub struct Decision {
pub:
	matched    bool
	excluded   bool
	rule_index int
}

struct CompiledRule {
	pattern Pattern  @[skip]
	kind    RuleKind @[skip]
}

// RuleSet lets the last match win. add_rule and clear replace the rule array
// so copies made with V's value semantics can be edited independently.
pub struct RuleSet {
mut:
	initialized    bool           @[skip]
	max_rules      int            @[skip]
	case_sensitive bool           @[skip]
	rules          []CompiledRule @[skip]
}

fn fail_if(cond bool, msg string) ! {
	if cond {
		return error(msg)
	}
}

// Strict RFC 3629; the length guard is a subtraction so it cannot overflow.
fn decode_rune(s string, i int) (int, int) {
	b0 := int(s[i])
	n := [1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 2, 2, 3, 4][b0 >> 4]
	if n == 0 || b0 > 0xf4 || n > s.len - i {
		return 0, 0
	}
	mut cp := if n == 1 { b0 } else { b0 & (0xff >> (n + 1)) }
	mut ok := true
	for k in 1 .. n {
		ok = ok && int(s[i + k]) & 0xc0 == 0x80
		cp = cp * 64 + (int(s[i + k]) & 0x3f)
	}
	floors := [0, 0, 0x80, 0x800, 0x10000]
	if !ok || cp < floors[n] || cp > 0x10ffff || (cp >= 0xd800 && cp <= 0xdfff) {
		return 0, 0
	}
	return cp, n
}

// Controls, U+2028, U+2029 and the 12 bidirectional controls can disguise a path.
fn allowed(cp int) bool {
	return !(cp < 0x20 || (cp >= 0x7f && cp <= 0x9f) || cp == 0x61c || (cp >= 0x200e && cp <= 0x200f)
		|| (cp >= 0x2028 && cp <= 0x202e) || (cp >= 0x2066 && cp <= 0x2069))
}

fn decode_text(s string) ?[]rune {
	mut out := []rune{cap: s.len}
	mut i := 0
	for i < s.len {
		cp, n := decode_rune(s, i)
		if n == 0 || !allowed(cp) {
			return none
		}
		out << rune(cp)
		i += n
	}
	return out
}

fn swap_case(r rune) rune {
	return if (r | 0x20) >= `a` && (r | 0x20) <= `z` { r ^ 0x20 } else { r }
}

fn (t Token) has(r rune) bool {
	for k := 0; k < t.ranges.len; k += 2 {
		if r >= t.ranges[k] && r <= t.ranges[k + 1] {
			return true
		}
	}
	return false
}

// Literals and '?' are sets too: one exact range, or an empty negated set.
fn (t Token) accepts(r rune, fold bool) bool {
	return (t.has(r) || (fold && t.has(swap_case(r)))) != t.neg
}

// read_char honors '\' escapes. Raw '/' and '[' reach it only inside a class.
fn read_char(rs []rune, i int) !(rune, int) {
	fail_if(rs[i] == `/`, 'globmatch: separator in character class')!
	fail_if(rs[i] == `[` && i + 1 < rs.len && rs[i + 1] in [`:`, `=`, `.`], 'globmatch: POSIX bracket form not supported')!
	if rs[i] != `\\` {
		return rs[i], i + 1
	}
	fail_if(i + 1 >= rs.len, 'globmatch: trailing escape')!
	fail_if(rs[i + 1] == `/`, 'globmatch: escaped separator')!
	// Paths refuse '\', so an escaped one could never match anything.
	fail_if(rs[i + 1] == `\\`, 'globmatch: escaped backslash')!
	return rs[i + 1], i + 2
}

// A leading ']' closes the class instead of being a member, so empty classes
// are always an error rather than a silent never-match.
fn parse_class(rs []rune, start int) !(Token, int) {
	neg := start + 1 < rs.len && (rs[start + 1] == `!` || rs[start + 1] == `^`)
	mut j := if neg { start + 2 } else { start + 1 }
	mut ranges := []rune{}
	for j < rs.len && rs[j] != `]` {
		lo, after := read_char(rs, j)!
		mut hi := lo
		j = after
		if j + 1 < rs.len && rs[j] == `-` && rs[j + 1] != `]` {
			hi, j = read_char(rs, j + 1)!
			fail_if(hi < lo, 'globmatch: reversed character range')!
		}
		ranges << [lo, hi]
	}
	fail_if(j >= rs.len, 'globmatch: unclosed character class')!
	fail_if(ranges.len == 0, 'globmatch: empty character class')!
	return Token{ kind: .set, neg: neg, ranges: ranges }, j + 1
}

// compile parses '*', '?', '[a-z]', '[!a-z]', '[^a-z]', '\x' escapes and '**'
// as a whole segment (zero or more segments). Other adjacent stars are
// refused so no pattern has two readings.
pub fn compile(pattern string, opts MatchOptions) !Pattern {
	fail_if(pattern.len > max_pattern_bytes, 'globmatch: pattern too long')!
	rs := decode_text(pattern) or { return error('globmatch: invalid pattern text') }
	mut toks := []Token{}
	mut seg := 0
	mut owed := false
	mut i := 0
	for i < rs.len {
		c := rs[i]
		if c == `/` {
			owed = owed || seg > 0
			seg = 0
			i++
			continue
		}
		if seg == 0 && owed {
			toks << Token{ kind: .sep }
			owed = false
		}
		stars := c == `*` && i + 1 < rs.len && rs[i + 1] == `*`
		if stars && seg == 0 && (i + 2 == rs.len || rs[i + 2] == `/`) {
			toks << Token{ kind: .globstar }
			i += 2
		} else if c == `*` {
			fail_if(stars, 'globmatch: misplaced star run')!
			toks << Token{ kind: .star }
			i++
		} else if c == `?` {
			toks << Token{ kind: .set, neg: true }
			i++
		} else if c == `[` {
			t, after := parse_class(rs, i)!
			toks << t
			i = after
		} else {
			cp, after := read_char(rs, i)!
			toks << Token{ kind: .set, ranges: [cp, cp] }
			i = after
		}
		seg++
	}
	fail_if(toks.len == 0, 'globmatch: empty pattern')!
	return Pattern{ initialized: true, raw: pattern, case_sensitive: opts.case_sensitive, tokens: toks }
}

// source returns the pattern text, or '' for an uninitialized value.
pub fn (p &Pattern) source() string {
	return p.raw
}

fn split_path(path string) ![][]rune {
	fail_if(path.len > max_path_bytes, 'globmatch: path too long')!
	rs := decode_text(path) or { return error(err_path_text) }
	mut segs := [][]rune{}
	mut cur := []rune{}
	for k in 0 .. rs.len + 1 {
		r := if k < rs.len { rs[k] } else { `/` }
		fail_if(r == `\\`, err_path_text)!
		if r != `/` {
			cur << r
		} else if cur.len > 0 {
			segs << cur
			cur = []rune{}
		}
	}
	fail_if(segs.len == 0, 'globmatch: empty path')!
	return segs
}

fn seg_match(toks []Token, rs []rune, fold bool) bool {
	mut row := []bool{len: rs.len + 1}
	mut nxt := []bool{len: rs.len + 1}
	row[0] = true
	for t in toks {
		star := t.kind == .star
		nxt[0] = star && row[0]
		for j in 0 .. rs.len {
			nxt[j + 1] = (star && (row[j + 1] || nxt[j])) || (!star && row[j] && t.accepts(rs[j], fold))
		}
		unsafe {
			row, nxt = nxt, row
		}
	}
	return row[rs.len]
}

// match_segs is a forward DP: a '**' segment matches nothing or swallows one
// more path segment, so no choice is ever revisited.
fn (p &Pattern) match_segs(q [][]rune) bool {
	n := q.len
	mut row := []bool{len: n + 1}
	mut nxt := []bool{len: n + 1}
	row[0] = true
	mut lo := 0
	for k in 0 .. p.tokens.len + 1 {
		if k < p.tokens.len && p.tokens[k].kind != .sep {
			continue
		}
		s := p.tokens[lo..k]
		lo = k + 1
		deep := s[0].kind == .globstar
		nxt[0] = deep && row[0]
		for b in 1 .. n + 1 {
			nxt[b] = (deep && (row[b] || nxt[b - 1])) || (!deep && row[b - 1] && seg_match(s, q[b - 1], !p.case_sensitive))
		}
		unsafe {
			row, nxt = nxt, row
		}
	}
	return row[n]
}

// matches reports whether the whole path matches.
pub fn (p &Pattern) matches(path string) !bool {
	fail_if(!p.initialized, 'globmatch: uninitialized pattern')!
	return p.match_segs(split_path(path)!)
}

// new_rule_set returns an empty set holding at most opts.max_rules rules.
pub fn new_rule_set(opts RuleOptions) !RuleSet {
	fail_if(opts.max_rules < 1 || opts.max_rules > max_rules_limit, 'globmatch: invalid max_rules')!
	return RuleSet{ initialized: true, max_rules: opts.max_rules, case_sensitive: opts.case_sensitive }
}

// add_rule appends a rule; nothing changes when any check fails.
pub fn (mut r RuleSet) add_rule(rule Rule) ! {
	fail_if(!r.initialized, err_uninit_rules)!
	fail_if(rule.kind != .exclude && rule.kind != .include, 'globmatch: invalid rule kind')!
	fail_if(r.rules.len >= r.max_rules, 'globmatch: rule limit reached')!
	p := compile(rule.pattern, MatchOptions{ case_sensitive: r.case_sensitive })!
	mut next := r.rules.clone()
	next << CompiledRule{ pattern: p, kind: rule.kind }
	r.rules = next
}

// clear drops all rules; capacity and case mode stay as configured.
pub fn (mut r RuleSet) clear() ! {
	fail_if(!r.initialized, err_uninit_rules)!
	r.rules = []CompiledRule{}
}

// len is 0 for an uninitialized value.
pub fn (r &RuleSet) len() int {
	return r.rules.len
}

// evaluate lets the last matching rule decide.
pub fn (r &RuleSet) evaluate(path string) !Decision {
	fail_if(!r.initialized, err_uninit_rules)!
	segs := split_path(path)!
	for i := r.rules.len - 1; i >= 0; i-- {
		if r.rules[i].pattern.match_segs(segs) {
			return Decision{ matched: true, excluded: r.rules[i].kind == .exclude, rule_index: i }
		}
	}
	return Decision{ rule_index: -1 }
}

// filter_paths keeps paths whose last matching rule is not an exclude (no
// match keeps the path). One invalid path rejects the whole call.
pub fn (r &RuleSet) filter_paths(paths []string) ![]string {
	fail_if(!r.initialized, err_uninit_rules)!
	mut out := []string{}
	for p in paths {
		if !r.evaluate(p)!.excluded {
			out << p
		}
	}
	return out
}
