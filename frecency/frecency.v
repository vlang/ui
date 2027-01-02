// Module frecency ranks items such as files, tabs and projects by how often and how recently they
// were visited. The caller passes in the time, so it reads no clock, and it has no global state.
module frecency

// With these limits a score is at most 16 * 100 * 10_000 * 1_000_000_000 = 1.6e16, so u64
// arithmetic cannot overflow.
pub const max_items_limit = 2_048 // Upper limit of FrecencyConfig.max_items.
pub const max_visits_per_item = 16 // Upper limit of FrecencyConfig.visits_per_item.
pub const max_buckets = 8
pub const max_bucket_weight = 10_000
pub const max_visit_boost = 100
pub const max_total_visits = u64(1_000_000_000) // Visits of one item.
pub const max_id_len = 256 // Bytes in an id.

// DecayBucket gives a weight to the visits that are at most max_age_ms old.
pub struct DecayBucket {
pub:
	max_age_ms u64
	weight     int // 1 to max_bucket_weight.
}

// FrecencyConfig sets the limits and weights of an index. new_index refuses values out of range.
pub struct FrecencyConfig {
pub:
	max_items       int = 256 // 1 to max_items_limit.
	visits_per_item int = 10  // 1 to max_visits_per_item: the latest visits, which set the average.
	// Up to max_buckets, with rising ages and weights that never rise. Empty means 100 for an
	// hour, 70 for a day, 50 for 7 days and 30 for 30 days.
	buckets      []DecayBucket
	older_weight int  = 10   // For visits older than every bucket: 1 to the last bucket's weight.
	pins_first   bool = true // Whether rank lists the pinned items before the others.
}

// RankedItem describes one item at the time of a call.
pub struct RankedItem {
pub:
	id            string
	score         u64
	total_visits  u64
	last_visit_ms u64
	pinned        bool
}

// Visit is one stored visit.
pub struct Visit {
pub:
	at_ms u64
	boost int
}

// ItemSnapshot is one item of an IndexSnapshot.
pub struct ItemSnapshot {
pub:
	id           string
	visits       []Visit // The latest ones, oldest first.
	total_visits u64     // At least visits.len.
	pinned       bool
}

// IndexSnapshot is the content of an index without its config. The application can save it, for
// example as JSON, and pass it to restore_index later.
pub struct IndexSnapshot {
pub:
	items       []ItemSnapshot // By last visit, oldest first, which also settles equal times.
	last_now_ms u64            // Time of the last recorded visit, also if its item is gone.
}

struct ItemRec {
	id             string
	visits         []Visit // The latest ones, oldest first. Never empty in an index.
	total_visits   u64
	last_visit_ms  u64
	last_visit_seq u64
	pinned         bool
}

// FrecencyIndex holds the items. Value copies are independent. Construct it with new_index:
// FrecencyIndex{} fails closed, and so does one decoded from JSON, which skips every field. To save
// an index, use snapshot and restore_index.
pub struct FrecencyIndex {
	initialized bool           @[skip]
	config      FrecencyConfig @[skip]
mut:
	// Value copies share the arrays and the map, so a change replaces them.
	items       []ItemRec      @[skip]
	id_to_idx   map[string]int @[skip]
	next_seq    u64            @[skip] // 0 once max_u64 has been handed out.
	last_now_ms u64            @[skip]
}

// new_index creates an empty index. Times before start_ms count as start_ms.
pub fn new_index(config FrecencyConfig, start_ms u64) !FrecencyIndex {
	check_range('max_items', config.max_items, 1, max_items_limit)!
	check_range('visits_per_item', config.visits_per_item, 1, max_visits_per_item)!
	check_range('the number of buckets', config.buckets.len, 0, max_buckets)!
	buckets := if config.buckets.len > 0 { config.buckets.clone() } else { default_buckets() }
	for i, bucket in buckets {
		check_range('a bucket weight', bucket.weight, 1, max_bucket_weight)!
		if i > 0 && (bucket.max_age_ms <= buckets[i - 1].max_age_ms
			|| bucket.weight > buckets[i - 1].weight) {
			return error('frecency: bucket ages must rise and weights must not')
		}
	}
	check_range('older_weight', config.older_weight, 1, buckets.last().weight)!
	return FrecencyIndex{
		initialized: true
		config:      FrecencyConfig{ ...config, buckets: buckets }
		next_seq:    1
		last_now_ms: start_ms
	}
}

