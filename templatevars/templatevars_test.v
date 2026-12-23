module templatevars

import x.json2

const not_ready = 'templatevars: Template must be created with parse'
const no_slot = 'templatevars: no slot has that name'
const name_range = 'templatevars: slot name length is out of range'
const name_braces = 'templatevars: slot name must not contain braces'
const name_space = 'templatevars: slot name must not contain white space'
const unclosed = 'templatevars: unclosed placeholder'
const stray = 'templatevars: unmatched closing delimiter'
const too_long = 'templatevars: rendered text exceeds limit'
const missing_value = 'templatevars: missing slot value'
const not_a_choice = 'templatevars: value is not one of the choices'
const empty_required = 'templatevars: a required slot cannot be empty'
const secret = 'TOP-SECRET'
const sample_source = 'Hi {{name}}, {{tone}} note for {{name}}.'
const all_spaces = [0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x20, 0x85, 0xa0, 0x1680, 0x2000, 0x2001, 0x2002,
	0x2003, 0x2004, 0x2005, 0x2006, 0x2007, 0x2008, 0x2009, 0x200a, 0x2028, 0x2029, 0x202f, 0x205f,
	0x3000]!
const all_bidi = [0x061c, 0x200e, 0x200f, 0x202a, 0x202b, 0x202c, 0x202d, 0x202e, 0x2066, 0x2067,
	0x2068, 0x2069]!
const neighbors = [0x21, 0x7a, 0x7c, 0x7e, 0xa1, 0x061b, 0x061d, 0x7ff, 0x800, 0x167f, 0x1681,
	0x1fff, 0x200b, 0x200d, 0x2010, 0x2027, 0x2030, 0x205e, 0x2060, 0x2065, 0x206a, 0x2fff, 0x3001,
	0xd7ff, 0xe000, 0xfffd, 0x10000, 0x10ffff]!

// Call names one call, so a test can run the same call on many templates.
struct Call {
	op    string
	name  string
	value string
	spec  SlotSpec
}

fn msg(rest string) string {
	return 'templatevars: ${rest}'
}

fn ch(code int) string {
	return rune(code).str()
}

fn mk(source string) Template {
	return parse(source) or { panic(err) }
}

fn sample() Template {
	return mk(sample_source)
}

fn snap(t Template) string {
	return '${t.initialized}|${t.cfg}|${t.segments}|${t.defs}'
}

fn val(t Template, name string) string {
	return t.value_of(name) or { '<none>' }
}

fn info(t Template, name string) SlotInfo {
	for s in t.slots() {
		if s.name == name {
			return s
		}
	}
	panic('no slot ${name}')
}

// run performs one call and returns its result as text.
fn run(mut t Template, c Call) !string {
	match c.op {
		'define' { t.define_slot(c.spec)! }
		'set' { t.set_value(c.name, c.value)! }
		'clear' { return t.clear_value(c.name)!.str() }
		'clear_all' { return t.clear_all_values()!.str() }
		'render' { return t.render(false)!.text }
		'strict' { return t.render(true)!.text }
		else { panic('unknown op') }
	}
	return 'ok'
}

fn works(mut t Template, c Call) string {
	return run(mut t, c) or { panic('${c.op}: ${err}') }
}

// fails runs a call that must fail, checks that it changed nothing and did not repeat the
// secret marker, and returns the error.
fn fails(mut t Template, c Call) string {
	before := snap(t)
	if got := run(mut t, c) {
		assert false, '${c.op} should fail but returned ${got}'
		return ''
	} else {
		assert snap(t) == before, c.op
		assert !err.msg().contains(secret), c.op
		return err.msg()
	}
}

fn fails_with(mut t Template, c Call, want string) {
	got := fails(mut t, c)
	assert got == want, c.op
}

fn parse_fails(source string, cfg Config) string {
	if _ := parse(source, cfg) {
		assert false, 'parse should fail'
		return ''
	} else {
		assert !err.msg().contains(secret)
		return err.msg()
	}
}

fn define(name string, spec SlotSpec) Call {
	return Call{
		op:   'define'
		spec: SlotSpec{
			...spec
			name: name
		}
	}
}

fn set(name string, value string) Call {
	return Call{
		op:    'set'
		name:  name
		value: value
	}
}

// changing_calls lists each of the 4 changing calls once, each valid on sample().
fn changing_calls() []Call {
	return [define('tone', choices: ['calm', 'warm'], default_value: 'warm'), set('tone', 'calm'),
		Call{
			op:   'clear'
			name: 'name'
		}, Call{
			op: 'clear_all'
		}]
}

// every_call lists the calls that a template not made by parse must refuse.
fn every_call() []Call {
	mut calls := changing_calls()
	calls << Call{
		op: 'render'
	}
	calls << Call{
		op: 'strict'
	}
	return calls
}

