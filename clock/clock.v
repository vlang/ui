// Module clock provides a deterministic virtual clock with one-shot, debounced,
// and throttled timers plus a bounded fixed-rate step domain, with zero imports
// and zero global mutable state.
module clock

pub const max_timers = 4096
pub const max_catch_up_steps = 4096

// TimerEvent describes one due timer fired by VirtualClock.
pub struct TimerEvent {
pub:
	id           u64
	key          string
	payload      string
	scheduled_ms i64
	fired_ms     i64
}

// ThrottleResult reports whether throttle fired immediately on the leading edge
// (fired == true, event populated) or scheduled/coalesced a trailing timer (trailing_id set).
pub struct ThrottleResult {
pub:
	fired       bool
	event       TimerEvent
	trailing_id u64
}

struct PendingTimer {
	id          u64
	key         string
	payload     string
	deadline_ms i64
	is_throttle bool
	interval_ms i64
}

// VirtualClock schedules and fires deterministic logical-time timers without OS threads.
// The zero value starts at 0 ms. Mutations copy on write to keep value copies independent.
pub struct VirtualClock {
mut:
	now            i64
	next_id        u64
	timers         []PendingTimer
	throttle_until map[string]i64
}

// new_clock creates a VirtualClock initialized at non-negative start_ms.
pub fn new_clock(start_ms i64) !VirtualClock {
	if start_ms < 0 { return error('clock: start_ms must be non-negative') }
	return VirtualClock{ now: start_ms }
}

// now_ms returns the current logical time in milliseconds.
pub fn (c &VirtualClock) now_ms() i64 {
	return c.now
}

// pending_len returns the number of scheduled timers awaiting execution.
pub fn (c &VirtualClock) pending_len() int {
	return c.timers.len
}

// next_deadline returns the earliest pending timer deadline, or none if empty.
pub fn (c &VirtualClock) next_deadline() ?i64 {
	if c.timers.len == 0 { return none }
	mut earliest := c.timers[0].deadline_ms
	for t in c.timers[1..] {
		if t.deadline_ms < earliest { earliest = t.deadline_ms }
	}
	return earliest
}

// after schedules a one-shot timer firing at now_ms() + delay_ms and returns its id.
pub fn (mut c VirtualClock) after(delay_ms i64, key string, payload string) !u64 {
	validate_delay(c.now, delay_ms)!
	validate_key_payload(key, false, payload)!
	if c.timers.len >= max_timers {
		return error('clock: exceeds ${max_timers} pending timers')
	}
	id := c.alloc_id()!
	mut next := c.timers.clone()
	next << PendingTimer{ id: id, key: key, payload: payload, deadline_ms: c.now + delay_ms }
	c.timers = next
	return id
}

// debounce schedules or replaces pending timers for non-empty key at now_ms() + delay_ms.
pub fn (mut c VirtualClock) debounce(delay_ms i64, key string, payload string) !u64 {
	validate_delay(c.now, delay_ms)!
	validate_key_payload(key, true, payload)!
	mut kept := c.timers.filter(it.key != key)
	if kept.len >= max_timers {
		return error('clock: exceeds ${max_timers} pending timers')
	}
	id := c.alloc_id()!
	kept << PendingTimer{ id: id, key: key, payload: payload, deadline_ms: c.now + delay_ms }
	c.timers = kept
	return id
}

// throttle enforces leading-plus-trailing rate limiting for non-empty key over interval_ms.
// The leading call fires immediately. During cooldown, keeping the latest payload in one
// trailing timer preserves the most recent input without firing before the cooldown boundary.
pub fn (mut c VirtualClock) throttle(interval_ms i64, key string, payload string) !ThrottleResult {
	if interval_ms <= 0 { return error('clock: interval_ms must be positive') }
	validate_key_payload(key, true, payload)!
	until := c.throttle_until[key] or { i64(-1) }
	if until <= c.now {
		if c.now > max_i64 - interval_ms {
			return error('clock: interval_ms causes i64 overflow')
		}
		mut active := if c.throttle_until.len >= max_timers {
			prune_throttle_map(c.throttle_until, c.now)
		} else {
			c.throttle_until.clone()
		}
		if active.len >= max_timers {
			return error('clock: exceeds ${max_timers} active throttle keys')
		}
		id := c.alloc_id()!
		active[key] = c.now + interval_ms
		c.throttle_until = active
		return ThrottleResult{
			fired: true
			event: TimerEvent{ id: id, key: key, payload: payload, scheduled_ms: c.now, fired_ms: c.now }
		}
	}
	mut kept := c.timers.filter(!(it.is_throttle && it.key == key))
	if kept.len >= max_timers {
		return error('clock: exceeds ${max_timers} pending timers')
	}
	id := c.alloc_id()!
	kept << PendingTimer{ id: id, key: key, payload: payload, deadline_ms: until, is_throttle: true, interval_ms: interval_ms }
	c.timers = kept
	return ThrottleResult{ trailing_id: id }
}

