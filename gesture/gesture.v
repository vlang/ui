// Module gesture provides a deterministic, pure-V pointer gesture recognizer and
// simultaneous-gesture arbitrator (tap, double-tap, long-press, pan, and swipe) driven by
// explicit logical millisecond timestamps, using only stdlib math and zero global state.
module gesture

import math

// release_window_ms is how long after the last movement a release still keeps its velocity.
pub const release_window_ms = i64(50)

// Phase describes the lifecycle stage of an incoming pointer sample.
pub enum Phase {
	down
	move
	up
	cancel
}

// Kind identifies a semantic gesture family recognized by Recognizer.
pub enum Kind {
	tap
	double_tap
	long_press
	pan
	swipe
}

// State reports the lifecycle state of an emitted GestureEvent.
pub enum State {
	began
	changed
	ended
	cancelled
	recognized
}

// Direction classifies the dominant cardinal direction of a recognized swipe.
pub enum Direction {
	none
	left
	right
	up
	down
}

// PointerEvent is one deterministic pointer input sample with logical time_ms (>= 0).
pub struct PointerEvent {
pub:
	pointer_id int
	phase      Phase
	x          f64
	y          f64
	time_ms    i64
}

// Config configures geometric (pixels) and temporal (milliseconds) recognition thresholds.
pub struct Config {
pub:
	tap_slop               f64 = 10.0
	double_tap_interval_ms i64 = 300
	double_tap_distance    f64 = 24.0
	long_press_ms          i64 = 500
	pan_threshold          f64 = 10.0
	swipe_min_distance     f64 = 40.0
	swipe_max_ms           i64 = 300
}

// GestureEvent is a semantic gesture emitted by Recognizer.feed or Recognizer.tick.
// All floating-point fields (x, y, dx, dy, vx, vy) are guaranteed finite.
// vx and vy are in pixels per second. Pan uses the step from the previous sample time and swipe
// uses the whole gesture. A pan released without further movement keeps the velocity of its last
// movement for release_window_ms. Cancelled events and all other kinds report 0.0.
pub struct GestureEvent {
pub:
	kind        Kind
	state       State
	pointer_id  int
	x           f64
	y           f64
	dx          f64
	dy          f64
	vx          f64
	vy          f64
	direction   Direction
	tap_count   int
	duration_ms i64
}

// Recognizer arbitrates competing pointer gestures on a target using explicit logical time.
// It stores only values so copies can track separate interactions independently.
// Use new_recognizer to initialize the thresholds and enabled kinds.
pub struct Recognizer {
	cfg               Config
	initialized       bool
	enable_tap        bool
	enable_double_tap bool
	enable_long_press bool
	enable_pan        bool
	enable_swipe      bool
mut:
	clock_ms         i64 = -1
	active           bool
	pointer_id       int
	down_x           f64
	down_y           f64
	down_ms          i64
	last_x           f64
	last_y           f64
	last_motion_ms   i64 // The last sample that changed the position.
	base_x           f64 // The first sample at the latest sample time. Velocity is measured from it.
	base_y           f64
	base_ms          i64
	vel_x            f64 // The velocity of the last movement, or 0 after a pause.
	vel_y            f64
	moved_past_slop  bool
	pan_active       bool
	long_press_fired bool
	pending_taps     int
	last_tap_x       f64
	last_tap_y       f64
	last_tap_ms      i64
	last_tap_pointer int
}

// new_recognizer creates a validated Recognizer enabling the specified gesture kinds.
pub fn new_recognizer(cfg Config, kinds []Kind) !Recognizer {
	if kinds.len == 0 {
		return error('gesture: at least one gesture kind must be enabled')
	}
	if !is_pos_finite(cfg.tap_slop) || !is_pos_finite(cfg.double_tap_distance)
		|| !is_pos_finite(cfg.pan_threshold) || !is_pos_finite(cfg.swipe_min_distance) {
		return error('gesture: distance thresholds must be finite and positive')
	}
	if cfg.double_tap_interval_ms <= 0 || cfg.long_press_ms <= 0 || cfg.swipe_max_ms <= 0 {
		return error('gesture: time thresholds must be positive')
	}
	mut tap := false
	mut dtap := false
	mut lp := false
	mut pan := false
	mut swipe := false
	for k in kinds {
		match k {
			.tap { tap = true }
			.double_tap { dtap = true }
			.long_press { lp = true }
			.pan { pan = true }
			.swipe { swipe = true }
		}
	}
	return Recognizer{
		cfg:               cfg
		initialized:       true
		enable_tap:        tap
		enable_double_tap: dtap
		enable_long_press: lp
		enable_pan:        pan
		enable_swipe:      swipe
	}
}

