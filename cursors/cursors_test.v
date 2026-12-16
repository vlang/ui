module cursors

import x.json2

const not_constructed = 'cursors: construct the set with new_set or single'
const outside = 'cursors: selection must be inside the document'
const splits = 'cursors: selection must not split a UTF-8 character'
const bad_edit = 'cursors: edit must be a range inside the document'
const too_long = 'cursors: the document would be too long'

// The tests write a set as '1>3 *4<6 8 /10': a forward selection from 1 to 3, a backward one
// from 6 to 4 that is primary, a caret at 8 and a document of 10 bytes.
fn parse_selection(word string) Selection {
	if word.contains('>') {
		return Selection{word.all_before('>').int(), word.all_after('>').int()}
	}
	if word.contains('<') {
		return Selection{word.all_after('<').int(), word.all_before('<').int()}
	}
	return Selection{word.int(), word.int()}
}

fn build(spec string) !Set {
	mut selections := []Selection{}
	mut primary := 0
	mut doc_len := 0
	for word in spec.split(' ') {
		if word.starts_with('/') {
			doc_len = word[1..].int()
			continue
		}
		if word.starts_with('*') {
			primary = selections.len
		}
		selections << parse_selection(word.trim_left('*'))
	}
	return new_set(doc_len, selections, primary)
}

fn show(s Set) string {
	mut words := []string{}
	for i, item in s.all() {
		star := if i == s.primary_index() { '*' } else { '' }
		mark := if item.is_backward() { '<' } else { '>' }
		span := if item.is_empty() { '${item.head}' } else { '${item.start()}${mark}${item.end()}' }
		words << star + span
	}
	words << '/${s.doc_len()}'
	return words.join(' ')
}

fn new_error(doc_len int, selections []Selection, primary int) string {
	new_set(doc_len, selections, primary) or { return err.msg() }
	return ''
}

fn primary_error(s Set) string {
	s.primary() or { return err.msg() }
	return ''
}

fn add_error(mut s Set, sel Selection) string {
	s.add(sel) or { return err.msg() }
	return ''
}

fn next_error(mut s Set, text string) string {
	s.add_next_occurrence(text, true) or { return err.msg() }
	return ''
}

fn every_error(mut s Set, text string) string {
	s.select_all_occurrences(text, true) or { return err.msg() }
	return ''
}

fn replace_error(s Set, text string, replacements []string) string {
	s.replace_all(text, replacements) or { return err.msg() }
	return ''
}

fn map_error(mut s Set, edit Edit) string {
	s.map_external_edit(edit) or { return err.msg() }
	return ''
}

fn check_merge(given string, expected string) ! {
	s := build(given)!
	assert show(s) == expected
	// Merging what is already merged changes nothing.
	assert show(new_set(s.doc_len(), s.all(), s.primary_index())!) == expected
}

fn check_add(given string, added string, expected string) ! {
	mut s := build(given)!
	s.add(parse_selection(added))!
	assert show(s) == expected
}

fn check_next(text string, case_sensitive bool, given string, expected string) ! {
	mut s := build(given)!
	before := show(s)
	found := s.add_next_occurrence(text, case_sensitive)!
	assert show(s) == expected
	assert found == (expected != before)
}

fn check_every(text string, case_sensitive bool, given string, expected string) ! {
	mut s := build(given)!
	count := s.select_all_occurrences(text, case_sensitive)!
	assert show(s) == expected
	assert count == s.len()
}

fn check_replace(text string, given string, replacements []string, new_text string, expected string) ! {
	s := build(given)!
	before := show(s)
	result := s.replace_all(text, replacements)!
	assert result.text == new_text
	assert show(result.set) == expected
	assert result.set.doc_len() == result.text.len
	assert show(s) == before
}

fn check_map(given string, start int, end int, text string, expected string) ! {
	mut s := build(given)!
	s.map_external_edit(Edit{start, end, text})!
	assert show(s) == expected
}

