module mentions

import x.json2

const not_constructed = 'mentions: construct the matcher with new_matcher'
const bad_caret = 'mentions: caret must be inside the text'
const split_caret = 'mentions: caret must not split a character'
const bad_sigil = 'mentions: sigil must be ASCII punctuation'
const bad_query_len = 'mentions: max_query_len must be from 1 to 128'
const bad_rule_count = 'mentions: 1 to 16 rules are required'
const text_too_long = 'mentions: text must not be longer than 16384 bytes'
const text_not_utf8 = 'mentions: text must be valid UTF-8'
const text_has_controls = 'mentions: text must not contain control characters'
const result_too_long = 'mentions: the text would be longer than 16384 bytes'
const too_many_tokens = 'mentions: the text has more than 512 tokens'
const bad_replacement_len = 'mentions: replacement must have 1 to 256 bytes'
const replacement_not_utf8 = 'mentions: replacement must be valid UTF-8'
const replacement_not_one_line = 'mentions: replacement must be one line without control characters'

const punctuation = '!"#$%&\'()*+,-./:;<=>?@[\\]^_`{|}~'

// words has one-word queries, and / only at the start of a line.
fn words() !Matcher {
	return new_matcher([
		TriggerRule{ sigil: `@` },
		TriggerRule{ sigil: `#` },
		TriggerRule{ sigil: `/`, start_of_line_only: true },
	])!
}

// names is the same with spaces allowed after @.
fn names() !Matcher {
	return new_matcher([
		TriggerRule{ sigil: `@`, allow_spaces: true },
		TriggerRule{ sigil: `#` },
		TriggerRule{ sigil: `/`, start_of_line_only: true },
	])!
}

// detected shows the trigger at the caret as '3 @al', its offset and text, or as '-' for none.
fn detected(m Matcher, text string, caret int) !string {
	trigger := m.detect(text, caret)!
	if !trigger.active {
		assert trigger == ActiveTrigger{}
		return '-'
	}
	assert trigger.replace_end == caret
	assert text[trigger.replace_start] == trigger.sigil
	assert text[trigger.replace_start + 1..trigger.replace_end] == trigger.query
	return '${trigger.replace_start} ${trigger.sigil.ascii_str()}${trigger.query}'
}

// detected_at takes the caret from the | in marked.
fn detected_at(m Matcher, marked string) !string {
	caret := marked.index_u8(`|`)
	return detected(m, marked[..caret] + marked[caret + 1..], caret)!
}

// accepted returns the result with a | at the caret, and '-' when nothing was applied.
fn accepted(m Matcher, marked string, replacement string, append_space bool) !string {
	caret := marked.index_u8(`|`)
	text := marked[..caret] + marked[caret + 1..]
	result := m.accept(text, caret, replacement, append_space)!
	if !result.applied {
		assert result.text == text && result.caret == caret
		return '-'
	}
	return result.text[..result.caret] + '|' + result.text[result.caret..]
}

// extracted shows tokens as '3-6 @al', separated by commas.
fn extracted(m Matcher, text string) !string {
	tokens := m.extract_all(text)!
	mut parts := []string{}
	for token in tokens {
		assert token.query != '' && text[token.start] == token.sigil
		assert text[token.start + 1..token.end] == token.query
		parts << '${token.start}-${token.end} ${token.sigil.ascii_str()}${token.query}'
	}
	return parts.join(', ')
}

fn rules_error(rules []TriggerRule) string {
	new_matcher(rules) or { return err.msg() }
	return ''
}

fn detect_error(m Matcher, text string, caret int) string {
	m.detect(text, caret) or { return err.msg() }
	return ''
}

fn accept_error(m Matcher, text string, caret int, replacement string, append_space bool) string {
	m.accept(text, caret, replacement, append_space) or { return err.msg() }
	return ''
}

fn extract_error(m Matcher, text string) string {
	m.extract_all(text) or { return err.msg() }
	return ''
}

fn malformed() []string {
	mut list := []string{}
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
		list << bytes.bytestr()
	}
	return list
}

