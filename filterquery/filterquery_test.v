module filterquery

// meaning shows what a term asks for, without its place in the text.
fn meaning(term Term) string {
	sign := if term.negated { '-' } else { '' }
	quotes := if term.quoted { 'quoted ' } else { '' }
	rest := if term.kind == .range {
		'<${term.range_start}><${term.range_end}>'
	} else {
		'<${term.value}>'
	}
	return '${sign}${quotes}${term.kind} ${term.field}${rest}'
}

// meanings shows a query as the meanings of its terms, with | between branches.
fn meanings(query Query) string {
	mut branches := []string{}
	for branch in query.branches {
		mut terms := []string{}
		for term in branch.terms {
			terms << meaning(term)
		}
		branches << terms.join(', ')
	}
	return branches.join(' | ')
}

// places shows the part of the input that each term covers, with its offsets.
fn places(input string, query Query) string {
	mut parts := []string{}
	for branch in query.branches {
		for term in branch.terms {
			parts << '${term.start}-${term.end} ' + input[term.start..term.end]
		}
	}
	return parts.join(', ')
}

// parsed returns the meanings of a query, or 'error', after checking what holds for every query.
fn parsed(input string) !string {
	query := parse(input) or { return 'error' }
	check_fields(input, query)!
	check_round_trip(input, query)!
	return meanings(query)
}

fn check_fields(input string, query Query) ! {
	mut count := 0
	mut last_end := 0
	assert query.is_empty() == (query.branches.len == 0)
	for branch in query.branches {
		assert branch.terms.len > 0, input
		for term in branch.terms {
			count++
			assert term.start >= last_end && term.end > term.start && term.end <= input.len, input
			last_end = term.end
			// The part of the input that a term covers means the same on its own.
			alone := parse(input[term.start..term.end])!
			assert meanings(alone) == meaning(term), input
			assert term.negated == (input[term.start] == `-`), input
			assert term.has_range_start == (term.range_start != ''), input
			assert term.has_range_end == (term.range_end != ''), input
			has_bound := term.has_range_start || term.has_range_end
			assert has_bound == (term.kind == .range), input
			assert (term.value == '') == (term.kind == .range), input
			assert (term.field != '') == (term.kind == .field || term.kind == .range), input
			if term.kind != .field {
				assert term.quoted == (term.kind == .phrase), input
			}
		}
	}
	assert query.term_count == count, input
}

fn check_round_trip(input string, query Query) ! {
	written := query.format()
	assert written.len <= input.len, input
	again := parse(written)!
	assert meanings(again) == meanings(query), input
	assert again.term_count == query.term_count, input
	rewritten := again.format()
	assert rewritten == written, input
}

fn parse_error(input string) string {
	parse(input) or { return err.msg() }
	return ''
}

fn test_readme_example() {
	input := 'from:alex "dark mode" -draft OR priority:1..3'
	query := parse(input)!
	assert query.branches.len == 2 && query.term_count == 4
	draft := query.branches[0].terms[2]
	assert draft.negated && draft.value == 'draft' && input[draft.start..draft.end] == '-draft'
	priority := query.branches[1].terms[0]
	assert priority.field == 'priority' && priority.range_start == '1' && priority.range_end == '3'
	assert query.format() == input
}

fn test_leaving_out_a_term() {
	query := parse('from:alex "dark mode" -draft OR priority:1..3')!
	shorter := Query{
		branches: [Branch{ terms: query.branches[0].terms[1..] }, query.branches[1]]
	}
	assert shorter.format() == '"dark mode" -draft OR priority:1..3'
}

fn test_blank_query() {
	for input in ['', ' ', '\t', '  \t ', rune(0x3000).str()] {
		query := parse(input)!
		assert query.is_empty() && query.term_count == 0 && query.format() == ''
	}
	zero := Query{}
	assert zero.is_empty() && zero.format() == ''
	one := parse('a')!
	assert !one.is_empty()
}

