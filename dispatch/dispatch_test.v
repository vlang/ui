module dispatch

import x.json2

const not_constructed = 'dispatch: construct the router with new_router'
const unknown_control = 'dispatch: invoke returned an unknown control'
const busy = 'dispatch: cannot modify router during dispatch'
const nil_invoke = 'dispatch: invoke callback is nil'

type Invoke = fn (Step) HandlerOutcome

// Script answers invoke by listener id and keeps the steps it was given.
@[heap]
struct Script {
mut:
	answers map[u64]HandlerOutcome
	seen    []Step
}

fn (mut s Script) answer(step Step) HandlerOutcome {
	s.seen << step
	return s.answers[step.listener_id]
}

fn (mut s Script) control(id u64, control Control) {
	s.answers[id] = HandlerOutcome{ control: control }
}

fn go_on(_ Step) HandlerOutcome {
	return HandlerOutcome{}
}

fn add_node_error(mut r Router, node_id string, parent_id string) string {
	r.add_node(node_id, parent_id) or { return err.msg() }
	return ''
}

fn remove_node_error(mut r Router, node_id string) string {
	r.remove_node(node_id) or { return err.msg() }
	return ''
}

fn add_listener_error(mut r Router, node_id string, event_type string) string {
	r.add_listener(node_id, event_type, ListenerOptions{}) or { return err.msg() }
	return ''
}

fn remove_listener_error(mut r Router, id u64) string {
	r.remove_listener(id) or { return err.msg() }
	return ''
}

fn path_error(r Router, target_id string) string {
	r.path_to(target_id) or { return err.msg() }
	return ''
}

fn dispatch_error(mut r Router, event Event) string {
	return invoke_error(mut r, event, go_on)
}

fn invoke_error(mut r Router, event Event, invoke fn (Step) HandlerOutcome) string {
	r.dispatch(event, invoke) or { return err.msg() }
	return ''
}

// contents is everything a router holds, as text that shares no storage with it.
fn contents(r Router) string {
	mut parts := []string{}
	for node in r.nodes {
		parts << '${node.id}<${node.parent_id}@${node.depth}'
	}
	for l in r.listeners {
		parts << '${l.id}:${l.node_id}:${l.event_type}:${l.capture}:${l.passive}:${l.once}'
	}
	parts << 'next ${r.next_id} ${r.active}'
	return parts.join(' ')
}

// calls lists the listeners that ran, such as 'a1:capture c3:at_target'.
fn calls(report DispatchReport) string {
	mut parts := []string{}
	for record in report.trace {
		parts << '${record.step.node_id}${record.step.listener_id}:${record.step.phase}'
	}
	return parts.join(' ')
}

fn ids(listeners []ListenerInfo) []u64 {
	return listeners.map(it.id)
}

// chain returns the nodes a, b and c, each below the one before, and d beside b.
fn chain() !Router {
	mut r := new_router()
	r.add_node('a', '')!
	r.add_node('b', 'a')!
	r.add_node('c', 'b')!
	r.add_node('d', 'a')!
	return r
}

// full gives a, b and c of chain two listeners for 'tap' each: 1, 3 and 5 for the way up, and 2, 4
// and 6 with capture.
fn full() !Router {
	mut r := chain()!
	for node_id in ['a', 'b', 'c'] {
		r.add_listener(node_id, 'tap', ListenerOptions{})!
		r.add_listener(node_id, 'tap', ListenerOptions{ capture: true })!
	}
	return r
}

fn tap(target string) Event {
	return Event{ event_type: 'tap', target: target }
}

fn test_readme_example() {
	mut r := new_router()
	r.add_node('window', '')!
	r.add_node('row', 'window')!
	pick := r.add_listener('row', 'click', ListenerOptions{})!
	r.add_listener('window', 'click', ListenerOptions{})!
	click := Event{ event_type: 'click', target: 'row' }
	report := r.dispatch(click, fn (_ Step) HandlerOutcome {
		return HandlerOutcome{ control: .stop_propagation, prevent_default: true }
	})!
	assert report.trace.len == 1
	assert report.stopped_by == pick && report.default_prevented
}

fn test_new_router() {
	mut r := new_router()
	assert r.node_count() == 0 && r.listener_count() == 0
	assert !r.has_node('a') && r.listeners_for('a').len == 0
	removed := r.remove_listener(1)!
	assert !removed
	path := path_error(r, 'a')
	sending := dispatch_error(mut r, tap('a'))
	assert path == 'dispatch: target is not in the tree' && sending == path
}

fn test_down_at_the_target_and_back_up() {
	mut r := full()!
	mut script := &Script{}
	invoke := fn [mut script] (step Step) HandlerOutcome {
		return script.answer(step)
	}
	report := r.dispatch(tap('c'), invoke)!
	// At the target both run in the order they were added, the one without capture first.
	assert calls(report) == 'a2:capture b4:capture c5:at_target c6:at_target b3:bubble a1:bubble'
	assert report.path == ['a', 'b', 'c']
	assert !report.default_prevented && report.prevented_by == 0 && report.stopped_by == 0
	assert script.seen == report.trace.map(it.step)
	for record in report.trace {
		assert record.outcome.control == .propagate && !record.outcome.prevent_default
		assert !record.prevent_default_ignored
	}
	assert r.listener_count() == 6

	middle := r.dispatch(tap('b'), go_on)!
	assert calls(middle) == 'a2:capture b3:at_target b4:at_target a1:bubble'
	root := r.dispatch(tap('a'), go_on)!
	assert calls(root) == 'a1:at_target a2:at_target' && root.path == ['a']
	beside := r.dispatch(tap('d'), go_on)!
	assert calls(beside) == 'a2:capture a1:bubble' && beside.path == ['a', 'd']
}

