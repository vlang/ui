module wordwrap

import x.json2

// The enum casts use these 32-bit extremes, which a C enum holds on every build.
// Int fields use min_int and max_int, which are 64-bit where int is 64-bit.
const int_min = -2147483647 - 1
const int_max = 2147483647
const base = Options{
	max_width:      10
	first_indent:   2
	hang_indent:    3
	max_lines:      5
	ellipsis_width: 2
}

// toks builds tokens from words: n4 normal, s1 space, g1 no_break, b hard_break.
fn toks(spec string) []Token {
	mut out := []Token{}
	for word in spec.fields() {
		width := word[1..].int()
		out << match word[0] {
			`n` { Token{ width: width, kind: .normal } }
			`s` { Token{ width: width, kind: .space } }
			`g` { Token{ width: width, kind: .no_break } }
			else { Token{ kind: .hard_break } }
		}
	}
	return out
}

fn bad_mode(n int) Mode {
	return unsafe { Mode(n) }
}

fn bad_kind(n int) BreakKind {
	return unsafe { BreakKind(n) }
}

fn make(o Options) Wrapper {
	return new(o) or { panic('setup failed') }
}

fn opts_err(o Options) string {
	new(o) or { return err.msg() }
	return 'accepted'
}

fn wrap_err(w Wrapper, tokens []Token) string {
	w.wrap(tokens) or { return err.msg() }
	return 'accepted'
}

fn locate_err(w Wrapper, l Layout, tokens []Token, index int) string {
	w.locate(l, tokens, index) or { return err.msg() }
	return 'accepted'
}

fn options_err(w Wrapper) string {
	w.options() or { return err.msg() }
	return 'accepted'
}

fn width_of(w Wrapper) int {
	return w.options() or { panic('not ready') }.max_width
}

fn mode_of(w Wrapper) Mode {
	return w.options() or { panic('not ready') }.mode
}

fn width_err(mut w Wrapper, width int) string {
	w.set_width(width) or { return err.msg() }
	return 'accepted'
}

fn mode_err(mut w Wrapper, mode Mode) string {
	w.set_mode(mode) or { return err.msg() }
	return 'accepted'
}

fn tok_err(token Token) string {
	return wrap_err(make(base), [token])
}

// show renders lines as start-end:width@indent, with * for a truncated line.
fn show(l Layout) string {
	mut parts := []string{}
	for line in l.lines {
		parts << '${line.start_token}-${line.end_token}:${line.width}@${line.indent}' +
			if line.truncated { '*' } else { '' }
	}
	return parts.join(' ')
}

fn run(o Options, spec string) string {
	l := make(o).wrap(toks(spec)) or { return err.msg() }
	return show(l)
}

fn test_constants_are_exact() {
	assert max_tokens_limit == 4096
	assert max_width_limit == 1000000
	assert max_lines_limit == 4096
	assert max_total_width_limit == 2000000000
}

fn test_zero_value_fails_closed() {
	mut w := Wrapper{}
	assert !w.is_initialized()
	msg := 'wordwrap: wrapper is not initialized'
	assert options_err(w) == msg
	assert wrap_err(w, []Token{}) == msg
	assert locate_err(w, Layout{}, []Token{}, 0) == msg
	// Bind setter results first: a -prod build drops an assert that wraps a mut call.
	mut res := width_err(mut w, 10)
	assert res == msg
	res = mode_err(mut w, .balanced)
	assert res == msg
	assert !w.is_initialized()
	assert w.opts == Options{}
}

fn test_forged_json_fails_closed() {
	forged := [
		'{"initialized":true}',
		'{}',
		'{"opts":{"max_width":10},"initialized":true}',
		'{"max_width":10,"initialized":true}',
		'{"initialized":true,"opts":{"max_width":80,"mode":1,"max_lines":3}}',
		'{"initialized":1}',
		'{"initialized":"yes"}',
		'{"unknown":[1,2]}',
	]
	mut decoded := 0
	for text in forged {
		w := json2.decode[Wrapper](text) or { continue }
		decoded++
		assert !w.is_initialized()
		assert wrap_err(w, toks('n1')) == 'wordwrap: wrapper is not initialized'
		assert w.opts == Options{}
	}
	// How many of these a decoder accepts is its own business; at least one must reach the checks.
	assert decoded > 0
}

fn test_forged_json_array_is_rejected_or_zero() {
	w := json2.decode[Wrapper]('[1,2]') or { Wrapper{} }
	assert !w.is_initialized()
}

