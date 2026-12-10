module mask

import x.json2

const not_constructed = 'mask: construct the mask with new_mask'
const bad_raw = 'mask: raw does not fit the slots'
const bad_display_pos = 'mask: display position is outside the display'
const phone = '(###) ###-####'

// Layout is a pattern with its slot offsets and empty display written out by hand, so the
// tests do not take them from the code under test.
struct Layout {
	pattern string
	empty   string
	slots   []int
	raw     string // Fills every slot.
}

const layouts = [
	Layout{ pattern: phone, empty: '(___) ___-____', slots: [1, 2, 3, 6, 7, 8, 10, 11, 12, 13], raw: '5551234567' },
	Layout{ pattern: 'A#A #A#', empty: '___ ___', slots: [0, 1, 2, 4, 5, 6], raw: 'K1a0B1' },
	Layout{ pattern: '+1 (###) ##', empty: '+1 (___) __', slots: [4, 5, 6, 9, 10], raw: '11121' },
	Layout{ pattern: '##-1##', empty: '__-1__', slots: [0, 1, 4, 5], raw: '1111' },
	Layout{ pattern: '#1#', empty: '_1_', slots: [0, 2], raw: '11' },
	Layout{ pattern: 'hh:hh', empty: '__:__', slots: [0, 1, 3, 4], raw: 'aF09' },
	Layout{ pattern: '[\\##%]', empty: '[#_%]', slots: [2], raw: '7' },
	Layout{ pattern: '**', empty: '__', slots: [0, 1], raw: 'z9' },
]!

// shown_for is what a mask with this layout shows for raw.
fn (l Layout) shown_for(raw string, show_placeholder bool) string {
	mut text := l.empty.bytes()
	for i in 0 .. raw.len {
		text[l.slots[i]] = raw[i]
	}
	if show_placeholder {
		return text.bytestr()
	}
	return if raw == '' { '' } else { text[..l.slots[raw.len - 1] + 1].bytestr() }
}

// slots_before counts the filled slots before a display offset.
fn slots_before(slots []int, filled int, pos int) int {
	return slots[..filled].filter(it < pos).len
}

// show writes a state as its display with ^ at the caret, then raw.
fn show(s MaskState) string {
	return s.display[..s.caret] + '^' + s.display[s.caret..] + '|' + s.raw
}

// insert_at inserts text at the ^ in marked, which must otherwise be what raw shows.
fn insert_at(m Mask, raw string, marked string, text string) !string {
	caret := marked.index('^') or { return error('no caret in ${marked}') }
	before := m.edit_insert(raw, 0, '')!
	if before.raw != raw || before.display != marked.replace('^', '') {
		return error('${raw} shows ${before.display}')
	}
	after := m.edit_insert(raw, caret, text)!
	return show(after)
}

// delete_at deletes at the ^ in marked, or the part between < and >.
fn delete_at(m Mask, raw string, marked string, backward bool) !string {
	before := m.edit_insert(raw, 0, '')!
	if before.display != marked.replace('^', '').replace('<', '').replace('>', '') {
		return error('${raw} shows ${before.display}')
	}
	mut start := marked.index('^') or { -1 }
	mut end := start
	if start < 0 {
		start = marked.index('<') or { return error('no caret in ${marked}') }
		// The < before it is not part of the display.
		stop := marked.index('>') or { return error('no end in ${marked}') }
		end = stop - 1
	}
	after := m.edit_delete(raw, start, end, backward)!
	return show(after)
}

// The *_error helpers return the message of a rejected call, or '' when it passed.
fn new_error(pattern string, cfg MaskConfig) string {
	new_mask(pattern, cfg) or { return err.msg() }
	return ''
}

fn format_error(m Mask, text string) string {
	m.format(text) or { return err.msg() }
	return ''
}

fn unmask_error(m Mask, text string) string {
	m.unmask(text) or { return err.msg() }
	return ''
}

fn insert_error(m Mask, raw string, caret int, text string) string {
	m.edit_insert(raw, caret, text) or { return err.msg() }
	return ''
}

fn delete_error(m Mask, raw string, start int, end int) string {
	m.edit_delete(raw, start, end, true) or { return err.msg() }
	return ''
}

fn to_slot_error(m Mask, raw string, pos int) string {
	m.display_to_slot(raw, pos) or { return err.msg() }
	return ''
}

fn to_display_error(m Mask, raw string, pos int) string {
	m.slot_to_display(raw, pos) or { return err.msg() }
	return ''
}