fn test_a_step_carries_the_listener_and_the_event() {
	mut r := chain()!
	r.add_listener('a', 'key', ListenerOptions{ capture: true, passive: true })!
	r.add_listener('c', 'key', ListenerOptions{ once: true })!
	mut script := &Script{}
	invoke := fn [mut script] (step Step) HandlerOutcome {
		return script.answer(step)
	}
	r.dispatch(Event{ event_type: 'key', target: 'c', payload: 'Enter\n' }, invoke)!
	on_the_way := Step{
		listener_id: 1
		node_id:     'a'
		event_type:  'key'
		target:      'c'
		phase:       .capture
		capture:     true
		passive:     true
		payload:     'Enter\n'
	}
	at_the_target := Step{
		listener_id: 2
		node_id:     'c'
		event_type:  'key'
		target:      'c'
		phase:       .at_target
		once:        true
		payload:     'Enter\n'
	}
	assert script.seen == [on_the_way, at_the_target]
}

fn test_an_event_that_does_not_bubble() {
	mut r := full()!
	report := r.dispatch(Event{ event_type: 'tap', target: 'c', bubbles: false }, go_on)!
	assert calls(report) == 'a2:capture b4:capture c5:at_target c6:at_target'
	assert report.stopped_by == 0
}

fn test_only_listeners_for_the_type_run() {
	mut r := full()!
	r.add_listener('b', 'Tap', ListenerOptions{})!
	r.add_listener('b', 'tap2', ListenerOptions{})!
	r.add_listener('d', 'tap', ListenerOptions{})!
	report := r.dispatch(tap('b'), go_on)!
	assert calls(report) == 'a2:capture b3:at_target b4:at_target a1:bubble'
	other := r.dispatch(Event{ event_type: 'ta', target: 'b' }, go_on)!
	assert other.trace.len == 0 && other.path == ['a', 'b']
}

fn test_stop_propagation_finishes_the_node() {
	wants := [
		'a2:capture',
		'a2:capture b4:capture',
		'a2:capture b4:capture c5:at_target c6:at_target',
		'a2:capture b4:capture c5:at_target c6:at_target',
		'a2:capture b4:capture c5:at_target c6:at_target b3:bubble',
		'a2:capture b4:capture c5:at_target c6:at_target b3:bubble a1:bubble',
	]
	for i, id in [u64(2), 4, 5, 6, 3, 1] {
		mut r := full()!
		mut script := &Script{}
		script.control(id, .stop_propagation)
		report := r.dispatch(tap('c'), fn [mut script] (step Step) HandlerOutcome {
			return script.answer(step)
		})!
		assert calls(report) == wants[i] && report.stopped_by == id
		assert script.seen.len == report.trace.len
	}
}

fn test_stop_immediate_ends_at_once() {
	mut r := chain()!
	for node_id in ['a', 'b'] {
		for capture in [true, true, false, false] {
			r.add_listener(node_id, 'tap', ListenerOptions{ capture: capture })!
		}
	}
	wants := [
		'a1:capture',
		'a1:capture a2:capture',
		'a1:capture a2:capture b5:at_target',
		'a1:capture a2:capture b5:at_target b6:at_target b7:at_target b8:at_target a3:bubble',
	]
	for i, id in [u64(1), 2, 5, 3] {
		mut script := &Script{}
		script.control(id, .stop_immediate)
		report := r.dispatch(tap('b'), fn [mut script] (step Step) HandlerOutcome {
			return script.answer(step)
		})!
		assert calls(report) == wants[i] && report.stopped_by == id
		assert script.seen.len == report.trace.len
	}
}

// A later answer on the same node cannot undo a stop, but it can end the node early.
fn test_a_stop_lasts() {
	mut r := chain()!
	for _ in 0 .. 3 {
		r.add_listener('b', 'tap', ListenerOptions{})!
	}
	r.add_listener('a', 'tap', ListenerOptions{})!
	mut script := &Script{}
	invoke := fn [mut script] (step Step) HandlerOutcome {
		return script.answer(step)
	}
	script.control(1, .stop_propagation)
	finished := r.dispatch(tap('c'), invoke)!
	assert calls(finished) == 'b1:bubble b2:bubble b3:bubble' && finished.stopped_by == 1
	script.control(2, .stop_immediate)
	cut := r.dispatch(tap('c'), invoke)!
	assert calls(cut) == 'b1:bubble b2:bubble' && cut.stopped_by == 1
}

// With nothing at the target, the same node comes twice in a row, once on each way.
fn test_a_stop_on_the_way_down_also_ends_the_way_up() {
	mut r := chain()!
	r.add_listener('b', 'tap', ListenerOptions{ capture: true })!
	r.add_listener('b', 'tap', ListenerOptions{ capture: true })!
	r.add_listener('b', 'tap', ListenerOptions{})!
	mut script := &Script{}
	invoke := fn [mut script] (step Step) HandlerOutcome {
		return script.answer(step)
	}
	free := r.dispatch(tap('c'), invoke)!
	assert calls(free) == 'b1:capture b2:capture b3:bubble'
	script.control(1, .stop_propagation)
	stopped := r.dispatch(tap('c'), invoke)!
	assert calls(stopped) == 'b1:capture b2:capture' && stopped.stopped_by == 1
}

