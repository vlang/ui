module debounce

import x.json2

const not_constructed = 'debounce: construct the gate with new_gate'
const negative_time = 'debounce: now_ms must not be negative'
const time_went_back = 'debounce: now_ms must not go back'
const no_room = 'debounce: now_ms leaves no room for a deadline'
const count_full = 'debounce: held trigger count reached limit'
const bad_delay = 'debounce: delay_ms must be between 1 and 86400000'
const bad_wait = 'debounce: max_wait_ms must be 0 or delay_ms to 86400000'
const no_edge = 'debounce: leading or trailing must be set'
const throttle_wait = 'debounce: a throttle takes no max_wait_ms'
const unknown_mode = 'debounce: unknown mode'

const last_time = i64(9223372036854775807)

const trailing_debounce = GateConfig{ delay_ms: 100 }
const leading_debounce = GateConfig{ delay_ms: 100, leading: true, trailing: false }
const both_debounce = GateConfig{ delay_ms: 100, leading: true }
const trailing_throttle = GateConfig{ mode: .throttle, delay_ms: 100 }
const leading_throttle = GateConfig{
	mode:     .throttle
	delay_ms: 100
	leading:  true
	trailing: false
}
const both_throttle = GateConfig{ mode: .throttle, delay_ms: 100, leading: true }

fn say(d Decision) string {
	if d.fire {
		return 'fire ${d.merged_count}'
	}
	if d.has_deadline {
		return 'wait ${d.next_deadline_ms}'
	}
	return 'idle'
}

// play runs steps such as 'trigger 0, tick 100, cancel' and lists the answers the same way.
fn play(mut g Gate, steps string) !string {
	mut answers := []string{}
	for step in steps.split(', ') {
		now := step.all_after(' ').i64()
		if step.starts_with('trigger ') {
			d := g.trigger(now)!
			answers << say(d)
		} else if step.starts_with('tick ') {
			d := g.tick(now)!
			answers << say(d)
		} else if step.starts_with('flush ') {
			d := g.flush(now)!
			answers << say(d)
		} else if step == 'cancel' {
			dropped := g.cancel()!
			answers << 'dropped ${dropped}'
		} else {
			return error('unknown step: ${step}')
		}
	}
	return answers.join(', ')
}

fn play_new(cfg GateConfig, steps string) !string {
	mut g := new_gate(cfg)!
	return play(mut g, steps)!
}

fn config_error(cfg GateConfig) string {
	new_gate(cfg) or { return err.msg() }
	return ''
}

fn trigger_error(mut g Gate, now_ms i64) string {
	g.trigger(now_ms) or { return err.msg() }
	return ''
}

fn tick_error(mut g Gate, now_ms i64) string {
	g.tick(now_ms) or { return err.msg() }
	return ''
}

fn flush_error(mut g Gate, now_ms i64) string {
	g.flush(now_ms) or { return err.msg() }
	return ''
}

fn cancel_error(mut g Gate) string {
	g.cancel() or { return err.msg() }
	return ''
}

fn test_readme_example() {
	mut search := new_gate(GateConfig{ delay_ms: 150, max_wait_ms: 1000 })!
	first := search.trigger(0)!
	second := search.trigger(100)!
	due := search.tick(250)!
	assert !first.fire && first.has_deadline && first.next_deadline_ms == 150
	assert !second.fire && second.next_deadline_ms == 250
	assert due.fire && due.merged_count == 2 && !due.has_deadline
}

fn test_delay_limits() {
	for delay in [i64(1), 2, max_delay_ms - 1, max_delay_ms] {
		assert config_error(GateConfig{ delay_ms: delay }) == ''
		assert config_error(GateConfig{ mode: .throttle, delay_ms: delay }) == ''
	}
	for delay in [-last_time, -1, 0, max_delay_ms + 1, last_time] {
		assert config_error(GateConfig{ delay_ms: delay }) == bad_delay
		assert config_error(GateConfig{ mode: .throttle, delay_ms: delay }) == bad_delay
	}
	assert max_delay_ms == 86_400_000
	assert config_error(GateConfig{}) == bad_delay
}

