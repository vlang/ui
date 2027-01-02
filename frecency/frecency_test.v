module frecency

import x.json2

const not_constructed = 'frecency: construct the index with new_index'
const bad_id = 'frecency: id must be 1 to 256 bytes of UTF-8 without controls or line separators'
const bad_boost = 'frecency: boost must be 1 to 100'
const bad_limit = 'frecency: limit must not be negative'
const bad_order = 'frecency: bucket ages must rise and weights must not'
const bad_weight = 'frecency: a bucket weight must be 1 to 10000'
const unknown_id = 'frecency: id is not in the index'
const all_pinned = 'frecency: the index is full of pinned items'
const visits_used = 'frecency: the item has had max_total_visits visits'
const numbers_used = 'frecency: every sequence number has been used'
const hour = u64(3_600_000)
const day = u64(86_400_000)
const week = u64(604_800_000)
const month = u64(2_592_000_000)
const all_ops = ['visit', 'pin', 'unpin', 'remove', 'clear_unpinned', 'clear_all', 'rank', 'mru',
	'inspect', 'snapshot']!
const changing_ops = ['visit', 'visit_new', 'pin', 'unpin', 'remove', 'clear_unpinned', 'clear_all']!
const id_ops = ['visit', 'pin', 'remove', 'inspect']!
const bad_utf8_samples = ['x\xc2', '\x80', 'a\xbfb', '\xc0\xaf', '\xc1\xbf', '\xe0\x80\xaf', '\xe0\x9f\xbf',
	'\xf0\x80\x80\xaf', '\xf0\x8f\xbf\xbf', '\xed\xa0\x80', '\xed\xbf\xbf', '\xf4\x90\x80\x80',
	'\xf5\x80\x80\x80', '\xff', '\xe2\x82', 'a\xe2\x82b', '\xf0\x9f\x98', '\xc2\x41']!
// Next to the refused ranges, and the 17 White_Space code points that are neither controls nor line separators.
const accepted_codes = [u32(0x21), 0x7e, 0xa1, 0x2027, 0x202a, 0x20, 0xa0, 0x1680, 0x2000, 0x2001,
	0x2002, 0x2003, 0x2004, 0x2005, 0x2006, 0x2007, 0x2008, 0x2009, 0x200a, 0x202f, 0x205f, 0x3000]!

fn index_of(config FrecencyConfig) FrecencyIndex {
	return new_index(config, 0) or { panic(err.msg()) }
}

// state shows every field, so that a failed call can be checked to change nothing.
fn state(x FrecencyIndex) string {
	mut positions := []string{}
	for item in x.items {
		at := x.id_to_idx[item.id] or { -1 }
		positions << '${item.id}=${at}'
	}
	return '${x.initialized} ${x.config} ${x.items} ${x.id_to_idx.len} ${positions} ${x.next_seq} ${x.last_now_ms}'
}

fn config_err(config FrecencyConfig) string {
	new_index(config, 0) or { return err.msg() }
	return ''
}

fn visit_err(mut x FrecencyIndex, id string, boost int, now u64) string {
	x.record_visit(id, boost, now) or { return err.msg() }
	return ''
}

fn rank_err(x FrecencyIndex, limit int, now u64) string {
	x.rank(limit, now) or { return err.msg() }
	return ''
}

fn mru_err(x FrecencyIndex, limit int) string {
	x.mru(limit) or { return err.msg() }
	return ''
}

fn inspect_err(x FrecencyIndex, id string, now u64) string {
	x.inspect(id, now) or { return err.msg() }
	return ''
}

// call runs one fallible method by name and returns its error, or '' when it succeeds.
fn call(mut x FrecencyIndex, op string, id string, now u64) string {
	match op {
		'visit' { x.record_visit(id, 1, now) or { return err.msg() } }
		'visit_new' { x.record_visit('${id}-new', 1, now) or { return err.msg() } }
		'pin' { x.set_pinned(id, true) or { return err.msg() } }
		'unpin' { x.set_pinned(id, false) or { return err.msg() } }
		'remove' { x.remove(id) or { return err.msg() } }
		'clear_unpinned' { x.clear_unpinned() or { return err.msg() } }
		'clear_all' { x.clear_all() or { return err.msg() } }
		'rank' { x.rank(0, now) or { return err.msg() } }
		'mru' { x.mru(0) or { return err.msg() } }
		'inspect' { x.inspect(id, now) or { return err.msg() } }
		'snapshot' { x.snapshot() or { return err.msg() } }
		else { panic('unknown op') }
	}
	return ''
}

fn ranked_ids(x FrecencyIndex, now u64) []string {
	ranked := x.rank(0, now) or { panic(err.msg()) }
	return ranked.map(it.id)
}

fn mru_ids(x FrecencyIndex) []string {
	latest := x.mru(0) or { panic(err.msg()) }
	return latest.map(it.id)
}

fn score_of(x FrecencyIndex, id string, now u64) u64 {
	item := x.inspect(id, now) or { panic(err.msg()) }
	return item.score
}

fn check_fails_closed(base FrecencyIndex) {
	for op in all_ops {
		mut x := base
		msg := call(mut x, op, 'a', 5)
		assert msg == not_constructed, op
		assert x.len() == 0, op
	}
	assert !base.is_initialized() && base.len() == 0
}

