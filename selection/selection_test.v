module main

import selection

// state renders every observable field so each assertion also checks what must not change:
// mode|item count|selected ids in item order|selected count|anchor|focus.
fn state(m selection.Model) string {
	return '${m.mode()}|${m.item_count()}|${m.selected_ids().join(',')}|${m.selected_count()}|${m.anchor_id()}|${m.focus_id()}'
}

fn test_click_toggle_and_anchored_ranges_in_each_mode() {
	mut m := selection.new_model(.multi, ['a', 'b', 'c', 'd', 'e', 'f'])!
	assert state(m) == 'multi|6||0||'
	m.select_only('c')!
	assert state(m) == 'multi|6|c|1|c|c'
	assert m.is_selected('c') && !m.is_selected('a') && !m.is_selected('missing')
	// A second range pivots around the same anchor instead of growing the first one.
	m.select_range_to('e')!
	assert state(m) == 'multi|6|c,d,e|3|c|e'
	m.select_range_to('a')!
	assert state(m) == 'multi|6|a,b,c|3|c|a'
	m.toggle('e')!
	assert state(m) == 'multi|6|a,b,c,e|4|e|e'
	m.extend_range_to('f')!
	assert state(m) == 'multi|6|a,b,c,e,f|5|e|f'
	m.extend_range_to('d')!
	assert state(m) == 'multi|6|a,b,c,d,e,f|6|e|d'
	// Toggling an item off still makes it the anchor of the next range.
	m.toggle('b')!
	assert state(m) == 'multi|6|a,c,d,e,f|5|b|b'
	m.select_range_to('d')!
	assert state(m) == 'multi|6|b,c,d|3|b|d'
	m.clear()!
	assert state(m) == 'multi|6||0||d'
	// Without an anchor, a range is the target alone, which then becomes the anchor.
	m.select_range_to('b')!
	assert state(m) == 'multi|6|b|1|b|b'
	m.clear()!
	m.extend_range_to('e')!
	assert state(m) == 'multi|6|e|1|e|e'
	m.select_all()!
	assert state(m) == 'multi|6|a,b,c,d,e,f|6|e|e'

	mut empty := selection.new_model(.multi, []string{})!
	empty.select_all()!
	assert state(empty) == 'multi|0||0||'

	mut one := selection.new_model(.single, ['a', 'b', 'c'])!
	one.select_only('a')!
	assert state(one) == 'single|3|a|1|a|a'
	one.toggle('b')!
	assert state(one) == 'single|3|b|1|b|b'
	one.toggle('b')!
	assert state(one) == 'single|3||0|b|b'
	one.select_range_to('c')!
	assert state(one) == 'single|3|c|1|c|c'
	one.extend_range_to('a')!
	assert state(one) == 'single|3|a|1|a|a'
	assert one.extend_focus(1)! == 'b'
	assert state(one) == 'single|3|b|1|b|b'
	if _ := one.select_all() {
		assert false
	}
	assert state(one) == 'single|3|b|1|b|b'

	// .none moves focus through every operation and never records a selection or an anchor.
	mut off := selection.new_model(.none, ['a', 'b', 'c'])!
	off.select_only('a')!
	assert state(off) == 'none|3||0||a'
	off.toggle('b')!
	assert state(off) == 'none|3||0||b'
	off.select_range_to('c')!
	assert state(off) == 'none|3||0||c'
	off.extend_range_to('a')!
	assert state(off) == 'none|3||0||a'
	assert off.extend_focus(1)! == 'b'
	assert state(off) == 'none|3||0||b'
	if _ := off.select_all() {
		assert false
	}
	off.clear()!
	assert state(off) == 'none|3||0||b'
}

