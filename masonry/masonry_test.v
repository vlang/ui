module masonry

import x.json2

fn base_opts() Options {
	return Options{
		container_width: 400
		min_col_width:   100
		col_gutter:      10
		row_gutter:      5
		padding:         5
	}
}

fn must_new(o Options) Wall {
	return new(o) or { panic('new failed') }
}

fn expect_new(o Options, want string) {
	mut got := ''
	new(o) or { got = err.msg() }
	assert got == want
}

fn expect_add(mut w Wall, c Card, want string) {
	mut got := ''
	w.add(c) or { got = err.msg() }
	assert got == want
}

fn expect_upd(mut w Wall, id string, h int, want string) {
	mut got := ''
	w.update_height(id, h) or { got = err.msg() }
	assert got == want
}

fn expect_width(mut w Wall, n int, want string) {
	mut got := ''
	w.set_width(n) or { got = err.msg() }
	assert got == want
}

// expect_rm checks remove: want is 'found', 'missing' or the error message.
fn expect_rm(mut w Wall, id string, want string) {
	mut got := ''
	found := w.remove(id) or {
		got = err.msg()
		false
	}
	if got == '' {
		got = if found { 'found' } else { 'missing' }
	}
	assert got == want
}

fn add_ok(mut w Wall, id string, h int, span int) {
	w.add(Card{ id: id, height: h, col_span: span }) or { panic('add failed') }
}

fn lay(w Wall) Layout {
	return w.layout() or { panic('layout failed') }
}

fn ids_of(ps []Placement) string {
	mut out := ''
	n := ps.len
	for i in 0 .. n {
		out += ps[i].id + ','
	}
	return out
}

fn wall_ids(w Wall) string {
	return ids_of(lay(w).placements)
}

// vis returns visible ids joined by commas, or the error message.
fn vis(w Wall, a i64, b i64) string {
	ps := w.visible_in_y(a, b) or { return err.msg() }
	return ids_of(ps)
}

// hit returns the hit id, or the error message on a miss.
fn hit(w Wall, x int, y i64) string {
	return w.hit_test(x, y) or { err.msg() }
}

fn utf8(cp int) string {
	mut b := []u8{}
	if cp < 0x80 {
		b << u8(cp)
	} else if cp < 0x800 {
		b << u8(0xC0 | (cp >> 6))
		b << u8(0x80 | (cp & 0x3F))
	} else if cp < 0x10000 {
		b << u8(0xE0 | (cp >> 12))
		b << u8(0x80 | ((cp >> 6) & 0x3F))
		b << u8(0x80 | (cp & 0x3F))
	} else {
		b << u8(0xF0 | (cp >> 18))
		b << u8(0x80 | ((cp >> 12) & 0x3F))
		b << u8(0x80 | ((cp >> 6) & 0x3F))
		b << u8(0x80 | (cp & 0x3F))
	}
	return b.bytestr()
}

struct Rng {
mut:
	s u64
}

fn (mut r Rng) below(n int) int {
	r.s = r.s * u64(i64(6364136223846793005)) + u64(i64(1442695040888963407))
	return int((r.s >> 33) % u64(n))
}

fn test_limits_are_exact() {
	assert max_items_limit == 4096
	assert max_cols_limit == 64
	assert max_dim_limit == 1000000
	assert max_gutter_limit == 512
	assert max_id_bytes == 64
}

