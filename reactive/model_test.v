module reactive

import math

@[heap]
struct Recorder {
mut:
	log   []string
	calls map[string]int
	errs  []string
	token SubscriptionToken
	done  bool
}

fn show(v Value) string {
	return match v {
		int { v.str() }
		string { v }
		[]string { v.join(',') }
		else { '${v}' }
	}
}

fn int_of(m &Model, key string) int {
	v := m.get(key) or { return -1 }
	return if v is int { v } else { -2 }
}

fn constant(n int) ComputedFn {
	return fn [n] (_ &Model) Value {
		return Value(n)
	}
}

fn logger(r &Recorder, tag string) ObserverFn {
	return fn [r, tag] (key string, val Value) {
		unsafe {
			r.log << '${tag}${key}=${show(val)}'
		}
	}
}

// root -> a, b -> c -> d, e and other -> unrelated; each key sums its deps.
fn diamond(r &Recorder) &Model {
	mut m := new_model()
	graph := {
		'a':         ['root']
		'b':         ['root']
		'c':         ['a', 'b']
		'd':         ['c']
		'e':         ['c']
		'unrelated': ['other']
	}
	for key, deps in graph {
		m.define_computed(key, deps, fn [r, key, deps] (model &Model) Value {
			unsafe {
				r.calls[key]++
			}
			mut total := 0
			for dep in deps {
				total += int_of(model, dep)
			}
			return Value(total)
		}) or { panic(err) }
	}
	return m
}

fn assert_idle(m &Model) {
	assert !m.notifying
	assert !m.capturing
	assert m.cycle_hits.len == 0
	assert m.batch_depth == 0
	assert m.wave_cache.len == 0
	assert m.dispatched.len == 0
	assert m.evaluating.len == 0
}

fn test_diamond_evaluates_each_key_once_per_wave() {
	r := &Recorder{}
	mut m := diamond(r)
	m.subscribe('c', fn [m, r] (_ string, val Value) {
		// Reading a computed key during the same wave reuses the wave cache.
		unsafe {
			r.log << 'payload=${show(val)} get=${int_of(m, 'c')}'
		}
	})
	m.set('root', 2)!
	assert r.calls == {
		'a': 1
		'b': 1
		'c': 1
		'd': 1
		'e': 1
	}
	assert r.log == ['payload=4 get=4']
	assert_idle(m)
	assert m.get('e')? == Value(4)
	assert r.calls['c'] == 2
	m.set('root', 3)!
	assert r.calls['c'] == 3
	assert int_of(m, 'd') == 6
	assert r.calls['unrelated'] == 0
}

fn test_observers_follow_topological_then_registration_order() {
	r := &Recorder{}
	mut m := new_model()
	m.define_computed('zeta', ['root'], fn (m &Model) Value {
		return Value(int_of(m, 'root') + 1)
	})!
	m.define_computed('mid', ['root'], fn (m &Model) Value {
		return Value(int_of(m, 'root') * 10)
	})!
	m.define_computed('alpha', ['zeta', 'mid'], fn (m &Model) Value {
		return Value(int_of(m, 'zeta') + int_of(m, 'mid'))
	})!
	for key in ['alpha', 'zeta', 'mid', 'root'] {
		m.subscribe(key, logger(r, ''))
	}
	m.subscribe('alpha', logger(r, 'second:'))
	m.set('root', 2)!
	assert r.log == ['root=2', 'mid=20', 'zeta=3', 'alpha=23', 'second:alpha=23']
	assert m.affected_order(['other', 'root']) == ['other', 'root', 'mid', 'zeta', 'alpha']
}

fn test_nested_batches_read_pending_and_coalesce() {
	r := &Recorder{}
	mut m := diamond(r)
	m.set('root', 2)!
	m.subscribe('root', logger(r, ''))
	m.subscribe('c', logger(r, ''))
	m.begin_batch()
	m.set('root', 4)!
	assert m.get('d')? == Value(8)
	m.begin_batch()
	m.set('root', 7)!
	m.end_batch()!
	assert r.log.len == 0
	m.end_batch()!
	assert r.log == ['root=7', 'c=14']
	// A batch that ends where it started notifies nothing.
	m.begin_batch()
	m.set('root', 1)!
	m.set('root', 7)!
	m.end_batch()!
	m.set('root', 7)!
	m.begin_batch()
	m.end_batch()!
	assert r.log.len == 2
	if _ := m.end_batch() {
		assert false
	} else {
		assert err.msg() == 'unbalanced end_batch'
	}
	assert m.batch_depth == 0
}

