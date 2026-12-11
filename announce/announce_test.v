module announce

import x.json2

const not_constructed = 'announce: construct the queue with new_queue'
const not_registered = 'announce: region is not registered'
const backward = 'announce: at_ms must not move backward'
const blank = 'announce: text must not be blank'

// queue_of registers one region for each politeness: 'off', 'polite' and 'assertive'.
fn queue_of(cfg QueueConfig) !Queue {
	mut q := new_queue(cfg)!
	for politeness in [Politeness.off, .polite, .assertive] {
		q.register_region(RegionSpec{ id: politeness.str(), politeness: politeness })!
	}
	return q
}

fn brief(item Announcement) string {
	return '${item.seq}|${item.region_id}|${item.text}|${item.at_ms}|${item.preempted_count}'
}

fn briefs(items []Announcement) []string {
	return items.map(brief(it))
}

fn texts(items []Announcement) []string {
	return items.map(it.text)
}

// poll_text returns the text of the next announcement, or '' when nothing was waiting.
fn poll_text(mut q Queue) !string {
	result := q.poll()!
	assert result.has_item == (result.item.seq > 0)
	return result.item.text
}

fn config_error(cfg QueueConfig) string {
	new_queue(cfg) or { return err.msg() }
	return ''
}

fn register_error(mut q Queue, spec RegionSpec) string {
	q.register_region(spec) or { return err.msg() }
	return ''
}

fn unregister_error(mut q Queue, id string) string {
	q.unregister_region(id) or { return err.msg() }
	return ''
}

fn post_error(mut q Queue, region_id string, text string, at_ms i64) string {
	q.post(region_id, text, at_ms) or { return err.msg() }
	return ''
}

fn poll_error(mut q Queue) string {
	q.poll() or { return err.msg() }
	return ''
}

fn clear_error(mut q Queue) string {
	q.clear_pending() or { return err.msg() }
	return ''
}

// check_fails_closed expects an unconstructed queue to be empty and to refuse every change.
fn check_fails_closed(queue Queue) {
	mut q := queue
	assert q.region_count() == 0 && q.pending_count() == 0 && q.history_count() == 0
	assert q.pending().len == 0 && q.history().len == 0
	registering := register_error(mut q, RegionSpec{ id: 'a' })
	unregistering := unregister_error(mut q, 'a')
	posting := post_error(mut q, 'a', 'text', 0)
	polling := poll_error(mut q)
	clearing := clear_error(mut q)
	assert registering == not_constructed
	assert unregistering == not_constructed
	assert posting == not_constructed
	assert polling == not_constructed
	assert clearing == not_constructed
	assert q.region_count() == 0 && q.pending_count() == 0 && q.history_count() == 0
}

fn test_zero_value_fails_closed() {
	check_fails_closed(Queue{})
}

fn test_json_decoding_cannot_fill_in_a_queue() {
	item := '{"seq":1,"region_id":"a","politeness":"polite","text":"forged","at_ms":5}'
	settings := '"initialized":true,"cfg":{"max_pending":4,"max_history":4}'
	lists := '"regions":[{"id":"a","politeness":"polite"}],"waiting":[${item}],"delivered":[${item}]'
	clock := '"last_time_ms":5,"has_time":true,"next_seq":2'
	last := '"region_last_ms":{"a":5},"region_last_text":{"a":"forged"}'
	decoded := json2.decode[Queue]('{${settings},${lists},${clock},${last}}')!
	check_fails_closed(decoded)
	assert decoded.cfg.max_pending != 4 && decoded.cfg.max_history != 4
	assert decoded.last_time_ms == 0 && !decoded.has_time && decoded.next_seq == 0
	assert decoded.region_last_ms.len == 0 && decoded.region_last_text.len == 0
}

