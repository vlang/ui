module navstack

pub const max_tabs_limit = 32
pub const max_depth_limit = 128
pub const default_max_depth = 64
pub const max_modals_limit = 16
pub const default_max_modals = 8
pub const max_id_bytes = 64
pub const max_route_bytes = 256

pub struct Options {
pub:
	max_depth  int = default_max_depth
	max_modals int = default_max_modals
}

pub struct TabSpec {
pub:
	id         string
	root_route string
}

// Entry identifies one stack element by a sequence number unique within its Nav.
pub struct Entry {
pub:
	route string
	seq   u64
}

// Snapshot is a cheap summary for rendering a back button or a title bar.
pub struct Snapshot {
pub:
	active_tab    string
	current_route string
	tab_depth     int
	modal_depth   int
	can_pop       bool
}

// Nav keeps its fields private and skips them in JSON so only new() initializes it.
// Mutators build fresh slices to keep copies isolated.
// Readers borrow the state so callers can continue to use it in ownership mode.
pub struct Nav {
mut:
	initialized bool      @[skip]
	max_depth   int       @[skip]
	max_modals  int       @[skip]
	ids         []string  @[skip]
	stacks      [][]Entry @[skip]
	active      int       @[skip]
	mods        []Entry   @[skip]
	next_seq    u64       @[skip]
}

// new checks the count, both options, then each tab in turn, and returns no Nav on a failure.
pub fn new(tabs []TabSpec, opts Options) !Nav {
	count := tabs.len
	if count < 1 || count > max_tabs_limit {
		return error('navstack: tab count out of range')
	}
	if opts.max_depth < 1 || opts.max_depth > max_depth_limit {
		return error('navstack: max_depth out of range')
	}
	if opts.max_modals < 1 || opts.max_modals > max_modals_limit {
		return error('navstack: max_modals out of range')
	}
	mut ids := []string{cap: count}
	mut stacks := [][]Entry{cap: count}
	for i in 0 .. count {
		id := tabs[i].id
		if !valid_text(id, max_id_bytes) {
			return error('navstack: invalid tab id')
		}
		for j in 0 .. i {
			if ids[j] == id {
				return error('navstack: duplicate tab id')
			}
		}
		if !valid_text(tabs[i].root_route, max_route_bytes) {
			return error('navstack: invalid route')
		}
		ids << id
		stacks << [Entry{tabs[i].root_route, u64(i + 1)}]
	}
	return Nav{true, opts.max_depth, opts.max_modals, ids, stacks, 0, []Entry{}, u64(count)}
}

// tab_ids returns the tab ids in declaration order as a fresh slice.
pub fn (n &Nav) tab_ids() []string {
	return n.ids.clone()
}

// active_tab returns the active tab id, or '' for an uninitialized Nav.
pub fn (n &Nav) active_tab() string {
	if !n.initialized {
		return ''
	}
	return n.ids[n.active]
}

// stack returns a copy of one tab's history, root first.
pub fn (n &Nav) stack(tab_id string) ![]Entry {
	idx := n.find(tab_id)!
	return n.stacks[idx].clone()
}

// modals returns a copy of the shared modal stack, bottom first.
pub fn (n &Nav) modals() []Entry {
	return n.mods.clone()
}

// snapshot reports the top modal as visible while it covers the active tab.
pub fn (n &Nav) snapshot() !Snapshot {
	n.ready()!
	cur := n.stacks[n.active]
	mut route := cur[cur.len - 1].route
	if n.mods.len > 0 {
		route = n.mods[n.mods.len - 1].route
	}
	return Snapshot{n.ids[n.active], route, cur.len, n.mods.len, n.mods.len > 0 || cur.len > 1}
}

// switch_tab changes the active tab and reports whether it changed. Open
// modals stay open because they belong to the whole app.
pub fn (mut n Nav) switch_tab(tab_id string) !bool {
	idx := n.find(tab_id)!
	changed := idx != n.active
	n.active = idx
	return changed
}

// push appends a route to the active tab.
pub fn (mut n Nav) push(route string) !Entry {
	n.ready()!
	check_route(route)!
	cur := n.stacks[n.active]
	if cur.len >= n.max_depth {
		return error('navstack: tab stack is full')
	}
	e := n.mint(route)!
	n.set_stack(fit(cur, cur.len, [e]))
	return e
}

// replace swaps the top entry of the active tab for a new one.
pub fn (mut n Nav) replace(route string) !Entry {
	n.ready()!
	check_route(route)!
	cur := n.stacks[n.active]
	e := n.mint(route)!
	n.set_stack(fit(cur, cur.len - 1, [e]))
	return e
}

// pop removes and returns the top entry of the active tab. The root stays.
pub fn (mut n Nav) pop() !Entry {
	n.ready()!
	cur := n.stacks[n.active]
	if cur.len < 2 {
		return error('navstack: already at root')
	}
	n.set_stack(fit(cur, cur.len - 1, []Entry{}))
	return cur[cur.len - 1]
}

// pop_to_root drops everything above the active tab's root and returns how
// many entries were dropped, including zero when already at the root.
pub fn (mut n Nav) pop_to_root() !int {
	n.ready()!
	cur := n.stacks[n.active]
	n.set_stack(fit(cur, 1, []Entry{}))
	return cur.len - 1
}

