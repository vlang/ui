module gantt

import x.json2

const fs = LinkKind.finish_to_start
const ss = LinkKind.start_to_start
const ff_kind = LinkKind.finish_to_finish
const sf = LinkKind.start_to_finish

struct Rng {
mut:
	state u64
}

fn (mut r Rng) next() u64 {
	r.state = r.state * 6364136223846793005 + 1442695040888963407
	return r.state >> 33
}

fn (mut r Rng) below(n int) int {
	return int(r.next() % u64(n))
}

fn mk() Schedule {
	return new() or { panic('new failed') }
}

fn put(mut s Schedule, id string, d int) {
	s.add_task(TaskSpec{ id: id, duration: d }) or { panic('add_task failed') }
}

fn lnk(mut s Schedule, a string, b string, kind LinkKind, lag i64) {
	s.add_link(Link{ from_id: a, to_id: b, kind: kind, lag: lag }) or { panic('add_link failed') }
}

fn plan_of(s Schedule) Plan {
	return s.solve() or { panic('solve failed') }
}

fn add_fails(mut s Schedule, spec TaskSpec) bool {
	s.add_task(spec) or { return true }
	return false
}

fn upd_fails(mut s Schedule, spec TaskSpec) bool {
	s.update_task(spec) or { return true }
	return false
}

fn link_fails(mut s Schedule, l Link) bool {
	s.add_link(l) or { return true }
	return false
}

fn rmt_fails(mut s Schedule, id string) bool {
	s.remove_task(id) or { return true }
	return false
}

fn rml_fails(mut s Schedule, a string, b string, kind LinkKind) bool {
	s.remove_link(a, b, kind) or { return true }
	return false
}

fn solve_fails(s Schedule) bool {
	s.solve() or { return true }
	return false
}

fn rmt(mut s Schedule, id string) bool {
	return s.remove_task(id) or { panic('remove_task failed') }
}

fn rml(mut s Schedule, a string, b string, kind LinkKind) bool {
	return s.remove_link(a, b, kind) or { panic('remove_link failed') }
}

fn snap(s Schedule) string {
	return snap_string(s.tasks(), s.links())
}

fn row(p Plan, id string) ScheduledTask {
	for t in p.tasks {
		if t.id == id {
			return t
		}
	}
	panic('task missing from plan')
}

fn expect(p Plan, id string, es i64, ef i64, ls i64, lf i64, tf i64, ff i64) {
	t := row(p, id)
	assert t.early_start == es
	assert t.early_finish == ef
	assert t.late_start == ls
	assert t.late_finish == lf
	assert t.total_float == tf
	assert t.free_float == ff
	assert t.critical == (tf == 0)
}

fn pair(kind LinkKind, lag i64, da int, db int, min_a i64) Plan {
	mut s := mk()
	s.add_task(TaskSpec{ id: 'a', duration: da, min_start: min_a }) or { panic('add failed') }
	put(mut s, 'b', db)
	lnk(mut s, 'a', 'b', kind, lag)
	return plan_of(s)
}

fn enc(cp int) string {
	if cp < 0x80 {
		return [u8(cp)].bytestr()
	}
	if cp < 0x800 {
		return [u8(0xc0 + cp / 64), u8(0x80 + cp % 64)].bytestr()
	}
	if cp < 0x10000 {
		return [u8(0xe0 + cp / 4096), u8(0x80 + (cp / 64) % 64), u8(0x80 + cp % 64)].bytestr()
	}
	return [u8(0xf0 + cp / 262144), u8(0x80 + (cp / 4096) % 64), u8(0x80 + (cp / 64) % 64),
		u8(0x80 + cp % 64)].bytestr()
}

fn space_cps() []int {
	return [9, 10, 11, 12, 13, 0x20, 0x85, 0xa0, 0x1680, 0x2000, 0x2001, 0x2002, 0x2003, 0x2004,
		0x2005, 0x2006, 0x2007, 0x2008, 0x2009, 0x200a, 0x2028, 0x2029, 0x202f, 0x205f, 0x3000]
}

fn bidi_cps() []int {
	return [0x61c, 0x200e, 0x200f, 0x202a, 0x202b, 0x202c, 0x202d, 0x202e, 0x2066, 0x2067, 0x2068,
		0x2069]
}

fn id_ok(id string) bool {
	mut s := mk()
	s.add_task(TaskSpec{ id: id }) or { return false }
	return true
}

fn title_ok(title string) bool {
	mut s := mk()
	s.add_task(TaskSpec{ id: 'a', title: title }) or { return false }
	return true
}

fn assert_inert(mut d Schedule) {
	f1 := add_fails(mut d, TaskSpec{ id: 'a' })
	f2 := upd_fails(mut d, TaskSpec{ id: 'a' })
	f3 := rmt_fails(mut d, 'a')
	f4 := link_fails(mut d, Link{ from_id: 'a', to_id: 'b' })
	f5 := rml_fails(mut d, 'a', 'b', fs)
	f6 := solve_fails(d)
	assert f1 && f2 && f3 && f4 && f5 && f6
	assert d.tasks().len == 0
	assert d.links().len == 0
}

fn test_zero_value_fails_closed() {
	mut z := Schedule{}
	assert_inert(mut z)
}

