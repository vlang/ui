module chips

import x.json2

const not_ready = 'chips: ChipInput must be created with new_input'
const bad_utf8 = 'chips: text must be valid UTF-8'
const bad_control = 'chips: text must not contain control characters or line separators'
const bad_bidi = 'chips: text must not contain bidi controls'
const too_long = 'chips: text must not exceed 1024 bytes'
const out_of_range = 'chips: index out of range'
const secret = 'TOP-SECRET'

fn snapshot(c ChipInput) string {
	s := c.state()
	return '${s.chips}|${s.draft}|${s.focused_index}'
}

fn new_field(config ChipConfig) ChipInput {
	return new_input(config) or { panic(err) }
}

// filled returns a field with the chips a, b and c, an empty draft and chip 1 focused.
fn filled(config ChipConfig) ChipInput {
	mut c := new_field(config)
	c.set_draft('a,b,c,') or { panic(err) }
	c.handle_key(.home) or { panic(err) }
	c.handle_key(.right) or { panic(err) }
	return c
}

fn press(mut c ChipInput, keys []ChipKey) {
	for key in keys {
		c.handle_key(key) or { panic(err) }
	}
}

fn reject_config(want string, config ChipConfig) {
	if _ := new_input(config) {
		assert false, 'accepted ${want}'
	} else {
		assert err.msg() == want
	}
}

fn reject_draft(mut c ChipInput, text string, want string) {
	before := snapshot(c)
	if _ := c.set_draft(text) {
		assert false, 'set_draft accepted bad text'
	} else {
		assert err.msg() == want
		assert !err.msg().contains(secret)
	}
	assert snapshot(c) == before
}

fn reject_paste(mut c ChipInput, text string, want string) {
	before := snapshot(c)
	if _ := c.paste(text) {
		assert false, 'paste accepted bad text'
	} else {
		assert err.msg() == want
		assert !err.msg().contains(secret)
	}
	assert snapshot(c) == before
}

fn reject_add(mut c ChipInput, text string, want string) {
	before := snapshot(c)
	if _ := c.add_chip(text) {
		assert false, 'add_chip accepted bad text'
	} else {
		assert err.msg() == want
		assert !err.msg().contains(secret)
	}
	assert snapshot(c) == before
}

fn reject_commit(mut c ChipInput, want string) {
	before := snapshot(c)
	if _ := c.commit_draft() {
		assert false, 'commit_draft accepted ${want}'
	} else {
		assert err.msg() == want
	}
	assert snapshot(c) == before
}

fn check_unusable(mut c ChipInput) {
	assert !c.is_initialized()
	assert c.len() == 0
	assert c.state().chips.len == 0 && c.state().draft == '' && c.state().focused_index == -1
	if _ := c.set_draft('a,') {
		assert false
	} else {
		assert err.msg() == not_ready
	}
	if _ := c.paste('a') {
		assert false
	} else {
		assert err.msg() == not_ready
	}
	if _ := c.commit_draft() {
		assert false
	} else {
		assert err.msg() == not_ready
	}
	if _ := c.add_chip('a') {
		assert false
	} else {
		assert err.msg() == not_ready
	}
	if _ := c.remove_at(0) {
		assert false
	} else {
		assert err.msg() == not_ready
	}
	mut moved := true
	c.move_chip(0, 0) or {
		assert err.msg() == not_ready
		moved = false
	}
	assert !moved
	if _ := c.handle_key(.backspace) {
		assert false
	} else {
		assert err.msg() == not_ready
	}
	if _ := c.clear() {
		assert false
	} else {
		assert err.msg() == not_ready
	}
	assert c.len() == 0 && c.state().focused_index == -1
}

fn test_readme_example() {
	mut field := new_input(duplicates: .reject, ascii_case_insensitive: true)!
	typed := field.set_draft('ann@example.com, Bob@example.com, car')!
	assert typed.added == ['ann@example.com', 'Bob@example.com'] && field.state().draft == ' car'
	pasted := field.paste('ol@example.com\ndan@example.com')!
	assert pasted.added == ['carol@example.com', 'dan@example.com'] && field.len() == 4
	if _ := field.add_chip('bob@EXAMPLE.com') {
		panic('a duplicate must be rejected')
	}
	field.handle_key(.backspace)! // The draft is empty, so chip 3 gets focus.
	removed := field.remove_at(1)!
	assert removed == 'Bob@example.com' && field.state().focused_index == 2
}