fn test_readme_example() {
	matcher := new_matcher([
		TriggerRule{ sigil: `@`, allow_spaces: true },
		TriggerRule{ sigil: `/`, start_of_line_only: true },
	])!
	text := 'ask @Jane D'
	trigger := matcher.detect(text, text.len)!
	assert trigger.query == 'Jane D'
	result := matcher.accept(text, text.len, '@jane.doe', true)!
	assert result.text == 'ask @jane.doe ' && result.caret == result.text.len
	tokens := matcher.extract_all('/ask @jane.doe for help')!
	queries := tokens.map(it.query)
	assert queries == ['ask', 'jane.doe']
}

fn test_detect() {
	m := words()!
	for row in [
		['|', '-'],
		['@|', '0 @'],
		['|@', '-'],
		['hi @|', '3 @'],
		['hi |@', '-'],
		['hi @al|', '3 @al'],
		['hi @a|l', '3 @a'],
		['hi @al |', '-'],
		['hi @al there|', '-'],
		['hi @al #v|', '7 #v'],
		['hi @al| #v', '3 @al'],
		['hi #|', '3 #'],
		['hi @al@b|', '3 @al@b'],
		['hi @@|', '3 @@'],
		['hi @al#v|', '3 @al#v'],
		['hi @al/b,c.|', '3 @al/b,c.'],
		['hi !al|', '-'],
		['one\ntwo @al|', '8 @al'],
		['one @al\n|', '-'],
		['one @al\ntwo|', '-'],
		['one @al\r\ntwo|', '-'],
		['one @al\r|\ntwo', '-'],
		['one @al|\r\ntwo', '4 @al'],
		['one @al\ttwo|', '-'],
		['one\t@al|', '4 @al'],
		['one\r@al|', '4 @al'],
	] {
		got := detected_at(m, row[0])!
		assert got == row[1], row[0]
	}
}

fn test_no_trigger_inside_a_word() {
	m := words()!
	for marked in ['user@|', 'user@example|', 'user@example.com|', 'mail user@example.com|', 'a/b|',
		'foo#1|', '(@x|', '[@x|', '"@x|', '-@x|', '_@x|', '1@x|', 'http://x|', 'x:/y|'] {
		got := detected_at(m, marked)!
		assert got == '-', marked
		tokens := extracted(m, marked.replace('|', ''))!
		assert tokens == '', marked
	}
	// The letter and the emoji before the sigil take two and four bytes.
	for code in [0xe9, 0x1f600] {
		text := rune(code).str() + '@x'
		got := detected(m, text, text.len)!
		tokens := extracted(m, text)!
		assert got == '-' && tokens == ''
	}
}

fn test_start_of_line() {
	m := words()!
	for row in [
		['/|', '0 /'],
		['/help|', '0 /help'],
		[' /help|', '-'],
		['go /help|', '-'],
		['go\n/help|', '3 /help'],
		['go\n\n/help|', '4 /help'],
		['go\r\n/help|', '4 /help'],
		['go\r/help|', '-'],
		['go\n /help|', '-'],
		['go\t/help|', '-'],
		['/help me|', '-'],
		['/help @al|', '6 @al'],
		['/usr/bin|', '0 /usr/bin'],
	] {
		got := detected_at(m, row[0])!
		assert got == row[1], row[0]
	}
	got := extracted(m, '/a /b\n/c\r\n/d\r/e\n /f')!
	assert got == '0-2 /a, 6-8 /c, 10-12 /d'
}

fn test_spaces_in_a_query() {
	m := names()!
	for row in [
		['hi @Jane Doe|', '3 @Jane Doe'],
		['hi @Jane |', '3 @Jane '],
		['hi @Jane van Dyke|', '3 @Jane van Dyke'],
		['hi @Jane  Doe|', '3 @Jane  Doe'],
		['hi @ Jane|', '3 @ Jane'],
		['hi @Jane #tag|', '9 #tag'],
		['hi @Jane #|', '9 #'],
		['hi @Jane @Joe|', '9 @Joe'],
		['hi @Jane a@b|', '3 @Jane a@b'],
		['hi @Jane /x|', '3 @Jane /x'],
		// # allows no space, so the caret has left it but not the @ before it.
		['hi @Jane #tag x|', '3 @Jane #tag x'],
		['hi #tag Doe|', '-'],
		['hi @Jane\nDoe|', '-'],
		['hi @Jane\rDoe|', '-'],
		['hi @Jane\tDoe|', '-'],
		['@Jane\nhi @Joe Doe|', '9 @Joe Doe'],
	] {
		got := detected_at(m, row[0])!
		assert got == row[1], row[0]
	}
	got := extracted(m, 'hi @Jane Doe #tag')!
	assert got == '3-8 @Jane, 13-17 #tag'
}