fn test_options_each_rule_alone() {
	b := base_opts()
	expect_new(b, '')
	expect_new(Options{ ...b, container_width: 0 }, 'masonry: invalid container width')
	expect_new(Options{ ...b, container_width: -1 }, 'masonry: invalid container width')
	expect_new(Options{ ...b, container_width: min_int }, 'masonry: invalid container width')
	expect_new(Options{ ...b, container_width: 1_000_001 }, 'masonry: invalid container width')
	expect_new(Options{ ...b, container_width: max_int }, 'masonry: invalid container width')
	expect_new(Options{ ...b, min_col_width: 0 }, 'masonry: invalid min column width')
	expect_new(Options{ ...b, min_col_width: -1 }, 'masonry: invalid min column width')
	expect_new(Options{ ...b, min_col_width: min_int }, 'masonry: invalid min column width')
	expect_new(Options{ ...b, min_col_width: 1_000_001 }, 'masonry: invalid min column width')
	expect_new(Options{ ...b, min_col_width: max_int }, 'masonry: invalid min column width')
	expect_new(Options{ ...b, max_cols: 0 }, 'masonry: invalid max columns')
	expect_new(Options{ ...b, max_cols: -1 }, 'masonry: invalid max columns')
	expect_new(Options{ ...b, max_cols: min_int }, 'masonry: invalid max columns')
	expect_new(Options{ ...b, max_cols: 65 }, 'masonry: invalid max columns')
	expect_new(Options{ ...b, max_cols: max_int }, 'masonry: invalid max columns')
	expect_new(Options{ ...b, col_gutter: -1 }, 'masonry: invalid column gutter')
	expect_new(Options{ ...b, col_gutter: min_int }, 'masonry: invalid column gutter')
	expect_new(Options{ ...b, col_gutter: 513 }, 'masonry: invalid column gutter')
	expect_new(Options{ ...b, col_gutter: max_int }, 'masonry: invalid column gutter')
	expect_new(Options{ ...b, row_gutter: -1 }, 'masonry: invalid row gutter')
	expect_new(Options{ ...b, row_gutter: min_int }, 'masonry: invalid row gutter')
	expect_new(Options{ ...b, row_gutter: 513 }, 'masonry: invalid row gutter')
	expect_new(Options{ ...b, row_gutter: max_int }, 'masonry: invalid row gutter')
	expect_new(Options{ ...b, padding: -1 }, 'masonry: invalid padding')
	expect_new(Options{ ...b, padding: min_int }, 'masonry: invalid padding')
	expect_new(Options{ ...b, padding: 513, container_width: 5000 }, 'masonry: invalid padding')
	expect_new(Options{ ...b, padding: max_int }, 'masonry: invalid padding')
}

fn test_options_inner_width_rule() {
	// Every field is in range here; only inner width (container - 2*padding) varies.
	b := base_opts()
	expect_new(Options{ ...b, container_width: 10 }, 'masonry: inner width too small')
	expect_new(Options{ ...b, container_width: 9 }, 'masonry: inner width too small')
	expect_new(Options{ ...b, container_width: 11 }, '')
}

fn test_options_inclusive_extremes_accepted() {
	expect_new(Options{
		container_width: 1_000_000
		min_col_width:   1_000_000
		max_cols:        64
		col_gutter:      512
		row_gutter:      512
		padding:         512
	}, '')
	expect_new(Options{
		container_width: 1
		min_col_width:   1
		max_cols:        1
	}, '')
}

fn test_default_max_cols() {
	assert Options{}.max_cols == 64
	mut w := must_new(Options{
		container_width: 1000
		min_col_width:   1
	})
	assert lay(w).col_count == 64
	w = must_new(Options{
		container_width: 1000
		min_col_width:   1
		max_cols:        3
	})
	assert lay(w).col_count == 3
}

fn test_card_each_rule_alone() {
	mut w := must_new(base_opts())
	expect_add(mut w, Card{ id: 'a', height: 0 }, 'masonry: invalid height')
	expect_add(mut w, Card{ id: 'a', height: -1 }, 'masonry: invalid height')
	expect_add(mut w, Card{ id: 'a', height: min_int }, 'masonry: invalid height')
	expect_add(mut w, Card{ id: 'a', height: 1_000_001 }, 'masonry: invalid height')
	expect_add(mut w, Card{ id: 'a', height: max_int }, 'masonry: invalid height')
	expect_add(mut w, Card{ id: 'a', height: 5, col_span: 0 }, 'masonry: invalid column span')
	expect_add(mut w, Card{ id: 'a', height: 5, col_span: -1 }, 'masonry: invalid column span')
	expect_add(mut w, Card{ id: 'a', height: 5, col_span: 65 }, 'masonry: invalid column span')
	expect_add(mut w, Card{ id: 'a', height: 5, col_span: min_int }, 'masonry: invalid column span')
	expect_add(mut w, Card{ id: 'a', height: 5, col_span: max_int }, 'masonry: invalid column span')
	expect_add(mut w, Card{ id: '', height: 5 }, 'masonry: invalid id')
	assert w.len() == 0
	expect_add(mut w, Card{ id: 'a', height: 1_000_000, col_span: 64 }, '')
	expect_add(mut w, Card{ id: 'b', height: 1 }, '')
	assert w.len() == 2
}

fn test_id_length_bounds() {
	mut w := must_new(base_opts())
	expect_add(mut w, Card{ id: 'x'.repeat(64), height: 5 }, '')
	expect_add(mut w, Card{ id: 'x'.repeat(65), height: 5 }, 'masonry: invalid id')
	expect_add(mut w, Card{ id: 'y'.repeat(200), height: 5 }, 'masonry: invalid id')
	euro := utf8(0x20AC).repeat(21) // 63 bytes
	expect_add(mut w, Card{ id: euro, height: 5 }, '')
	expect_add(mut w, Card{ id: euro + 'a', height: 5 }, '') // 64 bytes
	expect_add(mut w, Card{ id: euro + 'ab', height: 5 }, 'masonry: invalid id') // 65 bytes
	assert w.len() == 3
}

