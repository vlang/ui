module colmodel

import x.json2

const not_ready = 'colmodel: Model must be created with new_model'
const unknown_pin = 'colmodel: unknown pin'
const absent = 'colmodel: no column has that id'
const bad_id_length = 'colmodel: id length is out of range'
const bad_utf8 = 'colmodel: id must be valid UTF-8'
const bad_char = 'colmodel: id has a control, space or bidi character'
const bad_widths = 'colmodel: need 1 <= min_width <= width <= max_width <= 16384'
const duplicate = 'colmodel: a column with that id exists'
const too_many = 'colmodel: too many columns'
const bad_max_cols = 'colmodel: bad max_cols'
const small_width = 'colmodel: width must be at least 1'
const fixed_col = 'colmodel: the column is not resizable'
const bad_index = 'colmodel: zone_index is out of range'
const bad_viewport = 'colmodel: viewport_width is out of range'
const secret = 'TOP-SECRET'
const all_spaces = [0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x20, 0x85, 0xa0, 0x1680, 0x2000, 0x2001, 0x2002,
	0x2003, 0x2004, 0x2005, 0x2006, 0x2007, 0x2008, 0x2009, 0x200a, 0x2028, 0x2029, 0x202f, 0x205f,
	0x3000]!
const all_bidi = [0x061c, 0x200e, 0x200f, 0x202a, 0x202b, 0x202c, 0x202d, 0x202e, 0x2066, 0x2067,
	0x2068, 0x2069]!
const neighbors = [0x21, 0x7e, 0xa1, 0x061b, 0x061d, 0x7ff, 0x800, 0x167f, 0x1681, 0x1fff, 0x200b,
	0x200d, 0x2010, 0x2027, 0x2030, 0x205e, 0x2060, 0x2065, 0x206a, 0x2fff, 0x3001, 0xd7ff, 0xe000,
	0xfffd, 0x10000, 0x10ffff]!

// Call names one call, so a test can run the same call on many models.
struct Call {
	op   string
	id   string
	pin  Pin
	n    int
	n2   int
	x    int
	flag bool
	spec ColSpec
}

fn mk(specs []ColSpec) Model {
	return new_model(Config{}, specs) or { panic(err) }
}

// sample holds L1 and L2 on the left, a, b, c (hidden) and d in the center and R1 (fixed) on
// the right, given out of order so that new_model has to group them.
fn sample() Model {
	return mk([ColSpec{
		id:    'a'
		width: 100
	}, ColSpec{
		id:    'L1'
		width: 50
		pin:   .left
	}, ColSpec{
		id:        'b'
		width:     80
		min_width: 40
		max_width: 120
	}, ColSpec{
		id:        'R1'
		width:     30
		pin:       .right
		resizable: false
	}, ColSpec{
		id:    'L2'
		width: 40
		pin:   .left
	}, ColSpec{
		id:      'c'
		width:   60
		visible: false
	}, ColSpec{
		id:    'd'
		width: 70
	}])
}

fn snap(m Model) string {
	return '${m.initialized}|${m.cfg.max_cols}|${m.cols}'
}

fn ids(m Model) []string {
	return m.columns().map(it.id)
}

fn widths(m Model) []int {
	return m.columns().map(it.width)
}

fn get(m Model, id string) Column {
	return m.find(id) or { panic('no column ${id}') }
}

fn bad_pin(n int) Pin {
	raw := [n]
	return unsafe { Pin(raw[0]) }
}

fn placed(l ViewportLayout) []string {
	return l.visible.map('${it.id}@${it.x}+${it.width}/${it.content_x}#${it.index}')
}

fn lay(m Model, scroll_x int, viewport_width int) ViewportLayout {
	return m.layout(scroll_x, viewport_width) or { panic(err) }
}

fn hit_at(m Model, x int, scroll_x int, viewport_width int) string {
	h := m.column_at_x(x, scroll_x, viewport_width) or { panic(err) }
	if !h.found {
		assert h == HitResult{}
		return '-'
	}
	assert get(m, h.id).pin == h.pin
	return '${h.id}#${h.index}'
}

fn run(mut m Model, c Call) !string {
	match c.op {
		'add' { m.add_column(c.spec)! }
		'remove' { return m.remove_column(c.id)!.str() }
		'resize' { return m.resize(c.id, c.n)!.str() }
		'visible' { m.set_visible(c.id, c.flag)! }
		'pin' { m.set_pin(c.id, c.pin)! }
		'move' { m.move_column(c.id, c.pin, c.n)! }
		'fit' { return m.fit_width(c.n)!.str() }
		'layout' { return m.layout(c.n, c.n2)!.str() }
		'hit' { return m.column_at_x(c.x, c.n, c.n2)!.str() }
		else { panic('unknown op') }
	}
	return 'ok'
}

// fails runs a call that must fail, checks that it changed nothing and did not repeat the
// secret marker, and returns the error.
fn fails(mut m Model, c Call) string {
	before := snap(m)
	if got := run(mut m, c) {
		assert false, '${c.op} should fail but returned ${got}'
		return ''
	} else {
		assert snap(m) == before, c.op
		assert !err.msg().contains(secret), c.op
		return err.msg()
	}
}

fn fails_with(mut m Model, c Call, want string) {
	got := fails(mut m, c)
	assert got == want, c.op
}