fn test_max_wait_limits() {
	for wait in [i64(0), 100, 101, max_wait_limit_ms - 1, max_wait_limit_ms] {
		assert config_error(GateConfig{ delay_ms: 100, max_wait_ms: wait }) == ''
	}
	for wait in [-last_time, -1, 1, 99, max_wait_limit_ms + 1, last_time] {
		assert config_error(GateConfig{ delay_ms: 100, max_wait_ms: wait }) == bad_wait
	}
	for wait in [i64(-1), 1, 100, 200] {
		cfg := GateConfig{ mode: .throttle, delay_ms: 100, max_wait_ms: wait }
		assert config_error(cfg) == throttle_wait
	}
	assert max_wait_limit_ms == 86_400_000
	longest := GateConfig{ delay_ms: max_delay_ms, max_wait_ms: max_wait_limit_ms }
	assert config_error(longest) == ''
}

fn test_a_gate_needs_an_edge() {
	for mode in [Mode.debounce, .throttle] {
		none_set := GateConfig{ mode: mode, delay_ms: 100, trailing: false }
		assert config_error(none_set) == no_edge
	}
}

// An unsafe cast can give an enum a number without a name.
fn test_modes_without_a_name_are_refused() {
	for number in [2, 42, -1] {
		mode := unsafe { Mode(number) }
		assert config_error(GateConfig{ mode: mode, delay_ms: 100 }) == unknown_mode
	}
}

fn test_trailing_debounce_waits_for_a_pause() {
	alone := play_new(trailing_debounce, 'trigger 0, tick 99, tick 100, tick 101, trigger 500')!
	assert alone == 'wait 100, wait 100, fire 1, idle, wait 600'
	burst := play_new(trailing_debounce, 'trigger 0, trigger 99, trigger 150, tick 249, tick 250')!
	assert burst == 'wait 100, wait 199, wait 250, wait 250, fire 3'
	// A callback scheduled for 100 can run before or after the deadline that replaced it.
	before := play_new(trailing_debounce, 'trigger 0, trigger 90, tick 100, tick 190')!
	assert before == 'wait 100, wait 190, wait 190, fire 2'
	after := play_new(trailing_debounce, 'trigger 0, trigger 90, tick 200')!
	assert after == 'wait 100, wait 190, fire 2'
}

fn test_leading_debounce_drops_until_a_pause() {
	// The trigger at 99 restarts the quiet time, so the one at 198 is still inside it.
	got := play_new(leading_debounce, 'trigger 0, trigger 99, trigger 198, tick 297, trigger 298')!
	assert got == 'fire 1, idle, idle, idle, fire 1'
}

fn test_both_edges_of_a_debounce() {
	alone := play_new(both_debounce, 'trigger 0, tick 100, trigger 100')!
	assert alone == 'fire 1, idle, fire 1'
	burst := play_new(both_debounce, 'trigger 0, trigger 50, trigger 60, tick 160, trigger 161')!
	assert burst == 'fire 1, wait 150, wait 160, fire 2, fire 1'
}

fn test_max_wait_bounds_a_steady_stream() {
	cfg := GateConfig{ delay_ms: 100, max_wait_ms: 150 }
	mut g := new_gate(cfg)!
	got := play(mut g, 'trigger 0, trigger 40, trigger 80, trigger 120, tick 149, tick 150')!
	assert got == 'wait 100, wait 140, wait 150, wait 150, wait 150, fire 4'
	// The burst goes on, and the next wait counts from the fire at 150.
	more := play(mut g, 'trigger 190, trigger 230, trigger 270, tick 300')!
	assert more == 'wait 290, wait 300, wait 300, fire 3'
	// After a pause the wait counts from the first trigger.
	later := play(mut g, 'trigger 1000, trigger 1090, tick 1150')!
	assert later == 'wait 1100, wait 1150, fire 2'
}

