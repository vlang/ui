module lrucache

import x.json2

// Keep error-returning calls outside assertions so the calls always execute.

fn mk(max_entries int, max_weight i64, ttl i64) Cache {
	return new(Options{
		max_entries:    max_entries
		max_weight:     max_weight
		default_ttl_ms: ttl
	}) or { panic('new failed') }
}

fn new_msg(opts Options) string {
	new(opts) or { return err.msg() }
	return ''
}

fn put_msg(mut c Cache, key string, value string, weight i64, ttl i64, now i64) string {
	c.put(key, value, weight, ttl, now) or { return err.msg() }
	return ''
}

fn put_ok(mut c Cache, key string, weight i64, ttl i64, now i64) {
	c.put(key, 'v-${key}', weight, ttl, now) or { panic('put failed: ${err.msg()}') }
}

fn get_msg(mut c Cache, key string, now i64) string {
	c.get(key, now) or { return err.msg() }
	return ''
}

fn get_ent(mut c Cache, key string, now i64) Entry {
	return c.get(key, now) or { panic('get failed: ${err.msg()}') }
}

fn peek_msg(c &Cache, key string, now i64) string {
	c.peek(key, now) or { return err.msg() }
	return ''
}

fn peek_ent(c &Cache, key string, now i64) Entry {
	return c.peek(key, now) or { panic('peek failed: ${err.msg()}') }
}

fn pin_msg(mut c Cache, key string, pinned bool, now i64) string {
	c.pin(key, pinned, now) or { return err.msg() }
	return ''
}

fn remove_msg(mut c Cache, key string) string {
	c.remove(key) or { return err.msg() }
	return ''
}

fn remove_ok(mut c Cache, key string) bool {
	return c.remove(key) or { panic('remove failed: ${err.msg()}') }
}

fn prune_msg(mut c Cache, now i64) string {
	c.prune_expired(now) or { return err.msg() }
	return ''
}

fn prune_ok(mut c Cache, now i64) int {
	return c.prune_expired(now) or { panic('prune failed: ${err.msg()}') }
}

fn clear_msg(mut c Cache) string {
	c.clear() or { return err.msg() }
	return ''
}

fn expect_new(opts Options, want string) {
	got := new_msg(opts)
	assert got == want
}

fn expect_put(mut c Cache, key string, value string, weight i64, ttl i64, now i64, want string) {
	got := put_msg(mut c, key, value, weight, ttl, now)
	assert got == want
}

fn expect_get(mut c Cache, key string, now i64, want string) {
	got := get_msg(mut c, key, now)
	assert got == want
}

fn expect_peek(c &Cache, key string, now i64, want string) {
	got := peek_msg(c, key, now)
	assert got == want
}

fn expect_pin(mut c Cache, key string, pinned bool, now i64, want string) {
	got := pin_msg(mut c, key, pinned, now)
	assert got == want
}

fn expect_remove(mut c Cache, key string, want string) {
	got := remove_msg(mut c, key)
	assert got == want
}

fn expect_removed(mut c Cache, key string, want bool) {
	got := remove_ok(mut c, key)
	assert got == want
}

fn expect_prune(mut c Cache, now i64, want string) {
	got := prune_msg(mut c, now)
	assert got == want
}

fn expect_pruned(mut c Cache, now i64, want int) {
	got := prune_ok(mut c, now)
	assert got == want
}

fn expect_clear(mut c Cache, want string) {
	got := clear_msg(mut c)
	assert got == want
}

fn expect_exp(c &Cache, key string, now i64, want i64) {
	e := peek_ent(c, key, now)
	assert e.expires_at_ms == want
}

fn expect_pinned(c &Cache, key string, now i64, want bool) {
	e := peek_ent(c, key, now)
	assert e.pinned == want
}

fn expect_value(c &Cache, key string, now i64, want string) {
	e := peek_ent(c, key, now)
	assert e.value == want
}

fn ks(c &Cache) string {
	return c.keys_mru().join(',')
}

// st renders len/pinned/used/hits/misses/evictions/expirations.
fn st(c &Cache) string {
	s := c.stats()
	return '${s.len}/${s.pinned_count}/${s.used_weight}/${s.hits}/${s.misses}/${s.evictions}/${s.expirations}'
}

// snap captures everything observable plus the private clock.
fn snap(c &Cache) string {
	mut parts := []string{}
	for e in c.entries {
		parts << '${e.key}=${e.value}|${e.weight}|${e.expires_at_ms}|${e.pinned}'
	}
	return '${parts.join(';')}#${st(c)}#${c.last_now_ms}'
}

fn raw(b []u8) string {
	return b.bytestr()
}

// enc is an independent UTF-8 encoder for valid scalar values.
fn enc(cp int) string {
	mut b := []u8{}
	if cp < 0x80 {
		b << u8(cp)
	} else if cp < 0x800 {
		b << u8(0xc0 | (cp >> 6))
		b << u8(0x80 | (cp & 0x3f))
	} else if cp < 0x10000 {
		b << u8(0xe0 | (cp >> 12))
		b << u8(0x80 | ((cp >> 6) & 0x3f))
		b << u8(0x80 | (cp & 0x3f))
	} else {
		b << u8(0xf0 | (cp >> 18))
		b << u8(0x80 | ((cp >> 12) & 0x3f))
		b << u8(0x80 | ((cp >> 6) & 0x3f))
		b << u8(0x80 | (cp & 0x3f))
	}
	return b.bytestr()
}

fn white_space_cps() []int {
	mut v := [0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x20, 0x85, 0xa0, 0x1680]
	for cp in 0x2000 .. 0x200b {
		v << cp
	}
	v << [0x2028, 0x2029, 0x202f, 0x205f, 0x3000]
	return v
}

fn bidi_cps() []int {
	return [0x061c, 0x200e, 0x200f, 0x202a, 0x202b, 0x202c, 0x202d, 0x202e, 0x2066, 0x2067, 0x2068,
		0x2069]
}

