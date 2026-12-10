module transferlist

import x.json2

const not_ready = 'transferlist: TransferList must be created with new'
const unknown_pane = 'transferlist: unknown pane'
const locked_item = 'transferlist: the item is locked'
const absent = 'transferlist: no item has that id'
const duplicate = 'transferlist: an item with that id exists'
const list_full = 'transferlist: the list is full'
const target_full = 'transferlist: the target pane is full'
const not_visible = 'transferlist: both ends must be visible in the pane'
const not_target = 'transferlist: the item is not in the target pane'
const no_index = 'transferlist: no such index'
const id_space = 'transferlist: id must not contain white space'
const secret = 'TOP-SECRET'
const all_spaces = [0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x20, 0x85, 0xa0, 0x1680, 0x2000, 0x2001, 0x2002,
	0x2003, 0x2004, 0x2005, 0x2006, 0x2007, 0x2008, 0x2009, 0x200a, 0x2028, 0x2029, 0x202f, 0x205f,
	0x3000]!
const all_bidi = [0x061c, 0x200e, 0x200f, 0x202a, 0x202b, 0x202c, 0x202d, 0x202e, 0x2066, 0x2067,
	0x2068, 0x2069]!
const neighbors = [0x21, 0x7e, 0xa1, 0x061b, 0x061d, 0x7ff, 0x800, 0x167f, 0x1681, 0x1fff, 0x200b,
	0x200d, 0x2010, 0x2027, 0x2030, 0x205e, 0x2060, 0x2065, 0x206a, 0x2fff, 0x3001, 0xd7ff, 0xe000,
	0xfffd, 0x10000, 0x10ffff]!

// Call names one changing call, so a test can run the same call on many lists.
struct Call {
	op    string
	id    string
	id2   string
	pane  Pane
	flag  bool
	at    int
	text  string
	input ItemInput
}

fn msg(what string, rest string) string {
	return 'transferlist: ${what} ${rest}'
}

fn mk(cfg Config) TransferList {
	return new(cfg) or { panic(err) }
}

fn snap(t TransferList) string {
	return '${t.initialized}|${t.cfg}|${t.source}|${t.target}|${t.source_filter}|${t.target_filter}'
}

fn ids(t TransferList, pane Pane) []string {
	return t.items(pane).map(it.id)
}

fn checked_ids(t TransferList, pane Pane) []string {
	return t.items(pane).filter(it.checked).map(it.id)
}

fn shown_ids(t TransferList, pane Pane) []string {
	return t.visible(pane).map(it.id)
}

fn bad_pane(n int) Pane {
	raw := [n]
	return unsafe { Pane(raw[0]) }
}

// sample has a, b, c (locked) and d in the source pane and x and y (locked) in the target.
fn sample(cfg Config) TransferList {
	mut t := mk(cfg)
	for input in [
		ItemInput{
			id:    'a'
			label: 'Alpha'
			group: 'Staff'
		},
		ItemInput{
			id:    'b'
			label: 'Beta'
			group: 'Guests'
		},
		ItemInput{
			id:     'c'
			label:  'Gamma'
			group:  'Staff'
			locked: true
		},
		ItemInput{
			id:    'd'
			label: 'Delta'
		},
		ItemInput{
			id:    'x'
			label: 'Ex'
			group: 'Staff'
			pane:  .target
		},
		ItemInput{
			id:     'y'
			label:  'Why'
			group:  'Guests'
			pane:   .target
			locked: true
		},
	] {
		t.add(input) or { panic(err) }
	}
	return t
}

// run performs one changing call and returns its result as text.
fn run(mut t TransferList, c Call) !string {
	match c.op {
		'add' { t.add(c.input)! }
		'remove' { return t.remove(c.id)!.str() }
		'lock' { t.set_locked(c.id, c.flag)! }
		'filter' { t.set_filter(c.pane, c.text)! }
		'check' { t.set_checked(c.id, c.flag)! }
		'toggle' { return t.toggle_checked(c.id)!.str() }
		'range' { return t.check_range(c.pane, c.id, c.id2)!.str() }
		'check_all' { return t.check_all_visible(c.pane)!.str() }
		'clear' { return t.clear_checked(c.pane)!.str() }
		'move_checked' { return t.move_checked(c.pane)!.str() }
		'move_all' { return t.move_all_visible(c.pane)!.str() }
		'move_item' { return t.move_item(c.id, c.pane)!.str() }
		'reorder' { t.reorder_target(c.id, c.at)! }
		else { panic('unknown op') }
	}
	return 'ok'
}

// fails runs a call that must fail, checks that it changed nothing and did not repeat the
// secret marker, and returns the error.
fn fails(mut t TransferList, c Call) string {
	before := snap(t)
	if got := run(mut t, c) {
		assert false, '${c.op} should fail but returned ${got}'
		return ''
	} else {
		assert snap(t) == before, c.op
		assert !err.msg().contains(secret), c.op
		return err.msg()
	}
}

fn fails_with(mut t TransferList, c Call, want string) {
	got := fails(mut t, c)
	assert got == want, c.op
}

fn want_int(got int, want int) {
	assert got == want
}

fn want_bool(got bool, want bool) {
	assert got == want
}

fn get(t TransferList, id string) Item {
	return t.find(id) or { panic('no item ${id}') }
}

fn works(mut t TransferList, c Call) string {
	return run(mut t, c) or { panic('${c.op}: ${err}') }
}

fn add_call(id string, pane Pane) Call {
	return Call{
		op:    'add'
		input: ItemInput{
			id:    id
			label: 'Label ' + id
			pane:  pane
		}
	}
}