fn test_options_accept_inclusive_bounds() {
	assert opts_err(Options{ max_width: 1, ellipsis_width: 1 }) == 'accepted'
	assert opts_err(Options{
		max_width:      max_width_limit
		first_indent:   max_width_limit - 1
		hang_indent:    max_width_limit - 1
		ellipsis_width: 1
		max_lines:      max_lines_limit
	}) == 'accepted'
	assert opts_err(Options{ max_width: 10, first_indent: 9, ellipsis_width: 10 }) == 'accepted'
	assert opts_err(Options{ max_width: 10, mode: .balanced, max_lines: 0 }) == 'accepted'
	assert opts_err(base) == 'accepted'
}

fn test_options_reject_mode() {
	msg := 'wordwrap: mode is invalid'
	assert opts_err(Options{ ...base, mode: bad_mode(-1) }) == msg
	assert opts_err(Options{ ...base, mode: bad_mode(2) }) == msg
	assert opts_err(Options{ ...base, mode: bad_mode(int_max) }) == msg
	assert opts_err(Options{ ...base, mode: bad_mode(int_min) }) == msg
}

fn test_options_reject_max_width() {
	msg := 'wordwrap: max_width is out of range'
	assert opts_err(Options{ ...base, max_width: max_width_limit + 1 }) == msg
	assert opts_err(Options{ ...base, max_width: max_int }) == msg
	assert opts_err(Options{ ...base, max_width: 0, first_indent: 0, hang_indent: 0, ellipsis_width: 0 }) == msg
	assert opts_err(Options{ ...base, max_width: -1 }) == msg
	assert opts_err(Options{ ...base, max_width: min_int }) == msg
}

fn test_options_reject_first_indent() {
	msg := 'wordwrap: first_indent is out of range'
	assert opts_err(Options{ ...base, first_indent: -1 }) == msg
	assert opts_err(Options{ ...base, first_indent: 10 }) == msg
	assert opts_err(Options{ ...base, first_indent: max_int }) == msg
	assert opts_err(Options{ ...base, first_indent: min_int }) == msg
}

fn test_options_reject_hang_indent() {
	msg := 'wordwrap: hang_indent is out of range'
	assert opts_err(Options{ ...base, hang_indent: -1 }) == msg
	assert opts_err(Options{ ...base, hang_indent: 10, ellipsis_width: 0 }) == msg
	assert opts_err(Options{ ...base, hang_indent: max_int }) == msg
	assert opts_err(Options{ ...base, hang_indent: min_int }) == msg
}

fn test_options_reject_max_lines() {
	msg := 'wordwrap: max_lines is out of range'
	assert opts_err(Options{ ...base, max_lines: -1 }) == msg
	assert opts_err(Options{ ...base, max_lines: max_lines_limit + 1 }) == msg
	assert opts_err(Options{ ...base, max_lines: max_int }) == msg
	assert opts_err(Options{ ...base, max_lines: min_int }) == msg
}

fn test_options_reject_ellipsis_width() {
	msg := 'wordwrap: ellipsis_width is out of range'
	assert opts_err(Options{ ...base, ellipsis_width: -1 }) == msg
	assert opts_err(Options{ ...base, ellipsis_width: 8 }) == msg
	assert opts_err(Options{ ...base, ellipsis_width: max_int }) == msg
	assert opts_err(Options{ ...base, ellipsis_width: min_int }) == msg
	// The limit uses hang_indent, not first_indent: 7 is the largest value here.
	assert opts_err(Options{ ...base, first_indent: 9, ellipsis_width: 7 }) == 'accepted'
}

fn test_setters_are_atomic_and_isolated() {
	mut w := make(Options{ max_width: 10, hang_indent: 5 })
	// Bind setter results first: a -prod build drops an assert that wraps a mut call.
	mut res := width_err(mut w, 5)
	assert res == 'wordwrap: hang_indent is out of range'
	res = width_err(mut w, max_width_limit + 1)
	assert res == 'wordwrap: max_width is out of range'
	assert width_of(w) == 10
	mut f := make(Options{ max_width: 10, first_indent: 5 })
	res = width_err(mut f, 5)
	assert res == 'wordwrap: first_indent is out of range'
	mut e := make(Options{ max_width: 10, hang_indent: 3, ellipsis_width: 2 })
	res = width_err(mut e, 4)
	assert res == 'wordwrap: ellipsis_width is out of range'
	assert width_of(e) == 10
	res = mode_err(mut e, bad_mode(-1))
	assert res == 'wordwrap: mode is invalid'
	assert mode_of(e) == .greedy
	res = width_err(mut e, 5)
	assert res == 'accepted'
	res = mode_err(mut e, .balanced)
	assert res == 'accepted'
	got := e.options()!
	assert got.max_width == 5
	assert got.mode == .balanced
	assert got.hang_indent == 3
}

