module clipring

import x.json2

const not_constructed = 'clipring: construct the ring with new_ring'
const time_back = 'clipring: now_ms must not go back'
const payload_len = 'clipring: payload must be from 1 to max_entry_bytes bytes'
const bad_utf8 = 'clipring: payload must be valid UTF-8'
const bad_mime = 'clipring: mime must be a lowercase type/subtype of at most 128 bytes'
const bad_sensitivity = 'clipring: unknown sensitivity'
const too_many_tags = 'clipring: too many tags'
const bad_tag = 'clipring: a tag must be 1 to 64 bytes of UTF-8 without controls or white space'
const repeated_tag = 'clipring: tags must not repeat'
const expires_at_once = 'clipring: entry would expire at once'
const pinned_dedup = 'clipring: a pinned entry cannot become sensitive or expire'
const ids_used = 'clipring: every entry id has been used'
const no_room = 'clipring: pinned entries leave no room'
const zero_id = 'clipring: id must not be 0'
const pin_refused = 'clipring: a sensitive or expiring entry cannot be pinned'
const empty_ring = 'clipring: no entry is left to rotate to'
const time_ops = ['sweep', 'push', 'pin', 'unpin', 'remove', 'next', 'prev', 'clear_unpinned',
	'clear_all']!
const all_ops = ['sweep', 'push', 'pin', 'unpin', 'remove', 'next', 'prev', 'clear_unpinned',
	'clear_all', 'by_mime', 'by_tag']!
const bad_utf8_samples = ['x\xc2', '\x80', 'a\xbfb', '\xc0\xaf', '\xc1\xbf', '\xe0\x80\xaf', '\xe0\x9f\xbf',
	'\xf0\x80\x80\xaf', '\xf0\x8f\xbf\xbf', '\xed\xa0\x80', '\xed\xbf\xbf', '\xf4\x90\x80\x80',
	'\xf5\x80\x80\x80', '\xff', '\xe2\x82', 'a\xe2\x82b', '\xf0\x9f\x98', '\xc2\x41']!
// The 25 Unicode White_Space code points.
const white_space = [u32(0x09), 0x0a, 0x0b, 0x0c, 0x0d, 0x20, 0x85, 0xa0, 0x1680, 0x2000, 0x2001,
	0x2002, 0x2003, 0x2004, 0x2005, 0x2006, 0x2007, 0x2008, 0x2009, 0x200a, 0x2028, 0x2029, 0x202f,
	0x205f, 0x3000]!
const neighbors = [u32(0xa1), 0x167f, 0x1681, 0x1fff, 0x200b, 0x2027, 0x202a, 0x2030, 0x205e, 0x2060,
	0x2fff, 0x3001]!

fn ring_of(config RingConfig) ClipRing {
	return new_ring(config, 0) or { panic(err.msg()) }
}

fn value(payload string) PushSpec {
	return PushSpec{
		payload: payload
	}
}

fn payloads(r ClipRing) []string {
	return r.list().map(it.payload)
}

// state shows every field, so that a failed call can be checked to change nothing.
fn state(r ClipRing) string {
	return '${r.initialized} ${r.config} ${r.entries} ${r.cursor} ${r.used_bytes} ${r.next_id} ${r.last_now_ms}'
}

fn config_err(config RingConfig) string {
	new_ring(config, 0) or { return err.msg() }
	return ''
}

fn push_err(mut r ClipRing, spec PushSpec, now u64) string {
	r.push(spec, now) or { return err.msg() }
	return ''
}

fn pin_err(mut r ClipRing, id u64, pinned bool, now u64) string {
	r.set_pinned(id, pinned, now) or { return err.msg() }
	return ''
}

fn mime_query_err(r ClipRing, mime string) string {
	r.filter_by_mime(mime) or { return err.msg() }
	return ''
}

fn tag_query_err(r ClipRing, tag string) string {
	r.filter_by_tag(tag) or { return err.msg() }
	return ''
}

// call runs one fallible method by name and returns its error, or '' when it succeeds.
fn call(mut r ClipRing, op string, now u64) string {
	match op {
		'sweep' { r.sweep(now) or { return err.msg() } }
		'push' { r.push(value('x'), now) or { return err.msg() } }
		'pin' { r.set_pinned(1, true, now) or { return err.msg() } }
		'unpin' { r.set_pinned(1, false, now) or { return err.msg() } }
		'remove' { r.remove(1, now) or { return err.msg() } }
		'next' { r.rotate_next(now) or { return err.msg() } }
		'prev' { r.rotate_prev(now) or { return err.msg() } }
		'clear_unpinned' { r.clear_unpinned(now) or { return err.msg() } }
		'clear_all' { r.clear_all(now) or { return err.msg() } }
		'by_mime' { r.filter_by_mime('text/plain') or { return err.msg() } }
		'by_tag' { r.filter_by_tag('t') or { return err.msg() } }
		else { panic('unknown op') }
	}
	return ''
}

fn has_current(r ClipRing) bool {
	r.current() or { return false }
	return true
}

fn has_entry(r ClipRing, id u64) bool {
	r.get(id) or { return false }
	return true
}

fn current_id(r ClipRing) u64 {
	e := r.current() or { return 0 }
	return e.id
}

fn entry(r ClipRing, id u64) ClipEntry {
	return r.get(id) or { panic('no entry') }
}

fn utf8_of(code u32) string {
	return rune(code).str()
}