// every_call lists each of the 13 changing calls once.
fn every_call(id string, pane Pane) []Call {
	return [add_call(id, pane), Call{
		op: 'remove'
		id: id
	}, Call{
		op:   'lock'
		id:   id
		flag: true
	}, Call{
		op:   'filter'
		pane: pane
		text: 'q'
	}, Call{
		op:   'check'
		id:   id
		flag: true
	}, Call{
		op: 'toggle'
		id: id
	}, Call{
		op:   'range'
		pane: pane
		id:   id
		id2:  id
	}, Call{
		op:   'check_all'
		pane: pane
	}, Call{
		op:   'clear'
		pane: pane
	}, Call{
		op:   'move_checked'
		pane: pane
	}, Call{
		op:   'move_all'
		pane: pane
	}, Call{
		op:   'move_item'
		id:   id
		pane: pane
	}, Call{
		op: 'reorder'
		id: id
		at: 0
	}]
}

// id_calls lists the calls that take an id, with that id in each id position.
fn id_calls(id string) []Call {
	return [add_call(id, .source), Call{
		op: 'remove'
		id: id
	}, Call{
		op: 'lock'
		id: id
	}, Call{
		op: 'check'
		id: id
	}, Call{
		op: 'toggle'
		id: id
	}, Call{
		op:  'range'
		id:  id
		id2: 'a'
	}, Call{
		op:  'range'
		id:  'a'
		id2: id
	}, Call{
		op:   'move_item'
		id:   id
		pane: .target
	}, Call{
		op: 'reorder'
		id: id
	}]
}

// text_calls puts text in the label, the group and the source filter.
fn text_calls(text string) []Call {
	return [Call{
		op:    'add'
		input: ItemInput{
			id:    'new'
			label: text
		}
	}, Call{
		op:    'add'
		input: ItemInput{
			id:    'new'
			label: 'L'
			group: text
		}
	}, Call{
		op:   'filter'
		pane: .source
		text: text
	}]
}

fn check_unusable(mut t TransferList) {
	assert !t.initialized
	for c in every_call('a', .source) {
		fails_with(mut t, c, not_ready)
	}
	assert t.items(.source).len == 0 && t.items(.target).len == 0
	assert t.visible(.source).len == 0 && t.visible(.target).len == 0
	assert t.filter(.source) == '' && t.filter(.target) == ''
	assert t.len(.source) == 0 && t.len(.target) == 0 && t.total_len() == 0
	assert t.checked_count(.source) == 0 && t.checked_count(.target) == 0
	if _ := t.find('a') {
		assert false
	}
}

fn test_readme_example() {
	mut roles := new(max_target: 2)!
	roles.add(id: 'admin', label: 'Administrator', group: 'Staff', pane: .target, locked: true)!
	roles.add(id: 'editor', label: 'Editor', group: 'Staff')!
	roles.add(id: 'viewer', label: 'Viewer', group: 'Guests')!
	roles.set_filter(.source, 'STAFF')!
	checked := roles.check_all_visible(.source)!
	moved := roles.move_checked(.source)!
	assert checked == 1 && moved == 1 && roles.items(.target).map(it.id) == ['admin', 'editor']
	if _ := roles.move_item('viewer', .target) {
		panic('the target pane holds at most 2 items')
	}
}

fn test_new_checks_the_limits() {
	t := new()!
	assert t.initialized && t.cfg.max_items == 256 && t.cfg.max_target == 256
	assert default_max_items == 256 && max_items_limit == 4096
	assert max_id_bytes == 128 && max_label_bytes == 256 && max_filter_bytes == 256
	assert t.total_len() == 0 && t.filter(.source) == '' && t.visible(.target).len == 0
	for cfg in [Config{
		max_items: 0
	}, Config{
		max_items: -1
	}, Config{
		max_items:  max_items_limit + 1
		max_target: 0
	}] {
		if _ := new(cfg) {
			assert false
		} else {
			assert err.msg() == 'transferlist: max_items must be 1 to 4096'
		}
	}
	for cfg in [Config{
		max_items:  10
		max_target: -1
	}, Config{
		max_items:  10
		max_target: 11
	}, Config{
		max_items: 10
	}] {
		if _ := new(cfg) {
			assert false
		} else {
			assert err.msg() == 'transferlist: max_target must be 0 to max_items'
		}
	}
	one := new(max_items: 1, max_target: 0)!
	assert one.cfg.max_items == 1 && one.cfg.max_target == 0
	top := new(max_items: max_items_limit, max_target: max_items_limit)!
	assert top.cfg.max_items == 4096 && top.cfg.max_target == 4096
	same := new(max_items: 7, max_target: 7)!
	assert same.cfg.max_target == 7
}

fn test_zero_value_fails_closed() {
	mut zero := TransferList{}
	check_unusable(mut zero)
}

fn test_json_decoding_cannot_fill_in_a_list() {
	items := '"source":[{"id":"a","label":"A","checked":true}],"target":[{"id":"x","label":"X"}]'
	rest := '"source_filter":"a","target_filter":"x","cfg":{"max_items":1,"max_target":1}'
	mut decoded := json2.decode[TransferList]('{"initialized":true,${items},${rest}}')!
	assert decoded.source.len == 0 && decoded.target.len == 0
	assert decoded.source_filter == '' && decoded.target_filter == ''
	check_unusable(mut decoded)
}

fn test_unnamed_pane_values_fail() {
	for n in [2, 42, -1] {
		p := bad_pane(n)
		mut t := sample()
		for c in [add_call('new', p), Call{
			op:   'filter'
			pane: p
		}, Call{
			op:   'range'
			pane: p
			id:   'a'
			id2:  'b'
		}, Call{
			op:   'check_all'
			pane: p
		}, Call{
			op:   'clear'
			pane: p
		}, Call{
			op:   'move_checked'
			pane: p
		}, Call{
			op:   'move_all'
			pane: p
		}, Call{
			op:   'move_item'
			id:   'a'
			pane: p
		}] {
			fails_with(mut t, c, unknown_pane)
		}
		assert t.items(p).len == 0 && t.visible(p).len == 0 && t.filter(p) == ''
		assert t.len(p) == 0 && t.checked_count(p) == 0 && t.total_len() == 6
	}
}