fn check_unusable(m Mask) {
	assert m.slot_count() == 0
	assert m.max_display_len() == 0
	assert format_error(m, '') == not_constructed
	assert unmask_error(m, '') == not_constructed
	assert insert_error(m, '', 0, '1') == not_constructed
	assert delete_error(m, '', 0, 0) == not_constructed
	assert to_slot_error(m, '', 0) == not_constructed
	assert to_display_error(m, '', 0) == not_constructed
}

fn test_zero_value_fails_closed() {
	check_unusable(Mask{})
}

fn test_json_decoding_cannot_fill_in_a_mask() {
	decoded := json2.decode[Mask]('{"initialized":true,"tokens":[{"kind":1,"shown":95}],"slots":[0],"cfg":{"show_placeholder":true}}')!
	check_unusable(decoded)
}

fn test_readme_example() {
	m := new_mask('(###) ###-####')!
	pasted := m.format('555.123.4567')!
	assert pasted.display == '(555) 123-4567' && pasted.raw == '5551234567' && pasted.complete
	cut := m.edit_delete(pasted.raw, 6, 6, true)!
	assert cut.display == '(551) 234-567' && cut.caret == 3
	typed := m.edit_insert(cut.raw, cut.caret, '9')!
	assert typed.display == '(559) 123-4567' && typed.caret == 6
}

fn test_pattern_errors() {
	assert new_error('', MaskConfig{}) == 'mask: pattern must have 1 to 256 bytes'
	for bad in ['#\x1f', '#\n', '\x7f#', '#\\\x7f', '#é', '\\é#'] {
		assert new_error(bad, MaskConfig{}) == 'mask: pattern must be printable ASCII'
	}
	for bad in ['-', ' ', '\\#', '\\A\\*\\h', '\\\\', 'a?|@'] {
		assert new_error(bad, MaskConfig{}) == 'mask: pattern must have 1 to 128 slots'
	}
	for bad in ['\\', '#\\', '#\\\\\\'] {
		assert new_error(bad, MaskConfig{}) == 'mask: pattern must not end in an unescaped backslash'
	}
	assert new_error('# ~', MaskConfig{}) == ''
	assert new_error('#', MaskConfig{ uppercase: true, lowercase: true }) == 'mask: uppercase and lowercase exclude each other'
}

fn test_pattern_limits() {
	digits := '7'.repeat(128)
	most := new_mask('#'.repeat(128))!
	full := most.format(digits + '7')!
	assert most.slot_count() == 128 && full.raw == digits && full.complete
	assert new_error('#'.repeat(129), MaskConfig{}) == 'mask: pattern must have 1 to 128 slots'
	longest := new_mask('#-'.repeat(128))!
	assert longest.slot_count() == 128 && longest.max_display_len() == 256
	assert new_error('#-'.repeat(128) + '-', MaskConfig{}) == 'mask: pattern must have 1 to 256 bytes'
}

fn test_placeholder_rules() {
	printable := 'mask: placeholder must be printable ASCII'
	for bad in [u8(0), 0x1f, 0x7f, 0x80, 0xff] {
		assert new_error('#', MaskConfig{ placeholder: bad }) == printable
		assert new_error('#', MaskConfig{ placeholder: bad, show_placeholder: true }) == printable
	}
	// Space, ! and ~ are the edges of the range; - is also the literal and x a letter.
	for good in [u8(0x20), 0x21, 0x7e, 0x2d, 0x78] {
		m := new_mask('#-#', placeholder: good, show_placeholder: true)!
		s := m.format('1')!
		assert s.display == '1-' + good.ascii_str()
		read := m.unmask(s.display)!
		assert read == '1'
	}

	// A placeholder that fits a slot is ambiguous only when it is shown.
	taken := 'mask: placeholder must not fit a slot of the pattern'
	assert new_error('A-#', MaskConfig{ placeholder: u8(`0`), show_placeholder: true }) == taken
	assert new_error('#-h', MaskConfig{ placeholder: u8(`f`), show_placeholder: true }) == taken
	assert new_error('A-#', MaskConfig{ placeholder: u8(`0`) }) == ''
	assert new_error('#-h', MaskConfig{ placeholder: u8(`g`), show_placeholder: true }) == ''
}

fn check_slot_class(pattern string, accepted string) ! {
	m := new_mask(pattern)!
	for code in 0x20 .. 0x7f {
		typed := u8(code).ascii_str()
		s := m.format(typed)!
		expected := if accepted.contains(typed) { typed } else { '' }
		assert s.raw == expected && s.display == expected
		assert s.complete == (expected != '')
	}
}