fn test_readme_example() {
	text := 'red blue red'
	mut carets := single(text.len, Selection{ anchor: 0, head: 3 })!
	found := carets.add_next_occurrence(text, true)!
	assert found
	assert carets.all() == [Selection{0, 3}, Selection{9, 12}]
	result := carets.replace_all(text, ['green'])!
	assert result.text == 'green blue green'
	assert result.set.all() == [Selection{5, 5}, Selection{16, 16}]
}

fn test_selection_ends_and_direction() {
	forward := Selection{ anchor: 2, head: 5 }
	assert forward.start() == 2 && forward.end() == 5
	assert !forward.is_empty() && !forward.is_backward()
	backward := Selection{ anchor: 5, head: 2 }
	assert backward.start() == 2 && backward.end() == 5
	assert !backward.is_empty() && backward.is_backward()
	plain := Selection{ anchor: 4, head: 4 }
	assert plain.start() == 4 && plain.end() == 4
	assert plain.is_empty() && !plain.is_backward()
}

fn test_new_set_checks_its_arguments() {
	zero := Selection{}
	count_error := 'cursors: from 1 to 1024 selections are allowed'
	primary_message := 'cursors: primary must be an index into selections'
	assert new_error(-1, [zero], 0) == 'cursors: doc_len must not be negative'
	assert new_error(0, []Selection{}, 0) == count_error
	assert new_error(5, [zero], -1) == primary_message
	assert new_error(5, [zero], 1) == primary_message
	for bad in [Selection{-1, 2}, Selection{2, -1}, Selection{6, 2}, Selection{2, 6}, Selection{6, 6}] {
		assert new_error(5, [zero, bad], 0) == outside
	}
	assert show(single(0, zero)!) == '*0 /0'
	assert show(single(5, Selection{5, 0})!) == '*0<5 /5'

	// The limit counts selections before merging, and these are all the same caret.
	same := new_set(5, []Selection{len: 1024}, 1023)!
	assert same.len() == 1 && same.primary_index() == 0
	assert new_error(5, []Selection{len: 1025}, 0) == count_error

	s := build('8 *4<6 1>3 /10')!
	assert s.len() == 3 && s.primary_index() == 1 && s.doc_len() == 10
	assert s.primary()! == Selection{6, 4}
}

fn test_merging() {
	// Order, and selections that stay apart.
	check_merge('*7 3>4 0 /9', '0 3>4 *7 /9')!
	check_merge('2>4 *0>2 /9', '*0>2 2>4 /9')!
	check_merge('2<4 *0<2 4<6 /9', '*0<2 2<4 4<6 /9')!
	// Overlap: partial, nested, equal and chained.
	check_merge('*0>3 2>5 /9', '*0>5 /9')!
	check_merge('0>6 *2>3 /9', '*0>6 /9')!
	check_merge('0>2 *0>5 /9', '*0>5 /9')!
	check_merge('0>3 3>4 *2>4 8 /9', '*0>4 8 /9')!
	check_merge('0>8 1>2 *3>4 8>9 /9', '*0>8 8>9 /9')!
	// Carets: equal, inside, at either edge, and between two selections that touch.
	check_merge('4 *4 1 /9', '1 *4 /9')!
	check_merge('2>5 *3 /9', '*2>5 /9')!
	check_merge('2>5 *2 /9', '*2>5 /9')!
	check_merge('2>5 *5 /9', '*2>5 /9')!
	check_merge('*6 2>5 1 /9', '1 2>5 *6 /9')!
	check_merge('2>4 4>6 *4 /9', '*2>4 4>6 /9')!
}