fn bad_utf8_samples() [][]u8 {
	return [
		[u8(0xc0), 0x80], // overlong NUL
		[u8(0xc1), 0x81], // overlong form of U+0041 'A'
		[u8(0xc1), 0xbf], // largest overlong 2-byte
		[u8(0xe0), 0x80, 0x80],
		[u8(0xe0), 0x9f, 0xbf], // largest overlong 3-byte
		[u8(0xf0), 0x80, 0x80, 0x80],
		[u8(0xf0), 0x8f, 0xbf, 0xbf], // largest overlong 4-byte
		[u8(0xed), 0xa0, 0x80], // U+D800
		[u8(0xed), 0xbf, 0xbf], // U+DFFF
		[u8(0xf4), 0x90, 0x80, 0x80], // U+110000
		[u8(0xf5), 0x80, 0x80, 0x80],
		[u8(0xf8)], // Latin-1 o-slash byte
		[u8(0xfc)], // Latin-1 u-umlaut byte
		[u8(0xf8), 0x88, 0x80, 0x80, 0x80],
		// Lead bytes above 0xf4 whose payload would decode to a valid scalar
		// if the lead byte were not rejected on its own.
		[u8(0xf8), 0xb8, 0x80, 0x80],
		[u8(0xf9), 0x88, 0x80, 0x80],
		[u8(0xfb), 0xbf, 0xbf, 0xbf],
		[u8(0xfc), 0x84, 0x80, 0x80],
		[u8(0xfe)],
		[u8(0xff)],
		[u8(0x80)], // stray continuation
		[u8(0xbf)],
		[u8(0xbf), 0xbf], // continuation bytes that would decode if treated as a lead
		[u8(0xa0), 0xbf],
		[u8(0xc3)], // truncated 2-byte
		[u8(0xe2), 0x82], // truncated 3-byte
		[u8(0xf0), 0x9f, 0x98], // truncated 4-byte
		[u8(0xc3), 0x28], // bad continuation
		[u8(0xc3), 0xc3], // a lead byte where a continuation byte belongs
		[u8(0xe2), 0xc2, 0xa9],
		[u8(0xe2), 0x28, 0xa1],
		[u8(0xe2), 0x82, 0x28],
		[u8(0xf0), 0x9f, 0x98, 0x28],
	]
}

fn good_utf8_cps() []int {
	return [0x41, 0x7e, 0xa1, 0x7ff, 0x800, 0xd7ff, 0xe000, 0xfffd, 0xffff, 0x10000, 0x1f600, 0x10ffff,
		0x200b, 0x200d, 0x2010, 0x061b, 0x061d, 0x2065, 0x206a]
}

// key_verdict checks that every API agrees on key validity and that refusing a
// key leaves the cache untouched.
fn key_verdict(key string) string {
	mut c := mk(4, 100, 0)
	put_ok(mut c, 'seed', 1, 0, 5)
	before := snap(&c)
	m1 := put_msg(mut c, key, 'v', 1, 0, 6)
	if m1 != '' {
		m2 := get_msg(mut c, key, 6)
		m3 := peek_msg(&c, key, 6)
		m4 := pin_msg(mut c, key, true, 6)
		m5 := remove_msg(mut c, key)
		assert m2 == m1
		assert m3 == m1
		assert m4 == m1
		assert m5 == m1
		assert snap(&c) == before
		return m1
	}
	expect_get(mut c, key, 6, '')
	expect_peek(&c, key, 6, '')
	expect_pin(mut c, key, true, 6, '')
	expect_remove(mut c, key, '')
	return ''
}

fn val_verdict(value string) string {
	mut c := mk(4, 100, 0)
	put_ok(mut c, 'seed', 1, 0, 5)
	before := snap(&c)
	m := put_msg(mut c, 'k', value, 1, 0, 6)
	if m != '' {
		assert snap(&c) == before
	}
	return m
}

fn expect_key(key string, want string) {
	got := key_verdict(key)
	assert got == want
}

fn expect_val(value string, want string) {
	got := val_verdict(value)
	assert got == want
}

// ---- options ----

fn test_new_bounds_are_inclusive_and_isolated() {
	expect_new(Options{}, '')
	expect_new(Options{ max_entries: 1 }, '')
	expect_new(Options{ max_entries: max_entries_limit }, '')
	expect_new(Options{ max_weight: 1 }, '')
	expect_new(Options{ max_weight: max_weight_limit }, '')
	expect_new(Options{ default_ttl_ms: 0 }, '')
	expect_new(Options{ default_ttl_ms: max_time_ms }, '')
	for n in [0, -1, max_entries_limit + 1, min_int, max_int] {
		expect_new(Options{ max_entries: n }, 'cache max_entries out of range')
	}
	for w in [i64(0), -1, max_weight_limit + 1, min_i64, max_i64] {
		expect_new(Options{ max_weight: w }, 'cache max_weight out of range')
	}
	for t in [i64(-1), max_time_ms + 1, min_i64, max_i64] {
		expect_new(Options{ default_ttl_ms: t }, 'cache default_ttl_ms out of range')
	}
}

fn test_constants_are_exact() {
	assert max_entries_limit == 16384
	assert default_max_entries == 256
	assert max_weight_limit == i64(1000000000000)
	assert default_max_weight == i64(16777216)
	assert max_key_bytes == 256
	assert max_val_bytes == 65536
	assert max_time_ms == i64(4000000000000000)
	o := Options{}
	assert o.max_entries == 256
	assert o.max_weight == i64(16777216)
	assert o.default_ttl_ms == 0
}

fn test_zero_value_fails_closed() {
	mut z := Cache{}
	msg := 'cache not initialized'
	expect_put(mut z, 'k', 'v', 1, 0, 1, msg)
	expect_get(mut z, 'k', 1, msg)
	expect_peek(&z, 'k', 1, msg)
	expect_pin(mut z, 'k', true, 1, msg)
	expect_remove(mut z, 'k', msg)
	expect_prune(mut z, 1, msg)
	expect_clear(mut z, msg)
	assert z.len() == 0
	assert st(&z) == '0/0/0/0/0/0/0'
	assert z.keys_mru().len == 0
	// Not-initialized wins even over bad arguments.
	expect_put(mut z, '', 'v', 0, -5, -1, msg)
	assert snap(&z) == '#0/0/0/0/0/0/0#0'
}