fn test_readme_example() {
	mut queue := new_queue(QueueConfig{ dedupe_window_ms: 1000 })!
	queue.register_region(RegionSpec{ id: 'results', cooldown_ms: 500 })!
	queue.register_region(RegionSpec{ id: 'errors', politeness: .assertive })!
	queue.post('results', '12 results', 0)!
	queue.post('errors', 'Connection lost', 40)!
	next := queue.poll()!
	assert next.has_item && next.item.text == 'Connection lost' && next.item.preempted_count == 1
	assert queue.history().map(it.text) == ['Connection lost']
}

fn test_config_limits() {
	defaults := QueueConfig{}
	assert defaults.max_pending == 256 && defaults.max_history == 512
	assert defaults.dedupe_window_ms == 0
	for value in [1, 256] {
		assert config_error(QueueConfig{ max_pending: value }) == ''
	}
	for value in [-1, 0, 257] {
		message := config_error(QueueConfig{ max_pending: value })
		assert message == 'announce: max_pending must be from 1 to 256'
	}
	for value in [0, 1, 512] {
		assert config_error(QueueConfig{ max_history: value }) == ''
	}
	for value in [-1, 513] {
		message := config_error(QueueConfig{ max_history: value })
		assert message == 'announce: max_history must be from 0 to 512'
	}
	assert config_error(QueueConfig{ dedupe_window_ms: max_i64 }) == ''
	negative := config_error(QueueConfig{ dedupe_window_ms: -1 })
	assert negative == 'announce: dedupe_window_ms must not be negative'
}

fn test_empty_queue() {
	mut q := new_queue(QueueConfig{})!
	result := q.poll()!
	dropped := q.clear_pending()!
	removed := q.unregister_region('a')!
	posting := post_error(mut q, 'a', 'text', 0)
	assert !result.has_item && result.item.seq == 0 && result.item.text == ''
	assert dropped == 0 && !removed && posting == not_registered
	assert q.history_count() == 0
}

fn test_register_rejects_without_changing_the_queue() {
	mut q := new_queue(QueueConfig{})!
	negative := register_error(mut q, RegionSpec{ id: 'a', cooldown_ms: -1 })
	assert negative == 'announce: cooldown_ms must not be negative'
	assert q.region_count() == 0
	q.register_region(RegionSpec{ id: 'a' })!
	duplicate := register_error(mut q, RegionSpec{ id: 'a', politeness: .off })
	assert duplicate == 'announce: region is already registered'
	q.post('a', 'still polite', 0)!
	assert q.region_count() == 1 && q.pending_count() == 1
	assert q.pending()[0].politeness == .polite && q.pending()[0].atomic

	mut full := new_queue(QueueConfig{})!
	for i in 0 .. max_regions {
		full.register_region(RegionSpec{ id: 'region-${i}' })!
	}
	assert full.region_count() == 128
	extra := register_error(mut full, RegionSpec{ id: 'extra' })
	posting := post_error(mut full, 'extra', 'text', 0)
	assert extra == 'announce: at most 128 regions can be registered'
	assert posting == not_registered && full.region_count() == 128
	full.unregister_region('region-0')!
	full.register_region(RegionSpec{ id: 'extra', atomic: false })!
	full.post('extra', 'text', 0)!
	assert full.region_count() == 128 && !full.pending()[0].atomic
}

fn test_unregister_drops_only_what_the_region_has_waiting() {
	mut q := new_queue(QueueConfig{ dedupe_window_ms: 100 })!
	q.register_region(RegionSpec{ id: 'a', cooldown_ms: 100 })!
	q.register_region(RegionSpec{ id: 'b' })!
	q.post('a', 'a1', 0)!
	q.poll()!
	q.post('b', 'b1', 100)!
	q.post('a', 'a2', 100)!
	q.post('b', 'b2', 100)!
	unknown := q.unregister_region('missing')!
	assert !unknown && q.region_count() == 2 && texts(q.pending()) == ['b1', 'a2', 'b2']
	removed := q.unregister_region('a')!
	again := q.unregister_region('a')!
	posting := post_error(mut q, 'a', 'a3', 100)
	assert removed && !again && posting == not_registered
	assert q.region_count() == 1
	assert texts(q.pending()) == ['b1', 'b2']
	assert texts(q.history()) == ['a1']

	// A region registered again starts without a cooldown and without a text to repeat.
	q.register_region(RegionSpec{ id: 'a' })!
	repeated := q.post('a', 'a2', 100)!
	q.unregister_region('a')!
	q.register_region(RegionSpec{ id: 'a', cooldown_ms: 100 })!
	cooling := q.post('a', 'a4', 100)!
	assert repeated && cooling
	assert texts(q.pending()) == ['b1', 'b2', 'a4']
}