fn test_keyboard_focus_moves_and_range_extension() {
	items := ['a', 'b', 'c', 'd', 'e']
	// With nothing focused, navigation enters from the matching end of the list.
	deltas := [1, 2, 0, -1, -2]
	wants := ['a', 'b', 'a', 'e', 'd']
	for i, delta in deltas {
		mut fresh := selection.new_model(.multi, items)!
		assert fresh.move_focus(delta)! == wants[i]
		assert state(fresh) == 'multi|5||0||${wants[i]}'
	}
	mut unanchored := selection.new_model(.multi, items)!
	assert unanchored.extend_focus(1)! == 'a'
	assert state(unanchored) == 'multi|5|a|1|a|a'

	mut m := selection.new_model(.multi, items)!
	assert m.move_focus(3)! == 'c'
	// The first extension anchors at the item that had focus.
	assert m.extend_focus(1)! == 'd'
	assert state(m) == 'multi|5|c,d|2|c|d'
	assert m.extend_focus(-3)! == 'a'
	assert state(m) == 'multi|5|a,b,c|3|c|a'
	assert m.extend_focus(-1)! == 'a'
	assert state(m) == 'multi|5|a,b,c|3|c|a'
	// Plain movement leaves the selection and the anchor alone, even for extreme deltas.
	assert m.move_focus(1)! == 'b'
	assert state(m) == 'multi|5|a,b,c|3|c|b'
	assert m.move_focus(max_int)! == 'e'
	assert state(m) == 'multi|5|a,b,c|3|c|e'
	assert m.move_focus(min_int)! == 'a'
	assert m.extend_focus(max_int)! == 'e'
	assert state(m) == 'multi|5|c,d,e|3|c|e'
	followed := m.move_focus(-1)!
	m.select_only(followed)!
	assert state(m) == 'multi|5|d|1|d|d'

	mut empty := selection.new_model(.multi, []string{})!
	if _ := empty.move_focus(1) {
		assert false
	}
	if _ := empty.extend_focus(1) {
		assert false
	}
	assert state(empty) == 'multi|0||0||'
}

fn test_set_mode_transitions() {
	mut base := selection.new_model(.multi, ['a', 'b', 'c', 'd', 'e'])!
	base.select_only('b')!
	base.toggle('d')!
	base.toggle('e')!
	assert base.move_focus(-1)! == 'd'
	assert state(base) == 'multi|5|b,d,e|3|e|d'

	mut focused := base
	focused.set_mode(.single)!
	assert state(focused) == 'single|5|d|1|d|d'
	focused.set_mode(.multi)!
	assert state(focused) == 'multi|5|d|1|d|d'

	mut unfocused := base
	assert unfocused.move_focus(-1)! == 'c'
	unfocused.set_mode(.single)!
	assert state(unfocused) == 'single|5|b|1|b|c'
	unfocused.toggle('b')!
	assert state(unfocused) == 'single|5||0|b|b'
	unfocused.set_mode(.single)!
	assert state(unfocused) == 'single|5||0|b|b'

	mut off := base
	off.set_mode(.none)!
	assert state(off) == 'none|5||0||d'
	off.set_mode(.multi)!
	assert off.extend_focus(1)! == 'e'
	assert state(off) == 'multi|5|d,e|2|d|e'

	mut deselected := selection.new_model(.multi, ['a', 'b'])!
	deselected.select_only('a')!
	deselected.toggle('a')!
	assert state(deselected) == 'multi|2||0|a|a'
	deselected.set_mode(.single)!
	assert state(deselected) == 'single|2||0||a'
}

fn test_sync_items_remaps_selection_anchor_and_focus() {
	mut base := selection.new_model(.multi, ['a', 'b', 'c', 'd', 'e'])!
	base.select_only('b')!
	base.select_range_to('d')!
	assert state(base) == 'multi|5|b,c,d|3|b|d'

	// Reordering and inserting keep ids selected, and later ranges use the new order.
	mut moved := base
	moved.sync_items(['e', 'd', 'x', 'c', 'b', 'a'])!
	assert state(moved) == 'multi|6|d,c,b|3|b|d'
	moved.select_range_to('x')!
	assert state(moved) == 'multi|6|x,c,b|3|b|x'

	// A removed id loses its selection and anchor for good, even if the id comes back.
	mut dropped := base
	dropped.sync_items(['a', 'c', 'd', 'e'])!
	assert state(dropped) == 'multi|4|c,d|2||d'
	dropped.sync_items(['a', 'b', 'c', 'd', 'e'])!
	assert state(dropped) == 'multi|5|c,d|2||d'

	// Equally near survivors: the following item wins, wherever the new list puts it.
	mut tie := base
	tie.sync_items(['x', 'y', 'a', 'b', 'c', 'e'])!
	assert state(tie) == 'multi|6|b,c|2|b|e'
	mut tail := base
	tail.sync_items(['a', 'b', 'c'])!
	assert state(tail) == 'multi|3|b,c|2|b|c'
	mut nearer := base
	nearer.select_only('b')!
	nearer.sync_items(['a', 'd', 'e'])!
	assert state(nearer) == 'multi|3||0||a'

	// With no survivors, focus keeps its index, clamped to the new list.
	mut replaced := base
	replaced.sync_items(['p', 'q', 'r', 's', 't'])!
	assert state(replaced) == 'multi|5||0||s'
	replaced.sync_items(['v', 'w'])!
	assert state(replaced) == 'multi|2||0||w'
	replaced.sync_items([]string{})!
	assert state(replaced) == 'multi|0||0||'
	replaced.sync_items(['a', 'b'])!
	assert state(replaced) == 'multi|2||0||'
}