fn test_forged_json_fails_closed() {
	inputs := ['{"initialized":true}', '{}',
		'{"initialized":true,"entries":[{"key":"a","value":"b","weight":1}]}',
		'{"opts":{"max_entries":2,"max_weight":5},"last_now_ms":9,"hits":3}', '[1,2]', 'null',
		'"x"', '7']
	mut decoded := 0
	for s in inputs {
		mut c := json2.decode[Cache](s) or { continue }
		decoded++
		assert !c.initialized
		assert c.len() == 0
		assert c.keys_mru().len == 0
		assert st(&c) == '0/0/0/0/0/0/0'
		expect_put(mut c, 'k', 'v', 1, 0, 1, 'cache not initialized')
		expect_get(mut c, 'k', 1, 'cache not initialized')
		expect_peek(&c, 'k', 1, 'cache not initialized')
		expect_pin(mut c, 'k', true, 1, 'cache not initialized')
		expect_remove(mut c, 'k', 'cache not initialized')
		expect_prune(mut c, 1, 'cache not initialized')
		expect_clear(mut c, 'cache not initialized')
	}
	assert decoded == 4
}

// ---- text rules ----

fn test_key_length_bounds() {
	expect_key('', 'cache key empty')
	expect_key('a', '')
	expect_key('a'.repeat(max_key_bytes), '')
	expect_key('a'.repeat(max_key_bytes + 1), 'cache key too long')
	expect_key(enc(0xe9).repeat(128), '')
	expect_key(enc(0xe9).repeat(129), 'cache key too long')
	expect_key('a'.repeat(255) + enc(0xe9), 'cache key too long')
	expect_key('a'.repeat(253) + enc(0x20ac), '')
	expect_key('a'.repeat(254) + enc(0x20ac), 'cache key too long')
}

fn test_key_utf8_is_strict() {
	for b in bad_utf8_samples() {
		expect_key(raw(b), 'cache key invalid utf8')
		expect_key('a' + raw(b) + 'b', 'cache key invalid utf8')
	}
	for cp in good_utf8_cps() {
		expect_key('k' + enc(cp), '')
	}
}

fn test_key_rejects_controls_whitespace_and_bidi() {
	ws := white_space_cps()
	assert ws.len == 25
	bidi := bidi_cps()
	assert bidi.len == 12
	for cp in 0 .. 0x21 {
		expect_key('a' + enc(cp) + 'b', 'cache key forbidden character')
	}
	for cp in 0x7f .. 0xa1 {
		expect_key('a' + enc(cp) + 'b', 'cache key forbidden character')
	}
	for cp in ws {
		expect_key('a' + enc(cp) + 'b', 'cache key forbidden character')
		expect_key(enc(cp), 'cache key forbidden character')
	}
	for cp in bidi {
		expect_key('a' + enc(cp) + 'b', 'cache key forbidden character')
	}
	for cp in [0x21, 0x7e, 0xa1, 0x167f, 0x1681, 0x1fff, 0x200b, 0x2027, 0x2030, 0x205e, 0x2060,
		0x3001] {
		expect_key('a' + enc(cp) + 'b', '')
	}
}

fn test_value_length_bounds() {
	expect_val('', '')
	expect_val('a'.repeat(max_val_bytes), '')
	expect_val('a'.repeat(max_val_bytes + 1), 'cache value too long')
	expect_val('a'.repeat(max_val_bytes - 1) + enc(0xe9), 'cache value too long')
	expect_val('a'.repeat(max_val_bytes - 2) + enc(0xe9), '')
}

fn test_value_utf8_is_strict() {
	for b in bad_utf8_samples() {
		expect_val(raw(b), 'cache value invalid utf8')
		expect_val('a' + raw(b) + 'b', 'cache value invalid utf8')
	}
	for cp in good_utf8_cps() {
		expect_val('v' + enc(cp), '')
	}
}

fn test_value_character_rules() {
	for cp in [0x09, 0x0a, 0x0d, 0x20, 0x7e, 0xa0, 0xa1, 0x2028, 0x2029, 0x202f, 0x3000, 0x200b] {
		expect_val('a' + enc(cp) + 'b', '')
	}
	expect_val('line1\r\n\tline2\n', '')
	for cp in 0 .. 0x20 {
		if cp == 0x09 || cp == 0x0a || cp == 0x0d {
			continue
		}
		expect_val('a' + enc(cp) + 'b', 'cache value forbidden character')
	}
	for cp in 0x7f .. 0xa0 {
		expect_val('a' + enc(cp) + 'b', 'cache value forbidden character')
	}
	for cp in bidi_cps() {
		expect_val('a' + enc(cp) + 'b', 'cache value forbidden character')
	}
	for cp in [0x061b, 0x061d, 0x200d, 0x2010, 0x2065, 0x206a] {
		expect_val('a' + enc(cp) + 'b', '')
	}
}

fn test_every_api_validates_keys() {
	mut c := mk(4, 100, 0)
	put_ok(mut c, 'seed', 1, 0, 5)
	before := snap(&c)
	expect_put(mut c, 'a b', 'v', 1, 0, 6, 'cache key forbidden character')
	expect_get(mut c, 'a b', 6, 'cache key forbidden character')
	expect_peek(&c, 'a b', 6, 'cache key forbidden character')
	expect_pin(mut c, 'a b', true, 6, 'cache key forbidden character')
	expect_remove(mut c, 'a b', 'cache key forbidden character')
	assert snap(&c) == before
}

// Each put argument case breaks one rule to isolate the resulting error.

