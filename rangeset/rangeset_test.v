module rangeset

import x.json2

const err_span = 'rangeset: invalid span'
const err_init = 'rangeset: not initialized'
const err_many = 'rangeset: too many spans'
const err_opts = 'rangeset: max_spans out of range'
const err_point = 'rangeset: point out of range'
const err_shift = 'rangeset: shift out of range'
const err_empty = 'rangeset: empty'
const grid_n = 128
const grid_off = 64

fn sp(a i64, b i64) Span {
	return Span{a, b}
}

fn mk(spans []Span) RangeSet {
	return from_spans(spans, Options{}) or { panic('mk failed') }
}

fn mk_max(spans []Span, max int) RangeSet {
	return from_spans(spans, Options{ max_spans: max }) or { panic('mk_max failed') }
}

fn same_spans(a []Span, b []Span) bool {
	if a.len != b.len {
		return false
	}
	n := a.len
	for i in 0 .. n {
		if a[i].start != b[i].start || a[i].end != b[i].end {
			return false
		}
	}
	return true
}

fn is_canonical(spans []Span) bool {
	n := spans.len
	for i in 0 .. n {
		if !valid_span(spans[i].start, spans[i].end) {
			return false
		}
		if i + 1 < n && spans[i].end >= spans[i + 1].start {
			return false
		}
	}
	return true
}

// msg_* helpers return the error text, or '' on success, so asserts stay pure.
fn msg_add(mut s RangeSet, a i64, b i64) string {
	s.add(a, b) or { return err.msg() }
	return ''
}

fn msg_remove(mut s RangeSet, a i64, b i64) string {
	s.remove(a, b) or { return err.msg() }
	return ''
}

fn msg_clear(mut s RangeSet) string {
	s.clear() or { return err.msg() }
	return ''
}

fn msg_bounds(s &RangeSet) string {
	s.bounds() or { return err.msg() }
	return ''
}

fn msg_contains(s &RangeSet, p i64) string {
	s.contains(p) or { return err.msg() }
	return ''
}

fn msg_contains_range(s &RangeSet, a i64, b i64) string {
	s.contains_range(a, b) or { return err.msg() }
	return ''
}

fn msg_intersects(s &RangeSet, a i64, b i64) string {
	s.intersects(a, b) or { return err.msg() }
	return ''
}

fn msg_union(s &RangeSet, o &RangeSet) string {
	s.union(o) or { return err.msg() }
	return ''
}

fn msg_intersect(s &RangeSet, o &RangeSet) string {
	s.intersect(o) or { return err.msg() }
	return ''
}

fn msg_subtract(s &RangeSet, o &RangeSet) string {
	s.subtract(o) or { return err.msg() }
	return ''
}

fn msg_complement(s &RangeSet, a i64, b i64) string {
	s.complement(a, b) or { return err.msg() }
	return ''
}

fn msg_clamp(s &RangeSet, a i64, b i64) string {
	s.clamp(a, b) or { return err.msg() }
	return ''
}

fn msg_shift(s &RangeSet, d i64) string {
	s.shift(d) or { return err.msg() }
	return ''
}

fn msg_new(max int) string {
	new(Options{ max_spans: max }) or { return err.msg() }
	return ''
}

fn msg_from(spans []Span, max int) string {
	from_spans(spans, Options{ max_spans: max }) or { return err.msg() }
	return ''
}

fn ok_add(mut s RangeSet, a i64, b i64) {
	s.add(a, b) or { panic('ok_add failed') }
}

fn ok_remove(mut s RangeSet, a i64, b i64) {
	s.remove(a, b) or { panic('ok_remove failed') }
}

fn ok_clear(mut s RangeSet) {
	s.clear() or { panic('ok_clear failed') }
}

fn ok_shift(s &RangeSet, d i64) RangeSet {
	return s.shift(d) or { panic('ok_shift failed') }
}

fn ok_has(s &RangeSet, p i64) bool {
	return s.contains(p) or { panic('ok_has failed') }
}

fn test_constants_and_defaults() {
	assert min_coord == i64(-1_000_000_000_000)
	assert max_coord == i64(1_000_000_000_000)
	assert max_spans_limit == 16_384
	assert default_max_spans == 4_096
	assert Options{}.max_spans == default_max_spans
	s := new(Options{}) or { panic('new failed') }
	assert s.initialized
	assert s.opts.max_spans == 4_096
	assert s.is_empty()
	assert s.span_count() == 0
}

fn test_new_options_bounds() {
	q1 := msg_new(1)
	assert q1 == ''
	q2 := msg_new(max_spans_limit)
	assert q2 == ''
	q3 := msg_new(0)
	assert q3 == err_opts
	q4 := msg_new(-1)
	assert q4 == err_opts
	q5 := msg_new(max_spans_limit + 1)
	assert q5 == err_opts
	q6 := msg_new(min_int)
	assert q6 == err_opts
	q7 := msg_new(max_int)
	assert q7 == err_opts
	q8 := msg_from([]Span{}, 0)
	assert q8 == err_opts
	q9 := msg_from([]Span{}, max_spans_limit + 1)
	assert q9 == err_opts
}

fn test_zero_value_fails_closed() {
	mut z := RangeSet{}
	z1 := RangeSet{}
	ready := mk([sp(1, 2)])
	assert !z.initialized
	assert z.span_count() == 0
	assert z.is_empty()
	assert z.total_length() == 0
	assert z.spans().len == 0
	q10 := msg_add(mut z, 1, 2)
	assert q10 == err_init
	q11 := msg_remove(mut z, 1, 2)
	assert q11 == err_init
	q12 := msg_clear(mut z)
	assert q12 == err_init
	q13 := msg_bounds(&z)
	assert q13 == err_init
	q14 := msg_contains(&z, 1)
	assert q14 == err_init
	q15 := msg_contains_range(&z, 1, 2)
	assert q15 == err_init
	q16 := msg_intersects(&z, 1, 2)
	assert q16 == err_init
	q17 := msg_union(&z, &ready)
	assert q17 == err_init
	q18 := msg_union(&ready, &z)
	assert q18 == err_init
	q19 := msg_intersect(&z, &ready)
	assert q19 == err_init
	q20 := msg_intersect(&ready, &z)
	assert q20 == err_init
	q21 := msg_subtract(&z, &ready)
	assert q21 == err_init
	q22 := msg_subtract(&ready, &z)
	assert q22 == err_init
	q23 := msg_union(&z, &z1)
	assert q23 == err_init
	q24 := msg_complement(&z, 1, 2)
	assert q24 == err_init
	q25 := msg_clamp(&z, 1, 2)
	assert q25 == err_init
	q26 := msg_shift(&z, 0)
	assert q26 == err_init
	// the receiver is checked before the span, so an empty span still reports err_init
	q125 := msg_add(mut z, 5, 5)
	assert q125 == err_init
	q126 := msg_remove(mut z, 5, 5)
	assert q126 == err_init
	q127 := msg_contains_range(&z, 5, 5)
	assert q127 == err_init
	q128 := msg_intersects(&z, 5, 5)
	assert q128 == err_init
	q129 := msg_complement(&z, 5, 5)
	assert q129 == err_init
	q130 := msg_clamp(&z, 5, 5)
	assert q130 == err_init
	// the failed calls above must not have initialized or filled the value
	assert !z.initialized
	assert z.span_count() == 0
}

