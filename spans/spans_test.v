module spans

import x.json2

const not_constructed = 'spans: construct the set with new_set'
const bad_range = 'spans: range must be inside the document and not empty'
const bad_offset = 'spans: offset must be inside the document'
const bad_edit = 'spans: edit must be a range inside the document'
const too_long = 'spans: the document would be too long'
const too_many = 'spans: at most 4096 spans can be stored'

// The tests write a mark as 'b' or 'c=red', followed by '!' for .exclusive, '<' for
// .expand_left, '*' for .expand_both and nothing for .expand_right. A set is its spans and the
// length of the document: '0-3 b, 2-5 c=red! /9'.
fn parse_mark(text string) Mark {
	mut bias := Bias.expand_right
	if text.ends_with('!') {
		bias = .exclusive
	} else if text.ends_with('<') {
		bias = .expand_left
	} else if text.ends_with('*') {
		bias = .expand_both
	}
	name := text.trim_right('!<*')
	value := if name.contains('=') { name.all_after('=') } else { '' }
	return Mark{
		key:   name.all_before('=')
		value: value
		bias:  bias
	}
}

fn show_mark(mark Mark) string {
	suffix := match mark.bias {
		.exclusive { '!' }
		.expand_left { '<' }
		.expand_right { '' }
		.expand_both { '*' }
	}
	name := if mark.value == '' { mark.key } else { mark.key + '=' + mark.value }
	return name + suffix
}

fn show_marks(marks []Mark) string {
	mut parts := []string{}
	for mark in marks {
		parts << show_mark(mark)
	}
	return parts.join('+')
}

fn show(set SpanSet) string {
	mut parts := []string{}
	for span in set.all() {
		parts << '${span.start}-${span.end} ${show_mark(span.mark)}'
	}
	text := parts.join(', ') + ' /' + set.doc_len().str()
	return text.trim_space()
}

fn show_runs(set SpanSet) !string {
	mut parts := []string{}
	for run in set.runs()! {
		line := '${run.start}-${run.end} ${show_marks(run.marks)}'
		parts << line.trim_space()
	}
	return parts.join(', ')
}

// build applies the spans of a set one after the other.
fn build(text string) !SpanSet {
	mut set := new_set(text.all_after('/').int())!
	for part in text.all_before('/').trim_space().split(', ') {
		if part == '' {
			continue
		}
		start := part.all_before('-').int()
		end := part.all_after('-').all_before(' ').int()
		set.apply(start, end, parse_mark(part.all_after(' ')))!
	}
	return set
}

// These helpers return the message of the error, or '' when there was none.
fn new_set_error(doc_len int) string {
	new_set(doc_len) or { return err.msg() }
	return ''
}

fn apply_error(mut set SpanSet, start int, end int, mark Mark) string {
	set.apply(start, end, mark) or { return err.msg() }
	return ''
}

fn remove_error(mut set SpanSet, start int, end int, key string) string {
	set.remove(start, end, key) or { return err.msg() }
	return ''
}

fn toggle_error(mut set SpanSet, start int, end int, mark Mark) string {
	set.toggle(start, end, mark) or { return err.msg() }
	return ''
}

fn edit_error(mut set SpanSet, start int, end int, new_len int) string {
	set.map_edit(start, end, new_len) or { return err.msg() }
	return ''
}

fn marks_at_error(set SpanSet, offset int) string {
	set.marks_at(offset) or { return err.msg() }
	return ''
}

fn runs_error(set SpanSet) string {
	set.runs() or { return err.msg() }
	return ''
}

fn test_readme_example() {
	text := 'one two three'
	mut set := new_set(text.len)!
	set.apply(0, 7, Mark{ key: 'bold' })!
	set.apply(4, 13, Mark{ key: 'link', value: 'https://vlang.io', bias: .exclusive })!
	runs := set.runs()!
	parts := runs.map(text[it.start..it.end])
	assert parts == ['one ', 'two', ' three']
	assert runs[1].marks.map(it.key) == ['bold', 'link']
	set.map_edit(7, 7, 5)!
	assert set.all().map(it.end) == [12, 18]
}

fn byte_at(text string, n int) int {
	return text.runes()[..n].string().len
}