// check_spans checks each span against the output and the source, and that the text between
// the spans is the literal text the caller expects.
fn check_spans(source string, res RenderResult, literal string) {
	mut prev := 0
	mut between := ''
	for s in res.spans {
		assert s.start_byte >= prev && s.end_byte >= s.start_byte && s.end_byte <= res.text.len
		assert source[s.source_start..s.source_end] == '{{' + s.name + '}}'
		between += res.text[prev..s.start_byte] + '|'
		prev = s.end_byte
	}
	between += res.text[prev..]
	assert between == literal
}

fn bad_utf8() []string {
	raw := [[u8(0xc2)], [u8(0xe2), 0x82], [u8(0xf0), 0x9f, 0x98], [u8(0x80)], [u8(0xbf)],
		[u8(0xc0), 0xaf], [u8(0xc1), 0xbf], [u8(0xe0), 0x80, 0xaf], [u8(0xe0), 0x9f, 0xbf],
		[u8(0xf0), 0x80, 0x80, 0xaf], [u8(0xf0), 0x8f, 0xbf, 0xbf], [u8(0xed), 0xa0, 0x80],
		[u8(0xed), 0xbf, 0xbf], [u8(0xf4), 0x90, 0x80, 0x80], [u8(0xf5), 0x80, 0x80, 0x80], [u8(0xfe)],
		[u8(0xff)], [u8(0xc2), 0x41], [u8(0xe2), 0x28, 0xa1]]
	return raw.map(it.bytestr())
}

// text_controls lists the controls that multiline text refuses: C0 other than tab, LF and CR,
// then DEL and C1.
fn text_controls() []string {
	mut out := []string{}
	for b in 0 .. 0x20 {
		if b !in [0x09, 0x0a, 0x0d] {
			out << [u8(b)].bytestr()
		}
	}
	out << '\x7f'
	for code in 0x80 .. 0xa0 {
		out << ch(code)
	}
	return out
}

// text_calls lists the calls that take free text, each with text in a different role.
fn text_calls(text string) []Call {
	return [set('tone', text), define('tone', default_value: text),
		define('tone', choices: ['calm', text])]
}

fn check_unusable(mut t Template) {
	assert !t.is_initialized()
	for c in every_call() {
		fails_with(mut t, c, not_ready)
	}
	assert t.slot_count() == 0 && t.slots().len == 0 && t.missing_slots().len == 0
	if _ := t.value_of('name') {
		assert false
	}
}

fn test_readme_example() {
	mut t := parse('Dear {{name}}, reply in a {{tone}} tone to {{name}}. {{{{raw}}}}')!
	t.define_slot(name: 'tone', choices: ['formal', 'casual'], default_value: 'formal')!
	t.define_slot(name: 'name', required: true, max_len: 40)!
	preview := t.render(false)!
	assert preview.text == 'Dear {{name}}, reply in a formal tone to {{name}}. {{raw}}'
	assert preview.missing == ['name'] && preview.spans[1].status == .default_used
	t.set_value('name', 'Ada')!
	done := t.render(true)!
	span := done.spans[2]
	assert done.text[span.start_byte..span.end_byte] == 'Ada' && span.occurrence == 1
	assert done.text == 'Dear Ada, reply in a formal tone to Ada. {{raw}}'
	fails_with(mut t, set('tone', 'rude'), not_a_choice)
}

fn test_parse_checks_the_config() {
	for bad in [0, -1, max_rendered_bytes_limit + 1] {
		assert parse_fails('x', max_rendered_bytes: bad) == msg('max_rendered_bytes must be 1 to 262144')
	}
	for good in [1, default_max_rendered_bytes, max_rendered_bytes_limit] {
		t := parse('x', max_rendered_bytes: good)!
		assert t.cfg.max_rendered_bytes == good
	}
	assert mk('x').cfg.max_rendered_bytes == 65536
	assert max_source_bytes == 16384 && max_slots == 128 && max_occurrences == 512
	assert max_name_bytes == 64 && default_max_value_bytes == 1024 && max_value_bytes_limit == 4096
	assert max_choices_per_slot == 64 && default_max_rendered_bytes == 65536
	assert max_rendered_bytes_limit == 262144
}

fn test_placeholders_and_spans() {
	mut t := sample()
	assert t.is_initialized() && t.slot_count() == 2
	assert t.slots().map(it.name) == ['name', 'tone']
	assert t.slots().map(it.occurrences) == [2, 1]
	first := t.render(false)!
	assert first.text == sample_source && first.missing == ['name', 'tone']
	assert first.spans.map(it.source_start) == [3, 13, 31]
	assert first.spans.map(it.source_end) == [11, 21, 39]
	assert first.spans.map(it.start_byte) == [3, 13, 31]
	assert first.spans.map(it.end_byte) == [11, 21, 39]
	assert first.spans.map(it.occurrence) == [0, 0, 1]
	assert first.spans.map(it.status) == [SpanStatus.missing, .missing, .missing]
	check_spans(sample_source, first, 'Hi |, | note for |.')
	t.set_value('name', 'Ada')!
	second := t.render(false)!
	assert second.text == 'Hi Ada, {{tone}} note for Ada.' && second.missing == ['tone']
	assert second.spans.map(it.start_byte) == [3, 8, 26]
	assert second.spans.map(it.end_byte) == [6, 16, 29]
	assert second.spans.map(it.status) == [SpanStatus.bound, .missing, .bound]
	assert second.spans.map(it.source_start) == [3, 13, 31]
	check_spans(sample_source, second, 'Hi |, | note for |.')
	t.set_value('tone', 'a\nlong é')!
	third := t.render(true)!
	assert third.text == 'Hi Ada, a\nlong é note for Ada.' && third.missing.len == 0
	for s in third.spans {
		assert third.text[s.start_byte..s.end_byte] == val(t, s.name)
	}
	assert third.spans.map(it.end_byte) == [6, 17, 30]
	check_spans(sample_source, third, 'Hi |, | note for |.')
}

