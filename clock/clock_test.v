module clock

fn test_zero_clock_after_ordering_cancel_and_step_next() {
	// Zero-value clock starts at 0 ms with no pending timers.
	mut zero := VirtualClock{}
	assert zero.now_ms() == 0
	assert zero.pending_len() == 0
	assert zero.next_deadline() == none
	assert zero.step_next().len == 0

	if _ := new_clock(-1) {
		assert false, 'expected negative start_ms error'
	}

	mut c := new_clock(100)!
	assert c.now_ms() == 100
	id_now := c.after(0, '', 'immediate')!
	id_late := c.after(50, 'group', 'late')!
	id_tie_a := c.after(20, 'group', 'first')!
	id_tie_b := c.after(20, '', 'second')!
	id_drop := c.after(10, 'drop', 'gone')!
	assert c.pending_len() == 5
	assert c.next_deadline() or { -1 } == 100

	// cancel removes only the matching timer id and reports false on repeat/unknown id.
	assert c.cancel(id_drop)
	assert !c.cancel(id_drop)
	assert !c.cancel(999999)
	assert c.pending_len() == 4

	// advance(0) fires delay-0 timer at now_ms().
	ev0 := c.advance(0)!
	assert ev0.len == 1 && ev0[0].id == id_now && ev0[0].scheduled_ms == 100 && ev0[0].fired_ms == 100
	assert c.next_deadline() or { -1 } == 120

	// step_next jumps to earliest deadline (120) and fires tied timers ordered by id.
	ev1 := c.step_next()
	assert c.now_ms() == 120
	assert ev1.len == 2
	assert ev1[0].id == id_tie_a && ev1[0].payload == 'first' && ev1[0].scheduled_ms == 120
	assert ev1[1].id == id_tie_b && ev1[1].payload == 'second' && ev1[1].scheduled_ms == 120
	assert c.pending_len() == 1

	// cancel_key ignores empty key and removes all timers with a matching non-empty key.
	_ := c.after(5, '', 'anon')!
	_ := c.after(30, 'group', 'late2')!
	assert c.cancel_key('') == 0
	assert c.cancel_key('group') == 2
	assert c.cancel_key('group') == 0
	assert c.pending_len() == 1
	assert id_late > 0

	// Draining remaining timer leaves clock empty.
	ev2 := c.advance_to(130)!
	assert ev2.len == 1 && ev2[0].payload == 'anon' && ev2[0].scheduled_ms == 125
		&& ev2[0].fired_ms == 130
	assert c.pending_len() == 0 && c.next_deadline() == none

	// Multi-level heapsort check over 32 due timers with interleaved deadlines and ties.
	mut many := new_clock(0)!
	for i in 0 .. 32 {
		_ := many.after(i64((i * 7) % 16), '', '')!
	}
	batch := many.advance(16)!
	assert batch.len == 32
	for i in 1 .. batch.len {
		a, b := batch[i - 1], batch[i]
		assert a.scheduled_ms < b.scheduled_ms || (a.scheduled_ms == b.scheduled_ms && a.id < b.id)
	}
}

