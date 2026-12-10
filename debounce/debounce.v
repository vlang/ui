// Module debounce decides when a burst of triggers becomes one action. The caller passes in
// every timestamp, and each answer says whether to act now and when to ask again. It has no
// imports, no global state, no timers and no callbacks, so a test can replay any schedule.
module debounce

// max_delay_ms is the longest delay_ms, 24 hours.
pub const max_delay_ms = i64(86_400_000)

// max_wait_limit_ms is the longest max_wait_ms, 24 hours.
pub const max_wait_limit_ms = i64(86_400_000)

// Mode selects what a trigger does to the window that is already open.
pub enum Mode {
	debounce // Every trigger restarts the window, so it ends once the triggers pause.
	throttle // Triggers leave the window alone, so it ends delay_ms after it opened.
}

// GateConfig describes a Gate. new_gate checks it.
pub struct GateConfig {
pub:
	mode Mode = .debounce
	// The length of the window, from 1 to max_delay_ms.
	delay_ms i64
	// The longest a debounce holds back a steady stream of triggers, from delay_ms to
	// max_wait_limit_ms. 0 sets no limit, and a throttle accepts only 0.
	max_wait_ms i64
	// Fire at once on a trigger that opens a window.
	leading bool
	// Hold the triggers that did not fire and fire once for all of them at the deadline.
	// Without it they are dropped. At least one of leading and trailing must be set.
	trailing bool = true
}

// Decision is the answer to trigger, tick and flush.
pub struct Decision {
pub:
	// Run the action now.
	fire bool
	// Triggers are held, and tick(next_deadline_ms) will fire unless another call comes first.
	has_deadline bool
	// 0 without a deadline.
	next_deadline_ms i64
	// The number of triggers this fire stands for: 1 for a trigger that fires on its own, k for
	// k merged triggers, and 0 when fire is false. Dropped triggers are never counted.
	merged_count u64
}

// Gate is one debounce or throttle. Construct it with new_gate: Gate{} fails closed, and so
// does one decoded from JSON, which skips every field. It holds only plain values, so copies
// are independent.
pub struct Gate {
	initialized bool       @[skip]
	cfg         GateConfig @[skip]
mut:
	last_now_ms i64 @[skip]
	// A window is open before this time. Windows end at 1 or later, so 0 means that none is.
	window_end_ms i64 @[skip]
	// Ends the window early when max_wait_ms is set. It counts from the start of the window or
	// from the last fire in it, and triggers do not move it.
	wait_end_ms i64 @[skip]
	held        u64 @[skip]
	fires       u64 @[skip]
}

fn valid_mode(m Mode) bool {
	return m == .debounce || m == .throttle
}

// new_gate checks cfg and returns a Gate with no window open.
pub fn new_gate(cfg GateConfig) !Gate {
	if !valid_mode(cfg.mode) {
		return error('debounce: unknown mode')
	}
	if cfg.delay_ms < 1 || cfg.delay_ms > max_delay_ms {
		return error('debounce: delay_ms must be between 1 and ${max_delay_ms}')
	}
	if !cfg.leading && !cfg.trailing {
		return error('debounce: leading or trailing must be set')
	}
	if cfg.max_wait_ms != 0 {
		if cfg.mode == .throttle {
			return error('debounce: a throttle takes no max_wait_ms')
		}
		if cfg.max_wait_ms < cfg.delay_ms || cfg.max_wait_ms > max_wait_limit_ms {
			return error('debounce: max_wait_ms must be 0 or delay_ms to ${max_wait_limit_ms}')
		}
	}
	return Gate{
		initialized: true
		cfg:         cfg
	}
}

// trigger reports one input at now_ms. If held triggers are already due because no tick came in
// time, this trigger joins them and all of them fire at once. It fails near the end of the i64
// range, where a deadline could not be represented, and while max_u64 triggers are held, since
// merged_count could not include one more.
pub fn (mut g Gate) trigger(now_ms i64) !Decision {
	g.check_time(now_ms)!
	longest := if g.cfg.max_wait_ms > 0 { g.cfg.max_wait_ms } else { g.cfg.delay_ms }
	if now_ms > max_i64 - longest {
		return error('debounce: now_ms leaves no room for a deadline')
	}
	if g.held == max_u64 {
		return error('debounce: held trigger count reached limit')
	}
	g.last_now_ms = now_ms
	over := now_ms >= g.end_ms()
	if over {
		g.wait_end_ms = now_ms + g.cfg.max_wait_ms
	}
	if over || g.cfg.mode == .debounce {
		g.window_end_ms = now_ms + g.cfg.delay_ms
	}
	count := g.held + 1
	if over && (g.cfg.leading || g.held > 0) {
		return g.fire(count)
	}
	if g.cfg.trailing {
		g.held = count
	}
	return g.waiting()
}