fn test_terms() {
	for row in [
		['draft', 'text <draft>'],
		['"dark mode"', 'quoted phrase <dark mode>'],
		['"draft"', 'quoted phrase <draft>'],
		['status:open', 'field status<open>'],
		['status:"in review"', 'quoted field status<in review>'],
		['priority:1..3', 'range priority<1><3>'],
		['priority:1..', 'range priority<1><>'],
		['priority:..3', 'range priority<><3>'],
		['a b', 'text <a>, text <b>'],
		['a "b c" d:e', 'text <a>, quoted phrase <b c>, field d<e>'],
		// Case is kept everywhere.
		['Status:Open DRAFT', 'field Status<Open>, text <DRAFT>'],
	] {
		got := parsed(row[0])!
		assert got == row[1], row[0]
	}
}

fn test_negation() {
	for row in [
		['-draft', '-text <draft>'],
		['-"dark mode"', '-quoted phrase <dark mode>'],
		['-status:closed', '-field status<closed>'],
		['-status:"in review"', '-quoted field status<in review>'],
		['-priority:1..3', '-range priority<1><3>'],
		// Only the first - negates, and only at the start of a term.
		['--draft', '-text <-draft>'],
		['--', '-text <->'],
		['--a:b', '-text <-a:b>'],
		['a-b', 'text <a-b>'],
		['a-', 'text <a->'],
		['a:-b', 'field a<-b>'],
		['"-a"', 'quoted phrase <-a>'],
		['t:-5..-1', 'range t<-5><-1>'],
	] {
		got := parsed(row[0])!
		assert got == row[1], row[0]
	}
	assert parse_error('-') == 'filterquery: - needs a term right after it at byte 0'
	assert parse_error('a - b') == 'filterquery: - needs a term right after it at byte 2'
	assert parse_error('a -') == 'filterquery: - needs a term right after it at byte 2'
	assert parse_error('-' + rune(0xa0).str() + 'b') == parse_error('-')
}

fn test_or() {
	for row in [
		['status:open OR status:pending', 'field status<open> | field status<pending>'],
		['a b OR c OR -d e', 'text <a>, text <b> | text <c> | -text <d>, text <e>'],
		['a\tOR\tb', 'text <a> | text <b>'],
		// Anything but the bare word in capitals is an ordinary term.
		['a or b', 'text <a>, text <or>, text <b>'],
		['a Or b', 'text <a>, text <Or>, text <b>'],
		['a "OR" b', 'text <a>, quoted phrase <OR>, text <b>'],
		['a -OR b', 'text <a>, -text <OR>, text <b>'],
		['ORb aOR', 'text <ORb>, text <aOR>'],
		['OR:b a:OR', 'field OR<b>, field a<OR>'],
		['a AND b | c', 'text <a>, text <AND>, text <b>, text <|>, text <c>'],
		['(a OR b)', 'text <(a> | text <b)>'],
	] {
		got := parsed(row[0])!
		assert got == row[1], row[0]
	}
	for input in ['OR', ' OR', 'OR a', 'OR OR'] {
		offset := input.len - input.trim_space().len
		want := 'filterquery: OR needs a term before it at byte ${offset}'
		assert parse_error(input) == want, input
	}
	assert parse_error('a OR OR b') == 'filterquery: OR needs a term before it at byte 5'
	assert parse_error('a OR') == 'filterquery: OR needs a term after it at byte 2'
	assert parse_error('a OR b OR ') == 'filterquery: OR needs a term after it at byte 7'
}