fn test_readme_example() {
	mut files := new_index(FrecencyConfig{ max_items: 100 }, 0)!
	files.record_visit('main.v', 1, 1_000)!
	files.record_visit('main.v', 2, 2_000)! // An edit counts twice here.
	files.record_visit('README.md', 1, 3_000)!
	ranked := files.rank(10, 4_000)!
	latest := files.mru(10)!
	assert ranked.map(it.id) == ['main.v', 'README.md'] && latest[0].id == 'README.md'
	files.set_pinned('README.md', true)!
	best := files.rank(1, 4_000)!
	assert best[0].id == 'README.md' && best[0].score == 100
}

fn test_config_bounds() {
	items_msg := 'frecency: max_items must be 1 to 2048'
	visits_msg := 'frecency: visits_per_item must be 1 to 16'
	for value in [-1, 0, max_items_limit + 1] {
		assert config_err(FrecencyConfig{ max_items: value }) == items_msg
	}
	for value in [-1, 0, max_visits_per_item + 1] {
		assert config_err(FrecencyConfig{ visits_per_item: value }) == visits_msg
	}
	assert config_err(FrecencyConfig{}) == ''
	assert config_err(FrecencyConfig{ max_items: 1, visits_per_item: 1 }) == ''
	assert config_err(FrecencyConfig{ max_items: max_items_limit, visits_per_item: max_visits_per_item }) == ''
}

fn test_older_weight_is_at_most_the_last_weight() {
	default_msg := 'frecency: older_weight must be 1 to 30'
	for value in [-1, 0, 31] {
		assert config_err(FrecencyConfig{ older_weight: value }) == default_msg
	}
	assert config_err(FrecencyConfig{ older_weight: 1 }) == ''
	assert config_err(FrecencyConfig{ older_weight: 30 }) == ''
	buckets := [DecayBucket{10, 9}, DecayBucket{20, 7}]
	assert config_err(FrecencyConfig{ buckets: buckets, older_weight: 7 }) == ''
	assert config_err(FrecencyConfig{ buckets: buckets, older_weight: 8 }) == 'frecency: older_weight must be 1 to 7'
	// The default of 10 is too much for these buckets as well.
	assert config_err(FrecencyConfig{ buckets: buckets }) == 'frecency: older_weight must be 1 to 7'
}

fn test_buckets_are_checked() {
	mut eight := []DecayBucket{}
	for i in 0 .. max_buckets {
		eight << DecayBucket{u64(i * 10), 100 - i}
	}
	assert config_err(FrecencyConfig{ buckets: eight }) == ''
	mut nine := eight.clone()
	nine << DecayBucket{1_000, 50}
	assert config_err(FrecencyConfig{ buckets: nine }) == 'frecency: the number of buckets must be 0 to 8'
	for weight in [-1, 0, max_bucket_weight + 1] {
		assert config_err(FrecencyConfig{ buckets: [DecayBucket{10, weight}] }) == bad_weight
	}
	assert config_err(FrecencyConfig{ buckets: [DecayBucket{max_u64, max_bucket_weight}] }) == ''
	assert config_err(FrecencyConfig{ buckets: [DecayBucket{10, 50}, DecayBucket{10, 40}] }) == bad_order
	assert config_err(FrecencyConfig{ buckets: [DecayBucket{20, 50}, DecayBucket{10, 40}] }) == bad_order
	assert config_err(FrecencyConfig{ buckets: [DecayBucket{10, 50}, DecayBucket{20, 51}] }) == bad_order
	assert config_err(FrecencyConfig{ buckets: [DecayBucket{10, 50}, DecayBucket{11, 50}] }) == ''
}

fn test_a_new_index_is_empty() {
	mut x := new_index(FrecencyConfig{}, 100)!
	assert x.is_initialized() && x.len() == 0 && x.next_seq == 1 && x.last_now_ms == 100
	assert x.config.max_items == 256 && x.config.visits_per_item == 10 && x.config.pins_first
	assert ranked_ids(x, 100).len == 0 && mru_ids(x).len == 0
	assert inspect_err(x, 'a', 100) == unknown_id && x.len() == 0
	early := x.record_visit('a', 1, 99)!
	assert early.last_visit_ms == 100 && x.last_now_ms == 100
}

fn test_the_index_keeps_its_own_buckets() {
	mut buckets := [DecayBucket{10, 80}, DecayBucket{20, 40}]
	mut x := index_of(FrecencyConfig{ buckets: buckets })
	x.record_visit('a', 1, 0)!
	buckets[0] = DecayBucket{10, 1}
	assert score_of(x, 'a', 5) == 80 && buckets[0].weight == 1
}

fn test_zero_value_fails_closed() {
	check_fails_closed(FrecencyIndex{})
}

fn test_json_decoding_cannot_fill_in_an_index() {
	item := '{"id":"a","visits":[{"at_ms":1,"boost":1}],"total_visits":1,"last_visit_ms":1,"last_visit_seq":1,"pinned":true}'
	fields := '"config":{"max_items":4,"visits_per_item":2},"items":[${item}],"id_to_idx":{"a":0},"next_seq":2,"last_now_ms":1'
	decoded := json2.decode[FrecencyIndex]('{"initialized":true,${fields}}')!
	check_fails_closed(decoded)
	assert !decoded.initialized && decoded.items.len == 0 && decoded.id_to_idx.len == 0
	assert decoded.next_seq == 0 && decoded.last_now_ms == 0
}

