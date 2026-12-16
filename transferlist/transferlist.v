// Module transferlist keeps a dual-pane transfer list, as used to assign roles. It draws nothing.
module transferlist

pub const default_max_items = 256 // Default Config.max_items and Config.max_target.
pub const max_items_limit = 4_096 // Highest Config.max_items.
pub const max_id_bytes = 128 // Bytes in an item id.
pub const max_label_bytes = 256 // Bytes in a label or a group.
pub const max_filter_bytes = 256 // Bytes in a filter query.

// Pane is one side of the list.
pub enum Pane {
	source
	target
}

// Config sets the limits of a list.
@[params]
pub struct Config {
pub:
	max_items  int = default_max_items // Items in both panes, 1 to max_items_limit.
	max_target int = default_max_items // Items in the target pane, 0 to max_items.
}

// ItemInput is an item to add.
pub struct ItemInput {
pub:
	id     string // Unique across both panes.
	label  string
	group  string // Empty, or a heading the application may group items under.
	pane   Pane
	locked bool // A locked item cannot be checked, moved, removed or reordered.
}

// Item is a copy of an item in the list.
pub struct Item {
pub:
	id      string
	label   string
	group   string
	pane    Pane
	locked  bool
	checked bool
}

// TransferList is the list. Construct it with new: TransferList{} fails closed, and so does
// one decoded from JSON, which skips every field.
pub struct TransferList {
mut:
	initialized   bool   @[skip]
	cfg           Config @[skip]
	source        []Item @[skip]
	target        []Item @[skip]
	source_filter string @[skip]
	target_filter string @[skip]
}

// new checks cfg and returns an empty list.
pub fn new(cfg Config) !TransferList {
	if cfg.max_items < 1 || cfg.max_items > max_items_limit {
		return error('transferlist: max_items must be 1 to ${max_items_limit}')
	}
	if cfg.max_target < 0 || cfg.max_target > cfg.max_items {
		return error('transferlist: max_target must be 0 to max_items')
	}
	return TransferList{ initialized: true, cfg: cfg }
}

// add appends an unchecked item to the end of its pane.
pub fn (mut t TransferList) add(item ItemInput) ! {
	t.ready()!
	check_id(item.id)!
	check_text(item.label, 'label', max_label_bytes, false)!
	check_text(item.group, 'group', max_label_bytes, true)!
	validate_pane(item.pane)!
	if _ := t.find(item.id) { return error('transferlist: an item with that id exists') }
	if t.total_len() >= t.cfg.max_items { return error('transferlist: the list is full') }
	t.room(item.pane, 1)!
	mut next := t.pane_items(item.pane).clone()
	next << Item{ id: item.id, label: item.label, group: item.group, pane: item.pane, locked: item.locked }
	t.set_pane(item.pane, next)
}

// remove deletes an item and returns true, or returns false when no item has the id.
pub fn (mut t TransferList) remove(id string) !bool {
	t.ready()!
	check_id(id)!
	p, i := t.index_of(id)
	if i < 0 { return false }
	if t.pane_items(p)[i].locked { return error('transferlist: the item is locked') }
	t.set_pane(p, t.pane_items(p).filter(it.id != id))
	return true
}

// set_locked locks or unlocks an item. Locking also unchecks it.
pub fn (mut t TransferList) set_locked(id string, locked bool) ! {
	p, i := t.existing(id, false)!
	mut next := t.pane_items(p).clone()
	next[i] = Item{ ...next[i], locked: locked, checked: next[i].checked && !locked }
	t.set_pane(p, next)
}

// set_filter sets the filter of a pane. Checked items stay checked while hidden.
pub fn (mut t TransferList) set_filter(pane Pane, query string) ! {
	t.ready()!
	validate_pane(pane)!
	check_text(query, 'filter', max_filter_bytes, true)!
	if pane == .source { t.source_filter = query } else { t.target_filter = query }
}

// set_checked checks or unchecks an item. It fails on a locked item either way.
pub fn (mut t TransferList) set_checked(id string, checked bool) ! {
	p, i := t.existing(id, true)!
	t.mark(p, [i], checked)
}

// toggle_checked flips the checked mark of an unlocked item and returns the new mark.
pub fn (mut t TransferList) toggle_checked(id string) !bool {
	p, i := t.existing(id, true)!
	t.mark(p, [i], !t.pane_items(p)[i].checked)
	return t.pane_items(p)[i].checked
}