// Every mix of cancelable, passive and prevent_default for two listeners and a third that looks.
fn test_prevent_default() {
	for bits in 0 .. 32 {
		cancelable := bits & 1 != 0
		passive := [bits & 2 != 0, bits & 4 != 0]
		asks := [bits & 8 != 0, bits & 16 != 0]
		mut r := chain()!
		r.add_listener('a', 'tap', ListenerOptions{ capture: true, passive: passive[0] })!
		r.add_listener('b', 'tap', ListenerOptions{ passive: passive[1] })!
		r.add_listener('a', 'tap', ListenerOptions{})!
		mut script := &Script{}
		script.answers[u64(1)] = HandlerOutcome{ prevent_default: asks[0] }
		script.answers[u64(2)] = HandlerOutcome{ prevent_default: asks[1] }
		event := Event{ event_type: 'tap', target: 'b', cancelable: cancelable }
		report := r.dispatch(event, fn [mut script] (step Step) HandlerOutcome {
			return script.answer(step)
		})!
		first := cancelable && asks[0] && !passive[0]
		second := cancelable && asks[1] && !passive[1]
		by := if first {
			u64(1)
		} else if second {
			u64(2)
		} else {
			u64(0)
		}
		assert script.seen.map(it.default_prevented) == [false, first, first || second]
		assert report.default_prevented == (first || second) && report.prevented_by == by
		ignored := [asks[0] && !first, asks[1] && !second, false]
		assert report.trace.map(it.prevent_default_ignored) == ignored
		assert report.trace.map(it.outcome.prevent_default) == [asks[0], asks[1], false]
		assert report.stopped_by == 0
	}
}

fn test_once_goes_only_after_it_ran() {
	mut base := chain()!
	for node_id in ['a', 'b', 'c'] {
		base.add_listener(node_id, 'tap', ListenerOptions{ once: true })!
		base.add_listener(node_id, 'tap', ListenerOptions{})!
	}
	mut script := &Script{}
	invoke := fn [mut script] (step Step) HandlerOutcome {
		return script.answer(step)
	}
	mut all := base
	first := all.dispatch(tap('c'), invoke)!
	assert calls(first) == 'c5:at_target c6:at_target b3:bubble b4:bubble a1:bubble a2:bubble'
	assert ids(all.listeners) == [u64(2), 4, 6]
	second := all.dispatch(tap('c'), invoke)!
	assert calls(second) == 'c6:at_target b4:bubble a2:bubble'

	script.control(4, .stop_propagation)
	mut stopped := base
	stopped.dispatch(tap('c'), invoke)!
	assert ids(stopped.listeners) == [u64(1), 2, 4, 6]

	// The listener that stops the event ran, so it goes too.
	script.control(5, .stop_immediate)
	mut cut := base
	cut.dispatch(tap('c'), invoke)!
	assert ids(cut.listeners) == [u64(1), 2, 3, 4, 6]

	mut other := base
	other.dispatch(Event{ event_type: 'key', target: 'c' }, invoke)!
	other.dispatch(Event{ event_type: 'tap', target: 'd', bubbles: false }, invoke)!
	assert contents(other) == contents(base)
}

// An unsafe cast can give an enum a number without a name, here one past the last and two far off.
fn test_an_unknown_control_changes_nothing() {
	for number in [3, 42, -1] {
		mut r := chain()!
		r.add_listener('a', 'tap', ListenerOptions{ capture: true, once: true })!
		r.add_listener('b', 'tap', ListenerOptions{ once: true })!
		r.add_listener('b', 'tap', ListenerOptions{})!
		before := contents(r)
		mut script := &Script{}
		invoke := fn [mut script] (step Step) HandlerOutcome {
			return script.answer(step)
		}
		script.control(2, unsafe { Control(number) })
		message := invoke_error(mut r, tap('b'), invoke)
		assert message == unknown_control && script.seen.len == 2
		assert contents(r) == before

		script.control(2, .propagate)
		report := r.dispatch(tap('b'), invoke)!
		assert calls(report) == 'a1:capture b2:at_target b3:at_target'
		assert ids(r.listeners) == [u64(3)]
	}
}

// A missing map entry is a nil function, without any unsafe code.
fn test_a_nil_invoke_changes_nothing() {
	handlers := map[string]Invoke{}
	invoke := handlers['missing']
	mut r := chain()!
	r.add_listener('a', 'tap', ListenerOptions{ once: true })!
	before := contents(r)
	// No listener is reached here, so without the check this is a wrong answer and not a crash.
	unheard := invoke_error(mut r, Event{ event_type: 'key', target: 'a' }, invoke)
	assert unheard == nil_invoke && contents(r) == before
	heard := invoke_error(mut r, tap('a'), invoke)
	assert heard == nil_invoke && contents(r) == before

	report := r.dispatch(tap('a'), go_on)!
	assert calls(report) == 'a1:at_target' && r.listener_count() == 0
}

// App is shared with its closure. A Router captured by itself would be a copy.
@[heap]
struct App {
mut:
	router  Router
	copy    Router
	refused []string
	read    []string
}

// meddle tries every call that would change the router, then every one that only reads it.
fn (mut a App) meddle() {
	a.refused << add_node_error(mut a.router, 'e', 'a')
	a.refused << remove_node_error(mut a.router, 'b')
	a.refused << add_listener_error(mut a.router, 'a', 'tap')
	a.refused << remove_listener_error(mut a.router, 1)
	a.refused << dispatch_error(mut a.router, tap('c'))
	path := a.router.path_to('c') or { [err.msg()] }
	counts := '${a.router.node_count()} ${a.router.listener_count()}'
	a.read << '${path.join(' ')} ${counts} ${a.router.has_node('e')} ${ids(a.router.listeners_for('b'))}'
	a.copy = a.router
}