fn test_forged_json_fails_closed() {
	// A fallback value here would hide a decode error behind the zero-value test.
	for raw in ['{"initialized":true}', '{}', '{"initialized":true,"max_tasks":9,"max_links":9}',
		'{"initialized":true,"task_list":[{"id":"a"}],"link_list":[]}'] {
		mut d := json2.decode[Schedule](raw) or { panic('object refused') }
		assert_inert(mut d)
	}
	mut refused := false
	json2.decode[Schedule]('[1,2]') or { refused = true }
	assert refused
}

fn test_new_bounds() {
	assert max_tasks_limit == 512 && default_max_tasks == 256
	assert max_links_limit == 2048 && default_max_links == 1024
	assert max_id_bytes == 64 && max_title_bytes == 256
	assert max_duration == 1_000_000_000 && max_lag == 1_000_000_000
	d := Options{}
	assert d.max_tasks == default_max_tasks && d.max_links == default_max_links
	new(max_tasks: max_tasks_limit, max_links: max_links_limit) or { panic('limits refused') }
	new(max_tasks: 1, max_links: 1) or { panic('minimum refused') }
	for o in [Options{
		max_tasks: max_tasks_limit + 1
	}, Options{
		max_tasks: 0
	}, Options{
		max_tasks: -1
	}, Options{
		max_links: max_links_limit + 1
	}, Options{
		max_links: 0
	}, Options{
		max_links: -1
	}] {
		mut refused := false
		new(o) or { refused = true }
		assert refused
	}
}

fn test_task_field_bounds() {
	mut s := mk()
	chk1 := add_fails(mut s, TaskSpec{ id: 'lo', duration: 0, min_start: 0 })
	assert !chk1
	chk2 := add_fails(mut s, TaskSpec{ id: 'hi', duration: max_duration, min_start: max_duration })
	assert !chk2
	before := snap(s)
	bad := [TaskSpec{
		id:       'x'
		duration: max_duration + 1
	}, TaskSpec{
		id:       'x'
		duration: -1
	}, TaskSpec{
		id:       'x'
		duration: max_int
	}, TaskSpec{
		id:       'x'
		duration: min_int
	}, TaskSpec{
		id:        'x'
		min_start: max_duration + 1
	}, TaskSpec{
		id:        'x'
		min_start: -1
	}, TaskSpec{
		id:        'x'
		min_start: max_i64
	}, TaskSpec{
		id:        'x'
		min_start: min_i64
	}]
	for spec in bad {
		f := add_fails(mut s, spec)
		g := upd_fails(mut s, TaskSpec{ ...spec, id: 'lo' })
		assert f && g
	}
	assert snap(s) == before
}

fn test_task_capacity_and_duplicates() {
	mut s := new(max_tasks: 3)!
	put(mut s, 'a', 1)
	put(mut s, 'b', 1)
	// One place is still free, so only the duplicate rule can refuse this.
	room := snap(s)
	f1 := add_fails(mut s, TaskSpec{ id: 'a', title: 'other' })
	assert f1
	assert snap(s) == room
	put(mut s, 'c', 1)
	before := snap(s)
	f2 := add_fails(mut s, TaskSpec{ id: 'd' })
	assert f2
	assert snap(s) == before
	mut d := mk()
	for i in 0 .. default_max_tasks {
		put(mut d, 't${i}', 1)
	}
	f3 := add_fails(mut d, TaskSpec{ id: 'extra' })
	assert f3
	assert d.tasks().len == default_max_tasks
}

fn test_link_capacity_and_duplicates() {
	mut s := new(max_links: 2)!
	for id in ['a', 'b', 'c', 'd'] {
		put(mut s, id, 1)
	}
	lnk(mut s, 'a', 'b', fs, 0)
	// One place is still free, so only the duplicate rule can refuse this.
	room := snap(s)
	f1 := link_fails(mut s, Link{ from_id: 'a', to_id: 'b', kind: fs, lag: 5 })
	assert f1
	assert snap(s) == room
	lnk(mut s, 'a', 'b', ss, 0)
	before := snap(s)
	f2 := link_fails(mut s, Link{ from_id: 'b', to_id: 'c' })
	assert f2
	assert snap(s) == before
	chk3 := rml(mut s, 'a', 'b', ss)
	assert chk3
	lnk(mut s, 'a', 'b', ss, 3)
	mut d := mk()
	for i in 0 .. 50 {
		put(mut d, 't${i}', 1)
	}
	mut added := 0
	for i in 0 .. 50 {
		for j in i + 1 .. 50 {
			if added < default_max_links {
				lnk(mut d, 't${i}', 't${j}', fs, 0)
				added++
			}
		}
	}
	assert d.links().len == default_max_links
	f3 := link_fails(mut d, Link{ from_id: 't48', to_id: 't49', kind: ss })
	assert f3
	assert d.links().len == default_max_links
}