fn test_escapes_and_single_braces() {
	cases := {
		'':                    ''
		'plain text':          'plain text'
		'a {{{{b}}}} c':       'a {{b}} c'
		'{{{{':                '{{'
		'}}}}':                '}}'
		'{{{{{{{{':            '{{{{'
		'}}}}}':               '}}}'
		'{"k": {"v": 1} }':    '{"k": {"v": 1} }'
		'{ {x} }':             '{ {x} }'
		'{x}}}}':              '{x}}'
		'f() { return } }}}}': 'f() { return } }}'
		'line\r\n\ttab é':     'line\r\n\ttab é'
	}
	for source, want in cases {
		t := mk(source)
		res := t.render(true)!
		assert res.text == want, source
		assert res.spans.len == 0 && res.missing.len == 0 && t.slot_count() == 0
	}
	// Escapes next to placeholders keep their meaning on both sides.
	mut esc := mk('{{{{{{a}}}}}}')
	esc.set_value('a', 'V')!
	out := esc.render(true)!
	assert out.text == '{{V}}' && out.spans[0].source_start == 4 && out.spans[0].source_end == 9
	assert out.spans[0].start_byte == 2 && out.spans[0].end_byte == 3
	mut adjacent := mk('{{a}}{{b}}{{a}}')
	adjacent.set_value('a', '1')!
	adjacent.set_value('b', '')!
	both := adjacent.render(true)!
	assert both.text == '11'
	assert both.spans.map(it.start_byte) == [0, 1, 1]
	assert both.spans.map(it.end_byte) == [1, 1, 2]
	assert both.spans.map(it.occurrence) == [0, 0, 1]
	assert both.spans.map(it.source_start) == [0, 5, 10]
}

fn test_malformed_placeholders_fail() {
	cases := {
		'{{a':             unclosed
		'x {{a}':          unclosed
		'{{':              unclosed
		'{{a} }':          unclosed
		'a }} b':          stray
		'}}':              stray
		'{"k": {"v": 1}}': stray
		'{{a}}}}':         stray
		'{{{{a}}':         stray
		'}}}':             stray
		'{{}}':            name_range
		'{{ a }}':         name_space
		'{{a b}}':         name_space
		'{{a{b}}':         name_braces
		'{{a}b}}':         name_braces
		'{{{a}}}':         name_braces
		'{{a\nb}}':        msg('slot name must not contain control characters')
		'{{a\tb}}':        msg('slot name must not contain control characters')
	}
	for source, want in cases {
		assert parse_fails(secret + source, Config{}) == want, source
	}
}

fn test_source_and_name_limits() {
	full := 'a'.repeat(max_source_bytes)
	assert mk(full).render(true)!.text == full
	assert parse_fails(full + 'a', Config{}) == msg('source exceeds 16384 bytes')
	assert parse_fails(full + '{{', Config{}) == msg('source exceeds 16384 bytes')
	most := '{{a}}'.repeat(max_occurrences)
	t := mk(most)
	assert t.slot_count() == 1 && t.slots()[0].occurrences == 512
	assert parse_fails(most + '{{b}}', Config{}) == msg('more than 512 placeholders')
	mut names := ''
	for k in 0 .. max_slots {
		names += '{{s${k}}}'
	}
	wide := mk(names)
	assert wide.slot_count() == 128 && wide.slots()[127].name == 's127'
	assert wide.missing_slots().len == 128 && wide.missing_slots()[0] == 's0'
	assert parse_fails(names + '{{extra}}', Config{}) == msg('more than 128 slots')
	assert mk(names + '{{s5}}').slot_count() == 128
	long := 'n'.repeat(max_name_bytes)
	assert mk('{{${long}}}').slots()[0].name == long
	assert mk('{{' + 'é'.repeat(32) + '}}').slot_count() == 1
	assert parse_fails('{{${long}n}}', Config{}) == name_range
	assert parse_fails('{{' + 'é'.repeat(32) + 'n}}', Config{}) == name_range
}