fn test_value_copies_are_isolated_for_every_mutator() {
	mut src := ['a', 'b', 'c', 'd', 'e']
	mut base := selection.new_model(.multi, src)!
	src[0] = 'z'
	base.select_only('b')!
	base.toggle('d')!
	before := 'multi|5|b,d|2|d|d'
	assert state(base) == before

	mut only := base
	only.select_only('a')!
	assert state(only) == 'multi|5|a|1|a|a'
	assert state(base) == before
	mut toggled_on := base
	toggled_on.toggle('a')!
	assert state(toggled_on) == 'multi|5|a,b,d|3|a|a'
	assert state(base) == before
	mut toggled_off := base
	toggled_off.toggle('b')!
	assert state(toggled_off) == 'multi|5|d|1|b|b'
	assert state(base) == before
	mut ranged := base
	ranged.select_range_to('e')!
	assert state(ranged) == 'multi|5|d,e|2|d|e'
	assert state(base) == before
	mut extended := base
	extended.extend_range_to('e')!
	assert state(extended) == 'multi|5|b,d,e|3|d|e'
	assert state(base) == before
	mut moved := base
	assert moved.move_focus(1)! == 'e'
	assert state(moved) == 'multi|5|b,d|2|d|e'
	assert state(base) == before
	mut stepped := base
	assert stepped.extend_focus(-1)! == 'c'
	assert state(stepped) == 'multi|5|c,d|2|d|c'
	assert state(base) == before
	mut filled := base
	filled.select_all()!
	assert state(filled) == 'multi|5|a,b,c,d,e|5|d|d'
	assert state(base) == before
	mut cleared := base
	cleared.clear()!
	assert state(cleared) == 'multi|5||0||d'
	assert state(base) == before
	mut narrowed := base
	narrowed.set_mode(.single)!
	assert state(narrowed) == 'single|5|d|1|d|d'
	assert state(base) == before
	mut synced := base
	mut incoming := ['d', 'x']
	synced.sync_items(incoming)!
	incoming[0] = 'z'
	assert state(synced) == 'multi|2|d|1|d|d'
	assert state(base) == before
	// The original still resolves ids and ranges against its own items.
	base.select_range_to('b')!
	assert state(base) == 'multi|5|b,c,d|3|d|b'

	mut ids := base.selected_ids()
	ids[0] = 'z'
	assert base.selected_ids() == ['b', 'c', 'd']
}