fn test_token_validation_each_rule_alone() {
	assert tok_err(Token{ width: -1, kind: .space }) == 'wordwrap: token width is out of range'
	assert tok_err(Token{ width: max_width_limit + 1, kind: .space }) == 'wordwrap: token width is out of range'
	assert tok_err(Token{ width: max_int, kind: .no_break }) == 'wordwrap: token width is out of range'
	assert tok_err(Token{ width: min_int, kind: .normal }) == 'wordwrap: token width is out of range'
	assert tok_err(Token{ width: 1, kind: .hard_break }) == 'wordwrap: hard_break width must be 0'
	assert tok_err(Token{ width: 0, kind: .normal }) == 'wordwrap: normal token width must be at least 1'
	assert tok_err(Token{ width: 1, kind: bad_kind(-1) }) == 'wordwrap: token kind is invalid'
	assert tok_err(Token{ width: 1, kind: bad_kind(4) }) == 'wordwrap: token kind is invalid'
	assert tok_err(Token{ width: 1, kind: bad_kind(int_min) }) == 'wordwrap: token kind is invalid'
	assert tok_err(Token{ width: 0, kind: .space }) == 'accepted'
	assert tok_err(Token{ width: max_width_limit, kind: .no_break }) == 'accepted'
	assert tok_err(Token{ width: 0, kind: .hard_break }) == 'accepted'
}

fn test_token_count_and_total_width_limits() {
	w := make(base)
	assert wrap_err(w, []Token{len: max_tokens_limit, init: Token{ width: 1 }}) == 'accepted'
	over := []Token{len: max_tokens_limit + 1, init: Token{ width: 1 }}
	assert wrap_err(w, over) == 'wordwrap: too many tokens'
	full := []Token{len: 2000, init: Token{ width: max_width_limit }}
	assert wrap_err(w, full) == 'accepted'
	more := []Token{len: 2001, init: Token{ width: max_width_limit }}
	assert wrap_err(w, more) == 'wordwrap: total token width is too large'
}

fn test_max_total_width_does_not_overflow() {
	o := Options{
		max_width:      max_width_limit
		first_indent:   max_width_limit - 1
		ellipsis_width: 1
		max_lines:      1
	}
	w := make(o)
	full := []Token{len: 2000, init: Token{ width: max_width_limit }}
	l := w.wrap(full)!
	assert l.lines.len == 1
	assert l.lines[0].width == 2000000000
	assert l.max_line_width == 2000999999
	one := w.wrap(toks('n1 s1 n1'))!
	assert one.lines.len == 1
	pos := w.locate(l, full, 1999)!
	assert pos.x == 1999 * max_width_limit + max_width_limit - 1
	end := w.locate(l, full, 2000)!
	assert end.x == 2000999999
}

fn test_greedy_basic_and_spaces() {
	o := Options{ max_width: 10 }
	assert run(o, 'n4 s1 n4 s1 n4') == '0-3:9@0 4-5:4@0'
	assert run(o, 'n4 s1 n4 s1 n1') == '0-3:9@0 4-5:1@0'
	assert run(o, 's2 n3') == '1-2:3@0'
	assert run(o, 'n3 s2') == '0-1:3@0'
	assert run(o, 'n3 s0 n3') == '0-3:6@0'
	assert run(o, 'n5 s1 s1 n5') == '0-1:5@0 3-4:5@0'
	assert run(o, 'n4 s1 s1 n4') == '0-4:10@0'
	assert run(o, '') == '0-0:0@0'
	assert run(o, 's3') == '1-1:0@0'
}

fn test_exact_fit_is_inclusive() {
	o := Options{ max_width: 10 }
	assert run(o, 'n4 s1 n5') == '0-3:10@0'
	assert run(o, 'n4 s1 n6') == '0-1:4@0 2-3:6@0'
	assert run(Options{ max_width: 10, first_indent: 4 }, 'n6') == '0-1:6@4'
	assert run(Options{ max_width: 10, first_indent: 4 }, 'n7') == '0-1:7@4'
}

fn test_hanging_indents() {
	o := Options{ max_width: 10, first_indent: 2, hang_indent: 4 }
	assert run(o, 'n4 s1 n4 s1 n4 s1 n4') == '0-1:4@2 2-3:4@4 4-5:4@4 6-7:4@4'
	assert run(Options{ max_width: 10, first_indent: 4 }, 'n3 s1 n3 s1 n3') == '0-1:3@4 2-5:7@0'
	assert run(o, 'n1 s1 n1 b n1 s1 n1') == '0-3:3@2 4-7:3@2'
}

fn test_no_break_glue_is_indivisible() {
	o := Options{ max_width: 8 }
	assert run(o, 'n3 g1 n3 s1 n3') == '0-3:7@0 4-5:3@0'
	assert run(o, 'n3 s1 n3 g1 n3') == '0-1:3@0 2-5:7@0'
	assert run(o, 'g1 n3') == '0-2:4@0'
	assert run(o, 'n3 g0 s1 g2') == '0-4:6@0'
	assert run(o, 'g0') == '0-1:0@0'
}