fn test_link_validation() {
	mut s := mk()
	put(mut s, 'a', 1)
	put(mut s, 'b', 1)
	lnk(mut s, 'a', 'b', fs, max_lag)
	f0 := link_fails(mut s, Link{
		from_id: 'b'
		to_id:   'a'
	})
	assert f0
	before := snap(s)
	bad_k := [42]
	neg_k := [-1]
	unnamed := unsafe { LinkKind(bad_k[0]) }
	negative := unsafe { LinkKind(neg_k[0]) }
	for l in [Link{
		from_id: 'a'
		to_id:   'a'
	}, Link{
		from_id: 'a'
		to_id:   'zz'
	}, Link{
		from_id: 'zz'
		to_id:   'b'
	}, Link{
		from_id: 'a'
		to_id:   'b'
		kind:    ss
		lag:     max_lag + 1
	}, Link{
		from_id: 'a'
		to_id:   'b'
		kind:    ss
		lag:     -max_lag - 1
	}, Link{
		from_id: 'a'
		to_id:   'b'
		kind:    ss
		lag:     max_i64
	}, Link{
		from_id: 'a'
		to_id:   'b'
		kind:    ss
		lag:     min_i64
	}, Link{
		from_id: 'a'
		to_id:   'b'
		kind:    unnamed
	}, Link{
		from_id: 'a'
		to_id:   'b'
		kind:    negative
	}, Link{
		from_id: ''
		to_id:   'b'
	}, Link{
		from_id: 'a'
		to_id:   'b\xc2'
	}, Link{
		from_id: 'a b'
		to_id:   'b'
	}] {
		f := link_fails(mut s, l)
		assert f
	}
	assert snap(s) == before
	lnk(mut s, 'a', 'b', ss, -max_lag)
	lnk(mut s, 'a', 'b', ff_kind, 0)
	lnk(mut s, 'a', 'b', sf, max_lag)
	assert s.links().len == 4
}

fn test_cycles_refused() {
	mut s := mk()
	for id in ['a', 'b', 'c', 'd'] {
		put(mut s, id, 1)
	}
	f0 := link_fails(mut s, Link{ from_id: 'a', to_id: 'a', kind: sf })
	assert f0
	lnk(mut s, 'a', 'b', fs, 0)
	f1 := link_fails(mut s, Link{ from_id: 'b', to_id: 'a', kind: ss, lag: -3 })
	assert f1
	lnk(mut s, 'b', 'c', ss, 0)
	lnk(mut s, 'c', 'd', ff_kind, 0)
	before := snap(s)
	for k in [fs, ss, ff_kind, sf] {
		f2 := link_fails(mut s, Link{ from_id: 'd', to_id: 'a', kind: k })
		f3 := link_fails(mut s, Link{ from_id: 'c', to_id: 'a', kind: k })
		f4 := link_fails(mut s, Link{ from_id: 'd', to_id: 'b', kind: k })
		assert f2 && f3 && f4
	}
	assert snap(s) == before
	lnk(mut s, 'a', 'd', fs, 0)
	chk4 := rml(mut s, 'b', 'c', ss)
	assert chk4
	lnk(mut s, 'd', 'b', fs, 0)
	f5 := link_fails(mut s, Link{ from_id: 'b', to_id: 'a' })
	assert f5
}

fn test_malformed_ids_error_before_lookup() {
	mut s := mk()
	put(mut s, 'a', 1)
	put(mut s, 'b', 1)
	lnk(mut s, 'a', 'b', fs, 0)
	bad_k := [9]
	unnamed := unsafe { LinkKind(bad_k[0]) }
	for id in ['', 'a\xc2', 'a b', '\xc3\xc3', 'a\x00', 'a\xe2\x80\xae', 'a\xc2\xa0'] {
		f1 := rmt_fails(mut s, id)
		f2 := rml_fails(mut s, id, 'b', fs)
		f3 := rml_fails(mut s, 'a', id, fs)
		f4 := upd_fails(mut s, TaskSpec{ id: id })
		assert f1 && f2 && f3 && f4
	}
	f5 := rml_fails(mut s, 'a', 'b', unnamed)
	assert f5
	chk5 := rmt(mut s, 'unknown')
	assert !chk5
	chk6 := rml(mut s, 'a', 'b', ss)
	assert !chk6
	chk7 := rml(mut s, 'b', 'a', fs)
	assert !chk7
	chk8 := rml(mut s, 'a', 'zz', fs)
	assert !chk8
	f6 := upd_fails(mut s, TaskSpec{ id: 'unknown' })
	assert f6
	assert s.links().len == 1 && s.tasks().len == 2
}

fn test_errors_never_echo_input() {
	mut s := mk()
	put(mut s, 'a', 1)
	put(mut s, 'SECRETdup', 1)
	lnk(mut s, 'a', 'SECRETdup', fs, 0)
	secret := 'SECRETtoken\xc2'
	mut msgs := []string{}
	s.add_task(TaskSpec{ id: secret }) or { msgs << err.msg() }
	s.add_task(TaskSpec{ id: 'SECRETtitle', title: 'SECRETbad\x01' }) or { msgs << err.msg() }
	s.add_task(TaskSpec{ id: 'SECRETbidi\xe2\x80\xae' }) or { msgs << err.msg() }
	s.update_task(TaskSpec{ id: 'SECRETunknown' }) or { msgs << err.msg() }
	s.remove_task(secret) or { msgs << err.msg() }
	s.add_link(Link{ from_id: 'a', to_id: secret }) or { msgs << err.msg() }
	s.add_link(Link{ from_id: 'a', to_id: 'SECRETunknown' }) or { msgs << err.msg() }
	s.remove_link(secret, 'a', fs) or { msgs << err.msg() }
	// Valid ids pass the text rules and reach the duplicate and cycle errors.
	s.add_task(TaskSpec{ id: 'SECRETdup' }) or { msgs << err.msg() }
	s.add_link(Link{ from_id: 'a', to_id: 'SECRETdup' }) or { msgs << err.msg() }
	s.add_link(Link{ from_id: 'SECRETdup', to_id: 'a' }) or { msgs << err.msg() }
	assert msgs.len == 11
	assert msgs[8].contains('duplicate task') && msgs[9].contains('duplicate link')
	assert msgs[10].contains('cycle')
	for m in msgs {
		assert !m.contains('SECRET')
		assert m.len > 0
	}
}