fn id_cp_ok(cp int, blocked []int) bool {
	if cp < 0x21 || (cp >= 0x7F && cp <= 0xA0) || (cp >= 0xD800 && cp <= 0xDFFF) {
		return false
	}
	if cp >= 0x2000 && cp <= 0x200A {
		return false
	}
	n := blocked.len
	for i in 0 .. n {
		if blocked[i] == cp {
			return false
		}
	}
	return true
}

fn test_id_every_code_point() {
	// 12 bidi controls, then White_Space above Latin-1 outside U+2000..U+200A.
	blocked := [0x061C, 0x200E, 0x200F, 0x202A, 0x202B, 0x202C, 0x202D, 0x202E, 0x2066, 0x2067,
		0x2068, 0x2069, 0x1680, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000]
	limit := 0x110000
	mut rejected := 0
	for cp in 0 .. limit {
		got := valid_id(utf8(cp))
		want := id_cp_ok(cp, blocked)
		assert got == want
		if !got {
			rejected++
		}
	}
	// 33 (C0 + space) + 34 (DEL, C1, NBSP) + 2048 surrogates + 29 listed above.
	assert rejected == 33 + 34 + 2048 + 29
	assert valid_id('a' + utf8(0x1F600) + 'z')
}

fn test_id_malformed_utf8() {
	bad := [
		[u8(0x80)],
		[u8(0xBF)],
		[u8(0xC0), 0x80],
		[u8(0xC1), 0xBF],
		[u8(0xC0), 0xA1],
		[u8(0xC1), 0xA1],
		[u8(0xC2)],
		[u8(0xC2), 0x41],
		[u8(0xE0), 0x80, 0x80],
		[u8(0xE0), 0x9F, 0xBF],
		[u8(0xE2), 0x82],
		[u8(0xE2), 0x82, 0x41],
		[u8(0xED), 0xA0, 0x80],
		[u8(0xED), 0xBF, 0xBF],
		[u8(0xF0), 0x80, 0x80, 0x80],
		[u8(0xF0), 0x8F, 0xBF, 0xBF],
		[u8(0xF0), 0x9F, 0x98],
		[u8(0xF0), 0x9F, 0x98, 0xC0],
		[u8(0xF4), 0x90, 0x80, 0x80],
		[u8(0xF5), 0x80, 0x80, 0x80],
		[u8(0xF8), 0x88, 0x80, 0x80, 0x80],
		[u8(0xF8), 0xBF, 0xBF, 0xBF],
		[u8(0xFB), 0xBF, 0xBF, 0xBF],
		[u8(0xFF)],
		[u8(0x61), 0x80],
		[u8(0xEF), 0xBF, 0xC0],
		[u8(0x61), 0x00],
	]
	for b in bad {
		assert !valid_id(b.bytestr())
	}
	assert valid_id([u8(0xC2), 0xA1].bytestr())
	assert valid_id([u8(0xE0), 0xA0, 0x80].bytestr())
	assert valid_id([u8(0xED), 0x9F, 0xBF].bytestr())
	assert valid_id([u8(0xF0), 0x90, 0x80, 0x80].bytestr())
	assert valid_id([u8(0xF4), 0x8F, 0xBF, 0xBF].bytestr())
}

fn test_errors_never_echo_input() {
	mut w := must_new(base_opts())
	secret := 'sec\nret'
	expect_add(mut w, Card{ id: secret, height: 5 }, 'masonry: invalid id')
	expect_upd(mut w, secret, 5, 'masonry: invalid id')
	expect_rm(mut w, secret, 'masonry: invalid id')
	expect_add(mut w, Card{ id: 'unique-token', height: 5 }, '')
	expect_add(mut w, Card{ id: 'unique-token', height: 5 }, 'masonry: duplicate id')
	expect_upd(mut w, 'other-token', 5, 'masonry: unknown id')
}

fn test_add_duplicate_and_capacity() {
	mut w := must_new(Options{
		container_width: 1000
		min_col_width:   10
	})
	add_ok(mut w, 'dup', 5, 1)
	expect_add(mut w, Card{ id: 'dup', height: 9 }, 'masonry: duplicate id')
	assert w.len() == 1
	limit := max_items_limit
	for i in 1 .. limit {
		add_ok(mut w, 'c${i}', 1 + i % 50, 1 + i % 3)
	}
	assert w.len() == 4096
	expect_add(mut w, Card{ id: 'extra', height: 5 }, 'masonry: too many items')
	assert w.len() == 4096
	expect_rm(mut w, 'c7', 'found')
	expect_add(mut w, Card{ id: 'extra', height: 5 }, '')
	assert w.len() == 4096
}