fn test_oversized_run_takes_its_own_line() {
	o := Options{ max_width: 5 }
	assert run(o, 'n9 s1 n2') == '0-1:9@0 2-3:2@0'
	assert run(o, 'n2 s1 n9 s1 n2') == '0-1:2@0 2-3:9@0 4-5:2@0'
	l := make(o).wrap(toks('n9 s1 n2'))!
	assert l.max_line_width == 9
	assert run(Options{ ...o, mode: .balanced }, 'n2 s1 n9 s1 n2') == '0-1:2@0 2-3:9@0 4-5:2@0'
}

fn test_hard_breaks_and_empty_paragraphs() {
	o := Options{ max_width: 10, first_indent: 1 }
	assert run(o, 'n2 b n3') == '0-1:2@1 2-3:3@1'
	assert run(o, 'n2 b b n3') == '0-1:2@1 2-2:0@1 3-4:3@1'
	assert run(o, 'n2 b') == '0-1:2@1 2-2:0@1'
	assert run(o, 'b') == '0-0:0@1 1-1:0@1'
	assert run(o, 's1 s1 b s1 n1') == '2-2:0@1 4-5:1@1'
}

fn test_balanced_beats_greedy_on_raggedness() {
	g := Options{ max_width: 8 }
	b := Options{ max_width: 8, mode: .balanced }
	text := 'n1 s1 n2 s1 n2 s1 n2 s1 n6'
	assert run(g, text) == '0-5:7@0 6-7:2@0 8-9:6@0'
	assert run(b, text) == '0-3:4@0 4-7:5@0 8-9:6@0'
	o := Options{ max_width: 8, first_indent: 4, mode: .balanced }
	assert run(o, 'n2 s1 n2 s1 n2 s1 n2') == '0-1:2@4 2-7:8@0'
	// Balanced breaks the whole paragraph before max_lines cuts it, so the kept line can hold
	// fewer tokens than the greedy one.
	cut := Options{ max_width: 8, max_lines: 1, ellipsis_width: 1 }
	assert run(cut, text) == '0-5:7@0*'
	assert run(Options{ ...cut, mode: .balanced }, text) == '0-3:4@0*'
}

fn test_balanced_last_line_is_free() {
	// At width 10 "5 4 | 4" fills its first line and costs 0, while "5 | 4 4" costs 5 * 5.
	// If the last line paid for its slack, the costs would be 36 and 26 and the break would move.
	o := Options{ max_width: 10, mode: .balanced }
	assert run(o, 'n5 s1 n4 s1 n4') == '0-3:10@0 4-5:4@0'
	// At width 5 "1 1 1 | 1" costs 0; with the last line charged, "1 1 | 1 1" would win, 8 to 16.
	assert run(Options{ ...o, max_width: 5 }, 'n1 s1 n1 s1 n1 s1 n1') == '0-5:5@0 6-7:1@0'
}

fn test_balanced_tie_prefers_longer_first_line() {
	// At width 7 "3 | 1 3 | 7" and "3 1 | 3 | 7" both cost 4 * 4 + 2 * 2 = 20; the last
	// line is free, so the longer first line must win the tie.
	o := Options{ max_width: 7, mode: .balanced }
	assert run(o, 'n3 s1 n1 s1 n3 s1 n7') == '0-3:5@0 4-5:3@0 6-7:7@0'
	assert run(o, 'n3 s1 n1 s1 n3') == '0-3:5@0 4-5:3@0'
	assert run(Options{ ...o, mode: .greedy }, 'n3 s1 n1 s1 n3') == '0-3:5@0 4-5:3@0'
}

fn test_truncation_with_ellipsis() {
	o := Options{ max_width: 10, max_lines: 2, ellipsis_width: 3 }
	l := make(o).wrap(toks('n4 s1 n4 s1 n4 s1 n4 s1 n4'))!
	assert l.truncated
	assert show(l) == '0-3:9@0 4-5:4@0*'
	assert l.max_line_width == 9
	// A line that fits with its ellipsis keeps all its tokens.
	assert run(Options{ max_width: 10, max_lines: 1, ellipsis_width: 1 }, 'n4 s1 n4 s1 n4') == '0-3:9@0*'
	assert run(Options{ max_width: 10, max_lines: 1, ellipsis_width: 2 }, 'n4 s1 n4 s1 n4') == '0-1:4@0*'
	// A line count equal to max_lines is not truncation.
	l2 := make(Options{ max_width: 10, max_lines: 2 }).wrap(toks('n9 b n9'))!
	assert !l2.truncated
	assert show(l2) == '0-1:9@0 2-3:9@0'
}

