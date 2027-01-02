// Module clipring keeps a bounded history of copied values, newest first, with pins, expiry and a
// yank-pop cursor. The caller passes in the time, so it reads no clock and has no global state.
module clipring

pub const max_ring_entries = 512 // Upper limit of RingConfig.max_entries.
pub const max_entry_bytes = 262_144 // Upper limit of RingConfig.max_entry_bytes.
pub const max_total_bytes = 4_194_304 // Upper limit of RingConfig.max_total_bytes.
pub const max_mime_len = 128 // Bytes in a mime type.
pub const max_tag_len = 64 // Bytes in a tag.
pub const max_tags_per_entry = 16

// Sensitivity marks values such as passwords, which expire even without ttl_ms and are never pinned.
pub enum Sensitivity {
	normal
	sensitive
}

// RingConfig bounds a ring. new_ring refuses values out of range.
pub struct RingConfig {
pub:
	max_entries              int  = 64        // 1 to max_ring_entries.
	max_total_bytes          int  = 1_048_576 // 1 to max_total_bytes, over the payloads of all entries.
	max_entry_bytes          int  = 65_536    // 1 to max_entry_bytes, and at most max_total_bytes.
	deduplicate              bool = true      // Pushing a stored mime and payload again moves that entry up.
	default_sensitive_ttl_ms u64  = 30_000    // At least 1: the ttl of a .sensitive push without ttl_ms.
}

// PushSpec is one copied value.
pub struct PushSpec {
pub:
	payload     string // 1 to RingConfig.max_entry_bytes of UTF-8, line breaks and tabs included.
	mime        string = 'text/plain' // Lowercase ASCII type/subtype.
	sensitivity Sensitivity
	ttl_ms      u64      // 0 means no expiry for .normal and default_sensitive_ttl_ms for .sensitive.
	tags        []string // Up to max_tags_per_entry distinct tags.
}

// ClipEntry is a stored value. The ring hands out copies.
pub struct ClipEntry {
pub:
	id            u64 // Never reused; the first entry gets 1.
	payload       string
	mime          string
	sensitivity   Sensitivity
	pinned        bool // Never evicted.
	copied_at_ms  u64  // The last push of this value.
	has_expiry    bool
	expires_at_ms u64 // Expired from this time on.
	tags          []string
}

// ClipRing is the history. Construct it with new_ring: ClipRing{} fails closed, and so does one
// decoded from JSON, which skips every field. Value copies are independent.
pub struct ClipRing {
	initialized bool @[skip]
mut:
	// Every change builds a new array, since value copies share the old one.
	config      RingConfig  @[skip]
	entries     []ClipEntry @[skip] // Newest first.
	cursor      int         @[skip] // The yank-pop position, -1 when empty.
	used_bytes  int         @[skip]
	next_id     u64         @[skip] // 0 once max_u64 has been handed out.
	last_now_ms u64         @[skip]
}

// new_ring creates an empty ring whose clock starts at start_ms.
pub fn new_ring(config RingConfig, start_ms u64) !ClipRing {
	if config.max_entries < 1 || config.max_entries > max_ring_entries {
		return error('clipring: max_entries must be from 1 to ${max_ring_entries}')
	}
	if config.max_total_bytes < 1 || config.max_total_bytes > max_total_bytes {
		return error('clipring: max_total_bytes must be from 1 to ${max_total_bytes}')
	}
	if config.max_entry_bytes < 1 || config.max_entry_bytes > max_entry_bytes
		|| config.max_entry_bytes > config.max_total_bytes {
		return error('clipring: max_entry_bytes must be from 1 to ${max_entry_bytes} and at most max_total_bytes')
	}
	if config.default_sensitive_ttl_ms == 0 {
		return error('clipring: default_sensitive_ttl_ms must be at least 1')
	}
	return ClipRing{ initialized: true, config: config, cursor: -1, next_id: 1, last_now_ms: start_ms }
}