fn test_polite_announcements_wait_their_turn() {
	mut q := queue_of(QueueConfig{})!
	first := q.post('polite', 'one', 0)!
	second := q.post('polite', 'two', 0)!
	third := q.post('polite', 'three', 7)!
	assert first && second && third
	expected := ['1|polite|one|0|0', '2|polite|two|0|0', '3|polite|three|7|0']
	assert briefs(q.pending()) == expected && q.history_count() == 0
	mut order := []string{}
	for _ in 0 .. 4 {
		order << poll_text(mut q)!
	}
	assert order == ['one', 'two', 'three', '']
	assert q.pending_count() == 0 && briefs(q.history()) == expected
}

fn test_assertive_announcements_drop_waiting_polite_ones() {
	mut q := queue_of(QueueConfig{})!
	q.post('polite', 'p1', 0)!
	q.post('polite', 'p2', 1)!
	q.post('assertive', 'a3', 2)!
	assert briefs(q.pending()) == ['3|assertive|a3|2|2']
	q.post('polite', 'p4', 3)!
	q.post('assertive', 'a5', 4)!
	q.post('assertive', 'a6', 5)!
	q.post('polite', 'p7', 6)!
	expected := ['3|assertive|a3|2|2', '5|assertive|a5|4|1', '6|assertive|a6|5|0', '7|polite|p7|6|0']
	assert briefs(q.pending()) == expected
	assert q.pending().map(it.politeness.str()) == ['assertive', 'assertive', 'assertive', 'polite']

	// Delivered announcements are out of reach: they stay in the history and are not counted.
	for _ in 0 .. 4 {
		q.poll()!
	}
	q.post('assertive', 'a8', 7)!
	assert briefs(q.pending()) == ['8|assertive|a8|7|0']
	assert briefs(q.history()) == expected
}

fn test_off_regions_only_move_the_clock() {
	mut q := queue_of(QueueConfig{})!
	q.post('polite', 'one', 0)!
	accepted := q.post('off', 'quiet', 50)!
	empty := post_error(mut q, 'off', ' ', 60)
	early := post_error(mut q, 'polite', 'two', 49)
	assert !accepted && empty == blank && early == backward
	q.post('polite', 'two', 50)!
	assert briefs(q.pending()) == ['1|polite|one|0|0', '2|polite|two|50|0']
}

fn test_cooldown() {
	for politeness in [Politeness.polite, .assertive] {
		mut q := new_queue(QueueConfig{})!
		q.register_region(RegionSpec{ id: 'slow', politeness: politeness, cooldown_ms: 100 })!
		q.register_region(RegionSpec{ id: 'other' })!
		first := q.post('slow', 'one', 1000)!
		at_once := q.post('slow', 'two', 1000)!
		elsewhere := q.post('other', 'elsewhere', 1001)!
		too_soon := q.post('slow', 'three', 1099)!
		assert first && !at_once && elsewhere && !too_soon

		// A suppressed assertive post drops nothing.
		assert texts(q.pending()) == ['one', 'elsewhere']

		// The suppressed post at 1099 did not extend the cooldown, but the one at 1100 starts anew.
		over := q.post('slow', 'four', 1100)!
		again := q.post('slow', 'five', 1199)!
		assert over && !again
		last := q.pending().last()
		assert last.text == 'four' && last.seq == 3
	}
}