fn bad_utf8() []string {
	raw := [[u8(0xc2)], [u8(0xe2), 0x82], [u8(0xf0), 0x9f, 0x98], [u8(0x80)], [u8(0xbf)],
		[u8(0xc0), 0xaf], [u8(0xc1), 0xbf], [u8(0xe0), 0x80, 0xaf], [u8(0xe0), 0x9f, 0xbf],
		[u8(0xf0), 0x80, 0x80, 0xaf], [u8(0xf0), 0x8f, 0xbf, 0xbf], [u8(0xed), 0xa0, 0x80],
		[u8(0xed), 0xbf, 0xbf], [u8(0xf4), 0x90, 0x80, 0x80], [u8(0xf5), 0x80, 0x80, 0x80], [u8(0xfe)],
		[u8(0xff)], [u8(0xc2), 0x41], [u8(0xe2), 0x28, 0xa1]]
	return raw.map(it.bytestr())
}

fn controls() []string {
	mut out := []string{}
	for b in 0 .. 0x20 {
		out << [u8(b)].bytestr()
	}
	out << '\x7f'
	for code in 0x80 .. 0xa0 {
		out << rune(code).str()
	}
	out << rune(0x2028).str()
	out << rune(0x2029).str()
	return out
}

fn test_malformed_utf8_is_refused_everywhere() {
	mut t := sample()
	bad := bad_utf8()
	assert bad.len == 19
	for b in bad {
		for text in [secret + b, b + secret, 'id' + b] {
			for c in id_calls(text) {
				fails_with(mut t, c, msg('id', 'must be valid UTF-8'))
			}
			whats := ['label', 'group', 'filter']
			for k, c in text_calls(text) {
				fails_with(mut t, c, msg(whats[k], 'must be valid UTF-8'))
			}
		}
	}
	assert snap(t) == snap(sample())
}

fn test_controls_and_line_separators_are_refused() {
	mut t := sample()
	list := controls()
	assert list.len == 32 + 1 + 32 + 2
	for b in list {
		text := secret + b + 'z'
		for c in id_calls(text) {
			fails_with(mut t, c, msg('id', 'must not contain control characters or line separators'))
		}
		whats := ['label', 'group', 'filter']
		for k, c in text_calls(text) {
			fails_with(mut t, c, msg(whats[k], 'must not contain control characters or line separators'))
		}
	}
}

fn test_bidi_controls_are_refused() {
	mut t := sample()
	assert all_bidi.len == 12
	for code in all_bidi {
		text := secret + rune(code).str() + 'z'
		for c in id_calls(text) {
			fails_with(mut t, c, msg('id', 'must not contain bidi controls'))
		}
		whats := ['label', 'group', 'filter']
		for k, c in text_calls(text) {
			fails_with(mut t, c, msg(whats[k], 'must not contain bidi controls'))
		}
	}
}

fn test_ids_refuse_all_white_space() {
	mut t := sample()
	assert all_spaces.len == 25
	for code in all_spaces {
		text := secret + rune(code).str() + 'z'
		is_control := code < 0x20 || code == 0x85 || code == 0x2028 || code == 0x2029
		want := if is_control {
			msg('id', 'must not contain control characters or line separators')
		} else {
			id_space
		}
		for c in id_calls(text) {
			fails_with(mut t, c, want)
		}
		// Labels, groups and filters take the white space that is not a control.
		if !is_control {
			mut ok := sample()
			ok.add(id: 'w', label: 'two' + rune(code).str() + 'words', group: rune(code).str())!
			ok.set_filter(.source, rune(code).str())!
			assert shown_ids(ok, .source) == ['w']
		}
	}
}

fn test_neighbors_of_refused_characters_are_accepted() {
	for code in neighbors {
		id := 'n' + rune(code).str()
		mut t := sample()
		t.add(id: id, label: 'L' + rune(code).str(), group: rune(code).str())!
		assert get(t, id).id == id
		t.set_filter(.source, rune(code).str())!
		assert shown_ids(t, .source) == [id]
		t.set_checked(id, true)!
		want_bool(t.toggle_checked(id)!, false)
		want_int(t.check_range(.source, id, id)!, 1)
		want_bool(t.move_item(id, .target)!, true)
		t.reorder_target(id, 0)!
		t.set_locked(id, true)!
		t.set_locked(id, false)!
		assert ids(t, .target) == [id, 'x', 'y']
		want_bool(t.remove(id)!, true)
	}
}

fn test_length_limits() {
	mut t := sample()
	long_id := 'i'.repeat(max_id_bytes)
	t.add(id: long_id, label: 'l'.repeat(max_label_bytes), group: 'g'.repeat(max_label_bytes))!
	wide_id := 'é'.repeat(64)
	assert wide_id.len == 128
	t.add(id: wide_id, label: 'W')!
	t.set_filter(.source, 'f'.repeat(max_filter_bytes))!
	assert t.filter(.source).len == 256 && t.len(.source) == 6
	for c in id_calls('i'.repeat(max_id_bytes + 1)) {
		fails_with(mut t, c, 'transferlist: id must not exceed 128 bytes')
	}
	whats := ['label', 'group', 'filter']
	for k, c in text_calls('t'.repeat(257)) {
		fails_with(mut t, c, msg(whats[k], 'must not exceed 256 bytes'))
	}
	for c in id_calls('') {
		fails_with(mut t, c, 'transferlist: id must not be empty')
	}
	fails_with(mut t, text_calls('')[0], 'transferlist: label must not be empty')
	// An empty group and an empty filter are allowed.
	t.add(id: 'nogroup', label: 'N', group: '')!
	t.set_filter(.source, '')!
	assert get(t, 'nogroup').group == ''
	assert t.len(.source) == 7
}

