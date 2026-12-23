module navstack

import x.json2

const uninit = 'navstack: not initialized'

fn must_new(ids []string, opts Options) Nav {
	mut tabs := []TabSpec{}
	for id in ids {
		tabs << TabSpec{id, '/' + id}
	}
	return new(tabs, opts) or {
		assert false, 'new failed: ${err.msg()}'
		Nav{}
	}
}

fn e_new(tabs []TabSpec, opts Options) string {
	new(tabs, opts) or { return err.msg() }
	return ''
}

fn e_push(mut n Nav, r string) string {
	n.push(r) or { return err.msg() }
	return ''
}

fn e_replace(mut n Nav, r string) string {
	n.replace(r) or { return err.msg() }
	return ''
}

fn e_pop(mut n Nav) string {
	n.pop() or { return err.msg() }
	return ''
}

fn e_pop_to_root(mut n Nav) string {
	n.pop_to_root() or { return err.msg() }
	return ''
}

fn e_push_modal(mut n Nav, r string) string {
	n.push_modal(r) or { return err.msg() }
	return ''
}

fn e_pop_modal(mut n Nav) string {
	n.pop_modal() or { return err.msg() }
	return ''
}

fn e_clear(mut n Nav) string {
	n.clear_modals() or { return err.msg() }
	return ''
}

fn e_back(mut n Nav) string {
	n.back() or { return err.msg() }
	return ''
}

fn e_switch(mut n Nav, id string) string {
	n.switch_tab(id) or { return err.msg() }
	return ''
}

fn e_stack(n Nav, id string) string {
	n.stack(id) or { return err.msg() }
	return ''
}

fn e_snap(n Nav) string {
	n.snapshot() or { return err.msg() }
	return ''
}

fn do_push(mut n Nav, r string) Entry {
	return n.push(r) or {
		assert false, 'push failed: ${err.msg()}'
		Entry{}
	}
}

fn do_push_modal(mut n Nav, r string) Entry {
	return n.push_modal(r) or {
		assert false, 'push_modal failed: ${err.msg()}'
		Entry{}
	}
}

fn do_stack(n Nav, id string) []Entry {
	return n.stack(id) or {
		assert false, 'stack failed: ${err.msg()}'
		[]Entry{}
	}
}

fn do_switch(mut n Nav, id string) bool {
	return n.switch_tab(id) or {
		assert false, 'switch failed: ${err.msg()}'
		false
	}
}

fn routes(es []Entry) string {
	mut out := ''
	for e in es {
		out += '${e.route}#${e.seq} '
	}
	return out
}

// key renders all observable and private state with every text and list
// length-prefixed, so ids and routes holding separators cannot collide and
// equal keys mean equal Navs.
fn key(n Nav) string {
	active := n.active_tab()
	ids := n.tab_ids()
	mut out := '${n.initialized}|${active.len}:${active}|${n.max_depth}|${n.max_modals}|${n.next_seq}|${ids.len}|'
	for id in ids {
		out += '${id.len}:${id}' + entries_key(do_stack(n, id))
	}
	return out + 'M' + entries_key(n.modals())
}

fn entries_key(es []Entry) string {
	mut out := '${es.len}['
	for e in es {
		out += '${e.route.len}:${e.route}#${e.seq};'
	}
	return out + ']'
}

// utf8_of is an encoder written separately from the decoder under test.
fn utf8_of(cp int) string {
	if cp < 0x80 {
		return [u8(cp)].bytestr()
	}
	if cp < 0x800 {
		return [u8(0xC0 | (cp >> 6)), u8(0x80 | (cp & 0x3F))].bytestr()
	}
	if cp < 0x10000 {
		return [u8(0xE0 | (cp >> 12)), u8(0x80 | ((cp >> 6) & 0x3F)), u8(0x80 | (cp & 0x3F))].bytestr()
	}
	return [u8(0xF0 | (cp >> 18)), u8(0x80 | ((cp >> 12) & 0x3F)), u8(0x80 | ((cp >> 6) & 0x3F)),
		u8(0x80 | (cp & 0x3F))].bytestr()
}

fn range_of(lo int, hi int) []int {
	mut out := []int{}
	for cp in lo .. hi + 1 {
		out << cp
	}
	return out
}

fn white_space() []int {
	mut out := range_of(0x09, 0x0D)
	out << [0x20, 0x85, 0xA0, 0x1680]
	out << range_of(0x2000, 0x200A)
	out << [0x2028, 0x2029, 0x202F, 0x205F, 0x3000]
	return out
}

fn bidi_controls() []int {
	mut out := [0x061C, 0x200E, 0x200F]
	out << range_of(0x202A, 0x202E)
	out << range_of(0x2066, 0x2069)
	return out
}

fn bad_utf8() []string {
	return ['\x80', '\xBF', '\xBF\x80', '\xC0\x80', '\xC1\xBF', '\xC0\xAF', '\xC1\x81', '\xC2',
		'\xC2\x20', '\xC2\x00', '\xE0\x80\x80', '\xE0\x9F\xBF', '\xE2\x82', '\xE2\x28\xA1', '\xE2\x82\x28',
		'\xE2\x82\xC0', '\xE2\xC2\xA2', '\xED\xA0\x80', '\xED\xBF\xBF', '\xF0\x80\x80\x80', '\xF0\x8F\xBF\xBF',
		'\xF0\x90\x80', '\xF0\x90\x80\x28', '\xF0\x90\xC0\x80', '\xF0\xC0\x80\x80', '\xF4\x90\x80\x80',
		'\xF5\x80\x80\x80', '\xF8\xBF\xBF\xBF', '\xF9\x80\x80\x80', '\xFE', '\xFF']
}

fn good_cps() []int {
	return [0x21, 0x7E, 0xA1, 0xAD, 0x7FF, 0x800, 0xFFF, 0x167F, 0x1681, 0x180E, 0x1FFF, 0x200B,
		0x200C, 0x200D, 0x2010, 0x2027, 0x2030, 0x205E, 0x2060, 0x2065, 0x206A, 0x2FFF, 0x3001,
		0x061B, 0x061D, 0xD7FF, 0xE000, 0xFFFD, 0xFFFF, 0x10000, 0x1F642, 0x10FFFF]
}