fn test_new_input_defaults() {
	mut c := new_input()!
	assert c.is_initialized()
	assert c.len() == 0
	assert c.state().focused_index == -1 && c.state().draft == ''
	assert c.config.max_chips == 64 && c.config.max_chip_len == 128
	assert c.config.delimiters == [u8(`,`), u8(`;`)]
	assert c.config.duplicates == .ignore
	assert c.config.backspace_highlights_first && c.config.trim_ascii_spaces
	assert !c.config.ascii_case_insensitive
	report := c.set_draft('a;b,c')!
	assert report.added == ['a', 'b'] && c.state().draft == 'c'
}

fn test_config_bounds() {
	reject_config('chips: max_chips must be 1 to 256', max_chips: 0)
	reject_config('chips: max_chips must be 1 to 256', max_chips: max_chips_limit + 1)
	reject_config('chips: max_chip_len must be 1 to 256', max_chip_len: 0)
	reject_config('chips: max_chip_len must be 1 to 256', max_chip_len: max_chip_len_limit + 1)
	assert new_field(max_chips: 1).config.max_chips == 1
	assert new_field(max_chips: max_chips_limit).config.max_chips == 256
	assert new_field(max_chip_len: 1).config.max_chip_len == 1
	assert new_field(max_chip_len: max_chip_len_limit).config.max_chip_len == 256
	for number in [3, 42, -1] {
		reject_config('chips: unknown duplicate policy',
			duplicates: unsafe { DuplicatePolicy(number) }
		)
	}
}

fn test_delimiter_rules() {
	mut sixteen := []u8{}
	for b in 0 .. 16 {
		sixteen << u8(0x61 + b)
	}
	assert new_field(delimiters: sixteen).config.delimiters == sixteen
	mut seventeen := sixteen.clone()
	seventeen << u8(`z`)
	reject_config('chips: at most 16 delimiters', ChipConfig{ delimiters: seventeen })
	for bad in [u8(0x00), 0x09, 0x0a, 0x1f, 0x7f, 0x80, 0xff] {
		reject_config('chips: delimiters must be printable ASCII', ChipConfig{
			delimiters: [
				u8(`,`),
				bad,
			]
		})
	}
	reject_config('chips: delimiters must be distinct', ChipConfig{
		delimiters: [
			u8(`,`),
			u8(`;`),
			u8(`,`),
		]
	})
	assert new_field(delimiters: [u8(0x20), 0x7e]).config.delimiters == [u8(0x20), 0x7e]
	// The field keeps its own copy of the delimiters.
	mut mine := [u8(`|`)]
	mut c := new_field(delimiters: mine)
	mine[0] = u8(`,`)
	report := c.set_draft('a,b|c')!
	assert report.added == ['a,b'] && c.state().draft == 'c'
	// A space delimiter suits keyword fields.
	mut words := new_field(delimiters: [u8(` `)])
	spaced := words.set_draft('rust  v go')!
	assert spaced.added == ['rust', 'v'] && spaced.skipped_empty == 1 && words.state().draft == 'go'
}

fn test_zero_value_fails_closed() {
	mut zero := ChipInput{}
	check_unusable(mut zero)
}

fn test_json_decoding_cannot_fill_in_a_field() {
	mut decoded := json2.decode[ChipInput]('{"initialized":true,"chips":["a","b"],"draft":"x","focused_index":0,"config":{"max_chips":5}}')!
	check_unusable(mut decoded)
}

fn test_unknown_key_changes_nothing() {
	mut c := filled()
	before := snapshot(c)
	for number in [8, 42, -1] {
		if _ := c.handle_key(unsafe { ChipKey(number) }) {
			assert false
		} else {
			assert err.msg() == 'chips: unknown key'
		}
		assert snapshot(c) == before
	}
}