fn test_find_and_items_return_copies() {
	t := sample()
	a := get(t, 'a')
	assert a.id == 'a' && a.label == 'Alpha' && a.group == 'Staff' && a.pane == .source
	assert !a.locked && !a.checked
	y := get(t, 'y')
	assert y.pane == .target && y.locked
	for missing in ['zz', '', 'bad id', 'A'] {
		if _ := t.find(missing) {
			assert false
		}
	}
	want := snap(t)
	mut listed := t.items(.source)
	listed[0] = Item{
		id: 'changed'
	}
	mut shown := t.visible(.target)
	shown[0] = Item{
		id: 'changed'
	}
	assert snap(t) == want && listed[0].id == 'changed' && shown[0].id == 'changed'
	assert ids(t, .source) == ['a', 'b', 'c', 'd'] && ids(t, .target) == ['x', 'y']
	assert t.len(.source) == 4 && t.len(.target) == 2 && t.total_len() == 6
}

fn test_add_checks_ids_and_limits() {
	mut t := sample()
	fails_with(mut t, add_call('a', .target), duplicate)
	fails_with(mut t, add_call('x', .source), duplicate)
	t.add(id: 'A', label: 'Upper')!
	assert ids(t, .source) == ['a', 'b', 'c', 'd', 'A']
	assert get(t, 'A').checked == false
	mut small := mk(max_items: 3, max_target: 2)
	small.add(id: 's1', label: 'S', pane: .target)!
	small.add(id: 's2', label: 'S', pane: .target)!
	fails_with(mut small, add_call('s3', .target), target_full)
	small.add(id: 's3', label: 'S')!
	assert small.total_len() == 3
	fails_with(mut small, add_call('s4', .source), list_full)
	fails_with(mut small, add_call('s4', .target), list_full)
	mut closed := mk(max_items: 2, max_target: 0)
	fails_with(mut closed, add_call('t', .target), target_full)
	closed.add(id: 's', label: 'S')!
	assert ids(closed, .source) == ['s'] && closed.len(.target) == 0
}

fn test_the_largest_list() {
	mut t := mk(max_items: max_items_limit, max_target: max_items_limit)
	for i in 0 .. max_items_limit {
		t.add(id: 'i${i}', label: 'Item ${i}')!
	}
	assert t.total_len() == 4096
	fails_with(mut t, add_call('one-more', .source), list_full)
	want_int(t.move_all_visible(.source)!, 4096)
	assert t.len(.target) == 4096 && t.len(.source) == 0
	assert t.items(.target)[4095].id == 'i4095' && t.items(.target)[4095].pane == .target
}

fn test_remove() {
	mut t := sample()
	want_bool(t.remove('zz')!, false)
	fails_with(mut t, Call{ op: 'remove', id: 'c' }, locked_item)
	fails_with(mut t, Call{ op: 'remove', id: 'y' }, locked_item)
	t.set_filter(.source, 'alpha')!
	want_bool(t.remove('b')!, true)
	want_bool(t.remove('x')!, true)
	assert ids(t, .source) == ['a', 'c', 'd'] && ids(t, .target) == ['y']
	want_bool(t.remove('b')!, false)
	// A removed id can be added again.
	t.add(id: 'b', label: 'Beta again', pane: .target)!
	assert ids(t, .target) == ['y', 'b']
}

fn test_set_locked() {
	mut t := sample()
	t.set_checked('a', true)!
	t.set_locked('a', true)!
	a := get(t, 'a')
	assert a.locked && !a.checked
	fails_with(mut t, Call{ op: 'check', id: 'a', flag: true }, locked_item)
	fails_with(mut t, Call{ op: 'check', id: 'a', flag: false }, locked_item)
	fails_with(mut t, Call{ op: 'toggle', id: 'a' }, locked_item)
	fails_with(mut t, Call{ op: 'move_item', id: 'a', pane: .target }, locked_item)
	fails_with(mut t, Call{ op: 'move_item', id: 'a', pane: .source }, locked_item)
	t.set_locked('a', true)!
	t.set_locked('c', false)!
	t.set_locked('c', false)!
	c := get(t, 'c')
	assert !c.locked && !c.checked
	want_bool(t.toggle_checked('c')!, true)
	fails_with(mut t, Call{ op: 'lock', id: 'zz', flag: true }, absent)
	t.set_locked('b', false)!
	assert !get(t, 'b').locked
}

fn test_checked_marks() {
	mut t := sample()
	t.set_checked('a', true)!
	t.set_checked('a', true)!
	t.set_checked('x', true)!
	assert checked_ids(t, .source) == ['a'] && checked_ids(t, .target) == ['x']
	want_bool(t.toggle_checked('b')!, true)
	want_bool(t.toggle_checked('a')!, false)
	t.set_checked('b', false)!
	assert t.checked_count(.source) == 0 && t.checked_count(.target) == 1
	for c in [Call{
		op:   'check'
		id:   'zz'
		flag: true
	}, Call{
		op: 'toggle'
		id: 'zz'
	}] {
		fails_with(mut t, c, absent)
	}
	fails_with(mut t, Call{ op: 'check', id: 'c', flag: false }, locked_item)
	fails_with(mut t, Call{ op: 'toggle', id: 'y' }, locked_item)
}