fn test_utf8_identifier_exact_classes() {
	assert space_cps().len == 25
	assert bidi_cps().len == 12
	for cp in 0 .. 0x3100 {
		mut id_bad := cp < 0x20 || (cp >= 0x7f && cp <= 0x9f)
		mut title_bad := id_bad
		if cp in bidi_cps() {
			id_bad = true
			title_bad = true
		}
		if cp in space_cps() {
			id_bad = true
		}
		if cp == 0x2028 || cp == 0x2029 {
			title_bad = true
		}
		ok_id := id_ok('x' + enc(cp) + 'y')
		ok_title := title_ok('x' + enc(cp) + 'y')
		assert ok_id == !id_bad
		assert ok_title == !title_bad
	}
	for cp in [0x3100, 0x7ff, 0x800, 0xd7ff, 0xe000, 0xfeff, 0xfffd, 0xffff, 0x10000, 0x1f600,
		0x10ffff] {
		ok_id := id_ok('x' + enc(cp))
		ok_title := title_ok(enc(cp))
		assert ok_id && ok_title
	}
	for cp in [0xd800, 0xdbff, 0xdc00, 0xdfff, 0x110000, 0x1fffff] {
		ok_id := id_ok('x' + enc(cp))
		ok_title := title_ok(enc(cp))
		assert !ok_id && !ok_title
	}
}

fn test_utf8_neighbors() {
	for cp in [0xa1, 0x167f, 0x1681, 0x1fff, 0x200b, 0x200d, 0x2027, 0x2060, 0x2065, 0x206a, 0x3001,
		0x61b, 0x61d] {
		ok_id := id_ok(enc(cp))
		assert ok_id
	}
	for cp in [0x85, 0xa0, 0x1680, 0x2000, 0x200a, 0x2028, 0x202a, 0x202f, 0x205f, 0x3000, 0x2066,
		0x2069, 0x61c] {
		ok_id := id_ok(enc(cp))
		assert !ok_id
	}
	for cp in [0x20, 0xa0, 0x1680, 0x200a, 0x202f, 0x205f, 0x3000, 0x2027] {
		ok_title := title_ok('a' + enc(cp) + 'b')
		assert ok_title
	}
	for cp in [0x0, 0x9, 0xa, 0xd, 0x1f, 0x7f, 0x80, 0x85, 0x9f, 0x2028, 0x2029, 0x202a, 0x202e,
		0x2066, 0x2069, 0x200e, 0x200f, 0x61c] {
		ok_title := title_ok('a' + enc(cp) + 'b')
		assert !ok_title
	}
}

fn test_utf8_malformed_rejected() {
	raws := ['\x80', '\xbf', '\xc0\x80', '\xc1\xbf', '\xc0\xaf', '\xc1\x81', '\xc2', '\xc2\x41',
		'\xc3\xc3', '\xe0\x80\x80', '\xe0\x9f\xbf', '\xe2\x82', '\xe2\x28\xa1', '\xe2\x82\x28',
		'\xed\xa0\x80', '\xed\xbf\xbf', '\xf0\x80\x80\x80', '\xf0\x8f\xbf\xbf', '\xf0\x9f\x98',
		'\xf0\x9f\x98\x28', '\xf4\x90\x80\x80', '\xf5\x80\x80\x80', '\xf8\x90\x80\x80', '\xf8\x88\x80\x80\x80',
		'\xfe', '\xff']
	for raw in raws {
		ok1 := id_ok(raw)
		ok2 := id_ok('id' + raw)
		ok3 := id_ok(raw + 'id')
		ok4 := title_ok(raw)
		ok5 := title_ok('title' + raw)
		assert !ok1 && !ok2 && !ok3 && !ok4 && !ok5
	}
	valid := ['\xc3\xa9', '\xc2\xa1', '\xdf\xbf', '\xe0\xa0\x80', '\xed\x9f\xbf', '\xee\x80\x80',
		'\xf0\x90\x80\x80', '\xf4\x8f\xbf\xbf']
	for v in valid {
		ok1 := id_ok(v)
		ok2 := title_ok(v + 'x')
		assert ok1 && ok2
	}
}

fn test_text_length_bounds() {
	ok_id := id_ok('a'.repeat(max_id_bytes))
	bad_id := id_ok('a'.repeat(max_id_bytes + 1))
	assert ok_id && !bad_id
	chk9 := id_ok('\xc3\xa9'.repeat(32))
	assert chk9
	chk10 := id_ok('\xc3\xa9'.repeat(32) + 'a')
	assert !chk10
	chk11 := id_ok('\xc3\xa9'.repeat(33))
	assert !chk11
	chk12 := id_ok('')
	assert !chk12
	chk13 := title_ok('')
	assert chk13
	chk14 := title_ok('t'.repeat(max_title_bytes))
	assert chk14
	chk15 := title_ok('t'.repeat(max_title_bytes + 1))
	assert !chk15
	chk16 := title_ok('\xe2\x82\xac'.repeat(85) + 'x')
	assert chk16
	chk17 := title_ok('\xe2\x82\xac'.repeat(85) + 'xx')
	assert !chk17
	chk18 := title_ok('has spaces and \xc2\xa0 nbsp')
	assert chk18
	mut s := mk()
	f := add_fails(mut s, TaskSpec{ id: 'a'.repeat(max_id_bytes + 1) })
	assert f
	f2 := link_fails(mut s, Link{ from_id: 'a'.repeat(max_id_bytes + 1), to_id: 'b' })
	assert f2
	assert s.tasks().len == 0
}

