// Module facets keeps the checked values of a filter sidebar and computes which items match and
// what number belongs beside each value. It has no imports, no global state and no floats, and it
// draws nothing.
module facets

pub const max_groups = 64 // Groups in one FacetModel.
pub const max_items = 65_536 // Items in one call of evaluate.
pub const max_values_per_group = 1_024 // Different values in one group, with the selected ones.
pub const max_selected_per_group = 64
pub const max_key_len = 128 // Bytes of a group key or a value.

// GroupMode says how the selected values of one group combine. An item always has to pass every
// group that has a selection.
pub enum GroupMode {
	disjunctive // At least one selected value. The group's own selection does not affect its counts.
	conjunctive // All selected values. The group's own selection affects its counts too.
}

// BucketSort orders the buckets of one group. Values compare by their bytes.
pub enum BucketSort {
	count_desc // Highest count first, and equal counts by value.
	value_asc
}

// GroupSpec describes a group, such as status or label.
pub struct GroupSpec {
pub:
	key          string // 1 to max_key_len bytes of UTF-8 without white space or control characters.
	mode         GroupMode  = .disjunctive
	sort         BucketSort = .count_desc
	include_zero bool // Also return buckets that have no items and are not selected.
	limit        int  // The most buckets to return, after sorting, or 0 for all.
}

// FacetValue is one value that an item has in a group. Both follow the rules of GroupSpec.key.
pub struct FacetValue {
pub:
	group string
	value string
}

// FacetBucket is one line of a group in the sidebar.
pub struct FacetBucket {
pub:
	value    string
	count    int
	selected bool
}

// GroupResult has the buckets of one group, sorted and limited as its GroupSpec says.
pub struct GroupResult {
pub:
	key            string
	mode           GroupMode
	selected_count int // All selected values, even if limit leaves out their buckets.
	buckets        []FacetBucket
}

// EvalResult is what evaluate returns.
pub struct EvalResult {
pub:
	total_items     int
	matched_indices []int         // Positions in items, ascending.
	groups          []GroupResult // In the order given to new_model.
}

struct GroupRec {
	spec     GroupSpec
	selected []string
}

// FacetModel holds the groups and their selected values. Value copies are independent.
// Construct it with new_model: FacetModel{} and a model decoded from JSON fail closed.
pub struct FacetModel {
	initialized bool           @[skip]
	group_index map[string]int @[skip] // It never changes, so value copies can share it.
mut:
	groups []GroupRec @[skip] // Value copies share arrays, so a change replaces them.
}

// Tally counts one group during evaluate. Its entries start with the selected values.
struct Tally {
	selected int // How many entries are selected.
	needed   int // How many of them an item must have.
mut:
	entries []Entry
	index   map[string]int
	hits    int // How many selected values the current item has.
}

struct Entry {
	value string
mut:
	count     int
	last_item int = -1 // The last item that had the value, so a repeated pair counts once.
}

// Pair is a value of the current item, as positions in the tallies and their entries.
struct Pair {
	group int
	entry int
}

// new_model creates a FacetModel without selected values. The groups have to have unique keys.
pub fn new_model(groups []GroupSpec) !FacetModel {
	check_range('number of groups', groups.len, 1, max_groups)!
	mut recs := []GroupRec{cap: groups.len}
	mut index := map[string]int{}
	for spec in groups {
		check_key('group', spec.key)!
		if spec.key in index { return error('facets: two groups have the same key') }
		if spec.mode !in [.disjunctive, .conjunctive]! { return error('facets: unknown mode') }
		if spec.sort !in [.count_desc, .value_asc]! { return error('facets: unknown sort') }
		check_range('limit', spec.limit, 0, max_values_per_group)!
		index[spec.key] = recs.len
		recs << GroupRec{ spec: spec }
	}
	return FacetModel{ initialized: true, group_index: index, groups: recs }
}

// is_initialized reports whether the model came from new_model.
pub fn (m &FacetModel) is_initialized() bool { return m.initialized }

