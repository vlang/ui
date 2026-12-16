module pivot

import x.json2

const sentinel_row = 'SENTINEL-ROW'
const sentinel_col = 'SENTINEL-COL'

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

fn rec(r string, c string, v i64) Record {
	return Record{
		row_key: r
		col_key: c
		value:   v
	}
}

fn fresh(o Options) Pivot {
	return new(o) or { panic('new failed') }
}

fn load(mut p Pivot, recs []Record) {
	p.add_batch(recs) or { panic('load failed') }
}

fn build_ok(p Pivot, q Query) Table {
	return p.build(q) or { panic('build failed') }
}

fn add_msg(mut p Pivot, r Record) string {
	p.add(r) or { return err.msg() }
	return ''
}

fn batch_msg(mut p Pivot, rs []Record) string {
	p.add_batch(rs) or { return err.msg() }
	return ''
}

fn clear_msg(mut p Pivot) string {
	p.clear() or { return err.msg() }
	return ''
}

fn build_msg(p Pivot, q Query) string {
	p.build(q) or { return err.msg() }
	return ''
}

fn new_msg(o Options) string {
	new(o) or { return err.msg() }
	return ''
}

fn cell_str(c Cell) string {
	return '${c.count},${c.sum},${c.min},${c.max},${c.value},${c.has_value};'
}

fn flat(t Table) string {
	mut s := '${t.rows}|${t.cols}|'
	for line in t.cells {
		for c in line {
			s += cell_str(c)
		}
		s += '/'
	}
	for c in t.row_totals {
		s += cell_str(c)
	}
	s += '|'
	for c in t.col_totals {
		s += cell_str(c)
	}
	return s + '|' + cell_str(t.grand_total)
}