fn test_max_wait_counts_from_the_leading_fire() {
	mut g := new_gate(GateConfig{ delay_ms: 100, max_wait_ms: 150, leading: true })!
	got := play(mut g, 'trigger 0, trigger 40, trigger 80, trigger 120, tick 150')!
	assert got == 'fire 1, wait 140, wait 150, wait 150, fire 3'
	// The trigger at 219 is within 100 ms of the one at 120 and belongs to the same burst. The
	// one at 399 comes after a pause, so it fires at once again.
	more := play(mut g, 'trigger 219, tick 300, trigger 399, trigger 400, tick 499, tick 500')!
	assert more == 'wait 300, fire 1, fire 1, wait 500, wait 500, fire 1'
}

fn test_a_burst_cut_short_by_max_wait_still_ends_after_its_delay() {
	cfg := GateConfig{ delay_ms: 100, max_wait_ms: 150, leading: true }
	steps := 'trigger 0, trigger 60, trigger 120, tick 150, '
	start := 'fire 1, wait 150, wait 150, fire 2, '
	inside := play_new(cfg, steps + 'trigger 219')!
	assert inside == start + 'wait 300'
	after := play_new(cfg, steps + 'trigger 220')!
	assert after == start + 'fire 1'
}

fn test_max_wait_lets_a_leading_debounce_fire_again() {
	cfg := GateConfig{ delay_ms: 100, max_wait_ms: 150, leading: true, trailing: false }
	steps := 'trigger 0, trigger 80, trigger 149, trigger 150, trigger 230, trigger 300'
	got := play_new(cfg, steps)!
	assert got == 'fire 1, idle, idle, fire 1, idle, fire 1'
}

fn test_a_trigger_joins_triggers_that_are_overdue() {
	trailing := play_new(trailing_debounce, 'trigger 0, trigger 150, trigger 160, tick 260')!
	assert trailing == 'wait 100, fire 2, wait 260, fire 1'
	on_time := play_new(trailing_debounce, 'trigger 0, trigger 100, tick 200')!
	assert on_time == 'wait 100, fire 2, idle'
	both := play_new(both_debounce, 'trigger 0, trigger 50, trigger 200, trigger 250, tick 350')!
	assert both == 'fire 1, wait 150, fire 2, wait 350, fire 1'
	limited := GateConfig{ delay_ms: 100, max_wait_ms: 150 }
	cut := play_new(limited, 'trigger 0, trigger 90, trigger 160, trigger 250, tick 310')!
	assert cut == 'wait 100, wait 150, fire 3, wait 310, fire 1'
	throttled := play_new(both_throttle, 'trigger 0, trigger 50, trigger 130, trigger 229')!
	assert throttled == 'fire 1, wait 100, fire 2, wait 230'
}

fn test_leading_throttle() {
	steps := 'trigger 0, trigger 60, trigger 99, trigger 100, trigger 199, trigger 250'
	got := play_new(leading_throttle, steps)!
	assert got == 'fire 1, idle, idle, fire 1, idle, fire 1'
}

fn test_trailing_throttle() {
	steps := 'trigger 0, trigger 60, tick 99, tick 100, trigger 110, tick 200'
	got := play_new(trailing_throttle, steps)!
	assert got == 'wait 100, wait 100, wait 100, fire 2, wait 200, fire 1'
}

fn test_both_edges_of_a_throttle() {
	mut g := new_gate(both_throttle)!
	steps := 'trigger 0, trigger 10, trigger 90, tick 100, trigger 101, tick 200, trigger 300'
	got := play(mut g, steps)!
	assert got == 'fire 1, wait 100, wait 100, fire 2, wait 200, fire 1, fire 1'
	// A late tick starts the next interval from the time it came.
	late := play(mut g, 'trigger 310, tick 450, trigger 549, tick 550')!
	assert late == 'wait 400, fire 1, wait 550, fire 1'
}

