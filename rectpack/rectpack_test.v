module rectpack

import x.json2

const e_uninit = 'rectpack: packer is not initialized'
const e_id = 'rectpack: id is invalid'
const e_width = 'rectpack: width is out of range'
const e_height = 'rectpack: height is out of range'
const e_dup = 'rectpack: duplicate id'
const e_limit = 'rectpack: too many items'
const e_full = 'rectpack: no space left'

fn opt(w int, h int, pad int, rot bool) Options {
	return Options{
		bin_width:    w
		bin_height:   h
		padding:      pad
		allow_rotate: rot
	}
}

fn rq(id string, w int, h int) Request {
	return Request{
		id:     id
		width:  w
		height: h
	}
}

fn must_new(o Options) Packer {
	return new(o) or { panic('unexpected new failure') }
}

// try_insert returns the error text of one insert, or '' when it succeeds.
fn try_insert(mut p Packer, r Request) string {
	_ := p.insert(r) or { return err.msg() }
	return ''
}

// expect_insert runs the insert as its own statement: -prod keeps the asserts
// of test files, but it flags any assert that wraps a call with a mut argument.
fn expect_insert(mut p Packer, r Request, want string) {
	got := try_insert(mut p, r)
	assert got == want
}

fn new_err(o Options) string {
	_ := new(o) or { return err.msg() }
	return ''
}

fn batch_err(reqs []Request, o Options) string {
	_ := pack_batch(reqs, o) or { return err.msg() }
	return ''
}

// encode_cp is an independent UTF-8 encoder used to build test ids.
fn encode_cp(c int) string {
	if c < 0x80 {
		return [u8(c)].bytestr()
	}
	if c < 0x800 {
		return [u8(0xC0 | (c >> 6)), u8(0x80 | (c & 0x3F))].bytestr()
	}
	if c < 0x10000 {
		return [u8(0xE0 | (c >> 12)), u8(0x80 | ((c >> 6) & 0x3F)), u8(0x80 | (c & 0x3F))].bytestr()
	}
	return [u8(0xF0 | (c >> 18)), u8(0x80 | ((c >> 12) & 0x3F)), u8(0x80 | ((c >> 6) & 0x3F)),
		u8(0x80 | (c & 0x3F))].bytestr()
}

// id_err inserts a 1x1 request with a fresh roomy packer so only the id varies.
fn id_err(id string) string {
	mut p := must_new(opt(64, 64, 0, false))
	return try_insert(mut p, rq(id, 1, 1))
}

// dim_err varies only width and height on a bin that fits any legal request.
fn dim_err(w int, h int) string {
	mut p := must_new(opt(max_bin_dim, max_bin_dim, 0, false))
	return try_insert(mut p, rq('a', w, h))
}

fn placed_text(ps []Placement) string {
	mut out := ''
	for r in ps {
		out += '${r.id}:${r.x},${r.y},${r.width},${r.height},${r.rotated};'
	}
	return out
}

// check_layout is a brute-force verifier: in bounds and pairwise disjoint.
fn check_layout(ps []Placement, o Options) {
	n := ps.len
	for i in 0 .. n {
		a := ps[i]
		assert a.x >= 0 && a.y >= 0
		assert a.width >= 1 && a.height >= 1
		assert i64(a.x) + i64(a.width) + i64(o.padding) <= i64(o.bin_width)
		assert i64(a.y) + i64(a.height) + i64(o.padding) <= i64(o.bin_height)
		for j in 0 .. i {
			b := ps[j]
			ax := i64(a.x) + i64(a.width) + i64(o.padding)
			ay := i64(a.y) + i64(a.height) + i64(o.padding)
			bx := i64(b.x) + i64(b.width) + i64(o.padding)
			by := i64(b.y) + i64(b.height) + i64(o.padding)
			assert ax <= i64(b.x) || bx <= i64(a.x) || ay <= i64(b.y) || by <= i64(a.y)
		}
	}
}

// check_skyline verifies the private skyline: ordered, gap-free partition of
// the bin width, positive widths, heights inside the bin, no equal neighbors.
fn check_skyline(p Packer) {
	sky := p.skyline
	n := sky.len
	assert n >= 1
	mut at := 0
	for i in 0 .. n {
		assert sky[i].x == at
		assert sky[i].width >= 1
		assert sky[i].y >= 0 && sky[i].y <= p.opts.bin_height
		if i > 0 {
			assert sky[i].y != sky[i - 1].y
		}
		at += sky[i].width
	}
	assert at == p.opts.bin_width
}

struct Rng {
mut:
	s u64
}

fn (mut r Rng) next(n int) int {
	mul := (u64(0x5851F42D) << 32) | u64(0x4C957F2D)
	inc := (u64(0x14057B7E) << 32) | u64(i64(0xF767814F))
	r.s = r.s * mul + inc
	return int((r.s >> 33) % u64(n))
}