fn test_filters() {
	mut t := sample()
	t.set_filter(.source, 'STAFF')!
	assert shown_ids(t, .source) == ['a', 'c'] && shown_ids(t, .target) == ['x', 'y']
	assert t.filter(.source) == 'STAFF' && t.filter(.target) == ''
	t.set_filter(.target, 'gUeS')!
	assert shown_ids(t, .target) == ['y']
	t.set_filter(.source, 'd')!
	assert shown_ids(t, .source) == ['d']
	t.set_filter(.source, 'ALP')!
	assert shown_ids(t, .source) == ['a']
	t.set_filter(.source, 'a')!
	assert shown_ids(t, .source) == ['a', 'b', 'c', 'd']
	t.set_filter(.source, 'zz')!
	assert shown_ids(t, .source).len == 0 && t.len(.source) == 4
	// Only A-Z fold, so other letters match as written.
	t.add(id: 'e', label: 'Élan')!
	t.set_filter(.source, 'élan')!
	assert shown_ids(t, .source).len == 0
	t.set_filter(.source, 'ÉLAN')!
	assert shown_ids(t, .source) == ['e']
	// Filters keep checked marks, hidden or not.
	t.set_checked('a', true)!
	t.set_filter(.source, 'beta')!
	assert shown_ids(t, .source) == ['b'] && checked_ids(t, .source) == ['a']
	assert t.checked_count(.source) == 1
	t.set_filter(.source, '')!
	assert shown_ids(t, .source) == ['a', 'b', 'c', 'd', 'e']
	assert t.visible(.source)[0].checked
}

fn test_check_range() {
	mut t := sample()
	want_int(t.check_range(.source, 'a', 'd')!, 3)
	assert checked_ids(t, .source) == ['a', 'b', 'd']
	want_int(t.clear_checked(.source)!, 3)
	t.set_checked('b', true)!
	want_int(t.check_range(.source, 'd', 'a')!, 2)
	want_int(t.check_range(.source, 'a', 'd')!, 0)
	t.clear_checked(.source)!
	want_int(t.check_range(.source, 'b', 'b')!, 1)
	want_int(t.check_range(.source, 'c', 'c')!, 0)
	assert checked_ids(t, .source) == ['b']
	t.clear_checked(.source)!
	// Only visible items count, and both ends must be visible.
	t.set_filter(.source, 'staff')!
	want_int(t.check_range(.source, 'c', 'a')!, 1)
	for c in [Call{
		op:   'range'
		pane: .source
		id:   'a'
		id2:  'b'
	}, Call{
		op:   'range'
		pane: .source
		id:   'd'
		id2:  'a'
	}, Call{
		op:   'range'
		pane: .source
		id:   'a'
		id2:  'x'
	}, Call{
		op:   'range'
		pane: .target
		id:   'a'
		id2:  'x'
	}, Call{
		op:   'range'
		pane: .source
		id:   'zz'
		id2:  'a'
	}] {
		fails_with(mut t, c, not_visible)
	}
	t.set_filter(.source, '')!
	t.add(id: 'e', label: 'Epsilon', group: 'Staff')!
	t.set_filter(.source, 'staff')!
	want_int(t.check_range(.source, 'e', 'a')!, 1)
	assert checked_ids(t, .source) == ['a', 'e']
	want_int(t.check_range(.target, 'y', 'x')!, 1)
}

fn test_check_all_visible_and_clear_checked() {
	mut t := sample()
	t.set_filter(.source, 'staff')!
	want_int(t.check_all_visible(.source)!, 1)
	assert checked_ids(t, .source) == ['a']
	t.set_filter(.source, '')!
	want_int(t.check_all_visible(.source)!, 2)
	assert checked_ids(t, .source) == ['a', 'b', 'd']
	want_int(t.check_all_visible(.source)!, 0)
	want_int(t.check_all_visible(.target)!, 1)
	t.set_filter(.source, 'beta')!
	want_int(t.clear_checked(.source)!, 3)
	assert t.checked_count(.source) == 0 && t.checked_count(.target) == 1
	want_int(t.clear_checked(.source)!, 0)
	want_int(t.clear_checked(.target)!, 1)
	mut empty := mk()
	want_int(empty.check_all_visible(.source)!, 0)
	want_int(empty.clear_checked(.target)!, 0)
}

fn test_move_checked() {
	mut t := sample()
	t.set_checked('a', true)!
	t.set_checked('b', true)!
	t.set_checked('d', true)!
	t.set_filter(.source, 'a')!
	t.set_filter(.target, 'x')!
	t.set_filter(.source, 'staff')!
	want_int(t.move_checked(.source)!, 1)
	assert ids(t, .source) == ['b', 'c', 'd'] && ids(t, .target) == ['x', 'y', 'a']
	moved := get(t, 'a')
	assert moved.pane == .target && !moved.checked
	assert checked_ids(t, .source) == ['b', 'd']
	t.set_filter(.source, '')!
	want_int(t.move_checked(.source)!, 2)
	assert ids(t, .target) == ['x', 'y', 'a', 'b', 'd'] && t.checked_count(.target) == 0
	want_int(t.move_checked(.source)!, 0)
	// The target filter still hides b, so b stays checked where it is.
	t.set_checked('x', true)!
	t.set_checked('b', true)!
	want_int(t.move_checked(.target)!, 1)
	assert ids(t, .source) == ['c', 'x'] && ids(t, .target) == ['y', 'a', 'b', 'd']
	assert get(t, 'x').pane == .source && checked_ids(t, .target) == ['b']
	assert t.checked_count(.source) == 0
}

fn test_move_all_visible() {
	mut t := sample()
	t.set_checked('b', true)!
	t.set_filter(.source, 'staff')!
	want_int(t.move_all_visible(.source)!, 1)
	assert ids(t, .source) == ['b', 'c', 'd'] && ids(t, .target) == ['x', 'y', 'a']
	t.set_filter(.source, '')!
	want_int(t.move_all_visible(.source)!, 2)
	assert ids(t, .source) == ['c'] && ids(t, .target) == ['x', 'y', 'a', 'b', 'd']
	assert get(t, 'b').checked == false
	want_int(t.move_all_visible(.target)!, 4)
	assert ids(t, .source) == ['c', 'x', 'a', 'b', 'd'] && ids(t, .target) == ['y']
	want_int(t.move_all_visible(.target)!, 0)
}