// is_active reports whether a primary pointer interaction is currently in progress.
pub fn (r &Recognizer) is_active() bool {
	return r.active
}

// has_pending_tap reports whether a first tap is waiting for double-tap disambiguation.
pub fn (r &Recognizer) has_pending_tap() bool {
	return r.pending_taps > 0
}

// reset clears any in-flight pointer tracking, deferred tap, and logical clock state
// while preserving configuration and enabled kinds.
pub fn (mut r Recognizer) reset() ! {
	r.check_init()!
	r.clear_active()
	r.pending_taps = 0
	r.clock_ms = -1
}

// feed processes one pointer sample and returns all arbitrated GestureEvents produced.
// Logical timestamps must be non-negative and monotonically non-decreasing until reset.
// Secondary pointers are ignored while an active primary pointer interaction is in flight.
// Any invalid input or f64 delta/distance/velocity overflow returns an error without mutating state.
pub fn (mut r Recognizer) feed(ev PointerEvent) ![]GestureEvent {
	r.check_init()!
	if !is_finite(ev.x) || !is_finite(ev.y) {
		return error('gesture: pointer coordinates must be finite')
	}
	r.check_time(ev.time_ms)!
	if r.active && ev.pointer_id != r.pointer_id {
		r.clock_ms = ev.time_ms
		return []GestureEvent{}
	}
	mut out := []GestureEvent{}
	match ev.phase {
		.down {
			if r.active {
				return error('gesture: duplicate down for already active pointer')
			}
			// Check distance first so overflow leaves the clock and pending tap intact.
			mut flush_pending := false
			if r.pending_taps == 1 {
				tap_dist := safe_dist(ev.x, ev.y, r.last_tap_x, r.last_tap_y)!
				flush_pending = ev.pointer_id != r.last_tap_pointer
					|| ev.time_ms - r.last_tap_ms > r.cfg.double_tap_interval_ms
					|| tap_dist > r.cfg.double_tap_distance
			}
			r.clock_ms = ev.time_ms
			if flush_pending {
				r.flush_pending_tap(mut out)
			}
			r.active = true
			r.pointer_id = ev.pointer_id
			r.down_x = ev.x
			r.down_y = ev.y
			r.down_ms = ev.time_ms
			r.last_x = ev.x
			r.last_y = ev.y
			r.last_motion_ms = ev.time_ms
			r.base_x = ev.x
			r.base_y = ev.y
			r.base_ms = ev.time_ms
			r.vel_x = 0.0
			r.vel_y = 0.0
			r.moved_past_slop = false
			r.pan_active = false
			r.long_press_fired = false
		}
		.move {
			if !r.active {
				r.clock_ms = ev.time_ms
				return out
			}
			dx := ev.x - r.down_x
			dy := ev.y - r.down_y
			dist := safe_hypot(dx, dy)!
			vx, vy := r.step_velocity(ev)!
			r.clock_ms = ev.time_ms
			r.track_velocity(ev, vx, vy)
			r.last_x = ev.x
			r.last_y = ev.y
			if dist > r.cfg.tap_slop {
				r.moved_past_slop = true
				r.flush_pending_tap(mut out)
			}
			if r.enable_pan && !r.long_press_fired {
				if !r.pan_active && dist >= r.cfg.pan_threshold {
					r.pan_active = true
					r.flush_pending_tap(mut out)
					out << pan_event(.began, ev.pointer_id, ev.x, ev.y, dx, dy, vx, vy, 0)
				} else if r.pan_active {
					out << pan_event(.changed, ev.pointer_id, ev.x, ev.y, dx, dy, vx, vy, 0)
				}
			}
		}
		.up {
			if !r.active {
				r.clock_ms = ev.time_ms
				return out
			}
			dx := ev.x - r.down_x
			dy := ev.y - r.down_y
			dist := safe_hypot(dx, dy)!
			dur := ev.time_ms - r.down_ms
			vx, vy := calc_velocity(dx, dy, dur)!
			step_vx, step_vy := r.release_velocity(ev)!
			tap_dist := if r.pending_taps == 1 {
				safe_dist(ev.x, ev.y, r.last_tap_x, r.last_tap_y)!
			} else {
				0.0
			}
			r.clock_ms = ev.time_ms
			if dist > r.cfg.tap_slop {
				r.moved_past_slop = true
			}
			was_pan := r.pan_active
			was_lp := r.long_press_fired
			was_slop := r.moved_past_slop
			r.clear_active()
			if was_lp {
				out << lp_event(.ended, ev.pointer_id, ev.x, ev.y, dur)
				return out
			}
			is_swipe := r.enable_swipe && dist >= r.cfg.swipe_min_distance
				&& dur <= r.cfg.swipe_max_ms
			if was_pan || was_slop || is_swipe {
				r.flush_pending_tap(mut out)
			}
			if was_pan {
				out << pan_event(.ended, ev.pointer_id, ev.x, ev.y, dx, dy, step_vx, step_vy, dur)
			}
			if is_swipe {
				out << GestureEvent{
					kind:        .swipe
					state:       .recognized
					pointer_id:  ev.pointer_id
					x:           ev.x
					y:           ev.y
					dx:          dx
					dy:          dy
					vx:          vx
					vy:          vy
					direction:   classify_direction(dx, dy)
					duration_ms: dur
				}
				return out
			}
			if !was_pan && !was_slop {
				if r.enable_double_tap && r.pending_taps == 1
					&& ev.pointer_id == r.last_tap_pointer
					&& ev.time_ms - r.last_tap_ms <= r.cfg.double_tap_interval_ms
					&& tap_dist <= r.cfg.double_tap_distance {
					r.pending_taps = 0
					out << tap_event(.double_tap, ev.pointer_id, ev.x, ev.y, 2)
				} else if r.enable_double_tap {
					r.flush_pending_tap(mut out)
					r.pending_taps = 1
					r.last_tap_x = ev.x
					r.last_tap_y = ev.y
					r.last_tap_ms = ev.time_ms
					r.last_tap_pointer = ev.pointer_id
				} else if r.enable_tap {
					out << tap_event(.tap, ev.pointer_id, ev.x, ev.y, 1)
				}
			}
		}
		.cancel {
			r.clock_ms = ev.time_ms
			if !r.active {
				return out
			}
			was_pan := r.pan_active
			was_lp := r.long_press_fired
			pid := r.pointer_id
			lx := r.last_x
			ly := r.last_y
			dx := lx - r.down_x
			dy := ly - r.down_y
			dur := ev.time_ms - r.down_ms
			r.clear_active()
			r.flush_pending_tap(mut out)
			if was_lp {
				out << lp_event(.cancelled, pid, lx, ly, dur)
			}
			if was_pan {
				out << pan_event(.cancelled, pid, lx, ly, dx, dy, 0.0, 0.0, dur)
			}
		}
	}
	return out
}

