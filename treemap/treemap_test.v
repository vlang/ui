module treemap

import x.json2

struct Rng {
mut:
	s u64
}

fn (mut r Rng) next() u64 {
	r.s ^= r.s << 13
	r.s ^= r.s >> 7
	r.s ^= r.s << 17
	return r.s
}

fn (mut r Rng) below(n int) int {
	return int(r.next() % u64(n))
}

fn cp_str(cp int) string {
	mut b := []u8{}
	if cp < 0x80 {
		b << u8(cp)
	} else if cp < 0x800 {
		b << u8(0xc0 | (cp >> 6))
		b << u8(0x80 | (cp & 0x3f))
	} else if cp < 0x10000 {
		b << u8(0xe0 | (cp >> 12))
		b << u8(0x80 | ((cp >> 6) & 0x3f))
		b << u8(0x80 | (cp & 0x3f))
	} else {
		b << u8(0xf0 | (cp >> 18))
		b << u8(0x80 | ((cp >> 12) & 0x3f))
		b << u8(0x80 | ((cp >> 6) & 0x3f))
		b << u8(0x80 | (cp & 0x3f))
	}
	return b.bytestr()
}

fn space_points() []int {
	mut v := [0x9, 0xa, 0xb, 0xc, 0xd, 0x20, 0x85, 0xa0, 0x1680]
	for cp in 0x2000 .. 0x200b {
		v << cp
	}
	v << [0x2028, 0x2029, 0x202f, 0x205f, 0x3000]
	return v
}

fn bidi_points() []int {
	mut v := [0x61c, 0x200e, 0x200f]
	for cp in 0x202a .. 0x202f {
		v << cp
	}
	for cp in 0x2066 .. 0x206a {
		v << cp
	}
	return v
}

fn mk(ws []i64) !TreeMap {
	mut t := new(Options{ max_items: max_items_limit })!
	for i, w in ws {
		t.add(Item{ id: 'i${i}', label: 'L${i}', weight: w })!
	}
	return t
}

fn add_fails(mut t TreeMap, it Item) bool {
	t.add(it) or { return true }
	return false
}

fn update_fails(mut t TreeMap, it Item) bool {
	t.update(it) or { return true }
	return false
}

fn remove_fails(mut t TreeMap, id string) bool {
	_ := t.remove(id) or { return true }
	return false
}

fn clear_fails(mut t TreeMap) bool {
	t.clear() or { return true }
	return false
}

fn layout_fails(t TreeMap, b Rect, inset int) bool {
	_ := t.layout(b, inset) or { return true }
	return false
}

fn snap(t TreeMap) string {
	mut s := ''
	for e in t.items() {
		s += '${e.id}|${e.label}|${e.weight};'
	}
	return s
}

fn id_ok(id string) bool {
	mut t := new(Options{}) or { return false }
	t.add(Item{ id: id, weight: 1 }) or { return false }
	return true
}

fn label_ok(label string) bool {
	mut t := new(Options{}) or { return false }
	t.add(Item{ id: 'a', label: label, weight: 1 }) or { return false }
	return true
}

fn overlap(a Rect, b Rect) bool {
	return a.width > 0 && a.height > 0 && b.width > 0 && b.height > 0 && a.x < b.x + b.width
		&& b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height
}

fn inside(r Rect, b Rect) bool {
	return r.width >= 0 && r.height >= 0 && r.x >= b.x && r.y >= b.y
		&& r.x + r.width <= b.x + b.width && r.y + r.height <= b.y + b.height
}

// problems returns an empty string when the layout is an exact partition.
fn problems(l Layout, b Rect) string {
	mut area := i64(0)
	for i, t in l.tiles {
		if !inside(t.rect, b) {
			return 'tile ${i} escapes bounds'
		}
		if !inside(t.inner, t.rect) {
			return 'inner ${i} escapes rect'
		}
		area += i64(t.rect.width) * i64(t.rect.height)
		for j in 0 .. i {
			if overlap(t.rect, l.tiles[j].rect) {
				return 'tiles ${i} and ${j} overlap'
			}
		}
	}
	if area != i64(b.width) * i64(b.height) {
		return 'area ${area} != ${i64(b.width) * i64(b.height)}'
	}
	return ''
}

fn same_layout(a Layout, b Layout) bool {
	if a.bounds != b.bounds || a.total_weight != b.total_weight || a.tiles.len != b.tiles.len {
		return false
	}
	for i, t in a.tiles {
		o := b.tiles[i]
		if t.id != o.id || t.label != o.label || t.weight != o.weight || t.rect != o.rect
			|| t.inner != o.inner {
			return false
		}
	}
	return true
}

fn test_constants() {
	assert max_items_limit == 1024
	assert default_max_items == 256
	assert max_id_bytes == 64
	assert max_label_bytes == 256
	assert max_weight == 1_000_000_000
	assert max_extent == 1_000_000
	assert Options{}.max_items == default_max_items
}