fn test_invoke_cannot_change_its_router() {
	number := 42
	controls := [Control.propagate, .stop_immediate, unsafe { Control(number) }]
	for i, ran in [6, 1, 1] {
		mut app := &App{ router: full()! }
		before := contents(app.router)
		outcome := HandlerOutcome{ control: controls[i] }
		message := invoke_error(mut app.router, tap('c'), fn [mut app, outcome] (_ Step) HandlerOutcome {
			app.meddle()
			return outcome
		})
		assert message == if i == 2 { unknown_control } else { '' }
		assert app.refused == []string{len: 5 * ran, init: busy}
		assert app.read == []string{len: ran, init: 'a b c 4 6 false [3, 4]'}
		assert contents(app.router) == before

		// All five work again, after an error too.
		app.router.add_node('e', 'c')!
		id := app.router.add_listener('e', 'tap', ListenerOptions{})!
		report := app.router.dispatch(tap('e'), go_on)!
		dropped := app.router.remove_listener(id)!
		removed := app.router.remove_node('e')!
		assert id == 7 && report.trace.len == 7 && dropped && removed == 1

		// The mark goes with a copy made inside invoke, and nothing clears it there.
		copied := add_node_error(mut app.copy, 'e', 'c')
		assert copied == busy && app.copy.node_count() == 4
	}
}

// Ids start at 1 in every router, so the once listener that ran and one in the replacement share 1.
fn test_invoke_may_assign_another_router() {
	mut old := new_router()
	old.add_node('old', '')!
	old.add_listener('old', 'tap', ListenerOptions{ once: true })!
	old.add_listener('old', 'tap', ListenerOptions{})!
	mut replacement := new_router()
	replacement.add_node('new', '')!
	replacement.add_listener('new', 'tap', ListenerOptions{})!
	number := 42
	// The last one is a copy of the running router made before dispatch.
	for next in [replacement, old] {
		for control in [Control.propagate, unsafe { Control(number) }] {
			mut app := &App{ router: old }
			message := invoke_error(mut app.router, tap('old'), fn [mut app, next, control] (_ Step) HandlerOutcome {
				app.router = next
				return HandlerOutcome{ control: control }
			})
			assert message == if control == .propagate { '' } else { unknown_control }
			assert contents(app.router) == contents(next)
			app.router.add_node('later', '')!
			assert app.router.node_count() == 2
		}
	}

	mut app := &App{ router: old }
	report := app.router.dispatch(tap('old'), fn [mut app, replacement] (_ Step) HandlerOutcome {
		app.router = replacement
		return HandlerOutcome{}
	})!
	assert calls(report) == 'old1:at_target old2:at_target'
	assert app.router.listener_count() == 1 && app.router.has_node('new')
}

// A copy made inside invoke keeps the mark of that dispatch. Assigned to the variable of a later
// dispatch, it must neither lose its listener 1 nor lose the mark.
fn test_invoke_may_assign_a_router_that_is_still_marked() {
	mut app := &App{ router: new_router() }
	app.router.add_node('new', '')!
	app.router.add_listener('new', 'tap', ListenerOptions{})!
	app.router.dispatch(tap('new'), fn [mut app] (_ Step) HandlerOutcome {
		app.copy = app.router
		return HandlerOutcome{}
	})!
	marked := contents(app.copy)
	assert marked != contents(app.router) && app.copy.listener_count() == 1
	number := 42
	for once in [true, false] {
		for control in [Control.propagate, unsafe { Control(number) }] {
			app.router = new_router()
			app.router.add_node('old', '')!
			app.router.add_listener('old', 'tap', ListenerOptions{ once: once })!
			// If this freed the mark of the copy, the next dispatch could get the same address.
			gc_collect()
			message := invoke_error(mut app.router, tap('old'), fn [mut app, control] (_ Step) HandlerOutcome {
				app.router = app.copy
				return HandlerOutcome{ control: control }
			})
			assert message == if control == .propagate { '' } else { unknown_control }
			assert contents(app.router) == marked
			app.refused = []
			app.meddle()
			assert app.refused == []string{len: 5, init: busy}
			assert contents(app.router) == marked
		}
	}
}

// A copy saved by one call of invoke has the mark of the running dispatch. Once another router has
// been in the variable, the copy is a replacement too, and putting it back gives it to nobody.
fn test_invoke_may_put_back_a_copy_it_saved_in_an_earlier_call() {
	number := 42
	for once in [true, false] {
		for control in [Control.propagate, unsafe { Control(number) }] {
			mut app := &App{ router: new_router() }
			app.router.add_node('root', '')!
			app.router.add_listener('root', 'tap', ListenerOptions{ once: once })!
			app.router.add_listener('root', 'tap', ListenerOptions{})!
			message := invoke_error(mut app.router, tap('root'), fn [mut app, control] (step Step) HandlerOutcome {
				app.read << '${step.listener_id} ${app.router.listener_count()}'
				if step.listener_id == 1 {
					app.copy = app.router
					app.router = new_router()
					return HandlerOutcome{}
				}
				app.router = app.copy
				return HandlerOutcome{ control: control }
			})
			assert message == if control == .propagate { '' } else { unknown_control }
			assert app.read == ['1 2', '2 0']
			saved := contents(app.copy)
			assert contents(app.router) == saved && ids(app.router.listeners) == [
				u64(1),
				2,
			]
			app.meddle()
			assert app.refused == []string{len: 5, init: busy}
			assert contents(app.router) == saved
		}
	}

	// Put back before the same call returns, the copy is bit for bit the router that dispatch
	// marked, so nothing was replaced and the dispatch ends as usual.
	mut app := &App{ router: new_router() }
	app.router.add_node('root', '')!
	app.router.add_listener('root', 'tap', ListenerOptions{ once: true })!
	app.router.add_listener('root', 'tap', ListenerOptions{})!
	report := app.router.dispatch(tap('root'), fn [mut app] (step Step) HandlerOutcome {
		if step.listener_id == 1 {
			app.copy = app.router
			app.router = new_router()
			app.router = app.copy
		}
		return HandlerOutcome{}
	})!
	assert calls(report) == 'root1:at_target root2:at_target'
	assert ids(app.router.listeners) == [u64(2)] && ids(app.copy.listeners) == [
		u64(1),
		2,
	]
	app.router.add_node('later', '')!
	assert add_node_error(mut app.copy, 'later', '') == busy
}