fn test_ids_refuse_controls_line_separators_and_bad_utf8() {
	mut refused := ['', 'x'.repeat(max_id_len + 1), 'é'.repeat(128) + 'x']
	for c in 0 .. 0x20 {
		refused << 'a${u8(c).ascii_str()}b'
	}
	refused << '\x7f'
	for c in 0x80 .. 0xa0 {
		refused << [u8(0xc2), u8(c)].bytestr()
	}
	for code in [u32(0x2028), 0x2029] {
		refused << rune(code).str()
		refused << 'a b${rune(code).str()}'
	}
	for bad in bad_utf8_samples {
		refused << bad
	}
	mut x := index_of(FrecencyConfig{})
	x.record_visit('a', 1, 1)!
	before := state(x)
	for id in refused {
		for op in id_ops {
			msg := call(mut x, op, id, 1)
			assert msg == bad_id, '${op} ${id.bytes().hex()}'
			assert state(x) == before, op
		}
	}
	mut accepted := ['src/main.v', 'x'.repeat(max_id_len), 'é'.repeat(128), '\xed\x9f\xbf', '\xee\x80\x80',
		'\xf0\x90\x80\x80', '\xf4\x8f\xbf\xbf', '✓𝄞']
	for code in accepted_codes {
		accepted << rune(code).str()
		accepted << 'a${rune(code).str()}b'
	}
	for id in accepted {
		for op in id_ops {
			x.record_visit(id, 1, 1)!
			msg := call(mut x, op, id, 1)
			assert msg == '', '${op} ${id.bytes().hex()}'
		}
	}
}

fn test_ids_may_be_file_names_with_spaces() {
	names := ['My Notes/plan.md', 'My Notes/plan.md ', ' My Notes/plan.md', 'My  Notes/plan.md',
		'MyNotes/plan.md', ' ', 'C:\\Program Files\\app v2.exe', 'Été 2026/résumé final.pdf']
	mut x := index_of(FrecencyConfig{})
	for i, name in names {
		seen := x.record_visit(name, 1, u64(i))!
		assert seen.id == name && seen.total_visits == 1
	}
	assert x.len() == names.len && mru_ids(x) == names.reverse()
	again := x.record_visit('My Notes/plan.md', 2, 10)!
	assert again.total_visits == 2 && again.score == 300 && x.len() == names.len
	pinned := x.set_pinned('My Notes/plan.md', true)!
	removed := x.remove(' ')!
	assert pinned && removed && ranked_ids(x, 10)[0] == 'My Notes/plan.md'
	// The same name in composed and decomposed form has different bytes.
	x.record_visit('\xc3\xa9.md', 1, 10)!
	assert inspect_err(x, 'e\xcc\x81.md', 10) == unknown_id
}

fn test_errors_never_repeat_the_input() {
	mut x := index_of(FrecencyConfig{ max_items: 1 })
	x.record_visit('kept', 1, 1)!
	x.set_pinned('kept', true)!
	mut messages := []string{}
	for op in id_ops {
		messages << call(mut x, op, 'SECRET\nID', 1)
		messages << call(mut x, op, 'SECRET\xff', 1)
	}
	messages << call(mut x, 'inspect', 'SECRET', 1)
	messages << call(mut x, 'visit', 'SECRET', 1)
	for msg in messages {
		assert msg.starts_with('frecency: ') && !msg.contains('SECRET'), msg
	}
}

fn test_default_weights_at_each_boundary() {
	start := u64(1_000)
	mut x := new_index(FrecencyConfig{}, start)!
	x.record_visit('a', 1, start)!
	ages := [u64(0), hour, hour + 1, day, day + 1, week, week + 1, month, month + 1, max_u64 - start]
	weights := [u64(100), 100, 70, 70, 50, 50, 30, 30, 10, 10]
	for i, age in ages {
		assert score_of(x, 'a', start + age) == weights[i], 'age ${age}'
	}
}

fn test_custom_weights_at_each_boundary() {
	mut x := index_of(FrecencyConfig{
		buckets:      [DecayBucket{0, 9}, DecayBucket{5, 4}]
		older_weight: 2
	})
	x.record_visit('a', 3, 7)!
	assert score_of(x, 'a', 7) == 27 && score_of(x, 'a', 8) == 12
	assert score_of(x, 'a', 12) == 12 && score_of(x, 'a', 13) == 6
	mut forever := index_of(FrecencyConfig{ buckets: [DecayBucket{max_u64, 20}] })
	forever.record_visit('a', 1, 0)!
	assert score_of(forever, 'a', max_u64) == 20
}

fn test_boost_bounds() {
	mut x := index_of(FrecencyConfig{})
	before := state(x)
	for boost in [-1, 0, max_visit_boost + 1] {
		msg := visit_err(mut x, 'a', boost, 1)
		assert msg == bad_boost && state(x) == before
	}
	low := x.record_visit('low', 1, 1)!
	high := x.record_visit('high', max_visit_boost, 1)!
	assert low.score == 100 && high.score == 10_000
}

fn test_a_visit_returns_the_item() {
	mut x := index_of(FrecencyConfig{})
	first := x.record_visit('a', 2, 10)!
	assert first == RankedItem{ id: 'a', score: 200, total_visits: 1, last_visit_ms: 10 }
	x.set_pinned('a', true)!
	second := x.record_visit('a', 1, 20)!
	assert second == RankedItem{ id: 'a', score: 300, total_visits: 2, last_visit_ms: 20, pinned: true }
	// The first visit is 10 ms past its hour by then.
	later := x.inspect('a', 20 + hour)!
	assert later == RankedItem{ id: 'a', score: 240, total_visits: 2, last_visit_ms: 20, pinned: true }
	assert x.len() == 1
}