fn test_merged_direction() {
	// The primary selection decides, wherever it comes in document order.
	check_merge('*0<3 2>5 /9', '*0<5 /9')!
	check_merge('0>3 *2<5 /9', '*0<5 /9')!
	check_merge('0<3 *2>5 4<7 /9', '*0>7 /9')!
	// Without it the first one does, or the one given first when both have the same span.
	check_merge('*9 2>5 0<3 /9', '0<5 *9 /9')!
	check_merge('*9 2<5 0>3 /9', '0>5 *9 /9')!
	check_merge('*9 2<5 2>5 /9', '2<5 *9 /9')!
	check_merge('*9 2>5 2<5 /9', '2>5 *9 /9')!
	check_merge('*9 2>5 2<4 /9', '2<5 *9 /9')!
	// A caret has no direction to give, even as the primary one.
	check_merge('2<5 *2 /9', '*2<5 /9')!
	check_merge('2<5 *4 /9', '*2<5 /9')!
	check_merge('2<5 *5 /9', '*2<5 /9')!
}

fn test_merging_every_small_set() {
	doc_len := 3
	mut spans := []Selection{}
	for anchor in 0 .. doc_len + 1 {
		for head in 0 .. doc_len + 1 {
			spans << Selection{anchor, head}
		}
	}
	for a in spans {
		for b in spans {
			for c in spans {
				given := [a, b, c]
				s := new_set(doc_len, given, 1)!
				items := s.all()
				for offset in 0 .. doc_len {
					before := given.any(it.start() <= offset && offset < it.end())
					assert items.any(it.start() <= offset && offset < it.end()) == before
				}
				for sel in given {
					assert items.any(it.start() <= sel.start() && sel.end() <= it.end())
				}
				primary := s.primary()!
				assert primary.start() <= b.start() && b.end() <= primary.end()
				assert b.is_empty() || primary.is_backward() == b.is_backward()
				for i in 1 .. items.len {
					left, right := items[i - 1], items[i]
					assert left.end() < right.start()
						|| (left.end() == right.start() && !left.is_empty() && !right.is_empty())
				}
			}
		}
	}
}

fn test_add() {
	check_add('*5 /9', '1>3', '*1>3 5 /9')!
	check_add('*1>3 /9', '7', '1>3 *7 /9')!
	check_add('*1>3 5>7 /9', '2>6', '*1>7 /9')!
	check_add('*1>3 5>7 /9', '2<6', '*1<7 /9')!
	check_add('*1>3 5<7 /9', '7', '1>3 *5<7 /9')!
	check_add('*1>3 /9', '3>5', '1>3 *3>5 /9')!
	check_add('*1>3 /9', '0>9', '*0>9 /9')!

	mut s := build('1>3 *5 /9')!
	for bad in [Selection{-1, 0}, Selection{0, -1}, Selection{10, 0}, Selection{0, 10}] {
		assert add_error(mut s, bad) == outside
	}
	assert show(s) == '1>3 *5 /9'

	mut full := new_set(1024, []Selection{len: 1023, init: Selection{index, index}}, 0)!
	full.add(Selection{1023, 1023})!
	assert full.len() == 1024 && full.primary_index() == 1023
	// The second one would merge, but the limit counts first.
	for extra in [Selection{1024, 1024}, Selection{0, 0}] {
		assert add_error(mut full, extra) == 'cursors: at most 1024 selections are allowed'
		assert full.len() == 1024 && full.primary_index() == 1023
	}
}

fn test_collapse() {
	mut s := build('0>2 *4<6 8 /9')!
	mut heads := s
	s.collapse_to_primary()!
	assert show(s) == '*4<6 /9'
	heads.collapse_to_heads()!
	assert show(heads) == '2 *4 8 /9'
	// Two selections that touch and face each other put both carets in one place.
	mut facing := build('0 1>3 *3<5 7>8 /9')!
	facing.collapse_to_heads()!
	assert show(facing) == '0 *3 8 /9'
}