// restore_index creates an index with the content of a snapshot, which it checks in full first. The
// config may differ from the one of the saved index: items keep only their latest visits_per_item
// visits, and the lowest-ranked unpinned items are left out when there are more than max_items.
pub fn restore_index(config FrecencyConfig, saved IndexSnapshot) !FrecencyIndex {
	mut idx := new_index(config, saved.last_now_ms)!
	check_range('the number of saved items', saved.items.len, 0, max_items_limit)!
	mut items := []ItemRec{cap: saved.items.len}
	mut seen := map[string]bool{}
	mut previous_ms := u64(0)
	for i, item in saved.items {
		check_id(item.id)!
		if item.id in seen { return error('frecency: a saved id occurs twice') }
		seen[item.id] = true
		check_visits(item, saved.last_now_ms)!
		last_ms := item.visits.last().at_ms
		if last_ms < previous_ms {
			return error('frecency: saved items must be in the order of their last visits')
		}
		previous_ms = last_ms
		spare := item.visits.len - idx.config.visits_per_item
		first := if spare > 0 { spare } else { 0 }
		items << ItemRec{
			id:             item.id
			visits:         item.visits[first..].clone()
			total_visits:   item.total_visits
			last_visit_ms:  last_ms
			last_visit_seq: u64(i) + 1
			pinned:         item.pinned
		}
	}
	idx.items = items
	for idx.items.len > idx.config.max_items {
		victim := idx.lowest_unpinned(idx.last_now_ms)
		if victim < 0 { return error('frecency: there are more saved pinned items than max_items') }
		idx.items.delete(victim)
	}
	idx.store(idx.items)
	idx.next_seq = u64(saved.items.len) + 1
	return idx
}

// record_visit counts a visit and returns the item as of now_ms. boost is the importance of the
// visit, such as 1 for a look and 3 for a run. A new id in a full index takes the place of the
// lowest-ranked unpinned item, and is refused when every item is pinned.
pub fn (mut idx FrecencyIndex) record_visit(id string, boost int, now_ms u64) !RankedItem {
	idx.check()!
	check_id(id)!
	check_range('boost', boost, 1, max_visit_boost)!
	now := idx.clamp(now_ms)
	seq := idx.next_seq
	if seq == 0 { return error('frecency: every sequence number has been used') }
	at := idx.id_to_idx[id] or { -1 }
	old := if at >= 0 { idx.items[at] } else { ItemRec{ id: id } }
	if old.total_visits >= max_total_visits {
		return error('frecency: the item has had max_total_visits visits')
	}
	mut items := idx.items.clone()
	if at < 0 && items.len >= idx.config.max_items {
		victim := idx.lowest_unpinned(now)
		if victim < 0 { return error('frecency: the index is full of pinned items') }
		items.delete(victim)
	}
	first := if old.visits.len < idx.config.visits_per_item { 0 } else { 1 }
	mut visits := old.visits[first..].clone()
	visits << Visit{now, boost}
	item := ItemRec{
		...old
		visits:         visits
		total_visits:   old.total_visits + 1
		last_visit_ms:  now
		last_visit_seq: seq
	}
	if at >= 0 { items[at] = item } else { items << item }
	idx.store(items)
	idx.next_seq++ // Wraps to 0 after max_u64, which the next visit then refuses.
	idx.last_now_ms = now
	return idx.view(item, now)
}

// set_pinned pins or unpins an item and reports whether it was found. Pinned items are never evicted.
pub fn (mut idx FrecencyIndex) set_pinned(id string, pinned bool) !bool {
	idx.check()!
	check_id(id)!
	at := idx.id_to_idx[id] or { return false }
	mut items := idx.items.clone()
	items[at] = ItemRec{ ...items[at], pinned: pinned }
	idx.store(items)
	return true
}