fn want_int(got int, want int) {
	assert got == want
}

fn want_bool(got bool, want bool) {
	assert got == want
}

fn works(mut m Model, c Call) string {
	return run(mut m, c) or { panic('${c.op}: ${err}') }
}

fn add_call(id string, pin Pin) Call {
	return Call{
		op:   'add'
		spec: ColSpec{
			id:    id
			width: 10
			pin:   pin
		}
	}
}

// id_calls lists the six calls that take an id.
fn id_calls(id string) []Call {
	return [add_call(id, .none), Call{
		op: 'remove'
		id: id
	}, Call{
		op: 'resize'
		id: id
		n:  20
	}, Call{
		op:   'visible'
		id:   id
		flag: false
	}, Call{
		op:  'pin'
		id:  id
		pin: .left
	}, Call{
		op:  'move'
		id:  id
		pin: .none
		n:   0
	}]
}

// changing_calls lists each of the seven changing calls once, each changing sample().
fn changing_calls() []Call {
	return [add_call('new', .left), Call{
		op: 'remove'
		id: 'b'
	}, Call{
		op: 'resize'
		id: 'a'
		n:  33
	}, Call{
		op:   'visible'
		id:   'c'
		flag: true
	}, Call{
		op:  'pin'
		id:  'a'
		pin: .right
	}, Call{
		op:  'move'
		id:  'd'
		pin: .none
		n:   0
	}, Call{
		op: 'fit'
		n:  500
	}]
}

fn test_readme_example() {
	mut cols := new_model(Config{}, [
		ColSpec{ id: 'name', width: 160, pin: .left, resizable: false },
		ColSpec{ id: 'email', width: 240 },
		ColSpec{ id: 'phone', width: 120, min_width: 80 },
		ColSpec{ id: 'actions', width: 64, pin: .right, resizable: false },
	])!
	cols.set_visible('phone', false)!
	view := cols.layout(100, 400)!
	assert view.max_scroll_x == 64 && view.scroll_x == 64 && cols.column_at_x(390, 100, 400)!.id == 'actions'
	assert view.visible.map('${it.id}@${it.x}') == ['name@0', 'email@96', 'actions@336']
	want_int(cols.fit_width(600)!, 600)
	assert cols.columns().map(it.width) == [160, 376, 120, 64]
	assert view.center_width == 176 && view.left_width == 160 && view.right_width == 64
}

fn test_new_model_checks_the_limits() {
	for n in [0, -1, max_cols_limit + 1, -2147483647] {
		if _ := new_model(Config{ max_cols: n }, []ColSpec{}) {
			assert false, 'max_cols ${n} accepted'
		} else {
			assert err.msg() == bad_max_cols
		}
	}
	cfg := Config{}
	assert cfg.max_cols == default_max_cols && default_max_cols == 128
	assert max_cols_limit == 512 && max_col_width == 16384 && max_id_bytes == 128
	assert max_viewport == 8388608
	one := new_model(Config{ max_cols: 1 }, [ColSpec{ id: 'x', width: 1 }])!
	assert one.len() == 1 && one.is_initialized()
	if _ := new_model(Config{ max_cols: 1 }, [ColSpec{ id: 'x', width: 1 }, ColSpec{
		id:    'y'
		width: 1
	}]) {
		assert false
	} else {
		assert err.msg() == too_many
	}
	if _ := new_model(Config{}, [ColSpec{ id: 'x', width: 1 }, ColSpec{ id: 'x', width: 2 }]) {
		assert false
	} else {
		assert err.msg() == duplicate
	}
	empty := new_model(Config{}, []ColSpec{})!
	assert empty.is_initialized() && empty.len() == 0 && empty.columns().len == 0
	l := lay(empty, 5, 100)
	assert l.visible.len == 0 && l.center_width == 100 && l.max_scroll_x == 0 && l.scroll_x == 0
	assert hit_at(empty, 50, 0, 100) == '-'
}

fn test_the_largest_model() {
	mut specs := []ColSpec{}
	for k in 0 .. max_cols_limit {
		specs << ColSpec{
			id:    'c${k}'
			width: max_col_width
		}
	}
	mut m := new_model(Config{ max_cols: max_cols_limit }, specs)!
	assert m.len() == 512
	fails_with(mut m, add_call('one-more', .none), too_many)
	l := lay(m, 2147483647, max_viewport)
	assert l.scroll_content_width == max_viewport && l.center_width == max_viewport
	assert l.max_scroll_x == 0 && l.scroll_x == 0 && l.visible.len == 512
	assert l.visible[511].x == max_viewport - max_col_width && l.visible[511].index == 511
	narrow := lay(m, 2147483647, 1)
	assert narrow.max_scroll_x == max_viewport - 1 && narrow.scroll_x == max_viewport - 1
	assert placed(narrow) == ['c511@${1 - max_col_width}+16384/${max_viewport - max_col_width}#511']
	assert hit_at(m, 0, 2147483647, 1) == 'c511#511'
	want_int(m.fit_width(max_viewport)!, max_viewport)
	want_int(m.fit_width(512)!, 512)
	assert widths(m).all(it == 1)
	fails_with(mut m, Call{ op: 'fit', n: max_viewport + 1 }, bad_viewport)
	fails_with(mut m, Call{ op: 'layout', n: 0, n2: max_viewport + 1 }, bad_viewport)
	fails_with(mut m, Call{ op: 'hit', x: 0, n: 0, n2: max_viewport + 1 }, bad_viewport)
	want_bool(m.remove_column('c0')!, true)
	m.add_column(ColSpec{ id: 'c0', width: 3, pin: .left })!
	assert m.columns()[0].id == 'c0' && m.len() == 512
}