fn test_white_space_code_points() {
	// A text may contain these. The other three are control characters, which are rejected.
	spaces := [0x09, 0x0a, 0x0d, 0x20, 0xa0, 0x1680, 0x2000, 0x2001, 0x2002, 0x2003, 0x2004, 0x2005,
		0x2006, 0x2007, 0x2008, 0x2009, 0x200a, 0x2028, 0x2029, 0x202f, 0x205f, 0x3000]
	mut count := 0
	for code in 0 .. 0x110000 {
		if is_white_space(u32(code)) {
			count++
		}
	}
	assert count == 25 && spaces.len == 22
	assert is_white_space(0x0b) && is_white_space(0x0c) && is_white_space(0x85)

	one_word := words()!
	spaced := names()!
	for code in spaces {
		space := rune(code).str()
		at := 1 + space.len
		before := 'a' + space + '@b'
		started := detected(one_word, before, before.len)!
		assert started == '${at} @b', 'U+${code:04X}'
		after := '@b' + space + 'c'
		ended := detected(one_word, after, after.len)!
		assert ended == '-', 'U+${code:04X}'
		kept := detected(spaced, after, after.len)!
		want_kept := if code == 0x20 { '0 @b c' } else { '-' }
		assert kept == want_kept, 'U+${code:04X}'
		line := 'a' + space + '/b'
		command := detected(one_word, line, line.len)!
		want_command := if code == 0x0a { '2 /b' } else { '-' }
		assert command == want_command, 'U+${code:04X}'
		tokens := extracted(one_word, '@b' + space + '#c')!
		assert tokens == '0-2 @b, ${at + 1}-${at + 3} #c', 'U+${code:04X}'
	}
}

fn test_neighbors_are_not_white_space() {
	m := words()!
	for code in [0x21, 0x7e, 0xa1, 0x167f, 0x1681, 0x1fff, 0x200b, 0x2027, 0x202a, 0x202e, 0x2030,
		0x205e, 0x2060, 0x2fff, 0x3001] {
		letter := rune(code).str()
		before := 'a ' + letter + '@b'
		started := detected(m, before, before.len)!
		assert started == '-', 'U+${code:04X}'
		after := '@b' + letter + 'c'
		kept := detected(m, after, after.len)!
		assert kept == '0 ' + after, 'U+${code:04X}'
		tokens := extracted(m, after)!
		assert tokens == '0-${after.len} ' + after, 'U+${code:04X}'
	}
}

fn test_query_length() {
	e_acute := rune(0xe9).str()
	for limit in [1, 2, 64, max_query_len] {
		rule := TriggerRule{ sigil: `@`, allow_spaces: true, max_query_len: limit }
		m := new_matcher([rule])!
		longest := '@' + 'a'.repeat(limit)
		got := detected(m, 'x ' + longest, longest.len + 2)!
		assert got == '2 ' + longest
		tokens := extracted(m, longest)!
		assert tokens == '0-${longest.len} ' + longest
		longer := longest + 'a'
		too_long := detected(m, longer, longer.len)!
		assert too_long == '-'
		// The text goes on after a token that is left out.
		skipped := extracted(m, longer + ' @b')!
		assert skipped == '${longer.len + 1}-${longer.len + 3} @b'
	}
	// The default is 64, and lengths count bytes: this letter takes two.
	m := words()!
	longest := '@' + e_acute.repeat(32)
	got := detected(m, longest, longest.len)!
	assert got == '0 ' + longest
	longer := longest + 'a'
	too_long := detected(m, longer, longer.len)!
	tokens := extracted(m, longer)!
	assert too_long == '-' && tokens == ''
}

fn test_a_query_that_is_too_long_does_not_hide_an_earlier_trigger() {
	m := new_matcher([
		TriggerRule{ sigil: `@`, allow_spaces: true },
		TriggerRule{ sigil: `#`, max_query_len: 1 },
	])!
	fits := detected_at(m, '@a #b|')!
	too_long := detected_at(m, '@a #bc|')!
	assert fits == '3 #b' && too_long == '0 @a #bc'
}