fn all_bad_texts() []string {
	mut out := []string{}
	for cp in range_of(0, 0x1F) {
		out << 'a' + utf8_of(cp) + 'b'
	}
	for cp in range_of(0x7F, 0x9F) {
		out << 'a' + utf8_of(cp) + 'b'
	}
	for cp in white_space() {
		out << 'a' + utf8_of(cp) + 'b'
	}
	for cp in bidi_controls() {
		out << 'a' + utf8_of(cp) + 'b'
	}
	for b in bad_utf8() {
		out << 'a' + b + 'b'
	}
	return out
}

fn test_class_tables_have_exact_sizes() {
	assert white_space().len == 25
	assert bidi_controls().len == 12
	assert bad_utf8().len == 31
}

fn test_text_accepts_good_and_boundary_code_points() {
	for cp in good_cps() {
		assert valid_text('a' + utf8_of(cp) + 'b', 64), 'cp ${cp}'
		assert valid_text(utf8_of(cp), 64), 'cp alone ${cp}'
	}
	assert valid_text('x', 64)
	assert valid_text('\xE2\x82\xAC', 64)
	assert valid_text('/a/b?c=1&d=%20', 64)
}

fn test_text_rejects_each_forbidden_class() {
	for cp in range_of(0, 0x1F) {
		assert !valid_text(utf8_of(cp), 64), 'c0 ${cp}'
	}
	for cp in range_of(0x7F, 0x9F) {
		assert !valid_text('a' + utf8_of(cp), 64), 'del/c1 ${cp}'
	}
	for cp in white_space() {
		assert !valid_text(utf8_of(cp), 64), 'ws ${cp}'
		assert !valid_text('a' + utf8_of(cp) + 'b', 64), 'ws mid ${cp}'
	}
	for cp in bidi_controls() {
		assert !valid_text(utf8_of(cp), 64), 'bidi ${cp}'
		assert !valid_text('a' + utf8_of(cp) + 'b', 64), 'bidi mid ${cp}'
	}
	for b in bad_utf8() {
		assert !valid_text(b, 64), 'bad alone'
		assert !valid_text('a' + b, 64), 'bad tail'
		assert !valid_text('a' + b + 'b', 64), 'bad mid'
	}
}

fn test_text_length_is_in_bytes_and_inclusive() {
	assert !valid_text('', 64)
	assert valid_text('a'.repeat(64), max_id_bytes)
	assert !valid_text('a'.repeat(65), max_id_bytes)
	assert valid_text('\xC3\xA9'.repeat(32), max_id_bytes)
	assert !valid_text('\xC3\xA9'.repeat(33), max_id_bytes)
	assert valid_text('a'.repeat(256), max_route_bytes)
	assert !valid_text('a'.repeat(257), max_route_bytes)
	assert !valid_text('a'.repeat(255) + '\xC3\xA9', max_route_bytes)
	assert valid_text('a'.repeat(254) + '\xC3\xA9', max_route_bytes)
	assert max_tabs_limit == 32
	assert max_depth_limit == 128
	assert default_max_depth == 64
	assert max_modals_limit == 16
	assert default_max_modals == 8
	assert max_id_bytes == 64
	assert max_route_bytes == 256
}

fn test_new_defaults_and_roots() {
	n := must_new(['home', 'search', 'inbox'], Options{})
	assert n.initialized
	assert n.max_depth == 64
	assert n.max_modals == 8
	assert n.tab_ids() == ['home', 'search', 'inbox']
	assert n.active_tab() == 'home'
	for i, id in n.tab_ids() {
		st := do_stack(n, id)
		assert st.len == 1
		assert st[0].route == '/' + id
		assert st[0].seq == u64(i + 1)
	}
	assert n.modals().len == 0
	s := n.snapshot() or {
		assert false
		Snapshot{}
	}
	assert s == Snapshot{'home', '/home', 1, 0, false}
}

fn test_new_tab_count_bounds() {
	mut ids := []string{}
	for i in 0 .. 33 {
		ids << 't${i}'
	}
	mut tabs := []TabSpec{}
	got1 := e_new(tabs, Options{})
	assert got1 == 'navstack: tab count out of range'
	for i in 0 .. 33 {
		tabs << TabSpec{ids[i], '/r'}
		got := e_new(tabs, Options{})
		if i < 32 {
			assert got == '', 'count ${i + 1}'
		} else {
			assert got == 'navstack: tab count out of range'
		}
	}
}

fn test_new_option_bounds() {
	tabs := [TabSpec{'a', '/a'}]
	for d in [0, -1, min_int, 129, 1000, max_int] {
		got2 := e_new(tabs, Options{ max_depth: d })
		assert got2 == 'navstack: max_depth out of range', 'depth ${d}'
	}
	for d in [1, 2, 127, 128] {
		got3 := e_new(tabs, Options{ max_depth: d })
		assert got3 == '', 'depth ${d}'
	}
	for m in [0, -1, min_int, 17, 1000, max_int] {
		got4 := e_new(tabs, Options{ max_modals: m })
		assert got4 == 'navstack: max_modals out of range', 'modals ${m}'
	}
	for m in [1, 2, 15, 16] {
		got5 := e_new(tabs, Options{ max_modals: m })
		assert got5 == '', 'modals ${m}'
	}
	got6 := e_new(tabs, Options{ max_depth: 128, max_modals: 1 })
	assert got6 == ''
	got7 := e_new(tabs, Options{ max_depth: 1, max_modals: 16 })
	assert got7 == ''
	n := must_new(['a'], Options{ max_depth: 7, max_modals: 3 })
	assert n.max_depth == 7
	assert n.max_modals == 3
}