fn test_debounce_replacement_throttle_leading_trailing_and_cooldown_pruning() {
	mut c := new_clock(0)!

	// debounce replaces prior pending timers for key and resets deadline to now + delay.
	if _ := c.debounce(10, '', 'bad') {
		assert false, 'expected empty debounce key error'
	}
	id1 := c.debounce(100, 'search', 'v')!
	assert c.advance(60)!.len == 0
	id2 := c.debounce(100, 'search', 'vlang')!
	assert id2 > id1 && c.pending_len() == 1
	assert c.advance(50)!.len == 0 // The old deadline at 100 ms was replaced.
	deb_ev := c.advance(50)! // 160 ms
	assert deb_ev.len == 1 && deb_ev[0].id == id2 && deb_ev[0].payload == 'vlang'
		&& deb_ev[0].scheduled_ms == 160

	// throttle fires immediately outside cooldown and coalesces calls inside cooldown.
	if _ := c.throttle(0, 'scroll', 'bad') {
		assert false, 'expected non-positive throttle interval error'
	}
	if _ := c.throttle(50, '', 'bad') {
		assert false, 'expected empty throttle key error'
	}
	t0 := c.throttle(100, 'scroll', 'y=10')!
	assert t0.fired && t0.trailing_id == 0 && t0.event.payload == 'y=10'
		&& t0.event.scheduled_ms == 160 && t0.event.fired_ms == 160
	assert c.pending_len() == 0

	// Calls inside cooldown coalesce to one trailing timer at 260 ms.
	assert c.advance(20)!.len == 0 // 180 ms
	t1 := c.throttle(100, 'scroll', 'y=20')!
	assert !t1.fired && t1.trailing_id > 0 && c.pending_len() == 1
	assert c.advance(20)!.len == 0 // 200 ms
	t2 := c.throttle(100, 'scroll', 'y=30')!
	assert !t2.fired && t2.trailing_id > t1.trailing_id && c.pending_len() == 1

	// Firing trailing timer at 260 ms during advance_to(290) sets next cooldown from scheduled_ms (260+100=360).
	tr_ev := c.advance_to(290)!
	assert tr_ev.len == 1 && tr_ev[0].id == t2.trailing_id && tr_ev[0].payload == 'y=30'
		&& tr_ev[0].scheduled_ms == 260 && tr_ev[0].fired_ms == 290

	// The cooldown still runs at 350 ms, so the trailing timer can be canceled by ID.
	assert c.advance_to(350)!.len == 0
	t3 := c.throttle(100, 'scroll', 'y=40')!
	assert !t3.fired && t3.trailing_id > 0
	assert c.next_deadline() or { -1 } == 360
	assert c.cancel(t3.trailing_id)
	assert c.pending_len() == 0

	// At 360 ms cooldown has expired -> leading edge fires immediately again.
	assert c.advance_to(360)!.len == 0
	t4 := c.throttle(100, 'scroll', 'y=50')!
	assert t4.fired && t4.event.payload == 'y=50' && t4.event.scheduled_ms == 360

	// Advancing past trailing cooldown window (600 > 460 + 100) leaves cooldown expired immediately.
	t5 := c.throttle(100, 'scroll', 'y=60')!
	assert !t5.fired
	ev_jump := c.advance_to(600)!
	assert ev_jump.len == 1 && ev_jump[0].scheduled_ms == 460 && ev_jump[0].fired_ms == 600
	t6 := c.throttle(100, 'scroll', 'y=70')!
	assert t6.fired && t6.event.scheduled_ms == 600

	// Active throttle key cap (max_timers) rejects 4097th active key and clears after cooldown expires.
	mut cap_clk := new_clock(0)!
	for i in 0 .. max_timers {
		r := cap_clk.throttle(50, 'k_${i}', '')!
		assert r.fired
	}
	if _ := cap_clk.throttle(50, 'overflow_key', '') {
		assert false, 'expected active throttle key cap error'
	}
	assert cap_clk.advance(50)!.len == 0
	after_prune := cap_clk.throttle(50, 'overflow_key', 'ok')!
	assert after_prune.fired && after_prune.event.payload == 'ok'
}