fn test_text_validation() {
	mut c := new_field()
	c.set_draft('x')!
	bad_bytes := [[u8(0xc2)], [u8(0xe2), 0x82], [u8(0xf0), 0x9f, 0x98], [u8(0x80)], [u8(0xbf)],
		[u8(0xc0), 0xaf], [u8(0xc1), 0xbf], [u8(0xe0), 0x80, 0xaf], [u8(0xf0), 0x80, 0x80, 0xaf],
		[u8(0xed), 0xa0, 0x80], [u8(0xed), 0xbf, 0xbf], [u8(0xf4), 0x90, 0x80, 0x80],
		[u8(0xf5), 0x80, 0x80, 0x80], [u8(0xfe)], [u8(0xff)], [u8(0xe2), 0x28, 0xa1]]
	for bytes in bad_bytes {
		bad := bytes.bytestr()
		for text in [bad, secret + bad, bad + secret] {
			reject_draft(mut c, text, bad_utf8)
			reject_paste(mut c, text, bad_utf8)
			reject_add(mut c, text, bad_utf8)
		}
	}
	mut controls := []string{}
	for b in 0 .. 0x20 {
		controls << [u8(b)].bytestr()
	}
	controls << '\x7f'
	for code in [0x80, 0x85, 0x9f, 0x2028, 0x2029] {
		controls << rune(code).str()
	}
	for bad in controls {
		reject_draft(mut c, secret + bad, bad_control)
		reject_add(mut c, secret + bad, bad_control)
		if bad !in ['\n', '\r', '\t'] {
			reject_paste(mut c, secret + bad, bad_control)
		}
	}
	bidi := [0x061c, 0x200e, 0x200f, 0x202a, 0x202b, 0x202c, 0x202d, 0x202e, 0x2066, 0x2067, 0x2068,
		0x2069]
	assert bidi.len == 12
	for code in bidi {
		bad := secret + rune(code).str()
		reject_draft(mut c, bad, bad_bidi)
		reject_paste(mut c, bad, bad_bidi)
		reject_add(mut c, bad, bad_bidi)
	}
	assert c.len() == 0 && c.state().draft == 'x'
	// Neighbors of the rejected ranges are ordinary text.
	for code in [0x7e, 0xa0, 0xa1, 0x061b, 0x061d, 0x200d, 0x2010, 0x2027, 0x202f, 0x2065, 0x206a,
		0xd7ff, 0xe000, 0xfffd, 0x10ffff] {
		text := 'k' + rune(code).str()
		mut ok := new_field(duplicates: .allow)
		ok.set_draft(text)!
		assert ok.state().draft == text
		chip := ok.add_chip(text)!
		assert chip
		pasted := ok.paste(text)!
		assert pasted.added == [text + text]
	}
	// One line of each width at the very end of the text.
	mut wide := new_field()
	wide.set_draft('a\xc3\xa9\xe2\x82\xac\xf0\x9f\x98\x80')!
	assert wide.state().draft.len == 10 && wide.state().draft.runes().len == 4
}

fn test_paste_allows_line_breaks_and_tabs_only_as_separators() {
	mut c := new_field()
	report := c.paste('a\nb\rc\td')!
	assert report.added == ['a', 'b', 'c', 'd'] && report.skipped_empty == 0
	reject_draft(mut c, 'e\nf', bad_control)
	reject_add(mut c, 'e\tf', bad_control)
	assert c.state().draft == ''
}

fn test_paste_takes_crlf_as_one_line_break() {
	mut c := new_field()
	lines := c.paste('a\r\nb\r\n')!
	assert lines.added == ['a', 'b'] && lines.skipped_empty == 0
	blank := c.paste('c\r\n\r\nd')!
	assert blank.added == ['c', 'd'] && blank.skipped_empty == 1
	// Any other pair of separators has an empty part between them.
	for pair in ['\n\r', '\r\r', '\n\n', '\t\t', ',\r\n'] {
		c.clear()!
		other := c.paste('e' + pair + 'f')!
		assert other.added == ['e', 'f'] && other.skipped_empty == 1
	}
	c.set_draft('g')!
	draft := c.paste('\r\nh')!
	assert draft.added == ['g', 'h'] && draft.skipped_empty == 0
}

fn test_set_draft_splits_at_delimiters() {
	mut c := new_field()
	plain := c.set_draft('abc')!
	assert plain.added.len == 0 && plain.skipped_empty == 0 && plain.skipped_duplicates == 0
	assert c.state().draft == 'abc' && c.len() == 0
	report := c.set_draft('a,,b; c ,')!
	assert report.added == ['a', 'b', 'c'] && report.skipped_empty == 1
	assert c.state().draft == ''
	lone := c.set_draft(',')!
	assert lone.added.len == 0 && lone.skipped_empty == 1
	blank := c.set_draft('  ;d')!
	assert blank.skipped_empty == 1 && c.state().draft == 'd'
	tail := c.set_draft('e, f g ')!
	assert tail.added == ['e'] && c.state().draft == ' f g '
	assert c.state().chips == ['a', 'b', 'c', 'e']
	// Typing clears the focus of a chip.
	c.set_draft('')!
	press(mut c, [.left])
	assert c.state().focused_index == 3
	c.set_draft('x')!
	assert c.state().focused_index == -1
}

fn test_paste_commits_everything() {
	mut c := new_field()
	c.set_draft('ca')!
	report := c.paste('r, dan;\n emu ')!
	assert report.added == ['car', 'dan', 'emu'] && report.skipped_empty == 1
	assert c.state().draft == ''
	trailing := c.paste('fay,')!
	assert trailing.added == ['fay'] && trailing.skipped_empty == 0
	spaces := c.paste('gus,  ')!
	assert spaces.added == ['gus'] && spaces.skipped_empty == 1
	empty := c.paste('')!
	assert empty.added.len == 0 && empty.skipped_empty == 0
	assert c.state().chips == ['car', 'dan', 'emu', 'fay', 'gus']
	press(mut c, [.left])
	c.paste('hal')!
	assert c.state().focused_index == -1
}