fn test_reentrant_writes_queue_waves_and_reject_feedback() {
	r := &Recorder{}
	mut m := diamond(r)
	m.subscribe('root', fn [mut m, r] (_ string, val Value) {
		mut rec := unsafe { r }
		m.set('other', 5) or { rec.errs << err.msg() }
		// Writes from this wave are not visible until the next wave.
		rec.log << 'other-visible=${m.has('other')}/${int_of(m, 'other')}'
		m.set('root', val) or { rec.errs << err.msg() }
		m.set('root', 99) or { rec.errs << err.msg() }
		m.set('c', 1) or { rec.errs << err.msg() }
		m.define_computed('late', [], constant(0)) or { rec.errs << err.msg() }
		m.remove_computed('a') or { rec.errs << err.msg() }
	})
	m.subscribe('c', logger(r, ''))
	m.subscribe('unrelated', logger(r, ''))
	m.subscribe('other', fn [mut m, r] (_ string, _ Value) {
		mut rec := unsafe { r }
		// Dispatched keys stay locked for the whole flush, across waves.
		m.set('root', 50) or { rec.errs << err.msg() }
	})
	m.set('root', 2)!
	assert r.log == ['other-visible=false/-1', 'c=4', 'unrelated=5']
	assert r.errs == ['reentrant feedback for root', 'cannot set computed key c',
		'cannot define computed late during dispatch', 'cannot remove computed a during dispatch',
		'reentrant feedback for root']
	assert int_of(m, 'root') == 2
	assert int_of(m, 'other') == 5
	assert !m.has('late')
	assert_idle(m)
}

fn chain(length int) &Model {
	mut m := new_model()
	for i in 0 .. length {
		m.subscribe('k${i}', fn [mut m, i] (_ string, _ Value) {
			m.set('k${i + 1}', i + 1) or { panic(err) }
		})
	}
	return m
}

fn test_wave_limit_allows_1024_waves_and_rejects_more() {
	mut ok := chain(max_waves - 1)
	ok.set('k0', 0)!
	assert int_of(ok, 'k${max_waves - 1}') == max_waves - 1
	mut m := chain(max_waves + 50)
	if _ := m.set('k0', 0) {
		assert false
	} else {
		assert err.msg() == 'notification wave limit exceeded'
	}
	assert int_of(m, 'k${max_waves - 1}') == max_waves - 1
	assert m.get('k${max_waves}') == none
	assert m.pending.len == 0
	assert_idle(m)
	m.set('fresh', 1)!
	assert int_of(m, 'fresh') == 1
	assert m.get('k${max_waves}') == none
}

fn test_computed_functions_are_pure() {
	r := &Recorder{}
	mut m := new_model()
	existing := m.subscribe('next', logger(r, ''))
	m.define_computed('derived', ['root'], fn [r, existing] (src &Model) Value {
		mut rec := unsafe { r }
		mut target := unsafe { src }
		target.set('forbidden', 1) or { rec.errs << err.msg() }
		target.define_computed('late', [], constant(0)) or { rec.errs << err.msg() }
		target.remove_computed('derived') or { rec.errs << err.msg() }
		target.begin_batch()
		target.end_batch() or { rec.errs << err.msg() }
		tok := target.subscribe('unexpected', fn (_ string, _ Value) {})
		if tok.id != 0 {
			rec.errs << 'unexpected token'
		}
		if target.unsubscribe(existing) {
			rec.errs << 'unexpected unsubscribe'
		}
		return src.get('root') or { Value(0) }
	})!
	m.set('root', 4)!
	assert r.errs.len == 4
	assert m.observer_count() == 1
	// Subsequent writes still flush immediately because begin_batch inside computed was ignored.
	m.set('next', 2)!
	assert r.log == ['next=2']
	// Outside a flush the evaluation guard alone must still refuse writes and mutations.
	assert m.get('derived')? == Value(4)
	assert r.errs == ['computed functions must not set forbidden',
		'cannot define computed late during dispatch', 'cannot remove computed derived during dispatch',
		'cannot end batch during computed evaluation'].repeat(2)
	assert !m.has('forbidden')
	assert !m.has('late')
	assert m.has('derived')
	assert m.observer_count() == 1
	assert_idle(m)
}