fn test_copy_on_write_isolation_overflow_bounds_and_utf8_validation() {
	// Copy-on-write value isolation across VirtualClock copies (timers + throttle cooldowns).
	mut c1 := new_clock(10)!
	orig_id := c1.after(50, 'job', 'v1')!
	_ := c1.after(70, 'job2', 'v1b')!
	lead := c1.throttle(100, 'rate', 'r0')!
	assert lead.fired
	trail := c1.throttle(100, 'rate', 'r1')!
	assert !trail.fired

	mut c2 := c1
	c2_extra := c2.after(10, 'extra_c2', 'v2')!
	c1_extra := c1.after(15, 'extra_c1', 'v1_new')!
	assert c2.throttle(100, 'only_c2', 'x')!.fired
	c2_first := c2.advance_to(25)!
	assert c2_first.len == 1 && c2_first[0].id == c2_extra && c2_first[0].payload == 'v2'
	assert c2.cancel(orig_id)
	_ := c2.throttle(100, 'rate', 'r2')!
	_ := c2.advance_to(500)!
	assert c2.now_ms() == 500 && c2.pending_len() == 0

	// Original clock c1 must be completely untouched (timers and throttle cooldown map).
	assert c1.now_ms() == 10 && c1.pending_len() == 4
	assert c1.next_deadline() or { -1 } == 25
	assert c1.throttle(100, 'only_c2', 'y')!.fired
	c1_ev := c1.advance_to(120)!
	assert c1_ev.len == 4
	assert c1_ev[0].id == c1_extra && c1_ev[0].payload == 'v1_new'
	assert c1_ev[1].id == orig_id && c1_ev[1].payload == 'v1'
	assert c1_ev[2].payload == 'v1b'
	assert c1_ev[3].id == trail.trailing_id && c1_ev[3].payload == 'r1'

	// Pending timer cap (max_timers), plus replacement at full capacity for debounce and trailing throttle.
	mut full := new_clock(0)!
	_ := full.debounce(50, 'deb', 'old')!
	_ := full.throttle(50, 'thr', 'lead')!
	_ := full.throttle(50, 'thr', 't_old')!
	for i in 0 .. max_timers - 2 {
		_ := full.after(100, '', 'x_${i}')!
	}
	assert full.pending_len() == max_timers
	if _ := full.after(10, '', 'too_many') {
		assert false, 'expected after max_timers error'
	}
	if _ := full.debounce(10, 'brand_new', 'too_many') {
		assert false, 'expected debounce max_timers error for new key'
	}
	// Replacing existing debounce or trailing throttle key at full capacity succeeds.
	_ := full.debounce(25, 'deb', 'new')!
	tr_rep := full.throttle(50, 'thr', 't_new')!
	assert !tr_rep.fired && full.pending_len() == max_timers
	// Adding a new trailing throttle for another cooled-down key at full capacity fails.
	_ := full.throttle(50, 'thr2', 'lead2')!
	if _ := full.throttle(50, 'thr2', 'too_many_trail') {
		assert false, 'expected trailing throttle max_timers error'
	}

	// Negative durations, backward advance_to, and i64 overflow guards.
	mut edge := new_clock(max_i64 - 5)!
	if _ := edge.after(-1, '', '') {
		assert false, 'expected negative delay error'
	}
	if _ := edge.advance(-1) {
		assert false, 'expected negative delta error'
	}
	if _ := edge.advance_to(max_i64 - 6) {
		assert false, 'expected backward advance_to error'
	}
	if _ := edge.after(6, '', '') {
		assert false, 'expected after i64 overflow error'
	}
	if _ := edge.debounce(6, 'd', '') {
		assert false, 'expected debounce i64 overflow error'
	}
	if _ := edge.throttle(6, 't', '') {
		assert false, 'expected throttle i64 overflow error'
	}
	if _ := edge.advance(6) {
		assert false, 'expected advance i64 overflow error'
	}
	// Exact boundary at max_i64 succeeds on leading and trailing paths.
	assert edge.throttle(5, 'sat', 'lead')!.fired
	assert !edge.throttle(5, 'sat', 'trail')!.fired
	sat_ev := edge.advance(5)!
	assert sat_ev.len == 1 && sat_ev[0].scheduled_ms == max_i64 && edge.now_ms() == max_i64

	// Trailing throttle call succeeds near max_i64 even when now + interval would exceed max_i64,
	// and firing that trailing timer saturates its next cooldown at max_i64 without wrapping.
	mut sat_clk := new_clock(max_i64 - 15)!
	assert sat_clk.throttle(10, 'key', 'lead')!.fired // cooldown until max_i64 - 5
	assert sat_clk.advance_to(max_i64 - 8)!.len == 0
	tr_near := sat_clk.throttle(10, 'key', 'trail')!
	assert !tr_near.fired && tr_near.trailing_id > 0
	fired_near := sat_clk.step_next()
	assert fired_near.len == 1 && fired_near[0].scheduled_ms == max_i64 - 5
	// Cooldown saturated at max_i64 (instead of wrapping negative), so a call at max_i64 - 5 is throttled.
	assert !sat_clk.throttle(1, 'key', 'next')!.fired
	assert sat_clk.next_deadline() or { -1 } == max_i64

	// UTF-8, C0/DEL/C1 controls, and all 25 Unicode White_Space code point rejections on keys, plus payload rules.
	mut vc := new_clock(0)!
	mut spaces := [rune(0x20), rune(0x85), rune(0xa0), rune(0x1680), rune(0x2028), rune(0x2029),
		rune(0x202f), rune(0x205f), rune(0x3000)]
	for cp in 0x09 .. 0x0e {
		spaces << rune(cp)
	}
	for cp in 0x2000 .. 0x200b {
		spaces << rune(cp)
	}
	assert spaces.len == 25
	mut ws_rejected := 0
	for r in spaces {
		bk := 'a' + r.str() + 'b'
		if _ := vc.after(1, bk, '') {
			assert false
		} else {
			ws_rejected++
		}
		if _ := vc.debounce(1, bk, '') {
			assert false
		} else {
			ws_rejected++
		}
		if _ := vc.throttle(1, bk, '') {
			assert false
		} else {
			ws_rejected++
		}
	}
	assert ws_rejected == 75
	bad_keys := ['a\x00b', 'a\x01b', 'a\x1fb', 'a\x7fb', 'a\xc2\x80b', 'a\xc2\x9fb', '\xc3', '\xe2\x82',
		'\x80', '\xc0\xaf', '\xe0\x80\x80', '\xed\xa0\x80', '\xf0\x80\x80\x80', '\xf4\x90\x80\x80']
	mut bk_rejected := 0
	for bk in bad_keys {
		if _ := vc.after(1, bk, '') {
			assert false
		} else {
			bk_rejected++
		}
	}
	assert bk_rejected == bad_keys.len
	// Payloads preserve multiline text while rejecting malformed UTF-8 and other controls.
	_ := vc.after(1, 'caf\xc3\xa9', 'line 1\n\tline 2\r\n\xf0\x9f\x9a\x80')!
	bad_payloads := ['a\x00b', 'a\x07b', 'a\x7fb', 'a\xc2\x80b', 'a\xc2\x85b', 'a\xc2\x9fb', '\xc3',
		'\xe2\x82', '\x80', '\xc0\xaf', '\xe0\x80\x80', '\xed\xa0\x80', '\xf0\x80\x80\x80', '\xf4\x90\x80\x80']
	mut bp_rejected := 0
	for bp in bad_payloads {
		if _ := vc.after(1, 'ok', bp) {
			assert false
		} else {
			bp_rejected++
		}
	}
	assert bp_rejected == bad_payloads.len
}