fn test_truncation_may_keep_no_tokens() {
	o := Options{ max_width: 10, max_lines: 1, ellipsis_width: 8, first_indent: 3 }
	assert run(o, 'n1 s1 n1 b n1') == '0-0:0@3*'
	assert run(Options{ ...o, ellipsis_width: 6 }, 'n1 s1 n1 b n1') == '0-1:1@3*'
	// Budget 2 fits n1 s1 only by keeping the space, so the space goes too.
	assert run(Options{ ...o, ellipsis_width: 5 }, 'n1 s1 n1 b n1') == '0-1:1@3*'
	assert run(Options{ ...o, ellipsis_width: 4 }, 'n1 s1 n1 b n1') == '0-3:3@3*'
	l := make(o).wrap(toks('n1 b n1'))!
	assert l.max_line_width == 11
}

fn test_unlimited_lines_cap_at_the_limit() {
	w := make(Options{ max_width: 5 })
	l := w.wrap([]Token{len: max_tokens_limit, init: Token{ kind: .hard_break }})!
	assert l.lines.len == max_lines_limit
	assert l.truncated
	assert l.lines[max_lines_limit - 1].truncated
	l2 := w.wrap([]Token{len: max_lines_limit - 1, init: Token{ kind: .hard_break }})!
	assert l2.lines.len == max_lines_limit
	assert !l2.truncated
}

fn test_locate_positions() {
	w := make(Options{ max_width: 5, first_indent: 1, hang_indent: 2 })
	tokens := toks('s1 n2 s1 n2 s1 n2 b n1')
	l := w.wrap(tokens)!
	assert show(l) == '1-2:2@1 3-4:2@2 5-6:2@2 7-8:1@1'
	want := [[0, 1], [0, 1], [0, 3], [1, 2], [1, 4], [2, 2], [2, 4], [3, 1], [3, 2]]
	for i in 0 .. want.len {
		pos := w.locate(l, tokens, i)!
		assert pos.line == want[i][0]
		assert pos.x == want[i][1]
	}
}

fn test_locate_leading_space_after_hard_break() {
	w := make(Options{ max_width: 10, first_indent: 1 })
	tokens := toks('n1 b s1 n1')
	l := w.wrap(tokens)!
	assert show(l) == '0-1:1@1 3-4:1@1'
	pos := w.locate(l, tokens, 2)!
	assert pos.line == 1
	assert pos.x == 1
	end := w.locate(l, tokens, 4)!
	assert end.line == 1
	assert end.x == 2
}

fn test_locate_after_truncation() {
	w := make(Options{ max_width: 10, max_lines: 1, ellipsis_width: 2 })
	tokens := toks('n4 s1 n4 s1 n4')
	l := w.wrap(tokens)!
	assert show(l) == '0-1:4@0*'
	for i in [1, 2, 4, 5] {
		pos := w.locate(l, tokens, i)!
		assert pos.line == 0
		assert pos.x == 4
	}
}

fn test_locate_rejects_each_bad_input_alone() {
	w := make(base)
	tokens := toks('n1 n1 n1')
	good := Layout{
		lines: [Line{ start_token: 0, end_token: 3, width: 3 }]
	}
	assert locate_err(w, good, tokens, 3) == 'accepted'
	assert locate_err(w, good, tokens, -1) == 'wordwrap: token index is out of range'
	assert locate_err(w, good, tokens, 4) == 'wordwrap: token index is out of range'
	assert locate_err(w, good, tokens, max_int) == 'wordwrap: token index is out of range'
	assert locate_err(w, good, tokens, min_int) == 'wordwrap: token index is out of range'
	assert locate_err(w, good, [Token{ width: -1, kind: .space }], 0) == 'wordwrap: token width is out of range'
	msg := 'wordwrap: layout does not match the tokens'
	assert locate_err(w, Layout{}, tokens, 0) == msg
	assert locate_err(w, Layout{ lines: []Line{len: max_lines_limit + 1} }, []Token{}, 0) == msg
	assert locate_err(w, Layout{ lines: []Line{len: max_lines_limit} }, []Token{}, 0) == 'accepted'
	two := [Line{ start_token: 0, end_token: 2, width: 2 },
		Line{ start_token: 1, end_token: 3, width: 2 }]
	assert locate_err(w, Layout{ lines: two }, tokens, 0) == msg
	backwards := [Line{ start_token: 2, end_token: 1 }]
	assert locate_err(w, Layout{ lines: backwards }, tokens, 0) == msg
	past := [Line{ start_token: 0, end_token: 4, width: 3 }]
	assert locate_err(w, Layout{ lines: past }, tokens, 0) == msg
	neg := [Line{ start_token: 0, end_token: 3, width: 3, indent: -1 }]
	assert locate_err(w, Layout{ lines: neg }, tokens, 0) == msg
	// wrap never produces an indent above max_width - 1, so 999999 is the last one accepted.
	wide := [Line{ start_token: 0, end_token: 3, width: 3, indent: 1_000_000 }]
	assert locate_err(w, Layout{ lines: wide }, tokens, 0) == msg
	edge := [Line{ start_token: 0, end_token: 3, width: 3, indent: 999_999 }]
	assert locate_err(w, Layout{ lines: edge }, tokens, 0) == 'accepted'
	skew := [Line{ start_token: 0, end_token: 3, width: 4 }]
	assert locate_err(w, Layout{ lines: skew }, tokens, 0) == msg
}