fn check_fails_closed(base ClipRing) {
	for op in all_ops {
		mut r := base
		msg := call(mut r, op, 5)
		assert msg == not_constructed, op
	}
	assert !base.is_initialized()
	assert base.len() == 0 && base.total_bytes() == 0 && base.list().len == 0
	assert !has_current(base) && !has_entry(base, 1)
}

fn test_readme_example() {
	mut ring := new_ring(RingConfig{ max_entries: 3 }, 0)!
	first := ring.push(PushSpec{ payload: 'hello' }, 10)!
	ring.push(PushSpec{ payload: 'hunter2', sensitivity: .sensitive }, 20)!
	ring.set_pinned(first, true, 30)!
	assert ring.list().map(it.payload) == ['hunter2', 'hello']
	popped := ring.rotate_next(40)!
	assert popped.payload == 'hello'
	purged := ring.sweep(30_020)! // The sensitive entry expires 30 s after its push.
	assert purged == 1 && ring.list().map(it.payload) == ['hello']
}

fn test_config_bounds() {
	entries_msg := 'clipring: max_entries must be from 1 to 512'
	total_msg := 'clipring: max_total_bytes must be from 1 to 4194304'
	entry_msg := 'clipring: max_entry_bytes must be from 1 to 262144 and at most max_total_bytes'
	ttl_msg := 'clipring: default_sensitive_ttl_ms must be at least 1'
	assert config_err(RingConfig{ max_entries: 0 }) == entries_msg
	assert config_err(RingConfig{ max_entries: -1 }) == entries_msg
	assert config_err(RingConfig{ max_entries: max_ring_entries + 1 }) == entries_msg
	assert config_err(RingConfig{ max_total_bytes: 0 }) == total_msg
	assert config_err(RingConfig{ max_total_bytes: -5 }) == total_msg
	assert config_err(RingConfig{ max_total_bytes: max_total_bytes + 1 }) == total_msg
	assert config_err(RingConfig{ max_entry_bytes: 0 }) == entry_msg
	assert config_err(RingConfig{ max_total_bytes: max_total_bytes, max_entry_bytes: max_entry_bytes + 1 }) == entry_msg
	assert config_err(RingConfig{ max_total_bytes: 99, max_entry_bytes: 100 }) == entry_msg
	assert config_err(RingConfig{ default_sensitive_ttl_ms: 0 }) == ttl_msg
	assert config_err(RingConfig{}) == ''
	assert config_err(RingConfig{ max_total_bytes: 100, max_entry_bytes: 100 }) == ''
	assert config_err(RingConfig{
		max_entries:              1
		max_total_bytes:          1
		max_entry_bytes:          1
		default_sensitive_ttl_ms: 1
	}) == ''
	assert config_err(RingConfig{
		max_entries:              max_ring_entries
		max_total_bytes:          max_total_bytes
		max_entry_bytes:          max_entry_bytes
		default_sensitive_ttl_ms: max_u64
	}) == ''
}

fn test_the_largest_ring_holds_its_limits() {
	mut r := ring_of(RingConfig{
		max_entries:     max_ring_entries
		max_total_bytes: max_total_bytes
		max_entry_bytes: max_entry_bytes
	})
	for i in 0 .. max_ring_entries {
		r.push(value('entry ${i}'), 1)!
	}
	assert r.len() == max_ring_entries
	r.push(value('one more'), 2)!
	assert r.len() == max_ring_entries && payloads(r)[max_ring_entries - 1] == 'entry 1'
	r.clear_all(3)!
	// 16 payloads of max_entry_bytes fill max_total_bytes exactly.
	for i in 0 .. 16 {
		r.push(value('${i % 10}${i / 10}' + 'x'.repeat(max_entry_bytes - 2)), 4)!
	}
	assert r.len() == 16 && r.total_bytes() == max_total_bytes
	r.push(value('a'), 5)!
	assert r.len() == 16 && r.total_bytes() == max_total_bytes - max_entry_bytes + 1
	before := state(r)
	msg := push_err(mut r, value('y'.repeat(max_entry_bytes + 1)), 6)
	assert msg == payload_len && state(r) == before
}

fn test_zero_value_fails_closed() {
	check_fails_closed(ClipRing{})
}

fn test_json_decoding_cannot_fill_in_a_ring() {
	forged := '{"id":1,"payload":"forged","mime":"text/plain","pinned":true}'
	fields := '"config":{"max_entries":4},"entries":[${forged}],"cursor":0,"used_bytes":6,"next_id":2,"last_now_ms":0'
	decoded := json2.decode[ClipRing]('{"initialized":true,${fields}}')!
	check_fails_closed(decoded)
	assert !decoded.initialized && decoded.entries.len == 0 && decoded.next_id == 0
	assert decoded.used_bytes == 0 && decoded.cursor == 0 && decoded.last_now_ms == 0
}

fn test_a_new_ring_is_empty() {
	r := new_ring(RingConfig{}, 100)!
	assert r.is_initialized() && r.len() == 0 && r.total_bytes() == 0 && r.list().len == 0
	assert !has_current(r) && !has_entry(r, 1)
	assert r.cursor == -1 && r.next_id == 1 && r.last_now_ms == 100
	mut early := r
	msg := call(mut early, 'sweep', 99)
	assert msg == time_back
}