fn test_commit_draft() {
	mut c := new_field()
	c.set_draft('  ann  ')!
	report := c.commit_draft()!
	assert report.added == ['ann'] && c.state().draft == ''
	nothing := c.commit_draft()!
	assert nothing.added.len == 0 && nothing.skipped_empty == 0
	c.set_draft('   ')!
	blank := c.commit_draft()!
	assert blank.added.len == 0 && blank.skipped_empty == 1 && c.state().draft == ''
	c.set_draft('bob')!
	entered := c.handle_key(.enter)!
	assert entered.added == ['bob'] && c.state().chips == ['ann', 'bob']
}

fn test_without_trimming() {
	mut c := new_field(trim_ascii_spaces: false)
	report := c.set_draft(' a , b,')!
	assert report.added == [' a ', ' b']
	spaces := c.add_chip('  ')!
	assert spaces
	c.set_draft('   ')!
	blank := c.commit_draft()!
	assert blank.added == ['   ']
	reject_add(mut c, '', 'chips: a chip must not be empty')
	assert c.state().chips == [' a ', ' b', '  ', '   ']
}

fn test_duplicate_policies() {
	mut ignore := new_field()
	first := ignore.set_draft('ann,Ann,ann,')!
	assert first.added == ['ann', 'Ann'] && first.skipped_duplicates == 1
	ignore.set_draft('ann')!
	skipped := ignore.commit_draft()!
	assert skipped.added.len == 0 && skipped.skipped_duplicates == 1
	assert ignore.state().draft == ''
	trimmed := ignore.add_chip(' ann ')!
	assert !trimmed
	assert ignore.state().chips == ['ann', 'Ann']

	mut folded := new_field(ascii_case_insensitive: true)
	report := folded.paste('Ann\nANN\nann\n\xc3\x84nn\n\xc3\xa4NN')!
	assert report.added == ['Ann', '\xc3\x84nn', '\xc3\xa4NN'] && report.skipped_duplicates == 2
	assert folded.state().chips == report.added

	mut reject := new_field(duplicates: .reject, ascii_case_insensitive: true)
	reject.set_draft('Ann,bob,')!
	reject.set_draft('cat')!
	reject_draft(mut reject, 'dan,ANN,emu', 'chips: duplicate chip')
	reject_paste(mut reject, '\nBOB', 'chips: duplicate chip')
	reject_paste(mut reject, 'x,catx', 'chips: duplicate chip')
	reject_add(mut reject, 'bob', 'chips: duplicate chip')
	reject.set_draft('ann')!
	reject_commit(mut reject, 'chips: duplicate chip')
	assert reject.state().chips == ['Ann', 'bob'] && reject.state().draft == 'ann'

	mut allow := new_field(duplicates: .allow, ascii_case_insensitive: true)
	again := allow.paste('a,a,A')!
	assert again.added == ['a', 'a', 'A'] && again.skipped_duplicates == 0
	added := allow.add_chip('a')!
	assert added && allow.len() == 4
}

fn test_chip_count_limit() {
	mut c := new_field(max_chips: 3)
	c.set_draft('a,b,')!
	c.set_draft('dra')!
	reject_paste(mut c, 'ft,c,d', 'chips: at most 3 chips')
	reject_draft(mut c, 'c,d,e', 'chips: at most 3 chips')
	assert c.state().chips == ['a', 'b'] && c.state().draft == 'dra'
	third := c.add_chip('c')!
	assert third
	reject_add(mut c, 'd', 'chips: at most 3 chips')
	reject_commit(mut c, 'chips: at most 3 chips')
	// Duplicates and empty parts do not count against the limit.
	skipped := c.set_draft('a,,b,')!
	assert skipped.skipped_duplicates == 2 && skipped.skipped_empty == 1
	assert c.len() == 3

	mut most := new_field(max_chips: max_chips_limit, duplicates: .allow)
	mut text := []string{}
	for _ in 0 .. max_chips_limit {
		text << 'x'
	}
	full := most.paste(text.join(','))!
	assert full.added.len == 256 && most.len() == 256
	reject_add(mut most, 'x', 'chips: at most 256 chips')
}