fn test_add_next_occurrence() {
	// Forward from the primary selection, then around to the start, then no more.
	check_next('ab ab ab', true, '*3>5 /8', '3>5 *6>8 /8')!
	check_next('ab ab ab', true, '3>5 *6>8 /8', '*0>2 3>5 6>8 /8')!
	check_next('ab ab ab', true, '*0>2 3>5 6>8 /8', '*0>2 3>5 6>8 /8')!
	// The search starts at the primary selection, not at the last one.
	check_next('ab ab ab ab', true, '*0>2 6>8 /11', '0>2 *3>5 6>8 /11')!
	check_next('ab ab ab ab', true, '*0>2 3>5 /11', '0>2 3>5 *6>8 /11')!
	check_next('ab cd', true, '*0>2 /5', '*0>2 /5')!
	check_next('ab ab', true, '*0<2 /5', '0<2 *3<5 /5')!
	check_next('ab ab', true, '*3<5 /5', '*0<2 3<5 /5')!
	// Matches may touch what is selected but not overlap it.
	check_next('aaaa', true, '*0>2 /4', '0>2 *2>4 /4')!
	check_next('aaaaa', true, '*1>3 /5', '1>3 *3>5 /5')!
	check_next('aaaaa', true, '1>3 *3>5 /5', '1>3 *3>5 /5')!
	check_next('aaaaaa', true, '*0>2 3>4 /6', '0>2 3>4 *4>6 /6')!
	check_next('ab ab ab', true, '*0>2 4>6 /8', '0>2 4>6 *6>8 /8')!
	// A caret does not hide a match. It merges into it.
	check_next('ab ab', true, '*0>2 4 /5', '0>2 *3>5 /5')!
	check_next('ab ab', true, '*0<2 3 /5', '0<2 *3<5 /5')!
	// Letter case: ASCII only.
	check_next('Ab aB', true, '*0>2 /5', '*0>2 /5')!
	check_next('Ab aB', false, '*0>2 /5', '0>2 *3>5 /5')!
	check_next('É é É', true, '*0>2 /8', '0>2 *6>8 /8')!
	check_next('É é É', false, '*0>2 /8', '0>2 *6>8 /8')!
	check_next('[ {', false, '*0>1 /3', '*0>1 /3')!

	mut at_caret := build('0>2 *4 /5')!
	assert next_error(mut at_caret, 'ab ab') == 'cursors: the primary selection is empty'
	assert show(at_caret) == '0>2 *4 /5'

	all_taken := new_set(1024, []Selection{len: 1024, init: Selection{index, index + 1}}, 5)!
	mut full := all_taken
	found := full.add_next_occurrence('a'.repeat(1024), true)!
	assert !found
	full.map_external_edit(Edit{1024, 1024, 'a'})!
	assert next_error(mut full, 'a'.repeat(1025)) == 'cursors: at most 1024 selections are allowed'
	assert full.len() == 1024 && full.primary_index() == 5
}

fn test_select_all_occurrences() {
	check_every('ab ab ab', true, '*3>5 /8', '0>2 *3>5 6>8 /8')!
	check_every('ab ab ab', true, '*3<5 /8', '0<2 *3<5 6<8 /8')!
	check_every('ab cd', true, '*0>2 /5', '*0>2 /5')!
	// Other selections and carets go, as they are not occurrences.
	check_every('ab cd ab', true, '*0>2 3>5 7 /8', '*0>2 6>8 /8')!
	// The primary selection stays where a search from the start would step over it.
	check_every('aaaa', true, '*1>3 /4', '*1>3 /4')!
	check_every('aaaaaaa', true, '*3>5 /7', '0>2 *3>5 5>7 /7')!
	check_every('Ab aB AB', true, '*0>2 /8', '*0>2 /8')!
	check_every('Ab aB AB', false, '*3>5 /8', '0>2 *3>5 6>8 /8')!
	check_every('É é É', false, '*6>8 /8', '0>2 *6>8 /8')!

	mut at_caret := build('0>2 *4 /5')!
	assert every_error(mut at_caret, 'ab ab') == 'cursors: the primary selection is empty'
	assert show(at_caret) == '0>2 *4 /5'

	mut full := build('*1023>1024 /1024')!
	count := full.select_all_occurrences('a'.repeat(1024), true)!
	assert count == 1024
	assert full.primary_index() == 1023
	mut over := build('0 *7>8 /1025')!
	assert every_error(mut over, 'a'.repeat(1025)) == 'cursors: more than 1024 occurrences'
	assert show(over) == '0 *7>8 /1025'
}