fn test_push_keeps_the_newest_first() {
	mut r := ring_of(RingConfig{})
	a := r.push(value('alpha'), 1)!
	b := r.push(PushSpec{ payload: 'beta', mime: 'text/html', tags: ['x', 'y'] }, 2)!
	assert a == 1 && b == 2 && r.next_id == 3
	assert payloads(r) == ['beta', 'alpha'] && r.len() == 2 && r.total_bytes() == 9
	cur := r.current() or { panic('no current entry') }
	assert cur.id == b && cur.mime == 'text/html' && cur.tags == ['x', 'y'] && cur.copied_at_ms == 2
	assert !cur.has_expiry && cur.expires_at_ms == 0 && !cur.pinned && cur.sensitivity == .normal
	got := entry(r, a)
	assert got.payload == 'alpha' && got.mime == 'text/plain' && got.tags.len == 0
	assert !has_entry(r, 0) && !has_entry(r, 3)
	r.push(value('gamma'), 2)!
	assert r.last_now_ms == 2 && current_id(r) == 3
}

fn test_payload_length() {
	mut r := ring_of(RingConfig{ max_total_bytes: 100, max_entry_bytes: 10 })
	r.push(value('x'.repeat(10)), 1)!
	r.push(value('x'), 1)!
	before := state(r)
	too_long := push_err(mut r, value('y'.repeat(11)), 2)
	empty := push_err(mut r, value(''), 2)
	assert too_long == payload_len && empty == payload_len && state(r) == before
}

fn test_payload_is_any_valid_utf8() {
	mut r := ring_of(RingConfig{})
	for good in ['line 1\n\tline 2\r\n', '  spaced  ', 'nul\x00byte', '\xc2\x80\xc2\x9f', '\xed\x9f\xbf',
		'\xee\x80\x80', '\xf4\x8f\xbf\xbf', 'é ✓ 𝄞', ' 　'] {
		r.push(value(good), 1)!
		assert payloads(r)[0] == good
	}
	for bad in bad_utf8_samples {
		before := state(r)
		msg := push_err(mut r, value(bad), 2)
		assert msg == bad_utf8, bad.bytes().hex()
		assert state(r) == before
	}
}

fn test_tags_refuse_controls_and_white_space() {
	mut r := ring_of(RingConfig{})
	mut refused := []string{}
	for c in 0 .. 0x21 {
		refused << u8(c).ascii_str()
	}
	refused << '\x7f'
	for c in 0x80 .. 0xa0 {
		refused << [u8(0xc2), u8(c)].bytestr()
	}
	for code in white_space {
		refused << utf8_of(code)
		refused << 'a${utf8_of(code)}b'
	}
	refused << ['', 'x\xc2', '\xed\xa0\x80', 'x'.repeat(max_tag_len + 1), 'é'.repeat(32) + 'x']
	for tag in refused {
		before := state(r)
		msg := push_err(mut r, PushSpec{ payload: 'p', tags: [tag] }, 1)
		assert msg == bad_tag, tag.bytes().hex()
		assert state(r) == before
		query := tag_query_err(r, tag)
		assert query == bad_tag, tag.bytes().hex()
	}
	mut accepted := ['tag-1']
	for code in neighbors {
		accepted << utf8_of(code)
	}
	accepted << ['é', 'x'.repeat(max_tag_len), 'é'.repeat(32), '¡x']
	for tag in accepted {
		id := r.push(PushSpec{ payload: 'p', tags: [tag] }, 1)!
		assert entry(r, id).tags == [tag], tag.bytes().hex()
		found := r.filter_by_tag(tag)!
		assert found.len == 1, tag.bytes().hex()
	}
}

fn test_tag_count_and_repeats() {
	mut r := ring_of(RingConfig{})
	sixteen := []string{len: max_tags_per_entry, init: 't${index}'}
	id := r.push(PushSpec{ payload: 'p', tags: sixteen }, 1)!
	assert entry(r, id).tags == sixteen
	mut seventeen := sixteen.clone()
	seventeen << 'one more'
	before := state(r)
	too_many := push_err(mut r, PushSpec{ payload: 'q', tags: seventeen }, 2)
	repeated := push_err(mut r, PushSpec{ payload: 'q', tags: ['a', 'b', 'a'] }, 2)
	assert too_many == too_many_tags && repeated == repeated_tag && state(r) == before
}

fn test_mime_types() {
	mut r := ring_of(RingConfig{})
	longest := 'a/' + 'b'.repeat(max_mime_len - 2)
	// RFC 6838 section 4.2 allows ! # $ & ^ after the first character of each part.
	for good in ['text/plain', 'text/html', 'application/vnd.api+json', 'image/svg+xml',
		'x-custom/a_b-c.d', '0/9', 'text/a!b', 'text/a#b', 'text/a\$b', 'text/a&b', 'text/a^b',
		'a!#\$&^/z^&\$#!', longest] {
		r.push(PushSpec{ payload: 'p', mime: good }, 1)!
		found := r.filter_by_mime(good)!
		assert found.len == 1 && found[0].mime == good, good
	}
	for bad in ['', 'text', 'Text/plain', 'text/Plain', 'text//plain', 'text/plain/x', '/plain',
		'text/', '.text/plain', 'text/-plain', 'text/+x', '!text/plain', 'text/#x', '\$/x', 'text/&x',
		'^text/x', 'text/a*b', 'text/a%b', 'text/a(b)', ' text/plain', 'text/plain ', 'text/pl ain',
		'text/plain;charset=utf-8', 't\xc3\xabxt/plain', 'text/plain\n', longest + 'b'] {
		before := state(r)
		msg := push_err(mut r, PushSpec{ payload: 'p', mime: bad }, 2)
		assert msg == bad_mime, bad
		assert state(r) == before
		query := mime_query_err(r, bad)
		assert query == bad_mime, bad
	}
}