fn test_dedupe_window() {
	mut q := queue_of(QueueConfig{ dedupe_window_ms: 100 })!
	first := q.post('polite', 'Saved', 0)!
	repeat := q.post('polite', 'Saved', 99)!
	other_region := q.post('assertive', 'Saved', 99)!
	assert first && !repeat && other_region

	// The polite 'Saved' was dropped unheard, but its window still runs from 0.
	assert briefs(q.pending()) == ['2|assertive|Saved|99|1']
	assertive_repeat := q.post('assertive', 'Saved', 99)!
	unheard_repeat := q.post('polite', 'Saved', 99)!
	after_window := q.post('polite', 'Saved', 100)!
	assert !assertive_repeat && !unheard_repeat && after_window

	// Only the region's last accepted text counts, byte for byte.
	different := q.post('polite', 'Saved.', 101)!
	earlier_text := q.post('polite', 'Saved', 102)!
	assert different && earlier_text

	mut without := queue_of(QueueConfig{})!
	without.post('polite', 'Saved', 0)!
	without.post('polite', 'Saved', 0)!
	assert without.pending_count() == 2
}

fn test_times_at_the_upper_limit() {
	mut q := new_queue(QueueConfig{ dedupe_window_ms: max_i64 })!
	q.register_region(RegionSpec{ id: 'repeat' })!
	q.register_region(RegionSpec{ id: 'slow', cooldown_ms: max_i64 })!
	q.post('repeat', 'text', 0)!
	q.post('slow', 'one', 1)!
	repeated := q.post('repeat', 'text', max_i64 - 1)!
	cooling := q.post('slow', 'two', max_i64)!
	over := q.post('repeat', 'text', max_i64)!
	assert !repeated && !cooling && over
	assert q.pending_count() == 3 && q.pending().last().at_ms == max_i64
}

fn test_failed_posts_change_nothing() {
	mut q := queue_of(QueueConfig{ dedupe_window_ms: 10 })!
	negative := post_error(mut q, 'polite', 'early', -1)
	assert negative == 'announce: at_ms must not be negative' && q.pending_count() == 0
	q.post('polite', 'one', 20)!
	early := post_error(mut q, 'assertive', 'two', 19)
	unknown := post_error(mut q, 'missing', 'two', 500)
	empty := post_error(mut q, 'assertive', '', 500)
	two_lines := post_error(mut q, 'assertive', 'two\nlines', 500)
	too_long := post_error(mut q, 'assertive', 'x'.repeat(max_text_len + 1), 500)
	assert early == backward && unknown == not_registered && empty == blank
	assert two_lines == 'announce: text must not contain control characters'
	assert too_long == 'announce: text must not be longer than 2048 bytes'
	assert briefs(q.pending()) == ['1|polite|one|20|0']

	// The clock is still at 20 rather than 500, so the dedupe window is still open.
	repeated := q.post('polite', 'one', 21)!
	accepted := q.post('polite', 'two', 21)!
	assert !repeated && accepted
	assert briefs(q.pending()) == ['1|polite|one|20|0', '2|polite|two|21|0']
}

fn test_full_queue_drops_the_oldest() {
	mut q := queue_of(QueueConfig{ max_pending: 3 })!
	q.post('assertive', 'a1', 0)!
	for text in ['p2', 'p3', 'p4'] {
		q.post('polite', text, 0)!
	}
	assert texts(q.pending()) == ['a1', 'p3', 'p4']

	// Dropping the polite ones makes enough room, so a1 stays.
	q.post('assertive', 'a5', 0)!
	assert briefs(q.pending()) == ['1|assertive|a1|0|0', '5|assertive|a5|0|2']
	q.post('assertive', 'a6', 0)!
	q.post('assertive', 'a7', 0)!
	assert texts(q.pending()) == ['a5', 'a6', 'a7']
	assert q.pending().last().preempted_count == 0
	refused := q.post('polite', 'late', 0)!
	assert !refused && texts(q.pending()) == ['a5', 'a6', 'a7']
	q.poll()!
	q.post('polite', 'p8', 0)!
	q.post('polite', 'p9', 0)!
	assert briefs(q.pending()) == ['6|assertive|a6|0|0', '7|assertive|a7|0|0', '9|polite|p9|0|0']

	mut single := queue_of(QueueConfig{ max_pending: 1 })!
	single.post('polite', 'one', 0)!
	single.post('polite', 'two', 0)!
	assert texts(single.pending()) == ['two']

	mut largest := queue_of(QueueConfig{})!
	for i in 0 .. max_pending {
		largest.post('polite', 'text ${i}', 0)!
	}
	assert largest.pending_count() == 256 && largest.pending()[0].seq == 1
	largest.post('polite', 'one more', 0)!
	assert largest.pending_count() == 256 && largest.pending()[0].seq == 2
	assert largest.pending().last().seq == 257
}