fn test_new_rejects_each_bad_tab_id_alone() {
	for bad in all_bad_texts() {
		got8 := e_new([TabSpec{bad, '/ok'}], Options{})
		assert got8 == 'navstack: invalid tab id'
		got9 := e_new([TabSpec{'ok', '/ok'}, TabSpec{bad, '/ok'}], Options{})
		assert got9 == 'navstack: invalid tab id'
	}
	got10 := e_new([TabSpec{'', '/ok'}], Options{})
	assert got10 == 'navstack: invalid tab id'
	got11 := e_new([TabSpec{'a'.repeat(65), '/ok'}], Options{})
	assert got11 == 'navstack: invalid tab id'
	got12 := e_new([TabSpec{'a'.repeat(64), '/ok'}], Options{})
	assert got12 == ''
	got13 := e_new([TabSpec{'\xC3\xA9'.repeat(33), '/ok'}], Options{})
	assert got13 == 'navstack: invalid tab id'
	got14 := e_new([TabSpec{'\xC3\xA9'.repeat(32), '/ok'}], Options{})
	assert got14 == ''
}

fn test_new_rejects_each_bad_root_route_alone() {
	for bad in all_bad_texts() {
		got15 := e_new([TabSpec{'ok', bad}], Options{})
		assert got15 == 'navstack: invalid route'
		got16 := e_new([TabSpec{'ok', '/r'}, TabSpec{'two', bad}], Options{})
		assert got16 == 'navstack: invalid route'
	}
	got17 := e_new([TabSpec{'ok', ''}], Options{})
	assert got17 == 'navstack: invalid route'
	got18 := e_new([TabSpec{'ok', 'a'.repeat(257)}], Options{})
	assert got18 == 'navstack: invalid route'
	got19 := e_new([TabSpec{'ok', 'a'.repeat(256)}], Options{})
	assert got19 == ''
}

fn test_new_duplicate_ids_alone() {
	got20 := e_new([TabSpec{'a', '/1'}, TabSpec{'a', '/2'}], Options{})
	assert got20 == 'navstack: duplicate tab id'
	got21 := e_new([TabSpec{'a', '/1'}, TabSpec{'b', '/2'}, TabSpec{'a', '/3'}], Options{})
	assert got21 == 'navstack: duplicate tab id'
	got22 := e_new([TabSpec{'a', '/1'}, TabSpec{'A', '/1'}, TabSpec{'b', '/1'}], Options{})
	assert got22 == ''
	got23 := e_new([TabSpec{'a', '/same'}, TabSpec{'b', '/same'}], Options{})
	assert got23 == ''
}

// Each case fails two checks, so it shows which one runs first.
fn test_first_failing_check_wins() {
	g1 := e_new([]TabSpec{}, Options{ max_depth: 0, max_modals: 0 })
	g2 := e_new([TabSpec{'a', '/a'}], Options{ max_depth: 0, max_modals: 0 })
	g3 := e_new([TabSpec{' ', ' '}], Options{ max_modals: 0 })
	g4 := e_new([TabSpec{' ', ' '}], Options{})
	g5 := e_new([TabSpec{'a', '/1'}, TabSpec{'a', ' '}], Options{})
	g6 := e_new([TabSpec{'a', ' '}, TabSpec{' ', '/b'}], Options{})
	mut z := Nav{}
	g7 := e_switch(mut z, ' ')
	g8 := e_stack(z, ' ')
	g9 := e_replace(mut z, ' ')
	g10 := e_push_modal(mut z, ' ')
	assert g1 == 'navstack: tab count out of range'
	assert g2 == 'navstack: max_depth out of range'
	assert g3 == 'navstack: max_modals out of range'
	assert g4 == 'navstack: invalid tab id'
	assert g5 == 'navstack: duplicate tab id'
	assert g6 == 'navstack: invalid route'
	assert g7 == uninit
	assert g8 == uninit
	assert g9 == uninit
	assert g10 == uninit
}

fn test_switch_tab_results_and_modals_survive() {
	mut n := must_new(['a', 'b', 'c'], Options{})
	do_push_modal(mut n, '/m')
	got24 := do_switch(mut n, 'b')
	assert got24
	assert n.active_tab() == 'b'
	got25 := do_switch(mut n, 'b')
	assert !got25
	assert n.active_tab() == 'b'
	assert n.modals().len == 1
	got26 := do_switch(mut n, 'a')
	assert got26
	assert n.active_tab() == 'a'
}

fn test_switch_tab_errors_leave_state() {
	mut n := must_new(['a', 'b'], Options{})
	before := key(n)
	m1 := e_switch(mut n, 'zzz')
	m2 := e_switch(mut n, '')
	m3 := e_switch(mut n, 'b ')
	m4 := e_switch(mut n, 'b\xE2\x80\xAE')
	m5 := e_switch(mut n, 'a'.repeat(65))
	assert m1 == 'navstack: unknown tab'
	assert m2 == 'navstack: invalid tab id'
	assert m3 == 'navstack: invalid tab id'
	assert m4 == 'navstack: invalid tab id'
	assert m5 == 'navstack: invalid tab id'
	assert key(n) == before
}

fn test_push_replace_pop_sequence() {
	mut n := must_new(['a', 'b'], Options{})
	e1 := do_push(mut n, '/x')
	assert e1 == Entry{'/x', 3}
	e2 := do_push(mut n, '/y')
	assert e2.seq == 4
	r := n.replace('/z') or {
		assert false
		Entry{}
	}
	assert r == Entry{'/z', 5}
	got27 := routes(do_stack(n, 'a'))
	assert got27 == '/a#1 /x#3 /z#5 '
	got28 := routes(do_stack(n, 'b'))
	assert got28 == '/b#2 '
	p := n.pop() or {
		assert false
		Entry{}
	}
	assert p == Entry{'/z', 5}
	got29 := routes(do_stack(n, 'a'))
	assert got29 == '/a#1 /x#3 '
	got30 := do_switch(mut n, 'b')
	assert got30
	rr := n.replace('/root2') or {
		assert false
		Entry{}
	}
	assert rr.seq == 6
	got31 := routes(do_stack(n, 'b'))
	assert got31 == '/root2#6 '
}