fn test_new_options() {
	mut failed := false
	new(Options{ max_items: 0 }) or { failed = true }
	assert failed
	failed = false
	new(Options{ max_items: -1 }) or { failed = true }
	assert failed
	failed = false
	new(Options{ max_items: max_items_limit + 1 }) or { failed = true }
	assert failed
	one := new(Options{ max_items: 1 })!
	assert one.items().len == 0
	big := new(Options{ max_items: max_items_limit })!
	assert big.items().len == 0
}

fn test_capacity_exact_and_atomic() {
	mut t := new(Options{ max_items: 3 })!
	for i in 0 .. 3 {
		t.add(Item{ id: 'i${i}', weight: 1 })!
	}
	before := snap(t)
	over := add_fails(mut t, Item{ id: 'i3', weight: 1 })
	assert over
	assert snap(t) == before
	mut d := new(Options{})!
	for i in 0 .. default_max_items {
		d.add(Item{ id: 'i${i}', weight: 1 })!
	}
	assert d.items().len == default_max_items
	over_d := add_fails(mut d, Item{ id: 'extra', weight: 1 })
	assert over_d
	assert d.items().len == default_max_items
}

fn test_zero_value_fails_closed() {
	mut t := TreeMap{}
	f1 := add_fails(mut t, Item{ id: 'a', weight: 1 })
	f2 := update_fails(mut t, Item{ id: 'a', weight: 1 })
	f3 := remove_fails(mut t, 'a')
	f4 := clear_fails(mut t)
	f5 := layout_fails(t, Rect{0, 0, 10, 10}, 0)
	assert f1
	assert f2
	assert f3
	assert f4
	assert f5
	assert t.items().len == 0
}

fn test_forged_json_fails_closed() {
	docs := ['{"initialized":true}', '{"initialized":true,"max_items":5}',
		'{"initialized":true,"max_items":5,"entries":[{"id":"a","weight":5}]}', '{}', '[1,2]']
	for doc in docs {
		mut t := json2.decode[TreeMap](doc) or { TreeMap{} }
		f1 := add_fails(mut t, Item{ id: 'a', weight: 1 })
		f2 := update_fails(mut t, Item{ id: 'a', weight: 1 })
		f3 := remove_fails(mut t, 'a')
		f4 := clear_fails(mut t)
		f5 := layout_fails(t, Rect{0, 0, 10, 10}, 0)
		assert f1
		assert f2
		assert f3
		assert f4
		assert f5
		assert t.items().len == 0
	}
}

fn test_add_validation_and_bounds() {
	mut t := new(Options{})!
	t.add(Item{ id: 'a', label: 'x', weight: 1 })!
	t.add(Item{ id: 'b', weight: max_weight })!
	before := snap(t)
	bad := [
		Item{
			id:     'a'
			weight: 5
		},
		Item{
			id:     'c'
			weight: 0
		},
		Item{
			id:     'c'
			weight: -1
		},
		Item{
			id:     'c'
			weight: max_weight + 1
		},
		Item{
			id:     ''
			weight: 1
		},
		Item{
			id:     'c'.repeat(max_id_bytes + 1)
			weight: 1
		},
		Item{
			id:     'c'
			label:  'l'.repeat(max_label_bytes + 1)
			weight: 1
		},
	]
	for it in bad {
		failed := add_fails(mut t, it)
		assert failed
		assert snap(t) == before
	}
	t.add(Item{ id: 'c'.repeat(max_id_bytes), label: 'l'.repeat(max_label_bytes), weight: 7 })!
	assert t.items().len == 3
	assert t.items()[2].id.len == max_id_bytes
	assert t.items()[2].label.len == max_label_bytes
	assert t.items()[1].weight == max_weight
	min_w := add_fails(mut t, Item{ id: 'm', weight: i64(-9223372036854775807) - 1 })
	assert min_w
	assert t.items().len == 3
}

fn test_invalid_utf8_rejected() {
	bad := ['id\xc2', '\xc3\xc3', '\x80', 'a\xbf', '\xff', '\xfe', '\xc0\x80', '\xc1\x81', '\xc0\xa0',
		'\xc1\xbe', '\xf8\x90\x80\x80', '\xff\x90\x80\x80', '\xc1\xbf', '\xe0\x80\x80', '\xe0\x9f\xbf',
		'\xf0\x80\x80\x80', '\xf0\x8f\xbf\xbf', '\xed\xa0\x80', '\xed\xbf\xbf', '\xf4\x90\x80\x80',
		'\xf7\xbf\xbf\xbf', '\xf5\x80\x80\x80', 'a\xe2\x82', '\xe2\x82\xc3', 'ok\xf0\x9f\x98',
		'\xf0\x9f\x98\xc3']
	for s in bad {
		id_good := id_ok(s)
		label_good := label_ok(s)
		assert !id_good
		assert !label_good
	}
	mut t := new(Options{})!
	t.add(Item{ id: 'a', weight: 1 })!
	for s in bad {
		failed := remove_fails(mut t, s)
		assert failed
	}
}