fn test_caret() {
	m := words()!
	text := '@' + rune(0xe9).str() + rune(0x20ac).str() + rune(0x1f600).str()
	assert text.len == 10
	for caret in -1 .. text.len + 2 {
		want := if caret < 0 || caret > text.len {
			bad_caret
		} else if caret in [0, 1, 3, 6, 10] {
			''
		} else {
			split_caret
		}
		detecting := detect_error(m, text, caret)
		accepting := accept_error(m, text, caret, '@x', true)
		assert detecting == want && accepting == want, 'caret ${caret}'
	}
	assert detect_error(m, '', 0) == '' && detect_error(m, '', 1) == bad_caret
	assert detect_error(m, text, max_int) == bad_caret && detect_error(m, text, min_int) == bad_caret
	got := detected(m, text, 6)!
	assert got == '0 ' + text[..6]
}

fn test_accept() {
	m := words()!
	nbsp := rune(0xa0).str()
	for row in [
		['hi @al|', 'hi @alice|', 'hi @alice |'],
		['@|', '@alice|', '@alice |'],
		['hi @al| there', 'hi @alice| there', 'hi @alice |there'],
		['hi @al|  there', 'hi @alice|  there', 'hi @alice | there'],
		['hi @al|ice', 'hi @alice|ice', 'hi @alice |ice'],
		['hi @al|, bye', 'hi @alice|, bye', 'hi @alice |, bye'],
		['hi @al|\nbye', 'hi @alice|\nbye', 'hi @alice |\nbye'],
		['hi @al|\tbye', 'hi @alice|\tbye', 'hi @alice |\tbye'],
		['hi @al|' + nbsp, 'hi @alice|' + nbsp, 'hi @alice |' + nbsp],
		['#b @al| #c', '#b @alice| #c', '#b @alice |#c'],
		['hi|', '-', '-'],
		['hi @al |', '-', '-'],
		['user@example|', '-', '-'],
		['|', '-', '-'],
	] {
		plain := accepted(m, row[0], '@alice', false)!
		spaced := accepted(m, row[0], '@alice', true)!
		assert plain == row[1] && spaced == row[2], row[0]
	}
}

fn test_replacement_is_used_as_it_is() {
	m := names()!
	emoji := rune(0x1f600).str()
	for replacement in ['Jane', '[@Jane Doe](user:7)', ' ', '@', emoji, rune(0xa0).str(),
		'x'.repeat(max_replacement_len)] {
		got := accepted(m, 'hi @Jane D|.', replacement, false)!
		assert got == 'hi ' + replacement + '|.'
		spaced := accepted(m, 'hi @Jane D|.', replacement, true)!
		assert spaced == 'hi ' + replacement + ' |.'
	}
}

fn test_rejected_replacements() {
	m := words()!
	// The second text has no active trigger, and the replacement is checked all the same.
	for text in ['@a', 'a'] {
		caret := text.len
		assert accept_error(m, text, caret, '', true) == bad_replacement_len
		too_long := 'x'.repeat(max_replacement_len + 1)
		assert accept_error(m, text, caret, too_long, true) == bad_replacement_len
		for code in 0 .. 0xa0 {
			if code < 0x20 || code >= 0x7f {
				got := accept_error(m, text, caret, 'x' + rune(code).str(), true)
				assert got == replacement_not_one_line, 'U+${code:04X}'
			}
		}
		for code in [0x2028, 0x2029] {
			got := accept_error(m, text, caret, rune(code).str() + 'x', true)
			assert got == replacement_not_one_line, 'U+${code:04X}'
		}
		for bytes in malformed() {
			got := accept_error(m, text, caret, 'x' + bytes, true)
			assert got == replacement_not_utf8, bytes.hex()
		}
	}
}

fn test_text_length() {
	m := words()!
	full := 'x'.repeat(max_text_len - 3) + ' @a'
	assert full.len == max_text_len
	got := detected(m, full, full.len)!
	tokens := extracted(m, full)!
	assert got == '${max_text_len - 2} @a' && tokens == '${max_text_len - 2}-${max_text_len} @a'
	longer := full + 'b'
	assert detect_error(m, longer, 0) == text_too_long
	assert accept_error(m, longer, 0, '@b', false) == text_too_long
	assert extract_error(m, longer) == text_too_long

	// The result has the same limit, with the inserted space included.
	same := m.accept(full, full.len, '@b', false)!
	assert same.applied && same.text.len == max_text_len && same.caret == max_text_len
	assert accept_error(m, full, full.len, '@b', true) == result_too_long
	assert accept_error(m, full, full.len, '@bc', false) == result_too_long
	spaced := full[1..] + ' '
	kept := m.accept(spaced, spaced.len - 1, '@b', true)!
	assert kept.applied && kept.text.len == max_text_len && kept.caret == max_text_len
	unchanged := m.accept(full, 1, '@long', true)!
	assert !unchanged.applied && unchanged.text == full && unchanged.caret == 1
}