fn hit(p Packer, x int, y int) string {
	return p.hit_test(x, y) or { '' }
}

fn sum_area(ps []Placement) i64 {
	mut s := i64(0)
	for x in ps {
		s += i64(x.width) * i64(x.height)
	}
	return s
}

// Ref is a naive column height map; it never builds skyline nodes.
struct Ref {
	bw  int
	bh  int
	pad int
	rot bool
mut:
	h []int
}

fn new_ref(o Options) Ref {
	return Ref{
		bw:  o.bin_width
		bh:  o.bin_height
		pad: o.padding
		rot: o.allow_rotate
		h:   []int{len: o.bin_width}
	}
}

// probe returns found, x, y, top for one orientation on the height map.
fn (r &Ref) probe(w int, h int) (bool, int, int, int) {
	bw := r.bw
	mut found := false
	mut bx, mut by, mut bt := 0, 0, 0
	for x in 0 .. bw {
		if x > 0 && r.h[x] == r.h[x - 1] {
			continue
		}
		stop := x + w + r.pad
		if stop > bw {
			continue
		}
		mut y := 0
		for c in x .. stop {
			if r.h[c] > y {
				y = r.h[c]
			}
		}
		top := y + h + r.pad
		if top > r.bh {
			continue
		}
		if !found || top < bt {
			found = true
			bx, by, bt = x, y, top
		}
	}
	return found, bx, by, bt
}

fn (mut r Ref) place(id string, w int, h int) ?Placement {
	f1, x1, y1, t1 := r.probe(w, h)
	mut f, mut x, mut y, mut t, mut pw, mut ph, mut rotated := f1, x1, y1, t1, w, h, false
	if r.rot && w != h {
		f2, x2, y2, t2 := r.probe(h, w)
		if f2 && (!f || t2 < t || (t2 == t && x2 < x)) {
			f, x, y, t, pw, ph, rotated = f2, x2, y2, t2, h, w, true
		}
	}
	if !f {
		return none
	}
	stop := x + pw + r.pad
	for c in x .. stop {
		r.h[c] = t
	}
	return Placement{
		id:      id
		x:       x
		y:       y
		width:   pw
		height:  ph
		rotated: rotated
	}
}

fn ref_before(a Request, b Request) bool {
	ma := if a.width > a.height { a.width } else { a.height }
	mb := if b.width > b.height { b.width } else { b.height }
	if ma != mb {
		return ma > mb
	}
	if i64(a.width) * i64(a.height) != i64(b.width) * i64(b.height) {
		return i64(a.width) * i64(a.height) > i64(b.width) * i64(b.height)
	}
	return a.id < b.id
}

fn ref_hit(ps []Placement, x int, y int) string {
	for r in ps {
		if i64(x) >= i64(r.x) && i64(x) < i64(r.x) + i64(r.width) && i64(y) >= i64(r.y)
			&& i64(y) < i64(r.y) + i64(r.height) {
			return r.id
		}
	}
	return ''
}

fn test_constants() {
	assert max_bin_dim == 16384
	assert max_items_limit == 4096
	assert max_padding == 64
	assert max_id_bytes == 64
}

fn test_new_accepts_inclusive_edges() {
	for o in [opt(1, 1, 0, false), opt(max_bin_dim, max_bin_dim, max_padding, true),
		opt(1, max_bin_dim, 0, true), opt(max_bin_dim, 1, 64, false)] {
		assert new_err(o) == ''
	}
}

fn test_new_bin_width_bounds() {
	for w in [0, -1, max_bin_dim + 1, min_int, max_int] {
		assert new_err(opt(w, 8, 0, false)) == 'rectpack: bin_width is out of range'
	}
	// The width is checked first, then the height, then the padding.
	assert new_err(opt(0, 0, -1, false)) == 'rectpack: bin_width is out of range'
}

fn test_new_bin_height_bounds() {
	for h in [0, -1, max_bin_dim + 1, min_int, max_int] {
		assert new_err(opt(8, h, 0, false)) == 'rectpack: bin_height is out of range'
	}
	assert new_err(opt(8, 0, -1, false)) == 'rectpack: bin_height is out of range'
}

fn test_new_padding_bounds() {
	for pad in [-1, max_padding + 1, min_int, max_int] {
		assert new_err(opt(8, 8, pad, false)) == 'rectpack: padding is out of range'
	}
}

fn test_request_dimension_bounds() {
	assert dim_err(1, 1) == ''
	assert dim_err(max_bin_dim, max_bin_dim) == ''
	for v in [0, -1, max_bin_dim + 1, min_int, max_int] {
		assert dim_err(v, 5) == e_width
		assert dim_err(5, v) == e_height
	}
	// The id is checked before the sides, and the width before the height.
	mut p := must_new(opt(8, 8, 0, false))
	expect_insert(mut p, rq('', 0, 0), e_id)
	assert dim_err(0, 0) == e_width
}