fn test_filters() {
	mut r := ring_of(RingConfig{})
	r.push(PushSpec{ payload: 'a', tags: ['red', 'blue'] }, 1)!
	r.push(PushSpec{ payload: '<b>b</b>', mime: 'text/html', tags: ['red'] }, 2)!
	r.push(value('c'), 3)!
	plain := r.filter_by_mime('text/plain')!
	html := r.filter_by_mime('text/html')!
	png := r.filter_by_mime('image/png')!
	// One assert per list, since V 0.5.2 emits broken C for two .map calls joined by && in one assert.
	assert plain.map(it.payload) == ['c', 'a']
	assert html.map(it.payload) == ['<b>b</b>'] && png.len == 0
	red := r.filter_by_tag('red')!
	blue := r.filter_by_tag('blue')!
	green := r.filter_by_tag('green')!
	assert red.map(it.payload) == ['<b>b</b>', 'a']
	assert blue.map(it.payload) == ['a'] && green.len == 0
	// Queries are checked even when there is nothing to search.
	empty := ring_of(RingConfig{})
	assert mime_query_err(empty, 'Text/plain') == bad_mime && tag_query_err(empty, 'a b') == bad_tag
	assert mime_query_err(empty, 'text/plain') == '' && tag_query_err(empty, 'a') == ''
}

fn test_errors_never_repeat_the_input() {
	mut r := ring_of(RingConfig{ max_total_bytes: 100, max_entry_bytes: 40 })
	mut messages := []string{}
	messages << push_err(mut r, value('SECRET-PAYLOAD\xff'), 1)
	messages << push_err(mut r, value('SECRET-PAYLOAD'.repeat(4)), 1)
	messages << push_err(mut r, PushSpec{ payload: 'p', mime: 'SECRET/Mime' }, 1)
	messages << push_err(mut r, PushSpec{ payload: 'p', tags: ['SECRET TAG'] }, 1)
	messages << push_err(mut r, PushSpec{ payload: 'p', tags: ['SECRET', 'SECRET'] }, 1)
	messages << mime_query_err(r, 'SECRET/Mime')
	messages << tag_query_err(r, 'SECRET\x01')
	for msg in messages {
		assert msg.starts_with('clipring: ') && !msg.contains('SECRET'), msg
	}
}

fn test_a_repeated_value_moves_up_and_keeps_its_id_and_pin() {
	mut r := ring_of(RingConfig{})
	a := r.push(PushSpec{ payload: 'same', tags: ['one'] }, 1)!
	r.push(value('other'), 2)!
	r.set_pinned(a, true, 3)!
	again := r.push(PushSpec{ payload: 'same', tags: ['two'] }, 4)!
	assert again == a && r.len() == 2 && r.total_bytes() == 9 && r.next_id == 3
	assert payloads(r) == ['same', 'other']
	top := r.current() or { panic('no current entry') }
	assert top.id == a && top.pinned && top.copied_at_ms == 4 && top.tags == ['two']
	html := r.push(PushSpec{ payload: 'same', mime: 'text/html' }, 5)!
	assert html == 3 && r.len() == 3 && payloads(r) == ['same', 'same', 'other']

	mut s := ring_of(RingConfig{ default_sensitive_ttl_ms: 100 })
	id := s.push(value('pw'), 10)!
	s.push(value('other'), 11)!
	same := s.push(PushSpec{ payload: 'pw', sensitivity: .sensitive }, 12)!
	secret := entry(s, id)
	assert same == id && secret.sensitivity == .sensitive && secret.has_expiry
	assert secret.expires_at_ms == 112 && current_id(s) == id
	s.push(value('other'), 13)!
	s.push(value('pw'), 14)!
	plain := entry(s, id)
	assert plain.sensitivity == .normal && !plain.has_expiry && plain.expires_at_ms == 0
	assert s.len() == 2 && s.next_id == 3
}

fn test_deduplicate_false_keeps_every_push() {
	mut r := ring_of(RingConfig{ deduplicate: false })
	x := r.push(value('dup'), 1)!
	y := r.push(value('dup'), 2)!
	assert x == 1 && y == 2 && payloads(r) == ['dup', 'dup'] && r.total_bytes() == 6
}

fn test_a_pinned_value_cannot_be_pushed_again_to_expire() {
	mut r := ring_of(RingConfig{})
	id := r.push(value('keep'), 1)!
	r.push(value('other'), 2)!
	r.set_pinned(id, true, 3)!
	before := state(r)
	sensitive := push_err(mut r, PushSpec{ payload: 'keep', sensitivity: .sensitive }, 4)
	expiring := push_err(mut r, PushSpec{ payload: 'keep', ttl_ms: 5 }, 4)
	assert sensitive == pinned_dedup && expiring == pinned_dedup && state(r) == before
	// An expired copy is gone, so the same value comes back as a new entry.
	mut t := ring_of(RingConfig{})
	old := t.push(PushSpec{ payload: 'v', ttl_ms: 5 }, 0)!
	fresh := t.push(value('v'), 5)!
	assert old == 1 && fresh == 2 && t.len() == 1 && !has_entry(t, old)
}