fn test_chip_length_limit() {
	mut c := new_field(max_chip_len: 4)
	report := c.set_draft('abcd,  efgh  ,')!
	assert report.added == ['abcd', 'efgh']
	reject_draft(mut c, 'ijk,abcde,', 'chips: a chip must not exceed 4 bytes')
	reject_paste(mut c, 'ijk\nabcde', 'chips: a chip must not exceed 4 bytes')
	reject_add(mut c, 'abcde', 'chips: a chip must not exceed 4 bytes')
	four := c.add_chip('\xc3\xa9\xc3\xa9')!
	assert four
	reject_add(mut c, '\xc3\xa9\xc3\xa9a', 'chips: a chip must not exceed 4 bytes')
	c.set_draft('abcde')!
	reject_commit(mut c, 'chips: a chip must not exceed 4 bytes')
	mut longest := new_field(max_chip_len: max_chip_len_limit)
	at_limit := longest.add_chip('y'.repeat(256))!
	assert at_limit
	reject_add(mut longest, 'z'.repeat(257), 'chips: a chip must not exceed 256 bytes')
}

fn test_text_length_limit() {
	mut c := new_field(max_chip_len: 256)
	c.set_draft('d'.repeat(max_draft_len))!
	assert c.state().draft.len == 1024
	reject_draft(mut c, 'd'.repeat(max_draft_len + 1), too_long)
	reject_add(mut c, 'd'.repeat(max_draft_len + 1), too_long)
	reject_paste(mut c, 'd'.repeat(max_draft_len + 1), too_long)
	c.set_draft('ab')!
	reject_paste(mut c, ',' + 'p,'.repeat(511), 'chips: draft and pasted text must not exceed 1024 bytes')
	report := c.paste(',' + 'p,'.repeat(510) + 'p')!
	assert report.added == ['ab', 'p'] && report.skipped_duplicates == 510
}

fn test_add_chip() {
	mut c := filled()
	c.handle_key(.end)!
	c.set_draft('dr')!
	added := c.add_chip(' new ')!
	assert added && c.state().chips == ['a', 'b', 'c', 'new'] && c.state().draft == 'dr'
	again := c.add_chip('a')!
	assert !again
	reject_add(mut c, 'x,y', 'chips: a chip must not contain a delimiter')
	reject_add(mut c, 'x;', 'chips: a chip must not contain a delimiter')
	reject_add(mut c, '', 'chips: a chip must not be empty')
	reject_add(mut c, ' \t ', bad_control)
	reject_add(mut c, '   ', 'chips: a chip must not be empty')
	c.set_draft('')!
	press(mut c, [.left])
	assert c.state().focused_index == 3
	last := c.add_chip('z')!
	assert last && c.state().focused_index == -1
}

fn test_backspace_highlights_then_deletes() {
	mut c := new_field()
	c.set_draft('a,b,c,')!
	c.set_draft('x')!
	press(mut c, [.backspace])
	assert c.state().focused_index == -1 && c.len() == 3
	c.set_draft('')!
	press(mut c, [.backspace])
	assert c.state().focused_index == 2 && c.len() == 3
	press(mut c, [.backspace])
	assert c.state().chips == ['a', 'b'] && c.state().focused_index == 1
	press(mut c, [.left, .backspace])
	assert c.state().chips == ['b'] && c.state().focused_index == 0
	press(mut c, [.backspace])
	assert c.len() == 0 && c.state().focused_index == -1
	press(mut c, [.backspace])
	assert c.len() == 0 && c.state().focused_index == -1
}

fn test_backspace_deletes_at_once() {
	mut c := new_field(backspace_highlights_first: false)
	c.set_draft('a,b,c,')!
	press(mut c, [.backspace])
	assert c.state().chips == ['a', 'b'] && c.state().focused_index == -1
	c.set_draft('q')!
	press(mut c, [.backspace])
	assert c.len() == 2
	c.set_draft('')!
	press(mut c, [.left, .backspace])
	assert c.state().chips == ['a'] && c.state().focused_index == 0
}

fn test_delete_key() {
	mut c := filled()
	press(mut c, [.delete])
	assert c.state().chips == ['a', 'c'] && c.state().focused_index == 1
	press(mut c, [.delete])
	assert c.state().chips == ['a'] && c.state().focused_index == -1
	press(mut c, [.delete])
	assert c.state().chips == ['a']
	press(mut c, [.home, .delete])
	assert c.len() == 0 && c.state().focused_index == -1
}

fn test_navigation_keys() {
	mut c := new_field()
	c.set_draft('a,b,c,')!
	press(mut c, [.right])
	assert c.state().focused_index == -1
	press(mut c, [.left])
	assert c.state().focused_index == 2
	press(mut c, [.left, .left, .left])
	assert c.state().focused_index == 0
	press(mut c, [.right])
	assert c.state().focused_index == 1
	press(mut c, [.right, .right])
	assert c.state().focused_index == -1
	press(mut c, [.home])
	assert c.state().focused_index == 0
	press(mut c, [.right, .home])
	assert c.state().focused_index == 0
	press(mut c, [.end])
	assert c.state().focused_index == -1
	press(mut c, [.left, .escape])
	assert c.state().focused_index == -1 && c.len() == 3
	press(mut c, [.left])
	entered := c.handle_key(.enter)!
	assert entered.added.len == 0 && c.state().focused_index == -1 && c.len() == 3
	c.set_draft('typing')!
	press(mut c, [.left, .home])
	assert c.state().focused_index == -1
	press(mut c, [.escape, .end])
	assert c.state().draft == 'typing' && c.len() == 3
	mut empty := new_field()
	press(mut empty, [.left, .home, .right, .backspace, .delete])
	assert empty.state().focused_index == -1
}