fn test_update_height_rules() {
	mut w := must_new(base_opts())
	add_ok(mut w, 'a', 10, 1)
	expect_upd(mut w, 'a', 20, '')
	assert lay(w).placements[0].height == 20
	expect_upd(mut w, 'a', 0, 'masonry: invalid height')
	expect_upd(mut w, 'a', -1, 'masonry: invalid height')
	expect_upd(mut w, 'a', min_int, 'masonry: invalid height')
	expect_upd(mut w, 'a', 1_000_001, 'masonry: invalid height')
	expect_upd(mut w, 'a', max_int, 'masonry: invalid height')
	expect_upd(mut w, 'zz', 5, 'masonry: unknown id')
	expect_upd(mut w, '', 5, 'masonry: invalid id')
	assert lay(w).placements[0].height == 20
	expect_upd(mut w, 'a', 1_000_000, '')
	assert lay(w).placements[0].height == 1_000_000
}

fn test_remove_semantics() {
	mut w := must_new(base_opts())
	add_ok(mut w, 'a', 10, 1)
	add_ok(mut w, 'b', 10, 1)
	add_ok(mut w, 'c', 10, 1)
	expect_rm(mut w, 'nope', 'missing')
	assert w.len() == 3
	expect_rm(mut w, 'b', 'found')
	assert wall_ids(w) == 'a,c,'
	expect_rm(mut w, '', 'masonry: invalid id')
	expect_rm(mut w, 'b', 'missing')
	assert w.len() == 2
}

fn test_set_width_and_clear() {
	mut w := must_new(base_opts())
	add_ok(mut w, 'a', 10, 1)
	assert lay(w).col_count == 3
	expect_width(mut w, 100, '')
	assert lay(w).col_count == 1
	expect_width(mut w, 0, 'masonry: invalid container width')
	expect_width(mut w, 10, 'masonry: inner width too small')
	expect_width(mut w, 1_000_001, 'masonry: invalid container width')
	expect_width(mut w, max_int, 'masonry: invalid container width')
	assert lay(w).col_count == 1
	expect_width(mut w, 1_000_000, '')
	w.clear() or { panic('clear failed') }
	assert w.len() == 0
	assert lay(w).placements.len == 0
	assert lay(w).content_height == 10
}

fn test_column_tracks_and_remainder() {
	// inner 390, 3 columns, avail 370: base 123 and one extra pixel on column 0.
	mut w := must_new(base_opts())
	add_ok(mut w, 'a', 10, 1)
	add_ok(mut w, 'b', 10, 1)
	add_ok(mut w, 'c', 10, 1)
	l := lay(w)
	assert l.col_count == 3
	assert l.col_width == 123
	assert l.content_height == 5 + 10 + 5
	assert l.placements[0].x == 5
	assert l.placements[0].width == 124
	assert l.placements[1].x == 139
	assert l.placements[1].width == 123
	assert l.placements[2].x == 272
	assert l.placements[2].width == 123
}

fn test_remainder_goes_to_first_columns() {
	mut w := must_new(Options{
		container_width: 103
		min_col_width:   10
		col_gutter:      1
	})
	ids := ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i']
	for id in ids {
		add_ok(mut w, id, 1, 1)
	}
	l := lay(w)
	// 9 columns, avail 95: five 11 px columns then four 10 px columns.
	assert l.col_count == 9
	assert l.col_width == 10
	mut x := 0
	for i in 0 .. 9 {
		assert l.placements[i].col == i
		assert l.placements[i].x == x
		want := if i < 5 { 11 } else { 10 }
		assert l.placements[i].width == want
		x += want + 1
	}
	assert x - 1 == 103
}

fn test_columns_fill_inner_width() {
	paddings := [0, 3, 7]
	minimums := [1, 4, 17]
	gutters := [0, 1, 6]
	np := paddings.len
	nm := minimums.len
	ng := gutters.len
	for cw in 20 .. 260 {
		for a in 0 .. np {
			for b in 0 .. nm {
				for c in 0 .. ng {
					o := Options{
						container_width: cw
						min_col_width:   minimums[b]
						max_cols:        9
						col_gutter:      gutters[c]
						padding:         paddings[a]
					}
					mut w := must_new(o)
					l0 := lay(w)
					k := l0.col_count
					assert k >= 1 && k <= 9
					for i in 0 .. k {
						add_ok(mut w, 'k${i}', 1 + i, 1)
					}
					add_ok(mut w, 'full', 1, 64)
					l := lay(w)
					assert l.placements.len == k + 1
					assert l.placements[0].x == o.padding
					for i in 1 .. k {
						prev := l.placements[i - 1]
						assert l.placements[i].x == prev.x + prev.width + o.col_gutter
						assert l.placements[i].width <= prev.width
						assert prev.width - l.placements[i].width <= 1
					}
					assert l.placements[k - 1].x + l.placements[k - 1].width == cw - o.padding
					full := l.placements[k]
					assert full.x == o.padding
					assert full.width == cw - 2 * o.padding
					assert full.col_span == k
				}
			}
		}
	}
}