fn test_push_depth_limit_is_inclusive_and_refusal_is_clean() {
	mut n := must_new(['a'], Options{ max_depth: 3 })
	do_push(mut n, '/1')
	do_push(mut n, '/2')
	before := key(n)
	msg := e_push(mut n, '/3')
	assert msg == 'navstack: tab stack is full'
	assert key(n) == before
	got32 := do_stack(n, 'a').len
	assert got32 == 3
	n.pop() or { assert false }
	do_push(mut n, '/again')
	got33 := do_stack(n, 'a').len
	assert got33 == 3
	mut one := must_new(['a'], Options{ max_depth: 1 })
	got34 := e_push(mut one, '/1')
	assert got34 == 'navstack: tab stack is full'
	got35 := e_replace(mut one, '/r')
	assert got35 == ''
	mut big := must_new(['a'], Options{ max_depth: 128 })
	for i in 0 .. 127 {
		do_push(mut big, '/${i}')
	}
	got36 := do_stack(big, 'a').len
	assert got36 == 128
	got37 := e_push(mut big, '/x')
	assert got37 == 'navstack: tab stack is full'
}

fn test_depth_is_per_tab() {
	mut n := must_new(['a', 'b'], Options{ max_depth: 2 })
	do_push(mut n, '/1')
	got38 := e_push(mut n, '/2')
	assert got38 == 'navstack: tab stack is full'
	got39 := do_switch(mut n, 'b')
	assert got39
	got40 := e_push(mut n, '/1')
	assert got40 == ''
}

fn test_push_and_replace_validate_route_alone() {
	mut n := must_new(['a'], Options{})
	for bad in all_bad_texts() {
		before := key(n)
		m1 := e_push(mut n, bad)
		m2 := e_replace(mut n, bad)
		m3 := e_push_modal(mut n, bad)
		assert m1 == 'navstack: invalid route'
		assert m2 == 'navstack: invalid route'
		assert m3 == 'navstack: invalid route'
		assert key(n) == before
	}
	got41 := e_push(mut n, '')
	assert got41 == 'navstack: invalid route'
	got42 := e_push(mut n, 'a'.repeat(257))
	assert got42 == 'navstack: invalid route'
	got43 := e_push(mut n, 'a'.repeat(256))
	assert got43 == ''
	got44 := e_replace(mut n, 'a'.repeat(257))
	assert got44 == 'navstack: invalid route'
	got45 := e_replace(mut n, 'a'.repeat(256))
	assert got45 == ''
	got46 := e_push_modal(mut n, 'a'.repeat(257))
	assert got46 == 'navstack: invalid route'
	got47 := e_push_modal(mut n, 'a'.repeat(256))
	assert got47 == ''
}

fn test_route_check_precedes_depth_check() {
	mut n := must_new(['a'], Options{ max_depth: 1, max_modals: 1 })
	do_push_modal(mut n, '/m')
	got48 := e_push(mut n, ' ')
	assert got48 == 'navstack: invalid route'
	got49 := e_push(mut n, '/ok')
	assert got49 == 'navstack: tab stack is full'
	got50 := e_push_modal(mut n, ' ')
	assert got50 == 'navstack: invalid route'
	got51 := e_push_modal(mut n, '/ok')
	assert got51 == 'navstack: modal stack is full'
}

fn test_pop_and_pop_to_root() {
	mut n := must_new(['a'], Options{})
	got52 := e_pop(mut n)
	assert got52 == 'navstack: already at root'
	got53 := e_pop_to_root(mut n)
	assert got53 == ''
	do_push(mut n, '/1')
	do_push(mut n, '/2')
	do_push(mut n, '/3')
	cnt := n.pop_to_root() or {
		assert false
		-1
	}
	assert cnt == 3
	got54 := routes(do_stack(n, 'a'))
	assert got54 == '/a#1 '
	zero := n.pop_to_root() or {
		assert false
		-1
	}
	assert zero == 0
	got55 := e_pop(mut n)
	assert got55 == 'navstack: already at root'
	do_push(mut n, '/again')
	got56 := do_stack(n, 'a')[1].seq
	assert got56 == 5
}

fn test_pop_to_root_only_touches_active_tab() {
	mut n := must_new(['a', 'b'], Options{})
	do_push(mut n, '/1')
	got57 := do_switch(mut n, 'b')
	assert got57
	do_push(mut n, '/2')
	do_push(mut n, '/3')
	n.pop_to_root() or { assert false }
	got58 := do_stack(n, 'a').len
	assert got58 == 2
	got59 := do_stack(n, 'b').len
	assert got59 == 1
}

fn test_modal_stack_limits_and_order() {
	mut n := must_new(['a'], Options{ max_modals: 2 })
	got60 := e_pop_modal(mut n)
	assert got60 == 'navstack: no modal is open'
	m1 := do_push_modal(mut n, '/m1')
	m2 := do_push_modal(mut n, '/m2')
	assert m1 == Entry{'/m1', 2}
	assert m2 == Entry{'/m2', 3}
	before := key(n)
	got61 := e_push_modal(mut n, '/m3')
	assert got61 == 'navstack: modal stack is full'
	assert key(n) == before
	top := n.pop_modal() or {
		assert false
		Entry{}
	}
	assert top == m2
	assert routes(n.modals()) == '/m1#2 '
	got62 := do_push_modal(mut n, '/m4').seq
	assert got62 == 4
	mut big := must_new(['a'], Options{ max_modals: 16 })
	for i in 0 .. 16 {
		do_push_modal(mut big, '/${i}')
	}
	assert big.modals().len == 16
	got63 := e_push_modal(mut big, '/x')
	assert got63 == 'navstack: modal stack is full'
}

fn test_clear_modals() {
	mut n := must_new(['a'], Options{})
	z := n.clear_modals() or {
		assert false
		-1
	}
	assert z == 0
	do_push_modal(mut n, '/1')
	do_push_modal(mut n, '/2')
	do_push_modal(mut n, '/3')
	c := n.clear_modals() or {
		assert false
		-1
	}
	assert c == 3
	assert n.modals().len == 0
	got64 := e_pop_modal(mut n)
	assert got64 == 'navstack: no modal is open'
	do_push(mut n, '/t')
	got65 := do_stack(n, 'a').len
	assert got65 == 2
}