fn test_readme_rune_conversion() {
	text := 'é bold'
	mut set := new_set(text.len)!
	set.apply(byte_at(text, 2), byte_at(text, 6), Mark{ key: 'bold' })!
	parts := set.runs()!.map(text[it.start..it.end])
	assert parts == ['é ', 'bold']
	insert := 'çà'
	set.map_edit(byte_at(text, 0), byte_at(text, 1), insert.len)!
	edited := 'çà bold'
	edited_parts := set.runs()!.map(edited[it.start..it.end])
	assert set.doc_len() == edited.len && edited_parts == ['çà ', 'bold']
}

fn test_new_set() {
	empty := new_set(0)!
	marks := empty.marks_at(0)!
	assert show(empty) == '/0' && empty.len() == 0 && marks.len == 0
	plain := new_set(7)!
	assert show(plain) == '/7' && plain.doc_len() == 7
	negative := new_set_error(-1)
	assert negative == 'spans: doc_len must not be negative'
}

fn check_apply(before string, start int, end int, mark string, after string) ! {
	mut set := build(before)!
	set.apply(start, end, parse_mark(mark))!
	assert show(set) == after
}

fn test_apply_replaces_the_same_key() {
	check_apply('2-8 c=red /9', 4, 6, 'c=blue', '2-4 c=red, 4-6 c=blue, 6-8 c=red /9')!
	check_apply('2-8 c=red /9', 0, 4, 'c=blue', '0-4 c=blue, 4-8 c=red /9')!
	check_apply('2-8 c=red /9', 6, 9, 'c=blue', '2-6 c=red, 6-9 c=blue /9')!
	check_apply('2-8 c=red /9', 2, 8, 'c=blue', '2-8 c=blue /9')!
	check_apply('2-8 c=red /9', 0, 9, 'c=blue', '0-9 c=blue /9')!
	check_apply('2-4 c=red /9', 4, 6, 'c=blue', '2-4 c=red, 4-6 c=blue /9')!
	check_apply('2-4 c=red /9', 0, 2, 'c=blue', '0-2 c=blue, 2-4 c=red /9')!
	check_apply('0-3 c=red, 3-6 c=green, 6-9 c=red /9', 2, 7, 'c=blue',
		'0-2 c=red, 2-7 c=blue, 7-9 c=red /9')!
}

fn test_apply_joins_equal_marks() {
	check_apply('2-4 b /9', 4, 6, 'b', '2-6 b /9')!
	check_apply('2-4 b /9', 0, 2, 'b', '0-4 b /9')!
	check_apply('2-4 b /9', 3, 6, 'b', '2-6 b /9')!
	check_apply('2-8 b /9', 4, 6, 'b', '2-8 b /9')!
	check_apply('0-2 b, 4-6 b /9', 2, 4, 'b', '0-6 b /9')!
	check_apply('0-2 b /9', 3, 5, 'b', '0-2 b, 3-5 b /9')!
	check_apply('0-2 c=red, 2-4 c=blue /9', 2, 4, 'c=red', '0-4 c=red /9')!

	// Another bias makes another mark, and the range takes the new one.
	check_apply('2-4 b /9', 4, 6, 'b!', '2-4 b, 4-6 b! /9')!
	check_apply('2-8 b /9', 4, 6, 'b<', '2-4 b, 4-6 b<, 6-8 b /9')!
}

fn test_different_keys_overlap() {
	check_apply('2-6 b /9', 4, 8, 'i', '2-6 b, 4-8 i /9')!
	check_apply('2-6 b /9', 2, 6, 'a', '2-6 a, 2-6 b /9')!

	// The order is by key and then by start, in whatever order the spans came.
	check_apply('7-8 b, 0-9 i, 1-2 b, 4-5 a=z /9', 4, 5, 'b',
		'4-5 a=z, 1-2 b, 4-5 b, 7-8 b, 0-9 i /9')!

	// Keys compare as whole strings, and touching spans with other keys stay apart.
	check_apply('0-4 b=1, 4-8 bb=1 /9', 4, 8, 'b=1', '0-8 b=1, 4-8 bb=1 /9')!
	check_apply('0-4 a=1 /9', 4, 8, 'b=1', '0-4 a=1, 4-8 b=1 /9')!
}

fn check_remove(before string, start int, end int, key string, after string) ! {
	mut set := build(before)!
	set.remove(start, end, key)!
	assert show(set) == after
}