// check_range checks the unlocked visible items between two visible ones, as Shift+click does.
pub fn (mut t TransferList) check_range(pane Pane, from_id string, to_id string) !int {
	t.ready()!
	validate_pane(pane)!
	check_id(from_id)!
	check_id(to_id)!
	shown := t.shown(pane)
	order := shown.map(t.pane_items(pane)[it].id)
	a, b := order.index(from_id), order.index(to_id)
	if a < 0 || b < 0 { return error('transferlist: both ends must be visible in the pane') }
	lo := if a < b { a } else { b }
	return t.mark(pane, shown[lo..a + b - lo + 1], true)
}

// check_all_visible checks every unlocked visible item of a pane.
pub fn (mut t TransferList) check_all_visible(pane Pane) !int {
	t.ready()!
	validate_pane(pane)!
	return t.mark(pane, t.shown(pane), true)
}

// clear_checked unchecks every item of a pane, hidden ones too, and returns how many.
pub fn (mut t TransferList) clear_checked(pane Pane) !int {
	t.ready()!
	validate_pane(pane)!
	return t.mark(pane, []int{len: t.pane_items(pane).len, init: index}, false)
}

// move_checked moves the visible, checked and unlocked items of from to the other pane.
pub fn (mut t TransferList) move_checked(from Pane) !int {
	return t.transfer(from, true)!
}

// move_all_visible moves the visible unlocked items of from to the other pane.
pub fn (mut t TransferList) move_all_visible(from Pane) !int {
	return t.transfer(from, false)!
}

// move_item moves one item to the end of pane to, or returns false when it is already there.
pub fn (mut t TransferList) move_item(id string, to Pane) !bool {
	p, i := t.existing(id, true)!
	validate_pane(to)!
	if p == to { return false }
	t.room(to, 1)!
	mut dest := t.pane_items(to).clone()
	dest << Item{ ...t.pane_items(p)[i], pane: to, checked: false }
	t.set_pane(p, t.pane_items(p).filter(it.id != id))
	t.set_pane(to, dest)
	return true
}

// reorder_target moves a target item to new_index, counted after it is taken out.
pub fn (mut t TransferList) reorder_target(id string, new_index int) ! {
	p, i := t.existing(id, true)!
	if p != .target { return error('transferlist: the item is not in the target pane') }
	if new_index < 0 || new_index >= t.target.len { return error('transferlist: no such index') }
	mut next := t.target.filter(it.id != id)
	next.insert(new_index, t.target[i])
	t.target = next
}

// items returns a copy of the items of a pane, in order.
pub fn (t TransferList) items(pane Pane) []Item {
	validate_pane(pane) or { return []Item{} }
	return t.pane_items(pane).clone()
}

// visible returns the items of a pane whose label, id or group contains its filter.
pub fn (t TransferList) visible(pane Pane) []Item {
	validate_pane(pane) or { return []Item{} }
	return t.shown(pane).map(t.pane_items(pane)[it])
}

// filter returns the filter of a pane.
pub fn (t TransferList) filter(pane Pane) string {
	validate_pane(pane) or { return '' }
	return if pane == .source { t.source_filter } else { t.target_filter }
}

// len returns the number of items in a pane.
pub fn (t TransferList) len(pane Pane) int {
	return t.items(pane).len
}

// total_len returns the number of items in both panes.
pub fn (t TransferList) total_len() int {
	return t.source.len + t.target.len
}

// checked_count returns the number of checked items in a pane, hidden ones too.
pub fn (t TransferList) checked_count(pane Pane) int {
	return t.items(pane).filter(it.checked).len
}

// find returns a copy of the item with id, or none.
pub fn (t TransferList) find(id string) ?Item {
	p, i := t.index_of(id)
	if i < 0 { return none }
	return t.pane_items(p)[i]
}

fn (t &TransferList) ready() ! {
	if !t.initialized { return error('transferlist: TransferList must be created with new') }
}

// validate_pane refuses values cast from numbers that name no pane.
fn validate_pane(p Pane) ! {
	if p !in [Pane.source, .target]! { return error('transferlist: unknown pane') }
}

fn (t &TransferList) pane_items(p Pane) []Item {
	return if p == .source { t.source } else { t.target }
}

// set_pane replaces a whole pane; callers pass a new array, so copies never share one.
fn (mut t TransferList) set_pane(p Pane, items []Item) {
	if p == .source { t.source = items } else { t.target = items }
}

