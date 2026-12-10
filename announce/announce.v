// Module announce decides which status messages a screen reader or an agent should be told
// about, and in what order, after the off, polite and assertive settings of ARIA live regions.
// It runs on the caller's logical time, speaks nothing and has no imports and no global state.
module announce

pub const max_regions = 128 // Registered regions in one Queue.
pub const max_pending = 256 // Upper limit and default of QueueConfig.max_pending.
pub const max_history = 512 // Upper limit and default of QueueConfig.max_history.
pub const max_id_len = 256 // Bytes in a region id.
pub const max_text_len = 2048 // Bytes in the text of one announcement.

// Politeness says how a region's announcements treat the ones already waiting.
pub enum Politeness {
	off       // Posts are checked but never announced.
	polite    // Waits its turn.
	assertive // Drops every waiting polite announcement and goes before later ones.
}

// RegionSpec describes one live region.
pub struct RegionSpec {
pub:
	id          string
	politeness  Politeness = .polite
	atomic      bool       = true // Posts carry the whole region, not only what changed in it.
	cooldown_ms i64 // Posts sooner than this after the region's last accepted one are suppressed.
}

// Announcement is one accepted post.
pub struct Announcement {
pub:
	seq             u64 // Counts accepted posts from 1, so a gap shows that some were dropped.
	region_id       string
	politeness      Politeness
	atomic          bool // RegionSpec.atomic, for the code that hands text to a screen reader.
	text            string
	at_ms           i64
	preempted_count int // Polite announcements that this assertive one dropped.
}

// QueueConfig sets the limits of a Queue.
pub struct QueueConfig {
pub:
	max_pending      int = max_pending
	max_history      int = max_history // 0 keeps no history.
	dedupe_window_ms i64 // Repeats of a region's last accepted text within this time are suppressed.
}

// PollResult holds the next announcement. When has_item is false nothing was waiting.
pub struct PollResult {
pub:
	has_item bool
	item     Announcement
}

// Queue holds live regions, the announcements waiting for them and the ones delivered. Value
// copies are independent of each other. Construct it with new_queue: Queue{} fails closed, and
// so does one decoded from JSON, which skips every field.
pub struct Queue {
	initialized bool        @[skip]
	cfg         QueueConfig @[skip]
mut:
	// Arrays and maps are replaced or cloned before a change, since value copies share them.
	regions          []RegionSpec      @[skip]
	waiting          []Announcement    @[skip] // Assertive ones first, because each drops the polite ones.
	delivered        []Announcement    @[skip]
	last_time_ms     i64               @[skip]
	has_time         bool              @[skip]
	next_seq         u64               @[skip]
	region_last_ms   map[string]i64    @[skip]
	region_last_text map[string]string @[skip]
}

// new_queue creates a Queue without regions.
pub fn new_queue(cfg QueueConfig) !Queue {
	if cfg.max_pending < 1 || cfg.max_pending > max_pending {
		return error('announce: max_pending must be from 1 to ${max_pending}')
	}
	if cfg.max_history < 0 || cfg.max_history > max_history {
		return error('announce: max_history must be from 0 to ${max_history}')
	}
	if cfg.dedupe_window_ms < 0 {
		return error('announce: dedupe_window_ms must not be negative')
	}
	return Queue{ initialized: true, cfg: cfg, next_seq: 1 }
}

// region_count returns the number of registered regions.
pub fn (q &Queue) region_count() int {
	return q.regions.len
}

// pending_count returns the number of waiting announcements.
pub fn (q &Queue) pending_count() int {
	return q.waiting.len
}

// history_count returns the number of delivered announcements still kept.
pub fn (q &Queue) history_count() int {
	return q.delivered.len
}

// pending returns the waiting announcements in the order poll will deliver them.
pub fn (q &Queue) pending() []Announcement {
	return q.waiting.clone()
}

// history returns the delivered announcements still kept, oldest first.
pub fn (q &Queue) history() []Announcement {
	return q.delivered.clone()
}

// register_region adds a region. A rejected spec leaves the queue unchanged.
pub fn (mut q Queue) register_region(spec RegionSpec) ! {
	q.check_initialized()!
	check_id(spec.id)!
	if spec.cooldown_ms < 0 {
		return error('announce: cooldown_ms must not be negative')
	}
	if q.index_of(spec.id) >= 0 {
		return error('announce: region is already registered')
	}
	if q.regions.len >= max_regions {
		return error('announce: at most ${max_regions} regions can be registered')
	}
	mut next := q.regions.clone()
	next << spec
	q.regions = next
}

// unregister_region removes a region with its waiting announcements and its cooldown, and
// reports whether it was registered. The history keeps what was delivered.
pub fn (mut q Queue) unregister_region(id string) !bool {
	q.check_initialized()!
	check_id(id)!
	if q.index_of(id) < 0 {
		return false
	}
	q.regions = q.regions.filter(it.id != id)
	q.waiting = q.waiting.filter(it.region_id != id)
	q.region_last_ms = q.region_last_ms.clone()
	q.region_last_ms.delete(id)
	q.region_last_text = q.region_last_text.clone()
	q.region_last_text.delete(id)
	return true
}