fn test_slot_classes() {
	digits := '0123456789'
	letters := 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz'
	check_slot_class('#', digits)!
	check_slot_class('A', letters)!
	check_slot_class('*', digits + letters)!
	check_slot_class('h', digits + 'ABCDEFabcdef')!

	// No class takes `_`, the default placeholder, or a byte outside ASCII.
	for kind in [TokenKind.digit, .letter, .alnum, .hex] {
		assert !kind.fits(`_`)
		for code in 0x80 .. 0x100 {
			assert !kind.fits(u8(code))
		}
	}
}

fn test_escaped_literals() {
	for c in [
		['\\##', '7', '#7^|7'],
		['\\A-A', 'b', 'A-b^|b'],
		['\\*\\h\\\\*', 'q', '*h\\q^|q'],
		['\\-\\ #', '3', '- 3^|3'],
	] {
		m := new_mask(c[0])!
		s := m.format(c[1])!
		assert show(s) == c[2]
	}
}

fn test_format_without_placeholders() {
	for c in [
		['(###) ###-####', '', '^|'],
		['(###) ###-####', '(', '^|'],
		['(###) ###-####', '5', '(5^|5'],
		['(###) ###-####', '555', '(555^|555'],
		['(###) ###-####', '(555) ', '(555^|555'],
		['(###) ###-####', '5551', '(555) 1^|5551'],
		['(###) ###-####', '555.123.4567', '(555) 123-4567^|5551234567'],
		['(###) ###-####', '(555) 123-4567', '(555) 123-4567^|5551234567'],
		['(###) ###-####', 'tel: 555 é 123 🙂 4567 ext 89', '(555) 123-4567^|5551234567'],
		['A#A #A#', 'k1a-0b1', 'k1a 0b1^|k1a0b1'],
		['A#A #A#', '11K22', 'K2^|K2'],
		['##:##%', '1234', '12:34^|1234'],
	] {
		m := new_mask(c[0])!
		s := m.format(c[1])!
		assert show(s) == c[2]
		assert s.filled == s.raw.len && s.total == m.slot_count()
		assert s.complete == (s.filled == s.total)
		raw := m.unmask(c[1])!
		assert raw == s.raw
	}
}

fn test_format_with_placeholders() {
	for c in [
		['(###) ###-####', '', '(^___) ___-____|'],
		['(###) ###-####', '555', '(555^) ___-____|555'],
		['(###) ###-####', '5551', '(555) 1^__-____|5551'],
		['(###) ###-####', '(5_5) _1_-____', '(551^) ___-____|551'],
		['(###) ###-####', '(555) 1___-____', '(555) 1^__-____|5551'],
		['##-1##', '5_-1__', '5^_-1__|5'],
		['##-1##', '__-1__', '^__-1__|'],
		['A#-#A', '_1-2b', 'b^_-__|b'],
		['##:##%', '1234', '12:34^%|1234'],
	] {
		m := new_mask(c[0], show_placeholder: true)!
		s := m.format(c[1])!
		assert show(s) == c[2]
		raw := m.unmask(c[1])!
		assert raw == s.raw
	}
}

fn test_literals_that_look_like_data() {
	for c in [
		['+1 (###) ###-####', '+1 (555) 123-4567', '5551234567'],
		['+1 (###) ###-####', '+15551234567', '5551234567'],
		['+1 (###) ###-####', ' +1 555 123 4567', '5551234567'],
		['+1 (###) ###-####', '1234567890', '1234567890'],
		['+1 (###) ###-####', '1', '1'],
		['+1 (###) ###-####', '1 (555) 123-4567', '1555123456'],
		['+1###', '++1234', '234'],
		['+1 (###)', '++1 (555)', '555'],
		['+1###', '+1+1234', '123'],
		['--1###', '---1234', '234'],
		['((###', '(((123', '123'],
		['1-###', '123', '123'],
		['1-###', '1-234', '234'],
		['1-###', '1', '1'],
		['#1#', '5', '5'],
		['#1#', '51', '51'],
		['#1#', '512', '52'],
		['#1#', '5112', '51'],
		['##-1##', '55-12', '552'],
		['##-1##', '55-21', '5521'],
	] {
		m := new_mask(c[0])!
		raw := m.unmask(c[1])!
		assert raw == c[2]
		inserted := m.edit_insert('', 0, c[1])!
		assert inserted.raw == c[2]
	}
}