fn test_moves_into_a_full_target_change_nothing() {
	mut t := sample(max_items: 10, max_target: 4)
	t.check_all_visible(.source)!
	t.add(id: 'e', label: 'Epsilon')!
	t.set_checked('e', true)!
	assert t.checked_count(.source) == 4
	fails_with(mut t, Call{ op: 'move_checked', pane: .source }, target_full)
	fails_with(mut t, Call{ op: 'move_all', pane: .source }, target_full)
	t.set_filter(.source, 'e')!
	assert shown_ids(t, .source) == ['b', 'd', 'e']
	fails_with(mut t, Call{ op: 'move_checked', pane: .source }, target_full)
	t.set_checked('e', false)!
	want_int(t.move_checked(.source)!, 2)
	assert ids(t, .target) == ['x', 'y', 'b', 'd'] && checked_ids(t, .source) == ['a']
	assert t.len(.target) == 4
	fails_with(mut t, Call{ op: 'move_item', id: 'a', pane: .target }, target_full)
	t.set_filter(.source, 'zz')!
	want_int(t.move_all_visible(.source)!, 0)
	want_int(t.move_checked(.source)!, 0)
	want_bool(t.move_item('x', .source)!, true)
	want_bool(t.move_item('a', .target)!, true)
	assert ids(t, .target) == ['y', 'b', 'd', 'a']
	mut closed := mk(max_items: 4, max_target: 0)
	closed.add(id: 's', label: 'S')!
	want_int(closed.move_all_visible(.target)!, 0)
	want_int(closed.move_checked(.source)!, 0)
	fails_with(mut closed, Call{ op: 'move_all', pane: .source }, target_full)
	assert ids(closed, .source) == ['s']
}

fn test_move_item() {
	mut t := sample()
	t.set_checked('a', true)!
	t.set_filter(.source, 'zz')!
	want_bool(t.move_item('a', .source)!, false)
	assert get(t, 'a').checked
	want_bool(t.move_item('a', .target)!, true)
	a := get(t, 'a')
	assert a.pane == .target && !a.checked
	assert ids(t, .target) == ['x', 'y', 'a']
	want_bool(t.move_item('x', .source)!, true)
	assert ids(t, .source) == ['b', 'c', 'd', 'x'] && ids(t, .target) == ['y', 'a']
	fails_with(mut t, Call{ op: 'move_item', id: 'zz', pane: .target }, absent)
	fails_with(mut t, Call{ op: 'move_item', id: 'c', pane: .target }, locked_item)
	fails_with(mut t, Call{ op: 'move_item', id: 'y', pane: .target }, locked_item)
}

fn test_reorder_target() {
	mut t := sample()
	t.move_item('a', .target)!
	t.move_item('b', .target)!
	t.set_checked('b', true)!
	assert ids(t, .target) == ['x', 'y', 'a', 'b']
	t.reorder_target('b', 0)!
	assert ids(t, .target) == ['b', 'x', 'y', 'a'] && get(t, 'b').checked
	t.reorder_target('b', 3)!
	assert ids(t, .target) == ['x', 'y', 'a', 'b']
	t.reorder_target('x', 2)!
	assert ids(t, .target) == ['y', 'a', 'x', 'b']
	t.reorder_target('x', 2)!
	assert ids(t, .target) == ['y', 'a', 'x', 'b'] && checked_ids(t, .target) == ['b']
	for at in [-1, 4, 99] {
		fails_with(mut t, Call{ op: 'reorder', id: 'a', at: at }, no_index)
	}
	fails_with(mut t, Call{ op: 'reorder', id: 'y', at: 1 }, locked_item)
	fails_with(mut t, Call{ op: 'reorder', id: 'd', at: 0 }, not_target)
	fails_with(mut t, Call{ op: 'reorder', id: 'zz', at: 0 }, absent)
}

// The 13 calls below each change sample() with a and x checked.
fn changing_calls() []Call {
	return [add_call('new', .target), Call{
		op: 'remove'
		id: 'b'
	}, Call{
		op:   'lock'
		id:   'a'
		flag: true
	}, Call{
		op:   'filter'
		pane: .source
		text: 'beta'
	}, Call{
		op:   'check'
		id:   'b'
		flag: true
	}, Call{
		op: 'toggle'
		id: 'a'
	}, Call{
		op:   'range'
		pane: .source
		id:   'a'
		id2:  'd'
	}, Call{
		op:   'check_all'
		pane: .source
	}, Call{
		op:   'clear'
		pane: .target
	}, Call{
		op:   'move_checked'
		pane: .source
	}, Call{
		op:   'move_all'
		pane: .target
	}, Call{
		op:   'move_item'
		id:   'b'
		pane: .target
	}, Call{
		op: 'reorder'
		id: 'x'
		at: 1
	}]
}

fn test_every_change_leaves_a_copy_alone() {
	mut base := sample()
	base.set_checked('a', true)!
	base.set_checked('x', true)!
	want := snap(base)
	calls := changing_calls()
	assert calls.len == 13
	for c in calls {
		mut fresh := base
		works(mut fresh, c)
		assert snap(fresh) != want, c.op
		assert snap(base) == want, c.op
		// The copy keeps its own state when the original changes next.
		changed := snap(fresh)
		mut again := base
		works(mut again, c)
		assert snap(fresh) == changed && snap(again) == changed, c.op
	}
	assert snap(base) == want
}

fn test_two_copies_that_change_stay_apart() {
	base := sample()
	mut left := base
	mut right := base
	left.set_checked('a', true)!
	right.set_checked('b', true)!
	left.move_checked(.source)!
	right.move_checked(.source)!
	right.reorder_target('b', 0)!
	assert ids(left, .target) == ['x', 'y', 'a'] && ids(right, .target) == ['b', 'x', 'y']
	assert ids(left, .source) == ['b', 'c', 'd'] && ids(right, .source) == ['a', 'c', 'd']
	assert ids(base, .source) == ['a', 'b', 'c', 'd'] && ids(base, .target) == ['x', 'y']
	assert base.checked_count(.source) == 0
}