fn enc_n(cp int, n int) string {
	mut b := []u8{}
	if n == 1 {
		b << u8(cp)
	} else if n == 2 {
		b << u8(0xc0 | (cp >> 6))
		b << u8(0x80 | (cp & 0x3f))
	} else if n == 3 {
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

fn enc(cp int) string {
	if cp < 0x80 {
		return enc_n(cp, 1)
	}
	if cp < 0x800 {
		return enc_n(cp, 2)
	}
	if cp < 0x10000 {
		return enc_n(cp, 3)
	}
	return enc_n(cp, 4)
}

fn raw(b []int) string {
	mut o := []u8{}
	for x in b {
		o << u8(x)
	}
	return o.bytestr()
}

fn conserved(t Table, n int, total i64) bool {
	mut cnt := 0
	mut sum := i64(0)
	for line in t.cells {
		for c in line {
			cnt += c.count
			sum += c.sum
		}
	}
	mut rs := i64(0)
	mut rc := 0
	for c in t.row_totals {
		rs += c.sum
		rc += c.count
	}
	mut cs := i64(0)
	mut cc := 0
	for c in t.col_totals {
		cs += c.sum
		cc += c.count
	}
	return cnt == n && rc == n && cc == n && t.grand_total.count == n && sum == total
		&& rs == total && cs == total && t.grand_total.sum == total
}

fn test_constants() {
	assert max_records_limit == 16384
	assert default_max_records == 4096
	assert max_headers_limit == 256
	assert default_max_headers == 128
	assert max_key_bytes == 64
	assert max_value == i64(1_000_000_000_000)
	assert i64(max_records_limit) * max_value == i64(16_384_000_000_000_000)
	assert Agg.sum == unsafe { Agg(0) }
	assert SortAxis.key_asc == unsafe { SortAxis(0) }
	o := Options{}
	assert o.max_records == 4096
	assert o.max_rows == 128
	assert o.max_cols == 128
	q := Query{}
	assert q.agg == .sum
	assert q.row_sort == .key_asc
	assert q.col_sort == .key_asc
}

fn test_new_limits() {
	p := fresh(Options{})
	assert p.record_count() == 0
	lo := fresh(Options{
		max_records: 1
		max_rows:    1
		max_cols:    1
	})
	assert lo.record_count() == 0
	hi := fresh(Options{
		max_records: max_records_limit
		max_rows:    max_headers_limit
		max_cols:    max_headers_limit
	})
	assert hi.record_count() == 0
	bad := [0, -1, -2147483647 - 1, 2147483647, max_records_limit + 1]
	for b in bad {
		e1 := new_msg(Options{ max_records: b })
		assert e1 == 'pivot: invalid options'
	}
	bad_h := [0, -1, -2147483647 - 1, 2147483647, max_headers_limit + 1]
	for b in bad_h {
		e2 := new_msg(Options{ max_rows: b })
		assert e2 == 'pivot: invalid options'
		e3 := new_msg(Options{ max_cols: b })
		assert e3 == 'pivot: invalid options'
	}
}

fn test_valid_keys_accepted() {
	good := ['a', 'North America', 'Q1 2026', 'a  b', 'caf\xc3\xa9', enc(0x7ff), enc(0x800),
		enc(0xd7ff), enc(0xe000), enc(0xffff), enc(0x10000), enc(0x10ffff), 'x'.repeat(64),
		enc(0x10000).repeat(16), enc(0xa1), enc(0x3001)]
	mut p := fresh(Options{})
	for g in good {
		e1 := add_msg(mut p, rec(g, 'c', 1))
		assert e1 == ''
		e2 := add_msg(mut p, rec('r', g, 1))
		assert e2 == ''
	}
	assert p.record_count() == good.len * 2
}

fn test_invalid_keys_refused() {
	mut bad := ['', ' ', ' a', 'a ', '  ', 'x'.repeat(65), enc(0x800).repeat(22), 'a\x00b', 'a\x7fb',
		'a\nb', 'a\tb', 'a\rb', 'a\x1fb']
	bad << raw([0xc0, 0xaf])
	bad << raw([0xc1, 0xbf])
	// An overlong 'A': no rule on control characters could refuse it instead.
	bad << '\xc1\x81'
	bad << raw([0xe0, 0x80, 0x80])
	bad << raw([0xe0, 0x9f, 0xbf])
	bad << raw([0xf0, 0x80, 0x80, 0x80])
	bad << raw([0xf0, 0x8f, 0xbf, 0xbf])
	bad << raw([0xed, 0xa0, 0x80])
	bad << raw([0xed, 0xbf, 0xbf])
	bad << raw([0xf4, 0x90, 0x80, 0x80])
	bad << raw([0xf8, 0x88, 0x80, 0x80, 0x80])
	bad << raw([0xf5, 0x80, 0x80, 0x80])
	bad << raw([0xff])
	bad << raw([0xfe])
	bad << raw([0x80])
	bad << raw([0xbf])
	bad << raw([0xc3, 0xc3])
	bad << raw([0xc2])
	bad << raw([0xe2, 0x82])
	bad << raw([0xf0, 0x9f, 0x98])
	bad << 'id' + raw([0xc2])
	bad << 'a' + raw([0xe2, 0x82, 0x41])
	bad << 'a' + raw([0xf0, 0x9f, 0x98, 0x41])
	bad << raw([0xe2, 0x41, 0x80])
	bad << raw([0xf0, 0x9f, 0x41, 0x80])
	mut p := fresh(Options{})
	for b in bad {
		e1 := add_msg(mut p, rec(b, 'c', 1))
		assert e1 == 'pivot: invalid key'
		e2 := add_msg(mut p, rec('r', b, 1))
		assert e2 == 'pivot: invalid key'
	}
	assert p.record_count() == 0
	assert 'x'.repeat(64).len == max_key_bytes
}

fn test_code_point_sweep() {
	mut forbidden := map[int]bool{}
	for cp in 0 .. 0x20 {
		forbidden[cp] = true
	}
	for cp in 0x7f .. 0xa0 {
		forbidden[cp] = true
	}
	// Unicode White_Space (except the ASCII space) and Bidi_Control.
	ws := [0xa0, 0x1680, 0x2028, 0x2029, 0x202f, 0x205f, 0x3000]
	for cp in ws {
		forbidden[cp] = true
	}
	for cp in 0x2000 .. 0x200b {
		forbidden[cp] = true
	}
	bidi := [0x61c, 0x200e, 0x200f, 0x202a, 0x202b, 0x202c, 0x202d, 0x202e, 0x2066, 0x2067, 0x2068,
		0x2069]
	for cp in bidi {
		forbidden[cp] = true
	}
	for cp in 0xd800 .. 0xe000 {
		forbidden[cp] = true
	}
	assert bidi.len == 12
	assert forbidden.len == 32 + 34 + 6 + 11 + 12 + 2048
	for cp in 0 .. 0x200000 {
		want := cp <= 0x10ffff && cp !in forbidden
		got := valid_key('a' + enc(cp) + 'b')
		assert got == want
	}
	for cp in [0xa1, 0x167f, 0x1681, 0x1fff, 0x200b, 0x2027, 0x3001, 0x61b, 0x61d, 0x205e, 0x2060,
		0x2065, 0x206a] {
		assert valid_key(enc(cp))
	}
	for cp in [0x202a, 0x2028, 0xa0, 0x1680, 0x2000, 0x200a, 0x3000] {
		assert !valid_key(enc(cp))
		assert !valid_key('a' + enc(cp))
	}
	// Longer forms of any code point are overlong and must be refused.
	for cp in 0 .. 0x80 {
		assert !valid_key('a' + enc_n(cp, 2) + 'b')
	}
	for cp in 0 .. 0x800 {
		assert !valid_key('a' + enc_n(cp, 3) + 'b')
	}
	for cp in 0 .. 0x10000 {
		assert !valid_key('a' + enc_n(cp, 4) + 'b')
	}
}

fn test_value_range() {
	mut p := fresh(Options{})
	e1 := add_msg(mut p, rec('r', 'c', max_value))
	assert e1 == ''
	e2 := add_msg(mut p, rec('r', 'c', -max_value))
	assert e2 == ''
	e3 := add_msg(mut p, rec('r', 'c', i64(2147483647)))
	assert e3 == ''
	e4 := add_msg(mut p, rec('r', 'c', -i64(2147483648)))
	assert e4 == ''
	e5 := add_msg(mut p, rec('r', 'c', i64(2147483648)))
	assert e5 == ''
	assert p.record_count() == 5
	vals := [max_value + 1, -max_value - 1, i64(9223372036854775807), -i64(9223372036854775807),
		i64(2) * max_value]
	for v in vals {
		e6 := add_msg(mut p, rec('r', 'c', v))
		assert e6 == 'pivot: value out of range'
		e7 := batch_msg(mut p, [rec('r', 'c', 1), rec('r', 'c', v)])
		assert e7 == 'pivot: value out of range'
	}
	assert p.record_count() == 5
	t := build_ok(p, Query{})
	assert t.grand_total.sum == i64(2147483647)
	assert t.grand_total.min == -max_value
	assert t.grand_total.max == max_value
}

fn test_record_limit_and_atomic_batch() {
	mut p := fresh(Options{ max_records: 3 })
	load(mut p, [rec('a', 'x', 1), rec('a', 'x', 2)])
	e1 := batch_msg(mut p, [rec('a', 'x', 3), rec('a', 'x', 4)])
	assert e1 == 'pivot: record limit reached'
	assert p.record_count() == 2
	e2 := batch_msg(mut p, [rec('a', 'x', 99999999999999)])
	assert e2 == 'pivot: value out of range'
	assert p.record_count() == 2
	mut w := fresh(Options{ max_records: 4 })
	load(mut w, [rec('a', 'x', 1), rec('a', 'x', 2)])
	e3 := batch_msg(mut w, [rec('a', 'x', 3), rec('a', 'x', 99999999999999)])
	assert e3 == 'pivot: value out of range'
	assert w.record_count() == 2
	e4 := batch_msg(mut w, [rec('a', 'x', 3), rec('', 'x', 1)])
	assert e4 == 'pivot: invalid key'
	assert w.record_count() == 2
	e5 := add_msg(mut p, rec('a', 'x', 3))
	assert e5 == ''
	e6 := add_msg(mut p, rec('a', 'x', 4))
	assert e6 == 'pivot: record limit reached'
	e7 := batch_msg(mut p, []Record{})
	assert e7 == ''
	assert p.record_count() == 3
	t := build_ok(p, Query{})
	c := t.cell_at('a', 'x') or { panic('missing') }
	assert c.count == 3
	assert c.sum == 6
	// A full table reports the count before the invalid key of this record.
	e8 := batch_msg(mut p, [rec('', 'x', 1)])
	assert e8 == 'pivot: record limit reached'
}

fn test_batch_error_order() {
	over := max_value + 1
	mut p := fresh(Options{
		max_records: 3
		max_rows:    1
		max_cols:    1
	})
	load(mut p, [rec('a', 'x', 1)])
	// Within one record, either key comes before the value.
	e1 := batch_msg(mut p, [rec('', 'x', over)])
	assert e1 == 'pivot: invalid key'
	e2 := batch_msg(mut p, [rec('a', '', over)])
	assert e2 == 'pivot: invalid key'
	// Across records, the first bad record decides.
	e3 := batch_msg(mut p, [rec('a', 'x', over), rec('', 'x', 1)])
	assert e3 == 'pivot: value out of range'
	e4 := batch_msg(mut p, [rec('', 'x', 1), rec('a', 'x', over)])
	assert e4 == 'pivot: invalid key'
	// A bad record comes before new headers past both limits, even in an earlier record.
	e5 := batch_msg(mut p, [rec('b', 'y', 1), rec('a', 'x', over)])
	assert e5 == 'pivot: value out of range'
	e6 := batch_msg(mut p, [rec('b', 'y', 1), rec('a', '', 1)])
	assert e6 == 'pivot: invalid key'
	// Rows come before columns, even when the column overflows in an earlier record.
	e7 := batch_msg(mut p, [rec('b', 'y', 1)])
	assert e7 == 'pivot: row limit reached'
	e8 := batch_msg(mut p, [rec('a', 'y', 1), rec('b', 'x', 1)])
	assert e8 == 'pivot: row limit reached'
	// The record count comes before every one of them.
	e9 := batch_msg(mut p, [rec('', 'y', over), rec('b', 'y', over), rec('c', 'z', 1)])
	assert e9 == 'pivot: record limit reached'
	assert p.record_count() == 1
	// A zero Pivot has no room either, but reports that it is uninitialized.
	mut z := Pivot{}
	e10 := batch_msg(mut z, [rec('', 'x', over)])
	assert e10 == 'pivot: uninitialized'
}

fn test_max_records_limit_sums_exactly() {
	mut p := fresh(Options{
		max_records: max_records_limit
	})
	mut recs := []Record{}
	for i in 0 .. max_records_limit {
		recs << rec('r${i % 7}', 'c${i % 5}', if i % 2 == 0 { max_value } else { -max_value })
	}
	load(mut p, recs)
	assert p.record_count() == max_records_limit
	e1 := add_msg(mut p, rec('r0', 'c0', 1))
	assert e1 == 'pivot: record limit reached'
	e2 := batch_msg(mut p, [rec('r0', 'c0', 1)])
	assert e2 == 'pivot: record limit reached'
	assert p.record_count() == max_records_limit
	t := build_ok(p, Query{})
	assert conserved(t, max_records_limit, 0)
	mut q := fresh(Options{
		max_records: max_records_limit
	})
	mut same := []Record{}
	for _ in 0 .. max_records_limit {
		same << rec('r', 'c', max_value)
	}
	load(mut q, same)
	u := build_ok(q, Query{})
	assert u.grand_total.sum == i64(max_records_limit) * max_value
	assert u.grand_total.value == i64(max_records_limit) * max_value
	m := build_ok(q, Query{ agg: .mean_floor })
	assert m.grand_total.value == max_value
}

fn test_header_limits() {
	mut p := fresh(Options{
		max_rows: 2
		max_cols: 2
	})
	load(mut p, [rec('a', 'x', 1), rec('b', 'y', 2)])
	// Existing headers are accepted even though both axes are full.
	e1 := add_msg(mut p, rec('a', 'y', 3))
	assert e1 == ''
	e2 := add_msg(mut p, rec('b', 'x', 4))
	assert e2 == ''
	e3 := add_msg(mut p, rec('a', 'x', 5))
	assert e3 == ''
	e4 := add_msg(mut p, rec(sentinel_row, 'x', 1))
	assert e4 == 'pivot: row limit reached'
	e5 := add_msg(mut p, rec('a', sentinel_col, 1))
	assert e5 == 'pivot: column limit reached'
	assert p.record_count() == 5
	// A batch that overflows mid-way leaves nothing behind.
	bad := [rec('a', 'x', 1), rec('b', 'y', 1), rec('c', 'x', 1)]
	e6 := batch_msg(mut p, bad)
	assert e6 == 'pivot: row limit reached'
	e7 := batch_msg(mut p, [rec('a', 'x', 1), rec('a', 'z', 1)])
	assert e7 == 'pivot: column limit reached'
	assert p.record_count() == 5
}

fn test_header_limit_bounds() {
	mut p := fresh(Options{
		max_records: 600
		max_rows:    max_headers_limit
		max_cols:    max_headers_limit
	})
	mut many := []Record{}
	for i in 0 .. max_headers_limit {
		many << rec('r${i}', 'c${i}', 1)
	}
	e1 := batch_msg(mut p, many)
	assert e1 == ''
	assert p.record_count() == max_headers_limit
	e2 := add_msg(mut p, rec('r0', 'c0', 1))
	assert e2 == ''
	e3 := add_msg(mut p, rec('extra', 'c0', 1))
	assert e3 == 'pivot: row limit reached'
	e4 := add_msg(mut p, rec('r0', 'extra', 1))
	assert e4 == 'pivot: column limit reached'
	assert p.record_count() == max_headers_limit + 1
	t := build_ok(p, Query{})
	assert t.rows.len == max_headers_limit
	assert t.cols.len == max_headers_limit
	assert conserved(t, max_headers_limit + 1, i64(max_headers_limit + 1))
}

fn test_row_and_column_limits_are_independent() {
	mut p := fresh(Options{
		max_rows: 1
		max_cols: 3
	})
	e1 := batch_msg(mut p, [rec('a', 'x', 1), rec('a', 'y', 1), rec('a', 'z', 1)])
	assert e1 == ''
	e2 := add_msg(mut p, rec('b', 'x', 1))
	assert e2 == 'pivot: row limit reached'
	e3 := add_msg(mut p, rec('a', 'w', 1))
	assert e3 == 'pivot: column limit reached'
	mut q := fresh(Options{
		max_rows: 3
		max_cols: 1
	})
	e4 := batch_msg(mut q, [rec('a', 'x', 1), rec('b', 'x', 1), rec('c', 'x', 1)])
	assert e4 == ''
	e5 := add_msg(mut q, rec('a', 'y', 1))
	assert e5 == 'pivot: column limit reached'
	e6 := add_msg(mut q, rec('d', 'x', 1))
	assert e6 == 'pivot: row limit reached'
	assert p.record_count() == 3
	assert q.record_count() == 3
}

fn test_copy_on_write_isolation() {
	mut a := fresh(Options{})
	load(mut a, [rec('a', 'x', 1)])
	mut p := a
	mut q := a
	p.add(rec('p', 'x', 10)) or { panic('add') }
	q.add(rec('q', 'x', 20)) or { panic('add') }
	assert a.record_count() == 1
	assert p.records()[1].row_key == 'p'
	assert q.records()[1].row_key == 'q'
	assert p.record_count() == 2
	assert q.record_count() == 2
	mut r := a
	mut s := a
	r.add_batch([rec('r', 'x', 1), rec('r2', 'x', 1)]) or { panic('batch') }
	s.add_batch([rec('s', 'x', 2)]) or { panic('batch') }
	assert a.record_count() == 1
	assert r.record_count() == 3
	assert s.record_count() == 1 + 1
	assert s.records()[1].row_key == 's'
	assert r.records()[1].row_key == 'r'
	mut c := r
	c.clear() or { panic('clear') }
	assert c.record_count() == 0
	assert r.record_count() == 3
	c.add(rec('z', 'x', 1)) or { panic('add') }
	assert r.records()[0].row_key == 'a'
	assert c.records()[0].row_key == 'z'
	mut rs := a.records()
	rs[0] = rec('mutated', 'x', 7)
	assert a.records()[0].row_key == 'a'
	// A failing mutator also leaves the other copy untouched.
	mut d := a
	e1 := add_msg(mut d, rec('', 'x', 1))
	assert e1 == 'pivot: invalid key'
	assert d.record_count() == 1
	assert a.record_count() == 1
}

fn test_copies_share_until_either_side_is_edited() {
	mut a := fresh(Options{})
	load(mut a, [rec('a', 'x', 1)])
	mut b := a
	kept := a
	assert b.recs.data == a.recs.data
	// Editing the original leaves the copy unchanged.
	e1 := add_msg(mut a, rec('from-a', 'x', 2))
	assert e1 == ''
	assert b.records() == [rec('a', 'x', 1)]
	assert b.recs.data != a.recs.data
	// Editing the copy leaves the original unchanged.
	e2 := add_msg(mut b, rec('from-b', 'x', 3))
	assert e2 == ''
	assert a.records() == [rec('a', 'x', 1), rec('from-a', 'x', 2)]
	assert b.records() == [rec('a', 'x', 1), rec('from-b', 'x', 3)]
	mut c := a
	e3 := batch_msg(mut a, [rec('p', 'x', 4), rec('q', 'x', 5)])
	assert e3 == ''
	assert c.records() == [rec('a', 'x', 1), rec('from-a', 'x', 2)]
	e4 := clear_msg(mut a)
	assert e4 == ''
	assert a.record_count() == 0
	assert c.record_count() == 2
	e5 := clear_msg(mut c)
	assert e5 == ''
	assert b.record_count() == 2
	assert kept.records() == [rec('a', 'x', 1)]
}

fn test_clear_keeps_capacity() {
	mut p := fresh(Options{
		max_records: 3
		max_rows:    2
		max_cols:    2
	})
	load(mut p, [rec('a', 'x', 1), rec('b', 'y', 1), rec('a', 'y', 1)])
	e1 := add_msg(mut p, rec('a', 'x', 1))
	assert e1 == 'pivot: record limit reached'
	e2 := clear_msg(mut p)
	assert e2 == ''
	assert p.record_count() == 0
	empty := build_ok(p, Query{})
	assert empty.rows.len == 0
	load(mut p, [rec('a', 'x', 1), rec('b', 'y', 1), rec('a', 'y', 1)])
	assert p.record_count() == 3
	e3 := add_msg(mut p, rec('a', 'x', 1))
	assert e3 == 'pivot: record limit reached'
	e4 := clear_msg(mut p)
	assert e4 == ''
	e5 := add_msg(mut p, rec('a', 'x', 1))
	assert e5 == ''
	e6 := add_msg(mut p, rec('b', 'x', 1))
	assert e6 == ''
	e7 := add_msg(mut p, rec('c', 'x', 1))
	assert e7 == 'pivot: row limit reached'
	e8 := clear_msg(mut p)
	assert e8 == ''
	e9 := add_msg(mut p, rec('a', 'x', 1))
	assert e9 == ''
	e10 := add_msg(mut p, rec('a', 'y', 1))
	assert e10 == ''
	e11 := add_msg(mut p, rec('a', 'z', 1))
	assert e11 == 'pivot: column limit reached'
	assert p.record_count() == 2
}

fn test_clear_preserves_unequal_header_limits() {
	mut p := fresh(Options{
		max_rows: 1
		max_cols: 2
	})
	e1 := clear_msg(mut p)
	assert e1 == ''
	e2 := batch_msg(mut p, [rec('a', 'x', 1), rec('a', 'y', 1)])
	assert e2 == ''
	assert p.record_count() == 2
	e3 := add_msg(mut p, rec('b', 'x', 1))
	assert e3 == 'pivot: row limit reached'
	assert p.record_count() == 2
}

fn test_records_preserve_insertion_order() {
	mut p := fresh(Options{})
	ordered := [rec('z', 'x', 1), rec('a', 'x', 2)]
	load(mut p, ordered)
	assert p.records() == ordered
	e1 := add_msg(mut p, rec('m', 'x', 3))
	assert e1 == ''
	assert p.records() == [rec('z', 'x', 1), rec('a', 'x', 2), rec('m', 'x', 3)]
}

fn test_zero_and_decoded_fail_closed() {
	mut z := Pivot{}
	assert z.record_count() == 0
	assert z.records().len == 0
	e1 := add_msg(mut z, rec('a', 'b', 1))
	assert e1 == 'pivot: uninitialized'
	e2 := batch_msg(mut z, []Record{})
	assert e2 == 'pivot: uninitialized'
	e3 := clear_msg(mut z)
	assert e3 == 'pivot: uninitialized'
	e4 := build_msg(z, Query{})
	assert e4 == 'pivot: uninitialized'
	fixtures := ['{}', '{"initialized":true}',
		'{"initialized":true,"max_records":5,"max_rows":5,"max_cols":5}',
		'{"initialized":true,"max_records":5,"max_rows":5,"max_cols":5,"recs":[{"row_key":"a","col_key":"b","value":1}]}']
	mut decoded := 0
	for f in fixtures {
		mut d := json2.decode[Pivot](f) or { continue }
		decoded++
		assert d.record_count() == 0
		assert d.records().len == 0
		e5 := add_msg(mut d, rec('a', 'b', 1))
		assert e5 == 'pivot: uninitialized'
		e6 := batch_msg(mut d, [rec('a', 'b', 1)])
		assert e6 == 'pivot: uninitialized'
		e7 := clear_msg(mut d)
		assert e7 == 'pivot: uninitialized'
		e8 := build_msg(d, Query{})
		assert e8 == 'pivot: uninitialized'
	}
	// Every object decodes, so no fixture skips the checks above.
	assert decoded == fixtures.len
	assert decoded >= 3
	mut failed := false
	json2.decode[Pivot]('[1,2]') or { failed = true }
	assert failed
}

fn test_unnamed_enums_refused() {
	p := fresh(Options{})
	for bad in [42, -1, 5] {
		a := unsafe { Agg(bad) }
		e1 := build_msg(p, Query{ agg: a })
		assert e1 == 'pivot: invalid query'
	}
	for bad in [4, 42, -1] {
		s := unsafe { SortAxis(bad) }
		e2 := build_msg(p, Query{ row_sort: s })
		assert e2 == 'pivot: invalid query'
		e3 := build_msg(p, Query{ col_sort: s })
		assert e3 == 'pivot: invalid query'
	}
	e4 := build_msg(p, Query{ agg: .mean_floor, row_sort: .total_asc, col_sort: .total_asc })
	assert e4 == ''
	bad := [42]
	e5 := build_msg(Pivot{}, Query{ agg: unsafe { Agg(bad[0]) } })
	assert e5 == 'pivot: uninitialized'
}

fn test_error_text_is_fixed() {
	mut p := fresh(Options{
		max_records: 2
		max_rows:    1
		max_cols:    1
	})
	load(mut p, [rec('a', 'b', 1)])
	m1 := add_msg(mut p, rec(sentinel_row + '\x01', 'b', 1))
	m2 := add_msg(mut p, rec('a', sentinel_col + '\x01', 1))
	m3 := add_msg(mut p, rec('a', 'b', 123456789012345))
	m4 := add_msg(mut p, rec(sentinel_row, 'b', 1))
	m5 := add_msg(mut p, rec('a', sentinel_col, 1))
	m6 := batch_msg(mut p, [rec(sentinel_row, sentinel_col, 1), rec('a', 'b', 1)])
	assert m1 == 'pivot: invalid key'
	assert m2 == 'pivot: invalid key'
	assert m3 == 'pivot: value out of range'
	assert m4 == 'pivot: row limit reached'
	assert m5 == 'pivot: column limit reached'
	assert m6 == 'pivot: record limit reached'
	for m in [m1, m2, m3, m4, m5, m6] {
		assert !m.contains('SENTINEL')
		assert !m.contains('123456789')
	}
	m7 := new_msg(Options{ max_records: 777777 })
	assert m7 == 'pivot: invalid options'
	assert !m7.contains('777777')
	huge := [31337]
	m8 := build_msg(p, Query{ agg: unsafe { Agg(huge[0]) } })
	assert m8 == 'pivot: invalid query'
	assert !m8.contains('31337')
	mut z := Pivot{}
	e1 := add_msg(mut z, rec(sentinel_row, 'b', 1))
	assert e1 == 'pivot: uninitialized'
	e2 := clear_msg(mut z)
	assert e2 == 'pivot: uninitialized'
	e3 := build_msg(z, Query{})
	assert e3 == 'pivot: uninitialized'
	e4 := batch_msg(mut z, [rec(sentinel_row, 'b', 1)])
	assert e4 == 'pivot: uninitialized'
}

fn test_aggregation_modes() {
	mut p := fresh(Options{})
	load(mut p, [rec('r1', 'c1', 5), rec('r1', 'c1', -2), rec('r1', 'c1', 10), rec('r1', 'c2', -7),
		rec('r1', 'c2', 0), rec('r2', 'c2', 9)])
	assert p.record_count() == 6
	for ag in [Agg.sum, .count, .min, .max, .mean_floor] {
		t := build_ok(p, Query{ agg: ag })
		assert conserved(t, 6, 15)
		c11 := t.cell_at('r1', 'c1') or { panic('c11') }
		c12 := t.cell_at('r1', 'c2') or { panic('c12') }
		c22 := t.cell_at('r2', 'c2') or { panic('c22') }
		e := t.cell_at('r2', 'c1') or { panic('empty') }
		assert c11.count == 3 && c11.sum == 13 && c11.min == -2 && c11.max == 10
		assert c12.count == 2 && c12.sum == -7 && c12.min == -7 && c12.max == 0
		assert c22.count == 1 && c22.sum == 9 && c22.min == 9 && c22.max == 9
		assert !e.has_value
		assert e.count == 0 && e.sum == 0 && e.min == 0 && e.max == 0 && e.value == 0
		assert c11.has_value && c12.has_value && c22.has_value
		assert t.grand_total.min == -7 && t.grand_total.max == 10
		want11, want12, want22, wantg := match ag {
			.sum { i64(13), i64(-7), i64(9), i64(15) }
			.count { i64(3), i64(2), i64(1), i64(6) }
			.min { i64(-2), i64(-7), i64(9), i64(-7) }
			.max { i64(10), i64(0), i64(9), i64(10) }
			.mean_floor { i64(4), i64(-4), i64(9), i64(2) }
		}
		assert c11.value == want11
		assert c12.value == want12
		assert c22.value == want22
		assert t.grand_total.value == wantg
	}
}

fn test_negative_mean_floor() {
	cases := [[-7, 2, -4], [-6, 2, -3], [-1, 2, -1], [-1, 3, -1], [7, 2, 3], [0, 3, 0], [-5, 1,
		-5], [-10, 4, -3], [-12, 4, -3], [-13, 4, -4]]
	for cs in cases {
		mut p := fresh(Options{})
		// n records summing to cs[0]: n-1 zeros and the remainder.
		mut recs := []Record{}
		for _ in 0 .. cs[1] - 1 {
			recs << rec('r', 'c', 0)
		}
		recs << rec('r', 'c', i64(cs[0]))
		load(mut p, recs)
		t := build_ok(p, Query{ agg: .mean_floor })
		assert t.grand_total.value == i64(cs[2])
		assert t.row_totals[0].value == i64(cs[2])
		assert t.col_totals[0].value == i64(cs[2])
		assert t.cells[0][0].value == i64(cs[2])
	}
	mut p := fresh(Options{})
	load(mut p, [rec('r', 'c', -max_value), rec('r', 'c', -max_value + 1)])
	t := build_ok(p, Query{ agg: .mean_floor })
	assert t.grand_total.value == -max_value
}

fn test_grand_total_uses_raw_records() {
	mut p := fresh(Options{})
	// Raw mean: -3 over 6 floors to -1. Mean of the cell means: (-4 + 1) / 2 floors to -2.
	load(mut p, [rec('a', 'x', -7), rec('a', 'x', 0), rec('b', 'y', 1), rec('b', 'y', 1),
		rec('b', 'y', 1), rec('b', 'y', 1)])
	t := build_ok(p, Query{ agg: .mean_floor })
	assert t.cells[0][0].value == -4
	assert t.cells[1][1].value == 1
	assert t.grand_total.value == -1
	assert t.row_totals[0].value == -4
	assert t.row_totals[1].value == 1
	assert t.grand_total.min == -7
	assert t.grand_total.max == 1
	assert t.grand_total.count == 6
	assert t.grand_total.sum == -3
}

fn test_empty_table_and_cell_at() {
	p := fresh(Options{})
	t := build_ok(p, Query{})
	assert t.rows.len == 0 && t.cols.len == 0 && t.cells.len == 0
	assert t.row_totals.len == 0 && t.col_totals.len == 0
	assert t.grand_total.count == 0 && !t.grand_total.has_value && t.grand_total.value == 0
	assert t.grand_total.min == 0 && t.grand_total.max == 0
	assert conserved(t, 0, 0)
	mut missing := false
	t.cell_at('a', 'b') or { missing = true }
	assert missing
	mut q := fresh(Options{})
	load(mut q, [rec('a', 'x', 1)])
	u := build_ok(q, Query{})
	mut r := false
	u.cell_at('zz', 'x') or { r = true }
	mut c := false
	u.cell_at('a', 'zz') or { c = true }
	assert r && c
	hit := u.cell_at('a', 'x') or { panic('hit') }
	assert hit.value == 1
	// Hand-built tables with ragged cells never index out of range.
	rag := Table{
		rows:  ['a', 'b']
		cols:  ['x', 'y']
		cells: [[Cell{
			count: 1
		}]]
	}
	mut b1 := false
	rag.cell_at('b', 'x') or { b1 = true }
	mut b2 := false
	rag.cell_at('a', 'y') or { b2 = true }
	assert b1 && b2
	ok := rag.cell_at('a', 'x') or { panic('rag') }
	assert ok.count == 1
}

fn names(t Table) string {
	return t.rows.join(',') + '|' + t.cols.join(',')
}

fn test_sort_axes() {
	mut p := fresh(Options{})
	// Row sums: b=30, a=30, c=5, Z=40; column sums: y=40, x=25, w=40.
	load(mut p, [rec('b', 'x', 20), rec('b', 'y', 10), rec('a', 'x', 5), rec('a', 'y', 25),
		rec('c', 'w', 5), rec('Z', 'w', 35), rec('Z', 'y', 5)])
	mut t := build_ok(p, Query{ row_sort: .key_asc, col_sort: .key_asc })
	assert names(t) == 'Z,a,b,c|w,x,y'
	t = build_ok(p, Query{ row_sort: .key_desc, col_sort: .key_desc })
	assert names(t) == 'c,b,a,Z|y,x,w'
	t = build_ok(p, Query{ row_sort: .total_desc, col_sort: .total_desc })
	assert names(t) == 'Z,a,b,c|w,y,x'
	t = build_ok(p, Query{ row_sort: .total_asc, col_sort: .total_asc })
	assert names(t) == 'c,a,b,Z|x,w,y'
	t = build_ok(p, Query{ agg: .count, row_sort: .total_desc, col_sort: .total_asc })
	// Row counts: b=2, a=2, c=1, Z=2; column counts: x=2, y=3, w=2.
	assert names(t) == 'Z,a,b,c|w,x,y'
	t = build_ok(p, Query{ agg: .max, row_sort: .total_desc, col_sort: .total_desc })
	// Row max: b=20, a=25, c=5, Z=35; column max: x=20, y=25, w=35.
	assert names(t) == 'Z,a,b,c|w,y,x'
	t = build_ok(p, Query{ agg: .min, row_sort: .total_asc, col_sort: .total_asc })
	// Row min: b=10, a=5, c=5, Z=5; column min: x=5, y=5, w=5.
	assert names(t) == 'Z,a,c,b|w,x,y'
}

fn test_sorting_reorders_cells_and_ignores_insertion_order() {
	recs := [rec('b', 'x', 20), rec('b', 'y', 10), rec('a', 'x', 5), rec('a', 'y', 25),
		rec('c', 'w', 5), rec('Z', 'w', 35), rec('Z', 'y', 5), rec('b', 'x', -3)]
	mut rev := []Record{}
	for i := recs.len - 1; i >= 0; i-- {
		rev << recs[i]
	}
	mut p := fresh(Options{})
	load(mut p, recs)
	mut q := fresh(Options{})
	load(mut q, rev)
	axes := [SortAxis.key_asc, .key_desc, .total_desc, .total_asc]
	for ag in [Agg.sum, .count, .min, .max, .mean_floor] {
		for rs in axes {
			for cs in axes {
				qq := Query{
					agg:      ag
					row_sort: rs
					col_sort: cs
				}
				t := build_ok(p, qq)
				u := build_ok(q, qq)
				assert flat(t) == flat(u)
				assert conserved(t, 8, 102)
				base := build_ok(p, Query{ agg: ag })
				for r in t.rows {
					for c in t.cols {
						a := t.cell_at(r, c) or { panic('a') }
						b := base.cell_at(r, c) or { panic('b') }
						assert cell_str(a) == cell_str(b)
					}
				}
				for i, r in t.rows {
					j := index_of(base.rows, r)
					assert cell_str(t.row_totals[i]) == cell_str(base.row_totals[j])
				}
				for i, c in t.cols {
					j := index_of(base.cols, c)
					assert cell_str(t.col_totals[i]) == cell_str(base.col_totals[j])
				}
			}
		}
	}
}

fn test_tie_break_is_byte_order() {
	mut p := fresh(Options{})
	load(mut p, [rec('b', 'q', 1), rec('a', 'q', 1), rec('\xc3\xa9', 'q', 1), rec('B', 'q', 1),
		rec('c', 'q', 2), rec('d', 'q', 0)])
	t := build_ok(p, Query{ row_sort: .total_desc })
	assert t.rows == ['c', 'B', 'a', 'b', '\xc3\xa9', 'd']
	u := build_ok(p, Query{ row_sort: .total_asc })
	assert u.rows == ['d', 'B', 'a', 'b', '\xc3\xa9', 'c']
	k := build_ok(p, Query{ row_sort: .key_desc })
	assert k.rows == ['\xc3\xa9', 'd', 'c', 'b', 'a', 'B']
	j := build_ok(p, Query{ row_sort: .key_asc })
	assert j.rows == ['B', 'a', 'b', 'c', 'd', '\xc3\xa9']
}

struct Ref {
mut:
	cells map[string][]i64
	rows  map[string][]i64
	cols  map[string][]i64
	all   []i64
}

fn ref_cell(vals []i64, ag Agg) string {
	if vals.len == 0 {
		return '0,0,0,0,0,false;'
	}
	mut s := i64(0)
	mut lo := vals[0]
	mut hi := vals[0]
	for v in vals {
		s += v
		if v < lo {
			lo = v
		}
		if v > hi {
			hi = v
		}
	}
	n := i64(vals.len)
	m := ((s % n) + n) % n
	val := match ag {
		.sum { s }
		.count { n }
		.min { lo }
		.max { hi }
		.mean_floor { (s - m) / n }
	}
	return '${vals.len},${s},${lo},${hi},${val},true;'
}

fn ref_value(vals []i64, ag Agg) i64 {
	parts := ref_cell(vals, ag).split(',')
	return parts[4].i64()
}

fn ref_order(keys map[string][]i64, axis SortAxis, ag Agg) []string {
	mut left := []string{}
	for k, _ in keys {
		left << k
	}
	mut out := []string{}
	for left.len > 0 {
		mut best := 0
		for i in 1 .. left.len {
			a := left[i]
			b := left[best]
			va := ref_value(keys[a], ag)
			vb := ref_value(keys[b], ag)
			better := match axis {
				.key_asc { a < b }
				.key_desc { a > b }
				.total_desc { va > vb || (va == vb && a < b) }
				.total_asc { va < vb || (va == vb && a < b) }
			}
			if better {
				best = i
			}
		}
		out << left[best]
		left.delete(best)
	}
	return out
}

fn ref_flat(r Ref, q Query) string {
	rows := ref_order(r.rows, q.row_sort, q.agg)
	cols := ref_order(r.cols, q.col_sort, q.agg)
	mut s := '${rows}|${cols}|'
	for rk in rows {
		for ck in cols {
			s += ref_cell(r.cells[rk + '\x00' + ck], q.agg)
		}
		s += '/'
	}
	for rk in rows {
		s += ref_cell(r.rows[rk], q.agg)
	}
	s += '|'
	for ck in cols {
		s += ref_cell(r.cols[ck], q.agg)
	}
	return s + '|' + ref_cell(r.all, q.agg)
}

fn test_random_oracle() {
	pool := ['a', 'b', 'c', 'North America', 'Q1 2026', 'B', '\xc3\xa9', 'z', 'Z', 'm n', '1',
		'10', '2']
	aggs := [Agg.sum, .count, .min, .max, .mean_floor]
	axes := [SortAxis.key_asc, .key_desc, .total_desc, .total_asc]
	mut rng := Rng{
		s: 0x9e3779b97f4a7c15
	}
	for _ in 0 .. 2000 {
		n := rng.below(41)
		nr := 1 + rng.below(pool.len)
		nc := 1 + rng.below(pool.len)
		mode := rng.below(3)
		mut recs := []Record{}
		mut ref := Ref{}
		mut total := i64(0)
		for _ in 0 .. n {
			rk := pool[rng.below(nr)]
			ck := pool[rng.below(nc)]
			mut v := i64(rng.below(21)) - 10
			if mode == 1 {
				v = i64(rng.next() % u64(2 * max_value + 1)) - max_value
			} else if mode == 2 {
				v = i64(rng.below(2000001)) - 1000000
			}
			recs << rec(rk, ck, v)
			ref.cells[rk + '\x00' + ck] << v
			ref.rows[rk] << v
			ref.cols[ck] << v
			ref.all << v
			total += v
		}
		mut p := fresh(Options{})
		if rng.below(2) == 0 {
			load(mut p, recs)
		} else {
			for r in recs {
				e1 := add_msg(mut p, r)
				assert e1 == ''
			}
		}
		assert p.record_count() == n
		q := Query{
			agg:      aggs[rng.below(5)]
			row_sort: axes[rng.below(4)]
			col_sort: axes[rng.below(4)]
		}
		t := build_ok(p, q)
		assert flat(t) == ref_flat(ref, q)
		assert conserved(t, n, total)
	}
}