fn test_responsive_count_boundaries() {
	// 2*padding + k*min + (k-1)*gutter <= container_width.
	exact := 2 * 5 + 3 * 100 + 2 * 10
	o := Options{
		container_width: exact
		min_col_width:   100
		col_gutter:      10
		padding:         5
	}
	assert lay(must_new(o)).col_count == 3
	assert lay(must_new(Options{ ...o, container_width: exact - 1 })).col_count == 2
	assert lay(must_new(Options{ ...o, container_width: exact + 1 })).col_count == 3
	narrow := must_new(Options{ ...o, container_width: 11, min_col_width: 500 })
	assert lay(narrow).col_count == 1
	assert lay(narrow).col_width == 1
	capped := must_new(Options{ ...o, container_width: 5000, max_cols: 2 })
	assert lay(capped).col_count == 2
}

fn test_shortest_column_and_tie_break() {
	mut w := must_new(Options{
		container_width: 300
		min_col_width:   100
	})
	add_ok(mut w, 'a', 50, 1)
	add_ok(mut w, 'b', 30, 1)
	add_ok(mut w, 'c', 40, 1)
	add_ok(mut w, 'd', 10, 1)
	add_ok(mut w, 'e', 10, 1)
	l := lay(w)
	assert l.placements[0].col == 0
	assert l.placements[1].col == 1
	assert l.placements[2].col == 2
	// Heights are 50, 30, 40: d takes the shortest column, then e ties cols 1 and 2.
	assert l.placements[3].col == 1
	assert l.placements[3].y == 30
	assert l.placements[4].col == 1
	assert l.placements[4].y == 40
	assert l.content_height == 50
}

fn test_span_placement_and_narrowing() {
	mut w := must_new(Options{
		container_width: 320
		min_col_width:   100
		col_gutter:      10
		row_gutter:      4
	})
	add_ok(mut w, 'a', 20, 1)
	add_ok(mut w, 'wide', 10, 2)
	add_ok(mut w, 'all', 10, 64)
	add_ok(mut w, 'b', 10, 1)
	l := lay(w)
	assert l.col_count == 3
	assert l.placements[0].y == 0
	// wide: columns 0-1 start at y=24 but columns 1-2 start at 0.
	assert l.placements[1].col == 1
	assert l.placements[1].y == 0
	assert l.placements[1].col_span == 2
	assert l.placements[1].x == 110
	assert l.placements[1].width == 210
	// all: span narrowed from 64 to 3, y = max(24, 14, 14).
	assert l.placements[2].col_span == 3
	assert l.placements[2].y == 24
	assert l.placements[2].x == 0
	assert l.placements[2].width == 320
	assert l.placements[3].y == 38
	assert l.placements[3].col == 0
	assert l.content_height == 48
}

fn test_span_ties_choose_leftmost_start() {
	mut w := must_new(Options{
		container_width: 400
		min_col_width:   100
	})
	add_ok(mut w, 'p', 10, 2)
	add_ok(mut w, 'q', 10, 2)
	l := lay(w)
	assert l.placements[0].col == 0
	assert l.placements[1].col == 2
	assert l.placements[1].x == 200
}

fn test_huge_heights_do_not_overflow_32_bits() {
	mut w := must_new(Options{
		container_width: 200
		min_col_width:   200
		row_gutter:      512
		padding:         62
	})
	limit := max_items_limit
	for i in 0 .. limit {
		add_ok(mut w, 'h${i}', 1_000_000, 1)
	}
	step := i64(1_000_512)
	l := lay(w)
	assert l.col_count == 1
	assert l.placements[4095].y == i64(62) + i64(4095) * step
	assert l.placements[4095].y > i64(2147483647)
	assert l.content_height == l.placements[4095].y + i64(1_000_000) + i64(62)
	assert hit(w, 62, l.placements[4095].y + i64(999_999)) == 'h4095'
	assert hit(w, 62, l.placements[4095].y + i64(1_000_000)) == 'masonry: no card at point'
	a := i64(4_000_000_000)
	b := i64(4_100_000_000)
	mut want := 0
	for i in 0 .. limit {
		y := i64(62) + i64(i) * step
		if y < b && y + i64(1_000_000) > a {
			want++
		}
	}
	got := w.visible_in_y(a, b) or { panic('visible failed') }
	assert got.len == want
	assert want > 90
}