fn test_polite_posts_refused_by_a_full_queue_only_move_the_clock() {
	mut q := new_queue(QueueConfig{ max_pending: 2, dedupe_window_ms: 100 })!
	q.register_region(RegionSpec{ id: 'polite', cooldown_ms: 10 })!
	q.register_region(RegionSpec{ id: 'assertive', politeness: .assertive })!
	q.post('polite', 'old', 0)!
	q.post('assertive', 'a2', 0)!
	q.post('assertive', 'a3', 0)!
	refused := q.post('polite', 'new', 10)!
	early := post_error(mut q, 'assertive', 'early', 9)
	assert !refused && early == backward
	assert briefs(q.pending()) == ['2|assertive|a2|0|1', '3|assertive|a3|0|0']

	// The last accepted post is still 'old' at 0: it is a repeat, and the cooldown is over.
	q.poll()!
	repeated := q.post('polite', 'old', 10)!
	retried := q.post('polite', 'new', 10)!
	assert !repeated && retried
	assert briefs(q.pending()) == ['3|assertive|a3|0|0', '4|polite|new|10|0']

	mut single := queue_of(QueueConfig{ max_pending: 1 })!
	single.post('assertive', 'first', 0)!
	polite := single.post('polite', 'second', 0)!
	assert !polite && texts(single.pending()) == ['first']
	assertive := single.post('assertive', 'third', 0)!
	assert assertive && briefs(single.pending()) == ['2|assertive|third|0|0']
}

fn test_history_keeps_the_newest() {
	for limit in [1, 3, max_history] {
		mut q := queue_of(QueueConfig{ max_history: limit })!
		for i in 0 .. limit {
			q.post('polite', 'text ${i}', 0)!
			q.poll()!
		}
		assert q.history_count() == limit && q.history()[0].seq == 1
		q.post('polite', 'one more', 0)!
		q.poll()!
		assert q.history_count() == limit && q.history()[0].seq == 2
		assert q.history().last().text == 'one more'

		// Polling an empty queue adds nothing.
		q.poll()!
		assert q.history_count() == limit && q.history().last().text == 'one more'
	}
	mut none_kept := queue_of(QueueConfig{ max_history: 0 })!
	none_kept.post('polite', 'one', 0)!
	text := poll_text(mut none_kept)!
	assert text == 'one' && none_kept.history_count() == 0 && none_kept.pending_count() == 0
}

fn test_clear_pending() {
	mut q := queue_of(QueueConfig{ dedupe_window_ms: 100 })!
	q.post('polite', 'one', 0)!
	q.poll()!
	q.post('assertive', 'two', 1)!
	q.post('polite', 'three', 1)!
	dropped := q.clear_pending()!
	again := q.clear_pending()!
	assert dropped == 2 && again == 0
	assert q.pending_count() == 0 && q.region_count() == 3
	assert texts(q.history()) == ['one']

	// The dropped posts were accepted: the clock, the dedupe window and seq go on from them.
	early := post_error(mut q, 'polite', 'four', 0)
	repeated := q.post('polite', 'three', 2)!
	accepted := q.post('polite', 'four', 2)!
	assert early == backward && !repeated && accepted
	assert briefs(q.pending()) == ['4|polite|four|2|0']
}