fn test_back_prefers_modals_then_tab() {
	mut n := must_new(['a'], Options{})
	got66 := e_back(mut n)
	assert got66 == 'navstack: nothing to pop'
	do_push(mut n, '/t1')
	do_push_modal(mut n, '/m1')
	do_push_modal(mut n, '/m2')
	b1 := n.back() or {
		assert false
		Entry{}
	}
	assert b1.route == '/m2'
	b2 := n.back() or {
		assert false
		Entry{}
	}
	assert b2.route == '/m1'
	got67 := do_stack(n, 'a').len
	assert got67 == 2
	b3 := n.back() or {
		assert false
		Entry{}
	}
	assert b3.route == '/t1'
	got68 := e_back(mut n)
	assert got68 == 'navstack: nothing to pop'
	got69 := do_stack(n, 'a').len
	assert got69 == 1
}

fn test_back_with_modal_at_tab_root() {
	mut n := must_new(['a'], Options{})
	do_push_modal(mut n, '/m')
	b := n.back() or {
		assert false
		Entry{}
	}
	assert b.route == '/m'
	got70 := e_back(mut n)
	assert got70 == 'navstack: nothing to pop'
}

fn test_snapshot_fields() {
	mut n := must_new(['a', 'b'], Options{})
	do_push(mut n, '/x')
	got71 := n.snapshot()!
	assert got71 == Snapshot{'a', '/x', 2, 0, true}
	do_push_modal(mut n, '/m')
	got72 := n.snapshot()!
	assert got72 == Snapshot{'a', '/m', 2, 1, true}
	got73 := do_switch(mut n, 'b')
	assert got73
	got74 := n.snapshot()!
	assert got74 == Snapshot{'b', '/m', 1, 1, true}
	n.clear_modals() or { assert false }
	got75 := n.snapshot()!
	assert got75 == Snapshot{'b', '/b', 1, 0, false}
	do_push_modal(mut n, '/only')
	got76 := n.snapshot()!
	assert got76 == Snapshot{'b', '/only', 1, 1, true}
}

fn test_unknown_and_invalid_stack_requests() {
	n := must_new(['a'], Options{})
	got77 := e_stack(n, 'nope')
	assert got77 == 'navstack: unknown tab'
	got78 := e_stack(n, '')
	assert got78 == 'navstack: invalid tab id'
	got79 := e_stack(n, 'a b')
	assert got79 == 'navstack: invalid tab id'
	got80 := e_stack(n, 'a')
	assert got80 == ''
}

fn test_error_messages_never_echo_input() {
	mut n := must_new(['a'], Options{})
	secret := 'SECRET-xyz'
	msgs := [e_switch(mut n, secret), e_stack(n, secret), e_push(mut n, 'bad ' + secret),
		e_replace(mut n, 'bad ' + secret), e_push_modal(mut n, 'bad ' + secret),
		e_new([TabSpec{'bad ' + secret, '/r'}], Options{}),
		e_new([TabSpec{'a', 'bad ' + secret}], Options{}),
		e_new([TabSpec{secret, '/r'}, TabSpec{secret, '/r'}], Options{})]
	for m in msgs {
		assert m.len > 0
		assert !m.contains('SECRET')
		assert m.starts_with('navstack: ')
		for ch in m {
			assert ch >= 0x20 && ch < 0x7F
		}
	}
}

fn test_zero_value_fails_closed() {
	mut n := Nav{}
	assert_fail_closed(mut n)
}

fn assert_fail_closed(mut n Nav) {
	m_sw := e_switch(mut n, 'a')
	m_push := e_push(mut n, '/x')
	m_rep := e_replace(mut n, '/x')
	m_pop := e_pop(mut n)
	m_root := e_pop_to_root(mut n)
	m_pm := e_push_modal(mut n, '/x')
	m_pom := e_pop_modal(mut n)
	m_clear := e_clear(mut n)
	m_back := e_back(mut n)
	m_stack := e_stack(n, 'a')
	m_snap := e_snap(n)
	m_bad := e_push(mut n, '')
	assert m_sw == uninit
	assert m_push == uninit
	assert m_rep == uninit
	assert m_pop == uninit
	assert m_root == uninit
	assert m_pm == uninit
	assert m_pom == uninit
	assert m_clear == uninit
	assert m_back == uninit
	assert m_stack == uninit
	assert m_snap == uninit
	assert m_bad == uninit
	assert n.tab_ids().len == 0
	assert n.active_tab() == ''
	assert n.modals().len == 0
	assert !n.initialized
}

fn test_forged_json_fails_closed() {
	objects := ['{"initialized":true}', '{}',
		'{"initialized":true,"max_depth":5,"max_modals":5,"active":0}',
		'{"ids":["a"],"stacks":[[{"route":"/a","seq":1}]],"initialized":true}',
		'{"mods":[{"route":"/m","seq":9}],"next_seq":4,"initialized":true}',
		'{"max_depth":9999999999,"initialized":true,"unknown":[1,2,{"x":null}]}',
		'{"initialized":"yes","ids":7}']
	mut decoded := 0
	for s in objects {
		mut n := json2.decode[Nav](s) or { continue }
		decoded++
		assert_fail_closed(mut n)
	}
	assert decoded == 7
	// Any non-object document the decoder accepts must still yield a zero value.
	for s in ['[1,2]', 'null', '7', '"x"', 'true', '[]'] {
		mut n := json2.decode[Nav](s) or { continue }
		assert_fail_closed(mut n)
	}
}

fn test_json_decode_of_live_nav_does_not_revive_it() {
	n := must_new(['a'], Options{})
	text := json2.encode(n)
	mut back := json2.decode[Nav](text) or {
		assert false, 'decode of encoded Nav failed'
		Nav{}
	}
	assert_fail_closed(mut back)
}

fn build_partial() Nav {
	mut n := must_new(['a', 'b', 'c'], Options{ max_depth: 8, max_modals: 4 })
	do_push(mut n, '/a1')
	do_push(mut n, '/a2')
	n.pop() or { assert false }
	got81 := do_switch(mut n, 'b')
	assert got81
	do_push(mut n, '/b1')
	do_push(mut n, '/b2')
	n.pop() or { assert false }
	do_push_modal(mut n, '/m1')
	do_push_modal(mut n, '/m2')
	n.pop_modal() or { assert false }
	return n
}

