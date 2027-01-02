module gesture

import math

fn approx(a f64, b f64, eps f64) bool {
	return math.abs(a - b) <= eps
}

fn test_tap_double_tap_disambiguation_and_pointer_isolation() {
	// Single-tap only fires immediately on up without waiting for tick.
	mut tap_only := new_recognizer(Config{}, [.tap])!
	assert tap_only.feed(PointerEvent{ pointer_id: 1, phase: .move, x: 0, y: 0, time_ms: 50 })!.len == 0
	assert tap_only.feed(PointerEvent{ pointer_id: 1, phase: .up, x: 0, y: 0, time_ms: 60 })!.len == 0
	assert tap_only.feed(PointerEvent{ pointer_id: 1, phase: .cancel, x: 0, y: 0, time_ms: 70 })!.len == 0
	assert tap_only.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 10, y: 10, time_ms: 100 })!.len == 0
	assert tap_only.is_active()
	// Secondary pointer is ignored while primary pointer is active.
	assert tap_only.feed(PointerEvent{ pointer_id: 2, phase: .down, x: 500, y: 500, time_ms: 110 })!.len == 0
	assert tap_only.feed(PointerEvent{ pointer_id: 2, phase: .up, x: 500, y: 500, time_ms: 120 })!.len == 0
	ev1 := tap_only.feed(PointerEvent{ pointer_id: 1, phase: .up, x: 14, y: 13, time_ms: 130 })!
	assert ev1.len == 1 && ev1[0].kind == .tap && ev1[0].state == .recognized && ev1[0].tap_count == 1
	assert !tap_only.is_active()

	// Moving out past tap_slop then returning inside slop before up suppresses tap.
	_ = tap_only.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 20, y: 20, time_ms: 200 })!
	_ = tap_only.feed(PointerEvent{ pointer_id: 1, phase: .move, x: 35, y: 20, time_ms: 210 })!
	_ = tap_only.feed(PointerEvent{ pointer_id: 1, phase: .move, x: 20, y: 20, time_ms: 220 })!
	assert tap_only.feed(PointerEvent{ pointer_id: 1, phase: .up, x: 20, y: 20, time_ms: 230 })!.len == 0

	// Double-tap only (without .tap) stays silent when the pending window expires.
	mut dt_only := new_recognizer(Config{}, [.double_tap])!
	_ = dt_only.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 10, y: 10, time_ms: 10 })!
	assert dt_only.feed(PointerEvent{ pointer_id: 1, phase: .up, x: 10, y: 10, time_ms: 20 })!.len == 0
	assert dt_only.has_pending_tap()
	assert dt_only.tick(400)!.len == 0
	assert !dt_only.has_pending_tap()

	// Tap + double_tap defers single tap until double_tap_interval_ms expires.
	mut both := new_recognizer(Config{}, [.tap, .double_tap, .long_press, .swipe])!
	_ = both.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 50, y: 50, time_ms: 100 })!
	assert both.feed(PointerEvent{ pointer_id: 1, phase: .up, x: 52, y: 51, time_ms: 140 })!.len == 0
	assert both.has_pending_tap()
	// Value copy isolates pending tap and subsequent interactions.
	mut branch := both
	assert both.tick(440)!.len == 0 // 440 - 140 == 300 (boundary still open)
	flushed := both.tick(441)!
	assert flushed.len == 1 && flushed[0].kind == .tap && flushed[0].tap_count == 1
	assert !both.has_pending_tap()

	// On the isolated branch, a second tap at exact distance/time boundary emits double_tap.
	assert branch.has_pending_tap()
	assert branch.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 76, y: 51, time_ms: 250 })!.len == 0
	dt := branch.feed(PointerEvent{ pointer_id: 1, phase: .up, x: 76, y: 51, time_ms: 440 })!
	assert dt.len == 1 && dt[0].kind == .double_tap && dt[0].state == .recognized && dt[0].tap_count == 2
	assert !branch.has_pending_tap()
	assert branch.tick(1000)!.len == 0

	// Different pointer_id or distant down flushes prior single tap without merging.
	_ = branch.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 50, y: 50, time_ms: 1100 })!
	_ = branch.feed(PointerEvent{ pointer_id: 1, phase: .up, x: 50, y: 50, time_ms: 1120 })!
	flushed_diff := branch.feed(PointerEvent{ pointer_id: 2, phase: .down, x: 50, y: 50, time_ms: 1150 })!
	assert flushed_diff.len == 1 && flushed_diff[0].kind == .tap && flushed_diff[0].pointer_id == 1
	_ = branch.feed(PointerEvent{ pointer_id: 2, phase: .up, x: 50, y: 50, time_ms: 1180 })!
	flushed_far := branch.feed(PointerEvent{ pointer_id: 2, phase: .down, x: 100, y: 50, time_ms: 1200 })!
	assert flushed_far.len == 1 && flushed_far[0].kind == .tap && flushed_far[0].pointer_id == 2
	_ = branch.feed(PointerEvent{ pointer_id: 2, phase: .up, x: 100, y: 50, time_ms: 1210 })!
	assert branch.has_pending_tap()

	// Second press releasing after interval flushes tap 1 and queues tap 2.
	branch.reset()!
	_ = branch.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 20, y: 20, time_ms: 0 })!
	_ = branch.feed(PointerEvent{ pointer_id: 1, phase: .up, x: 20, y: 20, time_ms: 20 })!
	_ = branch.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 20, y: 20, time_ms: 100 })!
	late_up := branch.feed(PointerEvent{ pointer_id: 1, phase: .up, x: 20, y: 20, time_ms: 350 })!
	assert late_up.len == 1 && late_up[0].kind == .tap && late_up[0].tap_count == 1
	assert branch.has_pending_tap()

	// Release must check slop because there may have been no intervening move sample.
	_ = branch.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 20, y: 20, time_ms: 400 })!
	slop_up := branch.feed(PointerEvent{ pointer_id: 1, phase: .up, x: 35, y: 20, time_ms: 420 })!
	assert slop_up.len == 1 && slop_up[0].kind == .tap && slop_up[0].tap_count == 1
	assert !branch.has_pending_tap()

	// Second press becoming a long press flushes pending tap before emitting long_press.
	_ = branch.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 20, y: 20, time_ms: 500 })!
	_ = branch.feed(PointerEvent{ pointer_id: 1, phase: .up, x: 20, y: 20, time_ms: 520 })!
	_ = branch.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 20, y: 20, time_ms: 600 })!
	lp_flush := branch.tick(1100)!
	assert lp_flush.len == 2 && lp_flush[0].kind == .tap && lp_flush[1].kind == .long_press
	assert !branch.has_pending_tap()
	_ = branch.feed(PointerEvent{ pointer_id: 1, phase: .up, x: 20, y: 20, time_ms: 1120 })!

	// Cancelling a second press flushes the already-completed pending first tap.
	_ = branch.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 20, y: 20, time_ms: 1200 })!
	_ = branch.feed(PointerEvent{ pointer_id: 1, phase: .up, x: 20, y: 20, time_ms: 1220 })!
	_ = branch.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 20, y: 20, time_ms: 1250 })!
	cancel_flush := branch.feed(PointerEvent{ pointer_id: 1, phase: .cancel, x: 20, y: 20, time_ms: 1260 })!
	assert cancel_flush.len == 1 && cancel_flush[0].kind == .tap
	assert !branch.has_pending_tap()

	// Tick can expire the pending tap during a second press, which then starts a new tap sequence.
	mut held := new_recognizer(Config{}, [.tap, .double_tap])!
	_ = held.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 20, y: 20, time_ms: 0 })!
	_ = held.feed(PointerEvent{ pointer_id: 1, phase: .up, x: 20, y: 20, time_ms: 20 })!
	_ = held.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 20, y: 20, time_ms: 100 })!
	assert held.tick(320)!.len == 0 && held.has_pending_tap()
	expired := held.tick(321)!
	assert expired.len == 1 && expired[0].kind == .tap && expired[0].tap_count == 1
	assert !held.has_pending_tap() && held.is_active()
	assert held.feed(PointerEvent{ pointer_id: 1, phase: .up, x: 20, y: 20, time_ms: 340 })!.len == 0
	assert held.has_pending_tap()

	// A second down after the interval, with no tick between, flushes the first tap on that down.
	late_down := held.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 20, y: 20, time_ms: 641 })!
	assert late_down.len == 1 && late_down[0].kind == .tap && late_down[0].tap_count == 1
	assert !held.has_pending_tap() && held.is_active()

	// A second press becoming a pan emits the pending tap before pan began, at pan_threshold and past tap_slop.
	for pan_x in [10.0, 20.0] {
		mut tap_pan := new_recognizer(Config{}, [.tap, .double_tap, .pan])!
		_ = tap_pan.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 0, y: 0, time_ms: 0 })!
		_ = tap_pan.feed(PointerEvent{ pointer_id: 1, phase: .up, x: 0, y: 0, time_ms: 20 })!
		_ = tap_pan.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 0, y: 0, time_ms: 100 })!
		order := tap_pan.feed(PointerEvent{ pointer_id: 1, phase: .move, x: pan_x, y: 0, time_ms: 120 })!
		assert order.len == 2 && order[0].kind == .tap && order[1].kind == .pan && order[1].state == .began
		assert !tap_pan.has_pending_tap()
	}

	// Without pan enabled, a second press moving past tap_slop flushes the pending tap on that move.
	held.reset()!
	_ = held.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 0, y: 0, time_ms: 0 })!
	_ = held.feed(PointerEvent{ pointer_id: 1, phase: .up, x: 0, y: 0, time_ms: 20 })!
	_ = held.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 0, y: 0, time_ms: 100 })!
	slop_move := held.feed(PointerEvent{ pointer_id: 1, phase: .move, x: 20, y: 0, time_ms: 120 })!
	assert slop_move.len == 1 && slop_move[0].kind == .tap
	assert !held.has_pending_tap()
}

