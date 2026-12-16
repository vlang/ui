module lrucache

// Limits. The cache is an LRU bounded by count and weight on a logical clock.
pub const max_entries_limit = 16_384
pub const default_max_entries = 256
pub const max_weight_limit = i64(1_000_000_000_000)
pub const default_max_weight = i64(16_777_216)
pub const max_key_bytes = 256
pub const max_val_bytes = 65_536
// 4 * 10^15 keeps now_ms + ttl_ms (at most 8 * 10^15) far below the i64 limit.
pub const max_time_ms = i64(4_000_000_000_000_000)

const fault_utf8 = 1
const fault_char = 2
const err_missing = 'cache key not found'
const utf8_least = [0x80, 0x800, 0x10000]!

// Options configures a cache. A ttl of 0 means entries never expire.
pub struct Options {
pub:
	max_entries    int = default_max_entries
	max_weight     i64 = default_max_weight
	default_ttl_ms i64
}

// Entry is a snapshot so callers can keep a result independently of the cache.
pub struct Entry {
pub:
	key           string
	value         string
	weight        i64
	expires_at_ms i64
	pinned        bool
}

// Stats counts entries expired but not yet purged, since purging needs a clock.
pub struct Stats {
pub:
	len          int
	pinned_count int
	used_weight  i64
	hits         i64
	misses       i64
	evictions    i64
	expirations  i64
}

// Cache requires new to set initialized before any fallible operation.
// The field defaults to false, and @[skip] keeps it false when x.json2 decodes a Cache.
// Entries run LRU first, MRU last. Copies share slice storage, so mutators swap in a fresh slice.
pub struct Cache {
mut:
	initialized bool    @[skip]
	opts        Options @[skip]
	last_now_ms i64     @[skip]
	hits        i64     @[skip]
	misses      i64     @[skip]
	evictions   i64     @[skip]
	expirations i64     @[skip]
	entries     []Entry @[skip]
}

// new validates opts and returns a ready cache.
pub fn new(opts Options) !Cache {
	refuse(opts.max_entries < 1 || opts.max_entries > max_entries_limit, 'cache max_entries out of range')!
	refuse(opts.max_weight < 1 || opts.max_weight > max_weight_limit, 'cache max_weight out of range')!
	refuse(opts.default_ttl_ms < 0 || opts.default_ttl_ms > max_time_ms, 'cache default_ttl_ms out of range')!
	return Cache{ initialized: true, opts: opts }
}

// refuse takes only fixed messages so caller input is never echoed back.
fn refuse(cond bool, msg string) ! {
	if cond {
		return error(msg)
	}
}

fn (c &Cache) check_ready() ! {
	refuse(!c.initialized, 'cache not initialized')!
}

// check_now prevents time from running backward. Both writers and peek use it,
// so peek observes the same time bounds without advancing the clock.
fn (c &Cache) check_now(now_ms i64) ! {
	refuse(now_ms < 0 || now_ms > max_time_ms, 'cache time out of range')!
	refuse(now_ms < c.last_now_ms, 'cache time went backwards')!
}

fn is_expired(e Entry, now_ms i64) bool {
	return e.expires_at_ms > 0 && now_ms >= e.expires_at_ms
}

// is_bidi matches the 12 bidirectional controls that reorder displayed text.
fn is_bidi(cp int) bool {
	return cp == 0x61c || cp == 0x200e || cp == 0x200f || (cp >= 0x202a && cp <= 0x202e)
		|| (cp >= 0x2066 && cp <= 0x2069)
}

// key_forbidden rejects C0, DEL, C1 and all Unicode White_Space points.
fn key_forbidden(cp int) bool {
	return cp <= 0x20 || (cp >= 0x7f && cp <= 0xa0) || cp == 0x1680
		|| (cp >= 0x2000 && cp <= 0x200a) || cp == 0x2028 || cp == 0x2029 || cp == 0x202f
		|| cp == 0x205f || cp == 0x3000 || is_bidi(cp)
}