fn mutate(mut n Nav, which int, tag string) {
	match which {
		0 {
			do_push(mut n, '/p' + tag)
		}
		1 {
			n.replace('/r' + tag) or { assert false }
		}
		2 {
			n.pop() or { assert false }
		}
		3 {
			n.pop_to_root() or { assert false }
		}
		4 {
			do_push_modal(mut n, '/pm' + tag)
		}
		5 {
			n.pop_modal() or { assert false }
		}
		6 {
			n.clear_modals() or { assert false }
		}
		7 {
			n.back() or { assert false }
		}
		else {
			got82 := do_switch(mut n, if n.active_tab() == 'c' { 'a' } else { 'c' })
			assert got82
		}
	}
}

fn test_copy_on_write_isolation_from_both_sides() {
	for which in 0 .. 9 {
		// Mutating the copy must not change the original.
		mut a := build_partial()
		a_before := key(a)
		mut b := a
		mutate(mut b, which, 'b')
		assert key(a) == a_before, 'copy->orig ${which}'
		// Mutating the original must not change the copy.
		mut c := build_partial()
		mut d := c
		d_before := key(d)
		mutate(mut c, which, 'c')
		assert key(d) == d_before, 'orig->copy ${which}'
		// Edits on both sides of the copy must preserve independent results.
		mut e := build_partial()
		mut f := e
		mutate(mut e, which, 'e')
		e_mid := key(e)
		mutate(mut f, which, 'f')
		assert key(e) == e_mid, 'sibling ${which}'
		mutate(mut e, 4, 'e2')
		mutate(mut f, 0, 'f2')
		mutate(mut e, 0, 'e3')
		got83 := do_stack(f, f.active_tab()).len
		assert got83 > 0
		got84 := routes(do_stack(f, f.active_tab())).contains('e3')
		assert !got84
		assert !routes(f.modals()).contains('e2')
		got85 := routes(do_stack(e, e.active_tab())).contains('f2')
		assert !got85
	}
}

fn test_returned_slices_are_copies() {
	mut n := build_partial()
	before := key(n)
	mut ids := n.tab_ids()
	ids[0] = 'hacked'
	ids << 'extra'
	mut st := do_stack(n, 'a')
	st[0] = Entry{'/hacked', 99}
	st << Entry{'/more', 100}
	mut ms := n.modals()
	ms[0] = Entry{'/hacked', 99}
	ms << Entry{'/more', 100}
	assert key(n) == before
	do_push(mut n, '/after')
	assert ids.len == 4
}

// exact_caps reports whether every stored slice and every slice a reader returns
// has cap == len, so a Nav never holds more storage than its limits allow.
fn exact_caps(n Nav) bool {
	mut ok := n.ids.cap == n.ids.len && n.stacks.cap == n.stacks.len && n.mods.cap == n.mods.len
	for s in n.stacks {
		ok = ok && s.cap == s.len && s.len <= n.max_depth
	}
	ids := n.tab_ids()
	mods := n.modals()
	ok = ok && ids.cap == ids.len && mods.cap == mods.len && mods.len <= n.max_modals
	for id in ids {
		s := n.stack(id) or { return false }
		ok = ok && s.cap == s.len
	}
	return ok
}

fn test_stored_and_returned_slices_have_exact_capacity() {
	mut n := must_new(['a', 'b'], Options{ max_depth: 3, max_modals: 2 })
	assert exact_caps(n)
	do_push(mut n, '/a1')
	assert exact_caps(n)
	do_push(mut n, '/a2')
	assert exact_caps(n)
	n.replace('/a3') or { assert false }
	assert exact_caps(n)
	do_push_modal(mut n, '/m1')
	assert exact_caps(n)
	do_push_modal(mut n, '/m2')
	assert exact_caps(n)
	n.pop_modal() or { assert false }
	assert exact_caps(n)
	n.pop() or { assert false }
	assert exact_caps(n)
	got86 := do_switch(mut n, 'b')
	assert got86
	do_push(mut n, '/b1')
	n.back() or { assert false }
	assert exact_caps(n)
	n.back() or { assert false }
	assert exact_caps(n)
	got87 := do_switch(mut n, 'a')
	assert got87
	n.pop_to_root() or { assert false }
	assert exact_caps(n)
	do_push_modal(mut n, '/m3')
	n.clear_modals() or { assert false }
	assert exact_caps(n)
	mut other := n
	do_push(mut other, '/x')
	do_push_modal(mut other, '/y')
	assert exact_caps(other)
	assert exact_caps(n)
}

fn test_seq_exhaustion_refuses_without_trace() {
	mut n := must_new(['a'], Options{})
	n.next_seq = max_u64
	before := key(n)
	m1 := e_push(mut n, '/x')
	m2 := e_replace(mut n, '/x')
	m3 := e_push_modal(mut n, '/x')
	assert m1 == 'navstack: sequence exhausted'
	assert m2 == 'navstack: sequence exhausted'
	assert m3 == 'navstack: sequence exhausted'
	assert key(n) == before
	n.next_seq = max_u64 - 1
	got86 := do_push(mut n, '/last').seq
	assert got86 == max_u64
	got87 := e_push(mut n, '/over')
	assert got87 == 'navstack: sequence exhausted'
	got88 := do_stack(n, 'a').len
	assert got88 == 2
}

fn test_seq_never_repeats_across_tabs_and_modals() {
	mut n := must_new(['a', 'b'], Options{})
	mut seen := map[u64]bool{}
	for i in 0 .. 2 {
		seen[u64(i + 1)] = true
	}
	for i in 0 .. 20 {
		mut e := Entry{}
		if i % 3 == 0 {
			e = do_push_modal(mut n, '/m')
			n.pop_modal() or { assert false }
		} else {
			e = do_push(mut n, '/p')
			n.pop() or { assert false }
		}
		assert e.seq !in seen
		seen[e.seq] = true
	}
}