// Without deduplicate every push is a separate entry, so the pinned one is left as it was.
fn test_without_deduplicate_a_pinned_value_can_be_pushed_as_sensitive() {
	mut r := ring_of(RingConfig{ deduplicate: false })
	id := r.push(value('keep'), 1)!
	r.set_pinned(id, true, 2)!
	second := r.push(PushSpec{ payload: 'keep', sensitivity: .sensitive }, 3)!
	third := r.push(PushSpec{ payload: 'keep', ttl_ms: 5 }, 4)!
	assert second == 2 && third == 3 && payloads(r) == ['keep', 'keep', 'keep']
	assert entry(r, id).pinned && !entry(r, id).has_expiry
	assert !entry(r, second).pinned && entry(r, second).sensitivity == .sensitive
	assert !entry(r, third).pinned && entry(r, third).expires_at_ms == 9
}

fn test_the_oldest_unpinned_entry_is_evicted_first() {
	mut r := ring_of(RingConfig{ max_entries: 3 })
	for i in 1 .. 6 {
		r.push(value('e${i}'), u64(i))!
	}
	assert payloads(r) == ['e5', 'e4', 'e3'] && r.list().map(it.id) == [u64(5), 4, 3]
	assert r.total_bytes() == 6

	mut p := ring_of(RingConfig{ max_entries: 3 })
	first := p.push(value('p1'), 1)!
	p.set_pinned(first, true, 1)!
	p.push(value('u2'), 2)!
	p.push(value('u3'), 3)!
	p.push(value('u4'), 4)!
	assert payloads(p) == ['u4', 'u3', 'p1']
	missing := p.set_pinned(5, true, 5)!
	pinned_u3 := p.set_pinned(3, true, 5)!
	pinned_u4 := p.set_pinned(4, true, 5)!
	assert !missing && pinned_u3 && pinned_u4
	before := state(p)
	msg := push_err(mut p, value('u5'), 6)
	assert msg == no_room && state(p) == before
	p.push(value('p1'), 7)!
	assert payloads(p) == ['p1', 'u4', 'u3']
}

fn test_entries_are_evicted_to_fit_the_byte_budget() {
	mut b := ring_of(RingConfig{ max_total_bytes: 10, max_entry_bytes: 10 })
	b.push(value('aaaa'), 1)!
	b.push(value('bbbb'), 2)!
	b.push(value('cccc'), 3)!
	assert payloads(b) == ['cccc', 'bbbb'] && b.total_bytes() == 8
	b.push(value('dddddddddd'), 4)!
	assert payloads(b) == ['dddddddddd'] && b.total_bytes() == 10

	mut q := ring_of(RingConfig{ max_total_bytes: 10, max_entry_bytes: 10 })
	pid := q.push(value('pinned!'), 1)!
	q.set_pinned(pid, true, 1)!
	q.push(value('abc'), 2)!
	before := state(q)
	msg := push_err(mut q, value('wxyz'), 3)
	assert msg == no_room && state(q) == before
	q.push(value('xyz'), 3)!
	assert payloads(q) == ['xyz', 'pinned!'] && q.total_bytes() == 10
}

fn test_only_lasting_normal_entries_can_be_pinned() {
	mut r := ring_of(RingConfig{})
	s := r.push(PushSpec{ payload: 'pw', sensitivity: .sensitive }, 1)!
	t := r.push(PushSpec{ payload: 'temp', ttl_ms: 50 }, 2)!
	n := r.push(value('plain'), 3)!
	before := state(r)
	sensitive := pin_err(mut r, s, true, 4)
	expiring := pin_err(mut r, t, true, 4)
	assert sensitive == pin_refused && expiring == pin_refused && state(r) == before
	unpinned := r.set_pinned(s, false, 4)!
	pinned := r.set_pinned(n, true, 4)!
	assert unpinned && pinned && entry(r, n).pinned && !entry(r, s).pinned
	missing := r.set_pinned(99, true, 5)!
	assert !missing && r.last_now_ms == 5
	zero := pin_err(mut r, 0, true, 6)
	assert zero == zero_id && r.last_now_ms == 5
	released := r.set_pinned(n, false, 6)!
	assert released && !entry(r, n).pinned
}

fn test_entries_expire_at_their_deadline() {
	mut r := new_ring(RingConfig{ default_sensitive_ttl_ms: 100 }, 1000)!
	s := r.push(PushSpec{ payload: 'pw', sensitivity: .sensitive }, 1000)!
	c := r.push(PushSpec{ payload: 'pw2', sensitivity: .sensitive, ttl_ms: 10 }, 1000)!
	n := r.push(PushSpec{ payload: 'note', ttl_ms: 500 }, 1000)!
	r.push(value('keep'), 1000)!
	assert entry(r, s).expires_at_ms == 1100 && entry(r, c).expires_at_ms == 1010
	assert entry(r, n).expires_at_ms == 1500 && entry(r, n).sensitivity == .normal
	alive := r.sweep(1009)!
	assert alive == 0 && r.len() == 4
	custom := r.sweep(1010)!
	assert custom == 1 && !has_entry(r, c)
	still := r.sweep(1099)!
	default_ttl := r.sweep(1100)!
	assert still == 0 && default_ttl == 1 && !has_entry(r, s)
	note := r.sweep(1500)!
	last := r.sweep(max_u64)!
	assert note == 1 && last == 0 && payloads(r) == ['keep'] && r.total_bytes() == 4
}