fn test_remove() {
	check_remove('2-8 b /9', 4, 6, 'b', '2-4 b, 6-8 b /9')!
	check_remove('2-8 b /9', 0, 4, 'b', '4-8 b /9')!
	check_remove('2-8 b /9', 6, 9, 'b', '2-6 b /9')!
	check_remove('2-8 b /9', 2, 8, 'b', '/9')!
	check_remove('2-8 b /9', 0, 2, 'b', '2-8 b /9')!
	check_remove('2-8 b /9', 8, 9, 'b', '2-8 b /9')!
	check_remove('2-8 b, 0-9 i /9', 0, 9, 'x', '2-8 b, 0-9 i /9')!
	check_remove('0-3 c=red, 3-6 c=blue!, 0-6 b /9', 2, 5, 'c',
		'0-6 b, 0-2 c=red, 5-6 c=blue! /9')!
}

fn check_toggle(before string, start int, end int, mark string, on bool, after string) ! {
	mut set := build(before)!
	result := set.toggle(start, end, parse_mark(mark))!
	assert result == on
	assert show(set) == after
}

fn test_toggle() {
	check_toggle('/9', 2, 8, 'b', true, '2-8 b /9')!
	check_toggle('2-8 b /9', 2, 8, 'b', false, '/9')!
	check_toggle('2-8 b /9', 4, 6, 'b', false, '2-4 b, 6-8 b /9')!

	// A range that is covered only in part is filled.
	check_toggle('2-8 b /9', 1, 8, 'b', true, '1-8 b /9')!
	check_toggle('2-8 b /9', 2, 9, 'b', true, '2-9 b /9')!
	check_toggle('0-3 b, 4-9 b /9', 0, 9, 'b', true, '0-9 b /9')!
	check_toggle('2-8 b /9', 8, 9, 'b', true, '2-9 b /9')!

	// Another value is another mark here. Another bias is not.
	check_toggle('2-8 c=red /9', 2, 8, 'c=blue', true, '2-8 c=blue /9')!
	check_toggle('0-3 c=red, 3-6 c=blue /9', 0, 6, 'c=red', true, '0-6 c=red /9')!
	check_toggle('2-8 b /9', 2, 8, 'b!', false, '/9')!
	check_toggle('0-3 b, 3-6 b!, 6-9 b* /9', 1, 8, 'b<', false, '0-1 b, 8-9 b* /9')!
	check_toggle('2-8 b, 2-8 i /9', 2, 8, 'i', false, '2-8 b /9')!
}

fn test_marks_at() {
	set := build('0-4 link=x!, 2-6 b, 4-5 c=red /8')!
	mut seen := []string{}
	for offset in 0 .. 9 {
		marks := set.marks_at(offset)!
		seen << show_marks(marks)
	}
	assert seen == ['link=x!', 'link=x!', 'b+link=x!', 'b+link=x!', 'b+c=red', 'b', '', '', '']
	full := build('0-8 b /8')!
	last := full.marks_at(7)!
	past := full.marks_at(8)!
	assert show_marks(last) == 'b' && past.len == 0
	before := marks_at_error(set, -1)
	after := marks_at_error(set, 9)
	assert before == bad_offset && after == bad_offset
}

fn check_runs(text string, expected string) ! {
	set := build(text)!
	runs := show_runs(set)!
	assert runs == expected
}

fn test_runs() {
	check_runs('/0', '')!
	check_runs('/8', '0-8')!
	check_runs('0-8 b /8', '0-8 b')!
	check_runs('2-4 b /8', '0-2, 2-4 b, 4-8')!
	check_runs('0-4 link=x!, 2-6 b, 4-5 c=red /8',
		'0-2 link=x!, 2-4 b+link=x!, 4-5 b+c=red, 5-6 b, 6-8')!
	check_runs('0-3 c=red, 3-6 c=blue, 1-5 b /6',
		'0-1 c=red, 1-3 b+c=red, 3-5 b+c=blue, 5-6 c=blue')!
	check_runs('0-3 b, 3-6 b! /6', '0-3 b, 3-6 b!')!
}

// check_runs_by_byte compares runs with marks_at, which looks at every span.
fn check_runs_by_byte(set SpanSet) ! {
	mut cuts := {
		0:             true
		set.doc_len(): true
	}
	for span in set.all() {
		cuts[span.start] = true
		cuts[span.end] = true
	}
	runs := set.runs()!
	assert runs.len == cuts.len - 1
	mut at := 0
	for run in runs {
		marks := set.marks_at(run.start)!
		assert run.start == at && run.end > at && cuts[run.start] && cuts[run.end]
		assert run.marks == marks
		at = run.end
	}
	assert at == set.doc_len()
}