fn test_add_canonicalizes() {
	mut s := new(Options{}) or { panic('new failed') }
	ok_add(mut s, 10, 20)
	ok_add(mut s, 30, 40)
	assert same_spans(s.spans(), [sp(10, 20), sp(30, 40)])
	ok_add(mut s, 20, 30)
	assert same_spans(s.spans(), [sp(10, 40)])
	ok_add(mut s, 0, 10)
	assert same_spans(s.spans(), [sp(0, 40)])
	ok_add(mut s, 40, 41)
	assert same_spans(s.spans(), [sp(0, 41)])
	ok_add(mut s, 5, 6)
	assert same_spans(s.spans(), [sp(0, 41)])
	ok_add(mut s, -50, -49)
	ok_add(mut s, 100, 101)
	assert same_spans(s.spans(), [sp(-50, -49), sp(0, 41), sp(100, 101)])
	ok_add(mut s, -49, 100)
	assert same_spans(s.spans(), [sp(-50, 101)])
	assert s.total_length() == 151
}

fn test_add_gap_of_one_stays_split() {
	mut s := mk([sp(0, 5)])
	ok_add(mut s, 6, 9)
	assert same_spans(s.spans(), [sp(0, 5), sp(6, 9)])
	ok_add(mut s, 5, 6)
	assert same_spans(s.spans(), [sp(0, 9)])
}

fn test_add_bridges_many_and_extends_both_sides() {
	mut s := mk([sp(10, 12), sp(20, 22), sp(30, 32), sp(40, 42)])
	ok_add(mut s, 21, 31)
	assert same_spans(s.spans(), [sp(10, 12), sp(20, 32), sp(40, 42)])
	ok_add(mut s, 11, 41)
	assert same_spans(s.spans(), [sp(10, 42)])
	ok_add(mut s, 0, 100)
	assert same_spans(s.spans(), [sp(0, 100)])
}

fn test_remove_edges_and_splits() {
	mut s := mk([sp(0, 10), sp(20, 30)])
	ok_remove(mut s, 3, 5)
	assert same_spans(s.spans(), [sp(0, 3), sp(5, 10), sp(20, 30)])
	ok_remove(mut s, 0, 3)
	assert same_spans(s.spans(), [sp(5, 10), sp(20, 30)])
	ok_remove(mut s, 8, 10)
	assert same_spans(s.spans(), [sp(5, 8), sp(20, 30)])
	ok_remove(mut s, 8, 20)
	assert same_spans(s.spans(), [sp(5, 8), sp(20, 30)])
	ok_remove(mut s, 7, 21)
	assert same_spans(s.spans(), [sp(5, 7), sp(21, 30)])
	ok_remove(mut s, -100, 100)
	assert s.is_empty()
	assert s.initialized
}

fn test_remove_touching_does_nothing() {
	mut s := mk([sp(10, 20)])
	ok_remove(mut s, 0, 10)
	ok_remove(mut s, 20, 30)
	assert same_spans(s.spans(), [sp(10, 20)])
	ok_remove(mut s, 15, 16)
	assert same_spans(s.spans(), [sp(10, 15), sp(16, 20)])
}

fn test_span_validation_isolated() {
	mut s := mk([sp(0, 10)])
	before := s.spans()
	// each pair violates exactly one rule: empty, reversed, below min, above max
	bad := [sp(5, 5), sp(6, 5), sp(min_coord - 1, 0), sp(0, max_coord + 1), sp(min_i64, 0),
		sp(0, max_i64), sp(max_coord, max_coord), sp(min_coord, min_coord)]
	for b in bad {
		q29 := msg_add(mut s, b.start, b.end)
		assert q29 == err_span
		q30 := msg_remove(mut s, b.start, b.end)
		assert q30 == err_span
		q31 := msg_contains_range(&s, b.start, b.end)
		assert q31 == err_span
		q32 := msg_intersects(&s, b.start, b.end)
		assert q32 == err_span
		q33 := msg_complement(&s, b.start, b.end)
		assert q33 == err_span
		q34 := msg_clamp(&s, b.start, b.end)
		assert q34 == err_span
		q35 := msg_from([b], 4)
		assert q35 == err_span
	}
	assert same_spans(s.spans(), before)
}

fn test_span_validation_edges_accepted() {
	mut s := new(Options{}) or { panic('new failed') }
	q36 := msg_add(mut s, min_coord, min_coord + 1)
	assert q36 == ''
	q37 := msg_add(mut s, max_coord - 1, max_coord)
	assert q37 == ''
	assert s.span_count() == 2
	q38 := msg_contains_range(&s, min_coord, min_coord + 1)
	assert q38 == ''
	q39 := msg_intersects(&s, max_coord - 1, max_coord)
	assert q39 == ''
	q40 := msg_remove(mut s, min_coord, min_coord + 1)
	assert q40 == ''
	assert s.span_count() == 1
}

fn test_from_spans_coalesces_unsorted_input() {
	s := mk([sp(50, 60), sp(0, 5), sp(5, 10), sp(3, 4), sp(55, 70), sp(20, 21)])
	assert same_spans(s.spans(), [sp(0, 10), sp(20, 21), sp(50, 70)])
	assert s.initialized
	e := mk([]Span{})
	assert e.initialized
	assert e.is_empty()
}

