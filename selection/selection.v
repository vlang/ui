// Module selection provides a deterministic multi-item selection model (single, multi, anchored
// ranges, and keyboard focus) over an ordered list of item ids, with zero imports and zero
// global mutable state.
module selection

// max_items bounds how many items one Model accepts.
pub const max_items = 65536

// Mode controls how many items may be selected at once.
pub enum Mode {
	none   // Focus moves, but the selection and the anchor stay empty.
	single // At most one item is selected.
	multi  // Any number of items, including anchored ranges.
}

// Model tracks the selected ids, range anchor, and focused item of an ordered item list.
// Value copies are isolated: mutators replace the stored maps and slices and never write to
// them in place. Zero-value Model{} fails closed on every mutator; construct with new_model.
pub struct Model {
	initialized bool
mut:
	select_mode Mode
	items       []string
	index_by_id map[string]int
	selected    map[string]bool
	anchor      string
	focus       string
}

// new_model creates a Model over items in display order, with nothing selected or focused.
// Ids must be unique, non-empty, valid UTF-8 without Unicode White_Space or control characters.
pub fn new_model(mode Mode, items []string) !Model {
	index := index_items(items)!
	return Model{
		initialized: true
		select_mode: mode
		items:       items.clone()
		index_by_id: index
	}
}

// mode returns the current selection mode (.none for a zero-value Model).
pub fn (m &Model) mode() Mode {
	return m.select_mode
}

// item_count returns the number of items in the model.
pub fn (m &Model) item_count() int {
	return m.items.len
}

// is_selected reports whether id is selected; unknown ids are never selected.
pub fn (m &Model) is_selected(id string) bool {
	return id in m.selected
}

// selected_ids returns a new array of the selected ids in current item order.
pub fn (m &Model) selected_ids() []string {
	return m.items.filter(it in m.selected)
}

// selected_count returns the number of selected items.
pub fn (m &Model) selected_count() int {
	return m.selected.len
}

// anchor_id returns the item where ranges start, or '' when no anchor is set.
pub fn (m &Model) anchor_id() string {
	return m.anchor
}

// focus_id returns the item with keyboard focus, or '' when nothing is focused.
pub fn (m &Model) focus_id() string {
	return m.focus
}

// select_only selects id alone and makes it the anchor and focus (a plain click).
// Under .none it only moves focus.
pub fn (mut m Model) select_only(id string) ! {
	m.check_id(id)!
	m.select_span(id, id, false)
}

// toggle flips id and makes it the anchor and focus (Cmd/Ctrl+click). Under .single, turning an
// item on replaces the previous one. Under .none it only moves focus.
pub fn (mut m Model) toggle(id string) ! {
	m.check_id(id)!
	if id !in m.selected {
		m.select_span(id, id, true)
		return
	}
	mut next := m.selected.clone()
	next.delete(id)
	m.selected = next
	m.anchor = id
	m.focus = id
}

// select_range_to replaces the selection with the inclusive range from the anchor to id and
// focuses id (Shift+click). The anchor stays put, or becomes id when none is set. Under .single
// it selects id alone; under .none it only moves focus.
pub fn (mut m Model) select_range_to(id string) ! {
	m.check_id(id)!
	m.select_span(m.anchor, id, false)
}

// extend_range_to adds the inclusive range from the anchor to id to the selection and focuses id
// (Shift+Cmd/Ctrl+click). Anchor, .single, and .none rules match select_range_to.
pub fn (mut m Model) extend_range_to(id string) ! {
	m.check_id(id)!
	m.select_span(m.anchor, id, true)
}

// move_focus moves focus by delta items, clamped to the list ends, and returns the focused id.
// It never changes the selection or the anchor; pass the result to select_only when selection
// should follow focus. With nothing focused, a negative delta counts back from the end of the
// list, and any other delta counts from the start, so 1 and -1 land on the first and last items.
pub fn (mut m Model) move_focus(delta int) !string {
	id := m.focus_target(delta)!
	m.focus = id
	return id
}

// extend_focus moves focus like move_focus and then selects like select_range_to (Shift+Arrow).
// When no anchor is set, the range starts at the previously focused item.
pub fn (mut m Model) extend_focus(delta int) !string {
	id := m.focus_target(delta)!
	start := if m.anchor == '' { m.focus } else { m.anchor }
	m.select_span(start, id, false)
	return id
}

// select_all selects every item, leaving the anchor and focus unchanged. It requires .multi and
// returns an error under .single and .none.
pub fn (mut m Model) select_all() ! {
	m.check_init()!
	if m.select_mode != .multi {
		return error('selection: select_all requires multi mode')
	}
	mut next := map[string]bool{}
	for id in m.items {
		next[id] = true
	}
	m.selected = next
}

// clear empties the selection and the anchor, leaving focus unchanged.
pub fn (mut m Model) clear() ! {
	m.check_init()!
	m.selected = map[string]bool{}
	m.anchor = ''
}

// set_mode changes the selection mode, leaving focus unchanged. Entering .single keeps the
// focused item if it is selected, else the first selected item, and makes it the anchor (cleared
// when nothing was selected). Entering .none clears the selection and the anchor. Entering .multi
// keeps both, and setting the current mode changes nothing.
pub fn (mut m Model) set_mode(mode Mode) ! {
	m.check_init()!
	if mode == m.select_mode {
		return
	}
	m.select_mode = mode
	if mode == .multi {
		return
	}
	mut keep := ''
	if mode == .single {
		ids := m.selected_ids()
		if m.focus in m.selected {
			keep = m.focus
		} else if ids.len > 0 {
			keep = ids[0]
		}
	}
	mut next := map[string]bool{}
	if keep != '' {
		next[keep] = true
	}
	m.selected = next
	m.anchor = keep
}