fn test_id_length_bounds() {
	assert id_err('a'.repeat(max_id_bytes)) == ''
	assert id_err('a'.repeat(max_id_bytes + 1)) == e_id
	assert id_err('') == e_id
	// 32 two-byte characters are exactly 64 bytes; one more byte is too long.
	assert id_err(encode_cp(0xE9).repeat(32)) == ''
	assert id_err(encode_cp(0xE9).repeat(32) + 'a') == e_id
}

fn test_id_rejects_controls() {
	for c in [0, 1, 9, 10, 13, 0x1F, 0x7F, 0x80, 0x85, 0x9F] {
		assert id_err('a' + encode_cp(c) + 'b') == e_id
	}
	assert id_err('a' + encode_cp(0x21) + 'b') == ''
	assert id_err('a' + encode_cp(0x7E) + 'b') == ''
	assert id_err('a' + encode_cp(0xA1) + 'b') == ''
}

fn test_id_rejects_all_25_white_space() {
	mut ws := [0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x20, 0x85, 0xA0, 0x1680, 0x2028, 0x2029, 0x202F,
		0x205F, 0x3000]
	for c in 0x2000 .. 0x200B {
		ws << c
	}
	assert ws.len == 25
	for c in ws {
		assert id_err('a' + encode_cp(c) + 'b') == e_id
		assert id_err(encode_cp(c)) == e_id
	}
}

fn test_id_rejects_all_12_bidi_controls() {
	mut bidi := [0x061C, 0x200E, 0x200F]
	for c in 0x202A .. 0x202F {
		bidi << c
	}
	for c in 0x2066 .. 0x206A {
		bidi << c
	}
	assert bidi.len == 12
	for c in bidi {
		assert id_err('a' + encode_cp(c) + 'b') == e_id
	}
}

fn test_id_allows_neighbors_of_forbidden_points() {
	for c in [0xAD, 0x61B, 0x61D, 0x167F, 0x1681, 0x1FFF, 0x200B, 0x200C, 0x200D, 0x2010, 0x2027,
		0x2030, 0x205E, 0x2060, 0x2065, 0x206A, 0x2FFF, 0x3001, 0xFEFF, 0xFFFD, 0x10000, 0x10FFFF] {
		assert id_err('a' + encode_cp(c) + 'b') == ''
	}
}

fn test_id_rejects_malformed_utf8() {
	for bad in ['\x80', 'a\xBFb', '\xC0\x80', '\xC1\xBF', '\xE0\x80\x80', '\xE0\x9F\xBF', '\xED\xA0\x80',
		'\xED\xBF\xBF', '\xF0\x80\x80\x80', '\xF0\x8F\xBF\xBF', '\xF4\x90\x80\x80', '\xF5\x80\x80\x80',
		'\xFF', '\xFE', '\xC3', 'a\xE2\x82', 'a\xF0\x9F\x98', '\xC3\x28', '\xE2\x28\xA1', '\xF0\x9F\x28\x80',
		'\xC3\xC0'] {
		assert id_err(bad) == e_id
	}
	assert id_err('\xED\x9F\xBF') == '' // U+D7FF, last point before the surrogates
	assert id_err('\xEE\x80\x80') == '' // U+E000, first point after them
	assert id_err('\xE0\xA0\x80') == '' // U+0800, shortest 3-byte form
	assert id_err('\xF0\x90\x80\x80') == '' // U+10000, shortest 4-byte form
	assert id_err('\xF4\x8F\xBF\xBF') == '' // U+10FFFF
}

fn test_errors_never_echo_input() {
	mut p := must_new(opt(8, 8, 0, false))
	expect_insert(mut p, rq('secret-id-7731', 1, 1), '')
	mut msgs := []string{}
	msgs << try_insert(mut p, rq('secret-id-7731', 1, 1))
	msgs << try_insert(mut p, rq('secret-id-7732 ', 1, 1))
	msgs << try_insert(mut p, rq('secret-id-7733', 99, 1))
	msgs << try_insert(mut p, rq('secret-id-7734', 123456, 1))
	msgs << try_insert(mut p, rq('secret-id-7735', 1, 654321))
	msgs << new_err(opt(424242, 8, 0, false))
	assert msgs == [e_dup, e_id, e_full, e_width, e_height, 'rectpack: bin_width is out of range']
	for m in msgs {
		assert !m.contains('secret') && !m.contains('7731')
		assert m.bytes().all(it >= 0x20 && it < 0x7F)
	}
}