fn test_replace_all() {
	check_replace('abcdef', '0>1 *2<4 6 /6', ['XY'], 'XYbXYefXY', '2 *5 9 /9')!
	check_replace('abcdef', '0>1 *2<4 6 /6', ['', 'long', '!'], 'blongef!', '0 *5 8 /8')!
	check_replace('abcdef', '1 *3 5 /6', ['-'], 'a-bc-de-f', '2 *5 8 /9')!
	check_replace('abcdef', '*0>6 /6', [''], '', '*0 /0')!
	check_replace('', '*0 /0', ['new'], 'new', '*3 /3')!
	// Selections that touch keep separate carets unless nothing is left between them.
	check_replace('abcd', '0>2 *2>4 /4', ['x'], 'xx', '1 *2 /2')!
	check_replace('abcdef', '0 1>3 *3>5 6 /6', [''], 'af', '0 *1 2 /2')!
	check_replace('abcd', '*0>2 2>4 /4', ['x', ''], 'x', '*1 /1')!
	// Offsets count bytes, so a two-byte or three-byte character moves them by that much.
	check_replace('é日é', '*0>2 5>7 /7', ['日'], '日日日', '*3 9 /9')!
	check_replace('é日é', '2 *5 /7', ['é', 'a'], 'éé日aé', '4 *8 /10')!

	count := 'cursors: pass one replacement, or one for each selection'
	s := build('0 *1>2 3 /4')!
	assert replace_error(s, 'abcd', []string{}) == count
	assert replace_error(s, 'abcd', ['x', 'y']) == count
	assert replace_error(s, 'abcd', ['x', 'y', 'z', 'w']) == count

	many := new_set(1024, []Selection{len: 1024, init: Selection{index, index + 1}}, 1000)!
	result := many.replace_all('a'.repeat(1024), ['bc'])!
	assert result.text == 'bc'.repeat(1024)
	assert result.set.len() == 1024 && result.set.primary()! == Selection{2002, 2002}
}

fn test_text_must_fit_the_set() {
	wrong_length := 'cursors: text must be doc_len bytes long'
	for text in ['', 'abc', 'abcde'] {
		mut s := build('*1>2 /4')!
		assert next_error(mut s, text) == wrong_length
		assert every_error(mut s, text) == wrong_length
		assert replace_error(s, text, ['x']) == wrong_length
		assert show(s) == '*1>2 /4'
	}

	// This text has one character from 0 to 2 and one from 2 to 5.
	for spec in ['*1>2 /5', '*0>1 /5', '*2<3 /5', '*2<4 /5', '*4>5 /5'] {
		mut s := build(spec)!
		assert next_error(mut s, 'é日') == splits
		assert every_error(mut s, 'é日') == splits
		assert replace_error(s, 'é日', ['x']) == splits
		assert show(s) == spec
	}
	assert replace_error(build('1 *2>5 /5')!, 'é日', ['x']) == splits
	assert replace_error(build('*0>2 4 /5')!, 'é日', ['x']) == splits

	// The searches check every selection too, even when the primary one is fine. Here the
	// characters of two bytes are from 1 to 3 and from 5 to 7.
	for spec in ['*0>1 5>6 /7', '*0>1 2>3 /7', '*0>1 6 /7', '2 *4>5 /7'] {
		mut s := build(spec)!
		assert next_error(mut s, 'aé aé') == splits
		assert every_error(mut s, 'aé aé') == splits
		assert replace_error(s, 'aé aé', ['x']) == splits
		assert show(s) == spec
	}
	check_next('aé aé', true, '*0>1 5>7 /7', '0>1 *4>5 5>7 /7')!
	check_every('aé aé', true, '*0>1 5>7 /7', '*0>1 4>5 /7')!
}