fn test_flush_ends_a_debounce() {
	steps := 'flush 0, trigger 0, trigger 10, flush 20, flush 20, tick 110'
	trailing := play_new(trailing_debounce, steps)!
	assert trailing == 'idle, wait 100, wait 110, fire 2, idle, idle'
	both := play_new(both_debounce, 'trigger 0, trigger 10, flush 20, trigger 21')!
	assert both == 'fire 1, wait 110, fire 1, fire 1'
	// Nothing is held here, so the quiet time goes on.
	quiet := play_new(leading_debounce, 'trigger 0, flush 10, trigger 99')!
	assert quiet == 'fire 1, idle, idle'
}

fn test_flush_starts_a_new_throttle_interval() {
	both := play_new(both_throttle, 'trigger 0, trigger 10, flush 20, trigger 119, tick 120')!
	assert both == 'fire 1, wait 100, fire 1, wait 120, fire 1'
	// Nothing is held at 20, so the interval from 0 stays as it is.
	quiet := play_new(both_throttle, 'trigger 0, flush 20, trigger 99, tick 100')!
	assert quiet == 'fire 1, idle, wait 100, fire 1'
}

fn test_cancel_drops_what_is_held_and_starts_afresh() {
	again := 'cancel, trigger 0, cancel, cancel, tick 100, trigger 110'
	trailing := play_new(trailing_debounce, again)!
	assert trailing == 'dropped false, wait 100, dropped true, dropped false, idle, wait 210'
	steps := 'trigger 0, trigger 10, cancel, trigger 11, trigger 12, tick 112'
	debounced := play_new(both_debounce, steps)!
	assert debounced == 'fire 1, wait 110, dropped true, fire 1, wait 112, fire 1'
	throttled := play_new(both_throttle, steps)!
	assert throttled == 'fire 1, wait 100, dropped true, fire 1, wait 111, fire 1'
	quiet := play_new(leading_throttle, 'trigger 0, cancel, trigger 1')!
	assert quiet == 'fire 1, dropped false, fire 1'
}

fn test_inspectors_follow_the_gate() {
	mut g := new_gate(both_debounce)!
	assert !g.is_pending() && !g.has_deadline()
	assert g.pending_count() == 0 && g.next_deadline_ms() == 0 && g.fire_count() == 0
	assert g.config() == both_debounce
	g.trigger(0)!
	assert !g.is_pending() && !g.has_deadline()
	assert g.pending_count() == 0 && g.next_deadline_ms() == 0 && g.fire_count() == 1
	g.trigger(10)!
	g.trigger(20)!
	assert g.is_pending() && g.has_deadline()
	assert g.pending_count() == 2 && g.next_deadline_ms() == 120 && g.fire_count() == 1
	g.tick(130)!
	assert !g.is_pending() && !g.has_deadline()
	assert g.pending_count() == 0 && g.next_deadline_ms() == 0 && g.fire_count() == 2
	assert g.config() == both_debounce
}

fn test_time_cannot_be_negative_or_go_back() {
	for cfg in [both_debounce, both_throttle] {
		mut g := new_gate(cfg)!
		g.trigger(50)!
		g.trigger(60)!
		before := g
		for now in [i64(-1), -last_time] {
			triggering := trigger_error(mut g, now)
			ticking := tick_error(mut g, now)
			flushing := flush_error(mut g, now)
			assert triggering == negative_time
			assert ticking == negative_time
			assert flushing == negative_time
		}
		for now in [i64(0), 59] {
			triggering := trigger_error(mut g, now)
			ticking := tick_error(mut g, now)
			flushing := flush_error(mut g, now)
			assert triggering == time_went_back
			assert ticking == time_went_back
			assert flushing == time_went_back
		}
		assert g == before
		same := trigger_error(mut g, 60)
		assert same == ''
		assert g.pending_count() == 2
	}
}

