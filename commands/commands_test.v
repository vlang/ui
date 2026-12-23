module main

import commands
import x.json2

fn command(id string, title string) commands.CommandSpec {
	return commands.CommandSpec{ id: id, title: title }
}

fn registry_of(specs []commands.CommandSpec) !commands.Registry {
	mut r := commands.new_registry()
	for spec in specs {
		r.register(spec)!
	}
	return r
}

fn ids(hits []commands.SearchHit) []string {
	return hits.map(it.command.id)
}

fn spans(hit commands.SearchHit) string {
	return hit.title_spans.map('${it.start}-${it.end}').join(' ')
}

// register_error returns the message of a rejected registration, or '' when it succeeded.
fn register_error(mut r commands.Registry, spec commands.CommandSpec) string {
	r.register(spec) or { return err.msg() }
	return ''
}

fn record_fails(mut r commands.Registry, id string, now_ms i64) bool {
	r.record_use(id, now_ms) or { return true }
	return false
}

fn disable_fails(mut r commands.Registry, id string) bool {
	r.set_disabled(id, true) or { return true }
	return false
}

fn search_fails(r commands.Registry, query string, context []string, limit int) bool {
	r.search(query, context, false, limit) or { return true }
	return false
}

// unregister_error returns the message of a failed call, or '' when it returned a bool.
fn unregister_error(mut r commands.Registry, id string) string {
	r.unregister(id) or { return err.msg() }
	return ''
}

fn available_error(r commands.Registry, id string) string {
	r.is_available(id, []) or { return err.msg() }
	return ''
}

fn check_unusable(registry commands.Registry) {
	mut zero := registry
	assert zero.count() == 0
	assert register_error(mut zero, command('a', 'A')) != ''
	assert record_fails(mut zero, 'a', 0)
	assert disable_fails(mut zero, 'a')
	assert search_fails(zero, '', [], 0)
	assert unregister_error(mut zero, 'a') != ''
	assert available_error(zero, 'a') != ''
	if _ := zero.get('a') {
		assert false
	}
	assert zero.count() == 0
}

fn test_zero_value_and_json_decoding_fail_closed() {
	check_unusable(commands.Registry{})
	for payload in [
		'{"initialized":true}',
		'{"entries":[{"command":{"id":"a","title":"A"}}]}',
		'{"initialized":true,"clock_ms":-5,"entries":[{"command":{"id":"bad id","title":""}}]}',
	] {
		check_unusable(json2.decode[commands.Registry](payload)!)
	}
}

fn test_lookups_refuse_malformed_ids_and_change_nothing() {
	mut r := registry_of([command('a', 'Alpha'), command('b', 'Bravo'), command('c', 'Charlie')])!
	r.record_use('b', 10)!
	r.record_use('c', 20)!
	before := r.search('', [], true, 0)!
	for bad in [
		'',
		' ',
		'secret id',
		' a',
		'a ',
		'secret\t',
		'secret\n',
		'secret' + rune(0x85).str(),
		'secret' + rune(0x3000).str(),
		'secret' + rune(0x2028).str(),
		'secret' + [u8(0xc2)].bytestr(),
		'secret' + [u8(0xff)].bytestr(),
		'secret' + [u8(0xed), 0xa0, 0x80].bytestr(),
		'secret'.repeat(commands.max_text_len),
		'x'.repeat(commands.max_text_len + 1),
	] {
		for message in [unregister_error(mut r, bad), available_error(r, bad)] {
			assert message.starts_with('commands: id ') && !message.contains('secret')
		}
		assert r.count() == 3
		assert r.search('', [], true, 0)! == before
	}

	// A well-formed id that is not registered, even at the maximum length, is no error.
	for missing in ['missing', 'x'.repeat(commands.max_text_len)] {
		removed := r.unregister(missing)!
		assert !removed
		assert !r.is_available(missing, [])!
	}
	assert r.search('', [], true, 0)! == before
	assert ids(before) == ['c', 'b', 'a']
}