fn test_only_the_latest_visits_count_but_the_total_goes_on() {
	mut x := index_of(FrecencyConfig{ visits_per_item: 3 })
	for i, boost in [9, 1, 2, 4] {
		x.record_visit('a', boost, u64(i + 1))!
	}
	item := x.inspect('a', 4)!
	// The boosts 1, 2 and 4 remain: 700 * 4 / 3 is 933.3.
	assert item.total_visits == 4 && item.score == 933
	assert x.items[0].visits.map(it.boost) == [1, 2, 4]
	// One step later the oldest of the three is past its hour: (70 + 200 + 400) * 4 / 3 is 893.3.
	assert score_of(x, 'a', 2 + hour + 1) == 893
}

fn test_a_weaker_visit_can_lower_the_score() {
	mut x := index_of(FrecencyConfig{ visits_per_item: 1 })
	strong := x.record_visit('a', 100, 1)!
	weak := x.record_visit('a', 1, 2)!
	assert strong.score == 10_000 && weak.score == 200
}

fn test_total_visits_stop_at_the_limit() {
	mut x := index_of(FrecencyConfig{ visits_per_item: 1 })
	x.record_visit('a', 1, 1)!
	x.items[0] = ItemRec{ ...x.items[0], total_visits: max_total_visits - 1 }
	last := x.record_visit('a', 1, 2)!
	assert last.total_visits == max_total_visits && last.score == 100 * max_total_visits
	before := state(x)
	msg := visit_err(mut x, 'a', 1, 3)
	assert msg == visits_used && state(x) == before
	other := x.record_visit('b', 1, 3)!
	assert other.total_visits == 1 && x.len() == 2
}

fn test_the_largest_score_does_not_overflow() {
	mut x := index_of(FrecencyConfig{
		visits_per_item: max_visits_per_item
		buckets:         [DecayBucket{max_u64, max_bucket_weight}]
	})
	for _ in 0 .. max_visits_per_item {
		x.record_visit('a', max_visit_boost, 1)!
	}
	x.items[0] = ItemRec{ ...x.items[0], total_visits: max_total_visits }
	// The sum is 16_000_000, and the product before the division 1.6e16.
	assert score_of(x, 'a', max_u64) == u64(1_000_000_000_000_000)
}

fn test_sequence_numbers_run_out_without_wrapping() {
	mut x := index_of(FrecencyConfig{})
	x.next_seq = max_u64
	x.record_visit('a', 1, 1)!
	before := state(x)
	for id in ['a', 'b'] {
		msg := visit_err(mut x, id, 1, 2)
		assert msg == numbers_used && state(x) == before
	}
	assert x.next_seq == 0 && x.items[0].last_visit_seq == max_u64
	x.remove('a')!
	assert x.len() == 0
}

fn test_rank_and_limits() {
	mut x := index_of(FrecencyConfig{})
	x.record_visit('low', 1, 1)!
	x.record_visit('high', 3, 2)!
	x.record_visit('mid', 2, 3)!
	by_score := ['high', 'mid', 'low']
	by_time := ['mid', 'high', 'low']
	for limit in 0 .. 6 {
		ranked := x.rank(limit, 3)!
		latest := x.mru(limit)!
		size := if limit == 0 || limit > 3 { 3 } else { limit }
		assert ranked.map(it.id) == by_score[..size]
		assert latest.map(it.id) == by_time[..size]
	}
	assert rank_err(x, -1, 3) == bad_limit && mru_err(x, -1) == bad_limit
}

fn test_rank_scores_are_as_of_now() {
	mut x := index_of(FrecencyConfig{})
	x.record_visit('a', 1, 0)!
	later := x.rank(1, hour + 1)!
	assert later[0].score == 70
}

fn test_old_visits_lose_to_new_ones() {
	mut x := index_of(FrecencyConfig{})
	x.record_visit('old', 1, 0)!
	x.record_visit('old', 1, 0)!
	x.record_visit('new', 1, month)!
	assert ranked_ids(x, month) == ['new', 'old']
	assert score_of(x, 'old', month) == 60 && score_of(x, 'new', month) == 100
}

fn test_pins_first() {
	for pins_first in [true, false] {
		mut x := index_of(FrecencyConfig{ pins_first: pins_first })
		x.record_visit('a', 1, 1)!
		x.record_visit('b', 4, 2)!
		x.record_visit('c', 2, 3)!
		x.record_visit('d', 3, 4)!
		x.set_pinned('a', true)!
		x.set_pinned('c', true)!
		expected := if pins_first { ['c', 'a', 'b', 'd'] } else { ['b', 'd', 'c', 'a'] }
		assert ranked_ids(x, 4) == expected
		assert mru_ids(x) == ['d', 'c', 'b', 'a']
		ranked := x.rank(0, 4)!
		assert ranked.filter(it.pinned).map(it.id) == ['c', 'a']
		unpinned := x.set_pinned('c', false)!
		missing := x.set_pinned('z', true)!
		assert unpinned && !missing && x.len() == 4
		after := if pins_first { ['a', 'b', 'd', 'c'] } else { ['b', 'd', 'c', 'a'] }
		assert ranked_ids(x, 4) == after
	}
}