// check_id_rejected tries a bad id in all three calls. Comparing whole messages also shows
// that they never repeat the id.
fn check_id_rejected(id string, reason string) ! {
	mut q := new_queue(QueueConfig{})!
	registering := register_error(mut q, RegionSpec{ id: id })
	unregistering := unregister_error(mut q, id)
	posting := post_error(mut q, id, 'text', 0)
	assert registering == 'announce: region id ${reason}'
	assert unregistering == 'announce: region id ${reason}'
	assert posting == 'announce: region id ${reason}'
	assert q.region_count() == 0
}

fn check_text_rejected(text string, reason string) ! {
	mut q := queue_of(QueueConfig{})!
	posting := post_error(mut q, 'polite', text, 0)
	assert posting == 'announce: text ${reason}'
	assert q.pending_count() == 0
}

// check_both_rejected puts bad alone, at the end and in the middle of an id and a text.
fn check_both_rejected(bad string, reason string) ! {
	for candidate in [bad, 'ok' + bad, 'ok' + bad + 'x'] {
		check_id_rejected(candidate, reason)!
		check_text_rejected(candidate, reason)!
	}
}

// The three loops hold all 25 White_Space code points: 17 that only ids refuse, the two
// separators and six controls.
fn test_white_space() {
	for code in [0x20, 0xa0, 0x1680, 0x2000, 0x2001, 0x2002, 0x2003, 0x2004, 0x2005, 0x2006, 0x2007,
		0x2008, 0x2009, 0x200a, 0x202f, 0x205f, 0x3000] {
		space := rune(code).str()
		for id in [space, 'id' + space, 'id' + space + 'x'] {
			check_id_rejected(id, 'must not contain white space')!
		}
		check_text_rejected(space, 'must not be blank')!
		check_text_rejected(space + ' ' + space, 'must not be blank')!

		// Text with other characters keeps its spaces as they are.
		mut q := queue_of(QueueConfig{})!
		text := space + 'two' + space + 'words' + space
		q.post('polite', text, 0)!
		assert texts(q.pending()) == [text]
	}
	for code in [0x2028, 0x2029] {
		check_both_rejected(rune(code).str(), 'must not contain line or paragraph separators')!
	}
	for code in [0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x85] {
		check_both_rejected(rune(code).str(), 'must not contain control characters')!
	}
	check_id_rejected('', 'must not be empty')!
	check_text_rejected('', 'must not be blank')!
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
	mut q := new_queue(QueueConfig{})!
	for code in [0x21, 0x7e, 0xa1, 0x7ff, 0x800, 0x167f, 0x1681, 0x1fff, 0x200b, 0x2027, 0x202a,
		0x202e, 0x2030, 0x205e, 0x2060, 0x2fff, 0x3001, 0xd7ff, 0xe000, 0xffff, 0x10000, 0x10ffff] {
		name := rune(code).str()
		q.register_region(RegionSpec{ id: name })!
		q.post(name, name, 0)!
		text := poll_text(mut q)!
		removed := q.unregister_region(name)!
		assert text == name && removed
	}

	// Lengths count bytes: this character takes two.
	long_id := rune(0xe9).str().repeat(128)
	long_text := rune(0xe9).str().repeat(1024)
	assert long_id.len == max_id_len && long_text.len == max_text_len
	q.register_region(RegionSpec{ id: long_id })!
	q.post(long_id, long_text, 0)!
	heard := poll_text(mut q)!
	assert heard == long_text
	check_id_rejected(long_id + 'x', 'must not be longer than 256 bytes')!
	check_text_rejected(long_text + 'x', 'must not be longer than 2048 bytes')!
}

// populated returns a queue with two delivered and two waiting announcements. The cooldown of
// 'slow' ends at 110, and the dedupe window of 'fast' for 'f4' at 60.
fn populated() !Queue {
	mut q := new_queue(QueueConfig{ dedupe_window_ms: 50 })!
	q.register_region(RegionSpec{ id: 'slow', cooldown_ms: 100 })!
	q.register_region(RegionSpec{ id: 'fast' })!
	q.register_region(RegionSpec{ id: 'alert', politeness: .assertive })!
	q.post('fast', 'f1', 0)!
	q.post('fast', 'f2', 0)!
	q.poll()!
	q.poll()!
	q.post('slow', 's3', 10)!
	q.post('fast', 'f4', 10)!
	return q
}