fn test_bad_text_is_refused_without_echo() {
	mut r := registry_of([command('keep', 'Keep')])!
	malformed := [
		[u8(0xc2)], // Truncated at the end of the string.
		[u8(0xe2), 0x82],
		[u8(0xf0), 0x9f, 0x98],
		[u8(0x80)], // A stray continuation byte.
		[u8(0xc0), 0xaf], // Overlong forms.
		[u8(0xe0), 0x80, 0xaf],
		[u8(0xf0), 0x80, 0x80, 0xaf],
		[u8(0xed), 0xa0, 0x80], // The first surrogate.
		[u8(0xf4), 0x90, 0x80, 0x80], // Above U+10FFFF.
		[u8(0xf8), 0x88, 0x80, 0x80, 0x80],
		[u8(0xc3), 0x28], // A lead byte without its continuation.
		[u8(0x00)],
		[u8(0x1f)],
		[u8(0x7f)],
		[u8(0xc2), 0x80], // The first and last C1 controls.
		[u8(0xc2), 0x9f],
		[u8(0xe2), 0x80, 0xa8], // U+2028 and U+2029.
		[u8(0xe2), 0x80, 0xa9],
	]
	for bytes in malformed {
		bad := 'secret' + bytes.bytestr()
		for spec in [
			command(bad, 'T'),
			command('x', bad),
			commands.CommandSpec{ id: 'x', title: 'T', category: bad },
			commands.CommandSpec{ id: 'x', title: 'T', shortcut: bad },
			commands.CommandSpec{ id: 'x', title: 'T', keywords: [bad] },
			commands.CommandSpec{ id: 'x', title: 'T', when_all: [bad] },
			commands.CommandSpec{ id: 'x', title: 'T', when_not: [bad] },
		] {
			message := register_error(mut r, spec)
			assert message != '' && !message.contains('secret')
		}
		assert search_fails(r, bad, [], 0)
		assert search_fails(r, '', [bad], 0)
	}

	// All 25 White_Space code points are refused in ids and tags, and alone as a title.
	mut spaces := [0x20, 0x85, 0xa0, 0x1680, 0x2028, 0x2029, 0x202f, 0x205f, 0x3000]
	for code in 0x09 .. 0x0e {
		spaces << code
	}
	for code in 0x2000 .. 0x200b {
		spaces << code
	}
	assert spaces.len == 25
	for code in spaces {
		space := rune(code).str()
		bad := 'a${space}b'
		for spec in [
			command(bad, 'T'),
			command('x', space),
			commands.CommandSpec{ id: 'x', title: 'T', when_all: [bad] },
			commands.CommandSpec{ id: 'x', title: 'T', when_not: [bad] },
		] {
			assert register_error(mut r, spec) != ''
		}
		assert search_fails(r, '', [bad], 0)
	}

	// Blank names, a contradictory tag and a duplicate id.
	for spec in [
		command('', 'T'),
		command('x', ''),
		commands.CommandSpec{ id: 'x', title: 'T', keywords: [' '] },
		commands.CommandSpec{ id: 'x', title: 'T', when_all: [''] },
		commands.CommandSpec{ id: 'x', title: 'T', when_not: [''] },
		commands.CommandSpec{ id: 'x', title: 'T', when_all: ['a', 'b'], when_not: ['c', 'b'] },
		command('keep', 'Other'),
	] {
		assert register_error(mut r, spec) != ''
	}
	assert r.count() == 1 && r.get('keep')!.title == 'Keep'

	// Neighbors of white space and code points at the edges of the valid ranges are accepted.
	for code in [0xa1, 0x167f, 0x1681, 0x1fff, 0x200b, 0x2027, 0x202a, 0x3001, 0x7ff, 0x800, 0xd7ff,
		0xe000, 0xffff, 0x10000, 0x10ffff] {
		text := rune(code).str()
		r.register(command(text, text))!
		assert r.get(text)!.title == text
	}
}