fn test_invalid_input_limits_and_zero_value_fail_closed() {
	mut zero := selection.Model{}
	mut refused := 0
	zero.select_only('a') or { refused++ }
	zero.toggle('a') or { refused++ }
	zero.select_range_to('a') or { refused++ }
	zero.extend_range_to('a') or { refused++ }
	zero.select_all() or { refused++ }
	zero.clear() or { refused++ }
	zero.set_mode(.multi) or { refused++ }
	zero.sync_items(['a']) or { refused++ }
	if _ := zero.move_focus(1) {
		assert false
	} else {
		assert err.msg().contains('new_model')
		refused++
	}
	if _ := zero.extend_focus(1) {
		assert false
	} else {
		assert err.msg().contains('new_model')
		refused++
	}
	assert refused == 10
	assert state(zero) == 'none|0||0||'
	assert !zero.is_selected('') && !zero.is_selected('a')

	mut m := selection.new_model(.multi, ['a', 'b', 'c'])!
	m.select_only('a')!
	m.select_range_to('b')!
	before := 'multi|3|a,b|2|a|b'
	refused = 0
	for id in ['', 'secret'] {
		m.select_only(id) or {
			assert !err.msg().contains('secret')
			refused++
		}
		m.toggle(id) or { refused++ }
		m.select_range_to(id) or { refused++ }
		m.extend_range_to(id) or { refused++ }
		assert state(m) == before
	}
	assert refused == 8

	// All 25 Unicode White_Space code points, then controls and malformed UTF-8.
	mut bad := []string{}
	for cp in [0x20, 0x85, 0xa0, 0x1680, 0x2028, 0x2029, 0x202f, 0x205f, 0x3000] {
		bad << 'id' + rune(cp).str() + 'end'
	}
	for cp in 0x09 .. 0x0e {
		bad << 'id' + rune(cp).str() + 'end'
	}
	for cp in 0x2000 .. 0x200b {
		bad << 'id' + rune(cp).str() + 'end'
	}
	assert bad.len == 25
	for raw in [
		[u8(0x00)],
		[u8(0x1f)],
		[u8(0x7f)],
		[u8(0xc2), 0x80],
		[u8(0xc2), 0x9f],
		[u8(0x80)],
		[u8(0xc0), 0xaf],
		[u8(0xc3), 0x28],
		[u8(0xe0), 0x80, 0x80],
		[u8(0xe2), 0x82, 0x28],
		[u8(0xed), 0xa0, 0x80],
		[u8(0xf0), 0x80, 0x80, 0x80],
		[u8(0xf4), 0x90, 0x80, 0x80],
		[u8(0xf5), 0x80, 0x80, 0x80],
	] {
		bad << 'id' + raw.bytestr() + 'end'
	}
	// Sequences cut off by the end of the string.
	for raw in [[u8(0xc2)], [u8(0xe2), 0x82], [u8(0xf0), 0x9f, 0x98]] {
		bad << 'id' + raw.bytestr()
	}
	bad << ''
	for id in bad {
		if _ := selection.new_model(.multi, ['ok', id]) {
			assert false, 'accepted ${id.bytes().hex()}'
		} else {
			assert err.msg().contains('valid UTF-8') && (id == '' || !err.msg().contains(id))
		}
		if _ := m.sync_items(['b', id]) {
			assert false, 'accepted ${id.bytes().hex()}'
		}
		assert state(m) == before
	}
	if _ := selection.new_model(.multi, ['secret', 'b', 'secret']) {
		assert false
	} else {
		assert err.msg().contains('unique') && !err.msg().contains('secret')
	}
	if _ := m.sync_items(['b', 'c', 'b']) {
		assert false
	}
	assert state(m) == before

	// Neighbors of the rejected ranges stay valid.
	mut good := ['!', '~', 'src/main.v']
	for cp in [0xa1, 0x7ff, 0x800, 0x167f, 0x1681, 0x200b, 0x2027, 0x202a, 0x3001, 0xd7ff, 0xe000,
		0x10000, 0x10ffff] {
		good << 'id' + rune(cp).str()
	}
	mut unicode := selection.new_model(.multi, good)!
	unicode.select_all()!
	assert unicode.selected_ids() == good

	mut many := []string{cap: selection.max_items + 1}
	for i in 0 .. selection.max_items {
		many << 'i${i}'
	}
	mut full := selection.new_model(.multi, many)!
	full.select_only('i0')!
	full.select_range_to('i${selection.max_items - 1}')!
	assert full.item_count() == 65536 && full.selected_count() == 65536
	m.sync_items(many)!
	assert m.item_count() == 65536
	many << 'extra'
	if _ := selection.new_model(.multi, many) {
		assert false
	}
	if _ := full.sync_items(many) {
		assert false
	}
	assert full.item_count() == 65536 && full.selected_count() == 65536
	assert full.anchor_id() == 'i0' && full.focus_id() == 'i65535'
}