// group_count returns the number of groups.
pub fn (m &FacetModel) group_count() int { return m.groups.len }

// active_count returns the number of selected values in all groups together.
pub fn (m &FacetModel) active_count() int {
	mut total := 0
	for rec in m.groups {
		total += rec.selected.len
	}
	return total
}

// selected returns a new array with the selected values of a group, sorted by their bytes.
pub fn (m &FacetModel) selected(group string) ![]string {
	g := m.find(group)!
	return m.groups[g].selected.sorted()
}

// select selects a value, which no item needs to have. It returns false if it already was.
pub fn (mut m FacetModel) select(group string, value string) !bool {
	g := m.find_pair(group, value)!
	if value in m.groups[g].selected { return false }
	if m.groups[g].selected.len >= max_selected_per_group {
		return error('facets: the group already has ${max_selected_per_group} selected values')
	}
	mut next := m.groups[g].selected.clone()
	next << value
	m.replace(g, next)
	return true
}

// deselect removes a value from the selection. It returns false if it was not selected.
pub fn (mut m FacetModel) deselect(group string, value string) !bool {
	g := m.find_pair(group, value)!
	if value !in m.groups[g].selected { return false }
	m.replace(g, m.groups[g].selected.filter(it != value))
	return true
}

// toggle changes whether a value is selected and returns whether it is now.
pub fn (mut m FacetModel) toggle(group string, value string) !bool {
	removed := m.deselect(group, value)!
	if removed { return false }
	return m.select(group, value)!
}

// clear_group removes the selection of a group and returns how many values it had.
pub fn (mut m FacetModel) clear_group(group string) !int {
	g := m.find(group)!
	cleared := m.groups[g].selected.len
	m.replace(g, []string{})
	return cleared
}

// clear_all removes the selection of every group and returns how many values they had.
pub fn (mut m FacetModel) clear_all() !int {
	m.check_initialized()!
	cleared := m.active_count()
	m.groups = m.groups.map(GroupRec{ spec: it.spec })
	return cleared
}

// evaluate returns the items that pass every group with a selection, and the buckets of all
// groups. An item lists its values in any order, as many per group as it has, or none. A bucket
// counts the items that have its value and pass the other groups, and in a conjunctive group
// only those that pass that group as well.
pub fn (m &FacetModel) evaluate(items [][]FacetValue) !EvalResult {
	m.check_initialized()!
	check_range('number of items', items.len, 0, max_items)!
	mut tallies := []Tally{cap: m.groups.len}
	for rec in m.groups {
		tallies << new_tally(rec)
	}
	mut matched := []int{}
	mut pairs := []Pair{}
	for i, item in items {
		pairs.clear()
		for g in 0 .. tallies.len {
			tallies[g].hits = 0
		}
		for fact in item {
			g := m.find_pair(fact.group, fact.value) or { return error('${err.msg()}, at item ${i}') }
			e := tallies[g].add(fact.value, i) or { return error('${err.msg()}, at item ${i}') }
			if e >= 0 { pairs << Pair{ group: g, entry: e } }
		}
		mut failed, mut last_failed := 0, -1
		for g in 0 .. tallies.len {
			if tallies[g].hits < tallies[g].needed {
				failed++
				last_failed = g
			}
		}
		if failed == 0 { matched << i }
		// An item that fails one group only counts there if it is disjunctive, whose own selection
		// does not affect its counts. So the values that are not selected keep their numbers.
		alternative := failed == 1 && m.groups[last_failed].spec.mode == .disjunctive
		for pair in pairs {
			if failed == 0 || (alternative && pair.group == last_failed) {
				tallies[pair.group].entries[pair.entry].count++
			}
		}
	}
	mut results := []GroupResult{cap: m.groups.len}
	for g, rec in m.groups {
		results << GroupResult{
			key:            rec.spec.key
			mode:           rec.spec.mode
			selected_count: rec.selected.len
			buckets:        tallies[g].buckets(rec.spec)
		}
	}
	return EvalResult{ total_items: items.len, matched_indices: matched, groups: results }
}