fn test_limits_accept_the_maximum_and_refuse_one_more() {
	mut r := commands.new_registry()
	full := 'x'.repeat(commands.max_text_len)
	over := full + 'x'
	tags := []string{len: commands.max_tags + 1, init: 'on${index}'}
	nots := []string{len: commands.max_tags + 1, init: 'off${index}'}
	words := []string{len: commands.max_keywords + 1, init: 'word${index}'}
	r.register(commands.CommandSpec{
		id:       full
		title:    full
		category: full
		shortcut: full
		keywords: words[..commands.max_keywords]
		when_all: tags[..commands.max_tags]
		when_not: nots[..commands.max_tags]
	})!
	for spec in [
		command(over, 'T'),
		command('y', over),
		commands.CommandSpec{ id: 'y', title: 'T', category: over },
		commands.CommandSpec{ id: 'y', title: 'T', shortcut: over },
		commands.CommandSpec{ id: 'y', title: 'T', keywords: words },
		commands.CommandSpec{ id: 'y', title: 'T', when_all: tags },
		commands.CommandSpec{ id: 'y', title: 'T', when_not: nots },
	] {
		assert register_error(mut r, spec) != ''
	}
	assert r.count() == 1
	mut context := []string{len: commands.max_context_tags, init: 'on${index}'}
	assert r.is_available(full, context)!
	assert r.search('x'.repeat(commands.max_query_len), context, false, 0)!.len == 1
	assert search_fails(r, 'x'.repeat(commands.max_query_len + 1), context, 0)
	assert search_fails(r, '', context, -1)
	context << 'extra'
	assert search_fails(r, '', context, 0)
	if _ := r.is_available(full, context) {
		assert false
	}

	// Both multipliers are odd, so ids arrive shuffled and titles run against the id order.
	mut big := commands.new_registry()
	for i in 0 .. commands.max_commands {
		n := (i * 1237) % commands.max_commands
		t := (n * 789) % commands.max_commands
		big.register(command('c${n:04}', 'T${t:04}'))!
	}
	assert big.count() == commands.max_commands
	assert register_error(mut big, command('extra', 'Extra')) != ''
	assert big.count() == commands.max_commands
	titles := big.search('', [], false, 0)!.map(it.command.title)
	assert titles == []string{len: commands.max_commands, init: 'T${index:04}'}
	removed := big.unregister('c0000')!
	assert removed && big.count() == commands.max_commands - 1
	big.register(command('extra', 'Extra'))!
	assert ids(big.search('', [], false, 1)!) == ['extra']
}

fn test_lifecycle_and_logical_time() {
	mut r := registry_of([command('b', 'Bravo'), command('a', 'Alpha'), command('c', 'Charlie')])!
	missing := r.unregister('missing')!
	assert !missing && r.count() == 3
	assert disable_fails(mut r, 'missing')
	assert record_fails(mut r, 'missing', 5)
	assert record_fails(mut r, 'a', -1)
	if _ := r.get('missing') {
		assert false
	}

	// A use at time 0 ranks ahead of commands that were never used, which also shows that
	// the two rejected calls above did not move the clock.
	r.record_use('c', 0)!
	first := r.search('', [], false, 0)!
	assert ids(first) == ['c', 'a', 'b']
	assert first.map(it.last_used_ms) == [i64(0), -1, -1]
	assert first.map(it.use_count) == [i64(1), 0, 0]

	// The clock is shared by all commands, and equal times are accepted.
	r.record_use('b', 20)!
	r.record_use('a', 20)!
	assert record_fails(mut r, 'c', 19)
	r.record_use('b', 20)!
	second := r.search('', [], false, 0)!
	assert ids(second) == ['a', 'b', 'c']
	assert second.map(it.last_used_ms) == [i64(20), 20, 0]
	assert second.map(it.use_count) == [i64(1), 2, 1]

	// Disabling a command keeps its history, and unregistering it forgets the history.
	r.set_disabled('b', true)!
	disabled := r.get('b')!
	assert disabled.disabled && disabled.title == 'Bravo'
	assert r.search('', [], true, 0)![1].use_count == 2
	r.set_disabled('b', false)!
	assert ids(r.search('', [], false, 0)!) == ['a', 'b', 'c']
	removed := r.unregister('a')!
	assert removed && r.count() == 2
	r.register(command('a', 'Alpha'))!
	assert ids(r.search('', [], false, 0)!) == ['b', 'c', 'a']
	assert record_fails(mut r, 'a', 19)
}