// post offers text to a region at logical time at_ms and reports whether it was accepted. It
// returns false for an .off region, during the region's cooldown, for a repeat within the dedupe
// window and for a polite post when the queue is full of assertive ones; the clock still moves to
// at_ms. An error leaves the queue unchanged. In a full queue the oldest polite announcement makes
// room for a polite post, and the oldest assertive one for an assertive post.
pub fn (mut q Queue) post(region_id string, text string, at_ms i64) !bool {
	q.check_initialized()!
	check_id(region_id)!
	index := q.index_of(region_id)
	if index < 0 {
		return error('announce: region is not registered')
	}
	if at_ms < 0 {
		return error('announce: at_ms must not be negative')
	}
	if q.has_time && at_ms < q.last_time_ms {
		return error('announce: at_ms must not move backward')
	}
	check_text(text)!
	q.last_time_ms = at_ms
	q.has_time = true
	region := q.regions[index]
	if region.politeness == .off {
		return false
	}
	if last_ms := q.region_last_ms[region_id] {
		elapsed := at_ms - last_ms // Cannot overflow, since 0 <= last_ms <= at_ms.
		repeated := text == q.region_last_text[region_id]
		if elapsed < region.cooldown_ms || (repeated && elapsed < q.cfg.dedupe_window_ms) {
			return false
		}
	}
	mut next := if region.politeness == .assertive {
		q.waiting.filter(it.politeness == .assertive)
	} else {
		q.waiting.clone()
	}
	preempted := q.waiting.len - next.len
	if next.len >= q.cfg.max_pending {
		// An assertive post has already dropped the polite ones, so only assertive ones are left.
		oldest := if region.politeness == .assertive { 0 } else { first_polite(next) }
		if oldest < 0 {
			return false
		}
		next.delete(oldest)
	}
	next << Announcement{
		seq:             q.next_seq
		region_id:       region_id
		politeness:      region.politeness
		atomic:          region.atomic
		text:            text
		at_ms:           at_ms
		preempted_count: preempted
	}
	q.waiting = next
	q.next_seq++
	q.region_last_ms = q.region_last_ms.clone()
	q.region_last_ms[region_id] = at_ms
	q.region_last_text = q.region_last_text.clone()
	q.region_last_text[region_id] = text
	return true
}

// poll takes the next announcement, assertive ones before polite ones and oldest first within
// each, and adds it to the history, which drops its oldest entry when full.
pub fn (mut q Queue) poll() !PollResult {
	q.check_initialized()!
	if q.waiting.len == 0 {
		return PollResult{}
	}
	item := q.waiting[0]
	q.waiting = q.waiting[1..].clone()
	if q.cfg.max_history > 0 {
		start := if q.delivered.len < q.cfg.max_history { 0 } else { 1 }
		mut next := q.delivered[start..].clone()
		next << item
		q.delivered = next
	}
	return PollResult{ has_item: true, item: item }
}

// clear_pending drops every waiting announcement and returns how many there were. Regions,
// their cooldowns and the history stay.
pub fn (mut q Queue) clear_pending() !int {
	q.check_initialized()!
	dropped := q.waiting.len
	q.waiting = []Announcement{}
	return dropped
}

fn (q &Queue) check_initialized() ! {
	if !q.initialized {
		return error('announce: construct the queue with new_queue')
	}
}

fn (q &Queue) index_of(id string) int {
	for i, region in q.regions {
		if region.id == id { return i }
	}
	return -1
}

// first_polite returns the index of the oldest polite announcement, or -1 if none is polite.
fn first_polite(items []Announcement) int {
	for i, item in items {
		if item.politeness == .polite { return i }
	}
	return -1
}

fn check_id(id string) ! {
	total, spaces := scan('region id', id, max_id_len)!
	if total == 0 {
		return error('announce: region id must not be empty')
	}
	if spaces > 0 {
		return error('announce: region id must not contain white space')
	}
}

fn check_text(text string) ! {
	total, spaces := scan('text', text, max_text_len)!
	if spaces == total {
		return error('announce: text must not be blank')
	}
}

// scan counts the code points of text and the white space among them. It accepts one line of
// UTF-8 (RFC 3629) without control characters. Errors never repeat the rejected text.
fn scan(label string, text string, limit int) !(int, int) {
	if text.len > limit {
		return error('announce: ${label} must not be longer than ${limit} bytes')
	}
	mut total := 0
	mut spaces := 0
	mut i := 0
	for i < text.len {
		code, width := decode_at(text, i)
		if width == 0 {
			return error('announce: ${label} must be valid UTF-8')
		}
		if code < 0x20 || (code >= 0x7f && code <= 0x9f) {
			return error('announce: ${label} must not contain control characters')
		}
		if code == 0x2028 || code == 0x2029 {
			return error('announce: ${label} must not contain line or paragraph separators')
		}
		// With the six controls and two separators rejected above, these are all 25 of White_Space.
		if code == 0x20 || code == 0xa0 || code == 0x1680 || (code >= 0x2000 && code <= 0x200a)
			|| code == 0x202f || code == 0x205f || code == 0x3000 {
			spaces++
		}
		total++
		i += width
	}
	return total, spaces
}

// decode_at returns the code point at byte i and its width, or width 0 when malformed.
fn decode_at(text string, i int) (u32, int) {
	lead := u32(text[i])
	if lead < 0x80 { return lead, 1 }
	width := utf8_char_len(text[i])
	if lead < 0xc2 || lead > 0xf4 || width > text.len - i {
		return 0, 0
	}
	mut code := lead & (u32(0x7f) >> u32(width))
	for k in i + 1 .. i + width {
		if (text[k] & 0xc0) != 0x80 { return 0, 0 }
		code = (code << 6) | u32(text[k] & 0x3f)
	}
	if (width == 3 && code < 0x800) || (width == 4 && code < 0x10000) || code > 0x10ffff
		|| (code >= 0xd800 && code <= 0xdfff) {
		return 0, 0
	}
	return code, width
}