// The rest checks TransferList against a model written from the README, step by step.

struct MItem {
mut:
	id      string
	label   string
	group   string
	locked  bool
	checked bool
}

struct Model {
mut:
	panes      [][]MItem = [[]MItem{}, []MItem{}]
	filters    []string  = ['', '']
	max_items  int
	max_target int
}

struct Rng {
mut:
	state u64
}

fn (mut r Rng) below(n int) int {
	r.state = r.state * 6364136223846793005 + 1442695040888963407
	return int((r.state >> 33) % u64(n))
}

fn lower(s string) string {
	mut out := []u8{}
	for b in s {
		out << if b >= `A` && b <= `Z` { b + 32 } else { b }
	}
	return out.bytestr()
}

fn good_id(id string) bool {
	return id != '' && !id.contains(' ')
}

fn (m Model) shows(p int, item MItem) bool {
	f := lower(m.filters[p])
	return lower(item.label).contains(f) || lower(item.id).contains(f)
		|| lower(item.group).contains(f)
}

// at returns the pane and index of id, or -1 and -1.
fn (m Model) at(id string) (int, int) {
	for p in 0 .. 2 {
		for k, item in m.panes[p] {
			if item.id == id {
				return p, k
			}
		}
	}
	return -1, -1
}

// usable returns where an existing unlocked item is, or an error.
fn (m Model) usable(id string) !(int, int) {
	if !good_id(id) {
		return error('bad id')
	}
	p, k := m.at(id)
	if k < 0 || m.panes[p][k].locked {
		return error('absent or locked')
	}
	return p, k
}

fn pane_ok(p Pane) bool {
	return int(p) == 0 || int(p) == 1
}

fn (mut m Model) shift(from int, only_checked bool) !string {
	to := 1 - from
	mut stay := []MItem{}
	mut moving := []MItem{}
	for item in m.panes[from] {
		if !item.locked && (item.checked || !only_checked) && m.shows(from, item) {
			moving << MItem{
				...item
				checked: false
			}
		} else {
			stay << item
		}
	}
	if to == 1 && m.panes[1].len + moving.len > m.max_target {
		return error('target full')
	}
	m.panes[from] = stay
	m.panes[to] << moving
	return moving.len.str()
}

fn (mut m Model) apply(c Call) !string {
	p := int(c.pane)
	match c.op {
		'add' {
			inp := c.input
			if !good_id(inp.id) || inp.label == '' || !pane_ok(inp.pane) {
				return error('bad input')
			}
			_, k := m.at(inp.id)
			if k >= 0 || m.panes[0].len + m.panes[1].len >= m.max_items {
				return error('duplicate or full')
			}
			if int(inp.pane) == 1 && m.panes[1].len >= m.max_target {
				return error('target full')
			}
			m.panes[int(inp.pane)] << MItem{
				id:     inp.id
				label:  inp.label
				group:  inp.group
				locked: inp.locked
			}
		}
		'remove' {
			if !good_id(c.id) {
				return error('bad id')
			}
			q, k := m.at(c.id)
			if k < 0 {
				return 'false'
			}
			if m.panes[q][k].locked {
				return error('locked')
			}
			m.panes[q].delete(k)
			return 'true'
		}
		'lock' {
			if !good_id(c.id) {
				return error('bad id')
			}
			q, k := m.at(c.id)
			if k < 0 {
				return error('absent')
			}
			m.panes[q][k].locked = c.flag
			if c.flag {
				m.panes[q][k].checked = false
			}
		}
		'filter' {
			if !pane_ok(c.pane) {
				return error('bad pane')
			}
			m.filters[p] = c.text
		}
		'check' {
			q, k := m.usable(c.id)!
			m.panes[q][k].checked = c.flag
		}
		'toggle' {
			q, k := m.usable(c.id)!
			m.panes[q][k].checked = !m.panes[q][k].checked
			return m.panes[q][k].checked.str()
		}
		'range' {
			if !pane_ok(c.pane) || !good_id(c.id) || !good_id(c.id2) {
				return error('bad input')
			}
			mut seen := []int{}
			for k, item in m.panes[p] {
				if m.shows(p, item) {
					seen << k
				}
			}
			mut a := -1
			mut b := -1
			for n, k in seen {
				if m.panes[p][k].id == c.id {
					a = n
				}
				if m.panes[p][k].id == c.id2 {
					b = n
				}
			}
			if a < 0 || b < 0 {
				return error('not visible')
			}
			lo := if a < b { a } else { b }
			hi := if a < b { b } else { a }
			mut count := 0
			for n in lo .. hi + 1 {
				k := seen[n]
				if !m.panes[p][k].locked && !m.panes[p][k].checked {
					m.panes[p][k].checked = true
					count++
				}
			}
			return count.str()
		}
		'check_all' {
			if !pane_ok(c.pane) {
				return error('bad pane')
			}
			mut count := 0
			for k in 0 .. m.panes[p].len {
				item := m.panes[p][k]
				if m.shows(p, item) && !item.locked && !item.checked {
					m.panes[p][k].checked = true
					count++
				}
			}
			return count.str()
		}
		'clear' {
			if !pane_ok(c.pane) {
				return error('bad pane')
			}
			mut count := 0
			for k in 0 .. m.panes[p].len {
				if m.panes[p][k].checked {
					m.panes[p][k].checked = false
					count++
				}
			}
			return count.str()
		}
		'move_checked', 'move_all' {
			if !pane_ok(c.pane) {
				return error('bad pane')
			}
			return m.shift(p, c.op == 'move_checked')!
		}
		'move_item' {
			q, k := m.usable(c.id)!
			if !pane_ok(c.pane) {
				return error('bad pane')
			}
			if q == p {
				return 'false'
			}
			if p == 1 && m.panes[1].len >= m.max_target {
				return error('target full')
			}
			item := m.panes[q][k]
			m.panes[q].delete(k)
			m.panes[p] << MItem{
				...item
				checked: false
			}
			return 'true'
		}
		'reorder' {
			q, k := m.usable(c.id)!
			if q != 1 || c.at < 0 || c.at >= m.panes[1].len {
				return error('not target or bad index')
			}
			item := m.panes[1][k]
			m.panes[1].delete(k)
			m.panes[1].insert(c.at, item)
		}
		else {
			panic('unknown op')
		}
	}
	return 'ok'
}