fn test_context_and_disabled_filtering() {
	mut r := registry_of([
		commands.CommandSpec{ id: 'both', title: 'Both', when_all: ['editor', 'git'] },
		commands.CommandSpec{ id: 'calm', title: 'Calm', when_not: ['busy', 'modal'] },
		commands.CommandSpec{ id: 'off', title: 'Off', disabled: true },
		commands.CommandSpec{ id: 'offgit', title: 'Off Git', when_all: ['git'], disabled: true },
	])!
	assert !r.is_available('both', ['editor'])!
	assert !r.is_available('both', ['git'])!
	assert !r.is_available('both', ['Editor', 'git'])!
	assert r.is_available('both', ['x', 'git', 'editor', 'git'])!
	assert r.is_available('calm', [])!
	assert !r.is_available('calm', ['modal'])!
	assert !r.is_available('calm', ['busy'])!
	assert !r.is_available('off', [])!
	assert !r.is_available('missing', [])!
	assert ids(r.search('', [], false, 0)!) == ['calm']
	assert ids(r.search('', ['git', 'editor', 'modal'], false, 0)!) == ['both']
	assert ids(r.search('', ['modal'], true, 0)!) == ['off']
	assert ids(r.search('off', ['git'], true, 0)!) == ['off', 'offgit']
	assert r.search('off', ['git'], false, 0)!.len == 0
	r.set_disabled('off', false)!
	assert r.is_available('off', [])!
}

fn test_ranking_tiers_ties_and_limit() {
	// Ids run against the expected order, so no tier can pass on the id tie-break.
	r := registry_of([
		command('9', 'File'),
		command('8', 'File Open'),
		command('7', 'Save File'),
		commands.CommandSpec{ id: '6', title: 'Close', category: 'File' },
		commands.CommandSpec{ id: '5', title: 'Purge', keywords: ['none', 'files'] },
		commands.CommandSpec{ id: '4', title: 'Quit', category: 'All files' },
		command('3', 'Fix Line Endings'),
		command('2', 'Profile'),
		commands.CommandSpec{ id: '1', title: 'Run', keywords: ['profile'] },
		commands.CommandSpec{ id: '0', title: 'Zoom', shortcut: 'file' },
	])!
	hits := r.search('FILE', [], false, 0)!
	assert ids(hits) == ['9', '8', '7', '6', '5', '4', '3', '2', '1']
	assert spans(hits[2]) == '5-9'
	assert spans(hits[3]) == ''
	assert ids(r.search('file', [], false, 2)!) == ['9', '8']
	assert r.search('file', [], false, 100)!.len == 9
	assert r.search('filez', [], false, 0)!.len == 0

	// The id is searched, and title spans stay when another field scores higher.
	other := registry_of([
		command('git.push', 'Upload'),
		commands.CommandSpec{ id: 'x', title: 'Equalize Bitrate', keywords: ['quit'] },
		command('a', 'Equalize Bitrate'),
	])!
	assert ids(other.search('push', [], false, 0)!) == ['git.push']
	quit := other.search('quit', [], false, 0)!
	assert ids(quit) == ['x', 'a']
	assert spans(quit[0]) == '1-3 10-12' && spans(quit[1]) == '1-3 10-12'

	// Equal scores fall back to the last use and then to the id, never to the title.
	mut tied := registry_of([command('c', 'Open A'), command('b', 'Open B'), command('a', 'Open C')])!
	assert ids(tied.search('open', [], false, 0)!) == ['a', 'b', 'c']
	tied.record_use('b', 1)!
	tied.record_use('c', 2)!
	assert ids(tied.search('open', [], false, 0)!) == ['c', 'b', 'a']

	// A query of white space counts as blank: title first, then id.
	same := registry_of([command('b', 'Same'), command('a', 'Same'), command('c', 'Early')])!
	blank := ' ' + rune(0x3000).str()
	assert ids(same.search(blank, [], false, 0)!) == ['c', 'a', 'b']
}