fn test_locate_offset_ceiling_on_a_caller_built_layout() {
	// The layout comes from the caller, so its indent is not tied to this wrapper's width of 1.
	// The largest indent beside the largest total gives the largest offset locate may return.
	w := make(Options{ max_width: 1 })
	full := []Token{len: 2000, init: Token{ width: 1_000_000 }}
	top := [Line{ start_token: 0, end_token: 2000, width: 2_000_000_000, indent: 999_999 }]
	end := w.locate(Layout{ lines: top }, full, 2000)!
	assert end.line == 0
	assert end.x == 2_000_999_999
	last := w.locate(Layout{ lines: top }, full, 1999)!
	assert last.x == 1_999_999_999
	over := [Line{ start_token: 0, end_token: 2000, width: 2_000_000_000, indent: 1_000_000 }]
	assert locate_err(w, Layout{ lines: over }, full, 2000) == 'wordwrap: layout does not match the tokens'
}

fn test_copies_of_wrapper_are_independent_from_both_sides() {
	mut a := make(base)
	mut b := a
	a.set_width(20)!
	assert width_of(b) == 10
	assert width_of(a) == 20
	b.set_mode(.balanced)!
	assert mode_of(a) == .greedy
	assert mode_of(b) == .balanced
	b.set_width(30)!
	assert width_of(a) == 20
	a.set_mode(.balanced)!
	assert width_of(b) == 30
	mut c := b
	c.set_width(40)!
	assert width_of(b) == 30
}

fn test_each_wrap_returns_new_storage() {
	w := make(Options{ max_width: 4 })
	tokens := toks('n3 s1 n3 s1 n3 s1 n3 s1 n3')
	first := w.wrap(tokens)!
	second := w.wrap(tokens)!
	assert first.lines.len == 5
	assert first.lines.data != second.lines.data
	assert show(first) == show(second)
	// A failed wrap must not disturb the wrapper or a layout already returned.
	bad := wrap_err(w, [Token{ width: -1 }])
	assert bad == 'wordwrap: token width is out of range'
	again := w.wrap(tokens)!
	assert show(first) == show(again)
}

fn test_wrap_returns_exact_length_storage() {
	// Appending grows a slice in steps, so wrap must copy its lines to their exact length.
	tokens := toks('n3 s1 n3 s1 n3 s1 n3 s1 n3')
	all := make(Options{ max_width: 4 }).wrap(tokens)!
	assert all.lines.len == 5
	assert all.lines.cap == 5
	cut := make(Options{ max_width: 4, max_lines: 3 }).wrap(tokens)!
	assert cut.lines.len == 3
	assert cut.lines.cap == 3
	one := make(base).wrap([]Token{})!
	assert one.lines.len == 1
	assert one.lines.cap == 1
	w := make(Options{ max_width: 5 })
	full := w.wrap([]Token{len: max_tokens_limit, init: Token{ kind: .hard_break }})!
	assert full.lines.len == max_lines_limit
	assert full.lines.cap == max_lines_limit
}

// ---- seeded oracle against independent naive models ----

struct Rng {
mut:
	state u64
}

fn (mut r Rng) below(n int) int {
	r.state = (r.state * u64(1103515245) + u64(12345)) % u64(2147483648)
	return int((r.state >> 8) % u64(n))
}

struct RefLine {
	start  int
	end    int
	width  int
	indent int
}

fn span(tokens []Token, a int, b int) int {
	mut sum := 0
	for i in a .. b {
		sum += tokens[i].width
	}
	return sum
}

// ref_words lists the [first, last) stretches between spaces in [from, to).
fn ref_words(tokens []Token, from int, to int) [][]int {
	mut words := [][]int{}
	mut i := from
	for i < to {
		if tokens[i].kind == .space {
			i++
			continue
		}
		mut j := i
		for j < to && tokens[j].kind != .space {
			j++
		}
		words << [i, j]
		i = j
	}
	return words
}

fn ref_indent(o Options, k int) int {
	return if k == 0 { o.first_indent } else { o.hang_indent }
}

fn ref_line_cost(tokens []Token, words [][]int, a int, b int, k int, last bool, o Options) int {
	if last {
		return 0
	}
	slack := o.max_width - ref_indent(o, k) - span(tokens, words[a][0], words[b - 1][1])
	return if slack > 0 { slack * slack } else { 0 }
}