// Two dispatches run at once here, and each one ends only its own mark.
fn test_nested_dispatches_may_assign_each_others_router() {
	mut outer := new_router()
	outer.add_node('outer', '')!
	outer.add_listener('outer', 'tap', ListenerOptions{ once: true })!
	outer.add_listener('outer', 'tap', ListenerOptions{})!
	mut inner := new_router()
	inner.add_node('inner', '')!
	inner.add_listener('inner', 'tap', ListenerOptions{ once: true })!
	for replace_inner in [true, false] {
		mut app := &App{ router: outer, copy: inner }
		report := app.router.dispatch(tap('outer'), fn [mut app, replace_inner] (step Step) HandlerOutcome {
			if step.listener_id == 1 {
				app.refused << invoke_error(mut app.copy, tap('inner'), fn [mut app, replace_inner] (_ Step) HandlerOutcome {
					if replace_inner {
						app.copy = app.router
					} else {
						app.router = app.copy
					}
					return HandlerOutcome{}
				})
				app.refused << add_node_error(mut app.router, 'later', '')
				app.refused << add_node_error(mut app.copy, 'later', '')
			}
			return HandlerOutcome{}
		})!
		assert calls(report) == 'outer1:at_target outer2:at_target'
		after := [add_node_error(mut app.router, 'later', ''),
			add_node_error(mut app.copy, 'later', '')]
		if replace_inner {
			assert app.refused == ['', busy, busy] && after == ['', busy]
			assert ids(app.router.listeners) == [u64(2)] && ids(app.copy.listeners) == [
				u64(1),
				2,
			]
		} else {
			// The inner dispatch has ended, so only the router it was called on can be changed.
			assert app.refused == ['', busy, ''] && after[0] == busy
			assert ids(app.router.listeners) == [u64(1)] && app.copy.listener_count() == 0
		}
	}
}

// ModelListener is a listener of the reference model, with the answer it gives.
struct ModelListener {
	id      u64
	node    int
	capture bool
	passive bool
	once    bool
	answer  HandlerOutcome
}

// Model walks the path by recursion: what an ancestor runs goes around everything below it.
struct Model {
	listeners  []ModelListener
	bubbles    bool
	cancelable bool
mut:
	calls     []string
	ran       []u64
	prevented bool
	stopped   bool
}

fn (mut m Model) run(node int, phase Phase) {
	for l in m.listeners {
		if l.node != node || (phase == .capture && !l.capture) || (phase == .bubble && l.capture) {
			continue
		}
		m.calls << 'n${node}${l.id}:${phase}'
		m.ran << l.id
		if l.answer.prevent_default && !l.passive && m.cancelable {
			m.prevented = true
		}
		if l.answer.control != .propagate {
			m.stopped = true
		}
		if l.answer.control == .stop_immediate {
			return
		}
	}
}

fn (mut m Model) visit(path []int) {
	if path.len == 1 {
		m.run(path[0], .at_target)
		return
	}
	m.run(path[0], .capture)
	if !m.stopped {
		m.visit(path[1..])
	}
	if !m.stopped && m.bubbles {
		m.run(path[0], .bubble)
	}
}

// expected runs the model and describes the result: the calls, the flags and the ids that are left.
fn expected(listeners []ModelListener, parents []int, target int, bubbles bool, cancelable bool) string {
	mut path := []int{}
	mut node := target
	for node >= 0 {
		path.prepend(node)
		node = parents[node]
	}
	mut m := Model{
		listeners:  listeners
		bubbles:    bubbles
		cancelable: cancelable
	}
	m.visit(path)
	mut left := []u64{}
	for l in listeners {
		if !l.once || l.id !in m.ran {
			left << l.id
		}
	}
	made := m.calls.join(' ')
	return '${made} ${m.prevented} ${m.stopped} ${left}'
}

fn actual(report DispatchReport, r Router) string {
	made := calls(report)
	left := ids(r.listeners)
	return '${made} ${report.default_prevented} ${report.stopped_by != 0} ${left}'
}

fn router_for(listeners []ModelListener, parents []int) !Router {
	mut r := new_router()
	for i, parent in parents {
		parent_id := if parent < 0 { '' } else { 'n${parent}' }
		r.add_node('n${i}', parent_id)!
	}
	for l in listeners {
		id := r.add_listener('n${l.node}', 'tap', ListenerOptions{
			capture: l.capture
			passive: l.passive
			once:    l.once
		})!
		assert id == l.id
	}
	return r
}

// All 24 ways to give four nodes a parent among the earlier ones or none, every target and every
// kind of event. Each node has both kinds of listener, and one of them or none stops the event.
fn test_every_small_tree_against_the_model() {
	stops := [Control.stop_propagation, .stop_immediate]
	mut script := &Script{}
	invoke := fn [mut script] (step Step) HandlerOutcome {
		return script.answer(step)
	}
	mut count := 0
	for shape in 0 .. 24 {
		parents := [-1, shape % 2 - 1, shape / 2 % 3 - 1, shape / 6 - 1]
		for special in 0 .. 17 {
			script.answers = map[u64]HandlerOutcome{}
			mut listeners := []ModelListener{}
			for i in 0 .. 8 {
				mut answer := HandlerOutcome{ prevent_default: (i + special) % 3 == 0 }
				if special > 0 && (special - 1) / 2 == i {
					answer = HandlerOutcome{ control: stops[special % 2], prevent_default: true }
				}
				listeners << ModelListener{
					id:      u64(i + 1)
					node:    i / 2
					capture: i % 2 == 1
					passive: (i + shape) % 3 == 0
					once:    (i + special) % 2 == 0
					answer:  answer
				}
				script.answers[u64(i + 1)] = answer
			}
			base := router_for(listeners, parents)!
			for variant in 0 .. 16 {
				target := variant / 4
				bubbles := variant & 1 == 0
				cancelable := variant & 2 == 0
				mut r := base
				event := Event{
					event_type: 'tap'
					target:     'n${target}'
					bubbles:    bubbles
					cancelable: cancelable
				}
				report := r.dispatch(event, invoke)!
				got := actual(report, r)
				want := expected(listeners, parents, target, bubbles, cancelable)
				assert got == want, 'tree ${parents}, case ${special}, event ${variant}'
				count++
			}
		}
	}
	assert count == 6528
}