fn test_from_spans_leaves_caller_slice_unsorted() {
	input := [sp(50, 60), sp(0, 5), sp(20, 21)]
	s := mk(input)
	assert same_spans(s.spans(), [sp(0, 5), sp(20, 21), sp(50, 60)])
	assert same_spans(input, [sp(50, 60), sp(0, 5), sp(20, 21)])
}

fn test_from_spans_validates_every_span_first() {
	// the invalid span is last so a lazy implementation would miss it
	q41 := msg_from([sp(0, 1), sp(2, 3), sp(4, 4)], 8)
	assert q41 == err_span
	q42 := msg_from([sp(0, 1), sp(2, 3), sp(4, 5)], 8)
	assert q42 == ''
}

fn test_from_spans_limit_counts_canonical_result() {
	five := [sp(0, 3), sp(2, 5), sp(4, 7), sp(6, 9), sp(8, 10)]
	q43 := msg_from(five, 1)
	assert q43 == ''
	q44 := msg_from([sp(0, 1), sp(2, 3), sp(4, 5)], 3)
	assert q44 == ''
	q45 := msg_from([sp(0, 1), sp(2, 3), sp(4, 5)], 2)
	assert q45 == err_many
}

// tight reports whether the storage and the returned copy are sized to the span count.
fn tight(s &RangeSet) bool {
	return s.data.cap == s.data.len && s.spans().cap == s.span_count()
}

fn test_storage_is_sized_to_span_count() {
	// 65,536 copies of one span merge to one span, so neither the stored nor the
	// returned list may keep the input length as its capacity
	raw := []Span{len: 65_536, init: sp(63, 64)}
	s := from_spans(raw, Options{ max_spans: 1 }) or { panic('from_spans failed') }
	assert s.span_count() == 1
	assert s.data.cap == 1
	assert s.spans().cap == 1
	assert same_spans(s.spans(), [sp(63, 64)])
	adjacent := []Span{len: 65_536, init: sp(i64(index), i64(index) + 1)}
	r := from_spans(adjacent, Options{ max_spans: 1 }) or { panic('from_spans failed') }
	assert same_spans(r.spans(), [sp(0, 65_536)])
	assert tight(&r)
	// the caller's spare capacity is neither copied nor changed
	mut spare := []Span{cap: 1024}
	spare << sp(4, 9)
	spare << sp(0, 5)
	t := from_spans(spare, Options{ max_spans: 1 }) or { panic('from_spans failed') }
	assert same_spans(t.spans(), [sp(0, 9)])
	assert t.data.cap == 1
	assert spare.cap == 1024
	assert same_spans(spare, [sp(4, 9), sp(0, 5)])
	mut e := mk([sp(0, 10), sp(20, 30), sp(40, 50)])
	ok_add(mut e, 5, 25)
	assert tight(&e)
	ok_remove(mut e, 1, 2)
	assert same_spans(e.spans(), [sp(0, 1), sp(2, 30), sp(40, 50)])
	assert tight(&e)
	o := mk([sp(8, 12), sp(45, 60)])
	u := e.union(&o) or { panic('union failed') }
	i := e.intersect(&o) or { panic('intersect failed') }
	d := e.subtract(&o) or { panic('subtract failed') }
	c := e.complement(-10, 70) or { panic('complement failed') }
	k := e.clamp(3, 48) or { panic('clamp failed') }
	h := ok_shift(&e, 7)
	assert u.span_count() == 3 && tight(&u)
	assert i.span_count() == 2 && tight(&i)
	assert d.span_count() == 4 && tight(&d)
	assert c.span_count() == 4 && tight(&c)
	assert k.span_count() == 2 && tight(&k)
	assert h.span_count() == 3 && tight(&h)
	ok_clear(mut e)
	assert tight(&e)
}

fn test_max_spans_add_is_atomic() {
	mut s := mk_max([sp(0, 1), sp(10, 11)], 2)
	before := s.spans()
	q46 := msg_add(mut s, 20, 21)
	assert q46 == err_many
	assert same_spans(s.spans(), before)
	q47 := msg_add(mut s, 1, 10)
	assert q47 == ''
	assert same_spans(s.spans(), [sp(0, 11)])
	q48 := msg_add(mut s, 20, 21)
	assert q48 == ''
	assert s.span_count() == 2
	// touching an existing span at the limit merges instead of growing
	q49 := msg_add(mut s, 21, 22)
	assert q49 == ''
	assert same_spans(s.spans(), [sp(0, 11), sp(20, 22)])
}

fn test_max_spans_remove_split_is_atomic() {
	mut s := mk_max([sp(0, 10), sp(20, 30)], 2)
	before := s.spans()
	q50 := msg_remove(mut s, 3, 4)
	assert q50 == err_many
	assert same_spans(s.spans(), before)
	// trimming an edge or deleting a whole span never grows the count
	q51 := msg_remove(mut s, 0, 3)
	assert q51 == ''
	q52 := msg_remove(mut s, 20, 30)
	assert q52 == ''
	assert same_spans(s.spans(), [sp(3, 10)])
	q53 := msg_remove(mut s, 5, 6)
	assert q53 == ''
	assert same_spans(s.spans(), [sp(3, 5), sp(6, 10)])
}

fn test_max_spans_limit_filled_exactly() {
	n := max_spans_limit
	mut many := []Span{cap: n + 1}
	for i in 0 .. n {
		many << sp(i64(i) * 2, i64(i) * 2 + 1)
	}
	mut s := mk_max(many, max_spans_limit)
	assert s.span_count() == max_spans_limit
	before := s.total_length()
	q131 := msg_add(mut s, i64(n) * 2, i64(n) * 2 + 1)
	assert q131 == err_many
	q132 := msg_remove(mut s, 0, 1)
	assert q132 == ''
	q133 := msg_add(mut s, 0, 1)
	assert q133 == ''
	assert s.span_count() == max_spans_limit
	assert s.total_length() == before
	many << sp(i64(n) * 2, i64(n) * 2 + 1)
	q134 := msg_from(many, max_spans_limit)
	assert q134 == err_many
}