const pool_ids = ['a', 'B', 'c3', 'dd', 'Ee', 'f', 'g7', 'H8', 'i', 'j']!
const pool_labels = ['Alpha', 'beta', 'Gamma ray', 'STAFF lead', 'e1']!
const pool_groups = ['', 'Staff', 'guests', 'Ops A']!
const pool_filters = ['', '', '', 'a', 'STAFF', 'Be', 'e1', 'zz', ' ', 'g', 'H']!
const ops = ['add', 'add', 'add', 'remove', 'remove', 'lock', 'filter', 'check', 'check', 'toggle',
	'range', 'check_all', 'clear', 'move_checked', 'move_checked', 'move_all', 'move_item', 'move_item',
	'reorder']!

// pick mostly takes an id from known, so calls reach existing items, and sometimes a malformed one.
fn (mut r Rng) pick(known []string) string {
	if r.below(20) == 0 {
		return 'bad id'
	}
	if known.len > 0 && r.below(4) != 0 {
		return known[r.below(known.len)]
	}
	return pool_ids[r.below(pool_ids.len)]
}

fn (mut r Rng) pane() Pane {
	return if r.below(30) == 0 { bad_pane(2 + r.below(3)) } else { unsafe { Pane(r.below(2)) } }
}

fn (mut r Rng) call(m Model) Call {
	op := ops[r.below(ops.len)]
	pane := r.pane()
	q := if int(pane) == 1 { 1 } else { 0 }
	mut known := m.panes[0].map(it.id)
	known << m.panes[1].map(it.id)
	local := m.panes[q].filter(m.shows(q, it)).map(it.id)
	targets := m.panes[1].map(it.id)
	id := r.pick(if op == 'range' {
		local
	} else if op == 'reorder' {
		targets
	} else {
		known
	})
	id2 := r.pick(if op == 'range' { local } else { known })
	flag := if op == 'lock' { r.below(5) == 0 } else { r.below(2) == 0 }
	fresh := if r.below(20) == 0 { 'bad id' } else { pool_ids[r.below(pool_ids.len)] }
	at := r.below(m.panes[1].len + 3) - 1
	text := pool_filters[r.below(pool_filters.len)]
	label := if r.below(25) == 0 { '' } else { pool_labels[r.below(pool_labels.len)] }
	group := pool_groups[r.below(pool_groups.len)]
	locked := r.below(10) == 0
	return Call{
		op:    op
		id:    id
		id2:   id2
		pane:  pane
		flag:  flag
		at:    at
		text:  text
		input: ItemInput{
			id:     fresh
			label:  label
			group:  group
			pane:   pane
			locked: locked
		}
	}
}

fn same_state(t TransferList, m Model) bool {
	for p in [Pane.source, .target] {
		got := t.items(p)
		want := m.panes[int(p)]
		if got.len != want.len || t.len(p) != want.len || t.filter(p) != m.filters[int(p)] {
			return false
		}
		mut checked := 0
		mut shown := []string{}
		for k, g in got {
			w := want[k]
			if g.id != w.id || g.label != w.label || g.group != w.group || g.pane != p
				|| g.locked != w.locked || g.checked != w.checked {
				return false
			}
			if w.checked {
				checked++
			}
			if m.shows(int(p), w) {
				shown << w.id
			}
		}
		if t.checked_count(p) != checked || shown_ids(t, p) != shown {
			return false
		}
	}
	return t.total_len() == m.panes[0].len + m.panes[1].len
}

fn test_random_steps_match_a_model() {
	configs := [Config{
		max_items:  4
		max_target: 2
	}, Config{
		max_items:  6
		max_target: 6
	}, Config{
		max_items:  8
		max_target: 0
	}, Config{
		max_items:  10
		max_target: 3
	}, Config{
		max_items:  12
		max_target: 12
	}, Config{
		max_items:  5
		max_target: 1
	}]
	mut r := Rng{
		state: 20261207
	}
	mut steps := 0
	mut failures := 0
	mut done := map[string]int{}
	mut refused := map[string]int{}
	for cfg in configs {
		mut t := mk(cfg)
		mut m := Model{
			max_items:  cfg.max_items
			max_target: cfg.max_target
		}
		for _ in 0 .. 2500 {
			c := r.call(m)
			if want := m.apply(c) {
				got := run(mut t, c) or { panic('step ${steps} ${c.op} failed: ${err}') }
				assert got == want, 'step ${steps} ${c.op}'
				done[c.op]++
			} else {
				before := snap(t)
				if got := run(mut t, c) {
					assert false, 'step ${steps} ${c.op} should fail but returned ${got}'
				} else {
					assert err.msg().starts_with('transferlist: ')
					refused[err.msg()]++
				}
				assert snap(t) == before, 'step ${steps} ${c.op}'
				failures++
			}
			assert same_state(t, m), 'step ${steps} ${c.op}'
			steps++
		}
	}
	assert steps == 15000
	// About 5700 of the steps fail with this seed. The bounds catch a generator that stopped
	// reaching full lists, locked items and visible ranges.
	assert failures > 2000 && failures < 10000
	assert refused[locked_item] > 500 && refused[list_full] > 50 && refused[target_full] > 200
	assert done['range'] > 150 && done['reorder'] > 50 && done['move_checked'] > 500
	assert done['add'] > 300 && done['move_item'] > 300 && done['toggle'] > 100
}