// Three listeners with once on a line of three nodes: every place, every mix of controls, with and
// without the way back up. Places repeat, so several listeners share a node in any order.
fn test_every_mix_of_controls_against_the_model() {
	controls := [Control.propagate, .stop_propagation, .stop_immediate]
	parents := [-1, 0, 1]
	mut script := &Script{}
	invoke := fn [mut script] (step Step) HandlerOutcome {
		return script.answer(step)
	}
	mut count := 0
	for place in 0 .. 216 {
		places := [place % 6, place / 6 % 6, place / 36]
		mut base := new_router()
		for mix in 0 .. 27 {
			mixed := [controls[mix % 3], controls[mix / 3 % 3], controls[mix / 9]]
			mut listeners := []ModelListener{}
			for i in 0 .. 3 {
				answer := HandlerOutcome{ control: mixed[i] }
				listeners << ModelListener{
					id:      u64(i + 1)
					node:    places[i] / 2
					capture: places[i] % 2 == 1
					once:    true
					answer:  answer
				}
				script.answers[u64(i + 1)] = answer
			}
			if mix == 0 {
				base = router_for(listeners, parents)!
			}
			for bubbles in [true, false] {
				mut r := base
				event := Event{ event_type: 'tap', target: 'n2', bubbles: bubbles }
				report := r.dispatch(event, invoke)!
				got := actual(report, r)
				want := expected(listeners, parents, 2, bubbles, true)
				assert got == want, 'places ${places}, controls ${mixed}, bubbles ${bubbles}'
				count++
			}
		}
	}
	assert count == 11664
}

fn test_path_to() {
	mut r := chain()!
	r.add_node('other', '')!
	r.add_node('below', 'other')!
	r.add_node('deep', 'c')!
	for want in ['a', 'a b', 'a b c', 'a d', 'a b c deep', 'other', 'other below'] {
		path := r.path_to(want.all_after_last(' '))!
		assert path.join(' ') == want
	}
}

fn test_rejected_nodes_change_nothing() {
	mut r := full()!
	before := contents(r)
	for parent_id in ['', 'a', 'b', 'c', 'missing'] {
		again := add_node_error(mut r, 'b', parent_id)
		assert again == 'dispatch: node_id is already in the tree'
	}
	// A parent has to come first, so neither a node of its own nor a later one can be it.
	for parent_id in ['e', 'f', 'A'] {
		message := add_node_error(mut r, 'e', parent_id)
		assert message == 'dispatch: parent_id is not in the tree'
	}
	removing := remove_node_error(mut r, 'e')
	listening := add_listener_error(mut r, 'e', 'tap')
	path := path_error(r, 'e')
	sending := dispatch_error(mut r, tap('e'))
	assert removing == 'dispatch: node_id is not in the tree' && listening == removing
	assert path == 'dispatch: target is not in the tree' && sending == path
	assert contents(r) == before
}

fn test_remove_node_takes_everything_below() {
	mut r := full()!
	r.add_node('e', 'd')!
	r.add_listener('e', 'key', ListenerOptions{})!
	removed := r.remove_node('b')!
	assert removed == 2 && r.node_count() == 3 && r.listener_count() == 3
	assert r.has_node('a') && !r.has_node('b') && !r.has_node('c') && r.has_node('d')
	assert ids(r.listeners) == [u64(1), 2, 7] && r.listeners_for('b').len == 0
	path := r.path_to('e')!
	assert path == ['a', 'd', 'e']

	// A node of the same name starts without listeners and at its new depth, and gets new ids.
	r.add_node('b', 'e')!
	id := r.add_listener('b', 'tap', ListenerOptions{})!
	moved := r.path_to('b')!
	report := r.dispatch(tap('b'), go_on)!
	assert id == 8 && moved == ['a', 'd', 'e', 'b']
	assert calls(report) == 'a2:capture b8:at_target a1:bubble'

	everything := r.remove_node('a')!
	assert everything == 4 && r.node_count() == 0 && r.listener_count() == 0
}

fn test_listeners() {
	mut r := full()!
	extra := r.add_listener('b', 'key', ListenerOptions{ passive: true, once: true })!
	assert extra == 7
	wants := [
		ListenerInfo{ id: 3, node_id: 'b', event_type: 'tap' },
		ListenerInfo{ id: 4, node_id: 'b', event_type: 'tap', capture: true },
		ListenerInfo{ id: 7, node_id: 'b', event_type: 'key', passive: true, once: true },
	]
	assert r.listeners_for('b') == wants
	assert r.listeners_for('d').len == 0 && r.listeners_for('').len == 0
	removed := r.remove_listener(4)!
	again := r.remove_listener(4)!
	zero := r.remove_listener(0)!
	later := r.remove_listener(8)!
	assert removed && !again && !zero && !later
	assert ids(r.listeners) == [u64(1), 2, 3, 5, 6, 7]
	r.remove_listener(7)!
	next := r.add_listener('b', 'tap', ListenerOptions{})!
	assert next == 8
}