fn test_render_limit_defeats_expansion() {
	mut t := parse('{{a}}', max_rendered_bytes: 3)!
	assert fails(mut t, Call{ op: 'render' }) == too_long
	t.set_value('a', 'abc')!
	assert t.render(true)!.text == 'abc'
	t.set_value('a', 'abcd')!
	assert fails(mut t, Call{ op: 'strict' }) == too_long
	// Literal text counts too.
	mut lit := parse('ab{{a}}c', max_rendered_bytes: 4)!
	lit.set_value('a', 'x')!
	assert lit.render(true)!.text == 'abxc'
	lit.set_value('a', 'xy')!
	assert fails(mut lit, Call{ op: 'strict' }) == too_long
	// 512 placeholders of a 4096-byte value would be 2 MiB; every limit stops it.
	big := 'x'.repeat(max_value_bytes_limit)
	for limit in [default_max_rendered_bytes, max_rendered_bytes_limit] {
		mut bomb := parse('{{a}}'.repeat(max_occurrences), max_rendered_bytes: limit)!
		bomb.define_slot(name: 'a', max_len: max_value_bytes_limit)!
		bomb.set_value('a', big)!
		assert fails(mut bomb, Call{ op: 'strict' }) == too_long
		bomb.clear_value('a')!
		bomb.define_slot(name: 'a', max_len: max_value_bytes_limit, default_value: big)!
		assert fails(mut bomb, Call{ op: 'render' }) == too_long
	}
	// Exactly at the highest limit is fine, one more byte is not.
	mut edge := parse('{{a}}'.repeat(64), max_rendered_bytes: max_rendered_bytes_limit)!
	edge.define_slot(name: 'a', max_len: max_value_bytes_limit)!
	edge.set_value('a', big)!
	assert edge.render(true)!.text.len == max_rendered_bytes_limit
	mut over := parse('{{a}}'.repeat(64) + '.', max_rendered_bytes: max_rendered_bytes_limit)!
	over.define_slot(name: 'a', max_len: max_value_bytes_limit)!
	over.set_value('a', big)!
	assert fails(mut over, Call{ op: 'strict' }) == too_long
}

fn test_strict_and_preview_rendering() {
	mut t := sample()
	assert fails(mut t, Call{ op: 'strict' }) == missing_value
	t.set_value('name', 'Ada')!
	assert fails(mut t, Call{ op: 'strict' }) == missing_value
	t.define_slot(name: 'tone', default_value: 'kind')!
	res := t.render(true)!
	assert res.text == 'Hi Ada, kind note for Ada.' && res.missing.len == 0
	assert res.spans.map(it.status) == [SpanStatus.bound, .default_used, .bound]
	// A bound value wins over the default, even an empty one.
	t.set_value('tone', '')!
	bound := t.render(true)!
	assert bound.text == 'Hi Ada,  note for Ada.' && bound.spans[1].status == .bound
	assert bound.spans[1].start_byte == bound.spans[1].end_byte
	t.clear_value('tone')!
	assert t.render(true)!.spans[1].status == .default_used
	// Each name is listed once, in the order the source first names it.
	mut twice := mk('{{b}} {{a}} {{b}} {{a}}')
	preview := twice.render(false)!
	assert preview.missing == ['b', 'a'] && twice.missing_slots() == ['b', 'a']
	assert preview.text == '{{b}} {{a}} {{b}} {{a}}'
	twice.set_value('b', 'B')!
	assert twice.render(false)!.missing == ['a'] && twice.missing_slots() == ['a']
}

fn test_define_slot() {
	mut t := sample()
	t.define_slot(
		name:          'tone'
		required:      true
		choices:       ['calm', 'warm']
		default_value: 'warm'
		max_len:       8
	)!
	got := info(t, 'tone')
	assert got.required && got.has_default && got.default_value == 'warm' && got.max_len == 8
	assert got.choices == ['calm', 'warm'] && !got.has_value && got.resolved && got.occurrences == 1
	fresh := info(t, 'name')
	assert !fresh.required && !fresh.has_default && fresh.choices.len == 0 && fresh.max_len == 1024
	assert !fresh.resolved && t.missing_slots() == ['name']
	// A later definition replaces every rule, so an empty default removes the default.
	t.define_slot(name: 'tone')!
	plain := info(t, 'tone')
	assert !plain.required && !plain.has_default && plain.choices.len == 0 && plain.max_len == 1024
	assert !plain.resolved && t.missing_slots() == ['name', 'tone']
	fails_with(mut t, define('absent', SlotSpec{}), no_slot)
	fails_with(mut t, define('bad name', SlotSpec{}), name_space)
	fails_with(mut t, define('', SlotSpec{}), name_range)
	for bad in [0, -1, max_value_bytes_limit + 1] {
		fails_with(mut t, define('tone', max_len: bad), msg('max_len must be 1 to 4096'))
	}
	t.define_slot(name: 'tone', max_len: 1)!
	t.define_slot(name: 'tone', max_len: max_value_bytes_limit)!
	fails_with(mut t, define('tone', choices: ['a', 'b', 'a']), msg('duplicate choice'))
	fails_with(mut t, define('tone', choices: ['abc'], max_len: 2), msg('value must not exceed 2 bytes'))
	fails_with(mut t, define('tone', choices: ['a'], default_value: 'b'), not_a_choice)
	fails_with(mut t, define('tone', default_value: 'abc', max_len: 2), msg('value must not exceed 2 bytes'))
	mut most := []string{}
	for k in 0 .. max_choices_per_slot {
		most << 'c${k}'
	}
	t.define_slot(name: 'tone', choices: most)!
	assert info(t, 'tone').choices.len == 64
	most << 'one more'
	fails_with(mut t, define('tone', choices: most), msg('too many choices'))
	// An empty choice and a required slot can coexist; the slot still refuses ''.
	t.define_slot(name: 'tone', choices: ['', 'x'], required: true)!
	fails_with(mut t, set('tone', ''), empty_required)
}

