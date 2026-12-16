// Module logbuf is a bounded, structured log and transcript buffer for viewer panes.
module logbuf

pub const default_capacity = 1024
pub const max_capacity_limit = 16384
pub const default_max_pinned = 64
pub const max_pinned_limit = 512
pub const max_source_bytes = 64
pub const max_tag_bytes = 64
pub const max_tags_per_entry = 8
pub const max_message_bytes = 4096

// Listed explicitly so the policy cannot drift with a runtime's Unicode tables.
const bidi_controls = [u32(0x061c), 0x200e, 0x200f, 0x202a, 0x202b, 0x202c, 0x202d, 0x202e, 0x2066,
	0x2067, 0x2068, 0x2069]!
const white_space = [u32(0x09), 0x0a, 0x0b, 0x0c, 0x0d, 0x20, 0x85, 0xa0, 0x1680, 0x2000, 0x2001,
	0x2002, 0x2003, 0x2004, 0x2005, 0x2006, 0x2007, 0x2008, 0x2009, 0x200a, 0x2028, 0x2029, 0x202f,
	0x205f, 0x3000]!
// Indexed by the number of continuation bytes; the minimums reject overlong forms.
const lead_masks = [u8(0x7f), 0x1f, 0x0f, 0x07]!
const lowest_scalars = [u32(0), 0x80, 0x800, 0x10000]!

// Level is declared from least to most severe because filtering compares ordinals.
pub enum Level {
	trace
	debug
	info
	warn
	error
}

@[params]
pub struct Options {
pub:
	capacity   int = default_capacity
	max_pinned int = default_max_pinned
}

pub struct EntryInput {
pub:
	timestamp_ms u64
	level        Level
	source       string
	tags         []string
	message      string
}

pub struct Entry {
pub:
	seq          u64
	timestamp_ms u64
	level        Level
	source       string
	tags         []string
	message      string
	pinned       bool
}

// Filter combines its facets with AND; an empty string leaves that facet open.
pub struct Filter {
pub:
	min_level   Level
	source      string
	tag         string
	query       string
	pinned_only bool
}

pub struct Page {
pub:
	total_matches int
	entries       []Entry
	has_more      bool
}

// MatchNav leaves seq and match_index at zero when found is false.
pub struct MatchNav {
pub:
	found         bool
	seq           u64
	match_index   int
	total_matches int
}

// LogBuffer must come from new(); zero and decoded values refuse every mutation.
pub struct LogBuffer {
mut:
	initialized bool @[skip]
	capacity    int  @[skip]
	max_pinned  int  @[skip]
	// Records are never edited in place, so copies of the buffer may share them.
	records []&Entry @[skip]
	pinned  int      @[skip]
	next    u64      @[skip]
	dropped u64      @[skip]
	follow  bool     @[skip]
	unread  int      @[skip]
}

// new returns an empty buffer that follows the tail.
pub fn new(opts Options) !LogBuffer {
	require(opts.capacity >= 1 && opts.capacity <= max_capacity_limit, 'capacity is out of range')!
	pin_limit := if opts.capacity < max_pinned_limit { opts.capacity } else { max_pinned_limit }
	require(opts.max_pinned >= 0 && opts.max_pinned <= pin_limit, 'max_pinned is out of range')!
	return LogBuffer{
		initialized: true
		capacity:    opts.capacity
		max_pinned:  opts.max_pinned
		next:        1
		follow:      true
	}
}

// push appends an entry, evicting the oldest unpinned one when the buffer is full.
pub fn (mut b LogBuffer) push(input EntryInput) !u64 {
	b.ready()!
	check_input(input)!
	require(b.next < max_u64, 'sequence numbers are exhausted')!
	mut records := b.records.clone() // Earlier copies keep their own list.
	if records.len == b.capacity {
		mut victim := 0
		for victim < records.len && records[victim].pinned { victim++ }
		// Refusing is the only choice that neither exceeds the bound nor loses a pin.
		require(victim < records.len, 'every entry is pinned')!
		records.delete(victim)
		b.dropped++
	}
	seq := b.next
	records << &Entry{
		seq:          seq
		timestamp_ms: input.timestamp_ms
		level:        input.level
		source:       input.source
		tags:         input.tags.clone()
		message:      input.message
	}
	b.records = records
	b.next++
	// Saturate so a very long pause cannot wrap the counter negative.
	if !b.follow && b.unread < 0x7fffffff { b.unread++ }
	return seq
}