fn test_widths_are_checked() {
	mut m := sample()
	for s in [ColSpec{
		id:        'w'
		width:     1
		min_width: 0
	}, ColSpec{
		id:        'w'
		width:     1
		min_width: -5
	}, ColSpec{
		id:    'w'
		width: 0
	}, ColSpec{
		id: 'w'
	}, ColSpec{
		id:        'w'
		width:     50
		max_width: 40
	}, ColSpec{
		id:        'w'
		width:     45
		min_width: 50
		max_width: 40
	}, ColSpec{
		id:        'w'
		width:     10
		max_width: max_col_width + 1
	}, ColSpec{
		id:        'w'
		width:     max_col_width + 1
		min_width: max_col_width + 1
		max_width: max_col_width + 1
	}, ColSpec{
		id:    'w'
		width: max_col_width + 1
	}, ColSpec{
		id:        'w'
		width:     5
		min_width: 6
	}] {
		fails_with(mut m, Call{ op: 'add', spec: s }, bad_widths)
	}
	m.add_column(ColSpec{ id: 'one', width: 1, max_width: 1 })!
	m.add_column(ColSpec{
		id:        'top'
		width:     max_col_width
		min_width: max_col_width
	})!
	one := get(m, 'one')
	assert one.width == 1 && one.min_width == 1 && one.max_width == 1
	assert one.visible && one.resizable && one.pin == .none
	top := get(m, 'top')
	assert top.width == max_col_width && top.min_width == max_col_width && top.max_width == max_col_width
}

fn check_unusable(mut m Model) {
	assert !m.is_initialized() && m.len() == 0 && m.columns().len == 0
	if _ := m.find('a') {
		assert false
	}
	for c in id_calls('a') {
		fails_with(mut m, c, not_ready)
	}
	for c in [Call{
		op: 'fit'
		n:  100
	}, Call{
		op: 'layout'
		n:  0
		n2: 100
	}, Call{
		op: 'hit'
		x:  1
		n:  0
		n2: 100
	}] {
		fails_with(mut m, c, not_ready)
	}
}

fn test_zero_value_fails_closed() {
	mut zero := Model{}
	check_unusable(mut zero)
}

fn test_json_decoding_cannot_fill_in_a_model() {
	cols := '"cols":[{"id":"a","width":5,"min_width":1,"max_width":9,"visible":true}]'
	mut decoded := json2.decode[Model]('{"initialized":true,${cols},"cfg":{"max_cols":1}}')!
	assert decoded.cols.len == 0 && !decoded.initialized
	check_unusable(mut decoded)
}

fn test_unnamed_pin_values_fail() {
	for n in [3, 42, -1] {
		p := bad_pin(n)
		mut m := sample()
		for c in [add_call('new', p), Call{
			op:  'pin'
			id:  'a'
			pin: p
		}, Call{
			op:  'move'
			id:  'a'
			pin: p
			n:   0
		}] {
			fails_with(mut m, c, unknown_pin)
		}
		assert snap(m) == snap(sample())
	}
}

fn malformed() []string {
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
	return out
}

fn test_malformed_utf8_is_refused() {
	mut m := sample()
	bad := malformed()
	assert bad.len == 19
	for b in bad {
		for text in [secret + b, b + secret, 'id' + b] {
			for c in id_calls(text) {
				fails_with(mut m, c, bad_utf8)
			}
		}
	}
	assert snap(m) == snap(sample())
}

fn test_controls_white_space_and_bidi_are_refused() {
	mut m := sample()
	list := controls()
	assert list.len == 32 + 1 + 32
	assert all_spaces.len == 25 && all_bidi.len == 12
	mut texts := list.clone()
	for code in all_spaces {
		texts << rune(code).str()
	}
	for code in all_bidi {
		texts << rune(code).str()
	}
	for t in texts {
		for text in [secret + t + 'z', t, 'z' + t] {
			for c in id_calls(text) {
				fails_with(mut m, c, bad_char)
			}
		}
	}
	assert snap(m) == snap(sample())
}

fn test_neighbors_of_refused_characters_are_accepted() {
	for code in neighbors {
		id := 'n' + rune(code).str()
		mut m := sample()
		m.add_column(ColSpec{ id: id, width: 10 })!
		assert get(m, id).id == id
		want_int(m.resize(id, 12)!, 12)
		m.set_visible(id, false)!
		m.set_pin(id, .left)!
		m.move_column(id, .left, 0)!
		assert ids(m)[0] == id && !get(m, id).visible
		want_bool(m.remove_column(id)!, true)
		assert snap(m) == snap(sample())
	}
}

