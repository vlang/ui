module logbuf

import x.json2

const bidi_points = [0x061c, 0x200e, 0x200f, 0x202a, 0x202b, 0x202c, 0x202d, 0x202e, 0x2066, 0x2067,
	0x2068, 0x2069]!
const space_points = [0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x20, 0x85, 0xa0, 0x1680, 0x2000, 0x2001, 0x2002,
	0x2003, 0x2004, 0x2005, 0x2006, 0x2007, 0x2008, 0x2009, 0x200a, 0x2028, 0x2029, 0x202f, 0x205f,
	0x3000]!

fn line(source string, message string) EntryInput {
	return EntryInput{
		level:   .info
		source:  source
		message: message
	}
}

fn filled(capacity int, max_pinned int, count int) !LogBuffer {
	mut b := new(capacity: capacity, max_pinned: max_pinned)!
	for i in 0 .. count {
		b.push(line('app', 'm${i + 1}'))!
	}
	return b
}

fn seqs(entries []Entry) []u64 {
	mut out := []u64{}
	for e in entries {
		out << e.seq
	}
	return out
}

fn held(b &LogBuffer) []u64 {
	page := b.query(Filter{}, 0, max_capacity_limit) or { return []u64{} }
	return seqs(page.entries)
}

// Every observable part of a buffer, for before and after comparisons.
fn state(b &LogBuffer) string {
	page := b.query(Filter{}, 0, max_capacity_limit) or { Page{} }
	counters := '${b.len()} ${b.pinned_count()} ${b.dropped_count()} ${b.next_seq()}'
	return '${counters} ${b.is_following()} ${b.unread_count()} ${page}'
}

fn push_fails(mut b LogBuffer, input EntryInput) bool {
	before := state(b)
	b.push(input) or { return state(b) == before }
	return false
}

fn query_fails(b &LogBuffer, f Filter, offset int, limit int) bool {
	b.query(f, offset, limit) or { return true }
	return false
}

fn filter_fails(b &LogBuffer, f Filter) bool {
	mut failures := []string{}
	b.next_match(f, 0, true) or { failures << err.msg() }
	b.prev_match(f, 9, true) or { failures << err.msg() }
	return failures.len == 2 && query_fails(b, f, 0, 1)
}

fn new_fails(opts Options) bool {
	new(opts) or { return true }
	return false
}

fn pin_fails(mut b LogBuffer, seq u64, pinned bool) bool {
	before := state(b)
	b.set_pinned(seq, pinned) or { return state(b) == before }
	return false
}

fn test_constants_and_options() {
	assert default_capacity == 1024
	assert max_capacity_limit == 16384
	assert default_max_pinned == 64
	assert max_pinned_limit == 512
	assert max_source_bytes == 64
	assert max_tag_bytes == 64
	assert max_tags_per_entry == 8
	assert max_message_bytes == 4096
	assert int(Level.trace) < int(Level.debug)
	assert int(Level.debug) < int(Level.info)
	assert int(Level.info) < int(Level.warn)
	assert int(Level.warn) < int(Level.error)
	b := new()!
	assert b.capacity == default_capacity
	assert b.max_pinned == default_max_pinned
	assert b.len() == 0
	assert b.is_following()
	assert b.next_seq() == 1
	assert !new_fails(capacity: 1, max_pinned: 0)
	assert !new_fails(capacity: 1, max_pinned: 1)
	assert !new_fails(capacity: max_capacity_limit, max_pinned: max_pinned_limit)
	assert new_fails(capacity: 0, max_pinned: 0)
	assert new_fails(capacity: -1, max_pinned: 0)
	assert new_fails(capacity: max_capacity_limit + 1)
	assert new_fails(max_pinned: -1)
	assert new_fails(max_pinned: max_pinned_limit + 1)
	assert new_fails(capacity: 4, max_pinned: 5)
	assert new_fails(capacity: 63)
}