// set_pinned reports whether the pin state of an entry changed.
pub fn (mut b LogBuffer) set_pinned(seq u64, pinned bool) !bool {
	b.ready()!
	index := b.index_of(seq)
	require(index >= 0, 'unknown sequence number')!
	old := b.records[index]
	if old.pinned == pinned { return false }
	require(!pinned || b.pinned < b.max_pinned, 'pinned limit reached')!
	mut records := b.records.clone()
	records[index] = &Entry{
		...(*old)
		pinned: pinned
	}
	b.records = records
	b.pinned += if pinned { 1 } else { -1 }
	return true
}

// set_follow pauses or resumes tail-follow and reports whether the mode changed.
pub fn (mut b LogBuffer) set_follow(follow bool) !bool {
	b.ready()!
	changed := b.follow != follow
	b.follow = follow
	if follow { b.unread = 0 }
	return changed
}

// mark_read returns the unread count it just reset.
pub fn (mut b LogBuffer) mark_read() !int {
	b.ready()!
	unread := b.unread
	b.unread = 0
	return unread
}

// clear returns how many entries it removed; sequence numbers are never reissued.
pub fn (mut b LogBuffer) clear(keep_pinned bool) !int {
	b.ready()!
	mut records := []&Entry{}
	for record in b.records {
		if keep_pinned && record.pinned { records << record }
	}
	removed := b.records.len - records.len
	b.records = records
	b.pinned = records.len
	b.unread = 0
	return removed
}

// entry returns a detached copy of a retained entry.
pub fn (b &LogBuffer) entry(seq u64) ?Entry {
	index := b.index_of(seq)
	if index < 0 { return none }
	return detach(b.records[index])
}

// query returns one chronological page of the matching entries.
pub fn (b &LogBuffer) query(f Filter, offset int, limit int) !Page {
	b.ready()!
	check_filter(f)!
	require(offset >= 0 && limit > 0, 'invalid page bounds')!
	mut total := 0
	mut entries := []Entry{}
	for record in b.records {
		if matches(record, f) {
			if total >= offset && entries.len < limit { entries << detach(record) }
			total++
		}
	}
	return Page{
		total_matches: total
		entries:       entries
		has_more:      total - offset > entries.len // offset + limit could overflow
	}
}

// next_match finds the first match newer than after_seq.
pub fn (b &LogBuffer) next_match(f Filter, after_seq u64, wrap bool) !MatchNav {
	return b.seek(f, after_seq, true, wrap)
}

// prev_match finds the last match older than before_seq.
pub fn (b &LogBuffer) prev_match(f Filter, before_seq u64, wrap bool) !MatchNav {
	return b.seek(f, before_seq, false, wrap)
}

// len is the number of retained entries.
pub fn (b &LogBuffer) len() int { return b.records.len }

// pinned_count is the number of retained entries that are pinned.
pub fn (b &LogBuffer) pinned_count() int { return b.pinned }

// dropped_count counts capacity evictions only, not entries removed by clear().
pub fn (b &LogBuffer) dropped_count() u64 { return b.dropped }

// is_following is false while paused and for buffers that did not come from new().
pub fn (b &LogBuffer) is_following() bool { return b.follow }

// unread_count is the number of pushes since tail-follow paused or mark_read ran.
pub fn (b &LogBuffer) unread_count() int { return b.unread }

// next_seq is the number of the next push, which fails at max_u64; zero if uninitialized.
pub fn (b &LogBuffer) next_seq() u64 { return b.next }

// Messages are fixed text so rejected input is never echoed back.
fn require(ok bool, reason string) ! {
	if !ok { return error('logbuf: ' + reason) }
}

fn (b &LogBuffer) ready() ! { require(b.initialized, 'buffer is not initialized')! }