fn test_finish_to_start() {
	p := pair(fs, 0, 3, 2, 0)
	assert p.makespan == 5
	expect(p, 'a', 0, 3, 0, 3, 0, 0)
	expect(p, 'b', 3, 5, 3, 5, 0, 0)
	p2 := pair(fs, 2, 3, 2, 0)
	assert p2.makespan == 7
	expect(p2, 'b', 5, 7, 5, 7, 0, 0)
	p3 := pair(fs, -1, 3, 2, 0)
	assert p3.makespan == 4
	expect(p3, 'a', 0, 3, 0, 3, 0, 0)
	expect(p3, 'b', 2, 4, 2, 4, 0, 0)
	p4 := pair(fs, -5, 1, 2, 0)
	assert p4.makespan == 2
	expect(p4, 'a', 0, 1, 1, 2, 1, 1)
	expect(p4, 'b', 0, 2, 0, 2, 0, 0)
}

fn test_start_to_start() {
	p := pair(ss, 2, 4, 3, 0)
	assert p.makespan == 5
	expect(p, 'a', 0, 4, 0, 4, 0, 0)
	expect(p, 'b', 2, 5, 2, 5, 0, 0)
	p2 := pair(ss, 0, 4, 3, 0)
	expect(p2, 'b', 0, 3, 1, 4, 1, 1)
	p3 := pair(ss, -3, 4, 3, 0)
	expect(p3, 'b', 0, 3, 1, 4, 1, 1)
	p4 := pair(ss, -3, 4, 3, 6)
	assert p4.makespan == 10
	expect(p4, 'a', 6, 10, 6, 10, 0, 0)
	expect(p4, 'b', 3, 6, 7, 10, 4, 4)
}

fn test_finish_to_finish() {
	p := pair(ff_kind, 1, 4, 2, 0)
	assert p.makespan == 5
	expect(p, 'a', 0, 4, 0, 4, 0, 0)
	expect(p, 'b', 3, 5, 3, 5, 0, 0)
	p2 := pair(ff_kind, 0, 4, 2, 0)
	expect(p2, 'b', 2, 4, 2, 4, 0, 0)
	p3 := pair(ff_kind, -1, 4, 2, 0)
	assert p3.makespan == 4
	expect(p3, 'a', 0, 4, 0, 4, 0, 0)
	expect(p3, 'b', 1, 3, 2, 4, 1, 1)
	p4 := pair(ff_kind, -9, 4, 2, 0)
	expect(p4, 'b', 0, 2, 2, 4, 2, 2)
}

fn test_start_to_finish() {
	p := pair(sf, 0, 2, 3, 5)
	assert p.makespan == 7
	expect(p, 'a', 5, 7, 5, 7, 0, 0)
	expect(p, 'b', 2, 5, 4, 7, 2, 2)
	p2 := pair(sf, 1, 2, 3, 5)
	expect(p2, 'a', 5, 7, 5, 7, 0, 0)
	expect(p2, 'b', 3, 6, 4, 7, 1, 1)
	p3 := pair(sf, -4, 2, 3, 5)
	expect(p3, 'a', 5, 7, 5, 7, 0, 0)
	expect(p3, 'b', 0, 3, 4, 7, 4, 4)
	p4 := pair(sf, 3, 2, 3, 0)
	assert p4.makespan == 3
	expect(p4, 'a', 0, 2, 0, 2, 0, 0)
	expect(p4, 'b', 0, 3, 0, 3, 0, 0)
}

fn test_milestones_and_floors() {
	mut s := mk()
	put(mut s, 'a', 3)
	put(mut s, 'm', 0)
	put(mut s, 'b', 2)
	lnk(mut s, 'a', 'm', fs, 0)
	lnk(mut s, 'm', 'b', fs, 0)
	p := plan_of(s)
	assert p.makespan == 5
	expect(p, 'm', 3, 3, 3, 3, 0, 0)
	expect(p, 'b', 3, 5, 3, 5, 0, 0)
	mut lone := mk()
	put(mut lone, 'm', 0)
	p2 := plan_of(lone)
	assert p2.makespan == 0
	expect(p2, 'm', 0, 0, 0, 0, 0, 0)
	lone.add_task(TaskSpec{ id: 'late', duration: 0, min_start: 4 })!
	p3 := plan_of(lone)
	assert p3.makespan == 4
	expect(p3, 'm', 0, 0, 4, 4, 4, 4)
	expect(p3, 'late', 4, 4, 4, 4, 0, 0)
	mut f := mk()
	f.add_task(TaskSpec{ id: 'x', duration: 2, min_start: 10 })!
	put(mut f, 'y', 3)
	p4 := plan_of(f)
	assert p4.makespan == 12
	expect(p4, 'x', 10, 12, 10, 12, 0, 0)
	expect(p4, 'y', 0, 3, 9, 12, 9, 9)
	f.add_task(TaskSpec{ id: 'z', duration: 2 })!
	lnk(mut f, 'y', 'z', fs, 0)
	f.update_task(TaskSpec{ id: 'z', duration: 2, min_start: 20 })!
	p5 := plan_of(f)
	assert p5.makespan == 22
	expect(p5, 'y', 0, 3, 17, 20, 17, 17)
}