fn test_push_stores_every_field() {
	mut b := new()!
	seq := b.push(
		timestamp_ms: 0xffffffffffffffff
		level:        .warn
		source:       'compiler'
		tags:         ['ci', 'link']
		message:      'a\tb\r\nc'
	)!
	assert seq == 1
	e := b.entry(seq) or { panic('missing') }
	assert e.seq == 1
	assert e.timestamp_ms == 0xffffffffffffffff
	assert e.level == .warn
	assert e.source == 'compiler'
	assert e.tags == ['ci', 'link']
	assert e.message == 'a\tb\r\nc'
	assert !e.pinned
	assert b.push(line('app', ''))! == 2
	assert b.next_seq() == 3
	assert b.len() == 2
	assert b.entry(0) == none
	assert b.entry(3) == none
}

fn test_size_limits() {
	mut b := new()!
	b.push(line('s'.repeat(max_source_bytes), 'x'.repeat(max_message_bytes)))!
	assert push_fails(mut b, line('s'.repeat(max_source_bytes + 1), ''))
	assert push_fails(mut b, line('', ''))
	assert push_fails(mut b, line('app', 'x'.repeat(max_message_bytes + 1)))
	assert push_fails(mut b, line('app', 'x'.repeat(max_message_bytes - 1) + 'é'))
	tags := ['a', 'b', 'c', 'd', 'e', 'f', 'g', 't'.repeat(max_tag_bytes)]
	b.push(source: 'app', tags: tags)!
	mut nine := tags.clone()
	nine << 'i'
	assert push_fails(mut b, EntryInput{ source: 'app', tags: nine })
	assert push_fails(mut b, EntryInput{ source: 'app', tags: [''] })
	assert push_fails(mut b, EntryInput{ source: 'app', tags: ['t'.repeat(max_tag_bytes + 1)] })
	assert push_fails(mut b, EntryInput{ source: 'app', tags: ['a', 'b', 'a'] })
	b.push(source: 'app', tags: ['a', 'A'])!
	assert b.next_seq() == 4
	// Filters share these limits, so the longest stored texts must stay searchable.
	longest := [Filter{ source: 's'.repeat(max_source_bytes) },
		Filter{ tag: 't'.repeat(max_tag_bytes) }, Filter{ query: 'x'.repeat(max_message_bytes) }]
	holders := [u64(1), 2, 1]
	for i, f in longest {
		page := b.query(f, 0, 1)!
		next := b.next_match(f, 0, false)!
		prev := b.prev_match(f, 4, false)!
		assert seqs(page.entries) == [holders[i]]
		assert next == nav_hit(holders[i], 0, 1)
		assert prev == nav_hit(holders[i], 0, 1)
	}
	too_long := [Filter{ source: 's'.repeat(max_source_bytes + 1) },
		Filter{ tag: 't'.repeat(max_tag_bytes + 1) },
		Filter{ query: 'x'.repeat(max_message_bytes + 1) }]
	for f in too_long {
		refused := filter_fails(b, f)
		assert refused
	}
}

fn assert_rejected_everywhere(mut b LogBuffer, bad string) {
	assert push_fails(mut b, line(bad, ''))
	assert push_fails(mut b, EntryInput{ source: 'app', tags: [bad] })
	assert push_fails(mut b, line('app', bad))
	assert filter_fails(b, Filter{ source: bad })
	assert filter_fails(b, Filter{ tag: bad })
	assert filter_fails(b, Filter{ query: bad })
}

fn assert_rejected_as_id(mut b LogBuffer, bad string) {
	assert push_fails(mut b, line(bad, ''))
	assert push_fails(mut b, EntryInput{ source: 'app', tags: [bad] })
	assert filter_fails(b, Filter{ source: bad })
	assert filter_fails(b, Filter{ tag: bad })
}

fn test_strict_utf8() {
	mut b := filled(8, 0, 1)!
	invalid := [[u8(0x80)], [u8(0xbf)], [u8(0xc0), 0xaf], [u8(0xc1), 0xbf], [u8(0xc3)],
		[u8(0xc3), 0x41], [u8(0xe0), 0x80, 0xaf], [u8(0xe2), 0x82], [u8(0xe2), 0x28, 0xa1],
		[u8(0xed), 0xa0, 0x80], [u8(0xed), 0xbf, 0xbf], [u8(0xf0), 0x80, 0x80, 0xaf],
		[u8(0xf0), 0x9f, 0x98], [u8(0xf4), 0x90, 0x80, 0x80], [u8(0xf5), 0x80, 0x80, 0x80],
		[u8(0xf8), 0x88, 0x80, 0x80, 0x80], [u8(0xfe)], [u8(0xff)], [u8(0xc3), 0xa9, 0xa9]]
	for bytes in invalid {
		assert_rejected_everywhere(mut b, bytes.bytestr())
		assert_rejected_everywhere(mut b, 'ok' + bytes.bytestr())
	}
	for point in [0xa1, 0x7ff, 0x800, 0xd7ff, 0xe000, 0xfffd, 0xffff, 0x10000, 0x10ffff] {
		text := rune(point).str()
		seq := b.push(source: text, tags: [text], message: text)!
		page := b.query(Filter{ source: text, tag: text, query: text }, 0, 9)!
		assert seq in seqs(page.entries)
	}
}

