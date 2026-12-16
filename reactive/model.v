module reactive

import math

// Value is a value stored in a Model or produced by a computed key.
pub type Value = bool | f64 | i64 | int | string | []string

// ComputedFn derives a value from other keys. It must only read the model.
pub type ComputedFn = fn (m &Model) Value

// ObserverFn receives a key that changed, or whose dependencies changed, and its current value.
pub type ObserverFn = fn (key string, val Value)

// SubscriptionToken identifies one observer registration on one model.
pub struct SubscriptionToken {
	id    u64
	owner voidptr
}

struct Observer {
	key string
	cb  ObserverFn @[required]
}

const max_waves = 1024

// Model is a reactive key-value graph with computed keys and observers.
@[heap]
pub struct Model {
mut:
	values       map[string]Value
	computed     map[string]ComputedFn
	dependencies map[string][]string
	observers    map[u64]Observer
	keyed        map[string][]u64 // observer ids per key, in registration order
	next_token   u64
	batch_depth  int
	notifying    bool
	pending      map[string]Value
	dispatched   map[string]bool
	evaluating   []string
	cycle_hits   []bool
	capturing    bool
	wave_cache   map[string]Value
}

// new_model returns an empty model.
pub fn new_model() &Model {
	return &Model{}
}

// values_equal compares two values by variant and content; NaN equals NaN.
fn values_equal(a Value, b Value) bool {
	if a is f64 && b is f64 {
		return a == b || (math.is_nan(a) && math.is_nan(b))
	}
	return a == b
}

// clone_value copies slice storage so callers never share it with the model.
fn clone_value(v Value) Value {
	if v is []string {
		return Value(v.clone())
	}
	return v
}

// set stores a value and notifies observers of it and of dependent computed
// keys, unless a batch is open. Writing an unchanged value is a no-op.
pub fn (mut m Model) set(key string, val Value) ! {
	if m.evaluating.len > 0 {
		return error('computed functions must not set ${key}')
	}
	if key in m.computed {
		return error('cannot set computed key ${key}')
	}
	// Rejected before mutation, so an observer cannot spin on its own key;
	// writing back the delivered value stays a no-op without clobbering queued waves.
	if m.notifying && key in m.dispatched {
		if old := m.values[key] {
			if values_equal(old, val) {
				return
			}
		}
		return error('reentrant feedback for ${key}')
	}
	if key !in m.pending {
		if old := m.values[key] {
			if values_equal(old, val) {
				return
			}
		}
	}
	m.pending[key] = clone_value(val)
	if !m.notifying && m.batch_depth == 0 {
		m.flush()!
	}
}

// get returns the value of a key: a write pending in an open batch, a stored
// value, or the result of its computed function. It returns none for unknown
// keys and for computed keys reached again while they are being evaluated.
pub fn (m &Model) get(key string) ?Value {
	if !m.notifying || m.batch_depth > 0 {
		if val := m.pending[key] {
			return clone_value(val)
		}
	}
	if val := m.values[key] {
		return clone_value(val)
	}
	compute := m.computed[key] or { return none }
	mut model := unsafe { m }
	if key in m.evaluating {
		// A truncated cycle depends on the call stack and must never be reused.
		model.cycle_hits[model.cycle_hits.len - 1] = true
		return none
	}
	if m.capturing && m.batch_depth == 0 {
		if val := m.wave_cache[key] {
			return clone_value(val)
		}
	}
	model.evaluating << key
	model.cycle_hits << false
	val := compute(m)
	model.evaluating.delete_last()
	tainted := model.cycle_hits.pop()
	if tainted && model.cycle_hits.len > 0 {
		model.cycle_hits[model.cycle_hits.len - 1] = true
	}
	if m.capturing && m.batch_depth == 0 && !tainted {
		model.wave_cache[key] = clone_value(val)
	}
	return clone_value(val)
}

// has reports whether a key is pending in an open batch, stored, or computed.
pub fn (m &Model) has(key string) bool {
	return ((!m.notifying || m.batch_depth > 0) && key in m.pending) || key in m.values
		|| key in m.computed
}

// define_computed registers or replaces a computed key; duplicate deps are
// ignored, and a cyclic change is rejected leaving the old definition intact.
pub fn (mut m Model) define_computed(key string, deps []string, compute ComputedFn) ! {
	if m.notifying || m.evaluating.len > 0 {
		return error('cannot define computed ${key} during dispatch')
	}
	if key in m.values || key in m.pending {
		return error('computed key ${key} shadows a stored value')
	}
	mut unique := []string{cap: deps.len}
	for dep in deps {
		if dep !in unique {
			unique << dep
		}
	}
	if m.reaches(unique, key) {
		return error('computed cycle at ${key}')
	}
	m.computed[key] = compute
	m.dependencies[key] = unique
}

// remove_computed deletes a computed key and its dependency edges.
pub fn (mut m Model) remove_computed(key string) ! {
	if m.notifying || m.evaluating.len > 0 {
		return error('cannot remove computed ${key} during dispatch')
	}
	if key !in m.computed {
		return error('unknown computed key ${key}')
	}
	m.computed.delete(key)
	m.dependencies.delete(key)
}