fn test_equal_scores_go_by_the_latest_visit() {
	mut x := index_of(FrecencyConfig{})
	// The ids are in neither order, so that only the visits can explain the result.
	x.record_visit('b', 1, 5)!
	x.record_visit('c', 1, 6)!
	x.record_visit('a', 1, 6)!
	x.record_visit('d', 1, 6)!
	assert ranked_ids(x, 6) == ['d', 'a', 'c', 'b'] && mru_ids(x) == ['d', 'a', 'c', 'b']
	// Another visit in the same millisecond moves c up.
	x.record_visit('c', 1, 6)!
	assert mru_ids(x) == ['c', 'd', 'a', 'b']
}

fn test_mru_ignores_scores_and_pins() {
	mut x := index_of(FrecencyConfig{})
	x.record_visit('heavy', 100, 1)!
	x.record_visit('light', 1, hour + 2)!
	x.set_pinned('heavy', true)!
	latest := x.mru(0)!
	assert latest.map(it.id) == ['light', 'heavy']
	// The scores are as of the last visit, when heavy was just over an hour old.
	assert latest.map(it.score) == [u64(100), 7_000]
}

fn test_the_lowest_unpinned_item_is_evicted() {
	mut x := index_of(FrecencyConfig{ max_items: 3 })
	x.record_visit('a', 3, 1)!
	x.record_visit('b', 1, 2)!
	x.record_visit('c', 2, 3)!
	x.record_visit('d', 1, 4)!
	assert mru_ids(x) == ['d', 'c', 'a'] && x.len() == 3
	// A known id needs no room.
	x.record_visit('c', 1, 5)!
	assert mru_ids(x) == ['c', 'd', 'a']
	x.set_pinned('d', true)!
	x.record_visit('e', 1, 6)!
	assert mru_ids(x) == ['e', 'c', 'd']
	x.record_visit('f', 1, 7)!
	assert mru_ids(x) == ['f', 'c', 'd']
	// An evicted item starts over.
	again := x.record_visit('a', 1, 8)!
	assert again.total_visits == 1 && again.score == 100 && mru_ids(x) == ['a', 'c', 'd']
	for id in ['a', 'c', 'd'] {
		item := x.inspect(id, 8)!
		assert item.id == id
	}
}

fn test_eviction_uses_the_scores_at_now() {
	// At 10 the first item still leads with 400 to 300. At 11 its visit is old and it has 4.
	config := FrecencyConfig{
		max_items:    2
		buckets:      [DecayBucket{10, 100}]
		older_weight: 1
	}
	for now in [u64(10), 11] {
		mut x := index_of(config)
		x.record_visit('first', 4, 0)!
		x.record_visit('second', 3, 5)!
		x.record_visit('third', 1, now)!
		expected := if now == 10 { ['third', 'first'] } else { ['third', 'second'] }
		assert mru_ids(x) == expected
	}
}

fn test_eviction_between_equal_scores_takes_the_oldest_visit() {
	mut x := index_of(FrecencyConfig{ max_items: 3 })
	x.record_visit('b', 1, 1)!
	x.record_visit('a', 1, 1)!
	x.record_visit('c', 1, 1)!
	x.record_visit('d', 1, 1)!
	assert mru_ids(x) == ['d', 'c', 'a']
	x.record_visit('e', 1, 1)!
	assert mru_ids(x) == ['e', 'd', 'c']
}

fn test_an_index_full_of_pins_refuses_new_ids() {
	mut x := index_of(FrecencyConfig{ max_items: 2 })
	x.record_visit('a', 1, 1)!
	x.record_visit('b', 1, 2)!
	x.set_pinned('a', true)!
	x.set_pinned('b', true)!
	before := state(x)
	msg := visit_err(mut x, 'c', 1, 3)
	assert msg == all_pinned && state(x) == before
	x.record_visit('a', 1, 3)!
	assert mru_ids(x) == ['a', 'b']
	x.set_pinned('a', false)!
	x.record_visit('c', 1, 4)!
	assert mru_ids(x) == ['c', 'b']
}

fn test_the_largest_index_holds_its_limit() {
	mut x := index_of(FrecencyConfig{ max_items: max_items_limit })
	for i in 0 .. max_items_limit {
		x.record_visit('id${i}', 1, u64(i))!
	}
	assert x.len() == max_items_limit
	x.record_visit('one-more', 1, u64(max_items_limit))!
	latest := x.mru(0)!
	assert x.len() == max_items_limit && latest.len == max_items_limit
	assert latest[0].id == 'one-more' && latest.last().id == 'id1'
}

fn test_remove() {
	mut x := index_of(FrecencyConfig{})
	for i, id in ['a', 'b', 'c', 'd'] {
		x.record_visit(id, i + 1, u64(i))!
	}
	x.set_pinned('b', true)!
	removed := x.remove('b')!
	again := x.remove('b')!
	assert removed && !again && x.len() == 3 && inspect_err(x, 'b', 3) == unknown_id
	// The items after the removed one are still found by id.
	assert score_of(x, 'a', 3) == 100 && score_of(x, 'c', 3) == 300 && score_of(x, 'd', 3) == 400
	x.record_visit('d', 1, 4)!
	assert score_of(x, 'd', 4) == 500 && mru_ids(x) == ['d', 'c', 'a']
	fresh := x.record_visit('b', 1, 5)!
	assert !fresh.pinned && fresh.total_visits == 1
}