fn test_runs_match_marks_at() {
	// A fixed sequence of applied and removed marks, with many keys open at once.
	mut set := new_set(97)!
	mut seed := u32(1)
	for i in 0 .. 400 {
		seed = seed * 1103515245 + 12345
		start := int((seed >> 8) % 97)
		end := start + 1 + int((seed >> 16) % u32(97 - start))
		key := 'k${(seed >> 4) % 13}'
		if i % 3 == 2 {
			set.remove(start, end, key)!
		} else {
			set.apply(start, end, Mark{ key: key, value: '${i % 4}' })!
		}
		check_runs_by_byte(set)!
	}
}

fn test_runs_of_a_full_set() {
	keys := ['a', 'b', 'c', 'd']
	each := max_spans / keys.len
	mut items := []Span{cap: max_spans}
	for k, key in keys {
		for i in 0 .. each {
			items << Span{5 * i + k, 5 * i + k + 3, Mark{ key: key }}
		}
	}
	set := SpanSet{
		initialized: true
		size:        5 * each + 3
		items:       items
	}
	assert set.len() == max_spans
	check_runs_by_byte(set)!
}

fn check_edit(before string, start int, end int, new_len int, after string) ! {
	mut set := build(before)!
	set.map_edit(start, end, new_len)!
	assert show(set) == after
}

fn test_insertions() {
	for mark in ['b', 'b!', 'b<', 'b*'] {
		check_edit('3-6 ${mark} /9', 2, 2, 2, '5-8 ${mark} /11')!
		check_edit('3-6 ${mark} /9', 4, 4, 2, '3-8 ${mark} /11')!
		check_edit('3-6 ${mark} /9', 7, 7, 2, '3-6 ${mark} /11')!
		for at in 0 .. 10 {
			check_edit('3-6 ${mark} /9', at, at, 0, '3-6 ${mark} /9')!
		}
	}
	check_edit('3-6 b! /9', 3, 3, 2, '5-8 b! /11')!
	check_edit('3-6 b! /9', 6, 6, 2, '3-6 b! /11')!
	check_edit('3-6 b /9', 3, 3, 2, '5-8 b /11')!
	check_edit('3-6 b /9', 6, 6, 2, '3-8 b /11')!
	check_edit('3-6 b< /9', 3, 3, 2, '3-8 b< /11')!
	check_edit('3-6 b< /9', 6, 6, 2, '3-6 b< /11')!
	check_edit('3-6 b* /9', 3, 3, 2, '3-8 b* /11')!
	check_edit('3-6 b* /9', 6, 6, 2, '3-8 b* /11')!

	// Both ends of the document.
	check_edit('0-4 b* /4', 0, 0, 1, '0-5 b* /5')!
	check_edit('0-4 b! /4', 0, 0, 1, '1-5 b! /5')!
	check_edit('0-4 b /4', 4, 4, 1, '0-5 b /5')!
	check_edit('/0', 0, 0, 3, '/3')!
}

fn test_insertions_between_spans() {
	// Neither span takes the text, then the first, the second, and both, where the first gets it.
	check_edit('0-3 c=red!, 3-6 c=blue! /6', 3, 3, 2, '0-3 c=red!, 5-8 c=blue! /8')!
	check_edit('0-3 c=red, 3-6 c=blue /6', 3, 3, 2, '0-5 c=red, 5-8 c=blue /8')!
	check_edit('0-3 c=red!, 3-6 c=blue< /6', 3, 3, 2, '0-3 c=red!, 3-8 c=blue< /8')!
	check_edit('0-3 c=red, 3-6 c=blue< /6', 3, 3, 2, '0-5 c=red, 5-8 c=blue< /8')!
	check_edit('0-3 c=red*, 3-6 c=blue* /6', 3, 3, 2, '0-5 c=red*, 5-8 c=blue* /8')!
	check_edit('0-3 b, 3-6 b* /6', 3, 3, 2, '0-5 b, 5-8 b* /8')!

	// Spans with different keys can both take it.
	check_edit('0-3 b, 3-6 i< /6', 3, 3, 2, '0-5 b, 3-8 i< /8')!
}