fn test_node_limit() {
	mut r := new_router()
	for i in 0 .. max_nodes {
		r.add_node('n${i}', '')!
	}
	assert r.node_count() == 1024
	root := add_node_error(mut r, 'extra', '')
	below := add_node_error(mut r, 'extra', 'n0')
	assert root == 'dispatch: too many nodes' && below == root
	assert r.node_count() == 1024 && !r.has_node('extra')
	r.remove_node('n5')!
	r.add_node('extra', 'n0')!
	assert r.node_count() == 1024 && r.has_node('extra')
}

fn test_listener_limit() {
	mut r := chain()!
	for i in 0 .. max_listeners {
		r.add_listener('b', 'tap', ListenerOptions{ capture: i % 2 == 0, once: i != 7 })!
	}
	assert r.listener_count() == 2048
	message := add_listener_error(mut r, 'a', 'tap')
	assert message == 'dispatch: too many listeners'
	assert r.listener_count() == 2048 && r.next_id == 2049
	report := r.dispatch(tap('b'), go_on)!
	assert report.trace.len == 2048 && ids(r.listeners) == [u64(8)]
	id := r.add_listener('a', 'tap', ListenerOptions{})!
	assert id == 2049
}

fn test_depth_limit() {
	mut r := new_router()
	mut parent_id := ''
	for i in 0 .. max_depth {
		r.add_node('n${i}', parent_id)!
		parent_id = 'n${i}'
	}
	for node_id in ['n0', 'n127'] {
		r.add_listener(node_id, 'tap', ListenerOptions{})!
		r.add_listener(node_id, 'tap', ListenerOptions{ capture: true })!
	}
	message := add_node_error(mut r, 'extra', 'n127')
	assert message == 'dispatch: the tree would be too deep' && r.node_count() == 128
	r.add_node('extra', 'n126')!
	path := r.path_to('n127')!
	report := r.dispatch(tap('n127'), go_on)!
	assert path.len == 128 && path[0] == 'n0' && path[127] == 'n127'
	assert calls(report) == 'n02:capture n1273:at_target n1274:at_target n01:bubble'
}

fn test_listener_ids_run_out() {
	mut r := chain()!
	r.next_id = max_u64 - 1
	last := r.add_listener('a', 'tap', ListenerOptions{})!
	before := contents(r)
	message := add_listener_error(mut r, 'a', 'tap')
	assert last == max_u64 - 1 && message == 'dispatch: no listener ids are left'
	assert contents(r) == before
	removed := r.remove_listener(last)!
	again := add_listener_error(mut r, 'a', 'tap')
	assert removed && again == message
}

// Each change starts from a fresh copy, since an earlier one would already have split the storage.
fn test_value_copies_are_independent() {
	mut base := full()!
	// Not the last one, so that closing the gap in shared storage would show.
	base.add_listener('c', 'tap', ListenerOptions{ once: true })!
	base.add_listener('c', 'key', ListenerOptions{})!
	// Arrays grow to powers of two. With 5 nodes and 9 listeners an append would fit into storage
	// that copies share, and the second copy would overwrite what the first one added.
	base.add_listener('c', 'key', ListenerOptions{})!
	base.add_node('g', 'd')!
	before := contents(base)

	mut with_node := base
	with_node.add_node('e', 'c')!
	mut with_other := base
	with_other.add_node('f', 'a')!
	assert contents(base) == before && with_node.has_node('e') && !with_node.has_node('f')
	assert with_other.has_node('f') && !with_other.has_node('e')

	mut without_node := base
	without_node.remove_node('b')!
	assert contents(base) == before && without_node.node_count() == 3

	mut with_listener := base
	with_listener.add_listener('a', 'key', ListenerOptions{})!
	mut with_another := base
	with_another.add_listener('d', 'tap', ListenerOptions{})!
	assert contents(base) == before
	assert with_listener.listeners_for('a').len == 3 && with_listener.listeners_for('d').len == 0
	assert with_another.listeners_for('a').len == 2 && with_another.listeners_for('d').len == 1

	mut without_listener := base
	without_listener.remove_listener(1)!
	assert contents(base) == before && without_listener.listener_count() == 8

	mut sent := base
	sent.dispatch(tap('c'), go_on)!
	assert contents(base) == before && sent.listener_count() == 8
}

fn test_returned_arrays_are_copies() {
	mut r := full()!
	before := contents(r)
	mut listeners := r.listeners_for('a')
	listeners[0] = ListenerInfo{}
	listeners.clear()
	mut path := r.path_to('c')!
	path[0] = 'x'
	again := r.path_to('c')!
	assert contents(r) == before && again == ['a', 'b', 'c']
}

// check_fails_closed expects an unconstructed router to look empty and to refuse every other call.
fn check_fails_closed(router Router) {
	mut r := router
	root := add_node_error(mut r, 'a', '')
	below := add_node_error(mut r, 'b', 'a')
	removing := remove_node_error(mut r, 'a')
	listening := add_listener_error(mut r, 'a', 'tap')
	dropping := remove_listener_error(mut r, 1)
	path := path_error(r, 'a')
	sending := dispatch_error(mut r, tap('a'))
	for message in [root, below, removing, listening, dropping, path, sending] {
		assert message == not_constructed
	}
	assert r.node_count() == 0 && r.listener_count() == 0
	assert !r.has_node('a') && r.listeners_for('a').len == 0
	assert !r.initialized && r.next_id == 0
}

fn test_zero_value_fails_closed() {
	check_fails_closed(Router{})
}