fn test_pan_swipe_directions_long_press_and_cancel() {
	mut rec := new_recognizer(Config{}, [.tap, .long_press, .pan, .swipe])!

	// Step velocity comes from input samples. With equal timestamps it is held.
	_ = rec.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 100, y: 100, time_ms: 1000 })!
	assert rec.feed(PointerEvent{ pointer_id: 1, phase: .move, x: 105, y: 100, time_ms: 1050 })!.len == 0
	assert rec.tick(1090)!.len == 0
	began := rec.feed(PointerEvent{ pointer_id: 1, phase: .move, x: 112, y: 100, time_ms: 1100 })!
	assert began.len == 1 && began[0].kind == .pan && began[0].state == .began
	assert approx(began[0].dx, 12, 1e-12) && approx(began[0].vx, 140, 1e-9)
	zero_dt := rec.feed(PointerEvent{ pointer_id: 1, phase: .move, x: 115, y: 100, time_ms: 1100 })!
	assert zero_dt.len == 1 && zero_dt[0].state == .changed && approx(zero_dt[0].vx, 140, 1e-9) && zero_dt[0].vy == 0.0
	changed := rec.feed(PointerEvent{ pointer_id: 1, phase: .move, x: 122, y: 105, time_ms: 1200 })!
	assert changed.len == 1 && changed[0].kind == .pan && changed[0].state == .changed
	assert approx(changed[0].dx, 22, 1e-12) && approx(changed[0].dy, 5, 1e-12)
	// The 3 px of the held sample count in the next step, from x = 112 at 1100 ms.
	assert approx(changed[0].vx, 100, 1e-9) && approx(changed[0].vy, 50, 1e-9)
	// Long press does not fire once pan is active.
	assert rec.tick(2000)!.len == 0
	ended := rec.feed(PointerEvent{ pointer_id: 1, phase: .up, x: 122, y: 105, time_ms: 2050 })!
	assert ended.len == 1 && ended[0].kind == .pan && ended[0].state == .ended && ended[0].duration_ms == 1050
	assert ended[0].vx == 0.0 && ended[0].vy == 0.0

	// Simultaneous pan + fast swipe closes pan with .ended and emits .swipe.
	_ = rec.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 0, y: 0, time_ms: 2500 })!
	pb := rec.feed(PointerEvent{ pointer_id: 1, phase: .move, x: 20, y: 0, time_ms: 2540 })!
	assert pb.len == 1 && pb[0].kind == .pan && pb[0].state == .began
	ps := rec.feed(PointerEvent{ pointer_id: 1, phase: .up, x: 60, y: 0, time_ms: 2600 })!
	assert ps.len == 2 && ps[0].kind == .pan && ps[0].state == .ended
	assert ps[1].kind == .swipe && ps[1].state == .recognized && ps[1].direction == .right
	assert approx(ps[1].vx, 600.0, 1e-9)

	// Diagonal swipes still need one cardinal direction, including at an exact 45-degree tie.
	cases := [
		[40.0, 0.0, f64(int(Direction.right))],
		[-60.0, -5.0, f64(int(Direction.left))],
		[10.0, 55.0, f64(int(Direction.down))],
		[-10.0, -55.0, f64(int(Direction.up))],
		[40.0, 40.0, f64(int(Direction.right))],
		[-40.0, -40.0, f64(int(Direction.left))],
	]
	mut t := i64(3000)
	for c in cases {
		_ = rec.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 100, y: 100, time_ms: t })!
		ev := rec.feed(PointerEvent{
			pointer_id: 1
			phase:      .up
			x:          100 + c[0]
			y:          100 + c[1]
			time_ms:    t + 300
		})!
		assert ev.len == 1 && ev[0].kind == .swipe && ev[0].state == .recognized
			&& int(ev[0].direction) == int(c[2])
		t += 500
	}
	// Too slow (> swipe_max_ms) or too short (< swipe_min_distance).
	_ = rec.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 0, y: 0, time_ms: 6500 })!
	assert rec.feed(PointerEvent{ pointer_id: 1, phase: .up, x: 100, y: 0, time_ms: 6801 })!.len == 0
	_ = rec.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 0, y: 0, time_ms: 6900 })!
	assert rec.feed(PointerEvent{ pointer_id: 1, phase: .up, x: 39, y: 0, time_ms: 6950 })!.len == 0

	// Long press fires via tick at long_press_ms, suppresses pan/swipe/tap, and ends cleanly.
	_ = rec.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 50, y: 50, time_ms: 7000 })!
	assert rec.tick(7499)!.len == 0
	lp := rec.tick(7500)!
	assert lp.len == 1 && lp[0].kind == .long_press && lp[0].state == .recognized && lp[0].duration_ms == 500
	assert rec.tick(7600)!.len == 0 // one-shot
	assert rec.feed(PointerEvent{ pointer_id: 1, phase: .move, x: 90, y: 50, time_ms: 7700 })!.len == 0
	lp_end := rec.feed(PointerEvent{ pointer_id: 1, phase: .up, x: 90, y: 50, time_ms: 7800 })!
	assert lp_end.len == 1 && lp_end[0].kind == .long_press && lp_end[0].state == .ended && lp_end[0].duration_ms == 800

	// Cancel during active pan and active long press emits .cancelled using last tracked coordinates.
	_ = rec.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 10, y: 5, time_ms: 8000 })!
	_ = rec.feed(PointerEvent{ pointer_id: 1, phase: .move, x: 40, y: 15, time_ms: 8050 })!
	pan_c := rec.feed(PointerEvent{ pointer_id: 1, phase: .cancel, x: 0, y: 0, time_ms: 8100 })!
	assert pan_c.len == 1 && pan_c[0].kind == .pan && pan_c[0].state == .cancelled
	assert pan_c[0].x == 40 && pan_c[0].y == 15 && pan_c[0].dx == 30 && pan_c[0].dy == 10 && pan_c[0].duration_ms == 100
	_ = rec.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 12, y: 34, time_ms: 9000 })!
	_ = rec.tick(9500)!
	lp_c := rec.feed(PointerEvent{ pointer_id: 1, phase: .cancel, x: 0, y: 0, time_ms: 9600 })!
	assert lp_c.len == 1 && lp_c[0].kind == .long_press && lp_c[0].state == .cancelled
	assert lp_c[0].x == 12 && lp_c[0].y == 34 && lp_c[0].duration_ms == 600

	// Pan ends with step velocity so its last event still reflects the latest motion.
	mut vel := new_recognizer(Config{}, [.pan, .swipe])!
	_ = vel.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 0, y: 0, time_ms: 0 })!
	_ = vel.feed(PointerEvent{ pointer_id: 1, phase: .move, x: 20, y: 0, time_ms: 50 })!
	assert vel.tick(90)!.len == 0
	release := vel.feed(PointerEvent{ pointer_id: 1, phase: .up, x: 50, y: 0, time_ms: 100 })!
	assert release.len == 2 && release[0].kind == .pan && release[0].state == .ended
	assert release[0].vx == 600.0 && release[0].vy == 0.0
	assert release[1].kind == .swipe && approx(release[1].vx, 500.0, 1e-9)
	// A drag that reverses before release ends with negative velocity despite its positive total delta.
	vel.reset()!
	_ = vel.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 0, y: 0, time_ms: 0 })!
	_ = vel.feed(PointerEvent{ pointer_id: 1, phase: .move, x: 300, y: 0, time_ms: 1000 })!
	_ = vel.feed(PointerEvent{ pointer_id: 1, phase: .move, x: 200, y: 0, time_ms: 1050 })!
	reversed := vel.feed(PointerEvent{ pointer_id: 1, phase: .up, x: 180, y: 0, time_ms: 1060 })!
	assert reversed.len == 1 && reversed[0].kind == .pan && reversed[0].state == .ended
	assert reversed[0].dx == 180 && reversed[0].vx == -2000.0
}