fn test_visible_range_rules() {
	mut w := must_new(Options{
		container_width: 100
		min_col_width:   100
	})
	add_ok(mut w, 'a', 10, 1)
	add_ok(mut w, 'b', 10, 1)
	assert vis(w, 0, 10) == 'a,'
	assert vis(w, 9, 11) == 'a,b,'
	assert vis(w, 10, 20) == 'b,'
	assert vis(w, 20, 30) == ''
	assert vis(w, -100, 0) == ''
	assert vis(w, min_i64, max_i64) == 'a,b,'
	assert vis(w, 5, 5) == ''
	assert vis(w, max_i64, max_i64) == ''
	assert vis(w, 6, 5) == 'masonry: invalid y range'
	assert vis(w, max_i64, min_i64) == 'masonry: invalid y range'
}

fn test_hit_test_edges() {
	mut w := must_new(Options{
		container_width: 210
		min_col_width:   100
		col_gutter:      10
	})
	add_ok(mut w, 'a', 10, 1)
	add_ok(mut w, 'b', 10, 1)
	miss := 'masonry: no card at point'
	assert hit(w, 0, 0) == 'a'
	assert hit(w, 99, 9) == 'a'
	assert hit(w, 110, 0) == 'b'
	assert hit(w, 209, 9) == 'b'
	assert hit(w, 100, 0) == miss
	assert hit(w, 109, 5) == miss
	assert hit(w, 210, 0) == miss
	assert hit(w, -1, 0) == miss
	assert hit(w, 0, 10) == miss
	assert hit(w, 0, -1) == miss
	assert hit(w, min_int, 0) == miss
	assert hit(w, max_int, 0) == miss
	assert hit(w, 0, min_i64) == miss
	assert hit(w, 0, max_i64) == miss
}

fn test_zero_wall_fails_closed() {
	mut w := Wall{}
	dead := 'masonry: wall not initialized'
	assert w.len() == 0
	expect_add(mut w, Card{ id: 'a', height: 5 }, dead)
	expect_upd(mut w, 'a', 5, dead)
	expect_width(mut w, 100, dead)
	expect_rm(mut w, 'a', dead)
	mut cleared := ''
	w.clear() or { cleared = err.msg() }
	assert cleared == dead
	mut laid := ''
	w.layout() or { laid = err.msg() }
	assert laid == dead
	assert vis(w, 0, 1) == dead
	assert hit(w, 0, 0) == dead
	assert w.len() == 0
}

fn assert_dead(w Wall) {
	mut dup := w
	dead := 'masonry: wall not initialized'
	assert dup.len() == 0
	expect_add(mut dup, Card{ id: 'a', height: 5 }, dead)
	expect_rm(mut dup, 'a', dead)
	expect_width(mut dup, 100, dead)
	assert vis(dup, 0, 1) == dead
	assert hit(dup, 0, 0) == dead
}

fn test_forged_json_fails_closed() {
	forged := [
		'{}',
		'{"initialized":true}',
		'{"initialized":true,"opts":{"container_width":400,"min_col_width":100,"max_cols":4}}',
		'{"initialized":true,"cards":[{"id":"a","height":5,"col_span":1}]}',
		'{"initialized":true,"opts":{"container_width":400,"min_col_width":100,"max_cols":4},"cards":[{"id":"a","height":5,"col_span":1}]}',
		'{"opts":{"container_width":400,"min_col_width":100}}',
		'{"cards":[]}',
		'{"unknown":1}',
		'{"initialized":false}',
		'{"initialized":null}',
		'{"initialized":"yes","cards":"x"}',
	]
	mut decoded := 0
	for js in forged {
		w := json2.decode[Wall](js) or { continue }
		decoded++
		assert_dead(w)
		mut laid := ''
		w.layout() or { laid = err.msg() }
		assert laid == 'masonry: wall not initialized'
	}
	assert decoded == 11
}

fn test_json_array_input_fails_closed() {
	// Use a zero wall on decode failure so either result must be unusable.
	w := json2.decode[Wall]('[1,2]') or { Wall{} }
	assert_dead(w)
}

fn test_valid_wall_encodes_without_state() {
	mut w := must_new(base_opts())
	add_ok(mut w, 'a', 10, 1)
	assert json2.encode(w) == '{}'
}

fn partial_wall() Wall {
	mut w := must_new(base_opts())
	add_ok(mut w, 'p', 10, 1)
	add_ok(mut w, 'q', 20, 1)
	add_ok(mut w, 'r', 30, 1)
	return w
}