fn test_expiry_saturates_at_max_u64() {
	assert sat_add_u64(1, 2) == 3 && sat_add_u64(max_u64 - 1, 1) == max_u64
	assert sat_add_u64(max_u64, 1) == max_u64 && sat_add_u64(2, max_u64) == max_u64
	mut r := new_ring(RingConfig{}, max_u64 - 10)!
	id := r.push(PushSpec{ payload: 'x', ttl_ms: 100 }, max_u64 - 10)!
	assert entry(r, id).expires_at_ms == max_u64
	still := r.sweep(max_u64 - 1)!
	gone := r.sweep(max_u64)!
	assert still == 0 && gone == 1
	before := state(r)
	timed := push_err(mut r, PushSpec{ payload: 'y', ttl_ms: 1 }, max_u64)
	secret := push_err(mut r, PushSpec{ payload: 'y', sensitivity: .sensitive }, max_u64)
	assert timed == expires_at_once && secret == expires_at_once && state(r) == before
	r.push(value('z'), max_u64)!
	assert payloads(r) == ['z']
}

fn test_time_must_not_go_back() {
	mut r := ring_of(RingConfig{})
	r.push(value('a'), 10)!
	for op in time_ops {
		before := state(r)
		msg := call(mut r, op, 9)
		assert msg == time_back, op
		assert state(r) == before, op
	}
	for op in time_ops {
		mut fresh := r
		msg := call(mut fresh, op, 10)
		assert msg == '', op
	}
}

fn test_rotation_walks_the_ring_both_ways() {
	mut r := ring_of(RingConfig{})
	for p in ['a', 'b', 'c'] {
		r.push(value(p), 1)!
	}
	n1 := r.rotate_next(2)!
	n2 := r.rotate_next(2)!
	n3 := r.rotate_next(2)!
	assert n1.payload == 'b' && n2.payload == 'a' && n3.payload == 'c'
	p1 := r.rotate_prev(2)!
	p2 := r.rotate_prev(2)!
	assert p1.payload == 'a' && p2.payload == 'b' && r.cursor == 1
	r.push(value('d'), 3)!
	assert r.cursor == 0 && current_id(r) == 4
	n4 := r.rotate_next(3)!
	assert n4.payload == 'c'

	mut one := ring_of(RingConfig{})
	one.push(value('solo'), 1)!
	o1 := one.rotate_next(1)!
	o2 := one.rotate_prev(1)!
	assert o1.payload == 'solo' && o2.payload == 'solo' && one.cursor == 0
}

fn test_rotation_without_live_entries_fails_and_changes_nothing() {
	mut r := ring_of(RingConfig{})
	next := call(mut r, 'next', 1)
	prev := call(mut r, 'prev', 1)
	assert next == empty_ring && prev == empty_ring && r.last_now_ms == 0
	r.push(PushSpec{ payload: 's', ttl_ms: 5 }, 10)!
	before := state(r)
	expired := call(mut r, 'next', 15)
	assert expired == empty_ring && state(r) == before
	purged := r.sweep(15)!
	assert purged == 1 && r.cursor == -1
}

// When the entry under the cursor expires, a rotate starts from the newest live entry and then steps.
fn test_rotation_from_an_expired_cursor_entry_starts_at_the_newest() {
	mut r := ring_of(RingConfig{})
	r.push(value('a'), 1)!
	r.push(PushSpec{ payload: 'b', ttl_ms: 49 }, 1)!
	r.push(value('c'), 1)!
	r.push(value('d'), 1)!
	r.rotate_next(1)!
	r.rotate_next(1)!
	assert current_id(r) == 2 && r.cursor == 2
	base := r
	mut forward := base
	n := forward.rotate_next(50)!
	assert n.payload == 'c' && forward.cursor == 1 && payloads(forward) == ['d', 'c', 'a']
	mut backward := base
	p := backward.rotate_prev(50)!
	assert p.payload == 'a' && backward.cursor == 2 && payloads(backward) == ['d', 'c', 'a']
	assert backward.last_now_ms == 50 && base.cursor == 2 && base.len() == 4
}

fn test_the_cursor_follows_its_entry() {
	mut r := ring_of(RingConfig{})
	a := r.push(PushSpec{ payload: 'a', ttl_ms: 100 }, 0)!
	b := r.push(value('b'), 0)!
	c := r.push(PushSpec{ payload: 'c', ttl_ms: 50 }, 0)!
	assert current_id(r) == c
	r.rotate_next(1)!
	assert current_id(r) == b && r.cursor == 1
	r.sweep(50)!
	assert current_id(r) == b && r.cursor == 0
	r.rotate_next(60)!
	assert current_id(r) == a && r.cursor == 1
	removed_b := r.remove(b, 61)!
	assert removed_b && current_id(r) == a && r.cursor == 0
	d := r.push(value('d'), 62)!
	r.rotate_next(62)!
	assert current_id(r) == a
	removed_a := r.remove(a, 63)!
	assert removed_a && current_id(r) == d && r.cursor == 0
	missing := r.remove(a, 64)!
	assert !missing && r.last_now_ms == 64
	refused := r.remove(0, 66) or { err.msg() == zero_id }
	assert refused && r.last_now_ms == 64

	mut p := ring_of(RingConfig{})
	x := p.push(value('x'), 1)!
	p.push(value('y'), 1)!
	p.push(PushSpec{ payload: 'z', ttl_ms: 5 }, 1)!
	p.set_pinned(x, true, 1)!
	p.rotate_next(1)!
	p.rotate_next(1)!
	assert current_id(p) == x && p.cursor == 2
	cleared := p.clear_unpinned(10)!
	assert cleared == 2 && payloads(p) == ['x'] && current_id(p) == x && p.cursor == 0

	mut q := ring_of(RingConfig{})
	k := q.push(value('k'), 1)!
	q.set_pinned(k, true, 1)!
	q.push(value('u'), 1)!
	dropped := q.clear_unpinned(2)!
	assert dropped == 1 && current_id(q) == k && q.cursor == 0
	wiped := q.clear_all(3)!
	assert wiped == 1 && q.len() == 0 && q.total_bytes() == 0 && q.cursor == -1 && !has_current(q)
	assert q.last_now_ms == 3 && q.next_id == 3
}