fn sample(phase Phase, x f64, time_ms i64) PointerEvent {
	return PointerEvent{
		pointer_id: 1
		phase:      phase
		x:          x
		y:          -x
		time_ms:    time_ms
	}
}

fn test_release_keeps_the_velocity_of_the_last_movement() {
	mut rec := new_recognizer(Config{}, [.pan])!
	_ = rec.feed(sample(.down, 0, 0))!
	for i in 1 .. 11 {
		ev := rec.feed(sample(.move, i * 12, i * 8))!
		assert ev.len == 1 && approx(ev[0].vx, 1500, 1e-9)
	}
	// The last movement was at 80 ms. The window includes its end.
	for delay, want in {
		0:                          1500.0
		4:                          1500.0
		int(release_window_ms):     1500.0
		int(release_window_ms) + 1: 0.0
		300:                        0.0
	} {
		mut copy := rec
		ended := copy.feed(sample(.up, 120, 80 + delay))!
		assert ended.len == 1 && ended[0].state == .ended
		assert approx(ended[0].vx, want, 1e-9) && approx(ended[0].vy, -want, 1e-9)
	}
	// A repeated position reports no movement, but does not hide the fling from the release.
	mut repeated := rec
	still := repeated.feed(sample(.move, 120, 88))!
	assert still[0].vx == 0.0
	assert approx(repeated.feed(sample(.up, 120, 92))![0].vx, 1500, 1e-9)
	// Repeated positions during a pause do not extend the window, nor does movement after it in
	// the same millisecond bring the old velocity back.
	mut paused := rec
	for t in [100, 120, 140] {
		_ = paused.feed(sample(.move, 120, t))!
	}
	mut nudged := paused
	assert paused.feed(sample(.up, 120, 141))![0].vx == 0.0
	assert nudged.feed(sample(.move, 121, 140))![0].vx == 0.0
	assert nudged.feed(sample(.up, 121, 140))![0].vx == 0.0
	// A new press does not inherit the velocity of the previous one.
	_ = rec.feed(sample(.up, 120, 80))!
	_ = rec.feed(sample(.down, 0, 81))!
	assert rec.feed(sample(.move, 20, 81))![0].vx == 0.0
	assert rec.feed(sample(.up, 20, 81))![0].vx == 0.0
}