fn test_fixed_rate_domain_grid_catch_up_drop_and_validation() {
	// Zero-value FixedRateDomain fails closed.
	mut uninit := FixedRateDomain{}
	if _ := uninit.drain(16) {
		assert false, 'expected uninitialized domain error'
	}
	if _ := new_fixed_rate(0, 4, 0) {
		assert false, 'expected zero period error'
	}
	if _ := new_fixed_rate(16, -1, 0) {
		assert false, 'expected negative catch-up error'
	}
	if _ := new_fixed_rate(16, max_catch_up_steps + 1, 0) {
		assert false, 'expected excessive catch-up error'
	}
	if _ := new_fixed_rate(16, 4, -1) {
		assert false, 'expected negative origin error'
	}

	// Fractional advances preserve exact grid phase from origin_ms.
	mut d := new_fixed_rate(16, 2, 10)!
	assert d.last_grid_ms() == 10
	if _ := d.drain(9) {
		assert false, 'expected backward drain before origin error'
	}
	b0 := d.drain(25)!
	assert b0.steps_ms.len == 0 && b0.dropped_steps == 0 && d.last_grid_ms() == 10
	b1 := d.drain(26)!
	assert b1.steps_ms == [i64(26)] && b1.dropped_steps == 0 && d.last_grid_ms() == 26
	b2 := d.drain(50)!
	assert b2.steps_ms == [i64(42)] && b2.dropped_steps == 0 && d.last_grid_ms() == 42

	// Long pause returns newest max_catch_up suffix and counts older skipped ticks in dropped_steps.
	mut paused := new_fixed_rate(16, 2, 0)!
	bp := paused.drain(100)! // Six steps are due, so the cap drops the first four.
	assert bp.steps_ms == [i64(80), i64(96)] && bp.dropped_steps == 4 && paused.last_grid_ms() == 96
	if _ := paused.drain(99) {
		assert false, 'expected backward drain after pause error'
	}
	bn := paused.drain(112)!
	assert bn.steps_ms == [i64(112)] && bn.dropped_steps == 0 && paused.last_grid_ms() == 112

	// max_catch_up == 0 advances phase and counts dropped steps without emitting.
	mut zero_cap := new_fixed_rate(16, 0, 0)!
	bz := zero_cap.drain(100)!
	assert bz.steps_ms.len == 0 && bz.dropped_steps == 6 && zero_cap.last_grid_ms() == 96

	// max_catch_up == max_catch_up_steps (4096) upper limit succeeds.
	mut max_cap := new_fixed_rate(16, max_catch_up_steps, 0)!
	assert max_cap.drain(16)!.steps_ms == [i64(16)]

	// Near-max_i64 timestamps compute cleanly without signed overflow.
	mut hi := new_fixed_rate(16, 2, max_i64 - 100)!
	bhi := hi.drain(max_i64)!
	assert bhi.steps_ms.len == 2 && bhi.dropped_steps == 4
		&& bhi.steps_ms[1] == max_i64 - 4 && hi.last_grid_ms() == max_i64 - 4
}