// ref_better says whether ends x beats ends y: lower cost, then longer lines first.
fn ref_better(cost_x int, x []int, cost_y int, y []int) bool {
	if cost_x != cost_y {
		return cost_x < cost_y
	}
	for i in 0 .. x.len {
		if x[i] != y[i] {
			return x[i] > y[i]
		}
	}
	return false
}

fn ref_paragraph(tokens []Token, from int, to int, o Options) []RefLine {
	words := ref_words(tokens, from, to)
	m := words.len
	if m == 0 {
		return [RefLine{ start: to, end: to, indent: o.first_indent }]
	}
	mut best := []int{}
	mut best_cost := -1
	if o.mode == .greedy {
		mut a := 0
		for a < m {
			mut b := a + 1
			indent := ref_indent(o, best.len)
			for b < m && indent + span(tokens, words[a][0], words[b][1]) <= o.max_width {
				b++
			}
			best << b
			a = b
		}
	} else {
		bits := m - 1
		combos := 1 << bits
		for mask in 0 .. combos {
			mut ends := []int{}
			for i in 0 .. bits {
				if (mask >> i) & 1 == 1 {
					ends << i + 1
				}
			}
			ends << m
			mut a := 0
			mut cost := 0
			mut ok := true
			for k in 0 .. ends.len {
				b := ends[k]
				if b - a > 1
					&& ref_indent(o, k) + span(tokens, words[a][0], words[b - 1][1]) > o.max_width {
					ok = false
				}
				cost += ref_line_cost(tokens, words, a, b, k, b == m, o)
				a = b
			}
			if ok && (best_cost < 0 || ref_better(cost, ends, best_cost, best)) {
				best = ends.clone()
				best_cost = cost
			}
		}
	}
	mut lines := []RefLine{}
	mut a := 0
	for k in 0 .. best.len {
		b := best[k]
		lines << RefLine{
			start:  words[a][0]
			end:    words[b - 1][1]
			width:  span(tokens, words[a][0], words[b - 1][1])
			indent: ref_indent(o, k)
		}
		a = b
	}
	return lines
}

// ref_wrap returns the shown layout, the truncated flag and max_line_width.
fn ref_wrap(tokens []Token, o Options) (string, bool, int) {
	mut lines := []RefLine{}
	mut from := 0
	for {
		mut to := from
		for to < tokens.len && tokens[to].kind != .hard_break {
			to++
		}
		lines << ref_paragraph(tokens, from, to, o)
		if to >= tokens.len {
			break
		}
		from = to + 1
	}
	limit := if o.max_lines == 0 { max_lines_limit } else { o.max_lines }
	truncated := lines.len > limit
	mut parts := []string{}
	mut widest := 0
	for k in 0 .. lines.len {
		mut line := lines[k]
		if k >= limit {
			break
		}
		mut mark := ''
		mut extra := 0
		if truncated && k == limit - 1 {
			mut keep := line.end
			for keep > line.start {
				fits := line.indent + span(tokens, line.start, keep) + o.ellipsis_width <= o.max_width
				if tokens[keep - 1].kind != .space && fits {
					break
				}
				keep--
			}
			line = RefLine{ ...line, end: keep, width: span(tokens, line.start, keep) }
			mark = '*'
			extra = o.ellipsis_width
		}
		parts << '${line.start}-${line.end}:${line.width}@${line.indent}${mark}'
		if line.indent + line.width + extra > widest {
			widest = line.indent + line.width + extra
		}
	}
	return parts.join(' '), truncated, widest
}

fn random_tokens(mut rng Rng) []Token {
	count := rng.below(25)
	mut out := []Token{}
	for _ in 0 .. count {
		pick := rng.below(100)
		if pick < 40 {
			big := rng.below(10) == 0
			out << Token{ width: 1 + rng.below(if big { 45 } else { 9 }), kind: .normal }
		} else if pick < 70 {
			out << Token{ width: rng.below(4), kind: .space }
		} else if pick < 82 {
			out << Token{ width: rng.below(4), kind: .no_break }
		} else if pick < 90 {
			out << Token{ kind: .hard_break }
		} else {
			out << Token{ width: 1 + rng.below(5), kind: .normal }
		}
	}
	return out
}

fn random_options(mut rng Rng, mode Mode) Options {
	width := 1 + rng.below(40)
	hang := rng.below(width)
	// One draw per statement: C leaves the order of initializer expressions unspecified.
	first := rng.below(width)
	lines := rng.below(5)
	ellipsis := rng.below(width - hang + 1)
	return Options{
		max_width:      width
		first_indent:   first
		hang_indent:    hang
		mode:           mode
		max_lines:      lines
		ellipsis_width: ellipsis
	}
}