fn test_deletions_and_replacements() {
	for mark in ['b', 'b!', 'b<', 'b*'] {
		check_edit('3-6 ${mark} /9', 0, 3, 1, '1-4 ${mark} /7')!
		check_edit('3-6 ${mark} /9', 6, 9, 1, '3-6 ${mark} /7')!
		check_edit('3-6 ${mark} /9', 4, 5, 3, '3-8 ${mark} /11')!
		check_edit('3-6 ${mark} /9', 4, 5, 0, '3-5 ${mark} /8')!
		check_edit('3-6 ${mark} /9', 2, 4, 1, '3-5 ${mark} /8')!
		check_edit('3-6 ${mark} /9', 3, 4, 2, '5-7 ${mark} /10')!
		check_edit('3-6 ${mark} /9', 5, 8, 1, '3-5 ${mark} /7')!
		check_edit('3-6 ${mark} /9', 5, 6, 2, '3-5 ${mark} /10')!
		check_edit('3-6 ${mark} /9', 3, 6, 4, '/10')!
		check_edit('3-6 ${mark} /9', 0, 9, 9, '/9')!
	}

	// Deleting what was between equal marks joins them. Replacing it does not.
	check_edit('0-3 b, 5-8 b /9', 3, 5, 0, '0-6 b /7')!
	check_edit('0-3 b, 5-8 b /9', 2, 6, 0, '0-4 b /5')!
	check_edit('0-3 b, 5-8 b /9', 3, 5, 1, '0-3 b, 4-7 b /8')!
	check_edit('0-3 c=red, 3-5 c=blue, 5-8 c=red /9', 3, 5, 0, '0-6 c=red /7')!
	check_edit('0-3 b, 5-8 b! /9', 3, 5, 0, '0-3 b, 3-6 b! /7')!
	check_edit('0-3 b, 5-8 i /9', 3, 5, 0, '0-3 b, 3-6 i /7')!
}

// The next two tests try everything on short texts, written with one letter for each byte:
// the value of the key c there, or '-'. painted makes a set from the letters byte by byte.
fn painted(letters string, bias Bias) !SpanSet {
	mut set := new_set(letters.len)!
	for i in 0 .. letters.len {
		letter := letters[i..i + 1]
		if letter != '-' {
			set.apply(i, i + 1, Mark{ key: 'c', value: letter, bias: bias })!
		}
	}
	return set
}

// check_letters expects the letters from marks_at, and one span and one run for each stretch
// of equal letters.
fn check_letters(set SpanSet, letters string) ! {
	mut seen := ''
	for offset in 0 .. set.doc_len() {
		marks := set.marks_at(offset)!
		letter := if marks.len == 0 { '-' } else { marks[0].value }
		seen += letter
	}
	assert seen == letters
	mut stretches := []string{}
	mut start := 0
	for i in 1 .. letters.len + 1 {
		if i == letters.len || letters[i] != letters[start] {
			stretches << '${start}-${i} ${letters[start..start + 1]}'
			start = i
		}
	}
	mut stored := []string{}
	for span in set.all() {
		stored << '${span.start}-${span.end} ${span.mark.value}'
	}
	mut flat := []string{}
	for run in set.runs()! {
		value := if run.marks.len == 0 { '-' } else { run.marks[0].value }
		flat << '${run.start}-${run.end} ${value}'
	}
	marked := stretches.filter(!it.ends_with('-'))
	assert flat == stretches
	assert stored == marked
}

// all_letters returns every text of four letters out of '-', 'r' and 'g'.
fn all_letters() []string {
	mut texts := []string{}
	for a in ['-', 'r', 'g'] {
		for b in ['-', 'r', 'g'] {
			for c in ['-', 'r', 'g'] {
				for d in ['-', 'r', 'g'] {
					text := a + b + c + d
					texts << text
				}
			}
		}
	}
	return texts
}

fn test_every_change_of_a_short_text() {
	red_mark := Mark{ key: 'c', value: 'r' }
	for before in all_letters() {
		base := painted(before, .expand_right)!
		for start in 0 .. 4 {
			for end in start + 1 .. 5 {
				red := before[..start] + 'r'.repeat(end - start) + before[end..]
				bare := before[..start] + '-'.repeat(end - start) + before[end..]
				mut applied := base
				applied.apply(start, end, red_mark)!
				check_letters(applied, red)!
				mut removed := base
				removed.remove(start, end, 'c')!
				check_letters(removed, bare)!
				mut toggled := base
				on := toggled.toggle(start, end, red_mark)!
				expected := if before == red { bare } else { red }
				assert on == (before != red)
				check_letters(toggled, expected)!
			}
		}
		check_letters(base, before)!
	}
}