// value_forbidden allows tab, LF and CR so values can hold multi-line text.
fn value_forbidden(cp int) bool {
	return (cp < 0x20 && cp != 0x09 && cp != 0x0a && cp != 0x0d) || (cp >= 0x7f && cp <= 0x9f)
		|| is_bidi(cp)
}

// decode_rune reads one strict RFC 3629 code point at s[i]. A length of 0 signals
// an overlong encoding, surrogate, value above U+10FFFF, truncation or stray continuation byte.
fn decode_rune(s string, i int) (int, int) {
	b0 := int(s[i])
	if b0 < 0x80 {
		return b0, 1
	}
	extra := if b0 >= 0xf0 {
		3
	} else if b0 >= 0xe0 {
		2
	} else if b0 >= 0xc2 {
		1
	} else {
		0
	}
	if extra == 0 || b0 > 0xf4 || extra >= s.len - i {
		return 0, 0
	}
	mut cp := b0 & (0x3f >> extra)
	stop := extra + 1
	for k in 1 .. stop {
		b := int(s[i + k])
		if b & 0xc0 != 0x80 {
			return 0, 0
		}
		cp = cp * 64 + (b & 0x3f)
	}
	least := utf8_least[extra - 1]
	if cp < least || cp > 0x10ffff || (cp >= 0xd800 && cp <= 0xdfff) {
		return 0, 0
	}
	return cp, stop
}

// scan returns 0, fault_utf8 or fault_char for the first problem found.
fn scan(s string, is_key bool) int {
	n := s.len
	mut i := 0
	for i < n {
		cp, size := decode_rune(s, i)
		if size == 0 {
			return fault_utf8
		}
		if (is_key && key_forbidden(cp)) || (!is_key && value_forbidden(cp)) {
			return fault_char
		}
		i += size
	}
	return 0
}

fn check_key(key string) ! {
	refuse(key == '', 'cache key empty')!
	refuse(key.len > max_key_bytes, 'cache key too long')!
	fault := scan(key, true)
	refuse(fault == fault_utf8, 'cache key invalid utf8')!
	refuse(fault == fault_char, 'cache key forbidden character')!
}

fn check_value(value string) ! {
	refuse(value.len > max_val_bytes, 'cache value too long')!
	fault := scan(value, false)
	refuse(fault == fault_utf8, 'cache value invalid utf8')!
	refuse(fault == fault_char, 'cache value forbidden character')!
}

// put inserts or updates key as most recently used. ttl_ms is -1 (default ttl),
// 0 (no expiry) or 1..max_time_ms. A live entry keeps its pinned flag.
// Purging first lets a put for an expired key create a fresh unpinned entry.
// The private slice is committed after eviction succeeds, so a put blocked by
// pinned entries preserves the entries, clock and counters.
pub fn (mut c Cache) put(key string, value string, weight i64, ttl_ms i64, now_ms i64) ! {
	c.check_ready()!
	check_key(key)!
	check_value(value)!
	refuse(weight < 1 || weight > c.opts.max_weight, 'cache weight out of range')!
	ttl := if ttl_ms == -1 { c.opts.default_ttl_ms } else { ttl_ms }
	refuse(ttl < 0 || ttl > max_time_ms, 'cache ttl out of range')!
	c.check_now(now_ms)!
	refuse(now_ms + ttl > max_time_ms, 'cache ttl out of range')!
	mut next := c.entries.filter(!is_expired(it, now_ms))
	purged := c.entries.len - next.len
	old := index_in(next, key)
	pinned := old >= 0 && next[old].pinned
	if old >= 0 {
		next.delete(old)
	}
	next << Entry{
		key:           key
		value:         value
		weight:        weight
		expires_at_ms: if ttl == 0 { i64(0) } else { now_ms + ttl }
		pinned:        pinned
	}
	mut used := i64(0)
	for e in next {
		used += e.weight
	}
	mut count := next.len
	mut kept := []Entry{cap: count}
	// The new entry sits last and is never a candidate, so scan 0..last.
	last := count - 1
	for j in 0 .. last {
		e := next[j]
		if !e.pinned && (count > c.opts.max_entries || used > c.opts.max_weight) {
			count--
			used -= e.weight
			continue
		}
		kept << e
	}
	kept << next[last]
	refuse(count > c.opts.max_entries || used > c.opts.max_weight, 'cache pinned entries prevent insertion')!
	c.entries = kept
	c.last_now_ms = now_ms
	c.expirations += i64(purged)
	c.evictions += i64(next.len - count)
}