fn new_tally(rec GroupRec) Tally {
	count := rec.selected.len
	mut entries := []Entry{cap: count}
	mut index := map[string]int{}
	for i, value in rec.selected {
		entries << Entry{ value: value }
		index[value] = i
	}
	needed := if rec.spec.mode == .disjunctive && count > 1 { 1 } else { count }
	return Tally{ selected: count, needed: needed, entries: entries, index: index }
}

// add notes that item has value and returns the position of its entry, or -1 for a repeated pair.
fn (mut t Tally) add(value string, item int) !int {
	e := t.index[value] or { t.entries.len }
	if e == t.entries.len {
		if e >= max_values_per_group {
			return error('facets: a group has more than ${max_values_per_group} values')
		}
		t.entries << Entry{ value: value }
		t.index[value] = e
	}
	if t.entries[e].last_item == item { return -1 }
	t.entries[e].last_item = item
	if e < t.selected { t.hits++ }
	return e
}

fn (t &Tally) buckets(spec GroupSpec) []FacetBucket {
	mut out := []FacetBucket{}
	for e, entry in t.entries {
		bucket := FacetBucket{ value: entry.value, count: entry.count, selected: e < t.selected }
		// A selected value stays even without items, so that the user can uncheck it.
		if bucket.count == 0 && !spec.include_zero && !bucket.selected { continue }
		mut lo, mut hi := 0, out.len
		for lo < hi {
			mid := (lo + hi) / 2
			lo, hi = if precedes(bucket, out[mid], spec.sort) { lo, mid } else { mid + 1, hi }
		}
		out.insert(lo, bucket)
	}
	if spec.limit > 0 && out.len > spec.limit { return out[..spec.limit].clone() }
	return out
}

fn precedes(a FacetBucket, b FacetBucket, sort BucketSort) bool {
	if sort == .count_desc && a.count != b.count { return a.count > b.count }
	return a.value < b.value
}

fn (m &FacetModel) check_initialized() ! {
	if !m.initialized { return error('facets: construct the model with new_model') }
}

fn (m &FacetModel) find(group string) !int {
	m.check_initialized()!
	check_key('group', group)!
	return m.position(group)!
}

fn (m &FacetModel) find_pair(group string, value string) !int {
	m.check_initialized()!
	check_key('group', group)!
	check_key('value', value)!
	return m.position(group)!
}

fn (m &FacetModel) position(group string) !int {
	return m.group_index[group] or { return error('facets: group is not in the model') }
}

fn (mut m FacetModel) replace(g int, selected []string) {
	m.groups = m.groups.clone()
	m.groups[g] = GroupRec{ spec: m.groups[g].spec, selected: selected }
}

fn check_range(label string, value int, low int, high int) ! {
	if value < low || value > high { return error('facets: ${label} must be ${low} to ${high}') }
}

// check_key refuses controls and all 25 White_Space code points. Its errors never repeat the key.
fn check_key(label string, key string) ! {
	if key == '' || key.len > max_key_len {
		return error('facets: length of ${label} must be 1 to ${max_key_len}')
	}
	mut i := 0
	for i < key.len {
		code, width := decode_at(key, i)
		if width == 0 { return error('facets: ${label} is not valid UTF-8') }
		if code <= 0x20 || (code >= 0x7f && code <= 0xa0) || (code >= 0x2000 && code <= 0x200a)
			|| code in [u32(0x1680), 0x2028, 0x2029, 0x202f, 0x205f, 0x3000]! {
			return error('facets: ${label} has white space or a control character')
		}
		i += width
	}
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
	if (width == 3 && code < 0x800) || (width == 4 && code < 0x10000) { return 0, 0 } // Overlong.
	if code > 0x10ffff || (code >= 0xd800 && code <= 0xdfff) { return 0, 0 }
	return code, width
}