fn (b &LogBuffer) index_of(seq u64) int {
	for i, record in b.records {
		if record.seq == seq { return i }
	}
	return -1
}

fn (b &LogBuffer) seek(f Filter, pivot u64, forward bool, wrap bool) !MatchNav {
	b.ready()!
	check_filter(f)!
	mut found := []u64{}
	mut passed := 0
	for record in b.records {
		if matches(record, f) {
			found << record.seq
			// A forward search must also step past the pivot itself.
			passed += int(record.seq < pivot || (forward && record.seq == pivot))
		}
	}
	mut index := if forward { passed } else { passed - 1 }
	if wrap && (index < 0 || index == found.len) {
		index = if forward { 0 } else { found.len - 1 }
	}
	hit := index >= 0 && index < found.len
	return MatchNav{
		found:         hit
		seq:           if hit { found[index] } else { u64(0) }
		match_index:   if hit { index } else { 0 }
		total_matches: found.len
	}
}

// The tag slice is the only mutable memory a caller could reach through an Entry.
fn detach(record &Entry) Entry {
	return Entry{
		...(*record)
		tags: record.tags.clone()
	}
}

fn matches(e &Entry, f Filter) bool {
	// Folding only ASCII keeps results independent of locale and Unicode versions.
	needle := f.query.to_lower_ascii()
	return int(e.level) >= int(f.min_level) && (!f.pinned_only || e.pinned)
		&& (f.source == '' || e.source == f.source) && (f.tag == '' || f.tag in e.tags)
		&& (needle == '' || e.message.to_lower_ascii().contains(needle)
			|| e.source.to_lower_ascii().contains(needle))
}

// An enum can hold unnamed values through unsafe casts, so check the ordinal.
fn check_level(level Level) ! {
	require(int(level) >= int(Level.trace) && int(level) <= int(Level.error), 'unknown level')!
}

fn check_input(input EntryInput) ! {
	check_level(input.level)!
	require(valid_id(input.source, max_source_bytes), 'invalid source')!
	require(input.tags.len <= max_tags_per_entry, 'too many tags')!
	for i, tag in input.tags {
		require(valid_id(tag, max_tag_bytes), 'invalid tag')!
		require(input.tags.index(tag) == i, 'duplicate tag')!
	}
	require(valid_message(input.message), 'invalid message')!
}

fn check_filter(f Filter) ! {
	check_level(f.min_level)!
	require(f.source == '' || valid_id(f.source, max_source_bytes), 'invalid source filter')!
	require(f.tag == '' || valid_id(f.tag, max_tag_bytes), 'invalid tag filter')!
	// A query follows message rules so that any stored text remains searchable.
	require(valid_message(f.query), 'invalid query')!
}

fn valid_id(s string, limit int) bool { return s != '' && s.len <= limit && valid_text(s, true) }

fn valid_message(s string) bool { return s.len <= max_message_bytes && valid_text(s, false) }

// valid_text is a strict RFC 3629 decoder that also applies the character policy.
fn valid_text(s string, is_id bool) bool {
	mut i := 0
	for i < s.len {
		lead := s[i]
		// Stray continuation bytes and 0xf8..0xff never start a sequence.
		if (lead >= 0x80 && lead < 0xc0) || lead >= 0xf8 { return false }
		tail := int(lead >= 0xc0) + int(lead >= 0xe0) + int(lead >= 0xf0)
		if tail >= s.len - i { return false }
		mut cp := u32(lead & lead_masks[tail])
		for k in 1 .. tail + 1 {
			c := s[i + k]
			if c & 0xc0 != 0x80 { return false }
			cp = (cp << 6) | u32(c & 0x3f)
		}
		scalar := cp >= lowest_scalars[tail] && cp <= 0x10ffff && (cp < 0xd800 || cp > 0xdfff)
		control := cp < 0x20 || (cp >= 0x7f && cp <= 0x9f)
		layout := !is_id && (cp == `\t` || cp == `\n` || cp == `\r`)
		refused := (control && !layout) || cp in bidi_controls || (is_id && cp in white_space)
		if !scalar || refused { return false }
		i += tail + 1
	}
	return true
}