fn test_valid_utf8_accepted() {
	for cp in [0x21, 0x7e, 0xa1, 0x7ff, 0x800, 0xd7ff, 0xe000, 0xfffd, 0xffff, 0x10000, 0x10ffff] {
		s := 'a' + cp_str(cp) + 'b'
		id_good := id_ok(s)
		label_good := label_ok(s)
		assert id_good
		assert label_good
	}
	r1 := id_ok('\xed\x9f\xbf')
	assert r1
	r2 := id_ok('\xee\x80\x80')
	assert r2
	r3 := id_ok('\xf4\x8f\xbf\xbf')
	assert r3
	r4 := id_ok('\xc2\xa1')
	assert r4
	r5 := label_ok('')
	assert r5
	r6 := label_ok('plain text with spaces')
	assert r6
}

fn test_white_space_ids() {
	pts := space_points()
	assert pts.len == 25
	for cp in pts {
		s := cp_str(cp)
		alone := id_ok(s)
		inner := id_ok('a' + s + 'b')
		lead := id_ok(s + 'a')
		assert !alone
		assert !inner
		assert !lead
	}
	mut t := new(Options{})!
	t.add(Item{ id: 'a', weight: 1 })!
	for cp in pts {
		failed := remove_fails(mut t, 'a' + cp_str(cp))
		assert failed
	}
	r7 := remove_fails(mut t, '')
	assert r7
}

fn test_white_space_labels() {
	for cp in space_points() {
		ok := label_ok('a' + cp_str(cp) + 'b')
		line_or_ctl := cp <= 0xd || cp == 0x85 || cp == 0x2028 || cp == 0x2029
		assert ok != line_or_ctl
	}
}

fn test_bidi_rejected() {
	pts := bidi_points()
	assert pts.len == 12
	for cp in pts {
		s := 'a' + cp_str(cp) + 'b'
		id_good := id_ok(s)
		label_good := label_ok(s)
		assert !id_good
		assert !label_good
	}
}

fn test_boundary_neighbors() {
	for cp in [0xa1, 0x167f, 0x1681, 0x1fff, 0x200b, 0x200d, 0x2027, 0x2030, 0x205e, 0x2060, 0x2065,
		0x206a, 0x3001, 0x61b, 0x61d, 0x180e, 0x7e, 0x21] {
		s := 'a' + cp_str(cp)
		id_good := id_ok(s)
		label_good := label_ok(s)
		assert id_good
		assert label_good
	}
	for cp in [0x202a, 0x202e, 0x2066, 0x2069, 0x7f, 0x80, 0x84, 0x9f, 0x1f, 0x0] {
		s := 'a' + cp_str(cp)
		id_good := id_ok(s)
		label_good := label_ok(s)
		assert !id_good
		assert !label_good
	}
	r8 := id_ok('a\tb')
	assert !r8
	r9 := label_ok('a\nb')
	assert !r9
	r10 := label_ok('a b')
	assert r10
	r11 := label_ok('a' + cp_str(0xa0))
	assert r11
	r12 := label_ok('a' + cp_str(0x3000))
	assert r12
	r13 := id_ok('a b')
	assert !r13
}

fn test_update_semantics() {
	mut t := mk([i64(1), 2, 3])!
	t.update(Item{ id: 'i1', label: 'new', weight: 9 })!
	items := t.items()
	assert items.len == 3
	assert items[0].id == 'i0'
	assert items[1].id == 'i1'
	assert items[1].label == 'new'
	assert items[1].weight == 9
	assert items[2].id == 'i2'
	before := snap(t)
	bad := [Item{
		id:     'zzz'
		weight: 1
	}, Item{
		id:     'i1'
		weight: 0
	}, Item{
		id:     'i1'
		weight: max_weight + 1
	}, Item{
		id:     'i1'
		label:  'a\nb'
		weight: 1
	}, Item{
		id:     'i\xc2'
		weight: 1
	}, Item{
		id:     ''
		weight: 1
	}, Item{
		id:     'i 1'
		weight: 1
	}]
	for it in bad {
		failed := update_fails(mut t, it)
		assert failed
		assert snap(t) == before
	}
	t.update(Item{ id: 'i1', weight: max_weight })!
	assert t.items()[1].weight == max_weight
}