// Each call moves the clock, also one that fires nothing, and cancel does not move it back.
fn test_every_call_moves_the_clock() {
	for call in ['trigger 70', 'tick 70', 'flush 70', 'tick 70, cancel'] {
		mut g := new_gate(leading_debounce)!
		play(mut g, call)!
		back := tick_error(mut g, 69)
		same := tick_error(mut g, 70)
		assert back == time_went_back
		assert same == ''
	}
}

fn test_the_last_timestamps() {
	limited := GateConfig{ delay_ms: 100, max_wait_ms: 250 }
	for cfg in [trailing_debounce, trailing_throttle, limited] {
		room := if cfg.max_wait_ms > 0 { cfg.max_wait_ms } else { cfg.delay_ms }
		mut g := new_gate(cfg)!
		empty := g
		refused := trigger_error(mut g, last_time - room + 1)
		at_end := trigger_error(mut g, last_time)
		assert refused == no_room
		assert at_end == no_room
		assert g == empty
		first := g.trigger(last_time - room)!
		assert first.has_deadline && first.next_deadline_ms == last_time - room + cfg.delay_ms
		held := g
		late := trigger_error(mut g, last_time - room + 1)
		assert late == no_room
		assert g == held
		// A trigger that was accepted still fires, and what follows does not wrap around.
		mut flushed := g
		ticked := g.tick(last_time)!
		early := flushed.flush(last_time)!
		assert say(ticked) == 'fire 1'
		assert say(early) == 'fire 1'
		assert g.window_end_ms > 0 && g.wait_end_ms > 0
		assert flushed.window_end_ms >= 0
		if cfg.mode == .throttle {
			assert g.window_end_ms == last_time && flushed.window_end_ms == last_time
		}
		after := trigger_error(mut g, last_time)
		assert after == no_room
	}
}

fn test_the_longest_delays() {
	cfg := GateConfig{ delay_ms: max_delay_ms, max_wait_ms: max_wait_limit_ms }
	got := play_new(cfg, 'trigger 5, trigger 6, tick 86400004, tick 86400005')!
	assert got == 'wait 86400005, wait 86400005, wait 86400005, fire 2'
}

// No run gets this far, so this test and the next one set the counters by hand.
fn test_a_trigger_that_cannot_be_counted_is_refused() {
	mut g := new_gate(trailing_debounce)!
	g.trigger(0)!
	g.held = max_u64 - 1
	g.trigger(1)!
	assert g.pending_count() == max_u64
	full := g
	in_window := trigger_error(mut g, 2)
	assert in_window == count_full
	assert g == full
	assert g.last_now_ms == 1 && g.window_end_ms == 101
	assert g.pending_count() == max_u64 && g.fire_count() == 0
	mut joined := g
	overdue := trigger_error(mut joined, 102)
	assert overdue == count_full
	assert joined == full
	// What is held can still fire or be dropped, and then triggers are accepted again.
	mut flushed := g
	mut canceled := g
	ticked := g.tick(102)!
	early := flushed.flush(50)!
	dropped := canceled.cancel()!
	assert ticked.fire && ticked.merged_count == max_u64
	assert early.fire && early.merged_count == max_u64
	assert dropped
	for gate in [g, flushed, canceled] {
		mut next := gate
		assert next.pending_count() == 0
		next.trigger(103)!
		assert next.pending_count() == 1
	}
}

fn test_fire_count_stops_at_its_maximum() {
	mut g := new_gate(both_debounce)!
	g.fires = max_u64 - 1
	first := g.trigger(0)!
	assert first.fire && g.fire_count() == max_u64
	g.trigger(1)!
	ticked := g.tick(101)!
	assert ticked.fire && g.fire_count() == max_u64
	alone := g.trigger(102)!
	assert alone.fire && g.fire_count() == max_u64
	g.trigger(103)!
	flushed := g.flush(104)!
	assert flushed.fire && g.fire_count() == max_u64
}