fn test_weight_bounds() {
	mut c := mk(8, 100, 0)
	expect_put(mut c, 'a', 'v', 1, 0, 1, '')
	expect_put(mut c, 'b', 'v', 100, 0, 1, '')
	before := snap(&c)
	for w in [i64(0), -1, 101, min_i64, max_i64, max_weight_limit] {
		expect_put(mut c, 'z', 'v', w, 0, 1, 'cache weight out of range')
		assert snap(&c) == before
	}
	mut big := mk(2, max_weight_limit, 0)
	expect_put(mut big, 'a', 'v', max_weight_limit, 0, 0, '')
	expect_put(mut big, 'a', 'v', max_weight_limit + 1, 0, 0, 'cache weight out of range')
}

fn test_ttl_bounds() {
	mut c := mk(8, 100, 0)
	before := snap(&c)
	for t in [i64(-2), min_i64, max_time_ms + 1, max_i64] {
		expect_put(mut c, 'z', 'v', 1, t, 1, 'cache ttl out of range')
		assert snap(&c) == before
	}
	// ttl 1 and max_time_ms are accepted when the sum stays in range.
	expect_put(mut c, 'a', 'v', 1, 1, 0, '')
	expect_put(mut c, 'b', 'v', 1, max_time_ms, 0, '')
	expect_exp(&c, 'a', 0, 1)
	expect_exp(&c, 'b', 0, max_time_ms)
	// Check whether the sum is in range even when both operands are valid.
	mut d := mk(8, 100, 0)
	expect_put(mut d, 'a', 'v', 1, max_time_ms, 1, 'cache ttl out of range')
	expect_put(mut d, 'a', 'v', 1, 1, max_time_ms, 'cache ttl out of range')
	expect_put(mut d, 'a', 'v', 1, 0, max_time_ms, '')
	expect_put(mut d, 'b', 'v', 1, -1, max_time_ms, '')
	expect_exp(&d, 'a', max_time_ms, 0)
	expect_exp(&d, 'b', max_time_ms, 0)
	mut e := mk(8, 100, max_time_ms)
	expect_put(mut e, 'a', 'v', 1, -1, 0, '')
	expect_exp(&e, 'a', 0, max_time_ms)
	expect_put(mut e, 'b', 'v', 1, -1, 1, 'cache ttl out of range')
	expect_put(mut e, 'b', 'v', 1, 0, 1, '')
}

fn test_default_ttl_selection() {
	mut c := mk(8, 100, 10)
	put_ok(mut c, 'dflt', 1, -1, 5)
	put_ok(mut c, 'none', 1, 0, 5)
	put_ok(mut c, 'own', 1, 3, 5)
	expect_exp(&c, 'dflt', 5, 15)
	expect_exp(&c, 'none', 5, 0)
	expect_exp(&c, 'own', 5, 8)
	mut z := mk(8, 100, 0)
	put_ok(mut z, 'k', 1, -1, 5)
	expect_exp(&z, 'k', 5, 0)
}

fn test_clock_range_for_every_timed_api() {
	mut c := mk(8, 100, 0)
	put_ok(mut c, 'a', 1, 0, 0)
	before := snap(&c)
	for now in [i64(-1), min_i64, max_time_ms + 1, max_i64] {
		expect_put(mut c, 'z', 'v', 1, 0, now, 'cache time out of range')
		expect_get(mut c, 'a', now, 'cache time out of range')
		expect_peek(&c, 'a', now, 'cache time out of range')
		expect_pin(mut c, 'a', true, now, 'cache time out of range')
		expect_prune(mut c, now, 'cache time out of range')
		assert snap(&c) == before
	}
	expect_peek(&c, 'a', max_time_ms, '')
	expect_get(mut c, 'a', max_time_ms, '')
	expect_pin(mut c, 'a', true, max_time_ms, '')
	expect_pruned(mut c, max_time_ms, 0)
	expect_put(mut c, 'z', 'v', 1, 0, max_time_ms, '')
}

fn test_regressive_clock_is_refused_atomically() {
	mut c := mk(2, 100, 0)
	put_ok(mut c, 'a', 1, 20, 10)
	put_ok(mut c, 'b', 1, 0, 10)
	expect_get(mut c, 'b', 100, '')
	before := snap(&c)
	// A put at 99 would purge the stored 'a' and insert 'c'. A refusal must
	// preserve the stored entries even though 'a' expired at 30.
	expect_put(mut c, 'c', 'v', 1, 0, 99, 'cache time went backwards')
	expect_get(mut c, 'a', 99, 'cache time went backwards')
	expect_peek(&c, 'a', 99, 'cache time went backwards')
	expect_pin(mut c, 'a', true, 99, 'cache time went backwards')
	expect_prune(mut c, 99, 'cache time went backwards')
	assert snap(&c) == before
	// Equal time is not a regression.
	expect_peek(&c, 'a', 100, 'cache key not found')
	expect_pruned(mut c, 100, 1)
}

fn test_peek_remove_and_failed_calls_do_not_advance_clock() {
	mut c := mk(4, 100, 0)
	put_ok(mut c, 'a', 1, 0, 10)
	expect_peek(&c, 'a', 500, '')
	expect_get(mut c, 'a', 20, '')
	expect_remove(mut c, 'a', '')
	expect_pin(mut c, 'missing', true, 900, 'cache key not found')
	expect_put(mut c, 'a', 'v', 1, 0, 20, '')
	expect_put(mut c, 'a', 'v', 1, 0, 19, 'cache time went backwards')
}

fn test_get_and_prune_advance_clock() {
	mut c := mk(4, 100, 0)
	expect_get(mut c, 'nope', 50, 'cache key not found')
	expect_put(mut c, 'a', 'v', 1, 0, 49, 'cache time went backwards')
	expect_pruned(mut c, 60, 0)
	expect_put(mut c, 'a', 'v', 1, 0, 59, 'cache time went backwards')
	put_ok(mut c, 'a', 1, 0, 60)
	expect_pin(mut c, 'a', true, 70, '')
	expect_put(mut c, 'b', 'v', 1, 0, 69, 'cache time went backwards')
}

// ---- semantics ----