fn test_id_lengths() {
	mut m := sample()
	long_id := 'i'.repeat(max_id_bytes)
	m.add_column(ColSpec{ id: long_id, width: 5 })!
	assert get(m, long_id).width == 5
	for c in id_calls('') {
		fails_with(mut m, c, bad_id_length)
	}
	for c in id_calls(long_id + 'j') {
		fails_with(mut m, c, bad_id_length)
	}
	// A four-byte character that would end past the limit is refused by length, not decoded.
	for c in id_calls('i'.repeat(max_id_bytes - 3) + rune(0x10000).str()) {
		fails_with(mut m, c, bad_id_length)
	}
	m.add_column(ColSpec{ id: 'i'.repeat(max_id_bytes - 4) + rune(0x10000).str(), width: 5 })!
	// Ids are compared byte for byte, so case matters.
	m.add_column(ColSpec{ id: 'A', width: 5 })!
	assert m.find('A') != none && m.find('a') != none
}

fn test_zones_keep_their_order() {
	m := sample()
	assert ids(m) == ['L1', 'L2', 'a', 'b', 'c', 'd', 'R1']
	assert m.columns().map(it.pin) == [Pin.left, .left, .none, .none, .none, .none, .right]
	mut n := sample()
	n.add_column(ColSpec{ id: 'L3', width: 5, pin: .left })!
	n.add_column(ColSpec{ id: 'R2', width: 5, pin: .right })!
	n.add_column(ColSpec{ id: 'e', width: 5 })!
	assert ids(n) == ['L1', 'L2', 'L3', 'a', 'b', 'c', 'd', 'e', 'R1', 'R2']
	fails_with(mut n, add_call('a', .right), duplicate)
	c := get(n, 'c')
	assert c.width == 60 && c.min_width == 1 && c.max_width == max_col_width && !c.visible
	r1 := get(n, 'R1')
	assert !r1.resizable && r1.visible && r1.pin == .right
	if _ := n.find('zz') {
		assert false
	}
	if _ := n.find('') {
		assert false
	}
}

fn test_remove_column() {
	mut m := sample()
	want_bool(m.remove_column('c')!, true)
	want_bool(m.remove_column('c')!, false)
	want_bool(m.remove_column('zz')!, false)
	assert ids(m) == ['L1', 'L2', 'a', 'b', 'd', 'R1']
	want_bool(m.remove_column('R1')!, true)
	want_bool(m.remove_column('L1')!, true)
	assert ids(m) == ['L2', 'a', 'b', 'd']
	fails_with(mut m, Call{ op: 'remove', id: 'x y' }, bad_char)
}

fn test_resize() {
	mut m := sample()
	want_int(m.resize('b', 200)!, 120)
	want_int(m.resize('b', 10)!, 40)
	want_int(m.resize('b', 99)!, 99)
	want_int(m.resize('b', 1)!, 40)
	want_int(m.resize('a', 2147483647)!, max_col_width)
	want_int(m.resize('c', 7)!, 7)
	assert get(m, 'c').width == 7 && !get(m, 'c').visible
	assert widths(m) == [50, 40, max_col_width, 40, 7, 70, 30]
	fails_with(mut m, Call{ op: 'resize', id: 'b', n: 0 }, small_width)
	fails_with(mut m, Call{ op: 'resize', id: 'b', n: -5 }, small_width)
	fails_with(mut m, Call{ op: 'resize', id: 'R1', n: 50 }, fixed_col)
	fails_with(mut m, Call{ op: 'resize', id: 'zz', n: 5 }, absent)
	assert get(m, 'b').width == 40 && get(m, 'R1').width == 30
}

fn test_set_visible_keeps_width_zone_and_place() {
	mut m := sample()
	m.set_visible('a', false)!
	a := get(m, 'a')
	assert !a.visible && a.width == 100 && a.pin == .none && ids(m)[2] == 'a'
	assert placed(lay(m, 0, 400)) == ['L1@0+50/0#0', 'L2@50+40/50#1', 'b@90+80/0#2', 'd@170+70/80#3',
		'R1@370+30/0#4']
	m.set_visible('c', true)!
	m.set_visible('a', true)!
	m.set_visible('a', true)!
	m.set_visible('R1', false)!
	assert m.columns().map(it.visible) == [true, true, true, true, true, true, false]
	l := lay(m, 0, 400)
	assert l.right_width == 0 && l.scroll_content_width == 310 && l.center_width == 310
	assert placed(l).last() == 'd@330+70/240#5'
	fails_with(mut m, Call{ op: 'visible', id: 'zz', flag: true }, absent)
}

fn test_set_pin() {
	mut m := sample()
	m.set_pin('a', .right)!
	assert ids(m) == ['L1', 'L2', 'b', 'c', 'd', 'R1', 'a']
	assert get(m, 'a').pin == .right && get(m, 'a').width == 100
	before := snap(m)
	m.set_pin('L1', .left)!
	m.set_pin('a', .right)!
	assert snap(m) == before
	mut n := sample()
	n.set_pin('R1', .left)!
	assert ids(n) == ['L1', 'L2', 'R1', 'a', 'b', 'c', 'd']
	n.set_pin('L1', .none)!
	assert ids(n) == ['L2', 'R1', 'a', 'b', 'c', 'd', 'L1']
	fails_with(mut n, Call{ op: 'pin', id: 'zz', pin: .left }, absent)
}