fn test_case_folding() {
	upper := new_mask('AA-hh-**', uppercase: true)!
	lower := new_mask('AA-hh-**', lowercase: true)!
	kept := new_mask('AA-hh-**')!
	big := upper.format('azafz9')!
	small := lower.format('AZAFZ9')!
	same := kept.format('aZaFz9')!
	assert big.raw == 'AZAFZ9' && big.display == 'AZ-AF-Z9'
	assert small.raw == 'azafz9' && small.display == 'az-af-z9'
	assert same.raw == 'aZaFz9' && same.display == 'aZ-aF-z9'
	typed := upper.edit_insert('AZ', 1, 'q')!
	assert show(typed) == 'AQ^|AQ'
	assert insert_error(upper, 'Az', 0, '') == bad_raw
	assert insert_error(lower, 'aZ', 0, '') == bad_raw

	shown := new_mask('A-A', uppercase: true, show_placeholder: true)!
	reread := shown.format('q-_')!
	assert show(reread) == 'Q^-_|Q'
}

fn test_every_display_reads_back() {
	for l in layouts {
		for show_placeholder in [false, true] {
			m := new_mask(l.pattern, show_placeholder: show_placeholder)!
			assert m.slot_count() == l.slots.len && m.max_display_len() == l.empty.len
			for n in 0 .. l.raw.len + 1 {
				raw := l.raw[..n]
				s := m.edit_insert(raw, 0, '')!
				assert s.raw == raw && s.display == l.shown_for(raw, show_placeholder)
				again := m.format(s.display)!
				assert again.raw == raw && again.display == s.display
				pasted := m.edit_insert('', 0, s.display)!
				assert pasted.raw == raw
			}
		}
	}
}

fn test_caret_mapping() {
	for l in layouts {
		for show_placeholder in [false, true] {
			m := new_mask(l.pattern, show_placeholder: show_placeholder)!
			for n in 0 .. l.raw.len + 1 {
				raw := l.raw[..n]
				shown := l.shown_for(raw, show_placeholder)
				for pos in 0 .. shown.len + 1 {
					slot := m.display_to_slot(raw, pos)!
					assert slot == slots_before(l.slots, n, pos)
				}
				assert to_slot_error(m, raw, -1) == bad_display_pos
				assert to_slot_error(m, raw, shown.len + 1) == bad_display_pos
				for slot in 0 .. n + 1 {
					expected := if slot < n || (show_placeholder && slot < l.slots.len) {
						l.slots[slot]
					} else if slot == 0 {
						0
					} else {
						l.slots[slot - 1] + 1
					}
					pos := m.slot_to_display(raw, slot)!
					assert pos == expected
					back := m.display_to_slot(raw, pos)!
					assert back == slot
				}
				assert to_display_error(m, raw, -1) == 'mask: slot position is outside raw'
				assert to_display_error(m, raw, n + 1) == 'mask: slot position is outside raw'
			}
		}
	}
}

fn test_edit_insert_without_placeholders() {
	m := new_mask(phone)!
	for c in [
		['', '^', '5', '(5^|5'],
		['', '^', '555.1', '(555) 1^|5551'],
		['55', '(55^', '5', '(555^|555'],
		['555', '(555^', '1', '(555) 1^|5551'],
		['555', '(555^', '-', '(555^|555'],
		['5551', '(555^) 1', '9', '(555) 9^1|55591'],
		['5551', '(555)^ 1', '9', '(555) 9^1|55591'],
		['5551', '(555) ^1', '9', '(555) 9^1|55591'],
		['5551', '(55^5) 1', '9', '(559) ^51|55951'],
		['5551', '(555^) 1', 'x', '(555) ^1|5551'],
		['5551', '^(555) 1', '12', '(12^5) 551|125551'],
		['5551234567', '(555) 123-4567^', '8', '(555) 123-4567^|5551234567'],
		['5551234567', '(555) 123^-4567', '8', '(555) 123-8^456|5551238456'],
		['5551234567', '(5^55) 123-4567', '(987) 654-3210', '(598) 765-4321^|5987654321'],
	] {
		after := insert_at(m, c[0], c[1], c[2])!
		assert after == c[3]
	}
}