// Comparing whole messages also fails when a call that should be refused succeeds.
fn test_error_text_is_fixed() {
	mut got := []string{}
	new(Options{ max_items: 0 }) or { got << err.msg() }
	mut zero := TreeMap{}
	zero.clear() or { got << err.msg() }
	mut t := new(Options{ max_items: 2 })!
	t.add(Item{ id: 'secret', weight: 1 })!
	t.add(Item{ id: 'secret', weight: 1 }) or { got << err.msg() }
	t.update(Item{ id: 'secret2', weight: 1 }) or { got << err.msg() }
	t.add(Item{ id: 'secret 3', weight: 1 }) or { got << err.msg() }
	t.add(Item{ id: 'secret\xc2', weight: 1 }) or { got << err.msg() }
	t.update(Item{ id: 'secret', label: 'secret\n', weight: 1 }) or { got << err.msg() }
	t.remove('secret 3') or { got << err.msg() }
	t.add(Item{ id: 'secret3', weight: 0 }) or { got << err.msg() }
	t.layout(Rect{0, 0, 5, 5}, -1) or { got << err.msg() }
	t.layout(Rect{0, 0, 0, 5}, 0) or { got << err.msg() }
	t.add(Item{ id: 'other', weight: 1 })!
	t.add(Item{ id: 'secret4', weight: 1 }) or { got << err.msg() }
	want := ['treemap: max_items out of range', 'treemap: not initialized', 'treemap: duplicate id',
		'treemap: unknown id', 'treemap: invalid text', 'treemap: invalid text', 'treemap: invalid text',
		'treemap: invalid text', 'treemap: weight out of range', 'treemap: bounds or inset out of range',
		'treemap: empty bounds', 'treemap: capacity reached']
	assert got == want
	for msg in got {
		assert !msg.contains('secret')
	}
}

fn test_clear_keeps_capacity() {
	mut t := new(Options{ max_items: 1 })!
	t.add(Item{ id: 'a', weight: 1 })!
	t.clear()!
	t.add(Item{ id: 'b', weight: 1 })!
	mut msg := ''
	t.add(Item{ id: 'c', weight: 1 }) or { msg = err.msg() }
	assert msg == 'treemap: capacity reached'
	assert snap(t) == 'b||1;'
}

fn test_remove_semantics() {
	mut t := mk([i64(1), 2, 3])!
	gone := t.remove('nope')!
	assert !gone
	assert t.items().len == 3
	before := snap(t)
	for s in ['', 'a b', 'i\xc2', 'a' + cp_str(0x202e), 'c'.repeat(max_id_bytes + 1)] {
		failed := remove_fails(mut t, s)
		assert failed
		assert snap(t) == before
	}
	hit := t.remove('i1')!
	assert hit
	assert snap(t) == 'i0|L0|1;i2|L2|3;'
	again := t.remove('i1')!
	assert !again
	t.add(Item{ id: 'i1', weight: 4 })!
	assert t.items()[2].id == 'i1'
}

fn test_copy_on_write_isolation() {
	mut a := mk([i64(1), 2, 3])!
	base := snap(a)
	mut b := a
	b.add(Item{ id: 'x', weight: 1 })!
	assert snap(a) == base
	mut c := a
	c.update(Item{ id: 'i0', label: 'changed', weight: 50 })!
	assert snap(a) == base
	mut d := a
	hit := d.remove('i0')!
	assert hit
	assert snap(a) == base
	assert d.items().len == 2
	mut e := a
	e.clear()!
	assert snap(a) == base
	assert e.items().len == 0
	mut f := a
	a.update(Item{ id: 'i2', weight: 77 })!
	a.add(Item{ id: 'y', weight: 2 })!
	assert snap(f) == base
	assert f.items().len == 3
	f.clear()!
	assert a.items().len == 4
	// Two appends to copies of one map would write the same spare slot of a shared buffer.
	t := mk([i64(1), 2, 3])!
	mut p := t
	mut q := t
	p.add(Item{ id: 'p', weight: 4 })!
	q.add(Item{ id: 'q', weight: 5 })!
	assert snap(p) == base + 'p||4;'
	assert snap(q) == base + 'q||5;'
	assert snap(t) == base
}

fn test_items_are_detached() {
	mut t := mk([i64(1), 2])!
	mut got := t.items()
	got[0] = Item{
		id:     'evil'
		weight: 9
	}
	got << Item{
		id:     'more'
		weight: 1
	}
	assert snap(t) == 'i0|L0|1;i1|L1|2;'
	t.clear()!
	assert t.items().len == 0
	assert got.len == 3
}

fn test_layout_argument_bounds() {
	t := mk([i64(1), 2])!
	ok := [Rect{0, 0, max_extent, max_extent}, Rect{max_extent, max_extent, 1, 1},
		Rect{-max_extent, -max_extent, max_extent, max_extent}, Rect{0, 0, 1, max_extent}]
	for b in ok {
		l := t.layout(b, 0)!
		assert problems(l, b) == ''
	}
	bad := [Rect{0, 0, max_extent + 1, 5}, Rect{0, 0, 5, max_extent + 1}, Rect{0, 0, -1, 5},
		Rect{0, 0, 5, -1}, Rect{max_extent + 1, 0, 5, 5}, Rect{-max_extent - 1, 0, 5, 5},
		Rect{0, max_extent + 1, 5, 5}, Rect{0, -max_extent - 1, 5, 5}, Rect{min_int, 0, 5, 5},
		Rect{0, max_int, 5, 5}, Rect{0, 0, max_int, 5}, Rect{0, 0, 5, min_int}, Rect{0, 0, 0, 5},
		Rect{0, 0, 5, 0}, Rect{0, 0, 0, 0}]
	for b in bad {
		failed := layout_fails(t, b, 0)
		assert failed
	}
	for inset in [0, 1, max_extent] {
		l := t.layout(Rect{0, 0, 9, 9}, inset)!
		assert l.tiles.len == 2
	}
	for inset in [-1, max_extent + 1, min_int, max_int] {
		failed := layout_fails(t, Rect{0, 0, 9, 9}, inset)
		assert failed
	}
}