fn test_text_must_be_utf8() {
	for bytes in [
		[u8(0x80)], // stray continuation
		[u8(0xbf)],
		[u8(0xc2)], // truncated
		[u8(0xe2), 0x82],
		[u8(0xf0), 0x9f, 0x98],
		[u8(0xc2), 0x41], // not a continuation
		[u8(0xe2), 0x82, 0xc2],
		[u8(0xf0), 0x9f, 0x98, 0x41],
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
		for text in ['a' + bad, 'a' + bad + 'z'] {
			mut s := single(text.len, Selection{0, 1})!
			assert next_error(mut s, text) == 'cursors: text must be valid UTF-8'
			assert every_error(mut s, text) == 'cursors: text must be valid UTF-8'
			assert replace_error(s, text, ['x']) == 'cursors: text must be valid UTF-8'
			assert show(s) == '*0>1 /${text.len}'
		}
		ok := build('*0 1 /1')!
		assert replace_error(ok, 'a', [bad]) == 'cursors: replacements must be valid UTF-8'
		assert replace_error(ok, 'a', ['x', bad]) == 'cursors: replacements must be valid UTF-8'
	}

	// The edges of every UTF-8 width and of the surrogates.
	for code in [0x00, 0x7f, 0x80, 0x7ff, 0x800, 0xfff, 0x1000, 0xd7ff, 0xe000, 0xffff, 0x10000,
		0x3ffff, 0x40000, 0x10ffff] {
		text := rune(code).str()
		s := single(text.len, Selection{0, text.len})!
		result := s.replace_all(text, [text + text])!
		assert result.text == text + text && result.set.doc_len() == 2 * text.len
	}
}

fn test_map_external_edit() {
	// Match the editor's range mapping so external edits track selections consistently.
	check_map('*4>8 /20', 0, 0, 'ab', '*6>10 /22')!
	check_map('*4>8 /20', 4, 4, 'ab', '*6>10 /22')!
	check_map('*4>8 /20', 8, 8, 'ab', '*4>8 /22')!
	check_map('*4>8 /20', 6, 6, 'ab', '*4>10 /22')!
	check_map('*4>8 /20', 2, 6, 'x', '*3>5 /17')!
	check_map('*4>8 /20', 6, 10, 'x', '*4>6 /17')!
	// There a range replaced as a whole is gone. Here a caret is left after the new text.
	check_map('*4>8 /20', 3, 9, '', '*3 /14')!
	check_map('*4<8 /20', 4, 8, 'xyz', '*7 /19')!
	check_map('*4<8 /20', 4, 9, 'xyz', '*7 /18')!
	// Direction stays, also when an edit shares one edge with the selection.
	check_map('*4<8 /20', 0, 2, '', '*2<6 /18')!
	check_map('*4<8 /20', 4, 6, 'x', '*4<7 /19')!
	check_map('*4<8 /20', 6, 8, 'x', '*4<7 /19')!
	check_map('*4<8 /20', 5, 6, 'xyz', '*4<10 /22')!
	// Carets: before, at, inside and after the edit.
	check_map('3 4 *5 6 7 /9', 4, 6, 'xyz', '3 4 *7 8 /10')!
	check_map('3 *4 5 /9', 4, 4, 'ab', '3 *4 7 /11')!
	check_map('*9 /9', 9, 9, 'ab', '*9 /11')!
	// What ends up in one place merges, and the primary selection is followed.
	check_map('0 2>3 *4<5 8 /9', 1, 6, '', '0 *1 3 /4')!
	check_map('0>2 *2>4 /9', 2, 2, 'ab', '0>2 *4>6 /11')!
	check_map('1>3 *5>7 /9', 3, 5, '', '1>3 *3>5 /7')!
	check_map('*0 /0', 0, 0, '', '*0 /0')!

	mut s := build('1>3 *5 /9')!
	for bad in [Edit{-1, 2, 'x'}, Edit{3, 2, 'x'}, Edit{9, 10, 'x'}, Edit{10, 10, 'x'}] {
		assert map_error(mut s, bad) == bad_edit
	}
	assert show(s) == '1>3 *5 /9'

	mut longest := single(max_int, Selection{max_int, 1})!
	for bad in [Edit{0, 0, 'x'}, Edit{0, 1, 'xy'}, Edit{max_int, max_int, 'x'}] {
		assert map_error(mut longest, bad) == too_long
	}
	longest.map_external_edit(Edit{0, 1, 'x'})!
	assert longest.doc_len() == max_int && longest.primary()! == Selection{max_int, 1}
}