fn test_cow_add_from_both_sides() {
	mut a := partial_wall()
	mut b := a
	add_ok(mut b, 'x', 5, 1)
	add_ok(mut a, 'y', 6, 1)
	assert wall_ids(a) == 'p,q,r,y,'
	assert wall_ids(b) == 'p,q,r,x,'
	mut c := partial_wall()
	mut d := c
	add_ok(mut c, 'y', 6, 1)
	add_ok(mut d, 'x', 5, 1)
	assert wall_ids(c) == 'p,q,r,y,'
	assert wall_ids(d) == 'p,q,r,x,'
}

fn test_cow_update_from_both_sides() {
	mut a := partial_wall()
	mut b := a
	expect_upd(mut a, 'q', 99, '')
	assert lay(b).placements[1].height == 20
	assert lay(a).placements[1].height == 99
	mut c := partial_wall()
	mut d := c
	expect_upd(mut d, 'q', 77, '')
	assert lay(c).placements[1].height == 20
	assert lay(d).placements[1].height == 77
}

fn test_cow_remove_from_both_sides() {
	mut a := partial_wall()
	mut b := a
	expect_rm(mut a, 'p', 'found')
	assert wall_ids(a) == 'q,r,'
	assert wall_ids(b) == 'p,q,r,'
	expect_rm(mut b, 'r', 'found')
	assert wall_ids(a) == 'q,r,'
	assert wall_ids(b) == 'p,q,'
}

fn test_cow_clear_and_width_from_both_sides() {
	mut a := partial_wall()
	mut b := a
	a.clear() or { panic('clear failed') }
	assert a.len() == 0
	assert wall_ids(b) == 'p,q,r,'
	expect_width(mut b, 110, '')
	assert lay(b).col_count == 1
	assert lay(a).col_count == 3
	mut c := partial_wall()
	mut d := c
	d.clear() or { panic('clear failed') }
	expect_width(mut c, 110, '')
	assert d.len() == 0
	assert wall_ids(c) == 'p,q,r,'
	assert lay(d).col_count == 3
	assert lay(c).col_count == 1
}

struct RefCard {
	id     string
	height int
	span   int
}

struct RefRect {
	id   string
	col  int
	span int
	x    int
	y    i64
	w    int
	h    int
}

struct RefModel {
mut:
	cw    int
	mincw int
	maxc  int
	cg    int
	rg    int
	pad   int
	cards []RefCard
}

fn (m RefModel) clone() RefModel {
	return RefModel{
		...m
		cards: m.cards.clone()
	}
}

fn (m RefModel) find(id string) int {
	for i, c in m.cards {
		if c.id == id {
			return i
		}
	}
	return -1
}

// count tries every k from 1 and keeps the largest that fits.
fn (m RefModel) count() int {
	mut best := 1
	top := m.maxc + 1
	for k in 1 .. top {
		if 2 * m.pad + k * m.mincw + (k - 1) * m.cg <= m.cw {
			best = k
		}
	}
	return best
}

// ref_layout recomputes each column bottom from the rectangles already placed
// (no running column state) and hands out the remainder pixel by pixel.
fn (m RefModel) ref_layout() ([]RefRect, int, i64) {
	k := m.count()
	avail := m.cw - 2 * m.pad - (k - 1) * m.cg
	mut widths := []int{len: k}
	for px in 0 .. avail {
		widths[px % k]++
	}
	mut xs := []int{len: k}
	mut x := m.pad
	for j in 0 .. k {
		xs[j] = x
		x += widths[j] + m.cg
	}
	mut rects := []RefRect{}
	for c in m.cards {
		span := if c.span > k { k } else { c.span }
		mut best_c := -1
		mut best_top := i64(0)
		for s in 0 .. k {
			e := s + span
			if e > k {
				continue
			}
			mut top := i64(m.pad)
			for j in s .. e {
				for r in rects {
					if r.col <= j && j < r.col + r.span {
						below := r.y + i64(r.h) + i64(m.rg)
						if below > top {
							top = below
						}
					}
				}
			}
			if best_c < 0 || top < best_top {
				best_c = s
				best_top = top
			}
		}
		mut wsum := (span - 1) * m.cg
		last := best_c + span
		for j in best_c .. last {
			wsum += widths[j]
		}
		rects << RefRect{
			id:   c.id
			col:  best_c
			span: span
			x:    xs[best_c]
			y:    best_top
			w:    wsum
			h:    c.height
		}
	}
	mut bottom := i64(m.pad)
	for r in rects {
		if r.y + i64(r.h) > bottom {
			bottom = r.y + i64(r.h)
		}
	}
	return rects, k, bottom + i64(m.pad)
}