fn test_put_get_roundtrip_and_fields() {
	mut c := mk(8, 100, 0)
	expect_put(mut c, 'k', 'hello', 7, 30, 100, '')
	e := get_ent(mut c, 'k', 100)
	assert e.key == 'k'
	assert e.value == 'hello'
	assert e.weight == 7
	assert e.expires_at_ms == 130
	assert !e.pinned
	assert st(&c) == '1/0/7/1/0/0/0'
}

fn test_expiry_boundary_is_strict_for_get_and_peek() {
	mut c := mk(8, 100, 0)
	put_ok(mut c, 'a', 1, 10, 100)
	expect_peek(&c, 'a', 109, '')
	expect_peek(&c, 'a', 110, 'cache key not found')
	assert c.len() == 1
	assert st(&c) == '1/0/1/0/0/0/0'
	expect_get(mut c, 'a', 109, '')
	assert st(&c) == '1/0/1/1/0/0/0'
	expect_get(mut c, 'a', 110, 'cache key not found')
	assert st(&c) == '0/0/0/1/1/0/1'
	expect_get(mut c, 'a', 111, 'cache key not found')
	assert st(&c) == '0/0/0/1/2/0/1'
}

fn test_peek_is_read_only() {
	mut c := mk(8, 100, 0)
	put_ok(mut c, 'a', 1, 0, 1)
	put_ok(mut c, 'b', 1, 0, 1)
	before := snap(&c)
	expect_peek(&c, 'a', 2, '')
	expect_peek(&c, 'zz', 2, 'cache key not found')
	assert snap(&c) == before
	assert ks(&c) == 'b,a'
}

fn test_get_promotes_and_miss_counts() {
	mut c := mk(8, 100, 0)
	put_ok(mut c, 'a', 1, 0, 1)
	put_ok(mut c, 'b', 1, 0, 1)
	put_ok(mut c, 'c', 1, 0, 1)
	assert ks(&c) == 'c,b,a'
	expect_get(mut c, 'a', 2, '')
	assert ks(&c) == 'a,c,b'
	expect_get(mut c, 'a', 2, '')
	assert ks(&c) == 'a,c,b'
	expect_get(mut c, 'nope', 2, 'cache key not found')
	assert st(&c) == '3/0/3/2/1/0/0'
}

fn test_put_update_in_place_promotes_and_keeps_pin() {
	mut c := mk(8, 100, 0)
	put_ok(mut c, 'a', 2, 5, 1)
	put_ok(mut c, 'b', 1, 0, 1)
	expect_pin(mut c, 'a', true, 2, '')
	expect_put(mut c, 'a', 'new', 4, 0, 3, '')
	assert ks(&c) == 'a,b'
	e := peek_ent(&c, 'a', 3)
	assert e.value == 'new'
	assert e.weight == 4
	assert e.expires_at_ms == 0
	assert e.pinned
	assert st(&c) == '2/1/5/0/0/0/0'
	expect_put(mut c, 'b', 'v', 1, 0, 3, '')
	assert ks(&c) == 'b,a'
	expect_pinned(&c, 'b', 3, false)
}

fn test_expired_pinned_entry_is_purged_then_recreated_unpinned() {
	mut c := mk(8, 100, 0)
	put_ok(mut c, 'a', 1, 5, 0)
	expect_pin(mut c, 'a', true, 1, '')
	expect_put(mut c, 'a', 'again', 1, 0, 5, '')
	expect_pinned(&c, 'a', 5, false)
	assert st(&c) == '1/0/1/0/0/0/1'
}

fn test_put_purges_expired_and_counts() {
	mut c := mk(8, 100, 0)
	put_ok(mut c, 'a', 1, 5, 0)
	put_ok(mut c, 'b', 1, 6, 0)
	put_ok(mut c, 'c', 1, 0, 0)
	expect_put(mut c, 'd', 'v', 1, 0, 5, '')
	assert ks(&c) == 'd,c,b'
	assert st(&c) == '3/0/3/0/0/0/1'
	expect_put(mut c, 'e', 'v', 1, 0, 6, '')
	assert ks(&c) == 'e,d,c'
	assert st(&c) == '3/0/3/0/0/0/2'
}

fn test_lru_eviction_by_count() {
	mut c := mk(3, 1000, 0)
	for k in ['a', 'b', 'c'] {
		put_ok(mut c, k, 1, 0, 1)
	}
	expect_get(mut c, 'a', 2, '')
	put_ok(mut c, 'd', 1, 0, 3)
	assert ks(&c) == 'd,a,c'
	assert st(&c) == '3/0/3/1/0/1/0'
}

fn test_lru_eviction_by_weight_can_evict_several() {
	mut c := mk(8, 10, 0)
	put_ok(mut c, 'a', 3, 0, 1)
	put_ok(mut c, 'b', 3, 0, 1)
	put_ok(mut c, 'c', 3, 0, 1)
	put_ok(mut c, 'd', 8, 0, 1)
	assert ks(&c) == 'd'
	assert st(&c) == '1/0/8/0/0/3/0'
	put_ok(mut c, 'e', 2, 0, 1)
	assert ks(&c) == 'e,d'
	assert st(&c) == '2/0/10/0/0/3/0'
}

fn test_update_evicts_others_never_the_target() {
	mut c := mk(8, 10, 0)
	put_ok(mut c, 'a', 3, 0, 1)
	put_ok(mut c, 'b', 3, 0, 1)
	expect_put(mut c, 'a', 'big', 8, 0, 2, '')
	assert ks(&c) == 'a'
	expect_value(&c, 'a', 2, 'big')
	assert st(&c) == '1/0/8/0/0/1/0'
}

fn test_pinned_entries_survive_eviction() {
	mut c := mk(3, 1000, 0)
	put_ok(mut c, 'a', 1, 0, 1)
	put_ok(mut c, 'b', 1, 0, 1)
	put_ok(mut c, 'c', 1, 0, 1)
	expect_pin(mut c, 'a', true, 2, '')
	expect_pin(mut c, 'b', true, 2, '')
	put_ok(mut c, 'd', 1, 0, 3)
	assert ks(&c) == 'd,b,a'
	put_ok(mut c, 'e', 1, 0, 3)
	assert ks(&c) == 'e,b,a'
	expect_pin(mut c, 'a', false, 4, '')
	put_ok(mut c, 'f', 1, 0, 4)
	assert ks(&c) == 'f,e,b'
	assert st(&c) == '3/1/3/0/0/3/0'
}