// cancel removes the pending timer with id and reports whether one was removed.
pub fn (mut c VirtualClock) cancel(id u64) bool {
	kept := c.timers.filter(it.id != id)
	if kept.len == c.timers.len { return false }
	c.timers = if kept.len == 0 { []PendingTimer{} } else { kept }
	return true
}

// cancel_key removes all pending timers matching key and returns how many were removed.
pub fn (mut c VirtualClock) cancel_key(key string) int {
	if key == '' { return 0 }
	kept := c.timers.filter(it.key != key)
	removed := c.timers.len - kept.len
	if removed > 0 {
		c.timers = if kept.len == 0 { []PendingTimer{} } else { kept }
	}
	return removed
}

// advance advances logical time by non-negative delta_ms and returns all due events
// sorted deterministically by (scheduled_ms, id).
pub fn (mut c VirtualClock) advance(delta_ms i64) ![]TimerEvent {
	if delta_ms < 0 || c.now > max_i64 - delta_ms {
		return error('clock: delta_ms must be non-negative without i64 overflow')
	}
	return c.advance_to(c.now + delta_ms)
}

// advance_to moves logical time forward to target_ms and returns all due events
// sorted deterministically by (scheduled_ms, id).
pub fn (mut c VirtualClock) advance_to(target_ms i64) ![]TimerEvent {
	if target_ms < c.now {
		return error('clock: logical time cannot move backwards')
	}
	mut due := []PendingTimer{}
	mut remain := []PendingTimer{}
	for t in c.timers {
		if t.deadline_ms <= target_ms { due << t } else { remain << t }
	}
	sort_due_timers(mut due)
	mut next_map := if c.throttle_until.len > 0 {
		prune_throttle_map(c.throttle_until, target_ms)
	} else {
		map[string]i64{}
	}
	mut events := []TimerEvent{cap: due.len}
	for t in due {
		if t.is_throttle {
			next_until := if t.deadline_ms > max_i64 - t.interval_ms {
				max_i64
			} else {
				t.deadline_ms + t.interval_ms
			}
			if next_until > target_ms {
				next_map[t.key] = next_until
			}
		}
		events << TimerEvent{
			id:           t.id
			key:          t.key
			payload:      t.payload
			scheduled_ms: t.deadline_ms
			fired_ms:     target_ms
		}
	}
	c.now = target_ms
	c.timers = if remain.len == 0 { []PendingTimer{} } else { remain }
	c.throttle_until = if next_map.len == 0 { map[string]i64{} } else { next_map }
	return events
}

fn timer_less(a PendingTimer, b PendingTimer) bool {
	return if a.deadline_ms != b.deadline_ms { a.deadline_ms < b.deadline_ms } else { a.id < b.id }
}

fn sift_down_timers(mut a []PendingTimer, start int, end int) {
	mut root := start
	for root * 2 + 1 < end {
		mut child := root * 2 + 1
		if child + 1 < end && timer_less(a[child], a[child + 1]) { child++ }
		if !timer_less(a[root], a[child]) { return }
		a[root], a[child] = a[child], a[root]
		root = child
	}
}

fn sort_due_timers(mut a []PendingTimer) {
	if a.len < 2 { return }
	for i := a.len / 2 - 1; i >= 0; i-- { sift_down_timers(mut a, i, a.len) }
	for end := a.len - 1; end > 0; end-- {
		a[0], a[end] = a[end], a[0]
		sift_down_timers(mut a, 0, end)
	}
}

// step_next jumps directly to the earliest pending deadline and fires all timers due there.
pub fn (mut c VirtualClock) step_next() []TimerEvent {
	target := c.next_deadline() or { return []TimerEvent{} }
	return c.advance_to(target) or { []TimerEvent{} }
}

fn (mut c VirtualClock) alloc_id() !u64 {
	if c.next_id == max_u64 { return error('clock: timer id space exhausted') }
	c.next_id++
	return c.next_id
}

fn prune_throttle_map(src map[string]i64, now i64) map[string]i64 {
	mut out := map[string]i64{}
	for k, until in src {
		if until > now { out[k] = until }
	}
	return out
}

fn validate_delay(now i64, delay_ms i64) ! {
	if delay_ms < 0 || now > max_i64 - delay_ms {
		return error('clock: delay_ms must be non-negative without i64 overflow')
	}
}