fn check_fails_closed(gate Gate) {
	mut g := gate
	triggering := trigger_error(mut g, 1)
	ticking := tick_error(mut g, 1)
	flushing := flush_error(mut g, 1)
	canceling := cancel_error(mut g)
	assert triggering == not_constructed
	assert ticking == not_constructed
	assert flushing == not_constructed
	assert canceling == not_constructed
	assert !g.is_pending() && !g.has_deadline()
	assert g.pending_count() == 0 && g.next_deadline_ms() == 0 && g.fire_count() == 0
	assert g.config() == GateConfig{}
	assert g == Gate{}
}

fn test_zero_value_fails_closed() {
	check_fails_closed(Gate{})
}

fn test_decoded_gate_fails_closed() {
	config := '"cfg":{"delay_ms":100,"max_wait_ms":200,"leading":true,"trailing":true}'
	times := '"last_now_ms":5,"window_end_ms":105,"wait_end_ms":205'
	decoded := json2.decode[Gate]('{"initialized":true,${config},${times},"held":3,"fires":4}')!
	check_fails_closed(decoded)
}

fn test_copies_are_independent() {
	for cfg in [both_debounce, both_throttle, GateConfig{ delay_ms: 100, max_wait_ms: 150 }] {
		mut g := new_gate(cfg)!
		g.trigger(0)!
		g.trigger(10)!
		before := g
		for steps in ['trigger 20', 'trigger 500', 'tick 500', 'flush 20', 'cancel'] {
			mut twin := g
			play(mut twin, steps)!
			assert twin != before
			assert g == before
		}
		mut other := g
		play(mut g, 'trigger 20, tick 500')!
		assert other == before
		flushed := other.flush(20)!
		assert flushed.fire
	}
}

enum Call {
	trigger
	tick
	flush
	cancel
}

struct Step {
	call Call
	gap  i64 // Time since the step before.
}

// View is everything a caller can see after a step.
struct View {
	decision Decision
	dropped  bool
	held     u64
	deadline i64
	waiting  bool
	fires    u64
}

// Model is the plain description of a gate that the tests compare with. It counts time down one
// millisecond at a time instead of comparing timestamps.
struct Model {
	cfg GateConfig
mut:
	now      i64
	open     bool
	delay_in i64
	limit_in i64
	held     u64
	fires    u64
}

fn (m &Model) left() i64 {
	if m.cfg.max_wait_ms == 0 {
		return m.delay_in
	}
	return if m.limit_in < m.delay_in { m.limit_in } else { m.delay_in }
}

fn (mut m Model) pass_time(gap i64) {
	until := m.now + gap
	for m.now < until {
		m.now++
		m.delay_in--
		m.limit_in--
	}
	if m.held == 0 && m.left() <= 0 {
		m.open = false
	}
}

fn (mut m Model) fire(count u64) Decision {
	m.held = 0
	m.fires++
	return Decision{ fire: true, merged_count: count }
}

fn (mut m Model) trigger() Decision {
	if !m.open {
		m.open = true
		m.delay_in = m.cfg.delay_ms
		m.limit_in = m.cfg.max_wait_ms
		if m.cfg.leading {
			return m.fire(1)
		}
		m.held = 1
		return m.answer()
	}
	if m.left() <= 0 {
		m.delay_in = m.cfg.delay_ms
		m.limit_in = m.cfg.max_wait_ms
		return m.fire(m.held + 1)
	}
	if m.cfg.mode == .debounce {
		m.delay_in = m.cfg.delay_ms
	}
	if m.cfg.trailing {
		m.held++
	}
	return m.answer()
}

fn (mut m Model) tick() Decision {
	if m.held == 0 || m.left() > 0 {
		return m.answer()
	}
	if m.cfg.mode == .throttle {
		m.delay_in = m.cfg.delay_ms
	} else if m.delay_in > 0 {
		m.limit_in = m.cfg.max_wait_ms
	} else {
		m.open = false
	}
	return m.fire(m.held)
}