fn test_define_slot_keeps_a_valid_value_and_refuses_to_break_it() {
	mut t := sample()
	t.set_value('tone', 'warm')!
	t.define_slot(name: 'tone', choices: ['calm', 'warm'], max_len: 4, required: true)!
	assert val(t, 'tone') == 'warm'
	fails_with(mut t, define('tone', max_len: 3), msg('value must not exceed 3 bytes'))
	fails_with(mut t, define('tone', choices: ['calm']), not_a_choice)
	t.set_value('name', '')!
	fails_with(mut t, define('name', required: true), empty_required)
	assert val(t, 'name') == ''
	t.define_slot(name: 'name', required: false, max_len: 1)!
	assert info(t, 'name').has_value && info(t, 'name').max_len == 1
}

fn test_set_value() {
	mut t := sample()
	t.define_slot(name: 'tone', choices: ['calm'], max_len: 4)!
	t.set_value('tone', 'calm')!
	assert val(t, 'tone') == 'calm'
	fails_with(mut t, set('tone', 'warm'), not_a_choice)
	fails_with(mut t, set('tone', ''), not_a_choice)
	t.define_slot(name: 'name', max_len: 5)!
	t.set_value('name', 'abcde')!
	fails_with(mut t, set('name', 'abcdef'), msg('value must not exceed 5 bytes'))
	t.set_value('name', '')!
	assert val(t, 'name') == '' && info(t, 'name').has_value && info(t, 'name').resolved
	t.set_value('name', 'x')!
	t.define_slot(name: 'name', required: true, max_len: 5)!
	fails_with(mut t, set('name', ''), empty_required)
	fails_with(mut t, set('name', 'abcdef'), msg('value must not exceed 5 bytes'))
	assert val(t, 'name') == 'x'
	fails_with(mut t, set('absent', 'x'), no_slot)
	fails_with(mut t, set('{{name}}', 'x'), name_braces)
	t.define_slot(name: 'name', max_len: max_value_bytes_limit)!
	multi := 'a\tb\r\nc ' + ch(0x2028) + ch(0x2029) + ch(0x10ffff)
	t.set_value('name', multi)!
	assert val(t, 'name') == multi
	t.set_value('name', 'x'.repeat(max_value_bytes_limit))!
	fails_with(mut t, set('name', 'x'.repeat(max_value_bytes_limit + 1)), msg('value must not exceed 4096 bytes'))
	// A value that looks like a placeholder is plain text.
	t.set_value('name', '{{tone}}')!
	assert t.render(true)!.text == 'Hi {{tone}}, calm note for {{tone}}.'
}

fn test_clear_value_and_clear_all_values() {
	mut t := sample()
	none_bound := t.clear_value('name')!
	none_cleared := t.clear_all_values()!
	assert none_bound == false && none_cleared == 0
	t.set_value('name', 'Ada')!
	t.set_value('tone', 'warm')!
	first := t.clear_value('name')!
	second := t.clear_value('name')!
	assert first == true && second == false
	if _ := t.value_of('name') {
		assert false
	}
	assert val(t, 'tone') == 'warm' && t.missing_slots() == ['name']
	t.set_value('name', '')!
	two := t.clear_all_values()!
	assert two == 2
	assert t.slots().all(!it.has_value && it.value == '' && !it.resolved)
	assert t.missing_slots() == ['name', 'tone']
	t.define_slot(name: 'tone', default_value: 'calm')!
	t.set_value('tone', 'warm')!
	one := t.clear_all_values()!
	assert one == 1
	assert info(t, 'tone').resolved && info(t, 'tone').has_default && t.missing_slots() == ['name']
	fails_with(mut t, Call{ op: 'clear', name: 'absent' }, no_slot)
	fails_with(mut t, Call{ op: 'clear', name: 'a b' }, name_space)
}

fn test_value_of() {
	mut t := sample()
	for name in ['name', 'absent', '', 'bad name', secret + ch(0x202e)] {
		if _ := t.value_of(name) {
			assert false, name
		}
	}
	t.set_value('tone', 'x')!
	assert val(t, 'tone') == 'x'
	if _ := t.value_of('name') {
		assert false
	}
}