// new_letter works out from the letters alone what the text put in place of start..end gets.
fn new_letter(before string, start int, end int, bias Bias) string {
	left := if start > 0 { before[start - 1..start] } else { '-' }
	right := if end < before.len { before[end..end + 1] } else { '-' }
	if left == right && before[start..end] == left.repeat(end - start) {
		return left
	}
	if start < end {
		return '-'
	}
	if left != '-' && (bias == .expand_right || bias == .expand_both) {
		return left
	}
	return if bias == .expand_left || bias == .expand_both { right } else { '-' }
}

fn test_every_edit_of_a_short_text() {
	for bias in [Bias.exclusive, .expand_left, .expand_right, .expand_both] {
		for before in all_letters() {
			base := painted(before, bias)!
			for start in 0 .. 5 {
				for end in start .. 5 {
					letter := new_letter(before, start, end, bias)
					for new_len in 0 .. 3 {
						mut edited := base
						edited.map_edit(start, end, new_len)!
						after := before[..start] + letter.repeat(new_len) + before[end..]
						assert edited.doc_len() == after.len
						check_letters(edited, after)!
					}
				}
			}
			check_letters(base, before)!
		}
	}
}

fn test_rejected_ranges_change_nothing() {
	before := '2-6 b, 4-8 c=red /9'
	mut set := build(before)!
	for pair in [[-1, 3], [3, 3], [0, 0], [9, 9], [5, 4], [8, 10], [9, 10], [-2, -1]] {
		applying := apply_error(mut set, pair[0], pair[1], Mark{ key: 'b' })
		removing := remove_error(mut set, pair[0], pair[1], 'b')
		toggling := toggle_error(mut set, pair[0], pair[1], Mark{ key: 'b' })
		assert applying == bad_range && removing == bad_range && toggling == bad_range
		assert show(set) == before
	}
	for pair in [[-1, 3], [5, 4], [8, 10], [10, 10], [-1, -1]] {
		editing := edit_error(mut set, pair[0], pair[1], 1)
		assert editing == bad_edit && show(set) == before
	}
	negative := edit_error(mut set, 2, 4, -1)
	assert negative == 'spans: new_len must not be negative' && show(set) == before
}

fn test_document_length_limit() {
	mut set := new_set(max_int)!
	set.apply(max_int - 2, max_int, Mark{ key: 'b' })!
	before := show(set)
	inserting := edit_error(mut set, 0, 0, 1)
	appending := edit_error(mut set, max_int, max_int, max_int)
	replacing := edit_error(mut set, 0, 1, 2)
	assert inserting == too_long && appending == too_long && replacing == too_long
	assert show(set) == before
	set.map_edit(0, 1, 1)!
	assert show(set) == before
	set.map_edit(0, max_int - 2, 0)!
	assert show(set) == '0-2 b /2'
	set.map_edit(0, 0, max_int - 2)!
	assert show(set) == before
	set.map_edit(0, max_int, max_int)!
	assert set.len() == 0 && set.doc_len() == max_int
}

fn test_span_limit() {
	end := 3 * max_spans
	mut set := new_set(end + 1)!
	for i in 0 .. max_spans {
		set.apply(3 * i, 3 * i + 2, Mark{ key: 'b' })!
	}
	assert max_spans == 4096 && set.len() == 4096
	before := set.all()

	// Each of these needs one span more: a separate one, another key, or a piece left over.
	separate := apply_error(mut set, end, end + 1, Mark{ key: 'b' })
	other_key := toggle_error(mut set, 0, 1, Mark{ key: 'i' })
	left_over := apply_error(mut set, 0, 1, Mark{ key: 'b', value: 'x' })
	assert separate == too_many && other_key == too_many && left_over == too_many
	assert set.all() == before

	// Joining two spans makes room for one, and then a split needs too many.
	mut wide := set
	wide.apply(2, 3, Mark{ key: 'b' })!
	assert wide.len() == 4095
	wide.apply(end, end + 1, Mark{ key: 'b' })!
	full := wide.all()
	removing := remove_error(mut wide, 2, 3, 'b')
	toggling := toggle_error(mut wide, 2, 3, Mark{ key: 'b' })
	assert full.len == 4096 && removing == too_many && toggling == too_many
	assert wide.all() == full

	// A full set still takes whatever needs no more spans.
	set.apply(0, 2, Mark{ key: 'b', value: 'x' })!
	set.remove(0, 1, 'b')!
	set.map_edit(0, 1, 3)!
	first := set.all()[0]
	assert set.len() == 4096 && first.start == 3 && first.end == 4 && first.mark.value == 'x'
}