// push stores a value as the newest entry at the cursor and returns its id. With deduplicate, a stored
// value moves up and keeps its id and pin. The oldest unpinned entries are evicted to make room.
pub fn (mut r ClipRing) push(spec PushSpec, now_ms u64) !u64 {
	r.check(now_ms)!
	if spec.payload.len == 0 || spec.payload.len > r.config.max_entry_bytes {
		return error('clipring: payload must be from 1 to max_entry_bytes bytes')
	}
	if !valid_text(spec.payload, false) { return error('clipring: payload must be valid UTF-8') }
	check_mime(spec.mime)!
	if spec.sensitivity !in [.normal, .sensitive] { return error('clipring: unknown sensitivity') }
	check_tags(spec.tags)!
	mut ttl := spec.ttl_ms
	if ttl == 0 && spec.sensitivity == .sensitive { ttl = r.config.default_sensitive_ttl_ms }
	has_expiry := ttl > 0
	expires_at_ms := if has_expiry { sat_add_u64(now_ms, ttl) } else { u64(0) }
	// Only a saturated deadline can fall on now_ms, and such an entry could never be read.
	if ttl > 0 && expires_at_ms <= now_ms { return error('clipring: entry would expire at once') }
	mut next := r.live(now_ms)
	mut at := -1 // The ring never holds a value twice under deduplicate, so one match is all.
	for i, e in next {
		if r.config.deduplicate && e.payload == spec.payload && e.mime == spec.mime { at = i }
	}
	mut base := ClipEntry{ id: r.next_id, payload: spec.payload, mime: spec.mime }
	if at >= 0 {
		base = next[at]
		if base.pinned && (spec.sensitivity == .sensitive || has_expiry) {
			return error('clipring: a pinned entry cannot become sensitive or expire')
		}
		next.delete(at)
	} else if base.id == 0 {
		return error('clipring: every entry id has been used')
	}
	next.insert(0, ClipEntry{
		...base
		sensitivity:   spec.sensitivity
		copied_at_ms:  now_ms
		has_expiry:    has_expiry
		expires_at_ms: expires_at_ms
		tags:          spec.tags.clone()
	})
	max_n, max_b := r.config.max_entries, r.config.max_total_bytes
	mut used := bytes_of(next)
	for k := next.len - 1; k > 0 && (next.len > max_n || used > max_b); k-- {
		if !next[k].pinned {
			used -= next[k].payload.len
			next.delete(k)
		}
	}
	if next.len > max_n || used > max_b { return error('clipring: pinned entries leave no room') }
	r.commit(next, now_ms)
	r.cursor = 0
	if at < 0 { r.next_id++ } // Wraps to 0 after max_u64, which push then refuses.
	return base.id
}

// sweep drops the entries expired at now_ms and returns how many it dropped.
pub fn (mut r ClipRing) sweep(now_ms u64) !int { return r.drop(now_ms, true, true) }

// set_pinned pins or unpins an entry and reports whether it was found. A .sensitive or expiring
// entry cannot be pinned, since a pinned entry is never evicted.
pub fn (mut r ClipRing) set_pinned(id u64, pinned bool, now_ms u64) !bool {
	r.check(now_ms)!
	check_id(id)!
	mut next := r.live(now_ms)
	at := index_of(next, id)
	if at >= 0 && pinned && (next[at].sensitivity == .sensitive || next[at].has_expiry) {
		return error('clipring: a sensitive or expiring entry cannot be pinned')
	}
	if at >= 0 { next[at] = ClipEntry{ ...next[at], pinned: pinned } }
	r.commit(next, now_ms)
	return at >= 0
}

// remove deletes an entry, pinned or not, and reports whether it was found.
pub fn (mut r ClipRing) remove(id u64, now_ms u64) !bool {
	r.check(now_ms)!
	check_id(id)!
	mut next := r.live(now_ms)
	at := index_of(next, id)
	if at >= 0 { next.delete(at) }
	r.commit(next, now_ms)
	return at >= 0
}