// ---- seeded random oracle against an independent naive model ----

struct Rng {
mut:
	s u64
}

fn (mut r Rng) below(bound int) int {
	r.s ^= r.s << 13
	r.s ^= r.s >> 7
	r.s ^= r.s << 17
	return int(r.s % u64(bound))
}

struct Model {
mut:
	names  []string
	routes [][]string
	seqs   [][]u64
	mroute []string
	mseq   []u64
	cur    int
	seq    u64
	depth  int
	mlimit int
}

struct Out {
	err   string
	route string
	seq   u64
	num   int
	flag  bool
}

fn new_model(names []string, depth int, mlimit int) Model {
	mut m := Model{
		depth:  depth
		mlimit: mlimit
	}
	for nm in names {
		m.seq++
		m.names << nm
		m.routes << ['/' + nm]
		m.seqs << [m.seq]
	}
	return m
}

fn (m Model) dup() Model {
	mut c := Model{
		cur:    m.cur
		seq:    m.seq
		depth:  m.depth
		mlimit: m.mlimit
	}
	tabs := m.names.len
	for i in 0 .. tabs {
		c.names << m.names[i]
		c.routes << m.routes[i].clone()
		c.seqs << m.seqs[i].clone()
	}
	c.mroute = m.mroute.clone()
	c.mseq = m.mseq.clone()
	return c
}

fn (m Model) index(id string) int {
	tabs := m.names.len
	for i in 0 .. tabs {
		if m.names[i] == id {
			return i
		}
	}
	return -1
}

fn (mut m Model) take(route string) Out {
	m.seq++
	return Out{
		route: route
		seq:   m.seq
	}
}

fn (mut m Model) push(route string, bad bool) Out {
	if bad {
		return Out{
			err: 'navstack: invalid route'
		}
	}
	if m.routes[m.cur].len >= m.depth {
		return Out{
			err: 'navstack: tab stack is full'
		}
	}
	o := m.take(route)
	m.routes[m.cur] << o.route
	m.seqs[m.cur] << o.seq
	return o
}

fn (mut m Model) replace(route string, bad bool) Out {
	if bad {
		return Out{
			err: 'navstack: invalid route'
		}
	}
	o := m.take(route)
	m.routes[m.cur].delete_last()
	m.seqs[m.cur].delete_last()
	m.routes[m.cur] << o.route
	m.seqs[m.cur] << o.seq
	return o
}

fn (mut m Model) pop() Out {
	if m.routes[m.cur].len == 1 {
		return Out{
			err: 'navstack: already at root'
		}
	}
	o := Out{
		route: m.routes[m.cur].last()
		seq:   m.seqs[m.cur].last()
	}
	m.routes[m.cur].delete_last()
	m.seqs[m.cur].delete_last()
	return o
}

fn (mut m Model) pop_to_root() Out {
	mut dropped := 0
	for m.routes[m.cur].len > 1 {
		m.routes[m.cur].delete_last()
		m.seqs[m.cur].delete_last()
		dropped++
	}
	return Out{
		num: dropped
	}
}

fn (mut m Model) push_modal(route string, bad bool) Out {
	if bad {
		return Out{
			err: 'navstack: invalid route'
		}
	}
	if m.mroute.len >= m.mlimit {
		return Out{
			err: 'navstack: modal stack is full'
		}
	}
	o := m.take(route)
	m.mroute << o.route
	m.mseq << o.seq
	return o
}

fn (mut m Model) pop_modal() Out {
	if m.mroute.len == 0 {
		return Out{
			err: 'navstack: no modal is open'
		}
	}
	o := Out{
		route: m.mroute.last()
		seq:   m.mseq.last()
	}
	m.mroute.delete_last()
	m.mseq.delete_last()
	return o
}

fn (mut m Model) clear_modals() Out {
	cnt := m.mroute.len
	m.mroute = []string{}
	m.mseq = []u64{}
	return Out{
		num: cnt
	}
}

fn (mut m Model) back() Out {
	if m.mroute.len > 0 {
		return m.pop_modal()
	}
	if m.routes[m.cur].len > 1 {
		return m.pop()
	}
	return Out{
		err: 'navstack: nothing to pop'
	}
}

fn (mut m Model) switch_to(id string, bad bool) Out {
	if bad {
		return Out{
			err: 'navstack: invalid tab id'
		}
	}
	i := m.index(id)
	if i < 0 {
		return Out{
			err: 'navstack: unknown tab'
		}
	}
	changed := i != m.cur
	m.cur = i
	return Out{
		flag: changed
	}
}

fn as_out(e Entry) Out {
	return Out{
		route: e.route
		seq:   e.seq
	}
}

fn err_out(msg string) Out {
	return Out{
		err: msg
	}
}

fn g_push(mut n Nav, r string) Out {
	e := n.push(r) or { return err_out(err.msg()) }
	return as_out(e)
}

fn g_replace(mut n Nav, r string) Out {
	e := n.replace(r) or { return err_out(err.msg()) }
	return as_out(e)
}

fn g_pop(mut n Nav) Out {
	e := n.pop() or { return err_out(err.msg()) }
	return as_out(e)
}

fn g_push_modal(mut n Nav, r string) Out {
	e := n.push_modal(r) or { return err_out(err.msg()) }
	return as_out(e)
}

fn g_pop_modal(mut n Nav) Out {
	e := n.pop_modal() or { return err_out(err.msg()) }
	return as_out(e)
}

fn g_back(mut n Nav) Out {
	e := n.back() or { return err_out(err.msg()) }
	return as_out(e)
}

fn g_pop_to_root(mut n Nav) Out {
	v := n.pop_to_root() or { return err_out(err.msg()) }
	return Out{
		num: v
	}
}

fn g_clear(mut n Nav) Out {
	v := n.clear_modals() or { return err_out(err.msg()) }
	return Out{
		num: v
	}
}

fn g_switch(mut n Nav, id string) Out {
	v := n.switch_tab(id) or { return err_out(err.msg()) }
	return Out{
		flag: v
	}
}