fn test_rejected_texts() {
	m := words()!
	for code in 0 .. 0xa0 {
		if code < 0x20 || code >= 0x7f {
			want := if code in [0x09, 0x0a, 0x0d] { '' } else { text_has_controls }
			text := 'x' + rune(code).str()
			detecting := detect_error(m, text, 0)
			accepting := accept_error(m, text, 0, '@x', false)
			extracting := extract_error(m, text)
			assert detecting == want && accepting == want && extracting == want, 'U+${code:04X}'
		}
	}
	for bytes in malformed() {
		for text in [bytes, 'x' + bytes, 'x' + bytes + ' @a'] {
			detecting := detect_error(m, text, 0)
			accepting := accept_error(m, text, 0, '@x', false)
			extracting := extract_error(m, text)
			assert detecting == text_not_utf8 && accepting == text_not_utf8, bytes.hex()
			assert extracting == text_not_utf8, bytes.hex()
		}
	}
	for code in [0x7ff, 0x800, 0xd7ff, 0xe000, 0xffff, 0x10000, 0x10ffff] {
		text := '@' + rune(code).str()
		got := detected(m, text, text.len)!
		assert got == '0 ' + text, 'U+${code:04X}'
	}
}

fn test_extract_all() {
	m := words()!
	for row in [
		['', ''],
		['plain text', ''],
		['@al', '0-3 @al'],
		['@al #v @al', '0-3 @al, 4-6 #v, 7-10 @al'],
		['  @al  #v  ', '2-5 @al, 7-9 #v'],
		['@ # / @', ''],
		['@\n/\n#v', '4-6 #v'],
		['@@', '0-2 @@'],
		['@al#v', '0-5 @al#v'],
		// Punctuation stays in the token, because names may contain it.
		['hi @al, see #v.', '3-7 @al,, 12-15 #v.'],
		['/ask @al about a@b.c\n/done', '0-4 /ask, 5-8 @al, 21-26 /done'],
	] {
		got := extracted(m, row[0])!
		assert got == row[1], row[0]
	}
}

fn test_token_limit() {
	m := words()!
	full := '@a '.repeat(max_tokens)
	tokens := m.extract_all(full)!
	assert tokens.len == max_tokens && tokens.last().end == full.len - 1
	// Only tokens count.
	ignored := m.extract_all(full + '@ a@b /x')!
	assert ignored.len == max_tokens
	assert extract_error(m, full + '#b') == too_many_tokens
}

// expected_trigger works out detect from its definition, for the rules of the next test.
fn expected_trigger(text string, caret int) string {
	for pos := caret - 1; pos >= 0; pos-- {
		before := text[..pos]
		query := text[pos + 1..caret]
		line_start := before == '' || before.ends_with('\n')
		word_start := line_start || before.ends_with(' ')
		one_line := !query.contains('\n')
		one_word := one_line && !query.contains(' ')
		found := match text[pos] {
			`@` { word_start && one_line && query.len <= 3 }
			`#` { word_start && one_word && query.len <= 1 }
			`/` { line_start && one_word && query.len <= 2 }
			else { false }
		}
		if found {
			return '${pos} ' + text[pos..caret]
		}
	}
	return '-'
}

fn expected_tokens(text string) string {
	mut parts := []string{}
	mut start := 0
	for word in text.replace('\n', ' ').split(' ') {
		line_start := start == 0 || text[start - 1] == `\n`
		size := word.len - 1
		if size > 0 && ((word[0] == `@` && size <= 3) || (word[0] == `#` && size <= 1)
			|| (word[0] == `/` && size <= 2 && line_start)) {
			parts << '${start}-${start + word.len} ${word}'
		}
		start += word.len + 1
	}
	return parts.join(', ')
}