// tick advances logical time to now_ms without perturbing pointer step velocity,
// firing long-press recognition or flushing a deferred single tap once its window expires.
pub fn (mut r Recognizer) tick(now_ms i64) ![]GestureEvent {
	r.check_init()!
	r.check_time(now_ms)!
	r.clock_ms = now_ms
	mut out := []GestureEvent{}
	if r.active && r.enable_long_press && !r.long_press_fired && !r.pan_active
		&& !r.moved_past_slop && now_ms - r.down_ms >= r.cfg.long_press_ms {
		r.long_press_fired = true
		r.flush_pending_tap(mut out)
		out << lp_event(.recognized, r.pointer_id, r.down_x, r.down_y, now_ms - r.down_ms)
	}
	if r.pending_taps == 1 && now_ms - r.last_tap_ms > r.cfg.double_tap_interval_ms {
		r.flush_pending_tap(mut out)
	}
	return out
}

// step_velocity measures from the first sample at the previous sample time. Samples that share a
// millisecond have no velocity of their own, so they repeat the current one.
fn (r &Recognizer) step_velocity(ev PointerEvent) !(f64, f64) {
	dt := ev.time_ms - r.base_ms
	vx, vy := calc_velocity(ev.x - r.base_x, ev.y - r.base_y, dt)!
	if dt <= 0 {
		return r.vel_x, r.vel_y
	}
	return vx, vy
}