fn test_zero_value_fails_closed() {
	mut p := Packer{}
	expect_insert(mut p, rq('a', 1, 1), e_uninit)
	// An uninitialized packer is refused before the request is read.
	expect_insert(mut p, rq('', 0, 0), e_uninit)
	p.clear() or {
		assert err.msg() == e_uninit
		assert p.len() == 0
		assert p.used_area() == 0
		assert p.fill_permille() == 0
		assert p.placements().len == 0
		assert p.hit_test(0, 0) == none
		return
	}
	assert false
}

fn test_forged_json_fails_closed() {
	inputs := [
		'{"initialized":true}',
		'{}',
		'{"initialized":true,"opts":{"bin_width":9,"bin_height":9,"padding":0,"allow_rotate":false}}',
		'{"items":[{"id":"a","x":0,"y":0,"width":2,"height":2,"rotated":false}],"used":4}',
		'{"skyline":[{"x":0,"y":0,"width":9}],"initialized":true,"used":3}',
		'[1,2]',
	]
	mut decoded := 0
	for s in inputs {
		mut p := json2.decode[Packer](s) or { continue }
		decoded++
		expect_insert(mut p, rq('a', 1, 1), e_uninit)
		assert p.len() == 0
		assert p.used_area() == 0
		assert p.fill_permille() == 0
		assert p.placements().len == 0
		assert p.hit_test(0, 0) == none
		p.clear() or {
			assert err.msg() == e_uninit
			continue
		}
		assert false
	}
	assert decoded == 5
}

fn test_padding_formula_and_edges() {
	// 8 + 2 = 10 reserved, so exactly one 8x8 item fills a 10x10 bin.
	mut p := must_new(opt(10, 10, 2, false))
	expect_insert(mut p, rq('a', 9, 8), e_full)
	expect_insert(mut p, rq('a', 8, 9), e_full)
	expect_insert(mut p, rq('a', 8, 8), '')
	assert p.used_area() == 64
	assert p.fill_permille() == 640
	mut q := must_new(opt(10, 10, 2, false))
	expect_insert(mut q, rq('a', 3, 3), '')
	expect_insert(mut q, rq('b', 3, 3), '')
	ps := q.placements()
	assert placed_text(ps) == 'a:0,0,3,3,false;b:5,0,3,3,false;'
	// The largest padding in the largest bin: 16320 + 64 columns fit, 16321 + 64 do not.
	mut wide := must_new(opt(max_bin_dim, max_bin_dim, max_padding, false))
	expect_insert(mut wide, rq('w', max_bin_dim - max_padding + 1, 1), e_full)
	expect_insert(mut wide, rq('w', max_bin_dim - max_padding, 1), '')
}

fn test_bottom_left_order_example() {
	mut p := must_new(opt(10, 10, 0, false))
	for id in ['a', 'b', 'c'] {
		expect_insert(mut p, rq(id, 4, 4), '')
	}
	assert placed_text(p.placements()) == 'a:0,0,4,4,false;b:4,0,4,4,false;c:0,4,4,4,false;'
	d := p.insert(rq('d', 2, 2)) or { panic('insert d failed') }
	assert placed_text([d]) == 'd:8,0,2,2,false;'
	assert placed_text(p.placements()).ends_with(placed_text([d]))
	check_skyline(p)
}

fn test_skyline_merges_equal_heights() {
	mut p := must_new(opt(8, 8, 0, false))
	expect_insert(mut p, rq('a', 4, 3), '')
	assert p.skyline.len == 2
	expect_insert(mut p, rq('b', 4, 3), '')
	assert p.skyline.len == 1
	assert p.skyline[0].width == 8
	assert p.skyline[0].y == 3
	check_skyline(p)
}

fn test_rotation_rules() {
	// A 3x8 item only fits a 10x4 bin when rotated.
	mut p := must_new(opt(10, 4, 0, true))
	expect_insert(mut p, rq('a', 3, 8), '')
	assert placed_text(p.placements()) == 'a:0,0,8,3,true;'
	mut q := must_new(opt(10, 4, 0, false))
	expect_insert(mut q, rq('a', 3, 8), e_full)
	// Squares are never rotated.
	mut s := must_new(opt(10, 10, 0, true))
	expect_insert(mut s, rq('a', 5, 5), '')
	assert s.placements()[0].rotated == false
	// Rotation is chosen when strictly lower: 2x6 lies down to 6x2.
	mut r := must_new(opt(10, 10, 0, true))
	expect_insert(mut r, rq('a', 2, 6), '')
	assert placed_text(r.placements()) == 'a:0,0,6,2,true;'
}

fn test_rotation_tie_prefers_natural_orientation() {
	// After a (2x1) and b (2x2) the skyline is [0,2)@1 and [2,4)@2. A 2x3
	// item reaches top 4 at x=0 either way, so the natural one must win.
	mut p := must_new(opt(4, 10, 0, true))
	expect_insert(mut p, rq('a', 2, 1), '')
	expect_insert(mut p, rq('b', 2, 2), '')
	assert placed_text(p.placements()) == 'a:0,0,2,1,false;b:2,0,2,2,false;'
	expect_insert(mut p, rq('c', 2, 3), '')
	assert placed_text(p.placements()) == 'a:0,0,2,1,false;b:2,0,2,2,false;c:0,1,2,3,false;'
}