fn test_critical_paths_and_float() {
	mut s := mk()
	put(mut s, 'a', 2)
	put(mut s, 'b', 2)
	put(mut s, 'c', 1)
	lnk(mut s, 'a', 'c', fs, 0)
	lnk(mut s, 'b', 'c', fs, 0)
	p := plan_of(s)
	assert p.critical_ids == ['a', 'b', 'c']
	mut d := mk()
	put(mut d, 'L', 10)
	put(mut d, 'x', 1)
	put(mut d, 'y', 1)
	put(mut d, 'z', 1)
	lnk(mut d, 'x', 'y', fs, 0)
	lnk(mut d, 'y', 'z', fs, 0)
	p2 := plan_of(d)
	assert p2.critical_ids == ['L']
	expect(p2, 'x', 0, 1, 7, 8, 7, 0)
	expect(p2, 'y', 1, 2, 8, 9, 7, 0)
	expect(p2, 'z', 2, 3, 9, 10, 7, 7)
	mut q := mk()
	put(mut q, 's', 1)
	put(mut q, 'p', 5)
	put(mut q, 'q', 2)
	put(mut q, 'e', 1)
	lnk(mut q, 's', 'p', fs, 0)
	lnk(mut q, 's', 'q', fs, 0)
	lnk(mut q, 'p', 'e', fs, 0)
	lnk(mut q, 'q', 'e', fs, 0)
	p3 := plan_of(q)
	assert p3.makespan == 7
	assert p3.critical_ids == ['s', 'p', 'e']
	expect(p3, 'q', 1, 3, 4, 6, 3, 3)
	expect(p3, 's', 0, 1, 0, 1, 0, 0)
}

fn test_empty_and_order() {
	mut s := mk()
	p := plan_of(s)
	assert p.makespan == 0 && p.tasks.len == 0 && p.critical_ids.len == 0
	put(mut s, 'c', 1)
	put(mut s, 'a', 2)
	put(mut s, 'b', 3)
	s.update_task(TaskSpec{ id: 'a', title: 'renamed', duration: 9 })!
	ids := s.tasks().map(it.id)
	assert ids == ['c', 'a', 'b']
	p2 := plan_of(s)
	ids1 := p2.tasks.map(it.id)
	assert ids1 == ['c', 'a', 'b']
	assert p2.tasks[1].title == 'renamed' && p2.tasks[1].duration == 9
	assert p2.critical_ids == ['a']
	chk19 := rmt(mut s, 'a')
	assert chk19
	ids2 := s.tasks().map(it.id)
	assert ids2 == ['c', 'b']
}

fn test_remove_task_drops_incident_links() {
	mut s := mk()
	for id in ['a', 'b', 'c'] {
		put(mut s, id, 2)
	}
	lnk(mut s, 'a', 'b', fs, 0)
	lnk(mut s, 'b', 'c', ss, 1)
	lnk(mut s, 'a', 'c', ff_kind, 0)
	chk20 := rmt(mut s, 'b')
	assert chk20
	assert s.links().len == 1
	assert s.links()[0].from_id == 'a' && s.links()[0].to_id == 'c'
	assert s.tasks().len == 2
	chk21 := rmt(mut s, 'b')
	assert !chk21
	f0 := link_fails(mut s, Link{
		from_id: 'c'
		to_id:   'a'
	})
	assert f0
	assert s.links().len == 1
}

fn test_copy_on_write_isolation() {
	mut a := mk()
	put(mut a, 'a', 1)
	put(mut a, 'b', 2)
	put(mut a, 'c', 3)
	lnk(mut a, 'a', 'b', fs, 0)
	lnk(mut a, 'b', 'c', ss, 1)
	base := snap(a)
	base_plan := plan_of(a)
	mut b := a
	put(mut b, 'd', 4)
	assert snap(a) == base
	mut b2 := a
	b2.update_task(TaskSpec{ id: 'a', title: 'zz', duration: 7 })!
	assert snap(a) == base
	assert snap(b2) != base
	mut b3 := a
	chk22 := rmt(mut b3, 'b')
	assert chk22
	assert snap(a) == base
	assert b3.links().len == 0
	mut b4 := a
	lnk(mut b4, 'a', 'c', ff_kind, 0)
	assert snap(a) == base
	mut b5 := a
	chk23 := rml(mut b5, 'a', 'b', fs)
	assert chk23
	assert snap(a) == base
	assert b5.links().len == 1
	mut b6 := a
	chk24 := rmt(mut b6, 'unknown')
	assert !chk24
	assert snap(b6) == base
	same := plan_of(a)
	assert same.makespan == base_plan.makespan && same.critical_ids == base_plan.critical_ids
	mut x := mk()
	put(mut x, 'p', 1)
	mut y := x
	put(mut x, 'q', 1)
	put(mut y, 'r', 1)
	ids3 := x.tasks().map(it.id)
	assert ids3 == ['p', 'q']
	ids4 := y.tasks().map(it.id)
	assert ids4 == ['p', 'r']
	// Two appends from one shared list: a shared buffer would keep only the second.
	mut lx := mk()
	for id in ['p', 'q', 'r'] {
		put(mut lx, id, 1)
	}
	lnk(mut lx, 'p', 'q', fs, 0)
	mut ly := lx
	lnk(mut lx, 'q', 'r', fs, 0)
	lnk(mut ly, 'p', 'r', ss, 1)
	assert lx.links().len == 2 && ly.links().len == 2
	assert lx.links()[1].from_id == 'q' && ly.links()[1].from_id == 'p'
	mut ts := a.tasks()
	ts[0] = TaskSpec{
		id: 'hijack'
	}
	ts << TaskSpec{
		id: 'extra'
	}
	mut ls := a.links()
	ls[0] = Link{
		from_id: 'c'
		to_id:   'a'
	}
	ls << Link{
		from_id: 'a'
		to_id:   'c'
	}
	assert snap(a) == base
}