fn test_move_column() {
	mut m := sample()
	m.move_column('d', .none, 0)!
	assert ids(m) == ['L1', 'L2', 'd', 'a', 'b', 'c', 'R1']
	m.move_column('d', .none, 3)!
	assert ids(m) == ['L1', 'L2', 'a', 'b', 'c', 'd', 'R1']
	fails_with(mut m, Call{ op: 'move', id: 'd', pin: .none, n: 4 }, bad_index)
	fails_with(mut m, Call{ op: 'move', id: 'd', pin: .none, n: -1 }, bad_index)
	m.move_column('b', .none, 1)!
	assert snap(m) == snap(sample())
	m.move_column('a', .left, 1)!
	assert ids(m) == ['L1', 'a', 'L2', 'b', 'c', 'd', 'R1'] && get(m, 'a').pin == .left
	fails_with(mut m, Call{ op: 'move', id: 'b', pin: .left, n: 4 }, bad_index)
	m.move_column('b', .left, 3)!
	assert ids(m) == ['L1', 'a', 'L2', 'b', 'c', 'd', 'R1'] && get(m, 'b').pin == .left
	mut n := sample()
	fails_with(mut n, Call{ op: 'move', id: 'a', pin: .left, n: 3 }, bad_index)
	n.move_column('a', .left, 2)!
	assert ids(n) == ['L1', 'L2', 'a', 'b', 'c', 'd', 'R1']
	n.move_column('L1', .right, 0)!
	assert ids(n) == ['L2', 'a', 'b', 'c', 'd', 'L1', 'R1'] && get(n, 'L1').pin == .right
	n.move_column('L1', .right, 1)!
	assert ids(n) == ['L2', 'a', 'b', 'c', 'd', 'R1', 'L1']
	fails_with(mut n, Call{ op: 'move', id: 'L1', pin: .right, n: 2 }, bad_index)
	fails_with(mut n, Call{ op: 'move', id: 'zz', pin: .right, n: 0 }, absent)
}

fn test_fit_width_shares_exactly() {
	mut m := sample()
	want_int(m.fit_width(400)!, 400)
	assert widths(m) == [74, 74, 74, 74, 60, 74, 30]
	want_int(m.fit_width(403)!, 403)
	assert widths(m) == [75, 75, 75, 74, 60, 74, 30]
	want_int(m.fit_width(1000)!, 1000)
	assert widths(m) == [213, 213, 212, 120, 60, 212, 30]
	want_int(m.fit_width(150)!, 150)
	assert widths(m) == [20, 20, 20, 40, 60, 20, 30]
	want_int(m.fit_width(90)!, 90)
	assert widths(m) == [5, 5, 5, 40, 60, 5, 30]
	// Below the minimums every resizable column stops at its minimum.
	want_int(m.fit_width(1)!, 74)
	assert widths(m) == [1, 1, 1, 40, 60, 1, 30]
	fails_with(mut m, Call{ op: 'fit', n: 0 }, bad_viewport)
	fails_with(mut m, Call{ op: 'fit', n: -3 }, bad_viewport)
}

fn test_fit_width_holds_only_one_side_per_round() {
	// Holding both columns in the first round would give 5 + 50 = 55 for 60 and for 51.
	mut m := mk([ColSpec{
		id:        'a'
		width:     5
		max_width: 5
	}, ColSpec{
		id:        'b'
		width:     50
		min_width: 50
		max_width: 100
	}])
	want_int(m.fit_width(60)!, 60)
	assert widths(m) == [5, 55]
	want_int(m.fit_width(51)!, 51)
	assert widths(m) == [1, 50]
	mut n := mk([ColSpec{
		id:        'x'
		width:     5
		max_width: 10
	}, ColSpec{
		id:        'y'
		width:     5
		max_width: 20
	}, ColSpec{
		id:        'z'
		width:     5
		resizable: false
	}])
	want_int(n.fit_width(100)!, 35)
	assert widths(n) == [10, 20, 5]
	mut fixed := mk([ColSpec{
		id:        'z'
		width:     5
		resizable: false
	}, ColSpec{
		id:      'h'
		width:   7
		visible: false
	}])
	before := snap(fixed)
	want_int(fixed.fit_width(100)!, 5)
	assert snap(fixed) == before
}

fn test_layout_places_the_zones() {
	mut m := sample()
	wide := lay(m, 0, 400)
	assert wide.left_width == 90 && wide.center_width == 280 && wide.right_width == 30
	assert wide.scroll_content_width == 250 && wide.max_scroll_x == 0 && wide.scroll_x == 0
	assert placed(wide) == ['L1@0+50/0#0', 'L2@50+40/50#1', 'a@90+100/0#2', 'b@190+80/100#3',
		'd@270+70/180#4', 'R1@370+30/0#5']
	far := lay(m, 1000, 250)
	assert far.center_width == 130 && far.max_scroll_x == 120 && far.scroll_x == 120
	assert placed(far) == ['L1@0+50/0#0', 'L2@50+40/50#1', 'b@70+80/100#3', 'd@150+70/180#4',
		'R1@220+30/0#5']
	assert lay(m, -7, 250).scroll_x == 0
	assert placed(lay(m, -7, 250)) == placed(lay(m, 0, 250))
	assert placed(lay(m, 0, 250)) == ['L1@0+50/0#0', 'L2@50+40/50#1', 'a@90+100/0#2', 'b@190+80/100#3',
		'R1@220+30/0#5']
	assert placed(lay(m, 60, 250)) == ['L1@0+50/0#0', 'L2@50+40/50#1', 'a@30+100/0#2', 'b@130+80/100#3',
		'd@210+70/180#4', 'R1@220+30/0#5']
	// d starts exactly at the right edge of the center, so it is not placed.
	assert placed(lay(m, 50, 250)) == ['L1@0+50/0#0', 'L2@50+40/50#1', 'a@40+100/0#2', 'b@140+80/100#3',
		'R1@220+30/0#5']
	fails_with(mut m, Call{ op: 'layout', n: 0, n2: -1 }, bad_viewport)
}