// tick fires the held triggers once their deadline has come. Before that it changes nothing but
// the clock and returns the deadline again, so an early or extra tick is harmless.
pub fn (mut g Gate) tick(now_ms i64) !Decision {
	g.check_time(now_ms)!
	g.last_now_ms = now_ms
	if g.held == 0 || now_ms < g.end_ms() {
		return g.waiting()
	}
	if g.cfg.mode == .throttle {
		g.window_end_ms = add_capped(now_ms, g.cfg.delay_ms)
	}
	// When max_wait_ms cut a burst short, its window stays open and the wait starts again.
	g.wait_end_ms = add_capped(now_ms, g.cfg.max_wait_ms)
	return g.fire(g.held)
}

// flush fires the held triggers now instead of at their deadline. A debounce then has no window
// open, and a throttle starts a new one. Without held triggers it changes nothing but the clock.
pub fn (mut g Gate) flush(now_ms i64) !Decision {
	g.check_time(now_ms)!
	g.last_now_ms = now_ms
	if g.held == 0 {
		return g.waiting()
	}
	g.window_end_ms = if g.cfg.mode == .throttle {
		add_capped(now_ms, g.cfg.delay_ms)
	} else {
		i64(0)
	}
	return g.fire(g.held)
}

// cancel drops the held triggers, closes the window and reports whether any were held. The next
// trigger starts afresh, but time still cannot go back.
pub fn (mut g Gate) cancel() !bool {
	g.require_init()!
	had_held := g.held > 0
	g.held = 0
	g.window_end_ms = 0
	return had_held
}

// is_pending reports whether triggers are held for a later fire.
pub fn (g &Gate) is_pending() bool {
	return g.held > 0
}

// pending_count returns the number of held triggers.
pub fn (g &Gate) pending_count() u64 {
	return g.held
}

// has_deadline reports whether a tick is needed, which is the case while triggers are held.
pub fn (g &Gate) has_deadline() bool {
	return g.held > 0
}

// next_deadline_ms returns when the held triggers are due, or 0 when there are none. It stays in
// the past while a due tick is still missing.
pub fn (g &Gate) next_deadline_ms() i64 {
	return if g.held > 0 { g.end_ms() } else { i64(0) }
}

// fire_count returns how often the gate has fired and stops at max_u64. cancel does not reset it.
pub fn (g &Gate) fire_count() u64 {
	return g.fires
}

// config returns the configuration given to new_gate.
pub fn (g &Gate) config() GateConfig {
	return g.cfg
}

fn (g &Gate) require_init() ! {
	if !g.initialized {
		return error('debounce: construct the gate with new_gate')
	}
}

fn (g &Gate) check_time(now_ms i64) ! {
	g.require_init()!
	if now_ms < 0 {
		return error('debounce: now_ms must not be negative')
	}
	if now_ms < g.last_now_ms {
		return error('debounce: now_ms must not go back')
	}
}

fn (g &Gate) end_ms() i64 {
	if g.cfg.max_wait_ms > 0 && g.wait_end_ms < g.window_end_ms {
		return g.wait_end_ms
	}
	return g.window_end_ms
}

fn (g &Gate) waiting() Decision {
	return Decision{
		has_deadline:     g.has_deadline()
		next_deadline_ms: g.next_deadline_ms()
	}
}

fn (mut g Gate) fire(count u64) Decision {
	g.held = 0
	// Stopping at the maximum instead of failing keeps a due tick or flush from ever being refused.
	if g.fires < max_u64 {
		g.fires++
	}
	return Decision{
		fire:         true
		merged_count: count
	}
}

// A due fire must never fail, so its follow-up window is capped. The cap cannot shorten a later
// wait: trigger refuses every timestamp from there on.
fn add_capped(now_ms i64, span_ms i64) i64 {
	return if now_ms > max_i64 - span_ms { max_i64 } else { now_ms + span_ms }
}