fn (mut m Model) flush() Decision {
	if m.held == 0 {
		return m.answer()
	}
	if m.cfg.mode == .throttle {
		m.delay_in = m.cfg.delay_ms
	} else {
		m.open = false
	}
	return m.fire(m.held)
}

fn (m &Model) answer() Decision {
	if m.held == 0 {
		return Decision{}
	}
	return Decision{ has_deadline: true, next_deadline_ms: m.now + m.left() }
}

fn (mut m Model) view(step Step) View {
	mut decision := Decision{}
	mut dropped := false
	m.pass_time(step.gap)
	match step.call {
		.trigger {
			decision = m.trigger()
		}
		.tick {
			decision = m.tick()
		}
		.flush {
			decision = m.flush()
		}
		.cancel {
			dropped = m.held > 0
			m.held = 0
			m.open = false
		}
	}
	return View{
		decision: decision
		dropped:  dropped
		held:     m.held
		deadline: decision.next_deadline_ms
		waiting:  m.held > 0
		fires:    m.fires
	}
}

fn gate_view(mut g Gate, step Step, now i64) !View {
	mut decision := Decision{}
	mut dropped := false
	match step.call {
		.trigger {
			decision = g.trigger(now)!
		}
		.tick {
			decision = g.tick(now)!
		}
		.flush {
			decision = g.flush(now)!
		}
		.cancel {
			dropped = g.cancel()!
		}
	}
	return View{
		decision: decision
		dropped:  dropped
		held:     g.pending_count()
		deadline: g.next_deadline_ms()
		waiting:  g.has_deadline() && g.is_pending()
		fires:    g.fire_count()
	}
}

// compare_all tries every sequence of depth steps and returns the first one that differs.
fn compare_all(gate Gate, model Model, steps []Step, depth int) !string {
	for step in steps {
		mut g := gate
		mut m := model
		got := gate_view(mut g, step, m.now + step.gap)!
		want := m.view(step)
		if got != want {
			return '${step.call} ${m.now}: got ${got}, want ${want}'
		}
		if depth > 1 {
			deeper := compare_all(g, m, steps, depth - 1)!
			if deeper != '' {
				return '${step.call} ${m.now}, ${deeper}'
			}
		}
	}
	return ''
}

// small_configs lists the six valid combinations of mode and edges with a delay of 3 ms, the
// debounces also with a max_wait_ms of 3, 4 and 5.
fn small_configs() []GateConfig {
	mut configs := []GateConfig{}
	for edges in 1 .. 4 {
		leading := edges != 2
		trailing := edges != 1
		configs << GateConfig{ mode: .throttle, delay_ms: 3, leading: leading, trailing: trailing }
		for wait in [i64(0), 3, 4, 5] {
			configs << GateConfig{
				delay_ms:    3
				max_wait_ms: wait
				leading:     leading
				trailing:    trailing
			}
		}
	}
	return configs
}

fn test_every_short_sequence_matches_the_model() {
	steps := [
		Step{ call: .trigger, gap: 0 },
		Step{ call: .trigger, gap: 1 },
		Step{ call: .trigger, gap: 2 },
		Step{ call: .trigger, gap: 3 },
		Step{ call: .trigger, gap: 6 },
		Step{ call: .tick, gap: 1 },
		Step{ call: .tick, gap: 3 },
		Step{ call: .flush, gap: 1 },
		Step{ call: .cancel, gap: 0 },
	]
	configs := small_configs()
	assert configs.len == 15
	for cfg in configs {
		g := new_gate(cfg)!
		m := Model{ cfg: cfg }
		difference := compare_all(g, m, steps, 5)!
		assert difference == ''
	}
}