fn test_empty_map_layout() {
	t := new(Options{})!
	for b in [Rect{0, 0, 0, 0}, Rect{3, -4, 10, 0},
		Rect{-max_extent, max_extent, max_extent, max_extent}] {
		l := t.layout(b, 0)!
		assert l.tiles.len == 0
		assert l.total_weight == 0
		assert l.bounds == b
		assert l.hit_test(b.x, b.y) == none
	}
	for b in [Rect{0, 0, -1, 0}, Rect{0, 0, 0, -1}] {
		failed := layout_fails(t, b, 0)
		assert failed
	}
}

fn test_empty_map_checks_ranges() {
	t := new(Options{})!
	for b in [Rect{max_extent + 1, 0, 5, 5}, Rect{-max_extent - 1, 0, 5, 5},
		Rect{0, max_extent + 1, 5, 5}, Rect{0, -max_extent - 1, 5, 5}, Rect{0, 0, max_extent + 1, 5},
		Rect{0, 0, 5, max_extent + 1}] {
		failed := layout_fails(t, b, 0)
		assert failed
	}
	for inset in [-1, max_extent + 1] {
		failed := layout_fails(t, Rect{0, 0, 5, 5}, inset)
		assert failed
	}
}

fn test_layout_keeps_bounds() {
	b := Rect{10, 20, 30, 40}
	l := mk([i64(1), 2])!.layout(b, 0)!
	assert l.bounds == b
	assert l.tiles.len == 2
}

fn test_golden_pair() {
	t := mk([i64(1), 1])!
	l := t.layout(Rect{0, 0, 100, 50}, 0)!
	assert l.total_weight == 2
	assert l.tiles[0].rect == Rect{0, 0, 50, 50}
	assert l.tiles[1].rect == Rect{50, 0, 50, 50}
	assert l.tiles[0].inner == l.tiles[0].rect
}

fn test_golden_seven() {
	t := mk([i64(6), 6, 4, 3, 2, 2, 1])!
	l := t.layout(Rect{10, 20, 600, 400}, 0)!
	assert l.total_weight == 24
	want := [Rect{10, 20, 300, 200}, Rect{10, 220, 300, 200}, Rect{310, 20, 171, 233},
		Rect{481, 20, 129, 233}, Rect{310, 253, 120, 167}, Rect{430, 253, 120, 167},
		Rect{550, 253, 60, 167}]
	for i, w in want {
		assert l.tiles[i].rect == w
	}
}

fn test_golden_inset_and_orientation() {
	t := mk([i64(1), 1, 1])!
	l := t.layout(Rect{-5, 7, 10, 10}, 1)!
	assert l.tiles[0].rect == Rect{-5, 7, 7, 5}
	assert l.tiles[0].inner == Rect{-4, 8, 5, 3}
	assert l.tiles[1].rect == Rect{-5, 12, 7, 5}
	assert l.tiles[2].rect == Rect{2, 7, 3, 10}
	assert l.tiles[2].inner == Rect{3, 8, 1, 8}
	tall := mk([i64(5), 3, 1])!
	w := tall.layout(Rect{0, 0, 7, 3}, 0)!
	assert w.tiles[0].rect == Rect{0, 0, 4, 3}
	assert w.tiles[1].rect == Rect{4, 0, 2, 3}
	assert w.tiles[2].rect == Rect{6, 0, 1, 3}
	h := tall.layout(Rect{0, 0, 3, 7}, 0)!
	assert h.tiles[0].rect == Rect{0, 0, 3, 4}
	assert h.tiles[1].rect == Rect{0, 4, 2, 3}
	assert h.tiles[2].rect == Rect{2, 4, 1, 3}
}

fn test_equal_weights_make_squares() {
	t := mk([]i64{len: 16, init: 5})!
	l := t.layout(Rect{0, 0, 400, 400}, 0)!
	assert problems(l, Rect{0, 0, 400, 400}) == ''
	for tile in l.tiles {
		assert tile.rect.width == 100
		assert tile.rect.height == 100
	}
	assert l.tiles[0].rect.x == 0
	assert l.tiles[0].rect.y == 0
}