fn test_zero_value_fails_closed() {
	mut zero := Template{}
	check_unusable(mut zero)
}

fn test_json_decoding_cannot_fill_in_a_template() {
	defs := '"defs":[{"name":"name","occurrences":1,"has_value":true,"value":"v","resolved":true}]'
	segs := '"segments":[{"text":"x","slot":-1}],"cfg":{"max_rendered_bytes":1}'
	mut decoded := json2.decode[Template]('{"initialized":true,${defs},${segs}}')!
	assert decoded.defs.len == 0 && decoded.segments.len == 0
	assert decoded.cfg.max_rendered_bytes != 1
	check_unusable(mut decoded)
}

fn test_malformed_utf8_is_refused_everywhere() {
	bad := bad_utf8()
	assert bad.len == 19
	for b in bad {
		for text in [secret + b, b + secret, 'id' + b] {
			assert parse_fails(text, Config{}) == msg('source must be valid UTF-8')
			assert parse_fails('{{' + text + '}}', Config{}) == msg('source must be valid UTF-8')
			mut t := sample()
			fails_with(mut t, set(text, 'x'), msg('slot name must be valid UTF-8'))
			fails_with(mut t, define(text, SlotSpec{}), msg('slot name must be valid UTF-8'))
			fails_with(mut t, Call{ op: 'clear', name: text }, msg('slot name must be valid UTF-8'))
			for c in text_calls(text) {
				fails_with(mut t, c, msg('value must be valid UTF-8'))
			}
			assert snap(t) == snap(sample())
		}
	}
}

fn test_controls_are_refused() {
	list := text_controls()
	assert list.len == 29 + 1 + 32
	for b in list {
		text := secret + b + 'z'
		assert parse_fails(text, Config{}) == msg('source must not contain control characters')
		mut t := sample()
		for c in text_calls(text) {
			fails_with(mut t, c, msg('value must not contain control characters'))
		}
		fails_with(mut t, set(text, 'x'), msg('slot name must not contain control characters'))
	}
	// Tab, LF and CR are text in sources and values but not in names.
	for b in ['\t', '\n', '\r'] {
		mut t := mk('a${b}{{n}}${b}')
		t.set_value('n', b)!
		assert t.render(true)!.text == 'a${b}${b}${b}'
		fails_with(mut t, set('n${b}', 'x'), msg('slot name must not contain control characters'))
	}
}

fn test_bidi_controls_are_refused() {
	assert all_bidi.len == 12
	for code in all_bidi {
		text := secret + ch(code) + 'z'
		assert parse_fails(text, Config{}) == msg('source must not contain bidi controls')
		mut t := sample()
		for c in text_calls(text) {
			fails_with(mut t, c, msg('value must not contain bidi controls'))
		}
		fails_with(mut t, set(text, 'x'), msg('slot name must not contain bidi controls'))
	}
}

fn test_names_refuse_all_white_space() {
	assert all_spaces.len == 25
	for code in all_spaces {
		name := secret + ch(code) + 'z'
		is_control := code < 0x20 || code == 0x85
		want := if is_control {
			msg('slot name must not contain control characters')
		} else {
			name_space
		}
		mut t := sample()
		fails_with(mut t, set(name, 'x'), want)
		fails_with(mut t, define(name, SlotSpec{}), want)
		fails_with(mut t, Call{ op: 'clear', name: name }, want)
		if is_control && code !in [0x09, 0x0a, 0x0d] {
			continue
		}
		// The same character in a source is fine in literal text but not inside a placeholder.
		assert parse_fails('{{' + name + '}}', Config{}) == want
		assert mk('a' + ch(code) + 'b').render(true)!.text == 'a' + ch(code) + 'b'
	}
}

fn test_neighbors_of_refused_characters_are_accepted() {
	for code in neighbors {
		name := 'n' + ch(code)
		mut t := mk('<{{${name}}}>')
		t.define_slot(name: name, choices: [ch(code)], default_value: ch(code))!
		t.set_value(name, ch(code))!
		res := t.render(true)!
		assert res.text == '<' + ch(code) + '>' && t.slots()[0].name == name
		assert res.spans[0].source_end == 4 + name.len + 1
	}
}

fn test_slots_return_copies() {
	mut t := sample()
	mut options := ['calm', 'warm']
	t.define_slot(name: 'tone', choices: options)!
	options[0] = 'changed'
	assert info(t, 'tone').choices == ['calm', 'warm']
	infos := t.slots()
	mut out := unsafe { infos[1].choices }
	out[1] = 'changed'
	assert info(t, 'tone').choices == ['calm', 'warm']
	t.set_value('tone', 'warm')!
	fails_with(mut t, set('tone', 'changed'), not_a_choice)
}