fn test_json_decoding_cannot_fill_in_a_router() {
	nodes := '"nodes":[{"id":"a","parent_id":"","depth":1}]'
	listeners := '"listeners":[{"id":1,"node_id":"a","event_type":"tap"}]'
	decoded := json2.decode[Router]('{"initialized":true,${nodes},${listeners},"next_id":2,"active":{}}')!
	check_fails_closed(decoded)
	assert contents(decoded) == contents(Router{})
}

// check_id tries text everywhere an id or an event type goes and expects the same problem each
// time, or none if problem is empty.
fn check_id(text string, problem string) ! {
	mut r := full()!
	before := contents(r)
	if problem == '' {
		r.add_node(text, 'c')!
		r.add_node('below', text)!
		r.add_listener(text, text, ListenerOptions{})!
		path := r.path_to(text)!
		report := r.dispatch(Event{ event_type: text, target: text }, go_on)!
		removed := r.remove_node(text)!
		assert path == ['a', 'b', 'c', text] && report.trace.len == 1 && removed == 2
		return
	}
	node := add_node_error(mut r, text, 'a')
	removing := remove_node_error(mut r, text)
	listening := add_listener_error(mut r, text, 'tap')
	event_type := add_listener_error(mut r, 'a', text)
	path := path_error(r, text)
	sent_type := dispatch_error(mut r, Event{ event_type: text, target: 'a' })
	target := dispatch_error(mut r, tap(text))
	assert node == 'dispatch: node_id ${problem}' && removing == node && listening == node
	assert event_type == 'dispatch: event_type ${problem}' && sent_type == event_type
	assert path == 'dispatch: target ${problem}' && target == path
	if text != '' { // An empty parent_id adds a root.
		parent := add_node_error(mut r, 'e', text)
		assert parent == 'dispatch: parent_id ${problem}'
	}
	assert !r.has_node(text) && r.listeners_for(text).len == 0
	assert contents(r) == before
}

fn check_payload(text string, problem string) ! {
	mut r := chain()!
	r.add_listener('a', 'tap', ListenerOptions{ once: true })!
	before := contents(r)
	event := Event{ event_type: 'tap', target: 'a', payload: text }
	if problem == '' {
		report := r.dispatch(event, go_on)!
		assert report.trace.len == 1 && report.trace[0].step.payload == text
		return
	}
	message := dispatch_error(mut r, event)
	assert message == 'dispatch: payload ${problem}' && contents(r) == before
}

fn test_white_space() {
	mut count := 0
	for code in [0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x20, 0x85, 0xa0, 0x1680, 0x2000, 0x2001, 0x2002,
		0x2003, 0x2004, 0x2005, 0x2006, 0x2007, 0x2008, 0x2009, 0x200a, 0x2028, 0x2029, 0x202f,
		0x205f, 0x3000] {
		space := rune(code).str()
		for text in [space, 'ok' + space, space + 'ok', 'o' + space + 'k'] {
			check_id(text, 'contains white space')!
		}
		refused := code in [0x0b, 0x0c, 0x85]
		problem := if refused { 'contains control characters' } else { '' }
		check_payload('two' + space + 'words', problem)!
		count++
	}
	assert count == 25
	check_id('', 'is empty')!
	check_payload('', '')!
}

fn test_controls() {
	for code in 0 .. 0xa0 {
		if code >= 0x20 && code < 0x7f {
			continue
		}
		text := 'ok' + rune(code).str()
		if code !in [0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x85] {
			check_id(text, 'contains control characters')!
		}
		if code !in [0x09, 0x0a, 0x0d] {
			check_payload(text, 'contains control characters')!
		}
	}
}

fn test_malformed_utf8() {
	for bytes in [
		[u8(0x80)], // stray continuation
		[u8(0xbf)],
		[u8(0xc2)], // truncated
		[u8(0xe2), 0x82],
		[u8(0xf0), 0x9f, 0x98],
		[u8(0xc2), 0x41], // not a continuation
		[u8(0xe2), 0x82, 0xc2],
		[u8(0xc0), 0xaf], // overlong
		[u8(0xc1), 0xbf],
		[u8(0xe0), 0x9f, 0xbf],
		[u8(0xf0), 0x8f, 0xbf, 0xbf],
		[u8(0xed), 0xa0, 0x80], // surrogates
		[u8(0xed), 0xbf, 0xbf],
		[u8(0xf4), 0x90, 0x80, 0x80], // above U+10FFFF
		[u8(0xf5), 0x80, 0x80, 0x80],
		[u8(0xff)],
	] {
		text := bytes.bytestr()
		for malformed in [text, 'id' + text] {
			check_id(malformed, 'is not valid UTF-8')!
			check_payload(malformed, 'is not valid UTF-8')!
		}
	}
}

// Neighbors of every rejected range, and the edges of each UTF-8 width.
fn test_accepted_neighbors() {
	for code in [0x21, 0x7e, 0xa1, 0x7ff, 0x800, 0x167f, 0x1681, 0x1fff, 0x200b, 0x2027, 0x202a,
		0x202e, 0x2030, 0x205e, 0x2060, 0x2fff, 0x3001, 0xd7ff, 0xe000, 0xffff, 0x10000, 0x10ffff] {
		check_id(rune(code).str(), '')!
		check_payload(rune(code).str(), '')!
	}
}

fn test_text_lengths() {
	check_id('x'.repeat(128), '')!
	check_id('x'.repeat(129), 'is longer than 128 bytes')!
	// The limits count bytes, and this letter has two.
	check_id('\u00e9'.repeat(64), '')!
	check_id('\u00e9'.repeat(65), 'is longer than 128 bytes')!
	check_payload('x'.repeat(1024), '')!
	check_payload('x'.repeat(1025), 'is longer than 1024 bytes')!
	check_payload('\u00e9'.repeat(512), '')!
	check_payload('\u00e9'.repeat(513), 'is longer than 1024 bytes')!
}