// index_in scans the slice directly because the entry cap bounds the search.
fn index_in(entries []Entry, key string) int {
	n := entries.len
	for i in 0 .. n {
		if entries[i].key == key {
			return i
		}
	}
	return -1
}

// get promotes a hit to most recently used. An expired entry counts as a miss
// and is removed so later calls only count its expiration once.
pub fn (mut c Cache) get(key string, now_ms i64) !Entry {
	c.check_ready()!
	check_key(key)!
	c.check_now(now_ms)!
	c.last_now_ms = now_ms
	i := index_in(c.entries, key)
	if i < 0 {
		c.misses++
		return error(err_missing)
	}
	e := c.entries[i]
	c.entries = c.entries.filter(it.key != key)
	if is_expired(e, now_ms) {
		c.expirations++
		c.misses++
		return error(err_missing)
	}
	c.entries << e
	c.hits++
	return e
}

// peek is read-only (no promotion, counters or clock advance) but still refuses
// a regressive clock.
pub fn (c &Cache) peek(key string, now_ms i64) !Entry {
	c.check_ready()!
	check_key(key)!
	c.check_now(now_ms)!
	i := index_in(c.entries, key)
	refuse(i < 0 || is_expired(c.entries[i], now_ms), err_missing)!
	return c.entries[i]
}

// pin changes eviction eligibility while preserving recency. Only live entries
// are eligible because an expired entry will be purged regardless of its flag.
pub fn (mut c Cache) pin(key string, pinned bool, now_ms i64) ! {
	c.check_ready()!
	check_key(key)!
	c.check_now(now_ms)!
	i := index_in(c.entries, key)
	refuse(i < 0 || is_expired(c.entries[i], now_ms), err_missing)!
	mut next := c.entries.clone()
	next[i] = Entry{
		...next[i]
		pinned: pinned
	}
	c.entries = next
	c.last_now_ms = now_ms
}

// remove deletes a stored key even if pinned or expired, so it needs no clock.
pub fn (mut c Cache) remove(key string) !bool {
	c.check_ready()!
	check_key(key)!
	if index_in(c.entries, key) < 0 {
		return false
	}
	c.entries = c.entries.filter(it.key != key)
	return true
}

// prune_expired drops every entry expired at now_ms and returns how many.
pub fn (mut c Cache) prune_expired(now_ms i64) !int {
	c.check_ready()!
	c.check_now(now_ms)!
	next := c.entries.filter(!is_expired(it, now_ms))
	removed := c.entries.len - next.len
	c.entries = next
	c.last_now_ms = now_ms
	c.expirations += i64(removed)
	return removed
}

// clear drops entries but keeps counters and the clock, so it cannot rewind time.
pub fn (mut c Cache) clear() ! {
	c.check_ready()!
	c.entries = []Entry{}
}

// len counts stored entries, including expired ones not yet purged.
pub fn (c &Cache) len() int {
	return c.entries.len
}

// stats summarizes live counters and current contents.
pub fn (c &Cache) stats() Stats {
	mut pinned := 0
	mut used := i64(0)
	for e in c.entries {
		used += e.weight
		if e.pinned {
			pinned++
		}
	}
	return Stats{
		len:          c.entries.len
		pinned_count: pinned
		used_weight:  used
		hits:         c.hits
		misses:       c.misses
		evictions:    c.evictions
		expirations:  c.expirations
	}
}

// keys_mru returns a fresh slice ordered most to least recently used.
pub fn (c &Cache) keys_mru() []string {
	mut keys := c.entries.map(it.key)
	keys.reverse_in_place()
	return keys
}