fn test_replace_all_refuses_a_result_that_is_too_long() {
	s := new_set(1023, []Selection{len: 1024, init: Selection{index, index}}, 0)!
	text := 'a'.repeat(1023)
	// 1023 + 1024 * (max_int / 1024) == max_int, whether int has 32 or 64 bits, and a string
	// needs one byte more. No such replacement fits in memory with 64 bits, so these only claim
	// the length. The byte behind them is not UTF-8, which would be the error if it were read.
	bytes := [u8(0xff), 0, 0, 0]
	for length in [max_int / 1024, max_int / 1024 + 1] {
		claimed := unsafe { tos(bytes.data, length) }
		assert replace_error(s, text, [claimed]) == too_long
		assert replace_error(s, text, []string{len: 1024, init: claimed}) == too_long
	}
	assert s.len() == 1024 && s.doc_len() == 1023
}

// check_unusable expects every call that can fail to do so. The text is as long as the
// document of an empty set, so nothing but the missing constructor is wrong.
fn check_unusable(given Set) {
	mut s := given
	assert s.len() == 0 && s.all().len == 0 && s.primary_index() == 0 && s.doc_len() == 0
	assert primary_error(s) == not_constructed
	assert add_error(mut s, Selection{}) == not_constructed
	assert next_error(mut s, '') == not_constructed
	assert every_error(mut s, '') == not_constructed
	assert replace_error(s, '', ['x']) == not_constructed
	assert map_error(mut s, Edit{}) == not_constructed
	mut failures := 0
	s.collapse_to_primary() or { failures++ }
	s.collapse_to_heads() or { failures++ }
	assert failures == 2 && s.len() == 0
}

fn test_unconstructed_sets_fail_closed() {
	check_unusable(Set{})
	// JSON must not be a way around new_set, with fields that are out of range or otherwise.
	check_unusable(json2.decode[Set]('{"initialized":true,"items":[{"anchor":0,"head":9}],"primary_idx":3,"size":5}')!)
	check_unusable(json2.decode[Set]('{"initialized":true,"items":[{"anchor":0,"head":1}],"primary_idx":0,"size":1}')!)
	result := json2.decode[ApplyResult]('{"text":"a","set":{"initialized":true,"items":[{"anchor":7,"head":7}]}}')!
	check_unusable(result.set)
}

fn test_copies_are_independent() {
	text := 'ab ab ab'
	mut given := [Selection{5, 3}, Selection{0, 1}, Selection{7, 7}]
	base := new_set(text.len, given, 0)!
	before := '0>1 *3<5 7 /8'
	given[0] = Selection{0, 8}
	assert show(base) == before

	mut adding := base
	mut also_adding := base
	adding.add(Selection{8, 8})!
	also_adding.add(Selection{2, 2})!
	assert show(adding) == '0>1 3<5 7 *8 /8' && show(also_adding) == '0>1 *2 3<5 7 /8'
	assert show(base) == before
	mut alone := base
	alone.collapse_to_primary()!
	assert show(alone) == '*3<5 /8' && show(base) == before
	mut heads := base
	heads.collapse_to_heads()!
	assert show(heads) == '1 *3 7 /8' && show(base) == before
	mut next := base
	found := next.add_next_occurrence(text, true)!
	assert found
	assert show(next) == '0>1 3<5 *6<8 /8' && show(base) == before
	mut every := base
	count := every.select_all_occurrences(text, true)!
	assert count == 3
	assert show(every) == '0<2 *3<5 6<8 /8' && show(base) == before
	mut moved := base
	moved.map_external_edit(Edit{0, 0, 'x'})!
	assert show(moved) == '1>2 *4<6 8 /9' && show(base) == before

	mut listed := base.all()
	listed[0] = Selection{8, 8}
	assert show(base) == before
}