fn test_pinned_entries_block_insert_atomically() {
	mut c := mk(2, 1000, 0)
	put_ok(mut c, 'a', 1, 0, 1)
	put_ok(mut c, 'b', 1, 0, 1)
	expect_pin(mut c, 'a', true, 2, '')
	expect_pin(mut c, 'b', true, 2, '')
	before := snap(&c)
	expect_put(mut c, 'c', 'v', 1, 0, 50, 'cache pinned entries prevent insertion')
	assert snap(&c) == before
	// Updating an existing pinned key needs no extra slot and still works.
	expect_put(mut c, 'a', 'upd', 1, 0, 50, '')
	assert ks(&c) == 'a,b'
}

fn test_pinned_weight_block_is_atomic_including_clock_and_purge() {
	mut c := mk(8, 10, 0)
	put_ok(mut c, 'a', 6, 0, 0)
	put_ok(mut c, 'b', 1, 5, 0)
	expect_pin(mut c, 'a', true, 0, '')
	before := snap(&c)
	// At t=10 'b' is expired and would be purged, but 6 pinned + 5 > 10.
	expect_put(mut c, 'c', 'v', 5, 0, 10, 'cache pinned entries prevent insertion')
	assert snap(&c) == before
	assert c.len() == 2
	expect_put(mut c, 'c', 'v', 3, 0, 1, '')
	// Updating a pinned key to a weight other pins cannot accommodate.
	mut d := mk(8, 10, 0)
	put_ok(mut d, 'a', 5, 0, 0)
	put_ok(mut d, 'b', 5, 0, 0)
	expect_pin(mut d, 'a', true, 0, '')
	expect_pin(mut d, 'b', true, 0, '')
	dbefore := snap(&d)
	expect_put(mut d, 'a', 'x', 6, 0, 1, 'cache pinned entries prevent insertion')
	assert snap(&d) == dbefore
	// A lone pinned entry can be rewritten at full weight.
	mut e := mk(8, 10, 0)
	put_ok(mut e, 'a', 10, 0, 0)
	expect_pin(mut e, 'a', true, 0, '')
	expect_put(mut e, 'a', 'x', 10, 0, 1, '')
	expect_pinned(&e, 'a', 1, true)
}

fn test_pin_and_unpin() {
	mut c := mk(4, 100, 0)
	put_ok(mut c, 'a', 1, 10, 0)
	put_ok(mut c, 'b', 1, 0, 0)
	expect_pin(mut c, 'a', true, 3, '')
	expect_pin(mut c, 'a', true, 3, '')
	assert ks(&c) == 'b,a'
	expect_pinned(&c, 'a', 3, true)
	assert st(&c) == '2/1/2/0/0/0/0'
	expect_pin(mut c, 'a', false, 4, '')
	expect_pinned(&c, 'a', 4, false)
	assert st(&c) == '2/0/2/0/0/0/0'
}

fn test_pin_missing_or_expired_changes_nothing() {
	mut c := mk(4, 100, 0)
	put_ok(mut c, 'a', 1, 10, 0)
	before := snap(&c)
	expect_pin(mut c, 'nope', true, 5, 'cache key not found')
	expect_pin(mut c, 'a', true, 10, 'cache key not found')
	assert snap(&c) == before
	assert c.len() == 1
}

fn test_remove_semantics() {
	mut c := mk(4, 100, 0)
	put_ok(mut c, 'a', 1, 5, 0)
	put_ok(mut c, 'b', 1, 0, 0)
	expect_pin(mut c, 'b', true, 1, '')
	expect_get(mut c, 'b', 1, '')
	expect_removed(mut c, 'nope', false)
	assert st(&c) == '2/1/2/1/0/0/0'
	expect_removed(mut c, 'b', true)
	assert st(&c) == '1/0/1/1/0/0/0'
	// Expired but unpurged entries can still be removed.
	expect_removed(mut c, 'a', true)
	assert c.len() == 0
	expect_removed(mut c, 'a', false)
	assert st(&c) == '0/0/0/1/0/0/0'
}

fn test_prune_expired() {
	mut c := mk(8, 100, 0)
	put_ok(mut c, 'a', 1, 5, 0)
	put_ok(mut c, 'b', 1, 6, 0)
	put_ok(mut c, 'c', 1, 0, 0)
	put_ok(mut c, 'd', 1, 5, 0)
	expect_pin(mut c, 'd', true, 0, '')
	expect_pruned(mut c, 4, 0)
	expect_pruned(mut c, 5, 2)
	assert ks(&c) == 'c,b'
	assert st(&c) == '2/0/2/0/0/0/2'
	expect_pruned(mut c, 5, 0)
	expect_pruned(mut c, 6, 1)
	assert ks(&c) == 'c'
	assert st(&c) == '1/0/1/0/0/0/3'
}

fn test_clear_keeps_counters_and_clock() {
	mut c := mk(2, 100, 0)
	put_ok(mut c, 'a', 1, 0, 10)
	put_ok(mut c, 'b', 1, 0, 10)
	put_ok(mut c, 'c', 1, 0, 10)
	expect_get(mut c, 'c', 10, '')
	expect_get(mut c, 'a', 10, 'cache key not found')
	expect_pin(mut c, 'c', true, 10, '')
	assert st(&c) == '2/1/2/1/1/1/0'
	expect_clear(mut c, '')
	assert c.len() == 0
	assert ks(&c) == ''
	assert st(&c) == '0/0/0/1/1/1/0'
	expect_put(mut c, 'x', 'v', 1, 0, 9, 'cache time went backwards')
	expect_clear(mut c, '')
	put_ok(mut c, 'x', 1, 0, 10)
	assert st(&c) == '1/0/1/1/1/1/0'
}