// expiring holds the lasting a under the b that expires at 10, both pushed at 1.
fn expiring() ClipRing {
	mut r := ring_of(RingConfig{})
	r.push(value('a'), 1) or { panic(err.msg()) }
	r.push(PushSpec{ payload: 'b', ttl_ms: 9 }, 1) or { panic(err.msg()) }
	return r
}

fn test_set_pinned_drops_expired_entries() {
	mut r := expiring()
	assert payloads(r) == ['b', 'a'] && r.total_bytes() == 2
	found := r.set_pinned(1, true, 10)!
	assert found && payloads(r) == ['a'] && r.total_bytes() == 1 && entry(r, 1).pinned
	mut s := expiring()
	stale := s.set_pinned(2, false, 10)!
	assert !stale && payloads(s) == ['a'] && s.cursor == 0 && s.last_now_ms == 10
}

fn test_remove_drops_expired_entries() {
	mut r := expiring()
	missing := r.remove(99, 10)!
	assert !missing && payloads(r) == ['a'] && r.total_bytes() == 1 && r.cursor == 0
	mut s := expiring()
	stale := s.remove(2, 10)!
	assert !stale && payloads(s) == ['a'] && s.last_now_ms == 10
}

fn test_unnamed_sensitivity_is_refused() {
	mut r := ring_of(RingConfig{})
	r.push(value('a'), 1)!
	before := state(r)
	// Through an array, since the checker refuses a literal that names no value.
	unnamed := [42, 2]
	fresh := push_err(mut r, PushSpec{ payload: 'b', sensitivity: unsafe { Sensitivity(unnamed[0]) } },
		2)
	repeat := push_err(mut r, PushSpec{ payload: 'a', sensitivity: unsafe { Sensitivity(unnamed[1]) } },
		2)
	assert fresh == bad_sensitivity && repeat == bad_sensitivity && state(r) == before
}

// populated holds c, then b (expiring at 102), then the pinned a with tag 't'.
fn populated() !ClipRing {
	mut r := new_ring(RingConfig{ max_entries: 3 }, 0)!
	a := r.push(PushSpec{ payload: 'a', tags: ['t'] }, 1)!
	r.push(PushSpec{ payload: 'b', ttl_ms: 100 }, 2)!
	r.push(value('c'), 3)!
	r.set_pinned(a, true, 4)!
	return r
}

fn check_untouched(r ClipRing) {
	assert payloads(r) == ['c', 'b', 'a'] && r.total_bytes() == 3 && r.cursor == 0
	assert r.last_now_ms == 4 && r.next_id == 4
	a := entry(r, 1)
	assert a.pinned && a.tags == ['t'] && !entry(r, 3).pinned
}

// Each change gets a fresh copy, so no earlier change has already separated its storage.
fn test_every_change_leaves_the_original_alone() {
	base := populated()!
	check_untouched(base)

	mut pushing := base
	pushing.push(value('d'), 5)!
	check_untouched(base)
	assert payloads(pushing) == ['d', 'c', 'a']

	mut moving := base
	moving.push(value('b'), 5)!
	check_untouched(base)
	assert payloads(moving) == ['b', 'c', 'a'] && !entry(moving, 2).has_expiry

	mut pinning := base
	pinning.set_pinned(3, true, 5)!
	check_untouched(base)
	assert entry(pinning, 3).pinned

	mut unpinning := base
	unpinning.set_pinned(1, false, 5)!
	check_untouched(base)
	assert !entry(unpinning, 1).pinned

	mut removing := base
	removing.remove(2, 5)!
	check_untouched(base)
	assert payloads(removing) == ['c', 'a']

	mut sweeping := base
	sweeping.sweep(102)!
	check_untouched(base)
	assert payloads(sweeping) == ['c', 'a']

	mut forward := base
	forward.rotate_next(5)!
	check_untouched(base)
	assert forward.cursor == 1

	mut backward := base
	backward.rotate_prev(5)!
	check_untouched(base)
	assert backward.cursor == 2

	mut clearing := base
	clearing.clear_unpinned(5)!
	check_untouched(base)
	assert payloads(clearing) == ['a']

	mut wiping := base
	wiping.clear_all(5)!
	check_untouched(base)
	assert wiping.len() == 0
}