fn test_clear() {
	mut x := index_of(FrecencyConfig{})
	for i, id in ['a', 'b', 'c', 'd'] {
		x.record_visit(id, 1, u64(i))!
	}
	x.set_pinned('b', true)!
	x.set_pinned('d', true)!
	mut everything := x
	dropped := x.clear_unpinned()!
	assert dropped == 2 && mru_ids(x) == ['d', 'b'] && score_of(x, 'd', 3) == 100
	none_left := x.clear_unpinned()!
	assert none_left == 0 && x.len() == 2
	all := everything.clear_all()!
	nothing := everything.clear_all()!
	assert all == 4 && nothing == 0 && everything.len() == 0
	// The clock and the sequence numbers go on.
	assert everything.next_seq == 5 && everything.last_now_ms == 3
	early := everything.record_visit('a', 1, 2)!
	assert early.last_visit_ms == 3
}

fn test_an_earlier_time_counts_as_the_last_recorded_one() {
	mut x := index_of(FrecencyConfig{ max_items: 2 })
	x.record_visit('a', 1, 0)!
	x.record_visit('b', 1, hour + 1)!
	before := state(x)
	for now in [u64(0), hour] {
		ranked := x.rank(0, now)!
		at_last := x.rank(0, hour + 1)!
		assert ranked == at_last && ranked.map(it.score) == [u64(100), 70]
		assert score_of(x, 'a', now) == 70 && state(x) == before
	}
	again := x.record_visit('b', 2, 5)!
	assert again == RankedItem{ id: 'b', score: 300, total_visits: 2, last_visit_ms: hour + 1 }
	// Eviction uses the same time, and the order of the calls still settles equal times.
	x.record_visit('c', 1, 0)!
	assert mru_ids(x) == ['c', 'b'] && x.last_now_ms == hour + 1
	later := x.record_visit('c', 1, hour + 2)!
	assert later.last_visit_ms == hour + 2 && x.last_now_ms == hour + 2
}

fn test_looking_ahead_does_not_move_the_clock() {
	mut x := index_of(FrecencyConfig{})
	x.record_visit('a', 1, 50)!
	before := state(x)
	for op in ['rank', 'inspect', 'mru'] {
		msg := call(mut x, op, 'a', 1_000)
		assert msg == '', op
		assert state(x) == before, op
	}
	x.record_visit('a', 1, 50)!
	assert x.last_now_ms == 50 && x.next_seq == 3
}

fn populated() FrecencyIndex {
	mut x := index_of(FrecencyConfig{ max_items: 3, visits_per_item: 2 })
	for i, id in ['a', 'b', 'c', 'a'] {
		x.record_visit(id, 1, u64(i)) or { panic(err.msg()) }
	}
	x.set_pinned('b', true) or { panic(err.msg()) }
	return x
}

fn test_every_change_leaves_the_original_alone() {
	for op in changing_ops {
		for id in ['a', 'b'] {
			if (op == 'pin' && id == 'b') || (op == 'unpin' && id == 'a') {
				continue
			}
			base := populated()
			before := state(base)
			mut copied := base
			msg := call(mut copied, op, id, 9)
			assert msg == '', op
			assert state(base) == before, op
			assert state(copied) != before, op
		}
	}
}

fn test_two_copies_that_grow_stay_apart() {
	mut base := index_of(FrecencyConfig{})
	for i in 0 .. 5 {
		base.record_visit('a', 1, u64(i))!
		base.record_visit('b${i}', 1, u64(i))!
	}
	before := state(base)
	mut left := base
	mut right := base
	left.record_visit('left', 1, 5)!
	right.record_visit('right', 1, 5)!
	left.record_visit('a', 2, 6)!
	right.record_visit('a', 3, 6)!
	assert state(base) == before
	assert score_of(left, 'a', 6) == 700 && score_of(right, 'a', 6) == 800
	assert mru_ids(left)[..2] == ['a', 'left'] && mru_ids(right)[..2] == ['a', 'right']
	assert inspect_err(left, 'right', 6) == unknown_id && inspect_err(right, 'left', 6) == unknown_id
}

fn test_returned_items_are_copies() {
	x := populated()
	before := state(x)
	mut ranked := x.rank(0, 9)!
	mut latest := x.mru(0)!
	ranked[0] = RankedItem{ id: 'changed' }
	latest.clear()
	assert state(x) == before && ranked[0].id == 'changed' && latest.len == 0
}

fn restore_err(config FrecencyConfig, saved IndexSnapshot) string {
	restore_index(config, saved) or { return err.msg() }
	return ''
}

fn through_json(x FrecencyIndex) IndexSnapshot {
	saved := x.snapshot() or { panic(err.msg()) }
	return json2.decode[IndexSnapshot](json2.encode(saved)) or { panic(err.msg()) }
}

fn test_a_saved_index_ranks_the_same_after_a_restart() {
	mut x := index_of(FrecencyConfig{})
	for i in 0 .. 30 {
		x.record_visit('a', 1 + i % 3, u64(i) * day)!
	}
	// These three share a millisecond, and the last item of the array is not the last visited one.
	for id in ['My Notes/é.md', 'b', 'c', 'b'] {
		x.record_visit(id, 1, 29 * day)!
	}
	x.set_pinned('c', true)!
	mut y := restore_index(FrecencyConfig{}, through_json(x))!
	for now in [u64(0), 29 * day, 31 * day, 90 * day] {
		want := x.rank(0, now)!
		got := y.rank(0, now)!
		assert got == want
	}
	assert mru_ids(y) == ['b', 'c', 'My Notes/é.md', 'a'] && mru_ids(x) == mru_ids(y)
	mut first := x.record_visit('a', 2, 30 * day)!
	mut second := y.record_visit('a', 2, 30 * day)!
	assert first == second && second.total_visits == 31 && mru_ids(y)[0] == 'a'
}