fn test_max_spans_one_exactly() {
	mut s := mk_max([]Span{}, 1)
	q54 := msg_add(mut s, 0, 5)
	assert q54 == ''
	q55 := msg_add(mut s, 7, 9)
	assert q55 == err_many
	q56 := msg_remove(mut s, 2, 3)
	assert q56 == err_many
	assert same_spans(s.spans(), [sp(0, 5)])
}

fn test_clear_keeps_state_and_limit() {
	mut s := mk_max([sp(0, 1), sp(5, 6)], 2)
	ok_clear(mut s)
	assert s.initialized
	assert s.is_empty()
	assert s.opts.max_spans == 2
	q57 := msg_add(mut s, 0, 1)
	assert q57 == ''
	q58 := msg_add(mut s, 3, 4)
	assert q58 == ''
	q59 := msg_add(mut s, 6, 7)
	assert q59 == err_many
}

fn test_point_queries() {
	s := mk([sp(10, 20), sp(30, 40)])
	q60 := ok_has(&s, 9)
	assert !q60
	q61 := ok_has(&s, 10)
	assert q61
	q62 := ok_has(&s, 19)
	assert q62
	q63 := ok_has(&s, 20)
	assert !q63
	q64 := ok_has(&s, 25)
	assert !q64
	q65 := ok_has(&s, 30)
	assert q65
	q66 := ok_has(&s, 40)
	assert !q66
	q67 := ok_has(&s, min_coord)
	assert !q67
	q68 := ok_has(&s, max_coord)
	assert !q68
	q69 := msg_contains(&s, min_coord)
	assert q69 == ''
	q70 := msg_contains(&s, max_coord)
	assert q70 == ''
	q71 := msg_contains(&s, min_coord - 1)
	assert q71 == err_point
	q72 := msg_contains(&s, max_coord + 1)
	assert q72 == err_point
	q73 := msg_contains(&s, min_i64)
	assert q73 == err_point
	q74 := msg_contains(&s, max_i64)
	assert q74 == err_point
}

fn test_range_queries() {
	s := mk([sp(10, 20), sp(30, 40)])
	q75 := s.contains_range(10, 20) or { false }
	assert q75
	q76 := s.contains_range(12, 15) or { false }
	assert q76
	q77 := s.contains_range(10, 21) or { true }
	assert !q77
	q78 := s.contains_range(9, 20) or { true }
	assert !q78
	q79 := s.contains_range(15, 35) or { true }
	assert !q79
	q80 := s.contains_range(20, 30) or { true }
	assert !q80
	q81 := s.intersects(19, 21) or { false }
	assert q81
	q82 := s.intersects(0, 100) or { false }
	assert q82
	q83 := s.intersects(39, 41) or { false }
	assert q83
	q84 := s.intersects(10, 11) or { false }
	assert q84
	q85 := s.intersects(20, 30) or { true }
	assert !q85
	q86 := s.intersects(0, 10) or { true }
	assert !q86
	q87 := s.intersects(40, 50) or { true }
	assert !q87
	q88 := s.intersects(21, 29) or { true }
	assert !q88
}

fn test_bounds_and_totals() {
	mut s := new(Options{}) or { panic('new failed') }
	q89 := msg_bounds(&s)
	assert q89 == err_empty
	assert s.total_length() == 0
	ok_add(mut s, 30, 40)
	ok_add(mut s, -5, 3)
	b := s.bounds() or { panic('bounds failed') }
	assert b.start == -5
	assert b.end == 40
	assert s.total_length() == 18
	assert !s.is_empty()
}

fn test_spans_returns_independent_copy() {
	s := mk([sp(0, 5), sp(10, 15)])
	mut out := s.spans()
	out[0] = sp(100, 200)
	out << sp(300, 400)
	assert same_spans(s.spans(), [sp(0, 5), sp(10, 15)])
}

fn fresh_partial() RangeSet {
	// storage is length-sized, so give it spare capacity that an in-place
	// append would write into and a value copy would then share
	mut s := mk([sp(0, 5), sp(3, 8), sp(20, 30), sp(25, 35), sp(50, 60)])
	mut spare := []Span{cap: 8}
	spare << s.data
	s.data = spare
	assert s.data.cap > s.data.len
	return s
}

fn test_cow_append_from_both_sides() {
	base := [sp(0, 8), sp(20, 35), sp(50, 60)]
	mut a := fresh_partial()
	mut b := a
	ok_add(mut b, 100, 110)
	ok_add(mut a, 200, 210)
	assert same_spans(b.spans(), [sp(0, 8), sp(20, 35), sp(50, 60), sp(100, 110)])
	assert same_spans(a.spans(), [sp(0, 8), sp(20, 35), sp(50, 60), sp(200, 210)])
	mut c := fresh_partial()
	mut d := c
	ok_add(mut c, 200, 210)
	ok_add(mut d, 100, 110)
	assert same_spans(c.spans(), [sp(0, 8), sp(20, 35), sp(50, 60), sp(200, 210)])
	assert same_spans(d.spans(), [sp(0, 8), sp(20, 35), sp(50, 60), sp(100, 110)])
	e := fresh_partial()
	assert same_spans(e.spans(), base)
}

fn test_cow_merge_and_remove_from_both_sides() {
	mut a := fresh_partial()
	mut b := a
	ok_add(mut b, 4, 22)
	assert same_spans(a.spans(), [sp(0, 8), sp(20, 35), sp(50, 60)])
	assert same_spans(b.spans(), [sp(0, 35), sp(50, 60)])
	ok_remove(mut a, 22, 25)
	assert same_spans(a.spans(), [sp(0, 8), sp(20, 22), sp(25, 35), sp(50, 60)])
	assert same_spans(b.spans(), [sp(0, 35), sp(50, 60)])
	mut c := fresh_partial()
	mut d := c
	ok_remove(mut c, 1, 2)
	ok_remove(mut c, 55, 56)
	assert same_spans(d.spans(), [sp(0, 8), sp(20, 35), sp(50, 60)])
	ok_remove(mut d, 0, 100)
	assert same_spans(c.spans(), [sp(0, 1), sp(2, 8), sp(20, 35), sp(50, 55), sp(56, 60)])
	assert d.is_empty()
}