fn test_control_and_bidi_characters() {
	mut b := filled(8, 0, 1)!
	for point in 0 .. 0xa0 {
		if point >= 0x20 && point < 0x7f {
			continue
		}
		text := 'a' + [u8(point)].bytestr() + 'b'
		encoded := if point < 0x80 { text } else { 'a' + rune(point).str() + 'b' }
		if point in [0x09, 0x0a, 0x0d] {
			assert_rejected_as_id(mut b, encoded)
			b.push(line('app', encoded))!
			assert b.query(Filter{ query: encoded }, 0, 1)!.total_matches > 0
		} else {
			assert_rejected_everywhere(mut b, encoded)
		}
	}
	assert bidi_points.len == 12
	for point in bidi_points {
		assert_rejected_everywhere(mut b, 'a' + rune(point).str() + 'b')
	}
}

fn test_white_space_in_identifiers() {
	mut b := filled(64, 0, 1)!
	assert space_points.len == 25
	for point in space_points {
		text := 'a' + rune(point).str() + 'b'
		assert_rejected_as_id(mut b, text)
		// Printable spacing and line separators are ordinary message content.
		if point != 0x0b && point != 0x0c && point != 0x85 {
			b.push(line('app', text))!
		}
	}
	// Neighbors of refused ranges stay legal so the tables are not over-broad.
	for point in [0x21, 0x7e, 0xa1, 0x061b, 0x061d, 0x167f, 0x1681, 0x1fff, 0x200b, 0x200d, 0x2010,
		0x2027, 0x2030, 0x2060, 0x2065, 0x206a, 0x3001] {
		b.push(source: rune(point).str())!
	}
}

fn test_unnamed_level_is_refused() {
	mut b := filled(4, 0, 1)!
	for raw in [5, 42, -1] {
		bad := [raw]
		level := unsafe { Level(bad[0]) }
		assert push_fails(mut b, EntryInput{ level: level, source: 'app' })
		assert filter_fails(b, Filter{ min_level: level })
	}
}

fn test_errors_never_echo_input() {
	mut b := new()!
	mut messages := []string{}
	b.push(line('SECRET value', '')) or { messages << err.msg() }
	b.push(source: 'app', tags: ['SECRET', 'SECRET']) or { messages << err.msg() }
	b.push(line('app', 'SECRET\x1b')) or { messages << err.msg() }
	b.query(Filter{ query: 'SECRET\x00' }, 0, 1) or { messages << err.msg() }
	assert messages.len == 4
	for message in messages {
		assert message.starts_with('logbuf: ')
		assert !message.contains('SECRET')
	}
}

fn test_eviction_skips_pinned_entries() {
	mut b := filled(4, 2, 4)!
	assert b.set_pinned(1, true)!
	assert b.set_pinned(3, true)!
	b.push(line('app', 'five'))!
	assert held(b) == [u64(1), 3, 4, 5]
	b.push(line('app', 'six'))!
	assert held(b) == [u64(1), 3, 5, 6]
	b.push(line('app', 'seven'))!
	assert held(b) == [u64(1), 3, 6, 7]
	assert b.dropped_count() == 3
	assert b.pinned_count() == 2
	assert b.entry(2) == none
	assert b.set_pinned(1, false)!
	b.push(line('app', 'eight'))!
	assert held(b) == [u64(3), 6, 7, 8]
}