// check_key_rejected tries a bad key in all three calls. Comparing whole messages also shows
// that they never repeat the key.
fn check_key_rejected(key string, reason string) ! {
	mut set := build('0-4 b /4')!
	applying := apply_error(mut set, 0, 2, Mark{ key: key })
	removing := remove_error(mut set, 0, 2, key)
	toggling := toggle_error(mut set, 0, 2, Mark{ key: key })
	assert applying == 'spans: key ${reason}'
	assert removing == 'spans: key ${reason}'
	assert toggling == 'spans: key ${reason}'
	assert show(set) == '0-4 b /4'
}

fn check_value_rejected(value string, reason string) ! {
	mut set := build('0-4 b /4')!
	applying := apply_error(mut set, 0, 2, Mark{ key: 'b', value: value })
	toggling := toggle_error(mut set, 0, 2, Mark{ key: 'b', value: value })
	assert applying == 'spans: value ${reason}'
	assert toggling == 'spans: value ${reason}'
	assert show(set) == '0-4 b /4'
}

// check_both_rejected puts bad alone, at the end and in the middle of a key and a value.
fn check_both_rejected(bad string, reason string) ! {
	for candidate in [bad, 'ok' + bad, 'ok' + bad + 'x'] {
		check_key_rejected(candidate, reason)!
		check_value_rejected(candidate, reason)!
	}
}

fn check_value_accepted(value string) ! {
	mut set := new_set(4)!
	set.apply(0, 2, Mark{ key: 'k', value: value })!
	assert set.all()[0].mark.value == value
}

// The three loops hold all 25 White_Space code points: 17 that only keys refuse, the two
// separators and six controls.
fn test_white_space() {
	for code in [0x20, 0xa0, 0x1680, 0x2000, 0x2001, 0x2002, 0x2003, 0x2004, 0x2005, 0x2006, 0x2007,
		0x2008, 0x2009, 0x200a, 0x202f, 0x205f, 0x3000] {
		space := rune(code).str()
		for key in [space, 'key' + space, space + 'key', 'key' + space + 'x'] {
			check_key_rejected(key, 'must not contain white space')!
			check_value_accepted(key)!
		}
	}
	for code in [0x2028, 0x2029] {
		check_both_rejected(rune(code).str(), 'must not contain line or paragraph separators')!
	}
	for code in [0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x85] {
		check_both_rejected(rune(code).str(), 'must not contain control characters')!
	}
	check_key_rejected('', 'must not be empty')!
	check_value_accepted('')!
}

fn test_controls_and_malformed_utf8() {
	for code in 0 .. 0xa0 {
		if code < 0x20 || code >= 0x7f {
			check_both_rejected(rune(code).str(), 'must not contain control characters')!
		}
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
		check_both_rejected(bytes.bytestr(), 'must be valid UTF-8')!
	}
}

fn test_accepted_neighbors_and_lengths() {
	// Neighbors of every rejected range, and the edges of each UTF-8 width.
	for code in [0x21, 0x7e, 0xa1, 0x7ff, 0x800, 0x167f, 0x1681, 0x1fff, 0x200b, 0x2027, 0x202a,
		0x202e, 0x2030, 0x205e, 0x2060, 0x2fff, 0x3001, 0xd7ff, 0xe000, 0xffff, 0x10000, 0x10ffff] {
		name := rune(code).str()
		mut set := new_set(4)!
		on := set.toggle(0, 4, Mark{ key: name, value: name })!
		assert on && set.all()[0].mark.key == name && set.all()[0].mark.value == name
		set.remove(0, 4, name)!
		assert set.len() == 0
	}

	// Lengths count bytes: this character takes two.
	long_key := rune(0xe9).str().repeat(64)
	long_value := rune(0xe9).str().repeat(256)
	assert long_key.len == max_key_len && long_value.len == max_value_len
	mut set := new_set(4)!
	set.apply(0, 4, Mark{ key: long_key, value: long_value })!
	assert set.len() == 1
	set.remove(0, 4, long_key)!
	assert set.len() == 0
	check_key_rejected(long_key + 'x', 'must not be longer than 128 bytes')!
	check_value_rejected(long_value + 'x', 'must not be longer than 512 bytes')!
}