fn test_rotation_tie_prefers_smaller_x() {
	// Natural 2x4 tops out at 4 on the right (x=4); rotated 4x2 also tops out
	// at 4 but on the left (x=0), so the rotated one wins on x.
	mut p := must_new(opt(6, 10, 0, true))
	expect_insert(mut p, rq('a', 4, 2), '')
	expect_insert(mut p, rq('b', 2, 4), '')
	assert placed_text(p.placements()) == 'a:0,0,4,2,false;b:0,2,4,2,true;'
}

fn test_no_space_leaves_packer_unchanged() {
	mut p := must_new(opt(6, 6, 1, true))
	expect_insert(mut p, rq('a', 4, 4), '')
	before_items := placed_text(p.placements())
	before_sky := '${p.skyline}'
	before_used := p.used_area()
	expect_insert(mut p, rq('b', 6, 6), e_full)
	expect_insert(mut p, rq('c', 5, 1), e_full)
	assert placed_text(p.placements()) == before_items
	assert '${p.skyline}' == before_sky
	assert p.used_area() == before_used
	assert p.len() == 1
}

fn test_duplicate_id() {
	mut p := must_new(opt(20, 20, 0, false))
	expect_insert(mut p, rq('a', 2, 2), '')
	expect_insert(mut p, rq('a', 3, 3), e_dup)
	// A bad side is reported before the duplicate id.
	expect_insert(mut p, rq('a', 0, 3), e_width)
	expect_insert(mut p, rq('A', 3, 3), '')
	assert p.len() == 2
}

fn test_item_limit_on_insert() {
	mut p := must_new(opt(max_bin_dim, max_bin_dim, 0, false))
	for i in 0 .. max_items_limit {
		expect_insert(mut p, rq('i${i}', 1, 1), '')
	}
	assert p.len() == max_items_limit
	assert p.items.cap == max_items_limit && p.placements().cap == max_items_limit
	expect_insert(mut p, rq('extra', 1, 1), e_limit)
	expect_insert(mut p, rq('i0', 1, 1), e_dup)
	// At the limit a bad id and a duplicate id are still reported as such, and
	// the limit is reported before the search for a slot.
	expect_insert(mut p, rq('', 1, 1), e_id)
	expect_insert(mut p, rq('big', max_bin_dim, max_bin_dim), e_limit)
	assert p.len() == max_items_limit
	p.clear() or { panic('clear failed') }
	assert p.len() == 0
	expect_insert(mut p, rq('extra', 1, 1), '')
}

fn test_clear_resets_state() {
	mut p := must_new(opt(10, 10, 1, true))
	expect_insert(mut p, rq('a', 4, 4), '')
	p.clear() or { panic('clear failed') }
	assert p.len() == 0
	assert p.used_area() == 0
	assert p.fill_permille() == 0
	assert p.hit_test(1, 1) == none
	assert p.skyline.len == 1
	expect_insert(mut p, rq('a', 9, 9), '')
	assert placed_text(p.placements()) == 'a:0,0,9,9,false;'
	// A square bin cannot tell the two sides apart: the rebuilt skyline must
	// span the bin width of a 10x4 bin, not its height.
	mut w := must_new(opt(10, 4, 0, false))
	expect_insert(mut w, rq('a', 8, 1), '')
	w.clear() or { panic('clear failed') }
	check_skyline(w)
	expect_insert(mut w, rq('a', 8, 1), '')
	expect_insert(mut w, rq('b', 2, 1), '')
	assert placed_text(w.placements()) == 'a:0,0,8,1,false;b:8,0,2,1,false;'
}

fn test_copy_on_write_isolation_both_sides() {
	mut a := must_new(opt(20, 20, 1, true))
	for id in ['a1', 'a2', 'a3'] {
		expect_insert(mut a, rq(id, 3, 4), '')
	}
	mut b := a
	snapshot_a := placed_text(a.placements())
	sky_a := '${a.skyline}'
	// Edit the copy first: the original must not see it.
	expect_insert(mut b, rq('only_b', 5, 5), '')
	assert placed_text(a.placements()) == snapshot_a
	assert '${a.skyline}' == sky_a
	assert a.len() == 3 && b.len() == 4
	assert a.used_area() == 36 && b.used_area() == 61
	assert a.hit_test(b.placements()[3].x, b.placements()[3].y) == none
	// Now edit the original: the copy must not see that either.
	snapshot_b := placed_text(b.placements())
	sky_b := '${b.skyline}'
	expect_insert(mut a, rq('only_a', 2, 2), '')
	expect_insert(mut a, rq('more_a', 2, 2), '')
	assert placed_text(b.placements()) == snapshot_b
	assert '${b.skyline}' == sky_b
	assert b.len() == 4 && a.len() == 5
	for r in b.placements() {
		assert r.id != 'only_a' && r.id != 'more_a'
	}
	for r in a.placements() {
		assert r.id != 'only_b'
	}
	// clear on one side leaves the other intact, in both directions.
	mut c := a
	c.clear() or { panic('clear failed') }
	assert a.len() == 5 && c.len() == 0
	mut d := b
	b.clear() or { panic('clear failed') }
	assert d.len() == 4 && b.len() == 0
	expect_insert(mut d, rq('after', 1, 1), '')
	assert b.len() == 0
	check_skyline(a)
	check_skyline(d)
}