fn test_a_snapshot_keeps_the_clock_and_extreme_values() {
	mut x := index_of(FrecencyConfig{})
	x.record_visit('a', 1, 1)!
	x.record_visit('gone', 1, max_u64)!
	x.remove('gone')!
	x.items[0] = ItemRec{ ...x.items[0], total_visits: max_total_visits }
	y := restore_index(FrecencyConfig{}, through_json(x))!
	assert y.last_now_ms == max_u64 && score_of(y, 'a', 1) == 10 * max_total_visits
	empty := restore_index(FrecencyConfig{}, IndexSnapshot{})!
	assert empty.is_initialized() && empty.len() == 0 && empty.next_seq == 1
}

fn test_a_snapshot_and_its_indexes_are_independent() {
	x := populated()
	before := state(x)
	saved := x.snapshot()!
	mut y := restore_index(x.config, saved)!
	mut z := restore_index(x.config, saved)!
	y.record_visit('a', 5, 9)!
	z.record_visit('d', 5, 9)!
	again := x.snapshot()!
	assert state(x) == before && saved == again
	assert y.len() == 3 && mru_ids(y)[0] == 'a' && inspect_err(y, 'd', 9) == unknown_id
}

fn test_restoring_into_smaller_limits() {
	mut x := index_of(FrecencyConfig{})
	for i, id in ['low', 'pinned', 'high', 'high', 'high', 'mid', 'mid'] {
		x.record_visit(id, i + 1, u64(i))!
	}
	x.set_pinned('pinned', true)!
	saved := x.snapshot()!
	small := FrecencyConfig{ max_items: 2, visits_per_item: 2 }
	mut y := restore_index(small, saved)!
	assert mru_ids(y) == ['high', 'pinned'] && y.items.last().visits.map(it.boost) == [
		4,
		5,
	]
	assert score_of(y, 'high', 6) == 1350
	y.record_visit('new', 100, 7)!
	assert mru_ids(y) == ['new', 'pinned']
	x.set_pinned('low', true)!
	x.set_pinned('mid', true)!
	pins := x.snapshot()!
	assert restore_err(small, pins) == 'frecency: there are more saved pinned items than max_items'
	assert restore_err(FrecencyConfig{ max_items: 0 }, saved) == 'frecency: max_items must be 1 to 2048'
}

fn test_restore_refuses_bad_snapshots() {
	good := ItemSnapshot{ id: 'a', visits: [Visit{1, 1}, Visit{3, 2}], total_visits: 2 }
	count_msg := 'frecency: the number of saved visits must be 1 to 16'
	total_msg := 'frecency: saved total_visits is out of range'
	boost_msg := 'frecency: a saved boost must be 1 to 100'
	time_msg := 'frecency: saved visits must not go back or be after last_now_ms'
	order_msg := 'frecency: saved items must be in the order of their last visits'
	assert restore_err(FrecencyConfig{}, IndexSnapshot{[good], 3}) == ''
	cases := {
		'id':      bad_id
		'control': bad_id
		'none':    count_msg
		'many':    count_msg
		'total':   total_msg
		'huge':    total_msg
		'boost0':  boost_msg
		'boost':   boost_msg
		'back':    time_msg
		'future':  time_msg
	}
	bad := {
		'id':      ItemSnapshot{ ...good, id: '' }
		'control': ItemSnapshot{ ...good, id: 'SECRET\n' }
		'none':    ItemSnapshot{ ...good, visits: [] }
		'many':    ItemSnapshot{ ...good, visits: []Visit{len: 17, init: Visit{1, 1}}, total_visits: 17 }
		'total':   ItemSnapshot{ ...good, total_visits: 1 }
		'huge':    ItemSnapshot{ ...good, total_visits: max_total_visits + 1 }
		'boost0':  ItemSnapshot{ ...good, visits: [Visit{1, 0}, Visit{3, 1}] }
		'boost':   ItemSnapshot{ ...good, visits: [Visit{1, 1}, Visit{3, 101}] }
		'back':    ItemSnapshot{ ...good, visits: [Visit{3, 1}, Visit{1, 1}] }
		'future':  ItemSnapshot{ ...good, visits: [Visit{1, 1}, Visit{4, 1}] }
	}
	for name, msg in cases {
		assert restore_err(FrecencyConfig{}, IndexSnapshot{[bad[name]], 3}) == msg, name
	}
	twice := IndexSnapshot{[good, good], 3}
	assert restore_err(FrecencyConfig{}, twice) == 'frecency: a saved id occurs twice'
	older := ItemSnapshot{ id: 'b', visits: [Visit{2, 1}], total_visits: 1 }
	assert restore_err(FrecencyConfig{}, IndexSnapshot{[good, older], 3}) == order_msg
	assert restore_err(FrecencyConfig{}, IndexSnapshot{[older, good], 3}) == ''
	crowd := IndexSnapshot{[]ItemSnapshot{len: max_items_limit + 1, init: good}, 3}
	assert restore_err(FrecencyConfig{}, crowd) == 'frecency: the number of saved items must be 0 to 2048'
}

struct Lcg {
mut:
	state u64
}