fn test_descending_order_and_insertion_order_output() {
	t := mk([i64(1), 9, 5])!
	l := t.layout(Rect{0, 0, 90, 90}, 0)!
	assert l.tiles[0].id == 'i0'
	assert l.tiles[1].id == 'i1'
	assert l.tiles[2].id == 'i2'
	assert l.tiles[1].label == 'L1'
	assert l.tiles[1].weight == 9
	assert l.tiles[1].rect.x == 0
	assert l.tiles[1].rect.y == 0
	area := fn (r Rect) i64 {
		return i64(r.width) * i64(r.height)
	}
	assert area(l.tiles[1].rect) > area(l.tiles[2].rect)
	assert area(l.tiles[2].rect) > area(l.tiles[0].rect)
	assert l.total_weight == 15
}

fn test_extreme_weights() {
	t := mk([i64(1), max_weight])!
	b := Rect{0, 0, max_extent, max_extent}
	l := t.layout(b, 0)!
	assert problems(l, b) == ''
	assert l.total_weight == max_weight + 1
	big := i64(l.tiles[1].rect.width) * i64(l.tiles[1].rect.height)
	small := i64(l.tiles[0].rect.width) * i64(l.tiles[0].rect.height)
	assert big == i64(max_extent) * i64(max_extent)
	assert small == 0
	flipped := mk([max_weight, 1])!
	f := flipped.layout(Rect{0, 0, 17, 5}, 0)!
	assert problems(f, Rect{0, 0, 17, 5}) == ''
	assert f.tiles[0].rect.x == 0
	one := mk([i64(1), 999])!
	o := one.layout(Rect{0, 0, 1000, 1}, 0)!
	assert o.tiles[0].rect == Rect{999, 0, 1, 1}
	assert o.tiles[1].rect == Rect{0, 0, 999, 1}
	// 1 of 2000 parts is worth 500 pixels here, but the first strip rounds 999.5 up to 1000.
	light := mk([i64(1999), 1])!
	r := light.layout(Rect{0, 0, 1000, 1000}, 0)!
	assert r.tiles[0].rect == Rect{0, 0, 1000, 1000}
	assert r.tiles[1].rect == Rect{1000, 0, 0, 1000}
}

fn test_max_items_at_max_extent() {
	t := mk([]i64{len: max_items_limit, init: max_weight})!
	b := Rect{-max_extent, max_extent, max_extent, max_extent}
	l := t.layout(b, 3)!
	assert l.tiles.len == max_items_limit
	assert l.total_weight == i64(max_items_limit) * max_weight
	assert problems(l, b) == ''
	mut lo := i64(max_extent) * i64(max_extent)
	mut hi := i64(0)
	for tile in l.tiles {
		a := i64(tile.rect.width) * i64(tile.rect.height)
		lo = if a < lo { a } else { lo }
		hi = if a > hi { a } else { hi }
	}
	assert lo * 4 > hi
	again := t.layout(b, 3)!
	assert same_layout(l, again)
}

fn test_more_items_than_pixels() {
	for b in [Rect{0, 0, 1, 1}, Rect{4, 4, 3, 1}, Rect{-2, 9, 2, 2}] {
		t := mk([i64(3), 1, 4, 1, 5, 9, 2, 6, 5, 3])!
		l := t.layout(b, 2)!
		assert problems(l, b) == ''
		mut hits := 0
		for y in b.y .. b.y + b.height {
			for x in b.x .. b.x + b.width {
				idx := l.hit_test(x, y) or { -1 }
				assert idx >= 0
				hits++
			}
		}
		assert hits == b.width * b.height
	}
}

fn test_inset_clamping() {
	t := mk([i64(1)])!
	b := Rect{10, 20, 9, 6}
	l0 := t.layout(b, 0)!
	assert l0.tiles[0].inner == b
	l1 := t.layout(b, 2)!
	assert l1.tiles[0].inner == Rect{12, 22, 5, 2}
	l2 := t.layout(b, 3)!
	assert l2.tiles[0].inner == Rect{13, 23, 3, 0}
	assert l2.tiles[0].inner.y == 23
	l3 := t.layout(b, 4)!
	assert l3.tiles[0].inner == Rect{14, 23, 1, 0}
	l4 := t.layout(b, 5)!
	assert l4.tiles[0].inner == Rect{14, 23, 0, 0}
	l5 := t.layout(b, max_extent)!
	assert l5.tiles[0].inner == Rect{14, 23, 0, 0}
	assert l5.tiles[0].rect == b
	even := t.layout(Rect{0, 0, 8, 8}, 4)!
	assert even.tiles[0].inner == Rect{4, 4, 0, 0}
	almost := t.layout(Rect{0, 0, 8, 8}, 3)!
	assert almost.tiles[0].inner == Rect{3, 3, 2, 2}
}