fn test_remove_at() {
	mut c := filled()
	for bad in [-1, 3, 100] {
		if _ := c.remove_at(bad) {
			assert false
		} else {
			assert err.msg() == out_of_range
		}
	}
	r1 := c.remove_at(2)!
	assert r1 == 'c' && c.state().focused_index == 1
	c.set_draft('c,d,')!
	press(mut c, [.left])
	r2 := c.remove_at(0)!
	assert r2 == 'a' && c.state().chips == ['b', 'c', 'd'] && c.state().focused_index == 2
	r3 := c.remove_at(2)!
	assert r3 == 'd' && c.state().focused_index == -1
	press(mut c, [.home])
	r4 := c.remove_at(0)!
	assert r4 == 'b' && c.state().chips == ['c'] && c.state().focused_index == 0
}

fn test_move_chip() {
	mut c := new_field()
	c.set_draft('a,b,c,d,')!
	for pair in [[-1, 0], [0, -1], [4, 0], [0, 4]] {
		before := snapshot(c)
		mut moved := true
		c.move_chip(pair[0], pair[1]) or {
			assert err.msg() == out_of_range
			moved = false
		}
		assert !moved && snapshot(c) == before
	}
	press(mut c, [.home, .right])
	c.move_chip(1, 3)!
	assert c.state().chips == ['a', 'c', 'd', 'b'] && c.state().focused_index == 3
	c.move_chip(0, 2)!
	assert c.state().chips == ['c', 'd', 'a', 'b'] && c.state().focused_index == 3
	c.move_chip(3, 0)!
	assert c.state().chips == ['b', 'c', 'd', 'a'] && c.state().focused_index == 0
	c.move_chip(2, 1)!
	assert c.state().chips == ['b', 'd', 'c', 'a'] && c.state().focused_index == 0
	press(mut c, [.right])
	c.move_chip(0, 3)!
	assert c.state().chips == ['d', 'c', 'a', 'b'] && c.state().focused_index == 0
	c.move_chip(3, 1)!
	assert c.state().chips == ['d', 'b', 'c', 'a'] && c.state().focused_index == 0
	c.move_chip(2, 2)!
	assert c.state().chips == ['d', 'b', 'c', 'a'] && c.state().focused_index == 0
	press(mut c, [.end])
	c.move_chip(0, 1)!
	assert c.state().focused_index == -1
}

fn test_clear() {
	mut c := filled()
	three := c.clear()!
	assert three == 3 && c.len() == 0 && c.state().focused_index == -1
	c.set_draft('a,b')!
	one := c.clear()!
	assert one == 1 && c.state().draft == ''
	none_left := c.clear()!
	assert none_left == 0
}

fn test_copies_are_independent() {
	base := filled()
	want := snapshot(base)
	assert want == "['a', 'b', 'c']||1"
	mut c1 := base
	c1.set_draft('d1,e')!
	mut c2 := base
	c2.paste('d2\ne')!
	mut c3 := base
	c3.set_draft('d3')!
	mut c4 := base
	c4.commit_draft()!
	mut c5 := base
	c5.add_chip('d5')!
	mut c6 := base
	c6.remove_at(0)!
	mut c7 := base
	c7.move_chip(0, 2)!
	mut c8 := base
	c8.handle_key(.backspace)!
	mut c9 := base
	c9.handle_key(.delete)!
	mut c10 := base
	c10.clear()!
	assert snapshot(base) == want
	assert c1.state().chips == ['a', 'b', 'c', 'd1'] && c6.state().chips == ['b', 'c']
	assert c2.state().chips == ['a', 'b', 'c', 'd2', 'e'] && c5.state().chips == ['a', 'b', 'c',
		'd5']
	assert c3.state().draft == 'd3' && c4.len() == 3 && c9.state().chips == ['a', 'c']
	assert c10.len() == 0 && c3.state().focused_index == -1
	assert c7.state().chips == ['b', 'c', 'a'] && c8.state().chips == ['a', 'c']
	// Changing a returned copy changes nothing inside.
	s := base.state()
	mut listed := unsafe { s.chips }
	listed[0] = 'changed'
	mut report := c2.paste('f,g')!
	report.added[0] = 'changed'
	assert snapshot(base) == want
	assert c2.state().chips == ['a', 'b', 'c', 'd2', 'e', 'f', 'g']
}