// remove forgets an item, pinned or not, and reports whether it was found.
pub fn (mut idx FrecencyIndex) remove(id string) !bool {
	idx.check()!
	check_id(id)!
	at := idx.id_to_idx[id] or { return false }
	mut items := idx.items.clone()
	items.delete(at)
	idx.store(items)
	return true
}

// clear_unpinned forgets every item that is not pinned and returns how many there were.
pub fn (mut idx FrecencyIndex) clear_unpinned() !int { return idx.clear(true) }

// clear_all forgets every item, pinned ones included, and returns how many there were.
pub fn (mut idx FrecencyIndex) clear_all() !int { return idx.clear(false) }

// rank returns the best limit items at now_ms, or all of them for limit 0: pinned items first with
// pins_first, then by score, then the last visited one. It does not move the clock of the index.
pub fn (idx &FrecencyIndex) rank(limit int, now_ms u64) ![]RankedItem {
	return idx.sorted(limit, now_ms, true)
}

// mru returns the limit most recently visited items, or all of them for limit 0, whatever their
// score and pin. Scores are as of the last recorded visit.
pub fn (idx &FrecencyIndex) mru(limit int) ![]RankedItem {
	return idx.sorted(limit, idx.last_now_ms, false)
}

// inspect returns one item as of now_ms. An id that is not in the index is an error.
pub fn (idx &FrecencyIndex) inspect(id string, now_ms u64) !RankedItem {
	idx.check()!
	check_id(id)!
	at := idx.id_to_idx[id] or { return error('frecency: id is not in the index') }
	return idx.view(idx.items[at], idx.clamp(now_ms))
}

// snapshot returns a copy of everything restore_index needs besides the config.
pub fn (idx &FrecencyIndex) snapshot() !IndexSnapshot {
	idx.check()!
	mut items := idx.items.clone()
	items.sort(a.last_visit_seq < b.last_visit_seq)
	return IndexSnapshot{
		items:       items.map(ItemSnapshot{
			id:           it.id
			visits:       it.visits.clone()
			total_visits: it.total_visits
			pinned:       it.pinned
		})
		last_now_ms: idx.last_now_ms
	}
}

// is_initialized reports whether new_index or restore_index made this index.
pub fn (idx &FrecencyIndex) is_initialized() bool { return idx.initialized }

// len returns the number of items.
pub fn (idx &FrecencyIndex) len() int { return idx.items.len }

fn (idx &FrecencyIndex) check() ! {
	if !idx.initialized { return error('frecency: construct the index with new_index') }
}

// clamp takes a time before the last visit as the time of that visit. A wall clock can be set back,
// and the age of the visit would wrap around.
fn (idx &FrecencyIndex) clamp(now_ms u64) u64 {
	return if now_ms < idx.last_now_ms { idx.last_now_ms } else { now_ms }
}

// store takes over a new array and fills a new map for it.
fn (mut idx FrecencyIndex) store(items []ItemRec) {
	idx.items = items
	idx.id_to_idx = map[string]int{}
	for i, item in items { idx.id_to_idx[item.id] = i }
}

fn (mut idx FrecencyIndex) clear(keep_pinned bool) !int {
	idx.check()!
	kept := idx.items.filter(keep_pinned && it.pinned)
	removed := idx.items.len - kept.len
	idx.store(kept)
	return removed
}

// score_at is the average weighted boost of the stored visits times the number of all visits,
// rounded down. It divides last, so that only the result is rounded.
fn (idx &FrecencyIndex) score_at(item ItemRec, now_ms u64) u64 {
	mut sum := u64(0)
	for visit in item.visits {
		sum += u64(visit.boost) * u64(idx.weight_at(now_ms - visit.at_ms))
	}
	return sum * item.total_visits / u64(item.visits.len)
}

fn (idx &FrecencyIndex) weight_at(age_ms u64) int {
	for bucket in idx.config.buckets {
		if age_ms <= bucket.max_age_ms { return bucket.weight }
	}
	return idx.config.older_weight
}