// begin_batch defers notifications until the matching end_batch. Batches nest.
// Ignored while a computed function is evaluating so callbacks remain read-only.
pub fn (mut m Model) begin_batch() {
	if m.evaluating.len > 0 {
		return
	}
	m.batch_depth++
}

// end_batch closes a batch; closing the outermost one notifies all net changes.
pub fn (mut m Model) end_batch() ! {
	if m.evaluating.len > 0 {
		return error('cannot end batch during computed evaluation')
	}
	if m.batch_depth == 0 {
		return error('unbalanced end_batch')
	}
	m.batch_depth--
	if m.batch_depth == 0 && !m.notifying {
		m.flush()!
	}
}

// subscribe registers an observer for a key and returns its token.
// Ignored while a computed function is evaluating (returns a zero token).
pub fn (mut m Model) subscribe(key string, cb ObserverFn) SubscriptionToken {
	if m.evaluating.len > 0 {
		return SubscriptionToken{}
	}
	if m.next_token == u64(-1) {
		panic('reactive: subscription identity exhausted')
	}
	m.next_token++
	m.observers[m.next_token] = Observer{
		key: key
		cb:  cb
	}
	m.keyed[key] << m.next_token
	return SubscriptionToken{
		id:    m.next_token
		owner: voidptr(m)
	}
}

// unsubscribe removes a token's observer; it is false for foreign, stale, or
// computed-evaluation calls.
pub fn (mut m Model) unsubscribe(token SubscriptionToken) bool {
	if m.evaluating.len > 0 {
		return false
	}
	// Compared as addresses: identity, never structural equality of models.
	if token.owner != voidptr(m) {
		return false
	}
	obs := m.observers[token.id] or { return false }
	m.observers.delete(token.id)
	rest := m.keyed[obs.key].filter(it != token.id)
	if rest.len == 0 {
		m.keyed.delete(obs.key)
	} else {
		m.keyed[obs.key] = rest
	}
	return true
}

// observer_count returns the number of registered observers.
pub fn (m &Model) observer_count() int {
	return m.observers.len
}

// reaches reports whether any start key is target or depends on it transitively.
fn (m &Model) reaches(starts []string, target string) bool {
	mut seen := map[string]bool{}
	mut stack := starts.clone()
	for stack.len > 0 {
		key := stack.pop()
		if key == target {
			return true
		}
		if key in seen {
			continue
		}
		seen[key] = true
		stack << m.dependencies[key]
	}
	return false
}

// affected_order lists roots and their dependents topologically, lexical per level.
fn (m &Model) affected_order(roots []string) []string {
	mut users := map[string][]string{}
	for key, deps in m.dependencies {
		for dep in deps {
			users[dep] << key
		}
	}
	mut affected := map[string]bool{}
	mut queue := roots.clone()
	for key in roots {
		affected[key] = true
	}
	for i := 0; i < queue.len; i++ {
		for user in users[queue[i]] {
			if user !in affected {
				affected[user] = true
				queue << user
			}
		}
	}
	mut degree := map[string]int{}
	mut ready := []string{}
	for key in queue {
		for dep in m.dependencies[key] {
			if dep in affected {
				degree[key]++
			}
		}
		if degree[key] == 0 {
			ready << key
		}
	}
	mut order := []string{cap: queue.len}
	for ready.len > 0 {
		ready.sort()
		mut next := []string{}
		for key in ready {
			order << key
			for user in users[key] {
				degree[user]--
				if degree[user] == 0 {
					next << user
				}
			}
		}
		ready = next.clone()
	}
	return order
}

// flush applies pending writes in waves. Each wave evaluates every changed
// key once, then calls the observers registered when the wave started.
fn (mut m Model) flush() ! {
	m.notifying = true
	m.dispatched.clear()
	defer {
		m.notifying = false
		m.dispatched.clear()
		m.capturing = false
		m.cycle_hits.clear()
		m.wave_cache.clear()
	}
	mut waves := 0
	for m.pending.len > 0 && m.batch_depth == 0 {
		mut roots := []string{}
		for key, val in m.pending {
			if old := m.values[key] {
				if values_equal(old, val) {
					continue
				}
			}
			roots << key
		}
		if roots.len == 0 {
			m.pending.clear()
			continue
		}
		waves++
		if waves > max_waves {
			m.pending.clear()
			return error('notification wave limit exceeded')
		}
		for key in roots {
			if val := m.pending[key] {
				m.values[key] = val
			}
		}
		m.pending.clear()
		changed := m.affected_order(roots)
		// Observers added during this wave wait for the next one.
		mut subs := map[string][]u64{}
		for key in changed {
			subs[key] = m.keyed[key].clone()
		}
		// Values are fixed before any observer runs; diamonds and observer reads evaluate once.
		mut vals := map[string]Value{}
		m.capturing = true
		m.wave_cache.clear()
		for key in changed {
			if val := m.get(key) {
				vals[key] = val
			}
		}
		for key in changed {
			m.dispatched[key] = true
			val := vals[key] or { continue }
			for id in subs[key] {
				// Observers removed earlier in this wave no longer fire.
				obs := m.observers[id] or { continue }
				obs.cb(key, clone_value(val))
			}
		}
		m.capturing = false
		m.wave_cache.clear()
	}
}