fn test_quotes() {
	for row in [
		[r'"say \"hi\""', 'quoted phrase <say "hi">'],
		[r'"a\\b"', r'quoted phrase <a\b>'],
		[r'"\\"', r'quoted phrase <\>'],
		[r'"\""', 'quoted phrase <">'],
		[r'"\\\""', r'quoted phrase <\">'],
		[r'p:"C:\\x y"', r'quoted field p<C:\x y>'],
		['" a "', 'quoted phrase < a >'],
		['" "', 'quoted phrase < >'],
		['"a:b 1..2 OR -c"', 'quoted phrase <a:b 1..2 OR -c>'],
		['a:"1..2"', 'quoted field a<1..2>'],
		// A backslash is an ordinary character outside quotes.
		[r'a\b \', r'text <a\b>, text <\>'],
		[r'a:\n', r'field a<\n>'],
	] {
		got := parsed(row[0])!
		assert got == row[1], row[0]
	}
	for space in [0x09, 0xa0, 0x2003, 0x3000] {
		value := 'a' + rune(space).str() + 'b'
		got := parsed('"' + value + '"')!
		assert got == 'quoted phrase <' + value + '>'
	}
}

fn test_rejected_quotes() {
	for row in [
		['"', 'missing closing quote for the quote', '0'],
		['a "b c', 'missing closing quote for the quote', '2'],
		['a:"b', 'missing closing quote for the quote', '2'],
		[r'"a\"', 'missing closing quote for the quote', '0'],
		[r'"a\', 'missing closing quote for the quote', '0'],
		['-"a', 'missing closing quote for the quote', '1'],
		['""', 'nothing between the quotes', '0'],
		['a:""', 'nothing between the quotes', '2'],
		['-""', 'nothing between the quotes', '1'],
		[r'"a\n"', 'unknown escape in quotes', '2'],
		[r'"\ "', 'unknown escape in quotes', '1'],
		['"\\' + rune(0xe9).str() + '"', 'unknown escape in quotes', '1'],
		['"a"b', 'no space after the closing quote', '3'],
		['"a""b"', 'no space after the closing quote', '3'],
		['"a":b', 'no space after the closing quote', '3'],
		['a:"1".."2"', 'no space after the closing quote', '5'],
		[r'"a\\"b"', 'no space after the closing quote', '5'],
		['a"b', 'quote inside an unquoted term', '1'],
		['a"b c"', 'quote inside an unquoted term', '1'],
		['a:b"c"', 'quote inside an unquoted term', '3'],
		['a:1.."2"', 'quote inside an unquoted term', '5'],
		['--"a"', 'quote inside an unquoted term', '2'],
		['12:"a"', 'quote inside an unquoted term', '3'],
		[r'\"a', 'quote inside an unquoted term', '1'],
	] {
		assert parse_error(row[0]) == 'filterquery: ${row[1]} at byte ${row[2]}', row[0]
	}
}

fn test_field_names() {
	for row in [
		['a:b', 'field a<b>'],
		['Z9_.-:b', 'field Z9_.-<b>'],
		['a.b-c_d:e', 'field a.b-c_d<e>'],
		['a:b:c', 'field a<b:c>'],
		['a::', 'field a<:>'],
		['https://example.com', 'field https<//example.com>'],
		['"https://example.com"', 'quoted phrase <https://example.com>'],
		// Without a valid name before the colon the term is plain text.
		['12:30', 'text <12:30>'],
		['-12:30', '-text <12:30>'],
		[':a', 'text <:a>'],
		[':', 'text <:>'],
		['_a:b', 'text <_a:b>'],
		['.a:b', 'text <.a:b>'],
		['a@b:c', 'text <a@b:c>'],
		['a/b:c', 'text <a/b:c>'],
		['a :b', 'text <a>, text <:b>'],
	] {
		got := parsed(row[0])!
		assert got == row[1], row[0]
	}
	accent := rune(0xe9).str()
	got := parsed('a${accent}:b')!
	assert got == 'text <a${accent}:b>'
	for byte_code in 0x21 .. 0x7f {
		c := u8(byte_code)
		if c == `"` {
			continue
		}
		name := 'a' + c.ascii_str()
		allowed := c.is_alnum() || c == `_` || c == `.` || c == `-`
		want := if c == `:` {
			'field a<:b>'
		} else if allowed {
			'field ${name}<b>'
		} else {
			'text <${name}:b>'
		}
		shown := parsed(name + ':b')!
		assert shown == want, name
	}
	assert parse_error('status:') == 'filterquery: no value right after the colon at byte 0'
	assert parse_error('a -b: c') == 'filterquery: no value right after the colon at byte 3'
}

fn test_ranges() {
	for row in [
		['v:1.5..2.5', 'range v<1.5><2.5>'],
		['at:12:30..13:45', 'range at<12:30><13:45>'],
		['date:2026-01-01..2026-12-31', 'range date<2026-01-01><2026-12-31>'],
		['v:b..a', 'range v<b><a>'],
		['v:1.2.3', 'field v<1.2.3>'],
		['v:.', 'field v<.>'],
		// A range needs a field.
		['1..3', 'text <1..3>'],
		['..', 'text <..>'],
		['a...b', 'text <a...b>'],
		['v:"a..b..c"', 'quoted field v<a..b..c>'],
	] {
		got := parsed(row[0])!
		assert got == row[1], row[0]
	}
	for value in ['..', '...', '....', '1...3', '1..2..3', '..2..', '1....3', '1..2...', 'a...'] {
		want := 'filterquery: range needs one .. and a bound at byte 4'
		assert parse_error('x v:${value}') == want, value
		assert parse_error('x v:${value} y') == want, value
	}
}

fn test_places() {
	accent := rune(0xe9).str()
	wide := rune(0x3000).str()
	for row in [
		['  a  -b ', '2-3 a, 5-7 -b'],
		['from:alex "dark mode" -"x y"', '0-9 from:alex, 10-21 "dark mode", 22-28 -"x y"'],
		['a OR -p:1..3 OR b:"c d"', '0-1 a, 5-12 -p:1..3, 16-23 b:"c d"'],
		[r'"\"" b', r'0-4 "\"", 5-6 b'],
		['${accent} b', '0-2 ${accent}, 3-4 b'],
		['a${wide}"${accent}"${wide}b', '0-1 a, 4-8 "${accent}", 11-12 b'],
	] {
		query := parse(row[0])!
		assert places(row[0], query) == row[1]
	}
}

fn test_format() {
	wide := rune(0x3000).str()
	for row in [
		['  a \t b  ', 'a b'],
		['a${wide}OR${wide}b', 'a OR b'],
		['-a -"b  c" -d:e -f:"g h" -i:1..2', '-a -"b  c" -d:e -f:"g h" -i:1..2'],
		['p:1.. p:..2', 'p:1.. p:..2'],
		// Quotes stay even where they are not needed.
		['"a" b:"c"', '"a" b:"c"'],
		[r'"\"\\" a\b', r'"\"\\" a\b'],
		['"OR" -OR or', '"OR" -OR or'],
		['--a 12:30', '--a 12:30'],
	] {
		query := parse(row[0])!
		assert query.format() == row[1], row[0]
	}
}

fn format_one(term Term) string {
	query := Query{
		branches:   [Branch{ terms: [term] }]
		term_count: 1
	}
	return query.format()
}

fn test_format_adds_quotes_where_needed() {
	for row in [
		['a', 'a', '-a'],
		['a b', '"a b"', '-"a b"'],
		[' a', '" a"', '-" a"'],
		['a' + rune(0xa0).str(), '"a' + rune(0xa0).str() + '"', '-"a' + rune(0xa0).str() + '"'],
		['a"b', r'"a\"b"', r'-"a\"b"'],
		[r'a\b', r'a\b', r'-a\b'],
		[r'a \b', r'"a \\b"', r'-"a \\b"'],
		['a:b', '"a:b"', '-"a:b"'],
		['a:', '"a:"', '-"a:"'],
		['12:30', '12:30', '-12:30'],
		['1..2', '1..2', '-1..2'],
		// These two only need quotes without a - of their own.
		['-a', '"-a"', '--a'],
		['OR', '"OR"', '-OR'],
		['a OR b', '"a OR b"', '-"a OR b"'],
	] {
		plain := format_one(Term{ value: row[0] })
		negated := format_one(Term{ value: row[0], negated: true })
		assert plain == row[1] && negated == row[2], row[0]
		again := parse(plain)!
		assert again.term_count == 1 && again.branches[0].terms[0].value == row[0]
		phrase := format_one(Term{ kind: .phrase, value: row[0] })
		assert phrase.starts_with('"') && phrase.ends_with('"'), row[0]
	}
	for row in [
		['a', 'f:a'],
		['a b', 'f:"a b"'],
		['1..2', 'f:"1..2"'],
		['...', 'f:"..."'],
		['a"b', r'f:"a\"b"'],
		['a:b', 'f:a:b'],
		['-a', 'f:-a'],
		['OR', 'f:OR'],
	] {
		assert format_one(Term{ kind: .field, field: 'f', value: row[0] }) == row[1], row[0]
	}
}

// A term without a written form must not turn into other terms, so it becomes "", and parse
// refuses the whole text.
fn test_format_of_terms_that_cannot_be_written() {
	bounded := Term{
		kind:            .range
		field:           'f'
		range_start:     '1'
		range_end:       '2'
		has_range_start: true
		has_range_end:   true
	}
	assert format_one(bounded) == 'f:1..2'
	for bad in [
		Term{ ...bounded, range_end: '2 OR x' },
		Term{ ...bounded, range_start: '1 2' },
		Term{ ...bounded, range_start: '"1"' },
		Term{ ...bounded, range_end: '2..3' },
		Term{ ...bounded, range_end: '.2' },
		Term{ ...bounded, range_end: '' },
		Term{ ...bounded, range_end: 'x'.repeat(max_value_len + 1) },
		Term{ ...bounded, has_range_start: false },
		Term{ ...bounded, field: '' },
		Term{ ...bounded, field: 'f g' },
		Term{ ...bounded, value: 'x' },
		Term{ ...bounded, quoted: true },
		Term{ kind: .range, field: 'f' },
		Term{ kind: .field, field: 'f' },
		Term{ kind: .field, field: '1f', value: 'x' },
		Term{ kind: .field, field: 'a:b', value: 'x' },
		Term{ kind: .field, field: 'x OR f', value: 'x' },
		Term{ kind: .field, value: 'x' },
		Term{ kind: .text, field: 'f', value: 'x' },
		Term{ kind: .phrase, field: 'f', value: 'x' },
		Term{},
		Term{ value: 'a\nb' },
		Term{ value: [u8(0xc3)].bytestr() },
		Term{ value: 'x'.repeat(max_value_len + 1) },
	] {
		assert format_one(bad) == '""'
		good := Term{ value: 'a' }
		for terms in [[bad], [good, bad], [bad, good]] {
			query := Query{
				branches: [Branch{ terms: terms }]
			}
			assert parse_error(query.format()).contains('nothing between the quotes')
		}
	}
	empty := Branch{}
	filled := Branch{ terms: [Term{ value: 'a' }] }
	for branches in [[empty, filled], [filled, empty], [filled, empty, filled]] {
		query := Query{
			branches: branches
		}
		assert parse_error(query.format()).contains('OR needs a term')
	}
}

fn test_white_space_and_controls() {
	spaces := [0x09, 0x20, 0xa0, 0x1680, 0x2000, 0x2001, 0x2002, 0x2003, 0x2004, 0x2005, 0x2006,
		0x2007, 0x2008, 0x2009, 0x200a, 0x202f, 0x205f, 0x3000]
	assert spaces.len == 18
	for code in spaces {
		got := parsed('a' + rune(code).str() + 'b')!
		assert got == 'text <a>, text <b>', 'U+${code:04X}'
	}
	for code in [0x0a, 0x0b, 0x0c, 0x0d, 0x85, 0x2028, 0x2029] {
		for before in ['a', '"a', 'a:', ' "a b'] {
			want := 'filterquery: line break or control character at byte ${before.len}'
			assert parse_error(before + rune(code).str() + '"') == want, 'U+${code:04X}'
		}
	}
	for code in 0 .. 0xa0 {
		if (code < 0x20 && code != 0x09) || code >= 0x7f {
			want := 'filterquery: line break or control character at byte 1'
			assert parse_error('a' + rune(code).str()) == want, 'U+${code:04X}'
		}
	}
	for code in [0x21, 0x7e, 0xa1, 0x167f, 0x1681, 0x1fff, 0x200b, 0x2027, 0x202a, 0x202e, 0x2030,
		0x205e, 0x2060, 0x2fff, 0x3001, 0xfeff] {
		value := 'a' + rune(code).str() + 'b'
		got := parsed(value)!
		assert got == 'text <${value}>', 'U+${code:04X}'
	}
}

fn test_utf8() {
	for bytes in [
		[u8(0x80)], // stray continuation
		[u8(0xbf)],
		[u8(0xc2)], // truncated
		[u8(0xe2), 0x82],
		[u8(0xf0), 0x9f, 0x98],
		[u8(0xc2), 0x41], // not a continuation
		[u8(0xe2), 0x82, 0xc2],
		[u8(0xc0), 0xaf], // overlong
		[u8(0xc1), 0xbf],
		[u8(0xe0), 0x9f, 0xbf],
		[u8(0xf0), 0x8f, 0xbf, 0xbf],
		[u8(0xed), 0xa0, 0x80], // surrogates
		[u8(0xed), 0xbf, 0xbf],
		[u8(0xf4), 0x90, 0x80, 0x80], // above U+10FFFF
		[u8(0xf5), 0x80, 0x80, 0x80],
		[u8(0xff)],
	] {
		bad := bytes.bytestr()
		for input in ['a:' + bad, 'a:' + bad + ' b', '""' + bad] {
			assert parse_error(input) == 'filterquery: invalid UTF-8 at byte 2', bad.hex()
		}
	}
	for code in [0x7ff, 0x800, 0xd7ff, 0xe000, 0xffff, 0x10000, 0x10ffff] {
		value := rune(code).str()
		got := parsed('${value} "${value}" a:${value} a:${value}..${value}')!
		texts := 'text <${value}>, quoted phrase <${value}>'
		fields := 'field a<${value}>, range a<${value}><${value}>'
		assert got == '${texts}, ${fields}', 'U+${code:04X}'
	}
}

fn test_query_length() {
	word := 'x'.repeat(max_value_len - 1) + ' '
	full := word.repeat(max_query_len / max_value_len)
	assert full.len == max_query_len
	query := parse(full)!
	assert query.term_count == 16 && query.format() == full.trim_space()
	assert parse_error(full + ' ') == 'filterquery: query longer than 4096 bytes'
	assert parse_error(' '.repeat(max_query_len)) == ''
	assert parse_error(' '.repeat(max_query_len + 1)) == 'filterquery: query longer than 4096 bytes'
}

fn test_term_limit() {
	full := 'a '.repeat(max_terms)
	query := parse(full)!
	assert query.branches.len == 1 && query.term_count == max_terms
	assert parse_error(full + 'b') == 'filterquery: more than 64 terms at byte 128'
	// Terms count in all branches together, and OR is not one.
	half := 'a '.repeat(max_terms / 2)
	split := parse(half + 'OR ' + half)!
	assert split.branches.len == 2 && split.term_count == max_terms
	assert parse_error(half + 'OR ' + half + 'b') == 'filterquery: more than 64 terms at byte 131'
}

fn test_branch_limit() {
	most := 'a OR '.repeat(max_branches - 1)
	query := parse(most + 'b c')!
	assert query.branches.len == max_branches && query.term_count == max_branches + 1
	assert parse_error(most + 'b OR c') == 'filterquery: more than 16 branches at byte 77'
}

fn test_field_length() {
	name := 'n'.repeat(max_field_len)
	for input in [name + ':a', name + ':"a"', name + ':1..2', '-' + name + ':a'] {
		query := parse(input)!
		assert query.branches[0].terms[0].field == name
	}
	for input in ['n${name}:a', 'n${name}:"a"', 'n${name}:1..2'] {
		assert parse_error(input) == 'filterquery: field name longer than 64 bytes at byte 0'
		assert parse_error('-' + input) == 'filterquery: field name longer than 64 bytes at byte 1'
	}
	// Without a colon it is not a name.
	assert parse_error('n' + name) == ''
}

fn test_value_length() {
	value := 'v'.repeat(max_value_len)
	// Each escape counts as the one character it stands for.
	escaped := r'\"'.repeat(max_value_len)
	for input in [value, '"${value}"', 'a:${value}', 'a:"${value}"', '"${escaped}"', 'a:${value}..',
		'a:..${value}', 'a:${value}..${value}'] {
		got := parsed(input)!
		assert got != 'error'
	}
	for row in [
		['${value}v', '0'],
		['-${value}v', '1'],
		['"${value}v"', '0'],
		['a:${value}v', '2'],
		['a:"${value}v"', '2'],
		['"${escaped}v"', '0'],
		['a:${value}v..', '2'],
		['a:${value}v..1', '2'],
		['a:..${value}v', '4'],
		['a:1..${value}v', '5'],
	] {
		assert parse_error(row[0]) == 'filterquery: value longer than 256 bytes at byte ${row[1]}'
	}
}

// expected reads a query in another way than parse does: it cuts the input into words first and
// then takes each word apart with string functions. It knows only U+0020 as white space.
fn expected(input string) string {
	mut words := []string{}
	mut word := ''
	mut in_quotes := false
	mut escaped := false
	for c in input {
		if c == ` ` && !in_quotes {
			words << word
			word = ''
			continue
		}
		if c == `"` && !escaped {
			in_quotes = !in_quotes
		}
		escaped = in_quotes && c == `\\` && !escaped
		word += c.ascii_str()
	}
	words << word
	if in_quotes {
		return 'error'
	}
	mut terms := []string{}
	for item in words {
		if item != '' {
			term := expected_term(item)
			if term == 'error' {
				return 'error'
			}
			terms << term
		}
	}
	return terms.join(', ')
}

fn expected_term(word string) string {
	sign := if word.starts_with('-') { '-' } else { '' }
	body := word[sign.len..]
	before := body.all_before('"')
	if before != body {
		name := if before == '' { '' } else { before[..before.len - 1] }
		inner := body[before.len + 1..]
		if before != '' && !(before.ends_with(':') && is_name(name)) {
			return 'error'
		}
		if inner.len < 2 || !inner.ends_with('"') {
			return 'error'
		}
		mut parts := []string{}
		for part in inner[..inner.len - 1].split(r'\\') {
			if part.replace(r'\"', '').contains_any(r'"\') {
				return 'error'
			}
			parts << part.replace(r'\"', '"')
		}
		kind := if before == '' { 'phrase ' } else { 'field ' }
		return sign + 'quoted ' + kind + name + '<' + parts.join(r'\') + '>'
	}
	name := body.all_before(':')
	if name == body || !is_name(name) {
		return if body == '' { 'error' } else { '${sign}text <${body}>' }
	}
	value := body[name.len + 1..]
	bounds := value.split('..')
	if value == '' || value == '..' || value.contains('...') || bounds.len > 2 {
		return 'error'
	}
	if bounds.len == 2 {
		return '${sign}range ${name}<${bounds[0]}><${bounds[1]}>'
	}
	return '${sign}field ${name}<${value}>'
}

// is_name is enough for the characters of the next test.
fn is_name(name string) bool {
	return name.starts_with('a') && name.contains_only('a.-')
}

// Every input of up to six of these seven characters.
fn test_every_short_input() {
	mut inputs := ['']
	mut from := 0
	mut valid := 0
	for _ in 0 .. 6 {
		to := inputs.len
		for i in from .. to {
			for letter in ['a', '"', '\\', ':', '.', '-', ' '] {
				longer := inputs[i] + letter
				inputs << longer
			}
		}
		from = to
	}
	assert inputs.len == 137257
	for input in inputs {
		got := parsed(input)!
		assert got == expected(input), input
		if got != 'error' {
			valid++
		}
	}
	assert valid == 53069
}

// Every sequence of up to four of these pieces, with the result put together from the results for
// the pieces.
fn test_every_short_sequence() {
	pieces := [
		['a', 'text <a>'],
		['or', 'text <or>'],
		['-OR', '-text <OR>'],
		['"OR"', 'quoted phrase <OR>'],
		[r'-"b \"c\\"', r'-quoted phrase <b "c\>'],
		['f:v', 'field f<v>'],
		['-f:"v w"', '-quoted field f<v w>'],
		['f:1..3', 'range f<1><3>'],
		['-f:1..', '-range f<1><>'],
		['f:..3', 'range f<><3>'],
		['OR', '|'],
		['-', 'error'],
		['f:', 'error'],
	]
	separators := [' ', '\t', ' ' + rune(0x3000).str()]
	mut sequences := [[]int{}]
	mut from := 0
	mut valid := 0
	for _ in 0 .. 4 {
		to := sequences.len
		for i in from .. to {
			for piece in 0 .. pieces.len {
				mut longer := sequences[i].clone()
				longer << piece
				sequences << longer
			}
		}
		from = to
	}
	assert sequences.len == 30941
	for n, sequence in sequences {
		mut input := ''
		mut want := ''
		mut after_or := true
		mut failed := false
		for piece in sequence {
			result := pieces[piece][1]
			input += pieces[piece][0] + separators[n % separators.len]
			if result == '|' {
				failed = failed || after_or
				want += ' | '
			} else {
				failed = failed || result == 'error'
				joint := if after_or { '' } else { ', ' }
				want += joint + result
			}
			after_or = result == '|'
		}
		if failed || (after_or && sequence.len > 0) {
			want = 'error'
		} else {
			valid++
		}
		got := parsed(input)!
		assert got == want, input
	}
	assert valid == 13211
}