fn test_loose_scoring_word_starts_and_spans() {
	runs := registry_of([command('2', 'xabxc'), command('1', 'xaxbxc')])!
	assert ids(runs.search('abc', [], false, 0)!) == ['2', '1']
	for separator in [' ', '-', '_', '/', ':', '.'] {
		words := registry_of([command('2', 'x${separator}ab'), command('1', 'xab')])!
		assert ids(words.search('ab', [], false, 0)!) == ['2', '1']
	}
	comma := registry_of([command('2', 'x,ab'), command('1', 'xab')])!
	assert ids(comma.search('ab', [], false, 0)!) == ['1', '2']

	for row in [
		['cp', 'Scope Copy Path', '6-7 11-12'], // Word starts, not the first c and p.
		['abc', 'a xabc', '3-6'], // One run, not the first a.
		['a', 'xaxa', '1-2'], // Equal scores end early,
		['ab', 'xaxaxb', '1-2 5-6'], // start early,
		['abc', 'xabxbc', '1-2 4-6'], // and prefer the run that ends later.
		[' SAVE  fi ', 'Save File', '0-4 5-7'],
		['savefile', 'Save File', '0-4 5-9'],
		['É', 'ÉtÉ', '0-2'],
		['té', 'Été', '2-5'],
		['é', 'Café', '3-5'],
	] {
		r := registry_of([command('0', row[1])])!
		hits := r.search(row[0], [], false, 0)!
		assert hits.len == 1 && spans(hits[0]) == row[2]
	}

	// Every a and the b start a word, so all alignments tie and the first 64 a's must win.
	// The same text in fields without spans scores without the title bonus.
	long := 'a-'.repeat(127) + 'b'
	mut want := []string{len: 64, init: '${2 * index}-${2 * index + 1}'}
	want << '254-255'
	repeated := registry_of([
		command('title', long),
		commands.CommandSpec{ id: 'keyword', title: 'None', keywords: ['none', long] },
		commands.CommandSpec{ id: 'category', title: 'None', category: long },
	])!
	tied := repeated.search('a'.repeat(64) + 'b', [], false, 0)!
	assert ids(tied) == ['title', 'category', 'keyword']
	assert tied.map(it.score) == [30_780, 10_780, 10_780]
	assert spans(tied[0]) == want.join(' ')
	assert tied[1].title_spans.len == 0 && tied[2].title_spans.len == 0
	assert repeated.search('a'.repeat(128) + 'b', [], false, 0)!.len == 0

	// Only ASCII case folds, order matters, and bytes of two characters never combine.
	for row in [['É', 'é'], ['ba', 'Abc'], ['é', 'ã©']] {
		r := registry_of([command('0', row[1])])!
		assert r.search(row[0], [], false, 0)!.len == 0
	}
}

fn test_value_copies_and_results_are_independent() {
	mut base := registry_of([command('a', 'Alpha'), command('b', 'Bravo'), command('c', 'Charlie')])!
	base.record_use('b', 10)!
	before := base.search('', [], true, 0)!
	mut registered := base
	registered.register(command('aa', 'New'))!
	assert registered.count() == 4 && base.search('', [], true, 0)! == before
	mut unregistered := base
	removed := unregistered.unregister('a')!
	assert removed && unregistered.count() == 2 && base.search('', [], true, 0)! == before
	mut disabled := base
	disabled.set_disabled('a', true)!
	assert disabled.get('a')!.disabled && base.search('', [], true, 0)! == before
	mut used := base
	used.record_use('c', 99)!
	assert ids(used.search('', [], true, 1)!) == ['c']
	assert base.search('', [], true, 0)! == before
	base.record_use('a', 10)! // The later clock of the copy stayed in the copy.

	// Writing through the caller's arrays or returned arrays must not reach the registry.
	spec := commands.CommandSpec{
		id:       'x'
		title:    'X'
		keywords: ['k']
		when_all: ['on']
		when_not: ['off']
	}
	r := registry_of([spec])!
	got := r.get('x')!
	hits := r.search('', ['on'], false, 0)!
	for source in [spec, got, hits[0].command] {
		mut keywords := unsafe { source.keywords }
		mut when_all := unsafe { source.when_all }
		mut when_not := unsafe { source.when_not }
		keywords[0] = 'changed'
		when_all[0] = 'changed'
		when_not[0] = 'changed'
		kept := r.get('x')!
		assert kept.keywords == ['k'] && kept.when_all == ['on'] && kept.when_not == ['off']
	}
}