// check_untouched expects base to look and behave as populated left it.
fn check_untouched(base Queue) ! {
	assert base.region_count() == 3
	assert briefs(base.pending()) == ['3|slow|s3|10|0', '4|fast|f4|10|0']
	assert briefs(base.history()) == ['1|fast|f1|0|0', '2|fast|f2|0|0']
	mut probe := base
	repeated := probe.post('fast', 'f4', 59)!
	cooling := probe.post('slow', 's5', 109)!
	ready := probe.post('slow', 's5', 110)!
	assert !repeated && !cooling && ready
	assert probe.pending().last().seq == 5
}

// Each change gets a fresh copy, so no earlier change has already separated its storage.
fn test_every_change_leaves_the_original_alone() {
	base := populated()!
	check_untouched(base)!

	mut registering := base
	registering.register_region(RegionSpec{ id: 'new' })!
	check_untouched(base)!
	assert registering.region_count() == 4

	mut without_slow := base
	without_slow.unregister_region('slow')!
	check_untouched(base)!
	assert texts(without_slow.pending()) == ['f4']

	mut without_fast := base
	without_fast.unregister_region('fast')!
	check_untouched(base)!
	assert texts(without_fast.pending()) == ['s3']

	mut posting_slow := base
	posting_slow.post('slow', 'later', 200)!
	check_untouched(base)!
	assert texts(posting_slow.pending()) == ['s3', 'f4', 'later']

	mut posting_fast := base
	posting_fast.post('fast', 'other', 10)!
	check_untouched(base)!
	assert texts(posting_fast.pending()) == ['s3', 'f4', 'other']

	mut preempting := base
	preempting.post('alert', 'now', 10)!
	check_untouched(base)!
	assert texts(preempting.pending()) == ['now']

	mut polling := base
	polling.poll()!
	check_untouched(base)!
	assert texts(polling.pending()) == ['f4']
	assert texts(polling.history()) == ['f1', 'f2', 's3']

	mut clearing := base
	clearing.clear_pending()!
	check_untouched(base)!
	assert clearing.pending_count() == 0
}

fn test_two_copies_grow_apart() {
	// Some of these sizes leave spare capacity, where a shared array would show.
	mut base := new_queue(QueueConfig{})!
	base.register_region(RegionSpec{ id: 'base' })!
	for i in 0 .. 9 {
		mut left := base
		mut right := base
		left.register_region(RegionSpec{ id: 'left' })!
		right.register_region(RegionSpec{ id: 'right' })!
		left_error := post_error(mut left, 'left', 'left', 0)
		right_error := post_error(mut right, 'right', 'right', 0)
		assert left_error == '' && right_error == ''
		mut first := base
		mut second := base
		first.post('base', 'first', 0)!
		second.post('base', 'second', 0)!
		assert first.pending().last().text == 'first' && second.pending().last().text == 'second'
		assert base.pending_count() == i && base.region_count() == i + 1
		base.register_region(RegionSpec{ id: 'base-${i}' })!
		base.post('base', 'text ${i}', 0)!
	}
	for i in 0 .. 9 {
		mut left := base
		mut right := base
		right.clear_pending()!
		right.post('base', 'right', 0)!
		left.poll()!
		right.poll()!
		assert left.history().last().text == 'text ${i}' && right.history().last().text == 'right'
		assert base.history_count() == i
		base.poll()!
	}
}

fn test_returned_arrays_are_copies() {
	base := populated()!
	mut waiting := base.pending()
	waiting[0] = Announcement{ text: 'changed' }
	mut delivered := base.history()
	delivered[0] = Announcement{ text: 'changed' }
	check_untouched(base)!
}