fn test_fully_pinned_buffer_refuses_atomically() {
	mut b := filled(3, 3, 3)!
	for seq in 1 .. 4 {
		assert b.set_pinned(u64(seq), true)!
	}
	assert b.set_follow(false)!
	assert push_fails(mut b, line('app', 'refused'))
	assert b.next_seq() == 4
	assert b.unread_count() == 0
	assert b.dropped_count() == 0
	assert b.set_pinned(2, false)!
	assert b.push(line('app', 'accepted'))! == 4
	assert held(b) == [u64(1), 3, 4]
	assert b.dropped_count() == 1
}

fn test_sequence_numbers_stop_before_wrapping() {
	mut b := filled(2, 0, 2)!
	b.next = max_u64 - 1
	assert b.push(line('app', 'last'))! == max_u64 - 1
	assert b.next_seq() == max_u64
	// The buffer is full, so a late refusal would show up as a lost entry.
	assert push_fails(mut b, line('app', 'refused'))
	assert b.clear(false)! == 2
	assert push_fails(mut b, line('app', 'still refused'))
}

fn test_set_pinned_rules() {
	mut b := filled(4, 1, 2)!
	assert pin_fails(mut b, 0, true)
	assert pin_fails(mut b, 0, false)
	assert pin_fails(mut b, 3, true)
	assert !b.set_pinned(1, false)!
	assert b.set_pinned(1, true)!
	// Repeating a pin is a no-op even though the limit is already reached.
	assert !b.set_pinned(1, true)!
	assert pin_fails(mut b, 2, true)
	assert b.set_pinned(1, false)!
	assert b.set_pinned(2, true)!
	assert b.pinned_count() == 1
	mut none_allowed := filled(2, 0, 3)!
	assert pin_fails(mut none_allowed, 3, true)
	assert pin_fails(mut none_allowed, 1, false)
}

fn test_follow_and_unread_transitions() {
	mut b := filled(2, 0, 3)!
	assert b.is_following()
	assert b.unread_count() == 0
	assert !b.set_follow(true)!
	assert b.set_follow(false)!
	assert !b.is_following()
	for _ in 0 .. 5 {
		b.push(line('app', 'paused'))!
	}
	// Unread counts arrivals, so it may exceed what the buffer still holds.
	assert b.unread_count() == 5
	assert !b.set_follow(false)!
	assert b.unread_count() == 5
	assert b.mark_read()! == 5
	assert b.mark_read()! == 0
	assert !b.is_following()
	b.push(line('app', 'again'))!
	assert b.unread_count() == 1
	assert b.set_follow(true)!
	assert b.unread_count() == 0
	b.push(line('app', 'live'))!
	assert b.unread_count() == 0
	b.unread = 0x7ffffffe
	b.follow = false
	// The last step below the cap must still count, then the counter holds.
	b.push(line('app', 'last'))!
	assert b.unread_count() == 0x7fffffff
	b.push(line('app', 'saturated'))!
	assert b.unread_count() == 0x7fffffff
}

fn test_clear() {
	mut b := filled(4, 2, 6)!
	b.set_pinned(4, true)!
	b.set_follow(false)!
	b.push(line('app', 'seven'))!
	assert b.clear(true)! == 3
	assert held(b) == [u64(4)]
	assert b.pinned_count() == 1
	assert b.unread_count() == 0
	assert !b.is_following()
	assert b.next_seq() == 8
	assert b.dropped_count() == 3
	assert b.clear(true)! == 0
	assert b.push(line('app', 'eight'))! == 8
	assert b.clear(false)! == 2
	assert b.len() == 0
	assert b.pinned_count() == 0
	assert b.unread_count() == 0
	assert b.next_seq() == 9
	assert b.clear(false)! == 0
	assert b.push(line('app', 'nine'))! == 9
}

fn catalog() !LogBuffer {
	mut b := new()!
	b.push(level: .trace, source: 'Net', tags: ['io'], message: 'open socket')!
	b.push(level: .debug, source: 'disk', tags: ['io', 'fs'], message: 'Read BLOCK')!
	b.push(level: .info, source: 'net', message: 'café ready')!
	b.push(level: .warn, source: 'net', tags: ['IO'], message: 'slow Socket')!
	b.push(level: .error, source: 'disk', tags: ['fs'], message: 'block lost\nretry')!
	b.set_pinned(2, true)!
	b.set_pinned(4, true)!
	return b
}