// rotate_next moves the cursor to the next older entry, wrapping to the newest, and returns it.
pub fn (mut r ClipRing) rotate_next(now_ms u64) !ClipEntry { return r.rotate(1, now_ms) }

// rotate_prev moves the cursor to the next newer entry, wrapping to the oldest, and returns it.
pub fn (mut r ClipRing) rotate_prev(now_ms u64) !ClipEntry { return r.rotate(-1, now_ms) }

// clear_unpinned drops every unpinned or expired entry and returns how many it dropped.
pub fn (mut r ClipRing) clear_unpinned(now_ms u64) !int { return r.drop(now_ms, true, false) }

// clear_all drops every entry, pinned ones included, and returns how many it dropped.
pub fn (mut r ClipRing) clear_all(now_ms u64) !int { return r.drop(now_ms, false, false) }

// is_initialized reports whether new_ring made this ring.
pub fn (r &ClipRing) is_initialized() bool { return r.initialized }

// len returns the number of entries, expired ones included until the next call that takes now_ms.
pub fn (r &ClipRing) len() int { return r.entries.len }

// total_bytes returns the payload bytes of all entries.
pub fn (r &ClipRing) total_bytes() int { return r.used_bytes }

// current returns the entry at the cursor.
pub fn (r &ClipRing) current() ?ClipEntry {
	if r.cursor < 0 || r.cursor >= r.entries.len { return none }
	return clone_entry(r.entries[r.cursor])
}

// get returns the entry with an id.
pub fn (r &ClipRing) get(id u64) ?ClipEntry {
	at := index_of(r.entries, id)
	if at < 0 { return none }
	return clone_entry(r.entries[at])
}

// list returns every entry, newest first.
pub fn (r &ClipRing) list() []ClipEntry { return r.entries.map(clone_entry(it)) }

// filter_by_mime returns the entries of a mime type, newest first.
pub fn (r &ClipRing) filter_by_mime(mime string) ![]ClipEntry {
	r.check(r.last_now_ms)!
	check_mime(mime)!
	return r.entries.filter(it.mime == mime).map(clone_entry(it))
}

// filter_by_tag returns the entries with a tag, newest first.
pub fn (r &ClipRing) filter_by_tag(tag string) ![]ClipEntry {
	r.check(r.last_now_ms)!
	check_tag(tag)!
	return r.entries.filter(tag in it.tags).map(clone_entry(it))
}

// check refuses a time before the last call, so that an expired entry never comes back.
fn (r &ClipRing) check(now_ms u64) ! {
	if !r.initialized { return error('clipring: construct the ring with new_ring') }
	if now_ms < r.last_now_ms { return error('clipring: now_ms must not go back') }
}

// live copies the entries that have not expired by now_ms into a new array.
fn (r &ClipRing) live(now_ms u64) []ClipEntry {
	return r.entries.filter(!(it.has_expiry && now_ms >= it.expires_at_ms))
}

// commit keeps the cursor on its entry, or moves it to the newest one when that entry is gone.
fn (mut r ClipRing) commit(next []ClipEntry, now_ms u64) {
	held := if r.cursor >= 0 && r.cursor < r.entries.len { r.entries[r.cursor].id } else { u64(0) }
	at := index_of(next, held)
	r.cursor = if at < 0 && next.len > 0 { 0 } else { at }
	r.entries = next
	r.used_bytes = bytes_of(next)
	r.last_now_ms = now_ms
}

// drop keeps the live entries that are pinned (with keep_pinned) or not (with keep_unpinned).
fn (mut r ClipRing) drop(now_ms u64, keep_pinned bool, keep_unpinned bool) !int {
	r.check(now_ms)!
	next := r.live(now_ms).filter((it.pinned && keep_pinned) || (!it.pinned && keep_unpinned))
	removed := r.entries.len - next.len
	r.commit(next, now_ms)
	return removed
}