fn test_every_change_leaves_a_copy_alone() {
	mut base := sample()
	base.set_value('name', 'Ada')!
	want := snap(base)
	calls := changing_calls()
	assert calls.len == 4
	for c in calls {
		mut fresh := base
		works(mut fresh, c)
		assert snap(fresh) != want, c.op
		assert snap(base) == want, c.op
		// The copy keeps its own state when the original changes next.
		changed := snap(fresh)
		mut again := base
		works(mut again, c)
		assert snap(fresh) == changed && snap(again) == changed, c.op
	}
	assert snap(base) == want
}

fn test_two_copies_that_change_stay_apart() {
	base := sample()
	mut left := base
	mut right := base
	left.set_value('name', 'L')!
	right.set_value('name', 'R')!
	left.define_slot(name: 'tone', default_value: 'calm')!
	right.set_value('tone', 'warm')!
	assert left.render(true)!.text == 'Hi L, calm note for L.'
	assert right.render(true)!.text == 'Hi R, warm note for R.'
	right.clear_all_values()!
	assert left.render(true)!.text == 'Hi L, calm note for L.'
	assert base.render(false)!.text == sample_source && base.missing_slots() == ['name', 'tone']
}

// The rest checks Template against a model written from the README, step by step.

struct MSlot {
mut:
	name     string
	occ      int
	required bool
	def      string
	choices  []string
	max_len  int = 1024
	has      bool
	value    string
}

struct Model {
mut:
	pieces []string // Literal text, or the name of a placeholder when the ref is not -1.
	refs   []int
	starts []int // Source offsets of the placeholders, -1 for literal text.
	slots  []MSlot
	limit  int
}

struct Rng {
mut:
	state u64
}

fn (mut r Rng) below(n int) int {
	r.state = r.state * 6364136223846793005 + 1442695040888963407
	return int((r.state >> 33) % u64(n))
}

fn (m Model) find(name string) int {
	return m.slots.map(it.name).index(name)
}

fn fits(s MSlot, value string) bool {
	return value.len <= s.max_len && !(s.required && value == '')
		&& (s.choices.len == 0 || value in s.choices)
}

fn (m Model) infos() []SlotInfo {
	return m.slots.map(SlotInfo{
		name:          it.name
		occurrences:   it.occ
		required:      it.required
		has_default:   it.def != ''
		default_value: it.def
		choices:       it.choices
		max_len:       it.max_len
		has_value:     it.has
		value:         it.value
		resolved:      it.has || it.def != ''
	})
}

fn (m Model) render(strict bool) ?string {
	mut text := ''
	mut spans := []RenderSpan{}
	mut missing := []string{}
	mut seen := map[int]int{}
	for k, piece in m.pieces {
		mut out := piece
		mut status := SpanStatus.missing
		ref := m.refs[k]
		if ref >= 0 {
			s := m.slots[ref]
			if s.has {
				out, status = s.value, SpanStatus.bound
			} else if s.def != '' {
				out, status = s.def, SpanStatus.default_used
			} else if strict {
				return none
			} else {
				out = '{{${s.name}}}'
				if s.name !in missing {
					missing << s.name
				}
			}
		}
		if text.len + out.len > m.limit {
			return none
		}
		if ref >= 0 {
			spans << RenderSpan{
				name:         m.slots[ref].name
				occurrence:   seen[ref]
				start_byte:   text.len
				end_byte:     text.len + out.len
				source_start: m.starts[k]
				source_end:   m.starts[k] + m.slots[ref].name.len + 4
				status:       status
			}
			seen[ref]++
		}
		text += out
	}
	return '${text}|${spans}|${missing}'
}

// apply returns the expected result of a call, or none when the call must fail.
fn (mut m Model) apply(c Call) ?string {
	if c.op == 'clear_all' {
		n := m.slots.filter(it.has).len
		for mut s in m.slots {
			s.has = false
			s.value = ''
		}
		return n.str()
	}
	if c.op in ['render', 'strict'] {
		return m.render(c.op == 'strict')
	}
	name := if c.op == 'define' { c.spec.name } else { c.name }
	k := m.find(name)
	if k < 0 {
		return none
	}
	if c.op == 'clear' {
		was := m.slots[k].has
		m.slots[k].has = false
		m.slots[k].value = ''
		return was.str()
	}
	if c.op == 'set' {
		if !fits(m.slots[k], c.value) {
			return none
		}
		m.slots[k].has = true
		m.slots[k].value = c.value
		return 'ok'
	}
	sp := c.spec
	if sp.max_len < 1 || sp.max_len > 4096 || sp.choices.len > 64 {
		return none
	}
	for n, choice in sp.choices {
		if choice.len > sp.max_len || choice in sp.choices[..n] {
			return none
		}
	}
	next := MSlot{
		...m.slots[k]
		required: sp.required
		def:      sp.default_value
		choices:  sp.choices.clone()
		max_len:  sp.max_len
	}
	if (next.def != '' && !fits(next, next.def)) || (next.has && !fits(next, next.value)) {
		return none
	}
	m.slots[k] = next
	return 'ok'
}