fn test_samples_that_share_a_millisecond_keep_their_movement() {
	mut rec := new_recognizer(Config{}, [.pan])!
	_ = rec.feed(sample(.down, 0, 0))!
	mut speeds := []f64{}
	// Two samples of 10 px every 8 ms are 2500 px/s. Only one of them is known at 8 ms.
	for i in 1 .. 6 {
		for x in [i * 20 - 10, i * 20] {
			for ev in rec.feed(sample(.move, x, i * 8))! {
				speeds << ev.vx
			}
		}
	}
	assert speeds.len == 10 && speeds[..2].all(approx(it, 1250, 1e-9))
	assert speeds[2..].all(approx(it, 2500, 1e-9))
	mut same := rec
	assert approx(rec.feed(sample(.up, 100, 44))![0].vx, 2500, 1e-9)
	// A release that moves in the same millisecond holds the velocity too.
	assert approx(same.feed(sample(.up, 110, 40))![0].vx, 2500, 1e-9)
}

fn test_validation_zero_value_overflow_and_fail_closed_atomicity() {
	// Zero-value Recognizer{} fails closed.
	mut zero := Recognizer{}
	assert !zero.is_active() && !zero.has_pending_tap()
	if _ := zero.feed(PointerEvent{ phase: .down, time_ms: 0 }) {
		assert false
	}
	if _ := zero.tick(0) {
		assert false
	}
	if _ := zero.reset() {
		assert false
	}

	// Constructor rejects empty kinds, non-finite/non-positive distances, and non-positive timings.
	nan := math.nan()
	pinf := math.inf(1)
	if _ := new_recognizer(Config{}, []Kind{}) {
		assert false
	}
	for bad_cfg in [
		Config{ tap_slop: 0 },
		Config{ tap_slop: nan },
		Config{ double_tap_distance: -1 },
		Config{ pan_threshold: pinf },
		Config{ swipe_min_distance: 0 },
		Config{ double_tap_interval_ms: 0 },
		Config{ long_press_ms: -5 },
		Config{ swipe_max_ms: 0 },
	] {
		if _ := new_recognizer(bad_cfg, [.tap]) {
			assert false
		}
	}

	// Before any valid sample, bad coordinates and negative time are refused by their own guards.
	mut fresh := new_recognizer(Config{}, [.tap, .double_tap, .pan])!
	for bad_down in [
		PointerEvent{ phase: .down, x: nan, time_ms: 0 },
		PointerEvent{ phase: .down, x: pinf, time_ms: 0 },
		PointerEvent{ phase: .down, x: 0, time_ms: -1 },
	] {
		if _ := fresh.feed(bad_down) {
			assert false
		}
		assert !fresh.is_active()
	}
	if _ := fresh.tick(-1) {
		assert false
	}
	assert !fresh.is_active()

	// Rejected events must leave the clock and active interaction intact.
	mut rec := new_recognizer(Config{}, [.tap, .double_tap, .pan])!
	_ = rec.feed(PointerEvent{ pointer_id: 1, phase: .down, x: -1e308, y: 0, time_ms: 100 })!
	for bad_ev in [
		PointerEvent{ pointer_id: 1, phase: .move, x: nan, y: 0, time_ms: 110 },
		PointerEvent{ pointer_id: 1, phase: .move, x: pinf, y: 0, time_ms: 110 },
		PointerEvent{ pointer_id: 1, phase: .move, x: 0, y: 0, time_ms: -1 },
		PointerEvent{ pointer_id: 1, phase: .move, x: 0, y: 0, time_ms: 99 },
		PointerEvent{ pointer_id: 1, phase: .down, x: 0, y: 0, time_ms: 110 },
		PointerEvent{ pointer_id: 1, phase: .move, x: 1e308, y: 0, time_ms: 110 },
		PointerEvent{ pointer_id: 1, phase: .up, x: 1e308, y: 0, time_ms: 110 },
		PointerEvent{ pointer_id: 1, phase: .move, x: 0, y: 0, time_ms: 101 }, // velocity 1e308/0.001 overflows
	] {
		if _ := rec.feed(bad_ev) {
			assert false
		}
	}
	if _ := rec.tick(-1) {
		assert false
	}
	if _ := rec.tick(99) {
		assert false
	}
	// After all rejected calls, primary pointer is still active and clock was not advanced to 110.
	assert rec.is_active()
	assert rec.tick(100)!.len == 0
	// Step delta overflow at dt_ms == 0 is caught even when down-to-ev delta is finite.
	rec.reset()!
	_ = rec.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 0, y: 0, time_ms: 0 })!
	_ = rec.feed(PointerEvent{ pointer_id: 1, phase: .move, x: -1e308, y: 0, time_ms: 2000 })!
	if _ := rec.feed(PointerEvent{ pointer_id: 1, phase: .move, x: 1e308, y: 0, time_ms: 2000 }) {
		assert false
	}
	// Release-step delta overflow is refused and leaves the pan active, so a valid release still ends it.
	rec.reset()!
	_ = rec.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 0, y: 0, time_ms: 0 })!
	_ = rec.feed(PointerEvent{ pointer_id: 1, phase: .move, x: -1e308, y: 0, time_ms: 2000 })!
	if _ := rec.feed(PointerEvent{ pointer_id: 1, phase: .up, x: 1e308, y: 0, time_ms: 2001 }) {
		assert false
	}
	assert rec.is_active()
	valid_up := rec.feed(PointerEvent{ pointer_id: 1, phase: .up, x: -1e308, y: 0, time_ms: 2000 })!
	assert valid_up.len == 1 && valid_up[0].kind == .pan && valid_up[0].state == .ended
	// Finite deltas whose hypot overflows are refused without mutating state.
	rec.reset()!
	_ = rec.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 0, y: 0, time_ms: 0 })!
	if _ := rec.feed(PointerEvent{ pointer_id: 1, phase: .move, x: 1.5e308, y: 1.5e308, time_ms: 2000 }) {
		assert false
	}
	assert rec.is_active()
	assert rec.tick(0)!.len == 0
	// Pending-tap distance overflow fails closed without mutating pending tap.
	rec.reset()!
	_ = rec.feed(PointerEvent{ pointer_id: 1, phase: .down, x: -1e308, y: 0, time_ms: 0 })!
	_ = rec.feed(PointerEvent{ pointer_id: 1, phase: .up, x: -1e308, y: 0, time_ms: 10 })!
	assert rec.has_pending_tap()
	if _ := rec.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 1e308, y: 0, time_ms: 20 }) {
		assert false
	}
	assert rec.has_pending_tap() && !rec.is_active()
	// Backward time after idle tick is rejected until reset.
	rec.reset()!
	assert rec.tick(500)!.len == 0
	if _ := rec.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 0, y: 0, time_ms: 499 }) {
		assert false
	}
	rec.reset()!
	assert rec.feed(PointerEvent{ pointer_id: 1, phase: .down, x: 0, y: 0, time_ms: 0 })!.len == 0
}