fn test_keys_mru_is_a_copy() {
	mut c := mk(4, 100, 0)
	put_ok(mut c, 'a', 1, 0, 1)
	put_ok(mut c, 'b', 1, 0, 1)
	mut k := c.keys_mru()
	assert k == ['b', 'a']
	k[0] = 'zzz'
	k << 'extra'
	assert ks(&c) == 'b,a'
}

fn test_entry_snapshot_is_independent() {
	mut c := mk(4, 100, 0)
	put_ok(mut c, 'a', 1, 0, 1)
	mut e := peek_ent(&c, 'a', 1)
	assert e.value == 'v-a'
	e = Entry{
		...e
		value: 'changed'
	}
	expect_value(&c, 'a', 1, 'v-a')
}

// ---- copy-on-write isolation ----

fn build_partial() Cache {
	mut c := mk(8, 1000, 0)
	put_ok(mut c, 'k1', 1, 0, 1)
	put_ok(mut c, 'k2', 2, 0, 1)
	put_ok(mut c, 'k3', 3, 20, 1)
	return c
}

// apply_op runs one distinct mutator. Making 'k1' the LRU entry means
// every operation visibly changes the cache.
fn apply_op(mut c Cache, op int) {
	match op {
		0 { put_ok(mut c, 'k9', 1, 0, 30) }
		1 { expect_put(mut c, 'k2', 'edited', 5, 0, 30, '') }
		2 { expect_get(mut c, 'k1', 30, '') }
		3 { expect_pin(mut c, 'k1', true, 30, '') }
		4 { expect_removed(mut c, 'k2', true) }
		5 { expect_pruned(mut c, 30, 1) }
		6 { expect_clear(mut c, '') }
		else {}
	}
}

fn test_copy_on_write_is_isolated_from_both_sides() {
	for op in 0 .. 7 {
		for side in 0 .. 2 {
			mut a := build_partial()
			assert a.len() == 3
			assert a.len() < 8
			mut b := a
			assert a.entries.data == b.entries.data
			orig := snap(&a)
			if side == 0 {
				apply_op(mut a, op)
				assert snap(&b) == orig
				assert snap(&a) != orig
			} else {
				apply_op(mut b, op)
				assert snap(&a) == orig
				assert snap(&b) != orig
			}
			// Mutate the other side differently so each must match a
			// fresh replay of its own history only.
			other := (op + 3) % 7
			mut ra := build_partial()
			mut rb := build_partial()
			if side == 0 {
				apply_op(mut ra, op)
				apply_op(mut b, other)
				apply_op(mut rb, other)
			} else {
				apply_op(mut rb, op)
				apply_op(mut a, other)
				apply_op(mut ra, other)
			}
			assert snap(&a) == snap(&ra)
			assert snap(&b) == snap(&rb)
		}
	}
}

fn test_copy_on_write_with_full_capacity_cache() {
	mut a := mk(3, 1000, 0)
	for k in ['k1', 'k2', 'k3'] {
		put_ok(mut a, k, 1, 0, 1)
	}
	mut b := a
	orig := snap(&a)
	put_ok(mut b, 'k4', 1, 0, 2)
	assert snap(&a) == orig
	assert ks(&b) == 'k4,k3,k2'
	put_ok(mut a, 'k5', 1, 0, 2)
	assert ks(&b) == 'k4,k3,k2'
	assert ks(&a) == 'k5,k3,k2'
}

// ---- seeded oracle against an independent naive model ----

struct RefItem {
	key    string
	val    string
	w      i64
	exp    i64
	pinned bool
}

// Ref keeps items MRU first (the opposite order of the implementation) and
// recomputes every total from scratch.
struct Ref {
mut:
	items []RefItem
	max_n int
	max_w i64
	dttl  i64
	now   i64
	hits  i64
	miss  i64
	evict i64
	expir i64
}

fn ref_dead(x RefItem, now i64) bool {
	return x.exp != 0 && x.exp <= now
}

fn (r &Ref) find(key string) int {
	for i, x in r.items {
		if x.key == key {
			return i
		}
	}
	return -1
}

fn (mut r Ref) put(key string, val string, w i64, ttl i64, now i64) string {
	if w < 1 || w > r.max_w {
		return 'cache weight out of range'
	}
	if now < r.now {
		return 'cache time went backwards'
	}
	t := if ttl == -1 { r.dttl } else { ttl }
	exp := if t == 0 { i64(0) } else { now + t }
	mut work := []RefItem{}
	mut purged := i64(0)
	for x in r.items {
		if ref_dead(x, now) {
			purged++
		} else {
			work << x
		}
	}
	mut pinned := false
	mut idx := -1
	for i, x in work {
		if x.key == key {
			idx = i
		}
	}
	if idx >= 0 {
		pinned = work[idx].pinned
		work.delete(idx)
	}
	work.insert(0, RefItem{key, val, w, exp, pinned})
	mut ev := i64(0)
	for {
		mut total := i64(0)
		for x in work {
			total += x.w
		}
		if work.len <= r.max_n && total <= r.max_w {
			break
		}
		mut victim := -1
		for i := work.len - 1; i >= 1; i-- {
			if !work[i].pinned {
				victim = i
				break
			}
		}
		if victim < 0 {
			return 'cache pinned entries prevent insertion'
		}
		work.delete(victim)
		ev++
	}
	r.items = work
	r.now = now
	r.expir += purged
	r.evict += ev
	return ''
}

fn (mut r Ref) get(key string, now i64) (RefItem, string) {
	if now < r.now {
		return RefItem{}, 'cache time went backwards'
	}
	r.now = now
	i := r.find(key)
	if i < 0 {
		r.miss++
		return RefItem{}, 'cache key not found'
	}
	x := r.items[i]
	r.items.delete(i)
	if ref_dead(x, now) {
		r.expir++
		r.miss++
		return RefItem{}, 'cache key not found'
	}
	r.items.insert(0, x)
	r.hits++
	return x, ''
}