// result runs one call and gives the text a model returns for it.
fn result(mut t Template, c Call) !string {
	if c.op in ['render', 'strict'] {
		res := t.render(c.op == 'strict')!
		return '${res.text}|${res.spans}|${res.missing}'
	}
	return run(mut t, c)!
}

// The tokens never create a pair of braces across their joins that the grammar reads
// differently from the model; see the test for the cases where they meet.
const tokens = ['a', ' ', '{x', 'y}', '\n', 'é', '{{{{', '}}}}']!
const token_text = ['a', ' ', '{x', 'y}', '\n', 'é', '{{', '}}']!
const pool_names = ['n0', 'n1', 'n2', 'long_name_3', 'absent', 'bad name']!
const pool_values = ['', 'v', 'c1', 'c2', 'd', 'é\n', 'twelve bytes', 'thirteen byte']!
const pool_defaults = ['', 'd', 'c1', 'é\n', 'twelve bytes']!
const pool_lens = [0, 1, 2, 3, 5, 12, 13, 4096, 4097]!
const pool_limits = [6, 20, 64, 65536]!

fn pool_choices(k int) []string {
	all := [[]string{}, ['c1'], ['c1', 'c2'], ['c1', 'c1'], ['', 'c1'], ['d', 'c1', 'v'],
		['twelve bytes', 'v']]
	return all[k]
}

fn (mut r Rng) template(mut m Model) string {
	mut source := ''
	for _ in 0 .. r.below(17) {
		if r.below(2) == 0 {
			name := pool_names[r.below(4)]
			mut k := m.find(name)
			if k < 0 {
				m.slots << MSlot{
					name: name
				}
				k = m.slots.len - 1
			}
			m.slots[k].occ++
			m.pieces << name
			m.refs << k
			m.starts << source.len
			source += '{{${name}}}'
		} else {
			i := r.below(tokens.len)
			m.pieces << token_text[i]
			m.refs << -1
			m.starts << -1
			source += tokens[i]
		}
	}
	return source
}

fn (mut r Rng) call() Call {
	name := pool_names[r.below(pool_names.len)]
	return match r.below(9) {
		0, 1, 2 {
			set(name, pool_values[r.below(pool_values.len)])
		}
		3, 4 {
			// Drawn one at a time, since C leaves the order of initializers unspecified.
			required := r.below(3) == 0
			default_value := pool_defaults[r.below(pool_defaults.len)]
			choices := pool_choices(r.below(7))
			max_len := pool_lens[r.below(pool_lens.len)]
			define(name,
				required:      required
				default_value: default_value
				choices:       choices
				max_len:       max_len
			)
		}
		5 {
			Call{
				op:   'clear'
				name: name
			}
		}
		6 {
			Call{
				op: 'clear_all'
			}
		}
		7 {
			Call{
				op: 'render'
			}
		}
		else {
			Call{
				op: 'strict'
			}
		}
	}
}

fn test_random_steps_match_a_model() {
	// The joins the tokens can make: an escape after a lone closing brace, and escapes before
	// a lone opening brace or a placeholder.
	assert mk('y}}}}}' + '}}}}' + 'a').render(true)!.text == 'y}}}}}a'
	assert mk('{{{{{x{{{{{{n}}').render(false)!.text == '{{{x{{{{n}}'
	mut r := Rng{
		state: 20261207
	}
	mut steps := 0
	mut failures := 0
	mut done := map[string]int{}
	mut refused := map[string]int{}
	for _ in 0 .. 60 {
		mut m := Model{
			limit: pool_limits[r.below(pool_limits.len)]
		}
		source := r.template(mut m)
		mut t := parse(source, max_rendered_bytes: m.limit)!
		assert t.slots() == m.infos(), source
		for _ in 0 .. 120 {
			c := r.call()
			if want := m.apply(c) {
				got := result(mut t, c) or { panic('step ${steps} ${c.op} failed: ${err}') }
				assert got == want, 'step ${steps} ${c.op}'
				done[c.op]++
			} else {
				before := snap(t)
				if got := result(mut t, c) {
					panic('step ${steps} ${c.op} returned ${got}')
				}
				assert snap(t) == before, 'step ${steps} ${c.op}'
				failures++
				refused[c.op]++
			}
			assert t.slots() == m.infos(), 'step ${steps} ${c.op}'
			assert t.missing_slots() == m.slots.filter(!it.has && it.def == '').map(it.name)
			steps++
		}
	}
	assert steps == 7200
	// The bounds catch a generator that stopped producing one of the outcomes.
	for op in ['define', 'set', 'clear', 'clear_all', 'render', 'strict'] {
		assert done[op] > 60, op
	}
	for op in ['define', 'set', 'clear', 'render', 'strict'] {
		assert refused[op] > 60, op
	}
	// This seed gives 139 to 878 successes and 230 to 1717 refusals per kind of call that can
	// end that way, and 4417 refusals in all.
	assert failures > 2000
}