fn test_placements_returns_a_copy() {
	mut p := must_new(opt(10, 10, 0, false))
	expect_insert(mut p, rq('a', 2, 2), '')
	mut ps := p.placements()
	ps[0] = Placement{
		id:     'zzz'
		x:      7
		y:      7
		width:  1
		height: 1
	}
	assert placed_text(p.placements()) == 'a:0,0,2,2,false;'
	assert p.hit_test(7, 7) == none
}

// V's clone keeps its source's capacity and << grows in steps, so stored and
// returned slices are checked for exactly their length after every change.
fn test_storage_has_no_spare_capacity() {
	mut p := must_new(opt(40, 40, 1, true))
	assert p.items.cap == 0 && p.skyline.cap == 1 && p.skyline.len == 1
	for i in 0 .. 9 {
		expect_insert(mut p, rq('i${i}', 3 + i % 4, 2 + i % 3), '')
		assert p.items.len == i + 1 && p.items.cap == i + 1
		assert p.skyline.cap == p.skyline.len
		ps := p.placements()
		assert ps.len == i + 1 && ps.cap == i + 1
	}
	// A refused insert, a copy and clear keep storage exact as well.
	expect_insert(mut p, rq('big', 40, 40), e_full)
	assert p.items.cap == 9 && p.skyline.cap == p.skyline.len
	mut c := p
	expect_insert(mut c, rq('c', 1, 1), '')
	assert c.items.len == 10 && c.items.cap == 10 && c.skyline.cap == c.skyline.len
	assert p.items.len == 9 && p.items.cap == 9 && p.skyline.cap == p.skyline.len
	p.clear() or { panic('clear failed') }
	assert p.items.cap == 0 && p.skyline.cap == 1 && p.placements().cap == 0
	// pack_batch with 4, 3, 2, 1 and 0 overflowing ids out of four requests.
	for fit in 0 .. 5 {
		mut reqs := []Request{cap: 64}
		for i in 0 .. 4 {
			side := if i < fit { 2 } else { 9 }
			reqs << rq('r${i}', side, side)
		}
		res := pack_batch(reqs, opt(8, 8, 0, false)) or { panic('batch failed') }
		assert res.placed.len == fit && res.placed.cap == fit
		assert res.overflow.len == 4 - fit && res.overflow.cap == 4 - fit
	}
}

fn test_hit_test_edges_and_extremes() {
	mut p := must_new(opt(10, 10, 2, false))
	expect_insert(mut p, rq('a', 3, 2), '')
	expect_insert(mut p, rq('b', 3, 3), '')
	// a covers x 0..2, y 0..1; b covers x 5..7, y 0..2; padding is not a hit.
	assert hit(p, 0, 0) == 'a'
	assert hit(p, 2, 1) == 'a'
	assert hit(p, 3, 0) == ''
	assert hit(p, 2, 2) == ''
	assert hit(p, 4, 0) == ''
	assert hit(p, 5, 0) == 'b'
	assert hit(p, 7, 2) == 'b'
	assert hit(p, 8, 2) == ''
	assert hit(p, 7, 3) == ''
	assert hit(p, -1, 0) == ''
	assert hit(p, 0, -1) == ''
	assert hit(p, min_int, 0) == ''
	assert hit(p, 0, min_int) == ''
	assert hit(p, max_int, 0) == ''
	assert hit(p, 0, max_int) == ''
	assert hit(p, min_int, min_int) == ''
	assert hit(p, max_int, max_int) == ''
	assert p.hit_test(min_int, min_int) == none
	assert p.hit_test(5, 0) != none
}