fn matched_seqs(b &LogBuffer, f Filter) ![]u64 {
	page := b.query(f, 0, 100)!
	assert page.total_matches == page.entries.len
	assert !page.has_more
	return seqs(page.entries)
}

fn test_filters() {
	b := catalog()!
	assert matched_seqs(b, Filter{})! == [u64(1), 2, 3, 4, 5]
	assert matched_seqs(b, Filter{ min_level: .info })! == [u64(3), 4, 5]
	assert matched_seqs(b, Filter{ min_level: .error })! == [u64(5)]
	assert matched_seqs(b, Filter{ source: 'net' })! == [u64(3), 4]
	assert matched_seqs(b, Filter{ source: 'Net' })! == [u64(1)]
	assert matched_seqs(b, Filter{ source: 'ne' })! == []u64{}
	assert matched_seqs(b, Filter{ tag: 'io' })! == [u64(1), 2]
	assert matched_seqs(b, Filter{ tag: 'IO' })! == [u64(4)]
	assert matched_seqs(b, Filter{ query: 'SOCKET' })! == [u64(1), 4]
	assert matched_seqs(b, Filter{ query: 'block' })! == [u64(2), 5]
	assert matched_seqs(b, Filter{ query: 'NET' })! == [u64(1), 3, 4]
	assert matched_seqs(b, Filter{ query: 'lost\nre' })! == [u64(5)]
	assert matched_seqs(b, Filter{ query: 'CAFé' })! == [u64(3)]
	// Only ASCII folds, so an uppercase accented letter is a different character.
	assert matched_seqs(b, Filter{ query: 'cafÉ' })! == []u64{}
	assert matched_seqs(b, Filter{ query: 'io' })! == []u64{}
	assert matched_seqs(b, Filter{ pinned_only: true })! == [u64(2), 4]
	assert matched_seqs(b, Filter{ min_level: .info, pinned_only: true })! == [u64(4)]
	assert matched_seqs(b, Filter{ source: 'disk', tag: 'fs', query: 'block' })! == [
		u64(2),
		5,
	]
	all := Filter{
		min_level:   .debug
		source:      'disk'
		tag:         'io'
		query:       'read'
		pinned_only: true
	}
	assert matched_seqs(b, all)! == [u64(2)]
}

fn test_pagination() {
	b := filled(16, 0, 7)!
	first := b.query(Filter{}, 0, 3)!
	assert seqs(first.entries) == [u64(1), 2, 3]
	assert first.total_matches == 7
	assert first.has_more
	middle := b.query(Filter{}, 3, 3)!
	assert seqs(middle.entries) == [u64(4), 5, 6]
	assert middle.has_more
	last := b.query(Filter{}, 6, 3)!
	assert seqs(last.entries) == [u64(7)]
	assert !last.has_more
	assert !b.query(Filter{}, 4, 3)!.has_more
	for offset in [7, 8, 0x7fffffff] {
		page := b.query(Filter{}, offset, 0x7fffffff)!
		assert page.entries.len == 0
		assert page.total_matches == 7
		assert !page.has_more
	}
	assert b.query(Filter{}, 1, 0x7fffffff)!.entries.len == 6
	assert query_fails(b, Filter{}, -1, 1)
	assert query_fails(b, Filter{}, 0, 0)
	assert query_fails(b, Filter{}, 0, -1)
}

fn nav_hit(seq u64, index int, total int) MatchNav {
	return MatchNav{
		found:         true
		seq:           seq
		match_index:   index
		total_matches: total
	}
}