fn test_edit_insert_with_placeholders() {
	m := new_mask(phone, show_placeholder: true)!
	for c in [
		['', '(^___) ___-____', '5', '(5^__) ___-____|5'],
		['', '(___) ___-____^', '5', '(5^__) ___-____|5'],
		['55', '(55^_) ___-____', '5', '(555) ^___-____|555'],
		['555', '(555^) ___-____', '1', '(555) 1^__-____|5551'],
		['555123456', '(555) 123-456^_', '7', '(555) 123-4567^|5551234567'],
	] {
		after := insert_at(m, c[0], c[1], c[2])!
		assert after == c[3]
	}
}

fn test_edit_insert_with_mixed_slots() {
	m := new_mask('A#A #A#')!
	for c in [
		['K1A', 'K^1A', 'B', 'K^1A|K1A'],
		['K1A', 'K^1A', '2', 'K2^A|K2A'],
		['K1A0B1', '^K1A 0B1', 'J', 'J^1A 0B1|J1A0B1'],
		['K1A0', 'K1A^ 0', '5C', 'K1A 5C^0|K1A5C0'],
	] {
		after := insert_at(m, c[0], c[1], c[2])!
		assert after == c[3]
	}
}

fn test_backspace_and_ranges_without_placeholders() {
	m := new_mask(phone)!
	for c in [
		['', '^', '^|'],
		['5', '(5^', '^|'],
		['5551', '(555) 1^', '(555^|555'],
		['5551', '(555) ^1', '(55^1|551'],
		['5551', '(555)^ 1', '(55^1|551'],
		['5551', '(555^) 1', '(55^1|551'],
		['5551', '(^555) 1', '(^555) 1|5551'],
		['5551', '^(555) 1', '(^555) 1|5551'],
		['5551234567', '(555) 123-^4567', '(555) 12^4-567|555124567'],
		['5551234567', '(5<55) 1>23-4567', '(5^23) 456-7|5234567'],
		['5551234567', '<(555) 123-4567>', '^|'],
		['5551', '(555<) >1', '(555) ^1|5551'],
	] {
		after := delete_at(m, c[0], c[1], true)!
		assert after == c[2]
	}
}

fn test_backspace_and_ranges_with_placeholders() {
	m := new_mask(phone, show_placeholder: true)!
	for c in [
		['', '(___) ___-____^', '(^___) ___-____|'],
		['5', '(5^__) ___-____', '(^___) ___-____|'],
		['5551', '(555) 1^__-____', '(555) ^___-____|555'],
		['555', '(555) ^___-____', '(55^_) ___-____|55'],
		['555', '(555) ___-____^', '(55^_) ___-____|55'],
		['555', '(555) <___>-____', '(555) ^___-____|555'],
	] {
		after := delete_at(m, c[0], c[1], true)!
		assert after == c[2]
	}
}

fn test_backspace_drops_what_no_longer_fits() {
	m := new_mask('A#A #A#')!
	for c in [
		['K1A0B1', 'K1A 0B1^', 'K1A 0B^|K1A0B'],
		['K1A0B1', 'K^1A 0B1', '^A0B 1|A0B1'],
		['K1A0B1', 'K1^A 0B1', 'K^0B 1|K0B1'],
	] {
		after := delete_at(m, c[0], c[1], true)!
		assert after == c[2]
	}
}

fn test_forward_delete() {
	m := new_mask(phone)!
	for c in [
		['', '^', '^|'],
		['5551', '(555) 1^', '(555) 1^|5551'],
		['5551', '(555^) 1', '(555^|555'],
		['55512', '(555^) 12', '(555) ^2|5552'],
		['55512', '(555) ^12', '(555) ^2|5552'],
		['5678', '^(567) 8', '(^678|678'],
		['5551234567', '(5<55) 1>23-4567', '(5^23) 456-7|5234567'],
	] {
		after := delete_at(m, c[0], c[1], false)!
		assert after == c[2]
	}
	shown := new_mask(phone, show_placeholder: true)!
	emptied := delete_at(shown, '5551', '(555^) 1__-____', false)!
	assert emptied == '(555) ^___-____|555'
}