// The rest checks ChipInput against a model written from the README, step by step.

struct Model {
mut:
	chips []string
	draft string
	focus int = -1
}

struct Outcome {
mut:
	chips   []string
	added   []string
	dups    int
	empties int
}

struct Rng {
mut:
	state u64
}

fn (mut r Rng) below(n int) int {
	r.state = r.state * 6364136223846793005 + 1442695040888963407
	return int((r.state >> 33) % u64(n))
}

fn (mut r Rng) text(alphabet string, longest int) string {
	mut out := []u8{}
	// V 0.5.2 evaluates a range bound on every pass, which would draw extra numbers.
	count := r.below(longest + 1)
	for _ in 0 .. count {
		out << alphabet[r.below(alphabet.len)]
	}
	return out.bytestr()
}

fn lower(s string) string {
	mut out := []u8{}
	for b in s {
		out << if b >= `A` && b <= `Z` { b + 32 } else { b }
	}
	return out.bytestr()
}

fn strip(s string) string {
	mut i := 0
	mut j := s.len
	for i < j && s[i] == ` ` {
		i++
	}
	for j > i && s[j - 1] == ` ` {
		j--
	}
	return s[i..j]
}

fn split_on(text string, seps []u8) []string {
	mut out := []string{}
	mut cur := []u8{}
	for i, b in text {
		if b == `\n` && i > 0 && text[i - 1] == `\r` {
			continue // The \r before it already ended the part.
		}
		if b in seps {
			out << cur.bytestr()
			cur = []u8{}
		} else {
			cur << b
		}
	}
	out << cur.bytestr()
	return out
}

// model_add commits parts in order. A final empty last part is what was not typed yet.
fn model_add(cfg ChipConfig, held []string, parts []string, final bool) ?Outcome {
	mut o := Outcome{
		chips: held.clone()
	}
	for n, raw in parts {
		v := if cfg.trim_ascii_spaces { strip(raw) } else { raw }
		if v.len == 0 {
			if !(final && n == parts.len - 1 && raw.len == 0) {
				o.empties++
			}
			continue
		}
		if v.len > cfg.max_chip_len {
			return none
		}
		mut dup := false
		for have in o.chips {
			if have == v || (cfg.ascii_case_insensitive && lower(have) == lower(v)) {
				dup = true
			}
		}
		if dup && cfg.duplicates == .reject {
			return none
		}
		if dup && cfg.duplicates == .ignore {
			o.dups++
			continue
		}
		if o.chips.len == cfg.max_chips {
			return none
		}
		o.chips << v
		o.added << v
	}
	return o
}

// model_chip is add_chip: one non-empty chip without a delimiter, keeping the draft.
fn model_chip(cfg ChipConfig, held []string, text string) ?Outcome {
	if text == '' || (cfg.trim_ascii_spaces && strip(text) == '') {
		return none
	}
	for b in text {
		if b in cfg.delimiters {
			return none
		}
	}
	return model_add(cfg, held, [text], false)
}

fn model_press(mut m Model, cfg ChipConfig, key ChipKey) ?Outcome {
	f := m.focus
	n := m.chips.len
	match key {
		.enter {
			if f >= 0 {
				m.focus = -1
			} else {
				o := model_add(cfg, m.chips, [m.draft], true)?
				m.chips = o.chips
				m.draft = ''
				return o
			}
		}
		.backspace {
			if f >= 0 {
				m.chips.delete(f)
				m.focus = if m.chips.len == 0 {
					-1
				} else if f == 0 {
					0
				} else {
					f - 1
				}
			} else if m.draft == '' && n > 0 {
				if cfg.backspace_highlights_first {
					m.focus = n - 1
				} else {
					m.chips.delete(n - 1)
				}
			}
		}
		.delete {
			if f >= 0 {
				m.chips.delete(f)
				if f >= m.chips.len {
					m.focus = -1
				}
			}
		}
		.left {
			if f >= 0 {
				m.focus = if f > 0 { f - 1 } else { 0 }
			} else if m.draft == '' && n > 0 {
				m.focus = n - 1
			}
		}
		.right {
			if f >= 0 {
				m.focus = if f + 1 < n { f + 1 } else { -1 }
			}
		}
		.home {
			if n > 0 && (f >= 0 || m.draft == '') {
				m.focus = 0
			}
		}
		.end, .escape {
			m.focus = -1
		}
	}
	return Outcome{}
}

fn same_report(got CommitReport, want Outcome) bool {
	return got.added == want.added && got.skipped_duplicates == want.dups
		&& got.skipped_empty == want.empties
}