// room refuses n more items in pane to when the target pane would pass max_target.
fn (t &TransferList) room(to Pane, n int) ! {
	if to == .target && t.target.len + n > t.cfg.max_target {
		return error('transferlist: the target pane is full')
	}
}

fn (t &TransferList) index_of(id string) (Pane, int) {
	i := t.source.map(it.id).index(id)
	if i >= 0 { return Pane.source, i }
	return Pane.target, t.target.map(it.id).index(id)
}

// existing finds an item to change, refusing a malformed or absent id and, if asked, a locked one.
fn (t &TransferList) existing(id string, unlocked bool) !(Pane, int) {
	t.ready()!
	check_id(id)!
	p, i := t.index_of(id)
	if i < 0 { return error('transferlist: no item has that id') }
	if unlocked && t.pane_items(p)[i].locked { return error('transferlist: the item is locked') }
	return p, i
}

// shown returns the indexes of the items of a pane that match its filter.
fn (t &TransferList) shown(p Pane) []int {
	q := t.filter(p).to_lower_ascii()
	items := t.pane_items(p)
	return []int{len: items.len, init: index}.filter(matches(items[it], q))
}

// matches compares lowercase ASCII only, so UTF-8 sequences in q and the item stay intact.
fn matches(item Item, q string) bool {
	return [item.label, item.id, item.group].any(it.to_lower_ascii().contains(q))
}

// mark sets the checked mark of the unlocked items at idx and returns how many changed.
fn (mut t TransferList) mark(p Pane, idx []int, checked bool) int {
	mut next := t.pane_items(p).clone()
	mut changed := 0
	for i in idx {
		if !next[i].locked && next[i].checked != checked {
			next[i] = Item{ ...next[i], checked: checked }
			changed++
		}
	}
	t.set_pane(p, next)
	return changed
}

// transfer appends the moved items to the other pane in order, or changes nothing past max_target.
fn (mut t TransferList) transfer(from Pane, only_checked bool) !int {
	t.ready()!
	validate_pane(from)!
	to := if from == .source { Pane.target } else { Pane.source }
	q := t.filter(from).to_lower_ascii()
	mut stay := []Item{}
	mut dest := t.pane_items(to).clone()
	for item in t.pane_items(from) {
		moves := !item.locked && (item.checked || !only_checked) && matches(item, q)
		if moves { dest << Item{ ...item, pane: to, checked: false } } else { stay << item }
	}
	moved := dest.len - t.pane_items(to).len
	t.room(to, moved)!
	t.set_pane(from, stay)
	t.set_pane(to, dest)
	return moved
}

// check_id accepts 1 to max_id_bytes bytes of single-line text without white space.
fn check_id(id string) ! {
	check_text(id, 'id', max_id_bytes, false)!
	for r in id.runes() {
		c := u32(r)
		if c in [u32(0x20), 0xa0, 0x1680, 0x202f, 0x205f, 0x3000]! || (c >= 0x2000 && c <= 0x200a) {
			return error('transferlist: id must not contain white space')
		}
	}
}

// check_text accepts RFC 3629 UTF-8 without controls, U+2028, U+2029 or the 12 bidi controls of
// Trojan Source. Errors never repeat the text, which may come from an untrusted caller.
fn check_text(text string, what string, limit int, empty_ok bool) ! {
	if text == '' && !empty_ok { return error('transferlist: ${what} must not be empty') }
	if text.len > limit { return error('transferlist: ${what} must not exceed ${limit} bytes') }
	mut i := 0
	for i < text.len {
		code, width := decode_at(text, i)
		if width == 0 { return error('transferlist: ${what} must be valid UTF-8') }
		if code < 0x20 || (code >= 0x7f && code <= 0x9f) || code == 0x2028 || code == 0x2029 {
			return error('transferlist: ${what} must not contain control characters or line separators')
		}
		if code in [u32(0x061c), 0x200e, 0x200f]! || (code >= 0x202a && code <= 0x202e)
			|| (code >= 0x2066 && code <= 0x2069) {
			return error('transferlist: ${what} must not contain bidi controls')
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
	if (width == 3 && code < 0x800) || (width == 4 && code < 0x10000) { return 0, 0 }
	if code > 0x10ffff || (code >= 0xd800 && code <= 0xdfff) { return 0, 0 }
	return code, width
}