// push_modal opens a modal on the shared overlay stack.
pub fn (mut n Nav) push_modal(route string) !Entry {
	n.ready()!
	check_route(route)!
	if n.mods.len >= n.max_modals {
		return error('navstack: modal stack is full')
	}
	e := n.mint(route)!
	n.mods = fit(n.mods, n.mods.len, [e])
	return e
}

// pop_modal closes the top modal and returns it.
pub fn (mut n Nav) pop_modal() !Entry {
	n.ready()!
	top := n.mods.len - 1
	if top < 0 {
		return error('navstack: no modal is open')
	}
	e := n.mods[top]
	n.mods = fit(n.mods, top, []Entry{})
	return e
}

// clear_modals closes every modal and returns how many were open.
pub fn (mut n Nav) clear_modals() !int {
	n.ready()!
	count := n.mods.len
	n.mods = []Entry{}
	return count
}

// back closes only the top modal while one is open, so the tab history under it stays.
pub fn (mut n Nav) back() !Entry {
	n.ready()!
	if n.mods.len > 0 {
		return n.pop_modal()
	}
	if n.stacks[n.active].len > 1 {
		return n.pop()
	}
	return error('navstack: nothing to pop')
}

fn (n &Nav) ready() ! {
	if !n.initialized {
		return error('navstack: not initialized')
	}
}

// find validates ids before lookup to distinguish malformed and unknown ids.
fn (n &Nav) find(tab_id string) !int {
	n.ready()!
	if !valid_text(tab_id, max_id_bytes) {
		return error('navstack: invalid tab id')
	}
	count := n.ids.len
	for i in 0 .. count {
		if n.ids[i] == tab_id {
			return i
		}
	}
	return error('navstack: unknown tab')
}

// mint fails before changing anything, so a refusal leaves no trace.
fn (mut n Nav) mint(route string) !Entry {
	if n.next_seq == max_u64 {
		return error('navstack: sequence exhausted')
	}
	n.next_seq++
	return Entry{route, n.next_seq}
}

// set_stack rebuilds the outer slice because copies still share the old slice.
fn (mut n Nav) set_stack(entries []Entry) {
	count := n.stacks.len
	mut out := [][]Entry{cap: count}
	for i in 0 .. count {
		if i == n.active {
			out << entries
		} else {
			out << n.stacks[i]
		}
	}
	n.stacks = out
}

// fit copies the first count entries of src, then tail, into new storage of
// exactly that length, so no stored slice holds spare capacity.
fn fit(src []Entry, count int, tail []Entry) []Entry {
	mut out := []Entry{cap: count + tail.len}
	for i in 0 .. count {
		out << src[i]
	}
	out << tail
	return out
}

fn check_route(route string) ! {
	if !valid_text(route, max_route_bytes) {
		return error('navstack: invalid route')
	}
}

// valid_text accepts strict RFC 3629 UTF-8 with no control, White_Space or
// bidirectional control code point; zero-width characters are still accepted.
fn valid_text(s string, max_bytes int) bool {
	size := s.len
	if size == 0 || size > max_bytes {
		return false
	}
	mut i := 0
	for i < size {
		cp, width := decode_rune(s, i, size)
		if width == 0 || forbidden(cp) {
			return false
		}
		i += width
	}
	return true
}

// decode_rune uses width 0 to signal an invalid code point at s[i].
fn decode_rune(s string, i int, size int) (int, int) {
	lead := int(s[i])
	if lead < 0x80 {
		return lead, 1
	}
	if lead < 0xC0 || lead >= 0xF8 {
		return 0, 0
	}
	mut width := 2
	mut cp := lead & 0x1F
	mut least := 0x80
	if lead >= 0xF0 {
		width = 4
		cp = lead & 0x07
		least = 0x10000
	} else if lead >= 0xE0 {
		width = 3
		cp = lead & 0x0F
		least = 0x800
	}
	if i + width > size {
		return 0, 0
	}
	for k in 1 .. width {
		next := int(s[i + k])
		if next & 0xC0 != 0x80 {
			return 0, 0
		}
		cp = cp * 64 + (next & 0x3F)
	}
	// These bounds reject overlong forms, surrogates, and values above U+10FFFF.
	if cp < least || cp > 0x10FFFF || (cp >= 0xD800 && cp <= 0xDFFF) {
		return 0, 0
	}
	return cp, width
}

// forbidden covers C0, space, DEL, C1 and U+00A0 (eight of the 25 White_Space points are
// among them), the other 17 White_Space points, and the 12 bidi controls.
fn forbidden(cp int) bool {
	return cp <= 0x20 || (cp >= 0x7F && cp <= 0xA0) || cp == 0x1680
		|| (cp >= 0x2000 && cp <= 0x200A) || cp == 0x2028 || cp == 0x2029 || cp == 0x202F
		|| cp == 0x205F || cp == 0x3000 || cp == 0x061C || cp == 0x200E || cp == 0x200F || (cp >= 0x202A && cp <= 0x202E)
		|| (cp >= 0x2066 && cp <= 0x2069)
}