fn test_match_navigation() {
	b := catalog()!
	f := Filter{
		query: 'socket'
	}
	miss := MatchNav{
		total_matches: 2
	}
	assert b.next_match(f, 0, false)! == nav_hit(1, 0, 2)
	assert b.next_match(f, 1, false)! == nav_hit(4, 1, 2)
	assert b.next_match(f, 3, false)! == nav_hit(4, 1, 2)
	assert b.next_match(f, 4, false)! == miss
	assert b.next_match(f, 4, true)! == nav_hit(1, 0, 2)
	assert b.next_match(f, 0xffffffffffffffff, true)! == nav_hit(1, 0, 2)
	assert b.prev_match(f, 0xffffffffffffffff, false)! == nav_hit(4, 1, 2)
	assert b.prev_match(f, 4, false)! == nav_hit(1, 0, 2)
	assert b.prev_match(f, 2, false)! == nav_hit(1, 0, 2)
	assert b.prev_match(f, 1, false)! == miss
	assert b.prev_match(f, 1, true)! == nav_hit(4, 1, 2)
	assert b.prev_match(f, 0, true)! == nav_hit(4, 1, 2)
	nothing := Filter{
		query: 'absent'
	}
	for wrap in [false, true] {
		assert b.next_match(nothing, 0, wrap)! == MatchNav{}
		assert b.prev_match(nothing, 9, wrap)! == MatchNav{}
		assert new()!.next_match(Filter{}, 0, wrap)! == MatchNav{}
		assert new()!.prev_match(Filter{}, 9, wrap)! == MatchNav{}
	}
}

fn assert_fails_closed(mut b LogBuffer) {
	mut failures := []string{}
	b.push(line('app', 'x')) or { failures << err.msg() }
	b.set_pinned(1, true) or { failures << err.msg() }
	b.set_follow(true) or { failures << err.msg() }
	b.set_follow(false) or { failures << err.msg() }
	b.mark_read() or { failures << err.msg() }
	b.clear(true) or { failures << err.msg() }
	b.clear(false) or { failures << err.msg() }
	b.query(Filter{}, 0, 1) or { failures << err.msg() }
	b.next_match(Filter{}, 0, true) or { failures << err.msg() }
	b.prev_match(Filter{}, 1, true) or { failures << err.msg() }
	assert failures.len == 10
	assert b.entry(0) == none
	assert b.entry(1) == none
	assert b.len() == 0
	assert b.pinned_count() == 0
	assert b.dropped_count() == 0
	assert !b.is_following()
	assert b.unread_count() == 0
	assert b.next_seq() == 0
}

fn test_zero_and_decoded_values_fail_closed() {
	mut zero := LogBuffer{}
	assert_fails_closed(mut zero)
	forged := '{"initialized":true,"capacity":8,"max_pinned":8,"records":[{"seq":1}],"pinned":1,' +
		'"next":2,"dropped":3,"follow":true,"unread":4}'
	for source in ['{}', forged] {
		mut decoded := json2.decode[LogBuffer](source)!
		assert_fails_closed(mut decoded)
	}
}

fn test_copies_are_isolated_across_every_mutator() {
	mut a := filled(8, 4, 5)!
	a.set_pinned(2, true)!
	a.set_follow(false)!
	a.push(line('app', 'six'))!
	before := state(a)

	mut pushed := a
	pushed.push(line('app', 'copy'))!
	assert state(a) == before
	mut pinned := a
	assert pinned.set_pinned(3, true)!
	assert state(a) == before
	mut unpinned := a
	assert unpinned.set_pinned(2, false)!
	assert state(a) == before
	mut followed := a
	assert followed.set_follow(true)!
	assert state(a) == before
	mut read := a
	assert read.mark_read()! == 1
	assert state(a) == before
	mut kept := a
	assert kept.clear(true)! == 5
	assert state(a) == before
	mut emptied := a
	assert emptied.clear(false)! == 6
	assert state(a) == before

	// Mutating the original must not leak into a copy either.
	snapshot := a
	a.push(line('app', 'original'))!
	a.set_pinned(1, true)!
	a.clear(false)!
	assert state(snapshot) == before
}

fn test_sibling_copies_do_not_share_appends_or_evictions() {
	for count in [3, 4] {
		mut a := filled(4, 0, count)!
		mut b := a
		a.push(line('app', 'left'))!
		b.push(line('app', 'right'))!
		left := a.entry(u64(count + 1)) or { panic('missing') }
		right := b.entry(u64(count + 1)) or { panic('missing') }
		assert left.message == 'left'
		assert right.message == 'right'
	}
}