fn (r &Ref) peek(key string, now i64) (RefItem, string) {
	if now < r.now {
		return RefItem{}, 'cache time went backwards'
	}
	i := r.find(key)
	if i < 0 || ref_dead(r.items[i], now) {
		return RefItem{}, 'cache key not found'
	}
	return r.items[i], ''
}

fn (mut r Ref) pin(key string, pinned bool, now i64) string {
	if now < r.now {
		return 'cache time went backwards'
	}
	i := r.find(key)
	if i < 0 || ref_dead(r.items[i], now) {
		return 'cache key not found'
	}
	x := r.items[i]
	r.items[i] = RefItem{x.key, x.val, x.w, x.exp, pinned}
	r.now = now
	return ''
}

fn (mut r Ref) remove(key string) bool {
	i := r.find(key)
	if i < 0 {
		return false
	}
	r.items.delete(i)
	return true
}

fn (mut r Ref) prune(now i64) (int, string) {
	if now < r.now {
		return 0, 'cache time went backwards'
	}
	r.now = now
	mut keep := []RefItem{}
	mut n := 0
	for x in r.items {
		if ref_dead(x, now) {
			n++
		} else {
			keep << x
		}
	}
	r.items = keep
	r.expir += i64(n)
	return n, ''
}

struct Rng {
mut:
	s u64
}

fn (mut g Rng) below(n int) int {
	g.s = g.s * u64(i64(6364136223846793005)) + u64(i64(1442695040888963407))
	return int((g.s >> 33) % u64(n))
}

struct Tally {
mut:
	steps    int
	refused  int
	backward int
	hits     i64
	expired  i64
	evicted  i64
	cleared  int
}

fn same_entry(x RefItem, e Entry) bool {
	return x.key == e.key && x.val == e.value && x.w == e.weight && x.exp == e.expires_at_ms
		&& x.pinned == e.pinned
}

fn check_equal(c &Cache, r &Ref, t i64) {
	mut want := []string{}
	for x in r.items {
		want << x.key
	}
	assert c.keys_mru() == want
	s := c.stats()
	mut used := i64(0)
	mut pins := 0
	for x in r.items {
		used += x.w
		if x.pinned {
			pins++
		}
	}
	assert s.len == r.items.len
	assert s.pinned_count == pins
	assert s.used_weight == used
	assert s.hits == r.hits
	assert s.misses == r.miss
	assert s.evictions == r.evict
	assert s.expirations == r.expir
	assert s.len <= r.max_n
	assert s.used_weight <= r.max_w
	for k in 0 .. 10 {
		key := 'key${k}'
		x, m := r.peek(key, t)
		if m == '' {
			e := peek_ent(c, key, t)
			assert same_entry(x, e)
		} else {
			expect_peek(c, key, t, m)
		}
	}
}

fn run_oracle(seed u64, steps int) Tally {
	mut g := Rng{
		s: seed
	}
	mut c := mk(6, 30, 12)
	mut r := Ref{
		max_n: 6
		max_w: 30
		dttl:  12
	}
	mut tally := Tally{}
	mut t := i64(0)
	for step in 0 .. steps {
		if g.below(10) != 0 {
			t += i64(g.below(4))
		}
		key := 'key${g.below(10)}'
		// Every third block of 300 steps pins heavily so that pinned entries
		// alone block inserts and the atomic-refusal path gets exercised.
		pressure := (step / 300) % 3 == 2
		mut kind := g.below(100)
		if pressure && g.below(100) < 35 {
			kind = 75
		}
		mut now := t
		regress := t > 0 && g.below(100) < 6
		if regress {
			now = r.now - 1
			if now < 0 {
				now = 0
			}
		}
		if now < r.now && (kind < 87 || (kind >= 92 && kind < 99)) {
			tally.backward++
		}
		if kind < 45 {
			w := if g.below(30) == 0 { i64(g.below(2)) * 31 } else { i64(1 + g.below(12)) }
			ttl := if pressure { i64(0) } else { [i64(-1), 0, 0, 0, 0, 0, 3, 8, 40][g.below(9)] }
			val := 'v${step}'
			want := r.put(key, val, w, ttl, now)
			got := put_msg(mut c, key, val, w, ttl, now)
			assert got == want
			if want == 'cache pinned entries prevent insertion' {
				tally.refused++
			}
		} else if kind < 65 {
			x, want := r.get(key, now)
			if want == '' {
				e := get_ent(mut c, key, now)
				assert same_entry(x, e)
			} else {
				expect_get(mut c, key, now, want)
			}
		} else if kind < 75 {
			x, want := r.peek(key, now)
			if want == '' {
				e := peek_ent(&c, key, now)
				assert same_entry(x, e)
			} else {
				expect_peek(&c, key, now, want)
			}
		} else if kind < 87 {
			p := g.below(100) < if pressure { 95 } else { 75 }
			want := r.pin(key, p, now)
			expect_pin(mut c, key, p, now, want)
		} else if kind < 92 {
			want := r.remove(key)
			got := remove_ok(mut c, key)
			assert got == want
		} else if kind < 99 {
			n, want := r.prune(now)
			if want == '' {
				expect_pruned(mut c, now, n)
			} else {
				expect_prune(mut c, now, want)
			}
		} else {
			r.items = []RefItem{}
			expect_clear(mut c, '')
			tally.cleared++
		}
		check_equal(&c, &r, if now > r.now { now } else { r.now })
		tally.steps++
	}
	tally.hits = r.hits
	tally.expired = r.expir
	tally.evicted = r.evict
	return tally
}

fn test_seeded_oracle_matches_naive_model() {
	a := run_oracle(u64(i64(123456789012345)), 3500)
	assert a.steps == 3500
	b := run_oracle(u64(i64(987654321098765)), 3500)
	assert b.steps == 3500
	for tl in [a, b] {
		assert tl.hits > 100
		assert tl.expired > 50
		assert tl.evicted > 100
		assert tl.refused > 20
		assert tl.cleared > 10
		assert tl.backward > 50
	}
}