fn test_fill_permille_rounds_down() {
	mut p := must_new(opt(3, 3, 0, false))
	expect_insert(mut p, rq('a', 1, 1), '')
	assert p.used_area() == 1
	assert p.fill_permille() == 111
	expect_insert(mut p, rq('b', 2, 2), '')
	assert p.fill_permille() == 555
	expect_insert(mut p, rq('c', 1, 2), '')
	assert p.fill_permille() == 777
	expect_insert(mut p, rq('d', 2, 1), '')
	assert p.used_area() == 9
	assert p.fill_permille() == 1000
	mut big := must_new(opt(max_bin_dim, max_bin_dim, 0, false))
	expect_insert(mut big, rq('a', max_bin_dim, max_bin_dim), '')
	assert big.used_area() == i64(max_bin_dim) * i64(max_bin_dim)
	assert big.fill_permille() == 1000
}

fn test_pack_batch_order_and_overflow() {
	reqs := [rq('small', 1, 1), rq('wide', 6, 2), rq('tall', 2, 6), rq('big', 5, 5), rq('also', 3, 3),
		rq('huge', 9, 9)]
	o := opt(8, 8, 0, false)
	res := pack_batch(reqs, o) or { panic('batch failed') }
	// Order: huge (9, no fit), tall and wide (6, same area, id order), big,
	// also (no fit once big is placed), small.
	assert placed_text(res.placed) == 'tall:0,0,2,6,false;wide:2,0,6,2,false;big:2,2,5,5,false;small:7,2,1,1,false;'
	assert res.overflow == ['huge', 'also']
	assert res.bin_area == 64
	assert res.used_area == 50
	assert res.fill_permille == 781
	check_layout(res.placed, o)
}

fn test_pack_batch_sort_key_levels() {
	// Equal longest side and area differ only by id: a before b.
	r1 := pack_batch([rq('b', 3, 2), rq('a', 2, 3)], opt(20, 20, 0, false)) or { panic('failed') }
	assert placed_text(r1.placed) == 'a:0,0,2,3,false;b:2,0,3,2,false;'
	// Longest side outranks area: 5x1 (area 5) before 3x3 (area 9).
	r2 := pack_batch([rq('sq', 3, 3), rq('bar', 5, 1)], opt(20, 20, 0, false)) or {
		panic('failed')
	}
	assert placed_text(r2.placed) == 'bar:0,0,5,1,false;sq:5,0,3,3,false;'
	// Same longest side: larger area first.
	r3 := pack_batch([rq('thin', 4, 1), rq('fat', 4, 4)], opt(20, 20, 0, false)) or {
		panic('failed')
	}
	assert placed_text(r3.placed) == 'fat:0,0,4,4,false;thin:4,0,4,1,false;'
	// The longest side outranks the area at the largest sizes too: 16384x1 goes
	// before 16383x16383, the largest area that a shorter longest side can have.
	// The smaller id goes to 16383x16383, so a weight that only ties the two
	// keys sorts it first by id and fails too.
	big := opt(max_bin_dim, max_bin_dim, 0, false)
	r4 := pack_batch([rq('a', max_bin_dim - 1, max_bin_dim - 1), rq('b', max_bin_dim, 1)], big) or {
		panic('failed')
	}
	assert placed_text(r4.placed) == 'b:0,0,16384,1,false;a:0,1,16383,16383,false;'
	assert r4.overflow.len == 0
}

fn test_pack_batch_validation_isolated() {
	o := opt(8, 8, 0, false)
	assert batch_err([rq('a', 1, 1)], o) == ''
	assert batch_err([]Request{}, o) == ''
	assert batch_err([rq('a', 1, 1)], opt(0, 8, 0, false)) == 'rectpack: bin_width is out of range'
	// An unfit item must not hide a later invalid request.
	assert batch_err([rq('a', 9, 9), rq('b', 0, 1)], o) == e_width
	assert batch_err([rq('a', 1, 1), rq('b', 1, 0)], o) == e_height
	assert batch_err([rq('a', 1, 1), rq(' b', 1, 1)], o) == e_id
	assert batch_err([rq('a', 1, 1), rq('a', 2, 2)], o) == e_dup
	// A bad side is reported before the duplicate id.
	assert batch_err([rq('a', 1, 1), rq('a', 0, 2)], o) == e_width
	// Each request is checked for a duplicate before the next one is read, so
	// a duplicate is reported before a bad side that comes after it.
	assert batch_err([rq('a', 1, 1), rq('a', 1, 1), rq('b', 1, 0)], o) == e_dup
	// Requests are checked in the order given: sorting first would move b, the
	// longer item, ahead of a and report its height instead.
	assert batch_err([rq('a', 0, 1), rq('b', 4, 0)], o) == e_width
	mut many := []Request{}
	for i in 0 .. max_items_limit {
		many << rq('i${i}', 1, 1)
	}
	assert batch_err(many, opt(max_bin_dim, max_bin_dim, 0, false)) == ''
	many << rq('extra', 1, 1)
	assert batch_err(many, opt(max_bin_dim, max_bin_dim, 0, false)) == e_limit
	// The options are checked before the count, and the count before any request.
	assert batch_err(many, opt(0, 8, 0, false)) == 'rectpack: bin_width is out of range'
	many << rq('', 0, 0)
	assert batch_err(many, opt(max_bin_dim, max_bin_dim, 0, false)) == e_limit
}