fn test_inputs_and_outputs_are_detached() {
	mut b := new()!
	mut tags := ['one']
	b.push(source: 'app', tags: tags)!
	tags[0] = 'changed'
	got := b.entry(1) or { panic('missing') }
	assert got.tags == ['one']
	mut leaked := unsafe { got.tags }
	leaked[0] = 'changed'
	page := b.query(Filter{}, 0, 1)!
	assert page.entries[0].tags == ['one']
	mut page_tags := unsafe { page.entries[0].tags }
	page_tags[0] = 'changed'
	mut entries := unsafe { page.entries }
	entries[0] = Entry{}
	again := b.entry(1) or { panic('missing') }
	assert again.tags == ['one']
	assert held(b) == [u64(1)]
}

// This body is the README example, kept verbatim so the documentation stays true.
fn test_readme_example() {
	mut buf := logbuf.new(capacity: 500, max_pinned: 16)!
	seq := buf.push(logbuf.EntryInput{ level: .error, source: 'build', message: 'Link failed' })!
	buf.set_pinned(seq, true)!
	buf.set_follow(false)!
	buf.push(logbuf.EntryInput{ level: .info, source: 'agent', message: 'Retrying link' })!
	assert buf.unread_count() == 1
	page := buf.query(logbuf.Filter{ min_level: .warn, query: 'LINK' }, 0, 50)!
	assert page.total_matches == 1 && page.entries[0].pinned
	hit := buf.next_match(logbuf.Filter{ query: 'link' }, seq, true)!
	assert hit.found && hit.seq == 2
}

struct Prng {
mut:
	state u64
}

fn (mut r Prng) below(n int) int {
	r.state ^= r.state << 13
	r.state ^= r.state >> 7
	r.state ^= r.state << 17
	return int(r.state % u64(n))
}

fn (mut r Prng) pick(items []string) string {
	return items[r.below(items.len)]
}

fn (mut r Prng) level() Level {
	return unsafe { Level(r.below(5)) }
}

fn (mut r Prng) input(step int) EntryInput {
	all := ['io', 'ci', 'ui']
	start := r.below(all.len)
	end := start + r.below(all.len - start + 1)
	return EntryInput{
		timestamp_ms: u64(step)
		level:        r.level()
		source:       r.pick(['app', 'Net', 'disk'])
		tags:         all[start..end].clone()
		message:      r.pick(['', 'alpha', 'Beta gamma', 'ALPHABET', 'net down'])
	}
}

fn (mut r Prng) filter() Filter {
	return Filter{
		min_level:   r.level()
		source:      r.pick(['', '', 'app', 'Net', 'none'])
		tag:         r.pick(['', '', 'io', 'ci', 'none'])
		query:       r.pick(['', '', 'alpha', 'ET', 'a g', 'zzz', 'disk'])
		pinned_only: r.below(5) == 0
	}
}

// A deliberately naive reference that edits one plain slice in place.
struct Model {
mut:
	entries []Entry
	next    u64 = 1
	dropped u64
	follow  bool = true
	unread  int
}

fn (m &Model) index(seq u64) int {
	for i, e in m.entries {
		if e.seq == seq {
			return i
		}
	}
	return -1
}

fn (m &Model) pins() int {
	mut count := 0
	for e in m.entries {
		if e.pinned {
			count++
		}
	}
	return count
}

fn (m &Model) matches(f Filter) []Entry {
	mut out := []Entry{}
	for e in m.entries {
		if int(e.level) < int(f.min_level) || (f.pinned_only && !e.pinned) {
			continue
		}
		if (f.source != '' && f.source != e.source) || (f.tag != '' && f.tag !in e.tags) {
			continue
		}
		needle := f.query.to_lower()
		if e.message.to_lower().contains(needle) || e.source.to_lower().contains(needle) {
			out << e
		}
	}
	return out
}

fn (mut m Model) push(input EntryInput, capacity int) bool {
	if m.entries.len == capacity {
		mut victim := -1
		for i, e in m.entries {
			if !e.pinned {
				victim = i
				break
			}
		}
		if victim < 0 {
			return false
		}
		m.entries.delete(victim)
		m.dropped++
	}
	m.entries << Entry{
		seq:          m.next
		timestamp_ms: input.timestamp_ms
		level:        input.level
		source:       input.source
		tags:         input.tags.clone()
		message:      input.message
	}
	m.next++
	if !m.follow {
		m.unread++
	}
	return true
}