// release_velocity is the step velocity if the release itself moves. Backends usually repeat the
// last position instead, which keeps the velocity of the last movement unless a pause came between.
fn (r &Recognizer) release_velocity(ev PointerEvent) !(f64, f64) {
	if ev.x != r.last_x || ev.y != r.last_y {
		return r.step_velocity(ev)!
	}
	if ev.time_ms - r.last_motion_ms <= release_window_ms {
		return r.vel_x, r.vel_y
	}
	return 0.0, 0.0
}

// track_velocity updates the velocity state for a move, before last_x and last_y change.
fn (mut r Recognizer) track_velocity(ev PointerEvent, vx f64, vy f64) {
	if ev.x != r.last_x || ev.y != r.last_y {
		r.last_motion_ms = ev.time_ms
		r.vel_x = vx
		r.vel_y = vy
	} else if ev.time_ms - r.last_motion_ms > release_window_ms {
		r.vel_x = 0.0
		r.vel_y = 0.0
	}
	if ev.time_ms > r.base_ms {
		r.base_x = ev.x
		r.base_y = ev.y
		r.base_ms = ev.time_ms
	}
}

fn (mut r Recognizer) flush_pending_tap(mut out []GestureEvent) {
	if r.pending_taps == 1 {
		r.pending_taps = 0
		if r.enable_tap {
			out << tap_event(.tap, r.last_tap_pointer, r.last_tap_x, r.last_tap_y, 1)
		}
	}
}

fn tap_event(kind Kind, pid int, x f64, y f64, count int) GestureEvent {
	return GestureEvent{
		kind:       kind
		state:      .recognized
		pointer_id: pid
		x:          x
		y:          y
		tap_count:  count
	}
}

fn lp_event(state State, pid int, x f64, y f64, dur i64) GestureEvent {
	return GestureEvent{
		kind:        .long_press
		state:       state
		pointer_id:  pid
		x:           x
		y:           y
		duration_ms: dur
	}
}

fn pan_event(state State, pid int, x f64, y f64, dx f64, dy f64, vx f64, vy f64, dur i64) GestureEvent {
	return GestureEvent{
		kind:        .pan
		state:       state
		pointer_id:  pid
		x:           x
		y:           y
		dx:          dx
		dy:          dy
		vx:          vx
		vy:          vy
		duration_ms: dur
	}
}

fn (r &Recognizer) check_init() ! {
	if !r.initialized {
		return error('gesture: recognizer must be created with new_recognizer')
	}
}

fn (r &Recognizer) check_time(ms i64) ! {
	if ms < 0 {
		return error('gesture: time_ms must be non-negative')
	}
	if r.clock_ms >= 0 && ms < r.clock_ms {
		return error('gesture: time_ms must not move backward')
	}
}

fn (mut r Recognizer) clear_active() {
	r.active = false
	r.pan_active = false
	r.long_press_fired = false
	r.moved_past_slop = false
}

fn is_finite(v f64) bool {
	return !math.is_nan(v) && !math.is_inf(v, 0)
}

fn is_pos_finite(v f64) bool {
	return is_finite(v) && v > 0.0
}

fn safe_hypot(dx f64, dy f64) !f64 {
	if !is_finite(dx) || !is_finite(dy) {
		return error('gesture: coordinate delta overflowed f64')
	}
	d := math.hypot(dx, dy)
	if !is_finite(d) {
		return error('gesture: coordinate distance overflowed f64')
	}
	return d
}

fn safe_dist(ax f64, ay f64, bx f64, by f64) !f64 {
	return safe_hypot(ax - bx, ay - by)
}

fn calc_velocity(dx f64, dy f64, dt_ms i64) !(f64, f64) {
	if !is_finite(dx) || !is_finite(dy) {
		return error('gesture: coordinate delta overflowed f64')
	}
	if dt_ms <= 0 {
		return 0.0, 0.0
	}
	dt_s := f64(dt_ms) / 1000.0
	vx := dx / dt_s
	vy := dy / dt_s
	if !is_finite(vx) || !is_finite(vy) {
		return error('gesture: velocity overflowed f64')
	}
	return vx, vy
}

// classify_direction breaks ties horizontally so diagonal swipes have a stable direction.
fn classify_direction(dx f64, dy f64) Direction {
	if math.abs(dx) >= math.abs(dy) {
		return if dx >= 0.0 { .right } else { .left }
	}
	return if dy >= 0.0 { .down } else { .up }
}