fn agrees(n Nav, m Model) bool {
	if n.tab_ids() != m.names || n.active_tab() != m.names[m.cur] {
		return false
	}
	tabs := m.names.len
	for i in 0 .. tabs {
		st := n.stack(m.names[i]) or { return false }
		if st.len != m.routes[i].len {
			return false
		}
		depth := st.len
		for j in 0 .. depth {
			if st[j].route != m.routes[i][j] || st[j].seq != m.seqs[i][j] {
				return false
			}
		}
	}
	ms := n.modals()
	if ms.len != m.mroute.len {
		return false
	}
	mcount := ms.len
	for j in 0 .. mcount {
		if ms[j].route != m.mroute[j] || ms[j].seq != m.mseq[j] {
			return false
		}
	}
	s := n.snapshot() or { return false }
	cur_route := if m.mroute.len > 0 { m.mroute.last() } else { m.routes[m.cur].last() }
	return s.active_tab == m.names[m.cur] && s.current_route == cur_route
		&& s.tab_depth == m.routes[m.cur].len && s.modal_depth == m.mroute.len
		&& s.can_pop == (m.mroute.len > 0 || m.routes[m.cur].len > 1)
}

const good_routes = ['/a', '/b/c', 'home', 'x:y?z=1', '\xCF\x80', '\xE6\x97\xA5\xE6\x9C\xAC', '\xF0\x9F\x99\x82',
	'\xE2\x82\xAC', 'a\xE2\x80\x8Bb', 'z']!
const bad_routes = ['', ' ', 'a b', 'a\tb', 'a\nb', 'a\x7Fb', 'a\xC2\x85b', 'a\xC2\xA0b', 'a\xE2\x80\xAEb',
	'a\xE2\x81\xA7b', 'a\xFFb', 'a\xC0\x80', 'a\xED\xA0\x80', '\xE3\x80\x80', 'a\xE2\x80\xA8',
	'\xD8\x9Cx']!

fn pick_route(mut r Rng) (string, bool) {
	if r.below(5) == 0 {
		return bad_routes[r.below(bad_routes.len)], true
	}
	return good_routes[r.below(good_routes.len)], false
}

fn test_seeded_random_oracle() {
	pool := ['home', 'search', 'inbox', '\xCF\x80ro', 'ide', 'log']
	mut rng := Rng{u64(i64(88172645463325252))}
	mut steps := 0
	mut errors := 0
	mut forks := 0
	for episode in 0 .. 8 {
		count := 1 + rng.below(pool.len)
		names := pool[..count].clone()
		depth := 1 + rng.below(6)
		mlimit := 1 + rng.below(4)
		mut navs := [must_new(names, Options{ max_depth: depth, max_modals: mlimit })]
		mut models := [new_model(names, depth, mlimit)]
		for _ in 0 .. 3 {
			navs << navs[0]
			models << models[0].dup()
		}
		for _ in 0 .. 500 {
			k := rng.below(navs.len)
			op := rng.below(14)
			route, bad := pick_route(mut rng)
			mut want := Out{}
			mut got := Out{}
			match op {
				0 {
					pick := rng.below(4)
					id := match pick {
						0 { 'nope' }
						1 { 'bad id' }
						else { names[rng.below(names.len)] }
					}
					want = models[k].switch_to(id, id == 'bad id')
					got = g_switch(mut navs[k], id)
				}
				1, 2 {
					want = models[k].push(route, bad)
					got = g_push(mut navs[k], route)
				}
				3 {
					want = models[k].replace(route, bad)
					got = g_replace(mut navs[k], route)
				}
				4 {
					want = models[k].pop()
					got = g_pop(mut navs[k])
				}
				5 {
					want = models[k].pop_to_root()
					got = g_pop_to_root(mut navs[k])
				}
				6, 7 {
					want = models[k].push_modal(route, bad)
					got = g_push_modal(mut navs[k], route)
				}
				8 {
					want = models[k].pop_modal()
					got = g_pop_modal(mut navs[k])
				}
				9 {
					want = models[k].clear_modals()
					got = g_clear(mut navs[k])
				}
				10, 11 {
					want = models[k].back()
					got = g_back(mut navs[k])
				}
				else {
					// Fork to exercise shared storage across subsequent mutations.
					src := rng.below(navs.len)
					dst := rng.below(navs.len)
					navs[dst] = navs[src]
					models[dst] = models[src].dup()
					forks++
				}
			}
			assert got == want, 'episode ${episode} step ${steps} op ${op}'
			if got.err != '' {
				errors++
			}
			slots := navs.len
			for i in 0 .. slots {
				assert agrees(navs[i], models[i]), 'episode ${episode} step ${steps} slot ${i}'
			}
			steps++
		}
	}
	assert steps == 4000
	assert errors > 200
	assert forks > 100
}

fn test_copies_mint_last_sequence_independently() ! {
	mut a := must_new(['home'], Options{})
	a.next_seq = max_u64 - 1
	mut b := a
	modal := a.push_modal('/dialog')!
	root := b.replace('/changed')!
	assert modal == Entry{'/dialog', max_u64}
	assert root == Entry{'/changed', max_u64}
	assert b.modals().len == 0
	closed := a.back()!
	assert closed == modal
	sa := a.snapshot()!
	sb := b.snapshot()!
	assert sa == Snapshot{'home', '/home', 1, 0, false}
	assert sb == Snapshot{'home', '/changed', 1, 0, false}
	before_a := key(a)
	before_b := key(b)
	err_a := e_push(mut a, '/again')
	err_b := e_push_modal(mut b, '/again')
	assert err_a == 'navstack: sequence exhausted'
	assert err_b == 'navstack: sequence exhausted'
	assert key(a) == before_a
	assert key(b) == before_b
}

fn test_state_key_tells_apart_ids_and_routes_holding_separators() ! {
	a := new([TabSpec{'a', '/a'}, TabSpec{'b=c', 'd'}], Options{})!
	b := new([TabSpec{'a', '/a'}, TabSpec{'b', 'c=d'}], Options{})!
	assert a.tab_ids() != b.tab_ids()
	assert key(a) != key(b)
}