fn assert_same(b &LogBuffer, m &Model) ! {
	assert b.len() == m.entries.len
	assert b.pinned_count() == m.pins()
	assert b.dropped_count() == m.dropped
	assert b.next_seq() == m.next
	assert b.is_following() == m.follow
	assert b.unread_count() == m.unread
	assert b.query(Filter{}, 0, max_capacity_limit)!.entries == m.entries
}

fn assert_searches(b &LogBuffer, m &Model, mut r Prng) ! {
	f := r.filter()
	all := m.matches(f)
	offset := r.below(6)
	limit := 1 + r.below(5)
	mut window := []Entry{}
	for i, e in all {
		if i >= offset && i < offset + limit {
			window << e
		}
	}
	page := b.query(f, offset, limit)!
	assert page.entries == window
	assert page.total_matches == all.len
	assert page.has_more == (offset + limit < all.len)
	pivot := u64(r.below(int(m.next) + 2))
	wrap := r.below(2) == 0
	mut after := -1
	mut before := -1
	for i, e in all {
		if e.seq > pivot && after < 0 {
			after = i
		}
		if e.seq < pivot {
			before = i
		}
	}
	if wrap && all.len > 0 {
		after = if after < 0 { 0 } else { after }
		before = if before < 0 { all.len - 1 } else { before }
	}
	empty := MatchNav{
		total_matches: all.len
	}
	next := if after < 0 { empty } else { nav_hit(all[after].seq, after, all.len) }
	prev := if before < 0 { empty } else { nav_hit(all[before].seq, before, all.len) }
	assert b.next_match(f, pivot, wrap)! == next
	assert b.prev_match(f, pivot, wrap)! == prev
	index := m.index(pivot)
	if got := b.entry(pivot) {
		assert index >= 0
		assert got == m.entries[index]
	} else {
		assert index < 0
	}
}

fn test_seeded_random_stream_matches_oracle() {
	shapes := [[1, 0], [1, 1], [5, 5], [8, 3], [24, 24], [32, 6]]
	mut r := Prng{
		state: 0x9e3779b97f4a7c15
	}
	mut refused_pushes := 0
	mut refused_pins := 0
	mut dropped := u64(0)
	for shape in shapes {
		capacity := shape[0]
		max_pinned := shape[1]
		mut b := new(capacity: capacity, max_pinned: max_pinned)!
		mut m := Model{}
		mut saved := b
		mut saved_state := state(saved)
		for step in 0 .. 1000 {
			op := r.below(100)
			if op < 50 {
				input := r.input(step)
				want := m.next
				if m.push(input, capacity) {
					assert b.push(input)! == want
				} else {
					assert push_fails(mut b, input)
					refused_pushes++
				}
			} else if op < 82 {
				// Mostly target retained entries so pin limits are actually reached.
				mut seq := u64(r.below(int(m.next) + 2))
				if m.entries.len > 0 && r.below(8) != 0 {
					seq = m.entries[r.below(m.entries.len)].seq
				}
				pin := r.below(4) != 0
				index := m.index(seq)
				changes := index >= 0 && m.entries[index].pinned != pin
				if index < 0 || (changes && pin && m.pins() >= max_pinned) {
					assert pin_fails(mut b, seq, pin)
					refused_pins++
				} else {
					assert b.set_pinned(seq, pin)! == changes
					m.entries[index] = Entry{
						...m.entries[index]
						pinned: pin
					}
				}
			} else if op < 92 {
				follow := r.below(2) == 0
				assert b.set_follow(follow)! == (follow != m.follow)
				m.follow = follow
				if follow {
					m.unread = 0
				}
			} else if op < 97 {
				assert b.mark_read()! == m.unread
				m.unread = 0
			} else if op < 98 {
				keep := r.below(4) != 0
				mut kept := []Entry{}
				for e in m.entries {
					if keep && e.pinned {
						kept << e
					}
				}
				assert b.clear(keep)! == m.entries.len - kept.len
				m.entries = kept
				m.unread = 0
			} else {
				assert state(saved) == saved_state
				saved = b
				saved_state = state(saved)
			}
			assert_same(b, m)!
			assert_searches(b, m, mut r)!
		}
		assert state(saved) == saved_state
		dropped += m.dropped
	}
	assert refused_pushes > 0
	assert refused_pins > 0
	assert dropped > 100
}