fn test_max_scale_headroom() {
	mut s := new(max_tasks: max_tasks_limit, max_links: max_links_limit)!
	for i in 0 .. max_tasks_limit {
		s.add_task(TaskSpec{ id: 't${i}', duration: max_duration })!
	}
	for i in 1 .. max_tasks_limit {
		lnk(mut s, 't${i - 1}', 't${i}', fs, max_lag)
	}
	p := plan_of(s)
	assert p.makespan == i64(max_tasks_limit) * max_duration + i64(max_tasks_limit - 1) * max_lag
	assert p.critical_ids.len == max_tasks_limit
	assert p.tasks[max_tasks_limit - 1].early_start == i64(max_tasks_limit - 1) * 2 * max_duration
	// Looser links fill the list to its limit without moving a date.
	mut gap := 2
	for s.links().len < max_links_limit {
		for i in 0 .. max_tasks_limit - gap {
			if s.links().len < max_links_limit {
				lnk(mut s, 't${i}', 't${i + gap}', fs, 0)
			}
		}
		gap++
	}
	full := plan_of(s)
	assert same_plan(full, p)
	over := link_fails(mut s, Link{ from_id: 't0', to_id: 't511', kind: ss })
	assert over
	assert s.links().len == max_links_limit
	mut n := mk()
	n.add_task(TaskSpec{ id: 'a', duration: max_duration, min_start: max_duration })!
	put(mut n, 'b', max_duration)
	lnk(mut n, 'a', 'b', ff_kind, -max_lag)
	lnk(mut n, 'a', 'b', sf, -max_lag)
	p2 := plan_of(n)
	assert p2.makespan == 2 * i64(max_duration)
	expect(p2, 'b', 0, max_duration, max_duration, 2 * i64(max_duration), max_duration, max_duration)
}

fn same_plan(a Plan, b Plan) bool {
	if a.makespan != b.makespan || a.tasks.len != b.tasks.len || a.critical_ids != b.critical_ids {
		return false
	}
	for i, t in a.tasks {
		u := b.tasks[i]
		if t.id != u.id || t.title != u.title || t.duration != u.duration
			|| t.min_start != u.min_start || t.early_start != u.early_start
			|| t.early_finish != u.early_finish || t.late_start != u.late_start
			|| t.late_finish != u.late_finish || t.total_float != u.total_float
			|| t.free_float != u.free_float || t.critical != u.critical {
			return false
		}
	}
	return true
}

fn idx(tasks []TaskSpec, id string) int {
	for i, t in tasks {
		if t.id == id {
			return i
		}
	}
	return -1
}

// Independent forward need: earliest start of `to` implied by one link.
fn need(l Link, es_from i64, d_from int, d_to int) i64 {
	return match l.kind {
		.finish_to_start { es_from + d_from + l.lag }
		.start_to_start { es_from + l.lag }
		.finish_to_finish { es_from + d_from + l.lag - d_to }
		.start_to_finish { es_from + l.lag - d_to }
	}
}

fn reaches(links []Link, from string, to string) bool {
	mut seen := [from]
	mut i := 0
	for i < seen.len {
		for l in links {
			if l.from_id == seen[i] && l.to_id !in seen {
				seen << l.to_id
			}
		}
		i++
	}
	return to in seen
}

fn check_against_oracle(s Schedule, p Plan, mut stats []int) {
	tasks := s.tasks()
	links := s.links()
	n := tasks.len
	mut es := []i64{len: n}
	for i, t in tasks {
		es[i] = t.min_start
	}
	mut settled := false
	for _ in 0 .. n + 2 {
		mut changed := false
		for l in links {
			f := idx(tasks, l.from_id)
			t := idx(tasks, l.to_id)
			v := need(l, es[f], tasks[f].duration, tasks[t].duration)
			if v > es[t] {
				es[t] = v
				changed = true
			}
		}
		if !changed {
			settled = true
			break
		}
	}
	assert settled
	mut mk_span := i64(0)
	for i, t in tasks {
		if es[i] + t.duration > mk_span {
			mk_span = es[i] + t.duration
		}
	}
	mut lf := []i64{len: n, init: mk_span}
	for _ in 0 .. n + 2 {
		mut changed := false
		for l in links {
			f := idx(tasks, l.from_id)
			t := idx(tasks, l.to_id)
			ls_to := lf[t] - tasks[t].duration
			bound := match l.kind {
				.finish_to_start { ls_to - l.lag }
				.start_to_start { ls_to - l.lag + tasks[f].duration }
				.finish_to_finish { lf[t] - l.lag }
				.start_to_finish { lf[t] - l.lag + tasks[f].duration }
			}
			if bound < lf[f] {
				lf[f] = bound
				changed = true
			}
		}
		if !changed {
			break
		}
	}
	assert p.makespan == mk_span
	assert p.tasks.len == n
	mut crit := []string{}
	for i, t in tasks {
		r := p.tasks[i]
		ef := es[i] + t.duration
		ls := lf[i] - t.duration
		assert r.id == t.id && r.title == t.title && r.duration == t.duration
		assert r.min_start == t.min_start
		assert r.early_start == es[i] && r.early_finish == ef
		assert r.late_start == ls && r.late_finish == lf[i]
		assert r.total_float == lf[i] - ef
		assert r.critical == (r.total_float == 0)
		assert r.early_start >= 0 && r.early_start >= t.min_start
		assert r.late_start >= r.early_start && r.late_finish <= p.makespan
		mut ff := p.makespan - ef
		mut first := true
		for l in links {
			if l.from_id == t.id {
				j := idx(tasks, l.to_id)
				slack := es[j] - need(l, es[i], t.duration, tasks[j].duration)
				if first || slack < ff {
					ff = slack
				}
				first = false
			}
		}
		if ff > r.total_float {
			ff = r.total_float
		}
		assert r.free_float == ff
		assert r.free_float >= 0 && r.free_float <= r.total_float
		if r.free_float < r.total_float {
			stats[4]++
		}
		if r.critical {
			crit << r.id
		} else {
			stats[5]++
		}
	}
	assert p.critical_ids == crit
	for l in links {
		f := idx(tasks, l.from_id)
		t := idx(tasks, l.to_id)
		a := p.tasks[f]
		b := p.tasks[t]
		match l.kind {
			.finish_to_start {
				assert b.early_start >= a.early_finish + l.lag
				assert b.late_start >= a.late_finish + l.lag
			}
			.start_to_start {
				assert b.early_start >= a.early_start + l.lag
				assert b.late_start >= a.late_start + l.lag
			}
			.finish_to_finish {
				assert b.early_finish >= a.early_finish + l.lag
				assert b.late_finish >= a.late_finish + l.lag
			}
			.start_to_finish {
				assert b.early_finish >= a.early_start + l.lag
				assert b.late_finish >= a.late_start + l.lag
			}
		}
	}
}