fn rects_overlap(a RefRect, b RefRect) bool {
	return i64(a.x) < i64(b.x) + i64(b.w) && i64(b.x) < i64(a.x) + i64(a.w)
		&& a.y < b.y + i64(b.h) && b.y < a.y + i64(a.h)
}

fn check_against(w Wall, m RefModel) {
	rects, k, content := m.ref_layout()
	l := lay(w)
	assert w.len() == m.cards.len
	assert l.col_count == k
	assert l.content_height == content
	assert l.placements.len == rects.len
	n := rects.len
	for i in 0 .. n {
		p := l.placements[i]
		r := rects[i]
		assert p.id == r.id
		assert p.col == r.col
		assert p.col_span == r.span
		assert p.x == r.x
		assert p.y == r.y
		assert p.width == r.w
		assert p.height == r.h
		assert p.x >= m.pad
		assert p.x + p.width <= m.cw - m.pad
		assert p.y >= i64(m.pad)
		assert p.y + i64(p.height) + i64(m.pad) <= l.content_height
	}
	for i in 0 .. n {
		for j in i + 1 .. n {
			assert !rects_overlap(rects[i], rects[j])
		}
	}
}

fn check_queries(w Wall, m RefModel, mut rng Rng) {
	rects, _, _ := m.ref_layout()
	span_y := rects.len * 40 + 100
	for _ in 0 .. 3 {
		a := i64(rng.below(span_y)) - 20
		b := a + i64(rng.below(120))
		mut want := ''
		for r in rects {
			if a < b && r.y < b && r.y + i64(r.h) > a {
				want += r.id + ','
			}
		}
		assert vis(w, a, b) == want
	}
	for _ in 0 .. 4 {
		px := rng.below(m.cw + 20) - 10
		py := i64(rng.below(span_y)) - 20
		mut want := 'masonry: no card at point'
		for r in rects {
			if i64(px) >= i64(r.x) && i64(px) < i64(r.x) + i64(r.w) && py >= r.y
				&& py < r.y + i64(r.h) {
				want = r.id
			}
		}
		assert hit(w, px, py) == want
	}
}

fn test_random_oracle() {
	mut rng := Rng{
		s: 20260101
	}
	mut w := must_new(Options{
		container_width: 600
		min_col_width:   90
		max_cols:        5
		col_gutter:      7
		row_gutter:      3
		padding:         4
	})
	mut m := RefModel{
		cw:    600
		mincw: 90
		maxc:  5
		cg:    7
		rg:    3
		pad:   4
	}
	mut steps := 0
	total := 3200
	for steps < total {
		steps++
		op := rng.below(100)
		id := 'id${rng.below(30)}'
		h := 1 + rng.below(200)
		span := 1 + rng.below(6)
		if op < 45 {
			dup := m.find(id) >= 0
			expect_add(mut w, Card{ id: id, height: h, col_span: span }, if dup {
				'masonry: duplicate id'
			} else {
				''
			})
			if !dup {
				m.cards << RefCard{
					id:     id
					height: h
					span:   span
				}
			}
		} else if op < 65 {
			i := m.find(id)
			expect_upd(mut w, id, h, if i < 0 { 'masonry: unknown id' } else { '' })
			if i >= 0 {
				m.cards[i] = RefCard{
					id:     id
					height: h
					span:   m.cards[i].span
				}
			}
		} else if op < 80 {
			i := m.find(id)
			expect_rm(mut w, id, if i >= 0 { 'found' } else { 'missing' })
			if i >= 0 {
				m.cards.delete(i)
			}
		} else if op < 92 {
			nw := 1 + rng.below(1200)
			small := nw - 2 * m.pad < 1
			expect_width(mut w, nw, if small { 'masonry: inner width too small' } else { '' })
			if !small {
				m.cw = nw
			}
		} else if op < 94 {
			w.clear() or { panic('clear failed') }
			m.cards = []RefCard{}
		} else {
			// Copy, mutate the original, check the copy; then mutate the copy
			// and check that the original still matches its own model.
			mut snap := w
			snap_m := m.clone()
			add_ok(mut w, 'zz${steps}', 7, 1)
			m.cards << RefCard{
				id:     'zz${steps}'
				height: 7
				span:   1
			}
			first := m.cards[0].id
			expect_rm(mut w, first, 'found')
			m.cards.delete(0)
			check_against(snap, snap_m)
			add_ok(mut snap, 'yy${steps}', 9, 2)
			mut snap_m2 := snap_m.clone()
			snap_m2.cards << RefCard{
				id:     'yy${steps}'
				height: 9
				span:   2
			}
			check_against(snap, snap_m2)
		}
		check_against(w, m)
		check_queries(w, m, mut rng)
	}
	assert steps == 3200
}