// The same comparison over long sequences, from a fixed pseudo-random series. It also checks that
// every deadline is the first time at which a tick fires.
fn test_long_sequences_match_the_model() {
	calls := [Call.trigger, .trigger, .trigger, .trigger, .tick, .tick, .flush, .cancel]
	mut seed := u64(1)
	for cfg in small_configs() {
		mut g := new_gate(cfg)!
		mut m := Model{ cfg: cfg }
		mut difference := ''
		for _ in 0 .. 20_000 {
			seed = (seed * 48271) % 2147483647
			call := calls[int(seed % 8)]
			gap := if call == .cancel { i64(0) } else { i64((seed / 8) % 5) }
			step := Step{ call: call, gap: gap }
			got := gate_view(mut g, step, m.now + gap)!
			want := m.view(step)
			if got != want {
				difference = '${call} ${m.now}: got ${got}, want ${want}'
				break
			}
			if got.waiting {
				mut early := g
				mut on_time := g
				before := early.tick(got.deadline - 1)!
				due := on_time.tick(got.deadline)!
				if before.fire || !due.fire {
					difference = '${call} ${m.now}: ${got.deadline} is not when it first fires'
					break
				}
			}
		}
		assert difference == ''
	}
}

const pattern_ms = 11

// Bit t of a pattern is a trigger at t ms.
fn triggers_at(pattern u64, t int) bool {
	return t >= 0 && t < pattern_ms && (pattern >> t) & 1 == 1
}

// History is what came out of a gate that was ticked every millisecond.
struct History {
mut:
	fired_at     []i64
	merged       u64
	longest_hold i64
}

fn run_pattern(cfg GateConfig, pattern u64) !History {
	mut g := new_gate(cfg)!
	mut h := History{}
	mut held_since := i64(-1)
	for t in 0 .. pattern_ms + 10 {
		now := i64(t)
		ticked := g.tick(now)!
		if ticked.fire {
			h.fired_at << now
			h.merged += ticked.merged_count
			if now - held_since > h.longest_hold {
				h.longest_hold = now - held_since
			}
			held_since = -1
		}
		if triggers_at(pattern, t) {
			triggered := g.trigger(now)!
			if triggered.fire {
				h.fired_at << now
				h.merged += triggered.merged_count
			} else if held_since < 0 {
				held_since = now
			}
		}
	}
	return h
}

// With a tick every millisecond, the times of a debounce follow from the pattern alone.
fn test_debounce_fires_where_its_definition_says() {
	trailing := GateConfig{ delay_ms: 3 }
	leading := GateConfig{ delay_ms: 3, leading: true, trailing: false }
	for number in 0 .. 2048 {
		pattern := u64(number)
		mut after_pause := []i64{}
		mut before_burst := []i64{}
		for t in 0 .. pattern_ms + 10 {
			quiet := !triggers_at(pattern, t - 1) && !triggers_at(pattern, t - 2)
			if quiet && triggers_at(pattern, t - 3) {
				after_pause << i64(t)
			}
			if quiet && triggers_at(pattern, t) {
				before_burst << i64(t)
			}
		}
		last := run_pattern(trailing, pattern)!
		first := run_pattern(leading, pattern)!
		assert last.fired_at == after_pause
		assert first.fired_at == before_burst
	}
}

fn test_throttle_and_max_wait_keep_their_promises() {
	for cfg in small_configs() {
		if !cfg.trailing || (cfg.mode == .debounce && cfg.max_wait_ms == 0) {
			continue
		}
		longest := if cfg.mode == .throttle { cfg.delay_ms } else { cfg.max_wait_ms }
		for number in 0 .. 2048 {
			pattern := u64(number)
			mut triggers := u64(0)
			for t in 0 .. pattern_ms {
				if triggers_at(pattern, t) {
					triggers++
				}
			}
			h := run_pattern(cfg, pattern)!
			mut shortest := i64(1000)
			for i in 1 .. h.fired_at.len {
				gap := h.fired_at[i] - h.fired_at[i - 1]
				if gap < shortest {
					shortest = gap
				}
			}
			assert h.merged == triggers
			assert h.longest_hold <= longest
			assert cfg.mode == .debounce || shortest >= cfg.delay_ms
		}
	}
}