fn test_pack_batch_leaves_input_alone() {
	reqs := [rq('b', 1, 1), rq('a', 5, 5)]
	_ := pack_batch(reqs, opt(8, 8, 0, false)) or { panic('batch failed') }
	assert reqs[0].id == 'b' && reqs[1].id == 'a'
}

fn test_random_oracle_against_naive_model() {
	mut rng := Rng{
		s: 20261209
	}
	mut steps := 0
	for _ in 0 .. 3000 {
		bw := 1 + rng.next(48)
		bh := 1 + rng.next(48)
		pad := [0, 0, 1, 2, 3][rng.next(5)]
		rot := rng.next(2) == 1
		o := opt(bw, bh, pad, rot)
		count := rng.next(25)
		span := (if o.bin_width > o.bin_height { o.bin_width } else { o.bin_height }) / 2 + 3
		mut reqs := []Request{}
		for i in 0 .. count {
			w := 1 + rng.next(span)
			h := 1 + rng.next(span)
			reqs << rq('r${i}', w, h)
		}
		// Batch against the naive sort and naive height map.
		mut sorted := reqs.clone()
		for i in 0 .. sorted.len {
			for j in i + 1 .. sorted.len {
				if ref_before(sorted[j], sorted[i]) {
					t := sorted[i]
					sorted[i] = sorted[j]
					sorted[j] = t
				}
			}
		}
		mut ref := new_ref(o)
		mut want := []Placement{}
		mut want_over := []string{}
		mut want_used := i64(0)
		for r in sorted {
			if pl := ref.place(r.id, r.width, r.height) {
				want << pl
				want_used += i64(pl.width) * i64(pl.height)
			} else {
				want_over << r.id
			}
		}
		res := pack_batch(reqs, o) or { panic('batch failed') }
		assert placed_text(res.placed) == placed_text(want)
		assert res.overflow == want_over
		assert res.used_area == want_used
		assert res.bin_area == i64(o.bin_width) * i64(o.bin_height)
		assert res.fill_permille == int(want_used * 1000 / res.bin_area)
		assert res.fill_permille >= 0 && res.fill_permille <= 1000
		assert res.placed.cap == res.placed.len && res.overflow.cap == res.overflow.len
		check_layout(res.placed, o)
		steps++
		// Incremental inserts in request order against a fresh naive model.
		mut p := must_new(o)
		mut ref2 := new_ref(o)
		mut got := []Placement{}
		for r in reqs {
			before := placed_text(p.placements())
			msg := try_insert(mut p, r)
			if pl := ref2.place(r.id, r.width, r.height) {
				assert msg == ''
				got << pl
			} else {
				assert msg == e_full
				assert placed_text(p.placements()) == before
			}
			assert placed_text(p.placements()) == placed_text(got)
			assert p.items.cap == p.items.len && p.skyline.cap == p.skyline.len
			check_skyline(p)
			steps++
		}
		check_layout(p.placements(), o)
		assert p.used_area() == sum_area(got)
		// hit_test against brute force, including extreme coordinates.
		for _ in 0 .. 6 {
			x := rng.next(o.bin_width + 4) - 2
			y := rng.next(o.bin_height + 4) - 2
			want_id := ref_hit(got, x, y)
			assert hit(p, x, y) == want_id
		}
		assert p.hit_test(min_int, 0) == none
		assert p.hit_test(0, max_int) == none
		assert p.hit_test(max_int, min_int) == none
		// Copy-on-write from both sides on this (usually partial) packer.
		mut c := p
		snap_p := placed_text(p.placements())
		_ = try_insert(mut c, rq('cow_c', 1, 1))
		assert placed_text(p.placements()) == snap_p
		snap_c := placed_text(c.placements())
		_ = try_insert(mut p, rq('cow_p', 1, 1))
		assert placed_text(c.placements()) == snap_c
		for x in c.placements() {
			assert x.id != 'cow_p'
		}
		check_skyline(c)
		check_skyline(p)
		steps++
	}
	assert steps >= 3000
}

fn test_batch_utf8_byte_order_at_id_limit() ! {
	prefix := 'x'.repeat(62)
	a := prefix + 'z'
	b := prefix + 'zz'
	c := prefix + '~'
	d := prefix + '\xC3\xA9'
	reqs := [rq(d, 1, 1), rq(c, 1, 1), rq(b, 1, 1), rq(a, 1, 1)]
	res := pack_batch(reqs, opt(2, 1, 0, false))!
	assert res.placed.len == 2
	assert res.placed[0].id == a
	assert res.placed[1].id == b
	assert res.overflow == [c, d]
	assert res.fill_permille == 1000
}