// sync_items replaces the item list after an insert, removal, reorder, or reload. Selected ids
// that are still present stay selected, and a removed anchor is cleared. If the focused item was
// removed, focus moves to the surviving item that was nearest to it in the old order (the
// following one on a tie). If no old item survives, focus moves to the new item at the old focus
// index, clamped to the list end, or to '' when the new list is empty.
pub fn (mut m Model) sync_items(new_items []string) ! {
	m.check_init()!
	index := index_items(new_items)!
	mut kept := map[string]bool{}
	for id in new_items {
		if id in m.selected {
			kept[id] = true
		}
	}
	m.focus = m.focus_after_sync(new_items, index)
	if m.anchor !in index {
		m.anchor = ''
	}
	m.selected = kept
	m.items = new_items.clone()
	m.index_by_id = index
}

// select_span focuses id and, unless the mode is .none, selects from start to id. Only .multi
// has ranges, so in .single, or with no start, the span is id alone.
fn (mut m Model) select_span(start string, id string, additive bool) {
	m.focus = id
	if m.select_mode == .none {
		return
	}
	multi := m.select_mode == .multi
	from := if multi && start != '' { start } else { id }
	mut next := map[string]bool{}
	if multi && additive {
		next = m.selected.clone()
	}
	a := m.index_by_id[from]
	b := m.index_by_id[id]
	lo := int_min(a, b)
	hi := int_max(a, b)
	for i in lo .. hi + 1 {
		next[m.items[i]] = true
	}
	m.selected = next
	m.anchor = from
}

fn (m &Model) focus_target(delta int) !string {
	m.check_init()!
	n := m.items.len
	if n == 0 {
		return error('selection: cannot move focus without items')
	}
	mut at := -1
	if m.focus != '' {
		at = m.index_by_id[m.focus]
	} else if delta < 0 {
		at = n
	}
	// Bounding delta first keeps extreme steps from overflowing int.
	step := int_max(-n, int_min(n, delta))
	return m.items[int_max(0, int_min(n - 1, at + step))]
}

fn (m &Model) focus_after_sync(new_items []string, index map[string]int) string {
	if m.focus == '' || m.focus in index {
		return m.focus
	}
	if new_items.len == 0 {
		return ''
	}
	at := m.index_by_id[m.focus]
	for d in 1 .. m.items.len {
		if at + d < m.items.len && m.items[at + d] in index {
			return m.items[at + d]
		}
		if at - d >= 0 && m.items[at - d] in index {
			return m.items[at - d]
		}
	}
	return new_items[int_min(at, new_items.len - 1)]
}

fn (m &Model) check_init() ! {
	if !m.initialized {
		return error('selection: model must be created with new_model')
	}
}

fn (m &Model) check_id(id string) ! {
	m.check_init()!
	if id !in m.index_by_id {
		return error('selection: unknown item id')
	}
}

// index_items validates items and maps each id to its position. Errors never include the
// rejected id, which may be untrusted.
fn index_items(items []string) !map[string]int {
	if items.len > max_items {
		return error('selection: item count exceeds maximum of ${max_items}')
	}
	mut index := map[string]int{}
	for i, id in items {
		if id == '' || !utf8_no_ws_ctrl(id) {
			return error('selection: item ids must be non-empty valid UTF-8 without whitespace or controls')
		}
		if id in index {
			return error('selection: item ids must be unique')
		}
		index[id] = i
	}
	return index
}

fn utf8_no_ws_ctrl(s string) bool {
	mut i := 0
	for i < s.len {
		c := s[i]
		if c <= 0x20 || c == 0x7f {
			return false
		}
		n := if c < 0x80 { 0 } else { utf8_char_len(c) - 1 }
		b := if n > 0 && s.len - i > 1 { s[i + 1] } else { u8(0x80) }
		// RFC 3629: no stray continuations, overlongs, surrogates, or values past U+10FFFF.
		if (c >= 0x80 && c < 0xc2) || c > 0xf4 || n >= s.len - i || (c == 0xe0 && b < 0xa0)
			|| (c == 0xed && b > 0x9f) || (c == 0xf0 && b < 0x90) || (c == 0xf4 && b > 0x8f)
			|| ((n >= 1 && (b & 0xc0) != 0x80) || (n >= 2 && (s[i + 2] & 0xc0) != 0x80) || (n >= 3 && (s[i + 3] & 0xc0) != 0x80)) {
			return false
		}
		// U+0080..U+009F are the C1 controls, and U+00A0 is the no-break space.
		if c == 0xc2 && b <= 0xa0 {
			return false
		}
		if n == 2 && is_unicode_ws3(c, b, s[i + 2]) {
			return false
		}
		i += n + 1
	}
	return true
}

// is_unicode_ws3 reports whether a three-byte sequence is a Unicode White_Space code point.
fn is_unicode_ws3(c u8, b u8, b2 u8) bool {
	return (c == 0xe1 && b == 0x9a && b2 == 0x80) || (c == 0xe2 && b == 0x81 && b2 == 0x9f)
		|| (c == 0xe3 && b == 0x80 && b2 == 0x80)
		|| (c == 0xe2 && b == 0x80 && ((b2 >= 0x80 && b2 <= 0x8a) || b2 in [u8(0xa8), 0xa9, 0xaf]))
}