fn test_cycles_are_rejected_without_touching_existing_edges() {
	r := &Recorder{}
	mut m := new_model()
	if _ := m.define_computed('self', ['x', 'self'], constant(0)) {
		assert false
	} else {
		assert err.msg() == 'computed cycle at self'
	}
	assert !m.has('self')
	m.define_computed('a', ['b'], constant(1))!
	if _ := m.define_computed('b', ['a'], constant(2)) {
		assert false
	}
	assert 'b' !in m.computed
	assert 'b' !in m.dependencies
	m.define_computed('b', ['c'], constant(2))!
	if _ := m.define_computed('c', ['x', 'a'], constant(3)) {
		assert false
	}
	assert !m.has('c')
	m.define_computed('c', ['x'], constant(10))!
	if _ := m.define_computed('c', ['y', 'a'], constant(99)) {
		assert false
	}
	assert m.dependencies['c'] == ['x']
	assert int_of(m, 'c') == 10
	m.subscribe('a', logger(r, ''))
	m.set('x', 1)!
	assert r.log == ['a=1']
	// An acyclic redefinition replaces both the function and the edges.
	m.define_computed('c', ['y', 'y', 'z', 'y'], constant(20))!
	assert m.dependencies['c'] == ['y', 'z']
	assert int_of(m, 'c') == 20
	m.set('x', 2)!
	m.set('y', 1)!
	assert r.log == ['a=1', 'a=1']
}

fn test_define_computed_rejects_shadowing_and_set_rejects_computed() {
	mut m := new_model()
	m.set('stored', 1)!
	if _ := m.define_computed('stored', [], constant(0)) {
		assert false
	} else {
		assert err.msg() == 'computed key stored shadows a stored value'
	}
	m.begin_batch()
	m.set('queued', 1)!
	if _ := m.define_computed('queued', [], constant(0)) {
		assert false
	}
	m.end_batch()!
	m.define_computed('sum', ['stored'], constant(5))!
	if _ := m.set('sum', 1) {
		assert false
	} else {
		assert err.msg() == 'cannot set computed key sum'
	}
	assert int_of(m, 'sum') == 5
	assert int_of(m, 'queued') == 1
}

fn test_remove_computed() {
	r := &Recorder{}
	mut m := new_model()
	m.define_computed('double', ['base'], fn (m &Model) Value {
		return Value(int_of(m, 'base') * 2)
	})!
	m.subscribe('double', logger(r, ''))
	m.set('base', 2)!
	m.remove_computed('double')!
	assert !m.has('double')
	assert m.get('double') == none
	assert 'double' !in m.dependencies
	m.set('base', 3)!
	assert r.log == ['double=4']
	if _ := m.remove_computed('double') {
		assert false
	} else {
		assert err.msg() == 'unknown computed key double'
	}
	if _ := m.remove_computed('base') {
		assert false
	}
	m.set('double', 7)!
	assert r.log == ['double=4', 'double=7']
}

fn test_string_slices_never_alias_model_state() {
	r := &Recorder{}
	mut m := new_model()
	mut items := ['a', 'b']
	m.set('list', items)!
	items[0] = 'mutated'
	assert m.get('list')? == Value(['a', 'b'])
	mut got := m.get('list')?
	if mut got is []string {
		got[1] = 'changed'
	}
	assert m.get('list')? == Value(['a', 'b'])
	m.begin_batch()
	mut queued := ['q']
	m.set('list', queued)!
	queued[0] = 'mutated'
	assert m.get('list')? == Value(['q'])
	m.end_batch()!
	m.subscribe('list', fn (_ string, val Value) {
		mut own := val
		if mut own is []string {
			own[0] = 'observer'
		}
	})
	m.subscribe('list', logger(r, ''))
	m.set('list', ['x', 'y'])!
	assert r.log == ['list=x,y']
	assert m.get('list')? == Value(['x', 'y'])
}

fn test_wave_cache_hands_out_copies() {
	r := &Recorder{}
	mut m := new_model()
	m.define_computed('shout', ['names'], fn (m &Model) Value {
		v := m.get('names') or { return Value([]string{}) }
		return Value((v as []string).map(it.to_upper()))
	})!
	m.define_computed('left', ['shout'], fn (m &Model) Value {
		mut v := m.get('shout') or { return Value(0) }
		if mut v is []string {
			v[0] = 'tampered'
		}
		return Value(1)
	})!
	m.define_computed('right', ['shout'], fn (m &Model) Value {
		v := m.get('shout') or { return Value('') }
		return Value((v as []string)[0])
	})!
	m.subscribe('right', logger(r, ''))
	m.set('names', ['ann'])!
	assert r.log == ['right=ANN']
}