// rotate leaves the ring as it was when no live entry is left, like any other failed call.
fn (mut r ClipRing) rotate(step int, now_ms u64) !ClipEntry {
	r.check(now_ms)!
	next := r.live(now_ms)
	if next.len == 0 { return error('clipring: no entry is left to rotate to') }
	r.commit(next, now_ms)
	r.cursor = (r.cursor + step + next.len) % next.len
	return clone_entry(next[r.cursor])
}

fn index_of(entries []ClipEntry, id u64) int {
	for i, e in entries {
		if e.id == id { return i }
	}
	return -1
}

fn bytes_of(entries []ClipEntry) int {
	mut sum := 0
	for e in entries { sum += e.payload.len }
	return sum
}

fn clone_entry(e ClipEntry) ClipEntry { return ClipEntry{ ...e, tags: e.tags.clone() } }

fn sat_add_u64(a u64, b u64) u64 { return if b > max_u64 - a { max_u64 } else { a + b } }

fn check_id(id u64) ! { if id == 0 { return error('clipring: id must not be 0') } }

// The errors below never repeat the text they refuse, which may be copied from anywhere.
fn check_mime(mime string) ! {
	slash := mime.index_u8(`/`)
	if mime.len > max_mime_len || slash < 0 || !mime_part(mime[..slash])
		|| !mime_part(mime[slash + 1..]) {
		return error('clipring: mime must be a lowercase type/subtype of at most ${max_mime_len} bytes')
	}
}

const mime_chars = 'abcdefghijklmnopqrstuvwxyz0123456789!#$&^.+_-'

// mime_part follows RFC 6838 section 4.2 restricted names, lowercased, so no part holds a slash.
fn mime_part(part string) bool {
	return part != '' && lower_alnum(part[0]) && part.trim(mime_chars) == ''
}

fn lower_alnum(c u8) bool { return (c >= `a` && c <= `z`) || (c >= `0` && c <= `9`) }

fn check_tags(tags []string) ! {
	if tags.len > max_tags_per_entry { return error('clipring: too many tags') }
	for i, tag in tags {
		check_tag(tag)!
		if tag in tags[..i] { return error('clipring: tags must not repeat') }
	}
}

fn check_tag(tag string) ! {
	if tag == '' || tag.len > max_tag_len || !valid_text(tag, true) {
		return error('clipring: a tag must be 1 to ${max_tag_len} bytes of UTF-8 without controls or white space')
	}
}

// valid_text checks UTF-8 (RFC 3629). A tag also refuses controls and the 25 White_Space characters.
fn valid_text(text string, is_tag bool) bool {
	mut i := 0
	for i < text.len {
		code, width := decode_at(text, i)
		if width == 0 { return false }
		// Below 0x21 and from 0x7f to 0xa0 are C0, space, DEL, C1 (with U+0085) and U+00A0.
		if is_tag && (code < 0x21 || (code >= 0x7f && code <= 0xa0) || (code >= 0x2000
			&& code <= 0x200a) || code in [u32(0x1680), 0x2028, 0x2029, 0x202f, 0x205f, 0x3000]!) {
			return false
		}
		i += width
	}
	return true
}

// decode_at returns the code point at byte i and its width, or width 0 when malformed.
fn decode_at(text string, i int) (u32, int) {
	lead := u32(text[i])
	if lead < 0x80 { return lead, 1 }
	width := utf8_char_len(text[i])
	if lead < 0xc2 || lead > 0xf4 || width > text.len - i { return 0, 0 }
	mut code := lead & (u32(0x7f) >> u32(width))
	for k in i + 1 .. i + width {
		if (text[k] & 0xc0) != 0x80 { return 0, 0 }
		code = (code << 6) | u32(text[k] & 0x3f)
	}
	if (width == 3 && code < 0x800) || (width == 4 && code < 0x10000) { return 0, 0 }
	if code > 0x10ffff || (code >= 0xd800 && code <= 0xdfff) { return 0, 0 }
	return code, width
}