fn (idx &FrecencyIndex) view(item ItemRec, now_ms u64) RankedItem {
	return RankedItem{
		id:            item.id
		score:         idx.score_at(item, now_ms)
		total_visits:  item.total_visits
		last_visit_ms: item.last_visit_ms
		pinned:        item.pinned
	}
}

// lowest_unpinned returns the position of the item to evict, or -1 when every item is pinned.
fn (idx &FrecencyIndex) lowest_unpinned(now_ms u64) int {
	mut lowest := -1
	mut low_score := u64(0)
	for i, item in idx.items {
		if item.pinned { continue }
		score := idx.score_at(item, now_ms)
		if lowest < 0 || ahead(idx.items[lowest], low_score, item, score) {
			lowest = i
			low_score = score
		}
	}
	return lowest
}

// sorted inserts each position by binary search. Without by_score every score counts as 0, which
// leaves the order to the last visits.
fn (idx &FrecencyIndex) sorted(limit int, now_ms u64, by_score bool) ![]RankedItem {
	idx.check()!
	now := idx.clamp(now_ms)
	if limit < 0 { return error('frecency: limit must not be negative') }
	pins_first := by_score && idx.config.pins_first
	mut scores := []u64{cap: idx.items.len}
	mut order := []int{cap: idx.items.len}
	for i, item in idx.items {
		score := if by_score { idx.score_at(item, now) } else { u64(0) }
		scores << score
		mut lo, mut hi := 0, order.len
		for lo < hi {
			mid := (lo + hi) / 2
			other := idx.items[order[mid]]
			by_pin := pins_first && item.pinned != other.pinned
			if (by_pin && item.pinned) || (!by_pin && ahead(item, score, other, scores[order[mid]])) {
				hi = mid
			} else {
				lo = mid + 1
			}
		}
		order.insert(lo, i)
	}
	count := if limit == 0 || limit > order.len { order.len } else { limit }
	return order[..count].map(idx.view(idx.items[it], now))
}

// ahead orders two items by score, then by last visit. Stored times never go back, so a later
// visit always has a higher number, also within one millisecond, and no two items share one.
fn ahead(a ItemRec, a_score u64, b ItemRec, b_score u64) bool {
	if a_score != b_score { return a_score > b_score }
	return a.last_visit_seq > b.last_visit_seq
}

fn default_buckets() []DecayBucket {
	return [DecayBucket{3_600_000, 100}, DecayBucket{86_400_000, 70}, DecayBucket{604_800_000, 50},
		DecayBucket{2_592_000_000, 30}]
}

fn check_range(label string, value int, low int, high int) ! {
	if value < low || value > high { return error('frecency: ${label} must be ${low} to ${high}') }
}

fn check_visits(item ItemSnapshot, last_now_ms u64) ! {
	check_range('the number of saved visits', item.visits.len, 1, max_visits_per_item)!
	if item.total_visits < u64(item.visits.len) || item.total_visits > max_total_visits {
		return error('frecency: saved total_visits is out of range')
	}
	mut previous_ms := u64(0)
	for visit in item.visits {
		check_range('a saved boost', visit.boost, 1, max_visit_boost)!
		if visit.at_ms < previous_ms || visit.at_ms > last_now_ms {
			return error('frecency: saved visits must not go back or be after last_now_ms')
		}
		previous_ms = visit.at_ms
	}
}

// check_id never repeats the id it refuses, which may be a file name from anywhere.
fn check_id(id string) ! {
	if id == '' || id.len > max_id_len || !valid_id(id) {
		return error('frecency: id must be 1 to ${max_id_len} bytes of UTF-8 without controls or line separators')
	}
}

// valid_id accepts UTF-8 (RFC 3629) on one line. Spaces are fine, since file names have them.
fn valid_id(id string) bool {
	mut i := 0
	for i < id.len {
		code, width := decode_at(id, i)
		// Below 0x20 is C0, from 0x7f to 0x9f are DEL and C1.
		if width == 0 || code < 0x20 || (code >= 0x7f && code <= 0x9f) || code == 0x2028
			|| code == 0x2029 {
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