// paragraph_costs sums squared slack per paragraph from a finished layout.
fn paragraph_costs(tokens []Token, l Layout, o Options) []int {
	mut breaks := 0
	for t in tokens {
		if t.kind == .hard_break {
			breaks++
		}
	}
	mut costs := []int{len: breaks + 1}
	for line in l.lines {
		mut para := 0
		for i in 0 .. line.start_token {
			if tokens[i].kind == .hard_break {
				para++
			}
		}
		mut j := line.end_token
		for j < tokens.len && tokens[j].kind == .space {
			j++
		}
		last := j >= tokens.len || tokens[j].kind == .hard_break
		slack := o.max_width - line.indent - line.width
		if !last && slack > 0 {
			costs[para] += slack * slack
		}
	}
	return costs
}

fn check_locate(w Wrapper, l Layout, tokens []Token) {
	count := tokens.len
	mut prev := CursorPos{}
	for i in 0 .. count + 1 {
		pos := w.locate(l, tokens, i) or { panic('locate failed') }
		assert pos.line > prev.line || (pos.line == prev.line && pos.x >= prev.x)
		line := l.lines[pos.line]
		assert pos.x >= line.indent
		assert pos.x <= line.indent + line.width
		if i >= line.start_token && i < line.end_token {
			assert pos.x == line.indent + span(tokens, line.start_token, i)
		}
		prev = pos
	}
}

fn test_random_oracle_matches_naive_models() {
	mut rng := Rng{
		state: 20260101
	}
	steps := 3200
	mut balanced_wins := 0
	mut truncated_cases := 0
	for _ in 0 .. steps {
		tokens := random_tokens(mut rng)
		o := random_options(mut rng, .greedy)
		for mode in [Mode.greedy, Mode.balanced] {
			opts := Options{
				...o
				mode: mode
			}
			w := make(opts)
			got := w.wrap(tokens)!
			want, want_truncated, want_widest := ref_wrap(tokens, opts)
			assert show(got) == want
			assert got.truncated == want_truncated
			assert got.max_line_width == want_widest
			check_locate(w, got, tokens)
			if want_truncated {
				truncated_cases++
			}
		}
		free := Options{
			...o
			max_lines: 0
		}
		g := make(free).wrap(tokens)!
		b := make(Options{ ...free, mode: .balanced }).wrap(tokens)!
		gc := paragraph_costs(tokens, g, free)
		bc := paragraph_costs(tokens, b, free)
		assert gc.len == bc.len
		for p in 0 .. gc.len {
			assert bc[p] <= gc[p]
			if bc[p] < gc[p] {
				balanced_wins++
			}
		}
	}
	assert balanced_wins > 10
	assert truncated_cases > 500
}

fn dense_tokens(mut rng Rng) []Token {
	words := 6 + rng.below(7)
	mut out := []Token{}
	for i in 0 .. words {
		if i > 0 {
			out << Token{ width: 1, kind: .space }
		}
		out << Token{ width: 1 + rng.below(6), kind: .normal }
	}
	return out
}

fn test_random_dense_paragraphs_match_naive_models() {
	// One paragraph of 6 to 12 words, 1 to 6 units wide, on a line of 8 to 20 units. Balanced
	// beats greedy in about one of these in fourteen, far more often than in the mixed cases.
	mut rng := Rng{
		state: 20260202
	}
	mut balanced_wins := 0
	for _ in 0 .. 600 {
		tokens := dense_tokens(mut rng)
		width := 8 + rng.below(13)
		g_opts := Options{ max_width: width }
		b_opts := Options{ max_width: width, mode: .balanced }
		g := make(g_opts).wrap(tokens)!
		b := make(b_opts).wrap(tokens)!
		g_want, _, g_widest := ref_wrap(tokens, g_opts)
		b_want, _, b_widest := ref_wrap(tokens, b_opts)
		assert show(g) == g_want
		assert show(b) == b_want
		assert g.max_line_width == g_widest
		assert b.max_line_width == b_widest
		assert !g.truncated
		assert !b.truncated
		check_locate(make(b_opts), b, tokens)
		gc := paragraph_costs(tokens, g, g_opts)
		bc := paragraph_costs(tokens, b, b_opts)
		assert gc.len == 1
		assert bc.len == 1
		assert bc[0] <= gc[0]
		if bc[0] < gc[0] {
			balanced_wins++
		}
	}
	assert balanced_wins > 30
}

fn test_balanced_cost_sum_crosses_signed_32_bit_limit() {
	spec := 'n25000 s5000 n20000 s5000 n14000 s5000 n60000'
	g := Options{ max_width: 60000 }
	b := Options{ max_width: 60000, mode: .balanced }
	assert run(g, spec) == '0-3:50000@0 4-5:14000@0 6-7:60000@0'
	assert run(b, spec) == '0-1:25000@0 2-5:39000@0 6-7:60000@0'
}