// With one slot class nothing is dropped for its class, so each edit must do to raw what the
// same edit does to a plain string that is cut at the number of slots.
fn test_edits_match_a_plain_string() {
	l := layouts[0]
	for show_placeholder in [false, true] {
		m := new_mask(phone, show_placeholder: show_placeholder)!
		for n in 0 .. 11 {
			raw := '0123456789'[..n]
			shown := l.shown_for(raw, show_placeholder)
			for start in 0 .. shown.len + 1 {
				a := slots_before(l.slots, n, start)
				longer := raw[..a] + '77' + raw[a..]
				longer_len := if longer.len > 10 { 10 } else { longer.len }
				typed := m.edit_insert(raw, start, '7-7')!
				assert typed.raw == longer[..longer_len]
				typed_slot := m.display_to_slot(typed.raw, typed.caret)!
				next_slot := if a > 8 { 10 } else { a + 2 }
				assert typed_slot == next_slot

				before := if a > 0 { a - 1 } else { 0 }
				back := m.edit_delete(raw, start, start, true)!
				assert back.raw == raw[..before] + raw[a..]
				back_caret := m.slot_to_display(back.raw, before)!
				assert back.caret == back_caret

				behind := if a < n { a + 1 } else { n }
				forward := m.edit_delete(raw, start, start, false)!
				assert forward.raw == raw[..a] + raw[behind..]
				forward_caret := m.slot_to_display(forward.raw, a)!
				assert forward.caret == forward_caret

				for end in start + 1 .. shown.len + 1 {
					b := slots_before(l.slots, n, end)
					cut := m.edit_delete(raw, start, end, end % 2 == 0)!
					assert cut.raw == raw[..a] + raw[b..]
					cut_caret := m.slot_to_display(cut.raw, a)!
					assert cut.caret == cut_caret
				}
			}
		}
	}
}

fn test_edits_reject_bad_arguments() {
	m := new_mask('A#-#')!
	for bad in ['1', 'AA', 'A-1', 'A1-', 'é', 'A\n'] {
		assert insert_error(m, bad, 0, '') == bad_raw
		assert delete_error(m, bad, 0, 0) == bad_raw
		assert to_slot_error(m, bad, 0) == bad_raw
		assert to_display_error(m, bad, 0) == bad_raw
	}
	assert insert_error(m, 'A12', 0, '') == ''
	assert insert_error(m, 'A123', 0, '') == 'mask: raw has more characters than slots'
	for pos in [-1, 3, max_int] {
		assert insert_error(m, 'A1', pos, '') == bad_display_pos
		assert delete_error(m, 'A1', pos, 2) == bad_display_pos
		assert delete_error(m, 'A1', 0, pos) == bad_display_pos
	}
	assert insert_error(m, 'A1', 2, '') == ''
	assert delete_error(m, 'A1', 2, 1) == 'mask: start must not be after end'
}

fn check_text_error(text string, expected string) ! {
	m := new_mask('##')!
	assert format_error(m, text) == expected
	assert unmask_error(m, text) == expected
	assert insert_error(m, '1', 1, text) == expected
}

// Comparing whole messages also shows that they never repeat the text.
fn test_text_validation() {
	controls := 'mask: text must not contain control characters or line breaks'
	for code in 0 .. 0xa0 {
		if code < 0x20 || code >= 0x7f {
			check_text_error('1' + rune(code).str(), controls)!
		}
	}
	for code in [0x2028, 0x2029] {
		check_text_error(rune(code).str() + '1', controls)!
	}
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
		check_text_error('1' + bytes.bytestr(), 'mask: text must be valid UTF-8')!
		check_text_error(bytes.bytestr() + '1', 'mask: text must be valid UTF-8')!
	}

	// Other text is skipped, full-width digits (U+FF11) included.
	m := new_mask('##')!
	for code in [0x20, 0x7e, 0xa0, 0x7ff, 0x800, 0x2027, 0x202a, 0xd7ff, 0xe000, 0xff11, 0xffff,
		0x10000, 0x10ffff] {
		s := m.format('1' + rune(code).str() + '2')!
		assert s.raw == '12'
	}
}

fn test_text_limit() {
	m := new_mask('##')!
	longest := '-'.repeat(1023) + '5'
	s := m.format(longest)!
	assert s.raw == '5'
	typed := m.edit_insert('1', 1, longest)!
	assert typed.raw == '15'
	check_text_error(longest + '5', 'mask: text must have at most 1024 bytes')!
}

fn test_copies_and_states_are_independent() {
	base := new_mask(phone, show_placeholder: true)!
	first := base.format('555')!
	mut other := base
	typed := other.edit_insert(first.raw, first.caret, '1')!
	cut := other.edit_delete(typed.raw, 0, typed.display.len, true)!
	assert show(cut) == '(^___) ___-____|'
	assert show(typed) == '(555) 1^__-____|5551'
	assert show(first) == '(555^) ___-____|555'
	other = new_mask('#')!
	assert other.slot_count() == 1 && base.slot_count() == 10
	again := base.format('555')!
	assert show(again) == show(first)
}