fn test_returned_entries_are_copies() {
	base := populated()!
	got := entry(base, 1)
	mut alias := unsafe { got.tags }
	alias[0] = 'changed'
	check_untouched(base)
	// The lengths are checked first because unsafe blocks skip the bounds checks.
	mut listed := base.list()
	assert listed.len == 3
	mut listed_tags := unsafe { listed[2].tags }
	listed_tags[0] = 'changed'
	unsafe {
		listed[0] = ClipEntry{}
	}
	check_untouched(base)
	tagged := base.filter_by_tag('t')!
	assert tagged.len == 1
	mut tagged_tags := unsafe { tagged[0].tags }
	tagged_tags[0] = 'changed'
	check_untouched(base)

	mut mine := ['mine']
	spec := PushSpec{
		payload: 'p'
		tags:    mine
	}
	mut r := ring_of(RingConfig{})
	id := r.push(spec, 1)!
	mine[0] = 'changed'
	assert entry(r, id).tags == ['mine']
}

fn test_ids_run_out_without_wrapping() {
	mut r := ring_of(RingConfig{})
	r.next_id = max_u64 - 1
	a := r.push(value('a'), 1)!
	// Repeating the newest entry must leave the last ID available for a distinct value.
	repeated := r.push(value('a'), 2)!
	assert repeated == a && r.next_id == max_u64
	b := r.push(value('b'), 2)!
	assert a == max_u64 - 1 && b == max_u64 && r.next_id == 0
	before := state(r)
	msg := push_err(mut r, value('c'), 3)
	assert msg == ids_used && state(r) == before
	again := r.push(value('a'), 4)!
	assert again == a && payloads(r) == ['a', 'b'] && r.next_id == 0
}

struct Lcg {
mut:
	state u64
}

fn (mut g Lcg) below(n int) int {
	g.state = g.state * u64(6364136223846793005) + u64(1442695040888963407)
	return int((g.state >> 33) % u64(n))
}

fn check_invariants(r ClipRing) {
	mut sum := 0
	mut ids := map[u64]bool{}
	mut values := map[string]bool{}
	for e in r.entries {
		sum += e.payload.len
		assert e.id > 0 && e.id < r.next_id && e.id !in ids
		ids[e.id] = true
		key := '${e.mime}\n${e.payload}'
		assert key !in values
		values[key] = true
		assert !(e.pinned && (e.sensitivity == .sensitive || e.has_expiry))
		assert !e.has_expiry || e.expires_at_ms > r.last_now_ms
		assert e.payload.len >= 1 && e.payload.len <= r.config.max_entry_bytes
	}
	assert sum == r.used_bytes && sum == r.total_bytes()
	assert r.entries.len <= r.config.max_entries && sum <= r.config.max_total_bytes
	assert (r.entries.len == 0 && r.cursor == -1) || (r.cursor >= 0 && r.cursor < r.entries.len)
}

fn test_random_operations_keep_the_invariants() {
	pool := ['a', 'bb', 'ccc', 'dddd', 'eeeee', 'ffffff', 'ggggggggggg', 'hhhhhhhhhhhh', 'i', 'jj']
	tag_pool := ['x', 'y', 'z']
	mut g := Lcg{
		state: 7
	}
	mut r := ring_of(RingConfig{
		max_entries:              8
		max_total_bytes:          40
		max_entry_bytes:          12
		default_sensitive_ttl_ms: 30
	})
	mut now := u64(0)
	mut pushed := 0
	mut refused := 0
	for _ in 0 .. 6000 {
		now += u64(g.below(5))
		op := g.below(10)
		before := state(r)
		if op < 4 {
			// One draw per statement, since C leaves the order inside an initializer open.
			payload := pool[g.below(pool.len)]
			mime := if g.below(4) == 0 { 'text/html' } else { 'text/plain' }
			sensitive := g.below(5) == 0
			ttl_ms := if g.below(3) == 0 { u64(1 + g.below(50)) } else { u64(0) }
			tag_count := g.below(tag_pool.len + 1)
			spec := PushSpec{
				payload:     payload
				mime:        mime
				sensitivity: if sensitive { Sensitivity.sensitive } else { Sensitivity.normal }
				ttl_ms:      ttl_ms
				tags:        tag_pool[..tag_count]
			}
			msg := push_err(mut r, spec, now)
			if msg == '' {
				pushed++
				assert r.cursor == 0 && r.entries[0].payload == spec.payload
			} else {
				assert msg in [no_room, pinned_dedup], msg
				assert state(r) == before
				refused++
			}
		} else if op < 6 {
			ids := r.list().map(it.id)
			id := if ids.len > 0 { ids[g.below(ids.len)] } else { u64(999) }
			msg := pin_err(mut r, id, g.below(3) > 0, now)
			if msg != '' {
				assert msg == pin_refused && state(r) == before
				refused++
			}
		} else if op == 6 {
			ids := r.list().map(it.id)
			if ids.len > 0 && g.below(3) == 0 {
				r.remove(ids[g.below(ids.len)], now)!
			} else {
				r.sweep(now)!
			}
		} else if op < 9 {
			msg := call(mut r, if op == 7 { 'next' } else { 'prev' }, now)
			assert msg == '' || (msg == empty_ring && state(r) == before)
		} else if g.below(8) == 0 {
			r.clear_unpinned(now)!
		} else if g.below(8) == 0 {
			r.clear_all(now)!
		}
		check_invariants(r)
	}
	assert pushed > 2000 && refused > 100
}