fn apply_edit(mut s RangeSet, op int) {
	match op {
		0 { ok_add(mut s, 6, 10) }
		1 { ok_remove(mut s, 5, 8) }
		2 { ok_remove(mut s, 0, 3) }
		3 { ok_add(mut s, 55, 70) }
		4 { ok_add(mut s, 100, 110) }
		5 { ok_remove(mut s, 1, 2) }
		6 { ok_clear(mut s) }
		else { ok_add(mut s, 4, 22) }
	}
}

// cow_pair edits one side of a value copy, then the other, and checks that
// neither edit leaks into the sibling that shares the original backing array.
fn cow_pair(op int, edit_original bool) {
	base := [sp(0, 8), sp(20, 35), sp(50, 60)]
	mut a := fresh_partial()
	mut b := a
	if edit_original {
		apply_edit(mut a, op)
	} else {
		apply_edit(mut b, op)
	}
	untouched := if edit_original { b.spans() } else { a.spans() }
	assert same_spans(untouched, base)
	edited := if edit_original { a.spans() } else { b.spans() }
	assert !same_spans(edited, base)
	if edit_original {
		apply_edit(mut b, 4)
	} else {
		apply_edit(mut a, 4)
	}
	again := if edit_original { a.spans() } else { b.spans() }
	assert same_spans(again, edited)
}

fn test_cow_every_edit_kind_from_both_sides() {
	for op in 0 .. 8 {
		cow_pair(op, true)
		cow_pair(op, false)
	}
}

fn test_cow_clear_from_both_sides() {
	mut a := fresh_partial()
	mut b := a
	ok_clear(mut b)
	assert same_spans(a.spans(), [sp(0, 8), sp(20, 35), sp(50, 60)])
	ok_add(mut a, 1, 2)
	assert b.is_empty()
	mut c := fresh_partial()
	mut d := c
	ok_clear(mut c)
	assert same_spans(d.spans(), [sp(0, 8), sp(20, 35), sp(50, 60)])
	ok_add(mut c, 7, 9)
	assert same_spans(d.spans(), [sp(0, 8), sp(20, 35), sp(50, 60)])
	assert same_spans(c.spans(), [sp(7, 9)])
}

fn test_cow_failed_mutation_keeps_both_sides() {
	mut a := mk_max([sp(0, 1), sp(5, 6)], 2)
	mut b := a
	q90 := msg_add(mut b, 9, 10)
	assert q90 == err_many
	assert same_spans(a.spans(), [sp(0, 1), sp(5, 6)])
	assert same_spans(b.spans(), [sp(0, 1), sp(5, 6)])
	q91 := msg_remove(mut a, -5, -4)
	assert q91 == ''
	q92 := msg_add(mut a, 1, 5)
	assert q92 == ''
	assert same_spans(b.spans(), [sp(0, 1), sp(5, 6)])
	assert same_spans(a.spans(), [sp(0, 6)])
}

fn test_results_are_independent_of_inputs() {
	a := fresh_partial()
	b := mk([sp(8, 20)])
	mut u := a.union(&b) or { panic('union failed') }
	ok_add(mut u, 500, 501)
	ok_clear(mut u)
	assert same_spans(a.spans(), [sp(0, 8), sp(20, 35), sp(50, 60)])
	assert same_spans(b.spans(), [sp(8, 20)])
	mut c := a.clamp(0, 100) or { panic('clamp failed') }
	ok_remove(mut c, 0, 100)
	assert same_spans(a.spans(), [sp(0, 8), sp(20, 35), sp(50, 60)])
}

fn test_algebra_examples() {
	a := mk([sp(0, 10), sp(20, 30), sp(40, 50)])
	b := mk([sp(5, 25), sp(30, 35)])
	u := a.union(&b) or { panic('union failed') }
	assert same_spans(u.spans(), [sp(0, 35), sp(40, 50)])
	i := a.intersect(&b) or { panic('intersect failed') }
	assert same_spans(i.spans(), [sp(5, 10), sp(20, 25)])
	d := a.subtract(&b) or { panic('subtract failed') }
	assert same_spans(d.spans(), [sp(0, 5), sp(25, 30), sp(40, 50)])
	d2 := b.subtract(&a) or { panic('subtract failed') }
	assert same_spans(d2.spans(), [sp(10, 20), sp(30, 35)])
	c := a.complement(-5, 60) or { panic('complement failed') }
	assert same_spans(c.spans(), [sp(-5, 0), sp(10, 20), sp(30, 40), sp(50, 60)])
	c2 := a.complement(5, 45) or { panic('complement failed') }
	assert same_spans(c2.spans(), [sp(10, 20), sp(30, 40)])
	c3 := a.complement(2, 8) or { panic('complement failed') }
	assert c3.is_empty()
	assert c3.initialized
	k := a.clamp(5, 45) or { panic('clamp failed') }
	assert same_spans(k.spans(), [sp(5, 10), sp(20, 30), sp(40, 45)])
	k2 := a.clamp(10, 20) or { panic('clamp failed') }
	assert k2.is_empty()
}

fn test_algebra_with_empty_operands() {
	a := mk([sp(0, 10)])
	e := mk([]Span{})
	u := a.union(&e) or { panic('union failed') }
	assert same_spans(u.spans(), [sp(0, 10)])
	i := a.intersect(&e) or { panic('intersect failed') }
	assert i.is_empty()
	d := a.subtract(&e) or { panic('subtract failed') }
	assert same_spans(d.spans(), [sp(0, 10)])
	d2 := e.subtract(&a) or { panic('subtract failed') }
	assert d2.is_empty()
	c := e.complement(3, 9) or { panic('complement failed') }
	assert same_spans(c.spans(), [sp(3, 9)])
}

fn test_algebra_result_uses_receiver_limit() {
	small := mk_max([sp(0, 1)], 2)
	big := mk_max([sp(10, 11), sp(20, 21), sp(30, 31)], 8)
	q93 := msg_union(&small, &big)
	assert q93 == err_many
	q94 := msg_union(&big, &small)
	assert q94 == ''
	u := big.union(&small) or { panic('union failed') }
	assert u.opts.max_spans == 8
	assert u.span_count() == 4
	// this intersection is empty, so it shows only the inherited limit; the
	// next test refuses a non-empty one
	i := small.intersect(&big) or { panic('intersect failed') }
	assert i.opts.max_spans == 2
	assert i.is_empty()
}