// Each change gets a fresh copy, so no earlier change has already separated its storage.
fn test_every_change_leaves_the_original_alone() {
	before := '0-2 b, 4-6 b, 0-6 c=red, 1-5 link=x! /8'
	base := build(before)!

	mut recolored := base
	recolored.apply(0, 6, Mark{ key: 'c', value: 'blue' })!
	assert show(recolored) == '0-2 b, 4-6 b, 0-6 c=blue, 1-5 link=x! /8' && show(base) == before

	mut added := base
	mut also_added := base
	added.apply(6, 8, Mark{ key: 'z' })!
	also_added.apply(6, 7, Mark{ key: 'z', value: '2' })!
	assert show(added) == '0-2 b, 4-6 b, 0-6 c=red, 1-5 link=x!, 6-8 z /8' && show(base) == before
	assert show(also_added) == '0-2 b, 4-6 b, 0-6 c=red, 1-5 link=x!, 6-7 z=2 /8'

	mut filled := base
	filled.apply(2, 4, Mark{ key: 'b' })!
	assert show(filled) == '0-6 b, 0-6 c=red, 1-5 link=x! /8' && show(base) == before

	mut trimmed := base
	trimmed.remove(0, 1, 'b')!
	assert show(trimmed) == '1-2 b, 4-6 b, 0-6 c=red, 1-5 link=x! /8' && show(base) == before

	mut split := base
	split.remove(2, 3, 'c')!
	assert show(split) == '0-2 b, 4-6 b, 0-2 c=red, 3-6 c=red, 1-5 link=x! /8'
	assert show(base) == before

	mut toggled_on := base
	on := toggled_on.toggle(0, 6, Mark{ key: 'c', value: 'blue' })!
	assert on && show(toggled_on) == show(recolored) && show(base) == before

	mut toggled_off := base
	off := toggled_off.toggle(0, 1, Mark{ key: 'b' })!
	assert !off && show(toggled_off) == show(trimmed) && show(base) == before

	mut inserted := base
	inserted.map_edit(0, 0, 1)!
	assert show(inserted) == '1-3 b, 5-7 b, 1-7 c=red, 2-6 link=x! /9' && show(base) == before

	mut deleted := base
	deleted.map_edit(2, 4, 0)!
	assert show(deleted) == '0-4 b, 0-4 c=red, 1-3 link=x! /6' && show(base) == before
}

fn test_returned_arrays_are_copies() {
	before := '0-2 b, 1-4 c=red /4'
	set := build(before)!
	mut all := set.all()
	all[0] = Span{0, 4, Mark{ key: 'changed' }}
	mut marks := set.marks_at(1)!
	marks[0] = Mark{ key: 'changed' }
	mut runs := set.runs()!
	runs[0] = Run{ start: 0, end: 4 }
	assert show(set) == before
	again := show_runs(set)!
	assert again == '0-1 b, 1-2 b+c=red, 2-4 c=red'
}

fn check_fails_closed(unusable SpanSet) {
	mut set := unusable
	applying := apply_error(mut set, 0, 1, Mark{ key: 'b' })
	removing := remove_error(mut set, 0, 1, 'b')
	toggling := toggle_error(mut set, 0, 1, Mark{ key: 'b' })
	editing := edit_error(mut set, 0, 0, 1)
	looking := marks_at_error(set, 0)
	flattening := runs_error(set)
	assert applying == not_constructed && removing == not_constructed
	assert toggling == not_constructed && editing == not_constructed
	assert looking == not_constructed && flattening == not_constructed
	assert set.doc_len() == 0 && set.len() == 0 && set.all().len == 0
}

fn test_zero_value_fails_closed() {
	check_fails_closed(SpanSet{})
}

fn test_json_decoding_cannot_fill_in_a_set() {
	items := '[{"start":0,"end":9,"mark":{"key":"b","value":"forged"}}]'
	decoded := json2.decode[SpanSet]('{"initialized":true,"size":5,"items":${items}}')!
	check_fails_closed(decoded)
}