fn test_narrow_viewports_keep_the_zones_apart() {
	m := sample()
	for vp in [0, 1, 100, 119, 120] {
		l := lay(m, 50, vp)
		assert l.center_width == 0 && l.max_scroll_x == 250 && l.scroll_x == 50
		assert placed(l) == ['L1@0+50/0#0', 'L2@50+40/50#1', 'R1@90+30/0#5']
	}
	l := lay(m, 0, 121)
	assert l.center_width == 1 && placed(l)[2] == 'a@90+100/0#2' && placed(l)[3] == 'R1@91+30/0#5'
	assert hit_at(m, 0, 50, 100) == 'L1#0'
	assert hit_at(m, 89, 50, 100) == 'L2#1'
	assert hit_at(m, 90, 50, 100) == 'R1#5'
	assert hit_at(m, 99, 50, 100) == 'R1#5'
	assert hit_at(m, 100, 50, 100) == '-'
	assert hit_at(m, 0, 0, 0) == '-'
}

fn test_column_at_x_prefers_pinned_columns() {
	m := sample()
	far_xs := [0, 49, 50, 80, 89, 90, 95, 149, 150, 215, 219, 220, 249, 250, -1]
	far := ['L1#0', 'L1#0', 'L2#1', 'L2#1', 'L2#1', 'b#3', 'b#3', 'b#3', 'd#4', 'd#4', 'd#4', 'R1#5',
		'R1#5', '-', '-']
	for k, x in far_xs {
		assert hit_at(m, x, 1000, 250) == far[k], 'x ${x}'
	}
	// b runs from 190 to 270, under R1 from 220.
	near_xs := [90, 189, 190, 200, 219, 220, 230, 249]
	near := ['a#2', 'a#2', 'b#3', 'b#3', 'b#3', 'R1#5', 'R1#5', 'R1#5']
	for k, x in near_xs {
		assert hit_at(m, x, 0, 250) == near[k], 'x ${x}'
	}
	// The center ends at 340 when nothing scrolls; nothing is under 340 to 369.
	wide_xs := [339, 340, 369, 370, 399]
	wide := ['d#4', '-', '-', 'R1#5', 'R1#5']
	for k, x in wide_xs {
		assert hit_at(m, x, 0, 400) == wide[k], 'x ${x}'
	}
	assert hit_at(m, 2147483647, 0, 400) == '-' && hit_at(m, -2147483647, 0, 400) == '-'
	mut n := sample()
	fails_with(mut n, Call{ op: 'hit', x: 5, n: 0, n2: -1 }, bad_viewport)
}