fn test_intersect_limit_refuses_non_empty_result() {
	whole := mk_max([sp(0, 5)], 1)
	pieces := mk([sp(0, 1), sp(3, 4)])
	q135 := msg_intersect(&whole, &pieces)
	assert q135 == err_many
	assert same_spans(whole.spans(), [sp(0, 5)])
	assert same_spans(pieces.spans(), [sp(0, 1), sp(3, 4)])
	r := pieces.intersect(&whole) or { panic('intersect failed') }
	assert same_spans(r.spans(), [sp(0, 1), sp(3, 4)])
}

fn test_subtract_and_complement_limits() {
	whole := mk_max([sp(0, 100)], 2)
	holes := mk([sp(10, 11), sp(20, 21), sp(30, 31)])
	q95 := msg_subtract(&whole, &holes)
	assert q95 == err_many
	one_hole := mk([sp(10, 11)])
	q96 := msg_subtract(&whole, &one_hole)
	assert q96 == ''
	gaps := mk_max([sp(10, 11), sp(20, 21)], 2)
	q97 := msg_complement(&gaps, 0, 30)
	assert q97 == err_many
	q98 := msg_complement(&gaps, 10, 30)
	assert q98 == ''
	q99 := msg_clamp(&gaps, 0, 30)
	assert q99 == ''
}

fn test_shift_basic() {
	s := mk([sp(0, 5), sp(10, 15)])
	t := ok_shift(&s, 7)
	assert same_spans(t.spans(), [sp(7, 12), sp(17, 22)])
	u := ok_shift(&s, -7)
	assert same_spans(u.spans(), [sp(-7, -2), sp(3, 8)])
	z := ok_shift(&s, 0)
	assert same_spans(z.spans(), s.spans())
	assert t.opts.max_spans == s.opts.max_spans
}

fn test_shift_limits_isolated() {
	top := mk([sp(max_coord - 5, max_coord)])
	q100 := msg_shift(&top, 0)
	assert q100 == ''
	q101 := msg_shift(&top, -1)
	assert q101 == ''
	q102 := msg_shift(&top, 1)
	assert q102 == err_shift
	bottom := mk([sp(min_coord, min_coord + 5)])
	q103 := msg_shift(&bottom, 0)
	assert q103 == ''
	q104 := msg_shift(&bottom, 1)
	assert q104 == ''
	q105 := msg_shift(&bottom, -1)
	assert q105 == err_shift
	full := mk([sp(min_coord, max_coord)])
	q106 := msg_shift(&full, 0)
	assert q106 == ''
	q107 := msg_shift(&full, 1)
	assert q107 == err_shift
	q108 := msg_shift(&full, -1)
	assert q108 == err_shift
	q109 := msg_shift(&full, max_i64)
	assert q109 == err_shift
	q110 := msg_shift(&full, min_i64)
	assert q110 == err_shift
	q111 := msg_shift(&top, max_i64)
	assert q111 == err_shift
	q112 := msg_shift(&top, min_i64)
	assert q112 == err_shift
	q113 := msg_shift(&bottom, max_i64)
	assert q113 == err_shift
	q114 := msg_shift(&bottom, min_i64)
	assert q114 == err_shift
	moved := ok_shift(&bottom, max_coord - min_coord - 5)
	assert same_spans(moved.spans(), [sp(max_coord - 5, max_coord)])
	back := ok_shift(&top, min_coord - max_coord + 5)
	assert same_spans(back.spans(), [sp(min_coord, min_coord + 5)])
}

fn test_shift_checks_both_ends_of_a_set() {
	wide := mk([sp(min_coord + 10, min_coord + 20), sp(max_coord - 20, max_coord - 10)])
	q115 := msg_shift(&wide, 10)
	assert q115 == ''
	q116 := msg_shift(&wide, 11)
	assert q116 == err_shift
	q117 := msg_shift(&wide, -10)
	assert q117 == ''
	q118 := msg_shift(&wide, -11)
	assert q118 == err_shift
}

fn test_shift_empty_accepts_any_delta() {
	e := mk([]Span{})
	a := ok_shift(&e, max_i64)
	b := ok_shift(&e, min_i64)
	assert a.initialized
	assert b.initialized
	assert a.is_empty()
	assert b.is_empty()
}

fn test_extreme_coordinates() {
	mut s := new(Options{}) or { panic('new failed') }
	ok_add(mut s, min_coord, max_coord)
	assert s.total_length() == i64(2_000_000_000_000)
	b := s.bounds() or { panic('bounds failed') }
	assert b.start == min_coord
	assert b.end == max_coord
	q119 := ok_has(&s, min_coord)
	assert q119
	q120 := ok_has(&s, max_coord - 1)
	assert q120
	q121 := ok_has(&s, max_coord)
	assert !q121
	c := s.complement(min_coord, max_coord) or { panic('complement failed') }
	assert c.is_empty()
	e := mk([]Span{})
	c2 := e.complement(min_coord, max_coord) or { panic('complement failed') }
	assert c2.total_length() == i64(2_000_000_000_000)
	k := s.clamp(min_coord, min_coord + 1) or { panic('clamp failed') }
	assert same_spans(k.spans(), [sp(min_coord, min_coord + 1)])
	ok_remove(mut s, min_coord + 1, max_coord - 1)
	assert same_spans(s.spans(), [sp(min_coord, min_coord + 1), sp(max_coord - 1, max_coord)])
	assert s.total_length() == 2
	d := s.subtract(&s) or { panic('subtract failed') }
	assert d.is_empty()
	mut n := mk([sp(min_coord, 0)])
	ok_add(mut n, 0, max_coord)
	assert same_spans(n.spans(), [sp(min_coord, max_coord)])
}

// forged JSON: valid documents with the wrong shape must stay fail-closed.
fn test_forged_json_fails_closed() {
	inputs := ['{"initialized":true}', '{}',
		'{"initialized":true,"opts":{"max_spans":16384},"data":[{"start":1,"end":2}]}',
		'{"opts":{"max_spans":5}}', '{"data":[{"start":3,"end":1}]}', '{"spans":[1,2]}', '[1,2]',
		'1', 'null', '"x"', '[]']
	mut decoded := 0
	for src in inputs {
		mut d := json2.decode[RangeSet](src) or { continue }
		decoded++
		assert !d.initialized
		assert d.span_count() == 0
		assert d.is_empty()
		q122 := msg_add(mut d, 1, 2)
		assert q122 == err_init
		q123 := msg_contains(&d, 1)
		assert q123 == err_init
		q124 := msg_bounds(&d)
		assert q124 == err_init
	}
	assert decoded == 6
	s := mk([sp(1, 2)])
	assert json2.encode(s) == '{}'
}