fn test_seeded_oracle() {
	mut r := Rng{
		state: 20260101
	}
	mut s := new(max_tasks: 8, max_links: 12)!
	mut tasks := []TaskSpec{}
	mut links := []Link{}
	mut stats := []int{len: 9}
	kinds := [fs, ss, ff_kind, sf]
	for _ in 0 .. 5000 {
		op := r.below(100)
		id := 't${r.below(10)}'
		pick := r.below(100)
		dur := if pick < 20 {
			0
		} else if pick < 90 {
			1 + r.below(9)
		} else if pick < 95 {
			10 + r.below(40)
		} else {
			max_duration
		}
		floor := if r.below(10) == 0 { i64(r.below(20)) } else { i64(0) }
		spec := TaskSpec{
			id:        id
			title:     'n${r.below(3)}'
			duration:  dur
			min_start: if r.below(60) == 0 { i64(max_duration) } else { floor }
		}
		other := 't${r.below(10)}'
		kind := kinds[r.below(4)]
		lpick := r.below(100)
		lag := if lpick < 3 {
			i64(max_lag)
		} else if lpick < 6 {
			i64(-max_lag)
		} else {
			i64(r.below(15) - 6)
		}
		l := Link{
			from_id: id
			to_id:   other
			kind:    kind
			lag:     lag
		}
		at := idx(tasks, id)
		if op < 25 {
			ok := at < 0 && tasks.len < 8
			failed := add_fails(mut s, spec)
			assert failed == !ok
			if ok {
				tasks << spec
			}
		} else if op < 32 {
			failed := upd_fails(mut s, spec)
			assert failed == (at < 0)
			if at >= 0 {
				tasks[at] = spec
			}
		} else if op < 40 {
			removed := rmt(mut s, id)
			assert removed == (at >= 0)
			if removed {
				tasks.delete(at)
				links = links.filter(it.from_id != id && it.to_id != id)
			}
		} else if op < 82 {
			mut dup := false
			for e in links {
				if e.from_id == id && e.to_id == other && e.kind == kind {
					dup = true
				}
			}
			cyc := id == other || (idx(tasks, id) >= 0 && idx(tasks, other) >= 0
				&& reaches(links, other, id))
			ok := at >= 0 && idx(tasks, other) >= 0 && !dup && links.len < 12 && !cyc
			failed := link_fails(mut s, l)
			assert failed == !ok
			if ok {
				links << l
				stats[int(kind)]++
				if lag < 0 {
					stats[6]++
				}
			} else if cyc && id != other && !dup && at >= 0 && idx(tasks, other) >= 0
				&& links.len < 12 {
				stats[7]++
			}
		} else if op < 90 {
			mut found := -1
			for k, e in links {
				if e.from_id == id && e.to_id == other && e.kind == kind {
					found = k
				}
			}
			removed := rml(mut s, id, other, kind)
			assert removed == (found >= 0)
			if found >= 0 {
				links.delete(found)
			}
		}
		assert snap(s) == snap_string(tasks, links)
		p := plan_of(s)
		check_against_oracle(s, p, mut stats)
		p2 := plan_of(s)
		assert same_plan(p, p2)
		c := s
		pc := plan_of(c)
		assert same_plan(p, pc)
		if p.tasks.len > 1 {
			stats[8]++
		}
	}
	for k in 0 .. 4 {
		assert stats[k] > 100
	}
	assert stats[4] > 300
	assert stats[5] > 300
	assert stats[6] > 150
	assert stats[7] > 30
	assert stats[8] > 3000
}

fn snap_string(tasks []TaskSpec, links []Link) string {
	mut r := ''
	for t in tasks {
		r += '${t.id}|${t.title}|${t.duration}|${t.min_start};'
	}
	for l in links {
		r += '${l.from_id}>${l.to_id}:${int(l.kind)}:${l.lag};'
	}
	return r
}