fn test_values_compare_by_variant_and_nan_deduplicates() {
	r := &Recorder{}
	mut m := new_model()
	m.subscribe('x', logger(r, ''))
	m.set('x', math.nan())!
	m.set('x', math.nan())!
	assert r.log.len == 1
	m.begin_batch()
	m.set('x', 2.0)!
	m.set('x', math.nan())!
	m.end_batch()!
	assert r.log.len == 1
	m.set('x', 1.5)!
	m.set('x', 1.5)!
	assert r.log.len == 2
	m.set('x', i64(1))!
	m.set('x', 1)!
	m.set('x', 1)!
	m.set('x', true)!
	m.set('x', 'true')!
	assert r.log.len == 6
	assert values_equal(Value(math.nan()), Value(math.nan()))
	assert !values_equal(Value(math.nan()), Value(1.0))
	assert !values_equal(Value(1.0), Value(1))
	assert values_equal(Value(['a']), Value(['a']))
	assert !values_equal(Value(['a']), Value(['a', 'b']))
}

fn test_observers_snapshot_each_wave() {
	r := &Recorder{}
	mut m := new_model()
	m.subscribe('a', fn [mut m, r] (_ string, _ Value) {
		mut rec := unsafe { r }
		rec.log << 'removed=${m.unsubscribe(rec.token)}'
		if !rec.done {
			rec.done = true
			m.subscribe('a', logger(r, 'late:'))
			m.subscribe('b', logger(r, 'late:'))
		}
		m.set('b', 3) or { panic(err) }
	})
	mut rec := unsafe { r }
	rec.token = m.subscribe('a', logger(r, 'disposed:'))
	m.subscribe('b', logger(r, ''))
	assert m.observer_count() == 3
	m.set('a', 1)!
	assert r.log == ['removed=true', 'b=3', 'late:b=3']
	assert m.observer_count() == 4
	m.set('a', 2)!
	assert r.log == ['removed=true', 'b=3', 'late:b=3', 'removed=false', 'late:a=2']
}

fn test_observer_changes_on_later_keys_wait_for_the_next_wave() {
	r := &Recorder{}
	mut m := new_model()
	m.subscribe('a', fn [mut m, r] (_ string, _ Value) {
		mut rec := unsafe { r }
		assert m.unsubscribe(rec.token)
		m.subscribe('b', logger(r, 'late:'))
	})
	mut rec := unsafe { r }
	rec.token = m.subscribe('b', logger(r, 'removed:'))
	m.subscribe('b', logger(r, ''))
	m.begin_batch()
	m.set('a', 1)!
	m.set('b', 1)!
	m.end_batch()!
	assert r.log == ['b=1']
	m.set('b', 2)!
	assert r.log == ['b=1', 'b=2', 'late:b=2']
}

fn test_tokens_belong_to_their_model() {
	noop := fn (_ string, _ Value) {}
	mut a := new_model()
	mut b := new_model()
	ta := a.subscribe('x', noop)
	tb := b.subscribe('x', noop)
	assert ta.id == tb.id
	assert !b.unsubscribe(ta)
	assert b.observer_count() == 1
	assert b.keyed['x'] == [tb.id]
	assert a.unsubscribe(ta)
	assert !a.unsubscribe(ta)
	assert a.observer_count() == 0
	assert 'x' !in a.keyed
	assert !b.unsubscribe(SubscriptionToken{})
	t2 := b.subscribe('x', noop)
	t3 := b.subscribe('x', noop)
	assert b.unsubscribe(t2)
	assert b.keyed['x'] == [tb.id, t3.id]
	assert b.unsubscribe(tb)
	assert b.unsubscribe(t3)
	assert b.keyed.len == 0
	a.set('x', 1)!
	assert b.get('x') == none
	a.next_token = u64(-2)
	last := a.subscribe('x', noop)
	assert last.id == u64(-1)
	assert a.unsubscribe(last)
}

fn test_has_and_feedback_free_same_value_writes() {
	r := &Recorder{}
	mut m := new_model()
	assert !m.has('x')
	assert m.get('x') == none
	m.define_computed('c', ['x'], constant(1))!
	assert m.has('c')
	m.begin_batch()
	m.set('x', 1)!
	assert m.has('x')
	m.end_batch()!
	m.subscribe('x', fn [mut m, r] (_ string, val Value) {
		mut rec := unsafe { r }
		m.set('y', 1) or { panic(err) }
		rec.log << 'y=${m.has('y')} x=${m.has('x')}'
		// Writing back the delivered value is a no-op, not feedback.
		m.set('x', val) or { rec.errs << err.msg() }
	})
	m.set('x', 2)!
	assert r.log == ['y=false x=true']
	assert r.errs.len == 0
	assert m.has('y')
}

fn cyclic_reader(other string, step int) ComputedFn {
	return fn [other, step] (m &Model) Value {
		v := m.get(other) or { return Value(-step) }
		return Value((v as int) + step)
	}
}