// short_texts returns every text of up to five of these six characters.
fn short_texts() []string {
	mut texts := ['']
	mut from := 0
	for _ in 0 .. 5 {
		to := texts.len
		for i in from .. to {
			for letter in ['a', '@', '#', '/', ' ', '\n'] {
				longer := texts[i] + letter
				texts << longer
			}
		}
		from = to
	}
	return texts
}

fn test_every_short_text() {
	m := new_matcher([
		TriggerRule{ sigil: `@`, allow_spaces: true, max_query_len: 3 },
		TriggerRule{ sigil: `#`, max_query_len: 1 },
		TriggerRule{ sigil: `/`, start_of_line_only: true, max_query_len: 2 },
	])!
	texts := short_texts()
	assert texts.len == 9331
	for text in texts {
		tokens := extracted(m, text)!
		assert tokens == expected_tokens(text), text
		for caret in 0 .. text.len + 1 {
			want := expected_trigger(text, caret)
			got := detected(m, text, caret)!
			assert got == want, '${text} at ${caret}'
			result := m.accept(text, caret, 'X', true)!
			assert result.applied == (want != '-')
			if result.applied {
				start := want.all_before(' ').int()
				rest := text[caret..]
				after := if rest.starts_with(' ') { rest[1..] } else { rest }
				assert result.text == text[..start] + 'X ' + after, '${text} at ${caret}'
				assert result.caret == start + 2
			}
		}
	}
}

fn test_sigils() {
	assert punctuation.len == 32
	for code in 0 .. 256 {
		sigil := u8(code)
		got := rules_error([TriggerRule{ sigil: sigil }])
		want := if punctuation.index_u8(sigil) >= 0 { '' } else { bad_sigil }
		assert got == want, 'byte ${code}'
	}
	assert rules_error([TriggerRule{}]) == bad_sigil
}

fn test_rejected_rules() {
	for limit in [min_int, -1, 0, max_query_len + 1, max_int] {
		good := TriggerRule{ sigil: `@` }
		bad := TriggerRule{ sigil: `#`, max_query_len: limit }
		assert rules_error([bad]) == bad_query_len && rules_error([good, bad]) == bad_query_len
	}
	// Two rules for one sigil are refused even when they differ otherwise or are not adjacent.
	first := TriggerRule{ sigil: `/` }
	second := TriggerRule{ sigil: `/`, start_of_line_only: true }
	other := TriggerRule{ sigil: `@` }
	assert rules_error([first, second]) == 'mentions: each rule needs its own sigil'
	assert rules_error([first, other, second]) == 'mentions: each rule needs its own sigil'
	assert rules_error([first, other]) == ''
}

fn test_rule_limit() {
	mut rules := []TriggerRule{}
	assert rules_error(rules) == bad_rule_count
	for sigil in punctuation[..max_rules].bytes() {
		rules << TriggerRule{ sigil: sigil }
	}
	m := new_matcher(rules)!
	assert m.rule_count() == max_rules
	for rule in rules {
		text := rule.sigil.ascii_str() + 'a'
		got := detected(m, text, text.len)!
		assert got == '0 ' + text
	}
	rules << TriggerRule{ sigil: `~` }
	assert rules_error(rules) == bad_rule_count
}

fn test_the_matcher_keeps_its_own_rules() {
	mut rules := [TriggerRule{ sigil: `@` }]
	m := new_matcher(rules)!
	rules[0] = TriggerRule{ sigil: `#` }
	got := extracted(m, '@a #b')!
	assert got == '0-2 @a' && m.rule_count() == 1
}

fn check_fails_closed(m Matcher) {
	for text in ['', '@a'] {
		detecting := detect_error(m, text, text.len)
		accepting := accept_error(m, text, text.len, '@x', true)
		extracting := extract_error(m, text)
		assert detecting == not_constructed && accepting == not_constructed
		assert extracting == not_constructed
	}
	assert m.rule_count() == 0
}

fn test_zero_value_fails_closed() {
	check_fails_closed(Matcher{})
}

fn test_json_decoding_cannot_fill_in_a_matcher() {
	rules := '[{"sigil":64,"start_of_line_only":false,"allow_spaces":false,"max_query_len":64}]'
	decoded := json2.decode[Matcher]('{"initialized":true,"rules":${rules}}')!
	check_fails_closed(decoded)
}