struct Rng {
mut:
	state u64
}

fn new_rng(seed int) Rng {
	return Rng{
		state: (u64(seed) + u64(1)) * u64(2685821657736338717) | u64(1)
	}
}

fn (mut r Rng) next() u64 {
	mut x := r.state
	x ^= x >> 12
	x ^= x << 25
	x ^= x >> 27
	r.state = x
	return x * u64(2685821657736338717)
}

fn (mut r Rng) below(n int) int {
	return int((r.next() >> 33) % u64(n))
}

// ---- naive reference model: a boolean grid over [-64, 64) ----

fn cell(g []bool, c int) bool {
	i := c + grid_off
	return i >= 0 && i < grid_n && g[i]
}

fn fill(mut g []bool, lo int, hi int, v bool) {
	for c in lo .. hi {
		g[c + grid_off] = v
	}
}

fn runs(g []bool) []Span {
	mut out := []Span{}
	lim := grid_n - grid_off
	mut c := -grid_off
	for c < lim {
		if cell(g, c) {
			mut e := c
			for cell(g, e) {
				e++
			}
			out << Span{i64(c), i64(e)}
			c = e
		} else {
			c++
		}
	}
	return out
}

fn popcount(g []bool) int {
	mut n := 0
	for v in g {
		if v {
			n++
		}
	}
	return n
}

fn m_union(a []bool, b []bool) []bool {
	mut out := []bool{len: grid_n}
	for i in 0 .. grid_n {
		out[i] = a[i] || b[i]
	}
	return out
}

fn m_inter(a []bool, b []bool) []bool {
	mut out := []bool{len: grid_n}
	for i in 0 .. grid_n {
		out[i] = a[i] && b[i]
	}
	return out
}

fn m_sub(a []bool, b []bool) []bool {
	mut out := []bool{len: grid_n}
	for i in 0 .. grid_n {
		out[i] = a[i] && !b[i]
	}
	return out
}

fn m_comp(a []bool, lo int, hi int) []bool {
	mut out := []bool{len: grid_n}
	for c in lo .. hi {
		out[c + grid_off] = !a[c + grid_off]
	}
	return out
}

fn m_clamp(a []bool, lo int, hi int) []bool {
	mut out := []bool{len: grid_n}
	for c in lo .. hi {
		out[c + grid_off] = a[c + grid_off]
	}
	return out
}

// m_shift reports false when a set cell would leave the grid.
fn m_shift(a []bool, d int) ([]bool, bool) {
	mut out := []bool{len: grid_n}
	for i in 0 .. grid_n {
		if !a[i] {
			continue
		}
		j := i + d
		if j < 0 || j >= grid_n {
			return out, false
		}
		out[j] = true
	}
	return out, true
}

fn fits(g []bool, max int) bool {
	return runs(g).len <= max
}

fn matches(s &RangeSet, g []bool) bool {
	r := runs(g)
	return same_spans(s.spans(), r) && is_canonical(s.spans()) && s.span_count() == r.len
		&& s.total_length() == i64(popcount(g)) && s.is_empty() == (r.len == 0)
}

fn rand_range(mut r Rng, maxlen int) (int, int) {
	lo := r.below(128) - 64
	room := if 64 - lo < maxlen { 64 - lo } else { maxlen }
	return lo, lo + 1 + r.below(room)
}

fn rand_set(mut r Rng, adds int) RangeSet {
	mut s := new(Options{}) or { panic('new failed') }
	for _ in 0 .. adds {
		lo, hi := rand_range(mut r, 12)
		ok_add(mut s, i64(lo), i64(hi))
	}
	return s
}

fn grid_of(s &RangeSet) []bool {
	mut g := []bool{len: grid_n}
	for sp in s.spans() {
		fill(mut g, int(sp.start), int(sp.end), true)
	}
	return g
}

fn run_oracle(seed int, steps int, max int) int {
	mut r := new_rng(seed)
	mut a := mk_max([]Span{}, max)
	mut b := mk_max([]Span{}, max)
	mut ga := []bool{len: grid_n}
	mut gb := []bool{len: grid_n}
	for _ in 0 .. steps {
		op := r.below(15)
		adopt := r.below(2) == 0
		lo, hi := rand_range(mut r, if r.below(4) == 0 { 90 } else { 14 })
		mut want := []bool{}
		mut res := RangeSet{}
		mut failed := false
		match op {
			0, 1, 2 {
				want = ga.clone()
				fill(mut want, lo, hi, true)
				failed = msg_add(mut a, i64(lo), i64(hi)) != ''
				if fits(want, max) {
					assert !failed
					ga = want.clone()
				} else {
					assert failed
				}
			}
			3, 4 {
				want = ga.clone()
				fill(mut want, lo, hi, false)
				failed = msg_remove(mut a, i64(lo), i64(hi)) != ''
				if fits(want, max) {
					assert !failed
					ga = want.clone()
				} else {
					assert failed
				}
			}
			5 {
				want = gb.clone()
				if r.below(2) == 0 {
					fill(mut want, lo, hi, true)
					failed = msg_add(mut b, i64(lo), i64(hi)) != ''
				} else {
					fill(mut want, lo, hi, false)
					failed = msg_remove(mut b, i64(lo), i64(hi)) != ''
				}
				assert failed != fits(want, max)
				if !failed {
					gb = want.clone()
				}
				want = []bool{}
			}
			6 {
				want = m_union(ga, gb)
				res = a.union(&b) or { RangeSet{} }
			}
			7 {
				want = m_inter(ga, gb)
				res = a.intersect(&b) or { RangeSet{} }
			}
			8 {
				want = m_sub(ga, gb)
				res = a.subtract(&b) or { RangeSet{} }
			}
			9 {
				want = m_comp(ga, lo, hi)
				res = a.complement(i64(lo), i64(hi)) or { RangeSet{} }
			}
			10 {
				want = m_clamp(ga, lo, hi)
				res = a.clamp(i64(lo), i64(hi)) or { RangeSet{} }
			}
			11 {
				d := r.below(33) - 16
				moved, inside := m_shift(ga, d)
				if inside {
					want = moved.clone()
					res = a.shift(i64(d)) or { RangeSet{} }
				}
			}
			12 {
				// queries, including coordinates outside the grid
				ql := r.below(160) - 80
				qh := ql + 1 + r.below(30)
				mut all := true
				mut any := false
				for c in ql .. qh {
					all = all && cell(ga, c)
					any = any || cell(ga, c)
				}
				got_all := a.contains_range(i64(ql), i64(qh)) or { panic('contains_range failed') }
				got_any := a.intersects(i64(ql), i64(qh)) or { panic('intersects failed') }
				got_pt := a.contains(i64(ql)) or { panic('contains failed') }
				assert got_all == all
				assert got_any == any
				assert got_pt == cell(ga, ql)
			}
			13 {
				// a value copy edited independently must match its own grid and
				// never disturb a
				mut c := a
				mut gc := ga.clone()
				want = ga.clone()
				fill(mut want, lo, hi, true)
				failed = msg_add(mut c, i64(lo), i64(hi)) != ''
				assert failed != fits(want, max)
				if !failed {
					gc = want.clone()
				}
				want = gc.clone()
				fill(mut want, lo, lo + 1, false)
				failed = msg_remove(mut c, i64(lo), i64(lo + 1)) != ''
				assert failed != fits(want, max)
				if !failed {
					gc = want.clone()
				}
				want = []bool{}
				assert matches(&c, gc)
				assert matches(&a, ga)
			}
			else {
				if r.below(6) == 0 {
					ok_clear(mut a)
					ga = []bool{len: grid_n}
				}
			}
		}
		if want.len > 0 && op >= 6 && op <= 11 {
			if fits(want, max) {
				assert res.initialized
				assert matches(&res, want)
				if adopt {
					a = res
					ga = want.clone()
				}
			} else {
				assert !res.initialized
			}
		}
		assert matches(&a, ga)
		assert matches(&b, gb)
	}
	return steps
}