fn validate_key_payload(key string, require_key bool, payload string) ! {
	if (require_key && key == '') || (key != '' && !utf8_valid(key, false, false)) {
		return error('clock: timer key must be valid UTF-8 without whitespace or controls')
	}
	if !utf8_valid(payload, true, true) {
		return error('clock: timer payload must be valid UTF-8 without disallowed controls')
	}
}

// FixedStepBatch holds the bounded newest suffix of due fixed-rate timestamps plus dropped count.
pub struct FixedStepBatch {
pub:
	steps_ms      []i64
	dropped_steps u64
}

// FixedRateDomain tracks a monotonic fixed-period step grid with bounded catch-up so long
// pauses count dropped steps explicitly instead of triggering unbounded catch-up spirals.
pub struct FixedRateDomain {
	period_ms    i64
	max_catch_up int
mut:
	last_grid_ms   i64
	last_driver_ms i64
}

// new_fixed_rate validates period_ms (> 0), max_catch_up (0..max_catch_up_steps), and origin_ms (>= 0).
pub fn new_fixed_rate(period_ms i64, max_catch_up int, origin_ms i64) !FixedRateDomain {
	if period_ms <= 0 || origin_ms < 0 || max_catch_up < 0 || max_catch_up > max_catch_up_steps {
		return error('clock: fixed rate requires positive period, non-negative origin, and catch-up in 0..${max_catch_up_steps}')
	}
	return FixedRateDomain{
		period_ms:      period_ms
		max_catch_up:   max_catch_up
		last_grid_ms:   origin_ms
		last_driver_ms: origin_ms
	}
}

// last_grid_ms returns the last emitted or dropped grid timestamp.
pub fn (d &FixedRateDomain) last_grid_ms() i64 {
	return d.last_grid_ms
}

// drain advances the fixed-rate domain to at_ms and returns at most max_catch_up newest steps.
pub fn (mut d FixedRateDomain) drain(at_ms i64) !FixedStepBatch {
	if d.period_ms <= 0 {
		return error('clock: fixed-rate domain must be created with new_fixed_rate')
	}
	if at_ms < d.last_driver_ms {
		return error('clock: rate driver time cannot move backwards')
	}
	due := (at_ms - d.last_grid_ms) / d.period_ms
	count := if due > i64(d.max_catch_up) { d.max_catch_up } else { int(due) }
	mut steps := []i64{cap: count}
	for i in 0 .. count {
		steps << d.last_grid_ms + (due - i64(count) + 1 + i64(i)) * d.period_ms
	}
	d.last_grid_ms += due * d.period_ms
	d.last_driver_ms = at_ms
	return FixedStepBatch{
		steps_ms:      steps
		dropped_steps: u64(due - i64(count))
	}
}

fn utf8_valid(s string, allow_space bool, allow_multiline bool) bool {
	mut i := 0
	for i < s.len {
		c := s[i]
		is_ml := allow_multiline && (c == `\t` || c == `\n` || c == `\r`)
		if (!is_ml && c < 0x20) || c == 0x7f || (!allow_space && c == ` `) { return false }
		if c == 0xc2 && i + 1 < s.len && s[i + 1] >= 0x80 && s[i + 1] <= 0x9f { return false }
		n := if c < 0x80 { 0 } else { utf8_char_len(c) - 1 }
		b := if n > 0 && i + 1 < s.len { s[i + 1] } else { u8(0x80) }
		if (c >= 0x80 && c < 0xc2) || c > 0xf4 || i + n >= s.len || (c == 0xe0 && b < 0xa0)
			|| (c == 0xed && b > 0x9f) || (c == 0xf0 && b < 0x90) || (c == 0xf4 && b > 0x8f)
			|| (n > 0 && s[i + 1..i + n + 1].bytes().any(it & 0xc0 != 0x80)) {
			return false
		}
		if !allow_space && ((n == 1 && c == 0xc2 && b == 0xa0)
			|| (n == 2 && is_unicode_ws3(c, b, s[i + 2]))) {
			return false
		}
		i += n + 1
	}
	return true
}

fn is_unicode_ws3(c u8, b u8, b2 u8) bool {
	return (c == 0xe1 && b == 0x9a && b2 == 0x80) || (c == 0xe2 && b == 0x81 && b2 == 0x9f)
		|| (c == 0xe3 && b == 0x80 && b2 == 0x80)
		|| (c == 0xe2 && b == 0x80 && ((b2 >= 0x80 && b2 <= 0x8a) || b2 in [u8(0xa8), 0xa9, 0xaf]))
}