fn (mut r Lcg) below(n int) int {
	r.state = r.state * u64(6364136223846793005) + u64(1442695040888963407)
	return int((r.state >> 33) % u64(n))
}

// The model keeps every visit of an item and counts them afresh for each question, where the index
// keeps the latest ones and a total. It orders items by counting how many beat each one.
struct ModelVisit {
	at    u64
	boost int
	no    int
}

struct ModelItem {
	id string
mut:
	visits []ModelVisit
	pinned bool
}

struct Model {
	keep       int
	max_items  int
	pins_first bool
mut:
	items  []ModelItem
	visits int
}

// The weights are those of the buckets in the random test: 60 up to 8, 25 up to 30, 24 up to 90, 3.
fn model_weight(age u64) int {
	if age > 90 { return 3 }
	if age > 30 { return 24 }
	return if age > 8 { 25 } else { 60 }
}

fn (m &Model) score(item ModelItem, now u64) u64 {
	mut points := 0
	mut counted := 0
	for k := item.visits.len - 1; k >= 0 && counted < m.keep; k-- {
		points += item.visits[k].boost * model_weight(now - item.visits[k].at)
		counted++
	}
	return u64(points * item.visits.len / counted)
}

// beats compares the items by the number of their last visit, which also settles equal times.
fn (m &Model) beats(a ModelItem, b ModelItem, now u64, pins bool, scores bool) bool {
	if pins && a.pinned != b.pinned { return a.pinned }
	if scores && m.score(a, now) != m.score(b, now) { return m.score(a, now) > m.score(b, now) }
	return a.visits.last().no > b.visits.last().no
}

fn (m &Model) order(now u64, pins bool, scores bool) []string {
	mut ids := []string{len: m.items.len}
	for a in m.items {
		mut place := 0
		for b in m.items {
			if m.beats(b, a, now, pins, scores) { place++ }
		}
		ids[place] = a.id
	}
	return ids
}

fn (m &Model) find(id string) int {
	for i, item in m.items {
		if item.id == id { return i }
	}
	return -1
}

// visit returns false when the index must refuse the visit.
fn (mut m Model) visit(id string, boost int, now u64) bool {
	if m.find(id) < 0 {
		if m.items.len == m.max_items {
			mut victim := ''
			for other in m.order(now, false, true) {
				if !m.items[m.find(other)].pinned { victim = other }
			}
			if victim == '' { return false }
			m.items.delete(m.find(victim))
		}
		m.items << ModelItem{ id: id }
	}
	m.visits++
	m.items[m.find(id)].visits << ModelVisit{now, boost, m.visits}
	return true
}

fn (m &Model) check_same(x FrecencyIndex, now u64) ! {
	ranked := x.rank(0, now)!
	latest := x.mru(0)!
	assert ranked.map(it.id) == m.order(now, m.pins_first, true)
	assert latest.map(it.id) == m.order(now, false, false)
	assert x.len() == m.items.len
	for item in m.items {
		seen := x.inspect(item.id, now)!
		assert seen.score == m.score(item, now) && seen.total_visits == u64(item.visits.len)
		assert seen.last_visit_ms == item.visits.last().at && seen.pinned == item.pinned
		assert ranked.filter(it.id == item.id) == [seen]
	}
}

fn test_random_operations_match_a_model_that_keeps_every_visit() {
	mut refused := 0
	mut evicted := 0
	for round in 0 .. 12 {
		config := FrecencyConfig{
			max_items:       2 + round % 6
			visits_per_item: 1 + (round * 5) % 16
			buckets:         [DecayBucket{8, 60}, DecayBucket{30, 25}, DecayBucket{90, 24}]
			older_weight:    3
			pins_first:      round % 2 == 0
		}
		mut r := Lcg{ state: u64(round + 1) }
		mut x := index_of(config)
		mut m := Model{ keep: config.visits_per_item, max_items: config.max_items, pins_first: config.pins_first }
		mut now := u64(0)
		for _ in 0 .. 500 {
			now += u64(r.below(3) * r.below(8))
			id := 'i${r.below(config.max_items + 3)}'
			op := r.below(40)
			if op < 30 {
				boost := 1 + r.below(4)
				before := state(x)
				size := m.items.len
				is_new := m.find(id) < 0
				accepted := m.visit(id, boost, now)
				msg := visit_err(mut x, id, boost, now)
				if accepted {
					assert msg == ''
					if is_new && m.items.len == size { evicted++ }
				} else {
					assert msg == all_pinned && state(x) == before
					refused++
				}
			} else if op < 38 {
				pinned := r.below(5) < 3
				at := m.find(id)
				found := x.set_pinned(id, pinned)!
				assert found == (at >= 0)
				if at >= 0 { m.items[at].pinned = pinned }
			} else if op == 38 {
				at := m.find(id)
				removed := x.remove(id)!
				assert removed == (at >= 0)
				if at >= 0 { m.items.delete(at) }
			} else {
				size := m.items.len
				keep := r.below(4) > 0
				m.items = m.items.filter(keep && it.pinned)
				count := if keep { x.clear_unpinned()! } else { x.clear_all()! }
				assert count == size - m.items.len
			}
			// Going through a snapshot now and then must not show.
			if r.below(20) == 0 {
				saved := x.snapshot()!
				x = restore_index(config, saved)!
			}
			m.check_same(x, now)!
			// The same items some time later, when other weights apply.
			m.check_same(x, now + u64(r.below(100)))!
		}
	}
	assert refused >= 20 && evicted >= 200
}