fn test_random_steps_match_a_model() {
	configs := [
		ChipConfig{},
		ChipConfig{
			max_chips:    4
			max_chip_len: 3
			duplicates:   .reject
		},
		ChipConfig{
			max_chips:                  5
			duplicates:                 .allow
			backspace_highlights_first: false
		},
		ChipConfig{
			max_chips:              6
			max_chip_len:           2
			delimiters:             [u8(` `), u8(`,`)]
			ascii_case_insensitive: true
		},
		ChipConfig{
			max_chips:         3
			trim_ascii_spaces: false
			duplicates:        .reject
		},
		ChipConfig{
			max_chips:              8
			delimiters:             [u8(`;`)]
			ascii_case_insensitive: true
			duplicates:             .reject
			trim_ascii_spaces:      false
		},
	]
	mut rng := Rng{
		state: 20261207
	}
	mut steps := 0
	for config in configs {
		mut c := new_field(config)
		cfg := c.config
		mut m := Model{}
		for _ in 0 .. 2500 {
			op := rng.below(9)
			match op {
				0 {
					text := rng.text('aAb ,;', 6)
					parts := split_on(text, cfg.delimiters)
					if want := model_add(cfg, m.chips, parts[..parts.len - 1], false) {
						got := c.set_draft(text) or { panic(err) }
						assert same_report(got, want)
						m.chips = want.chips
						m.draft = parts.last()
						m.focus = -1
					} else {
						if _ := c.set_draft(text) {
							assert false, 'step ${steps} should fail'
						}
					}
				}
				1 {
					text := rng.text('aAb ,;\n\r\t', 7)
					mut seps := cfg.delimiters.clone()
					seps << [u8(`\n`), u8(`\r`), u8(`\t`)]
					if want := model_add(cfg, m.chips, split_on(m.draft + text, seps), true) {
						got := c.paste(text) or { panic(err) }
						assert same_report(got, want)
						m.chips = want.chips
						m.draft = ''
						m.focus = -1
					} else {
						if _ := c.paste(text) {
							assert false, 'step ${steps} should fail'
						}
					}
				}
				2 {
					if want := model_add(cfg, m.chips, [m.draft], true) {
						got := c.commit_draft() or { panic(err) }
						assert same_report(got, want)
						m.chips = want.chips
						m.draft = ''
						m.focus = -1
					} else {
						if _ := c.commit_draft() {
							assert false, 'step ${steps} should fail'
						}
					}
				}
				3 {
					text := rng.text('aAb ,', 3)
					if o := model_chip(cfg, m.chips, text) {
						got := c.add_chip(text) or { panic(err) }
						assert got == (o.added.len == 1)
						m.chips = o.chips
						m.focus = -1
					} else {
						if _ := c.add_chip(text) {
							assert false, 'step ${steps} should fail'
						}
					}
				}
				4 {
					i := rng.below(m.chips.len + 2) - 1
					if i >= 0 && i < m.chips.len {
						got := c.remove_at(i) or { panic(err) }
						assert got == m.chips[i]
						m.chips.delete(i)
						if m.focus > i {
							m.focus--
						} else if m.focus == i && i >= m.chips.len {
							m.focus = -1
						}
					} else {
						if _ := c.remove_at(i) {
							assert false, 'step ${steps} should fail'
						}
					}
				}
				5 {
					from := rng.below(m.chips.len + 1)
					to := rng.below(m.chips.len + 1)
					if from < m.chips.len && to < m.chips.len {
						c.move_chip(from, to) or { panic(err) }
						mut ids := []int{len: m.chips.len, init: index}
						moved := m.chips[from]
						m.chips.delete(from)
						m.chips.insert(to, moved)
						ids.delete(from)
						ids.insert(to, from)
						if m.focus >= 0 {
							m.focus = ids.index(m.focus)
						}
					} else {
						mut moved := true
						c.move_chip(from, to) or { moved = false }
						assert !moved
					}
				}
				6 {
					if rng.below(10) == 0 {
						count := c.clear() or { panic(err) }
						assert count == m.chips.len
						m = Model{}
					}
				}
				else {
					key := unsafe { ChipKey(rng.below(8)) }
					if want := model_press(mut m, cfg, key) {
						got := c.handle_key(key) or { panic(err) }
						assert same_report(got, want)
					} else {
						if _ := c.handle_key(key) {
							assert false, 'step ${steps} should fail'
						}
					}
				}
			}
			s := c.state()
			assert s.chips == m.chips
			assert s.draft == m.draft
			assert s.focused_index == m.focus
			assert c.len() == m.chips.len
			steps++
		}
	}
	assert steps == 15000
}