fn test_dense_grid_hit_test() {
	sets := [[i64(1), 1, 1, 1], [i64(50), 20, 10, 5, 1], [i64(7), 7, 7], [max_weight, 1, 1, 1000],
		[i64(9), 8, 7, 6, 5, 4, 3, 2, 1]]
	b := Rect{5, -3, 64, 48}
	for ws in sets {
		t := mk(ws)!
		l := t.layout(b, 1)!
		assert problems(l, b) == ''
		mut counts := []int{len: 64 * 48}
		for tile in l.tiles {
			for y in tile.rect.y .. tile.rect.y + tile.rect.height {
				for x in tile.rect.x .. tile.rect.x + tile.rect.width {
					counts[(y - b.y) * 64 + (x - b.x)]++
				}
			}
		}
		for y in 0 .. 48 {
			for x in 0 .. 64 {
				assert counts[y * 64 + x] == 1
				idx := l.hit_test(b.x + x, b.y + y) or { -1 }
				assert idx >= 0
				r := l.tiles[idx].rect
				assert b.x + x >= r.x && b.x + x < r.x + r.width
				assert b.y + y >= r.y && b.y + y < r.y + r.height
			}
		}
	}
}

fn test_hit_test_outside() {
	t := mk([i64(1), 2, 3])!
	b := Rect{10, 10, 20, 20}
	l := t.layout(b, 0)!
	assert l.hit_test(9, 10) == none
	assert l.hit_test(10, 9) == none
	assert l.hit_test(30, 10) == none
	assert l.hit_test(10, 30) == none
	assert l.hit_test(min_int, min_int) == none
	assert l.hit_test(max_int, max_int) == none
	assert l.hit_test(min_int, 15) == none
	assert l.hit_test(15, max_int) == none
	assert l.hit_test(29, 29) != none
	assert l.hit_test(10, 10) != none
	empty := Layout{}
	assert empty.hit_test(0, 0) == none
	assert empty.tile_by_id('i0') == none
}

fn one_tile(r Rect) Layout {
	return Layout{
		bounds: r
		tiles:  [Tile{
			rect: r
		}]
	}
}

// Layout is public, so callers can build rects that `layout` never returns.
fn test_hit_test_extreme_coords() {
	right := one_tile(Rect{max_int, 0, 1, 1})
	assert (right.hit_test(max_int, 0) or { -1 }) == 0
	assert right.hit_test(max_int - 1, 0) == none
	assert right.hit_test(max_int, 1) == none
	assert right.hit_test(min_int, 0) == none
	low := one_tile(Rect{0, max_int, 1, 1})
	assert (low.hit_test(0, max_int) or { -1 }) == 0
	assert low.hit_test(0, max_int - 1) == none
	assert low.hit_test(1, max_int) == none
	assert low.hit_test(0, min_int) == none
	// The far edge is min_int + max_int, which is -1, so -2 is the last pixel on each axis.
	huge := one_tile(Rect{min_int, min_int, max_int, max_int})
	assert (huge.hit_test(min_int, min_int) or { -1 }) == 0
	assert (huge.hit_test(-2, -2) or { -1 }) == 0
	assert huge.hit_test(-1, -2) == none
	assert huge.hit_test(-2, -1) == none
	assert huge.hit_test(0, 0) == none
	// A signed offset from min_int to max_int would wrap to -1 and count as inside.
	assert huge.hit_test(max_int, min_int) == none
	assert huge.hit_test(min_int, max_int) == none
}

fn test_tile_by_id() {
	t := mk([i64(1), 2, 3])!
	l := t.layout(Rect{0, 0, 30, 30}, 0)!
	tile := l.tile_by_id('i1') or { Tile{} }
	assert tile.id == 'i1'
	assert tile.weight == 2
	assert tile.rect == l.tiles[1].rect
	assert l.tile_by_id('zz') == none
	assert l.tile_by_id('') == none
	mut named := new(Options{})!
	named.add(Item{ id: 'src', label: 'Sources', weight: 3 })!
	named.add(Item{ id: 'doc', label: 'Docs', weight: 1 })!
	nl := named.layout(Rect{0, 0, 80, 40}, 1)!
	doc := nl.tile_by_id('doc') or { Tile{} }
	assert doc.inner == Rect{61, 1, 18, 38}
	assert doc == Tile{'doc', 'Docs', 1, Rect{60, 0, 20, 40}, Rect{61, 1, 18, 38}}
}

fn test_layout_is_repeatable_and_copy_stable() {
	a := mk([i64(5), 3, 8, 1, 1, 13])!
	b := Rect{-7, 3, 123, 77}
	l1 := a.layout(b, 2)!
	l2 := a.layout(b, 2)!
	assert same_layout(l1, l2)
	mut c := a
	c.add(Item{ id: 'z', weight: 2 })!
	l3 := a.layout(b, 2)!
	assert same_layout(l1, l3)
	assert l1.tiles.len == 6
	mut shuffled := new(Options{})!
	for it in a.items() {
		shuffled.add(it)!
	}
	l4 := shuffled.layout(b, 2)!
	assert same_layout(l1, l4)
}