fn test_oracle_default_limit() {
	mut steps := 0
	for seed in 0 .. 4 {
		steps += run_oracle(seed, 750, default_max_spans)
	}
	assert steps >= 3000
}

fn test_oracle_tight_limit() {
	mut steps := 0
	for seed in 10 .. 14 {
		steps += run_oracle(seed, 750, 3)
	}
	assert steps >= 3000
}

fn test_oracle_total_steps() {
	mut steps := 0
	steps += run_oracle(100, 1000, 8)
	steps += run_oracle(101, 1000, 1)
	steps += run_oracle(102, 1000, 64)
	assert steps >= 3000
}

fn test_algebra_laws() {
	mut r := new_rng(777)
	win_lo := i64(-100)
	win_hi := i64(100)
	for _ in 0 .. 120 {
		a := rand_set(mut r, 6)
		b := rand_set(mut r, 6)
		c := rand_set(mut r, 6)
		ab := a.union(&b) or { panic('x') }
		ba := b.union(&a) or { panic('x') }
		assert same_spans(ab.spans(), ba.spans())
		ai := a.intersect(&b) or { panic('x') }
		bi := b.intersect(&a) or { panic('x') }
		assert same_spans(ai.spans(), bi.spans())
		// De Morgan inside a finite window
		ca := a.complement(win_lo, win_hi) or { panic('x') }
		cb := b.complement(win_lo, win_hi) or { panic('x') }
		cab := ab.complement(win_lo, win_hi) or { panic('x') }
		cai := ai.complement(win_lo, win_hi) or { panic('x') }
		inter_c := ca.intersect(&cb) or { panic('x') }
		union_c := ca.union(&cb) or { panic('x') }
		assert same_spans(cab.spans(), inter_c.spans())
		assert same_spans(cai.spans(), union_c.spans())
		cca := ca.complement(win_lo, win_hi) or { panic('x') }
		assert same_spans(cca.spans(), a.spans())
		// A - B == A and (complement B)
		diff := a.subtract(&b) or { panic('x') }
		via := a.intersect(&cb) or { panic('x') }
		assert same_spans(diff.spans(), via.spans())
		// associativity and distributivity
		bc := b.union(&c) or { panic('x') }
		l := a.union(&bc) or { panic('x') }
		abc := ab.union(&c) or { panic('x') }
		assert same_spans(l.spans(), abc.spans())
		bci := b.intersect(&c) or { panic('x') }
		l2 := a.intersect(&bci) or { panic('x') }
		abi := ai.intersect(&c) or { panic('x') }
		assert same_spans(l2.spans(), abi.spans())
		ac := a.intersect(&c) or { panic('x') }
		dist := ai.union(&ac) or { panic('x') }
		lhs := a.intersect(&bc) or { panic('x') }
		assert same_spans(lhs.spans(), dist.spans())
		// subtraction of a union, absorption, idempotence
		sbc := a.subtract(&bc) or { panic('x') }
		sb := a.subtract(&b) or { panic('x') }
		sbsc := sb.subtract(&c) or { panic('x') }
		assert same_spans(sbc.spans(), sbsc.spans())
		abs := a.union(&ai) or { panic('x') }
		assert same_spans(abs.spans(), a.spans())
		aa := a.union(&a) or { panic('x') }
		assert same_spans(aa.spans(), a.spans())
		// inclusion-exclusion on lengths
		assert ab.total_length() + ai.total_length() == a.total_length() + b.total_length()
		// the difference never overlaps the subtrahend
		touch := diff.intersect(&b) or { panic('x') }
		assert touch.is_empty()
		// shift is invertible and distributes over union
		d := i64(r.below(40) - 20)
		sh := ok_shift(&ab, d)
		back := ok_shift(&sh, -d)
		assert same_spans(back.spans(), ab.spans())
		sa := ok_shift(&a, d)
		sb2 := ok_shift(&b, d)
		su := sa.union(&sb2) or { panic('x') }
		assert same_spans(sh.spans(), su.spans())
		// clamp equals intersection with a one-span set
		w := mk([sp(-20, 30)])
		cl := a.clamp(-20, 30) or { panic('x') }
		wi := a.intersect(&w) or { panic('x') }
		assert same_spans(cl.spans(), wi.spans())
		assert matches(&ab, m_union(grid_of(&a), grid_of(&b)))
	}
}