fn test_cycle_truncated_values_are_never_cached() {
	r := &Recorder{}
	mut m := new_model()
	// Undeclared mutual reads: each result depends on which key was asked first,
	// and must not disable wave memoization for an unrelated diamond later in the wave.
	m.define_computed('p', ['root'], cyclic_reader('q', 1))!
	m.define_computed('q', ['root'], cyclic_reader('p', 10))!
	m.define_computed('ra', ['root'], fn [r] (src &Model) Value {
		unsafe {
			r.calls['ra']++
		}
		return Value(int_of(src, 'root') + 1)
	})!
	m.define_computed('rb', ['root'], fn [r] (src &Model) Value {
		unsafe {
			r.calls['rb']++
		}
		return Value(int_of(src, 'root') + 2)
	})!
	m.define_computed('rc', ['ra', 'rb'], fn (src &Model) Value {
		return Value(int_of(src, 'ra') + int_of(src, 'rb'))
	})!
	// Reading a cyclic key then an already-cached key must still reuse ra's wave cache.
	m.define_computed('after_cycle', ['p', 'ra'], fn (src &Model) Value {
		p_val := int_of(src, 'p')
		ra_val := int_of(src, 'ra')
		return Value(p_val + ra_val)
	})!
	// A dynamic cycle inside an observer read must still allow an uncached acyclic
	// diamond entered after the cycle hit to cache its shared dependency once per wave.
	m.define_computed('shared', [], fn [r] (_ &Model) Value {
		unsafe {
			r.calls['shared']++
		}
		return Value(5)
	})!
	for key in ['sleft', 'sright'] {
		m.define_computed(key, ['shared'], fn (src &Model) Value {
			return Value(int_of(src, 'shared'))
		})!
	}
	m.define_computed('ssum', ['sleft', 'sright'], fn (src &Model) Value {
		return Value(int_of(src, 'sleft') + int_of(src, 'sright'))
	})!
	m.define_computed('walk', ['ssum'], fn [r] (src &Model) Value {
		unsafe {
			r.calls['walk']++
		}
		if src.get('walk') == none {
			return Value(int_of(src, 'ssum'))
		}
		return Value(-1)
	})!
	m.subscribe('p', logger(r, ''))
	m.subscribe('q', logger(r, ''))
	m.subscribe('rc', fn [m, r] (key string, val Value) {
		mut rec := unsafe { r }
		rec.log << '${key}=${show(val)}'
		// First read enters cyclic walk then uncached diamond ssum -> sleft/sright -> shared;
		// second read re-runs walk (tainted) but reuses cached ssum/shared.
		rec.log << 'walk=${int_of(m, 'walk')}/${int_of(m, 'walk')}'
	})
	m.subscribe('after_cycle', logger(r, ''))
	m.set('root', 1)!
	assert r.log == ['p=-9', 'q=9', 'after_cycle=-7', 'rc=5', 'walk=10/10']
	assert r.calls['ra'] == 1 && r.calls['rb'] == 1
	assert r.calls['shared'] == 1
	assert r.calls['walk'] == 2
	assert int_of(m, 'q') == 9
	assert_idle(m)
}

fn test_observer_explicit_batch_and_unnotified_key_writes() {
	r := &Recorder{}
	mut m := new_model()
	m.subscribe('a', fn [mut m, r] (_ string, _ Value) {
		mut rec := unsafe { r }
		// An explicit batch opened inside an observer exposes its pending writes immediately.
		m.begin_batch()
		m.set('queued', 2) or { rec.errs << err.msg() }
		rec.log << 'batch=${m.has('queued')}/${int_of(m, 'queued')}'
		// Key z has not yet notified in this wave, so writing it queues cleanly for the next wave.
		m.set('z', 2) or { rec.errs << err.msg() }
		m.end_batch() or { rec.errs << err.msg() }
	})
	m.subscribe('z', fn [mut m, r] (key string, val Value) {
		mut rec := unsafe { r }
		rec.log << '${key}=${show(val)}'
		// Echoing back the delivered value stays a no-op even when wave 2 has a queued write,
		// while a differing write is still rejected as reentrant feedback.
		m.set(key, val) or { rec.errs << err.msg() }
		m.set(key, 99) or { rec.errs << err.msg() }
	})
	m.subscribe('queued', logger(r, ''))
	m.begin_batch()
	m.set('a', 1)!
	m.set('z', 1)!
	m.end_batch()!
	assert r.errs == ['reentrant feedback for z', 'reentrant feedback for z']
	assert r.log == ['batch=true/2', 'z=1', 'queued=2', 'z=2']
	assert int_of(m, 'z') == 2
	assert_idle(m)
}