fn test_random_oracle() {
	mut r := Rng{
		s: 0x9e3779b97f4a7c15
	}
	extents := [8, 64, 500, max_extent]
	for _ in 0 .. 2000 {
		n := 1 + r.below(24)
		mode := r.below(3)
		mut t := new(Options{ max_items: 64 })!
		mut total := i64(0)
		for i in 0 .. n {
			w := match mode {
				0 { i64(1 + r.below(10)) }
				1 { i64(1 + r.below(1000)) }
				else { i64(1 + r.below(1_000_000_000)) }
			}
			total += w
			t.add(Item{ id: 'k${i}', label: 'n${i}', weight: w })!
		}
		ext := extents[r.below(4)]
		b := Rect{r.below(2 * max_extent + 1) - max_extent, r.below(2 * max_extent + 1) - max_extent, 1 +
			r.below(ext), 1 + r.below(ext)}
		inset := if r.below(2) == 0 { 0 } else { r.below(40) }
		l := t.layout(b, inset)!
		msg := problems(l, b)
		assert msg == ''
		assert l.tiles.len == n
		assert l.total_weight == total
		for i, tile in l.tiles {
			assert tile.id == 'k${i}'
			assert tile.rect.width >= 0
			assert tile.rect.height >= 0
		}
		again := t.layout(b, inset)!
		assert same_layout(l, again)
	}
}

fn test_private_state_invariants() {
	item := Item{
		id:     'a'
		weight: 1
	}
	mut no_flag := TreeMap{
		max_items: 5
	}
	f1 := add_fails(mut no_flag, item)
	assert f1
	mut no_cap := TreeMap{
		initialized: true
	}
	f2 := add_fails(mut no_cap, item)
	assert f2
	mut over_cap := TreeMap{
		initialized: true
		max_items:   max_items_limit + 1
	}
	f3 := add_fails(mut over_cap, item)
	assert f3
	f4 := layout_fails(over_cap, Rect{0, 0, 4, 4}, 0)
	assert f4
	mut good := TreeMap{
		initialized: true
		max_items:   max_items_limit
	}
	good.add(item)!
	assert good.items().len == 1
}

fn test_tie_orientation_and_pixel_starved_strips() {
	t := mk([i64(3), 1])!
	sq := t.layout(Rect{0, 0, 40, 40}, 0)!
	assert sq.tiles[0].rect == Rect{0, 0, 30, 40}
	assert sq.tiles[1].rect == Rect{30, 0, 10, 40}
	tall := t.layout(Rect{0, 0, 40, 41}, 0)!
	assert tall.tiles[0].rect == Rect{0, 0, 40, 31}
	assert tall.tiles[1].rect == Rect{0, 31, 40, 10}
	many := mk([]i64{len: 1024, init: 1})!
	b := Rect{0, 0, 10, 10}
	l := many.layout(b, 0)!
	assert problems(l, b) == ''
	mut covered := 0
	for tile in l.tiles {
		covered += tile.rect.width * tile.rect.height
	}
	assert covered == 100
}

fn rects_of(ws []i64, b Rect) ![]Rect {
	l := mk(ws)!.layout(b, 0)!
	assert problems(l, b) == ''
	return l.tiles.map(it.rect)
}

fn test_rounding_tie_and_floor_goldens() {
	got := rects_of([i64(7), 6, 10, 5, 12, 4, 11], Rect{0, 0, 4, 5})!
	want := [Rect{0, 4, 2, 1}, Rect{2, 2, 1, 2}, Rect{0, 2, 2, 2}, Rect{3, 2, 1, 2}, Rect{0, 0, 2, 2},
		Rect{2, 4, 2, 1}, Rect{2, 0, 2, 2}]
	assert got == want
	starved := rects_of([i64(10), 3, 1, 12, 3, 1, 3], Rect{0, 0, 3, 2})!
	want2 := [Rect{0, 1, 2, 1}, Rect{2, 0, 1, 1}, Rect{3, 1, 0, 1}, Rect{0, 0, 2, 1}, Rect{2, 1, 1, 1},
		Rect{3, 1, 0, 1}, Rect{3, 1, 0, 1}]
	assert starved == want2
	// The third item joins because 24:15 beats the 40:18 of the longest tile of the first two.
	longest := rects_of([i64(2), 1, 1, 1, 1, 1, 1, 1, 1], Rect{0, 0, 60, 60})!
	want3 := [Rect{0, 0, 24, 30}, Rect{0, 30, 24, 15}, Rect{0, 45, 24, 15}, Rect{24, 0, 18, 20},
		Rect{42, 0, 18, 20}, Rect{24, 20, 18, 20}, Rect{42, 20, 18, 20}, Rect{24, 40, 18, 20},
		Rect{42, 40, 18, 20}]
	assert longest == want3
}