fn test_every_change_leaves_a_copy_alone() {
	base := sample()
	want := snap(base)
	calls := changing_calls()
	assert calls.len == 7
	for c in calls {
		mut fresh := base
		works(mut fresh, c)
		assert snap(fresh) != want, c.op
		assert snap(base) == want, c.op
		// The first copy keeps its own state when a second copy changes next.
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
	left.resize('a', 11)!
	right.resize('a', 22)!
	left.set_visible('b', false)!
	right.move_column('d', .none, 0)!
	assert widths(left)[2] == 11 && widths(right)[3] == 22 && widths(base)[2] == 100
	assert !get(left, 'b').visible && get(right, 'b').visible && get(base, 'b').visible
	assert ids(right)[2] == 'd' && ids(left)[2] == 'a' && ids(base)[2] == 'a'
}

fn test_returned_columns_are_copies() {
	m := sample()
	mut got := m.columns()
	got[0] = Column{
		id:    'changed'
		width: 1
	}
	got << Column{
		id: 'extra'
	}
	got.delete(1)
	assert snap(m) == snap(sample())
	kept := lay(m, 0, 400)
	want := placed(kept)
	mut vis := unsafe { lay(m, 0, 400).visible } // No clone, so the write reaches the returned array.
	vis[0] = PlacedColumn{
		id: 'changed'
	}
	assert vis[0].id == 'changed' && want[0] == 'L1@0+50/0#0'
	assert placed(kept) == want && placed(lay(m, 0, 400)) == want
}

// The rest checks Model against a reference that keeps one array per zone, step by step.

struct Ref {
mut:
	zones    [][]Column = [[]Column{}, []Column{}, []Column{}]
	max_cols int
}

struct Rng {
mut:
	state u64
}

fn (mut g Rng) below(n int) int {
	g.state = g.state * 6364136223846793005 + 1442695040888963407
	return int((g.state >> 33) % u64(n))
}

fn ref_rank(p Pin) int {
	return match p {
		.left { 0 }
		.none { 1 }
		.right { 2 }
	}
}

fn pin_ok(p Pin) bool {
	return int(p) >= 0 && int(p) <= 2
}

// good_id covers only the malformed ids the generator makes.
fn good_id(id string) bool {
	return id != '' && !id.contains(' ') && !id.contains(rune(0x202e).str())
}

fn (r Ref) all() []Column {
	mut out := []Column{}
	for z in r.zones {
		out << z
	}
	return out
}

fn (r Ref) at(id string) (int, int) {
	for z in 0 .. 3 {
		k := r.zones[z].map(it.id).index(id)
		if k >= 0 {
			return z, k
		}
	}
	return -1, -1
}

fn (r Ref) usable(id string) !(int, int) {
	if !good_id(id) {
		return error('bad id')
	}
	z, k := r.at(id)
	if k < 0 {
		return error('absent')
	}
	return z, k
}

fn zone_sum(cols []Column) int {
	mut total := 0
	for col in cols {
		if col.visible {
			total += col.width
		}
	}
	return total
}

fn (r Ref) layout(scroll_x int, vp int) ViewportLayout {
	w := r.zones.map(zone_sum(it))
	right_origin := if vp - w[2] > w[0] { vp - w[2] } else { w[0] }
	center := right_origin - w[0]
	max_scroll := if w[1] > center { w[1] - center } else { 0 }
	sx := if scroll_x < 0 {
		0
	} else if scroll_x > max_scroll {
		max_scroll
	} else {
		scroll_x
	}
	mut out := []PlacedColumn{}
	mut index := 0
	for z in 0 .. 3 {
		mut edge := 0
		for col in r.zones[z] {
			if !col.visible {
				continue
			}
			x := if z == 0 {
				edge
			} else if z == 1 {
				w[0] + edge - sx
			} else {
				right_origin + edge
			}
			if z != 1 || (center > 0 && edge < sx + center && edge + col.width > sx) {
				out << PlacedColumn{
					id:        col.id
					pin:       col.pin
					x:         x
					width:     col.width
					content_x: edge
					index:     index
				}
			}
			edge += col.width
			index++
		}
	}
	return ViewportLayout{
		left_width:           w[0]
		center_width:         center
		right_width:          w[2]
		scroll_content_width: w[1]
		max_scroll_x:         max_scroll
		scroll_x:             sx
		visible:              out
	}
}

// hit looks at the pinned columns first and then at the scrolling ones, clipped to the center.
fn (r Ref) hit(x int, scroll_x int, vp int) HitResult {
	if x < 0 || x >= vp {
		return HitResult{}
	}
	l := r.layout(scroll_x, vp)
	for p in l.visible {
		if p.pin != .none && x >= p.x && x < p.x + p.width {
			return HitResult{
				found: true
				id:    p.id
				pin:   p.pin
				index: p.index
			}
		}
	}
	if x < l.left_width || x >= l.left_width + l.center_width {
		return HitResult{}
	}
	for p in l.visible {
		if p.pin == .none && x >= p.x && x < p.x + p.width {
			return HitResult{
				found: true
				id:    p.id
				pin:   p.pin
				index: p.index
			}
		}
	}
	return HitResult{}
}

fn (mut r Ref) apply(c Call) !string {
	match c.op {
		'add' {
			s := c.spec
			if !good_id(s.id) || !pin_ok(s.pin) || s.min_width < 1 || s.width < s.min_width
				|| s.max_width < s.width || s.max_width > max_col_width {
				return error('bad spec')
			}
			_, k := r.at(s.id)
			if k >= 0 || r.all().len >= r.max_cols {
				return error('duplicate or full')
			}
			r.zones[ref_rank(s.pin)] << Column{
				id:        s.id
				width:     s.width
				min_width: s.min_width
				max_width: s.max_width
				pin:       s.pin
				visible:   s.visible
				resizable: s.resizable
			}
		}
		'remove' {
			if !good_id(c.id) {
				return error('bad id')
			}
			z, k := r.at(c.id)
			if k < 0 {
				return 'false'
			}
			r.zones[z].delete(k)
			return 'true'
		}
		'resize' {
			z, k := r.usable(c.id)!
			col := r.zones[z][k]
			if c.n < 1 || !col.resizable {
				return error('bad width or fixed')
			}
			w := if c.n < col.min_width {
				col.min_width
			} else if c.n > col.max_width {
				col.max_width
			} else {
				c.n
			}
			r.zones[z][k] = Column{
				...col
				width: w
			}
			return w.str()
		}
		'visible' {
			z, k := r.usable(c.id)!
			r.zones[z][k] = Column{
				...r.zones[z][k]
				visible: c.flag
			}
		}
		'pin' {
			if !pin_ok(c.pin) {
				return error('bad pin')
			}
			z, k := r.usable(c.id)!
			if z != ref_rank(c.pin) {
				col := r.zones[z][k]
				r.zones[z].delete(k)
				r.zones[ref_rank(c.pin)] << Column{
					...col
					pin: c.pin
				}
			}
		}
		'move' {
			if !pin_ok(c.pin) {
				return error('bad pin')
			}
			z, k := r.usable(c.id)!
			to := ref_rank(c.pin)
			room := r.zones[to].len - if z == to { 1 } else { 0 }
			if c.n < 0 || c.n > room {
				return error('bad index')
			}
			col := r.zones[z][k]
			r.zones[z].delete(k)
			r.zones[to].insert(c.n, Column{
				...col
				pin: c.pin
			})
		}
		'layout' {
			if c.n2 < 0 || c.n2 > max_viewport {
				return error('bad viewport')
			}
			return r.layout(c.n, c.n2).str()
		}
		'hit' {
			if c.n2 < 0 || c.n2 > max_viewport {
				return error('bad viewport')
			}
			return r.hit(c.x, c.n, c.n2).str()
		}
		else {
			panic('unknown op')
		}
	}
	return 'ok'
}

// check_fit checks a fit_width result by its properties, since the reference has no sharing rule.
fn check_fit(before []Column, after []Column, vp int, total int) {
	assert before.len == after.len
	mut fixed := 0
	mut lo := 0
	mut hi := 0
	mut sum := 0
	mut flexible := 0
	for k, b in before {
		a := after[k]
		assert a.id == b.id && a.pin == b.pin && a.visible == b.visible
		assert a.min_width == b.min_width && a.max_width == b.max_width && a.resizable == b.resizable
		assert a.width >= a.min_width && a.width <= a.max_width
		if !b.visible || !b.resizable {
			assert a.width == b.width
		}
		if !b.visible {
			continue
		}
		sum += a.width
		if b.resizable {
			lo += b.min_width
			hi += b.max_width
			flexible++
		} else {
			fixed += b.width
		}
	}
	assert total == sum
	if flexible == 0 {
		return
	}
	for a in after {
		if a.visible && a.resizable {
			if vp < fixed + lo {
				assert a.width == a.min_width
			} else if vp > fixed + hi {
				assert a.width == a.max_width
			}
		}
	}
	if vp >= fixed + lo && vp <= fixed + hi {
		assert sum == vp
	}
}

// call draws every random value in statement order, so the sequence does not depend on how a
// struct literal is evaluated.
fn (mut g Rng) call(r Ref) Call {
	names := ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h']
	bad_ids := ['', 'x y', 'x' + rune(0x202e).str()]
	pins := [Pin.none, .left, .right]
	ops := ['add', 'add', 'remove', 'resize', 'visible', 'pin', 'move', 'fit', 'layout', 'hit']
	id := if g.below(20) == 0 { bad_ids[g.below(3)] } else { names[g.below(names.len)] }
	pin := if g.below(25) == 0 { bad_pin(3 + g.below(5)) } else { pins[g.below(3)] }
	op := ops[g.below(ops.len)]
	lo := g.below(40)
	hi := lo + g.below(60)
	mut width := lo + g.below(hi - lo + 1)
	if g.below(15) == 0 {
		width = hi + 1
	}
	vp := if g.below(40) == 0 { max_viewport + g.below(2) } else { g.below(500) - 2 }
	target := if pin_ok(pin) { r.zones[ref_rank(pin)].len } else { 0 }
	mut n := vp
	if op == 'move' {
		n = g.below(target + 2) - 1
	} else if op == 'resize' {
		n = g.below(140) - 5
	} else if op != 'fit' {
		n = g.below(400) - 50
	}
	x := g.below(520) - 10
	flag := g.below(2) == 0
	visible := g.below(5) != 0
	resizable := g.below(4) != 0
	return Call{
		op:   op
		id:   id
		pin:  pin
		n:    n
		n2:   vp
		x:    x
		flag: flag
		spec: ColSpec{
			id:        id
			width:     width
			min_width: lo
			max_width: hi
			pin:       pin
			visible:   visible
			resizable: resizable
		}
	}
}

fn test_random_steps_match_a_reference() {
	mut g := Rng{
		state: 20261208
	}
	mut steps := 0
	mut failures := 0
	mut done := map[string]int{}
	mut refused := map[string]int{}
	for max_cols in [3, 5, 8, 128] {
		mut m := new_model(Config{ max_cols: max_cols }, []ColSpec{})!
		mut r := Ref{
			max_cols: max_cols
		}
		for _ in 0 .. 2500 {
			c := g.call(r)
			if c.op == 'fit' {
				if c.n < 1 || c.n > max_viewport {
					fails_with(mut m, c, bad_viewport)
					failures++
				} else {
					before := m.columns()
					total := m.fit_width(c.n)!
					check_fit(before, m.columns(), c.n, total)
					after := m.columns()
					r.zones = [after.filter(it.pin == .left), after.filter(it.pin == .none),
						after.filter(it.pin == .right)]
					done['fit']++
				}
			} else {
				if want := r.apply(c) {
					got := run(mut m, c) or { panic('step ${steps} ${c.op} failed: ${err}') }
					assert got == want, 'step ${steps} ${c.op}'
					done[c.op]++
				} else {
					refused[fails(mut m, c)]++
					failures++
				}
			}
			assert m.columns() == r.all(), 'step ${steps} ${c.op}'
			assert m.len() == r.all().len
			steps++
		}
	}
	assert steps == 10000
	// About 4000 of the steps fail with this seed. The bounds catch a generator that stopped
	// reaching full models, bad indexes, fixed columns or malformed input.
	assert failures > 3000 && failures < 5000
	assert refused[too_many] > 150 && refused[bad_widths] > 100 && refused[absent] > 1000
	assert refused[bad_index] > 100 && refused[unknown_pin] > 100 && refused[bad_char] > 150
	assert refused[fixed_col] > 50 && refused[duplicate] > 400 && refused[bad_id_length] > 50
	assert done['add'] > 400 && done['move'] > 200 && done['pin'] > 300 && done['fit'] > 800
	assert done['layout'] > 800 && done['hit'] > 800 && done['resize'] > 250
	assert done['visible'] > 350 && done['remove'] > 800
}
