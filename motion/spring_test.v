module motion

import math

// rk4_integrate integrates m*x'' + c*x' + k*(x - target) = 0 numerically with
// fixed small steps as an independent differential oracle for the closed form.
fn rk4_integrate(cfg SpringConfig, x0 f64, v0 f64, target f64, total_dt f64, steps int) (f64, f64) {
	h := total_dt / f64(steps)
	mut x := x0
	mut v := v0
	accel := fn [cfg, target] (pos f64, vel f64) f64 {
		return (-cfg.damping * vel - cfg.stiffness * (pos - target)) / cfg.mass
	}
	for _ in 0 .. steps {
		k1x := v
		k1v := accel(x, v)
		k2x := v + 0.5 * h * k1v
		k2v := accel(x + 0.5 * h * k1x, v + 0.5 * h * k1v)
		k3x := v + 0.5 * h * k2v
		k3v := accel(x + 0.5 * h * k2x, v + 0.5 * h * k2v)
		k4x := v + h * k3v
		k4v := accel(x + h * k3x, v + h * k3v)
		x += (h / 6.0) * (k1x + 2.0 * k2x + 2.0 * k3x + k4x)
		v += (h / 6.0) * (k1v + 2.0 * k2v + 2.0 * k3v + k4v)
	}
	return x, v
}

fn approx(a f64, b f64, tol f64) bool {
	return math.abs(a - b) <= tol
}

// far_critical_exact is 1e16 - (1e16 - 1) * (1 + t) * exp(-t), the critical spring
// (k = 1, c = 2) from 1 toward 1e16, for t <= 1e-2. It sums 1 - (1 + t) * exp(-t) as
// its series, sum over n >= 2 of (-1)^n * (n - 1) * t^n / n!, so nothing cancels.
fn far_critical_exact(t f64) f64 {
	mut s := 0.0
	mut term := t
	for n in 2 .. 12 {
		term *= t / f64(n)
		s += if n % 2 == 0 { f64(n - 1) * term } else { -f64(n - 1) * term }
	}
	return (1.0 - s) + 1e16 * s
}

fn test_all_three_regimes_match_rk4_oracle() {
	regimes := [
		// Underdamped (zeta ~ 0.47)
		SpringConfig{
			mass:      1.2
			stiffness: 240.0
			damping:   16.0
		},
		// Critically damped (zeta == 1.0)
		SpringConfig{
			mass:      1.5
			stiffness: 150.0
			damping:   2.0 * math.sqrt(1.5 * 150.0)
		},
		// Overdamped (zeta ~ 2.0)
		SpringConfig{
			mass:      0.8
			stiffness: 80.0
			damping:   32.0
		},
	]
	for cfg in regimes {
		mut s := new_spring(cfg, 10.0, 110.0)!
		s.set_velocity(-45.0)!
		for t in [0.01, 0.05, 0.15, 0.4, 0.9] {
			st := s.sample(t)!
			rx, rv := rk4_integrate(cfg, 10.0, -45.0, 110.0, t, 4000)
			assert approx(st.position, rx, 1e-7)
			assert approx(st.velocity, rv, 1e-6)
		}
	}
}

fn test_near_critical_and_extreme_overdamped_precision() {
	// With c = m + k the roots are -1 and -k/m. Although m*k rounds, the
	// discriminant (m-k)^2 is exact. Even a tiny slow component dominates late.
	amplitude := math.ldexp(1.0, 400)
	mut pure := new_spring(SpringConfig{
		mass:      140000001.0
		stiffness: 95000003.0
		damping:   235000004.0
	}, amplitude, 0.0)!
	pure.set_velocity(-amplitude)!
	assert approx(pure.sample(280.0)!.position, amplitude * math.exp(-280.0), 1e-14)

	// Near-critical damped springs must evaluate the exact configured ODE (no
	// substitution of zeta == 1.0) on both sides of critical damping.
	near_over := new_spring(SpringConfig{
		mass:      1.0
		stiffness: 1.0
		damping:   2.0000001
	}, 1.0, 0.0)!
	gamma_o := near_over.config().damping / 2.0
	root_o := math.sqrt((gamma_o - 1.0) * (gamma_o + 1.0))
	exact_over := math.exp(-gamma_o) * (math.cosh(root_o) + gamma_o * math.sinh(root_o) / root_o)
	assert approx(near_over.sample(1.0)!.position, exact_over, 1e-13)

	near_under := new_spring(SpringConfig{
		mass:      1.0
		stiffness: 1.0
		damping:   1.9999999
	}, 1.0, 0.0)!
	gamma_u := near_under.config().damping / 2.0
	wd_u := math.sqrt((1.0 - gamma_u) * (1.0 + gamma_u))
	exact_under := math.exp(-gamma_u) * (math.cos(wd_u) + gamma_u * math.sin(wd_u) / wd_u)
	assert approx(near_under.sample(1.0)!.position, exact_under, 1e-13)

	// At zeta = 1e-16, 1 - zeta^2 rounds to 1, so omega_d is exactly 1 and the phase at
	// t = 1e16 is exactly 1e16 radians; (1 - zeta)(1 + zeta) would leave it 2 radians short.
	light := new_spring(SpringConfig{ stiffness: 1.0, damping: 2e-16 }, 1.0, 0.0)!
	assert light.damping_ratio() == 1e-16
	assert approx(light.sample(1e16)!.position, math.exp(-1.0) * math.cos(1e16), 1e-12)

	for eps in [-5e-8, 0.0, 5e-8] {
		cfg := SpringConfig{
			mass:      1.0
			stiffness: 100.0
			damping:   20.0 * (1.0 + eps)
		}
		s := new_spring(cfg, 0.0, 100.0)!
		st := s.sample(0.25)!
		rx, rv := rk4_integrate(cfg, 0.0, 0.0, 100.0, 0.25, 2000)
		assert approx(st.position, rx, 1e-7)
		assert approx(st.velocity, rv, 1e-6)
	}

	// Here zeta rounds above 1 while c^2 - 4mk rounds to <= 0; the factored zeta form
	// still gives a positive q, and the step matches the RK4 reference.
	sliver := SpringConfig{
		mass:      0.5
		stiffness: 440.682805637918
		damping:   29.687802398895005
	}
	sl := new_spring(sliver, 0.0, 100.0)!
	assert sl.damping_ratio() > 1.0
	sl_st := sl.sample(0.25)!
	sx, sv := rk4_integrate(sliver, 0.0, 0.0, 100.0, 0.25, 2000)
	assert approx(sl_st.position, sx, 1e-7)
	assert approx(sl_st.velocity, sv, 1e-6)

	// Continuity across the overdamped hyperbolic/two-exponential handoff (q * dt == 1).
	mut handoff_step := new_spring(gentle(), 0.0, 100.0)!
	handoff_step.set_velocity(-35.0)!
	mut handoff_direct := new_spring(gentle(), 0.0, 100.0)!
	handoff_direct.set_velocity(-35.0)!
	handoff_step.advance(0.1)!
	h_split := handoff_step.sample(0.2)!
	h_full := handoff_direct.sample(0.3)!
	assert approx(h_split.position, h_full.position, 1e-11)
	assert approx(h_split.velocity, h_full.velocity, 1e-10)

	// Very high damping ratio exercises Vieta's formula (r1 = -omega0^2 / (gamma + q))
	// where naive (-gamma + q) loses precision.
	extreme := SpringConfig{
		mass:      1.0
		stiffness: 1.0
		damping:   2e7 // zeta = 1e7, slow root r1 = -5e-8
	}
	s := new_spring(extreme, 0.0, 100.0)!
	assert approx(s.damping_ratio(), 1e7, 1.0)
	// After t = 1e7 s, slow mode decays by exp(-0.5) ~ 0.60653066.
	st := s.sample(1e7)!
	expected_pos := 100.0 * (1.0 - math.exp(-0.5))
	assert approx(st.position, expected_pos, 1e-4)
	assert !st.settled
}

fn test_semigroup_frame_rate_independence() {
	configs := [bouncy(), snappy(), gentle(), stiff()]
	for cfg in configs {
		mut stepped := new_spring(cfg, 0.0, 200.0)!
		stepped.set_velocity(30.0)!
		mut direct := new_spring(cfg, 0.0, 200.0)!
		direct.set_velocity(30.0)!
		// 12 steps at 120 Hz must equal one direct 0.1 s step.
		for _ in 0 .. 12 {
			stepped.advance(0.1 / 12.0)!
		}
		d := direct.advance(0.1)!
		assert approx(stepped.state().position, d.position, 1e-9)
		assert approx(stepped.state().velocity, d.velocity, 1e-8)
	}

	// Semigroup composition must hold even at large translated targets (1e16)
	// where target + x rounds to target in f64.
	critical := SpringConfig{
		mass:             1.0
		stiffness:        1.0
		damping:          2.0
		position_epsilon: 1e-45
		velocity_epsilon: 1e-45
	}
	mut translated := new_spring(critical, 1e16, 1e16)!
	translated.set_velocity(1.0)!
	direct_t := translated.sample(1.0)!
	translated.advance(0.5)!
	split_t := translated.sample(0.5)!
	assert !direct_t.settled && !split_t.settled
	assert approx(split_t.velocity, direct_t.velocity, 1e-12)
	assert approx(direct_t.velocity, 0.0, 1e-12)
}

fn test_underdamped_overshoots_and_does_not_settle_at_crossing_or_peak() {
	mut s := new_spring(bouncy(), 0.0, 100.0)!
	assert s.damping_ratio() < 1.0
	assert s.angular_frequency() > 0.0
	mut max_pos := 0.0
	mut saw_crossing := false
	for _ in 0 .. 400 {
		st := s.advance(1.0 / 120.0)!
		if st.position > max_pos {
			max_pos = st.position
		}
		if st.position >= 100.0 && !st.settled {
			saw_crossing = true
		}
	}
	// Bouncy preset overshoots target 100 and eventually settles cleanly.
	assert max_pos > 105.0
	assert saw_crossing
	assert s.is_settled()
	assert s.state().position == 100.0
	assert s.state().velocity == 0.0

	// Explicitly verify a spring crossing target with high velocity does NOT settle.
	mut moving := new_spring(bouncy(), 100.0, 100.0)!
	assert moving.is_settled()
	moving.set_velocity(50.0)!
	assert !moving.is_settled()
	mid := moving.advance(0.01)!
	assert mid.position > 100.0
	assert !mid.settled
	mut crossing := new_spring(SpringConfig{
		mass:             1.0
		stiffness:        220.0
		damping:          14.0
		position_epsilon: 0.1
		velocity_epsilon: 0.001
	}, 99.8, 100.0)!
	assert !crossing.is_settled()
	crossing.set_velocity(500.0)!
	at_cross := crossing.advance(0.0005)!
	assert at_cross.position > 100.0
	assert math.abs(at_cross.position - 100.0) < 0.1
	assert !at_cross.settled && math.abs(at_cross.velocity) > 100.0

	// Verify zero velocity far from target is NOT settled (both on construction and set_velocity).
	still_far := new_spring(bouncy(), 0.0, 100.0)!
	assert !still_far.is_settled()
	mut kicked := new_spring(bouncy(), 0.0, 100.0)!
	kicked.set_velocity(0.0)!
	assert !kicked.is_settled() && kicked.state().position == 0.0

	// A resting spring given a velocity within epsilon stays settled on its target.
	mut rest := new_spring(snappy(), 1.0, 1.0)!
	rest.set_velocity(0.0)!
	assert rest.is_settled() && rest.state().velocity == 0.0
	rest.set_velocity(50.0)!
	assert !rest.is_settled()
	rest.set_velocity(0.0005)!
	assert rest.is_settled() && rest.state().position == 1.0 && rest.state().velocity == 0.0
}

fn test_critically_damped_and_overdamped_never_overshoot_from_rest() {
	for cfg in [snappy(), gentle()] {
		mut s := new_spring(cfg, 0.0, 100.0)!
		assert s.damping_ratio() >= 1.0 - 1e-12
		mut prev_pos := 0.0
		for _ in 0 .. 600 {
			st := s.advance(1.0 / 120.0)!
			assert st.position >= prev_pos - 1e-12
			assert st.position <= 100.0 + 1e-9
			prev_pos = st.position
		}
		assert s.is_settled()
		assert s.state().position == 100.0
		assert s.state().velocity == 0.0
	}

	// 1 - 1e16 rounds to -1e16, so target + x would put this resting spring at 0. Until
	// the displacement moves, the position stays at 1, and after that it only moves forward.
	mut far := new_spring(SpringConfig{ stiffness: 1.0, damping: 2.0 }, 1.0, 1e16)!
	first := far.sample(1e-20)!
	assert first.position == 1.0 && first.velocity > 0.0
	mut prev := 1.0
	for dt in [1e-20, 1e-12, 1e-8, 1e-6, 1e-3] {
		st := far.advance(dt)!
		assert st.position >= prev
		prev = st.position
	}
	assert prev > 1.0

	// The float spacing of x near -1e16 is 2. A short step forms its change before adding
	// x0, so no step from rest lands behind the start in any regime (x0 * exp(-gamma * dt)
	// rounded alone put 9 to 16 of these 400 steps behind it). The critical spring stays
	// within 3 of the exact path: the stored start is already 1 off, and x rounds by up to 1.
	for c in [1.0, 2.0, 3.0] {
		rest := new_spring(SpringConfig{ stiffness: 1.0, damping: c }, 1.0, 1e16)!
		mut behind := 0
		mut worst := 0.0
		for i in 0 .. 400 {
			dt := math.pow(10.0, -12.0 + 10.0 * f64(i) / 399.0)
			p := rest.sample(dt)!.position
			if p < 1.0 {
				behind++
			}
			if c == 2.0 {
				worst = math.max(worst, math.abs(p - far_critical_exact(dt)))
			}
		}
		assert behind == 0
		assert worst <= 3.0
	}
}

fn test_interruptible_retargeting_preserves_position_and_velocity() {
	// At t=1 the initial displacement and velocity cancel. The remaining
	// gamma*x0 term is 1, with corrections of order gamma in all three regimes.
	h := math.ldexp(1.0, -60)
	start := math.ldexp(1.0, 60)
	for ratio in [1.0, 0.5, 2.0] {
		mut release := new_spring(SpringConfig{
			stiffness: ratio * h * h
			damping:   2.0 * h
		}, start, 0.0)!
		release.set_velocity(-start)!
		assert approx(release.sample(1.0)!.position, 1.0, 1e-14)
	}
	// A release at -gamma * x0 cancels the velocity and damping terms exactly, leaving
	// x0 * exp(-gamma * t) * cos(theta) (or cosh(u)), which can be far smaller than
	// either of them; adding one of them to that term first loses its low bits.
	mut under := new_spring(SpringConfig{
		stiffness:        25.0
		damping:          6.0
		position_epsilon: 1e-300
		velocity_epsilon: 1e-300
	}, start, 0.0)!
	under.set_velocity(-3.0 * start)!
	ut := math.pi / 8.0
	under_exact := start * math.exp(-under.gamma * ut) * math.cos(under.omega_d * ut)
	assert approx(under.sample(ut)!.position / under_exact, 1.0, 1e-14)
	mut crit := new_spring(SpringConfig{
		stiffness:        1e4
		damping:          200.0
		position_epsilon: 1e-300
		velocity_epsilon: 1e-300
	}, start, 0.0)!
	crit.set_velocity(-100.0 * start)!
	assert approx(crit.sample(7.0)!.position / (start * math.exp(-700.0)), 1.0, 1e-14)
	mut over := new_spring(SpringConfig{
		stiffness:        99999999.0
		damping:          20000.0
		position_epsilon: 1e-300
		velocity_epsilon: 1e-300
	}, start, 0.0)!
	over.set_velocity(-1e4 * start)!
	over_exact := start * math.exp(-over.gamma * 0.07) * math.cosh(over.q * 0.07)
	assert approx(over.sample(0.07)!.position / over_exact, 1.0, 1e-14)

	mut s := new_spring(snappy(), 0.0, 100.0)!
	mid := s.advance(0.08)!
	assert mid.position > 0.0 && mid.position < 100.0
	assert mid.velocity > 0.0
	// Retarget back to 0 mid-flight: position and velocity stay continuous.
	s.set_target(0.0)!
	after_retarget := s.state()
	assert after_retarget.position == mid.position
	assert after_retarget.velocity == mid.velocity
	assert after_retarget.target == 0.0
	assert !after_retarget.settled
	// Right after retargeting, positive momentum briefly carries it slightly further
	// before reversing smoothly toward 0.
	next := s.advance(0.002)!
	assert next.position > mid.position
	for _ in 0 .. 400 {
		s.advance(1.0 / 60.0)!
	}
	assert s.is_settled()
	assert s.state().position == 0.0

	// Retargeting a fast spring onto a nearby target must NOT falsely settle.
	mut fast := new_spring(SpringConfig{ position_epsilon: 0.5 }, 0.0, 100.0)!
	fast.set_velocity(400.0)!
	fast.set_target(0.2)!
	assert !fast.is_settled() && fast.state().position == 0.0 && fast.state().velocity == 400.0

	// Retargeting when both new displacement and velocity are within epsilons settles immediately.
	mut gentle_stop := new_spring(snappy(), 0.0, 1.0)!
	gentle_stop.set_velocity(0.0005)!
	gentle_stop.set_target(0.0005)!
	assert gentle_stop.is_settled()
	assert gentle_stop.state().position == 0.0005 && gentle_stop.state().velocity == 0.0

	// Retargeting across opposite huge targets succeeds when current position - new target is finite.
	mut wide_retarget := new_spring(SpringConfig{ stiffness: 1.0, damping: 2.0 }, 0.0, 1e308)!
	wide_before := wide_retarget.advance(2.0)!
	assert is_finite(wide_before.position + 1e308)
	wide_retarget.set_target(-1e308)!
	assert !wide_retarget.is_settled() && wide_retarget.state().target == -1e308

	// Near 1e16, target + x rounds to target, so retargeting must carry the exact
	// displacement over instead of rereading it from the rounded position.
	critical := SpringConfig{
		mass:             1.0
		stiffness:        1.0
		damping:          2.0
		position_epsilon: 1e-45
		velocity_epsilon: 1e-45
	}
	mut far := new_spring(critical, 1e16, 1e16)!
	far.set_velocity(1.0)!
	far.advance(0.5)!
	far.set_target(1e16 + 4.0)!
	mut origin := new_spring(critical, 0.0, 0.0)!
	origin.set_velocity(1.0)!
	origin.advance(0.5)!
	origin.set_target(4.0)!
	far_next := far.sample(1.0)!
	origin_next := origin.sample(1.0)!
	assert approx(far_next.velocity, origin_next.velocity, 1e-12)
}

fn test_reduced_motion_snaps_immediately_without_overshoot() {
	mut s := new_spring(bouncy(), 0.0, 100.0)!
	s.advance(0.05)!
	assert !s.is_settled()
	s.set_reduced_motion(.snap)
	assert s.reduced_motion() == .snap
	assert s.is_settled()
	assert s.state().position == 100.0
	assert s.state().velocity == 0.0
	// Target changes and velocity injections stay snapped under .snap.
	s.set_target(250.0)!
	assert s.is_settled()
	assert s.state().position == 250.0
	assert s.state().velocity == 0.0
	s.set_velocity(999.0)!
	assert s.is_settled()
	assert s.state().velocity == 0.0
	st := s.advance(0.016)!
	assert st.position == 250.0 && st.velocity == 0.0 && st.settled
	// Under .snap, retargeting between extreme finite endpoints succeeds without displacement overflow.
	mut extreme_snap := new_spring(snappy(), 1e308, 1e308)!
	extreme_snap.set_reduced_motion(.snap)
	extreme_snap.set_target(-1e308)!
	assert extreme_snap.is_settled() && extreme_snap.state().position == -1e308
	assert extreme_snap.state().velocity == 0.0
	// Re-enabling motion lets subsequent retargets animate normally again.
	s.set_reduced_motion(.allow)
	s.set_target(350.0)!
	assert !s.is_settled()
	assert s.state().position == 250.0
}

fn test_large_dt_underflow_and_zero_dt_and_snap() {
	// The change exceeds max_f64 but the critical solution at t=2 fits:
	// (1 + 0.25 - 2 * 1.14) * exp(-0.25), in units of 1e308.
	mut crossing := new_spring(SpringConfig{ stiffness: 0.015625, damping: 0.25 }, 1e308, 0.0)!
	crossing.set_velocity(-1.14e308)!
	assert approx(crossing.sample(2.0)!.position / 1e308, -1.03 * math.exp(-0.25), 1e-14)
	// Critical, released from 3 * 2^970 at -max_f64: the sum fits, but two_sum's s - a
	// passes max_f64 at full scale.
	eps := math.ldexp(1.0, -60)
	edge_x0 := math.ldexp(3.0, 970)
	mut edge := new_spring(SpringConfig{ stiffness: eps * eps, damping: 2.0 * eps }, edge_x0,
		0.0)!
	edge.set_velocity(-math.max_f64)!
	edge_exact := math.exp(-eps) * (edge_x0 - math.max_f64)
	assert approx(edge.sample(1.0)!.position / edge_exact, 1.0, 1e-14)
	// Critical, released away from the target: three terms of one sign sum to about
	// max_f64, and the first partial sum rounds up far enough that adding the third
	// passes max_f64 before the rounding errors are added back.
	mut full := new_spring(SpringConfig{ stiffness: 0.25, damping: 1.0 }, 1.7976931348623141e308,
		0.0)!
	full.set_velocity(2.673552073456226e307)!
	full_exact := math.exp(-0.5) * (1.5 * 1.7976931348623141 + 0.2673552073456226)
	assert approx(full.sample(1.0)!.position / 1e308, full_exact, 1e-14)
	// Underdamped (gamma = 0.005, phase 2.8 at t = 10): x0 * cos(theta) and the velocity
	// term share a sign and together pass max_f64, but the damping term brings the
	// solution at t = 10 back into range.
	mut swing := new_spring(SpringConfig{ stiffness: 0.078425, damping: 0.01 }, 1.796e308, 0.0)!
	swing.set_velocity(-1.7e307)!
	wd := swing.omega_d
	swing_exact := math.exp(-0.05) * (1.796 * math.cos(10.0 * wd) +
		(0.005 * 1.796 - 0.17) * math.sin(10.0 * wd) / wd)
	assert approx(swing.sample(10.0)!.position / 1e308, swing_exact, 1e-14)
	// Released away from the target (phase 2.8 at t = 5), the velocity and damping terms
	// together pass max_f64 before sinc(theta) scales them back into range.
	mut away := new_spring(SpringConfig{ stiffness: 0.3236, damping: 0.2 }, 1e308, 0.0)!
	away.set_velocity(0.5e308)!
	aw := away.omega_d
	away_exact := math.exp(-0.5) * (math.cos(5.0 * aw) + 0.6 * math.sin(5.0 * aw) / aw)
	assert approx(away.sample(5.0)!.position / 1e308, away_exact, 1e-14)
	// Overdamped (gamma = 0.01, q*dt = 0.5): v_decay_t * sinhc(0.5) alone passes max_f64,
	// but the solution at t=100 fits.
	mut over := new_spring(SpringConfig{ stiffness: 7.5e-5, damping: 0.02 }, 1.7e308, 0.0)!
	over.set_velocity(-4.8e306)!
	q := math.sqrt(0.01 * 0.01 - 7.5e-5)
	over_exact := math.exp(-1.0) * (1.7 * math.cosh(100.0 * q) +
		(0.01 * 1.7 - 0.048) * math.sinh(100.0 * q) / q)
	assert approx(over.sample(100.0)!.position / 1e308, over_exact, 1e-14)

	for cfg in [bouncy(), snappy(), gentle()] {
		mut s := new_spring(cfg, 0.0, 100.0)!
		s.set_velocity(500.0)!
		// dt == 0 leaves state untouched.
		z := s.sample(0.0)!
		assert z.position == 0.0 && z.velocity == 500.0 && !z.settled
		// Huge finite dt settles cleanly once decayed terms underflow.
		big := s.sample(1e308)!
		assert !math.is_nan(big.position) && !math.is_nan(big.velocity)
		assert big.settled && big.position == 100.0 && big.velocity == 0.0
		// sample must not mutate s.
		assert !s.is_settled() && s.state().position == 0.0
		// advance settles and snap jumps to an arbitrary rest point.
		adv := s.advance(1e308)!
		assert adv.settled && adv.position == 100.0
		s.snap(-42.5)!
		assert s.is_settled()
		assert s.state().position == -42.5 && s.state().target == -42.5
		assert s.state().velocity == 0.0
	}

	// Pre-scaled exponential avoids intermediate overflow on large finite displacement.
	balanced := new_spring(SpringConfig{ stiffness: 4.0, damping: 4.0 }, 1e308, 0.0)!
	bal_st := balanced.sample(1.0)!
	assert !bal_st.settled
	assert approx(bal_st.position, 4.060058497098381e307, 1e295)

	// Pre-scaled exponential avoids premature underflow when |x0| is large and dt == 800.
	critical := SpringConfig{
		stiffness:        1.0
		damping:          2.0
		position_epsilon: 1e-45
		velocity_epsilon: 1e-45
	}
	big_crit := new_spring(critical, 1e308, 0.0)!
	big_st := big_crit.sample(800.0)!
	assert !big_st.settled
	assert approx(big_st.position, 2.937967541926328e-37, 1e-49)

	// Cancellation-free velocity formula preserves tiny velocities on small dt.
	mut small_v := new_spring(critical, 1.0, 0.0)!
	small_v.set_velocity(1e-20)!
	small_st := small_v.sample(1e-21)!
	assert approx(small_st.velocity, 9e-21, 1e-32)

	// Exponent-space scaling avoids premature settling when exp(-gamma*dt) alone underflows
	// but the omega0^2*dt or dt factor keeps the state above epsilon.
	fast_crit := new_spring(SpringConfig{
		stiffness:        1e300
		damping:          2e150
		position_epsilon: 1e-200
		velocity_epsilon: 1e-200
	}, 1e308, 0.0)!
	fast_st := fast_crit.sample(1.46e-147)!
	assert !fast_st.settled
	assert approx(fast_st.velocity, -1.2428229863061959e-173, 1e-185)

	mut slow_crit := new_spring(SpringConfig{
		stiffness:        1e-308
		damping:          2e-154
		position_epsilon: 1e-200
		velocity_epsilon: 1e-200
	}, 0.0, 0.0)!
	slow_crit.set_velocity(1e308)!
	slow_st := slow_crit.sample(1.46e157)!
	assert !slow_st.settled
	assert approx(slow_st.position, 1.242822986306196e-169, 1e-181)

	// When decay has not underflowed and omega_d * dt overflows, sample returns an error cleanly.
	tiny_damp := new_spring(SpringConfig{ stiffness: 100.0, damping: 2e-310 }, 1.0, 0.0)!
	if _ := tiny_damp.sample(1e308) {
		assert false
	} else {
		assert err.msg() == 'spring evaluation overflowed finite range'
	}
}

fn test_overdamped_pure_mode_cancels_and_extreme_modes_stay_finite() {
	// Roots are -2 and -8. v0 = -8 * x0 excites only the fast mode, so the slow-mode
	// amplitude (v0 - r2 * x0) / (2q) is exactly zero and must not leak rounding error.
	cfg := SpringConfig{
		stiffness: 16.0
		damping:   10.0
	}
	x0 := math.ldexp(1.0, 125)
	mut fast := new_spring(cfg, x0, 0.0)!
	fast.set_velocity(-8.0 * x0)!
	st := fast.sample(11.0)!
	assert approx(st.position, x0 * math.exp(-88.0), 1e-15)
	assert approx(st.position, 0.2575342829663895, 1e-15)
	assert approx(st.velocity, -2.060274263731116, 1e-14)
	assert !st.settled

	// A near-pure fast mode leaves the exact slow numerator v0 - r2 * x0 = 2^100, which
	// must stay accurate instead of being differenced from two huge rounded terms.
	mut near := new_spring(cfg, x0, 0.0)!
	near.set_velocity(-8.0 * x0 + math.ldexp(1.0, 100))!
	ns := near.sample(11.0)!
	slow := math.ldexp(1.0, 100) / 6.0 * math.exp(-22.0)
	assert math.abs(ns.position - slow) <= 1e-13 * slow
	assert math.abs(ns.velocity + 2.0 * slow) <= 1e-13 * slow

	// Non-canceling extreme inputs overflow r2 * x0 and v0 - r2 * x0, so each mode must
	// still be scaled term by term instead of returning an overflow error.
	mut huge := new_spring(cfg, 1e308, 0.0)!
	huge.set_velocity(1e308)!
	hs := huge.sample(11.0)!
	assert approx(hs.position, 1e308 * (1.5 * math.exp(-22.0) - 0.5 * math.exp(-88.0)), 1e285)
	assert approx(hs.velocity, 1e308 * (-3.0 * math.exp(-22.0) + 4.0 * math.exp(-88.0)), 1e285)

	// With k = 2 and c = 3 the roots are -1 and -2, though omega0 = sqrt(2) is inexact.
	// The roots come from c, m and k, so both are exact and the pure fast mode
	// v0 = -2 * x0 decays as x0 * exp(-2t) without crossing the target.
	x1 := math.ldexp(1.0, 120)
	mut irr := new_spring(SpringConfig{ stiffness: 2.0, damping: 3.0 }, x1, 0.0)!
	assert irr.r1 == -1.0 && irr.r2 == -2.0 && irr.q == 0.5
	irr.set_velocity(-2.0 * x1)!
	want_irr := x1 * math.exp(-80.0)
	assert math.abs(irr.sample(40.0)!.position - want_irr) <= 1e-13 * want_irr
	// Roots -2 and -3, and -1 and -3, behind omega0 = sqrt(6) and sqrt(3).
	for kc in [[6.0, 5.0, -2.0, -3.0], [3.0, 4.0, -1.0, -3.0]] {
		ex := new_spring(SpringConfig{ stiffness: kc[0], damping: kc[1] }, 1.0, 0.0)!
		assert ex.r1 == kc[2] && ex.r2 == kc[3]
	}
	// With m = 5, k = 2 and c = 7, gamma = 0.7 and k/m = 0.4 are inexact too, but
	// c^2 - 4mk = 9 is exact, so r2 is exactly -1 (and r1 the rounded -0.4) and the
	// pure fast mode v0 = -x0 decays as x0 * exp(-t) without crossing the target.
	mut five := new_spring(SpringConfig{ mass: 5.0, stiffness: 2.0, damping: 7.0 }, x1, 0.0)!
	assert five.r2 == -1.0 && five.r1 == -0.4
	five.set_velocity(-x1)!
	assert math.abs(five.sample(80.0)!.position - want_irr) <= 1e-13 * want_irr

	// Here xc * x0 (3.7e-200 * 1e-150) underflows to 0, so a combined numerator would
	// drop both modes and settle at once; each part is scaled separately instead.
	under := new_spring(SpringConfig{
		mass:             1e300
		stiffness:        1e-100
		damping:          4e100
		position_epsilon: 1e-200
	}, 1e-150, 0.0)!
	s3 := math.sqrt(3.0)
	want_slow := 1e-150 * ((2.0 + s3) * math.exp(s3 - 2.0) - (2.0 - s3) * math.exp(-2.0 - s3)) / (2.0 * s3)
	ss := under.sample(1e200)!
	assert !ss.settled
	assert math.abs(ss.position - want_slow) <= 1e-12 * want_slow
}

fn test_spring_from_response_and_config_accessors() {
	cfg := spring_from_response(0.5, 0.75)!
	s := new_spring(cfg, 0.0, 10.0)!
	assert approx(s.angular_frequency(), 4.0 * math.pi, 1e-12)
	assert approx(s.damping_ratio(), 0.75, 1e-12)
	assert s.config().mass == 1.0
	assert approx(s.config().stiffness, (4.0 * math.pi) * (4.0 * math.pi), 1e-10)

	// Overflow-safe derivation accepts extreme finite configs with representable dynamics.
	huge_same := new_spring(SpringConfig{
		mass:      1e308
		stiffness: 1e308
		damping:   1e308
	}, 1.0, 0.0)!
	assert approx(huge_same.angular_frequency(), 1.0, 1e-12)
	assert approx(huge_same.damping_ratio(), 0.5, 1e-12)

	extreme_ratio := new_spring(SpringConfig{
		mass:      1e-308
		stiffness: 1e308
		damping:   2.0
	}, 1.0, 0.0)!
	assert approx(extreme_ratio.angular_frequency(), 1e308, 1e295)
	assert approx(extreme_ratio.damping_ratio(), 1.0, 1e-12)

	wide_resp := spring_from_response(200.0 * math.pi, 1e308)!
	assert approx(wide_resp.damping, 2e306, 1e294)

	// zeta = 5e-301 / 1e150 rounds to 0, but omega0 and gamma are representable, so the
	// spring is accepted and swings at omega0 = 1e150 while it decays at gamma.
	tiny_ratio := new_spring(SpringConfig{ stiffness: 1e300, damping: 1e-300 }, 1.0, 0.0)!
	assert tiny_ratio.damping_ratio() == 0.0
	assert approx(tiny_ratio.sample(1e-150)!.position, math.cos(1.0), 1e-12)
}

fn test_validation_rejects_invalid_parameters_and_inputs() {
	bad_cfgs := [
		SpringConfig{
			mass: 0.0
		},
		SpringConfig{
			mass: -1.0
		},
		SpringConfig{
			mass: math.nan()
		},
		SpringConfig{
			mass: math.inf(1)
		},
		SpringConfig{
			stiffness: 0.0
		},
		SpringConfig{
			damping: 0.0
		},
		SpringConfig{
			damping: -5.0
		},
		SpringConfig{
			position_epsilon: 0.0
		},
		SpringConfig{
			velocity_epsilon: -0.01
		},
	]
	for cfg in bad_cfgs {
		if _ := new_spring(cfg, 0.0, 10.0) {
			assert false
		} else {
			assert err.msg().len > 0
		}
	}
	if _ := new_spring(SpringConfig{ damping: 0.0 }, 0.0, 10.0) {
		assert false
	} else {
		assert err.msg() == 'spring damping must be finite and > 0'
	}
	// The fast overdamped root -(c + s) / (2m) overflows here while the slow one stays
	// finite, and construction must refuse it.
	if _ := new_spring(SpringConfig{ mass: 0.5, stiffness: 1.0, damping: 1e308 }, 1.0, 0.0) {
		assert false
	} else {
		assert err.msg() == 'overdamped roots overflowed or underflowed finite range'
	}
	if _ := new_spring(snappy(), math.nan(), 0.0) {
		assert false
	} else {
		assert err.msg().len > 0
	}
	if _ := new_spring(snappy(), 0.0, math.inf(1)) {
		assert false
	} else {
		assert err.msg().len > 0
	}
	if _ := new_spring(snappy(), 1e308, -1e308) {
		assert false
	} else {
		assert err.msg().len > 0
	}
	if _ := spring_from_response(0.0, 1.0) {
		assert false
	} else {
		assert err.msg().len > 0
	}
	if _ := spring_from_response(-0.5, 1.0) {
		assert false
	} else {
		assert err.msg().len > 0
	}
	if _ := spring_from_response(0.5, 0.0) {
		assert false
	} else {
		assert err.msg().len > 0
	}
	if _ := spring_from_response(1e-200, 1.0) {
		assert false
	} else {
		assert err.msg().len > 0
	}
	// Stiffness underflows to 0 here, and to a subnormal that lost its bits in the second.
	for pair in [[1e200, 0.5], [2.0 * math.pi / 2.6e-162, 1.7e308]] {
		if _ := spring_from_response(pair[0], pair[1]) {
			assert false
		} else {
			assert err.msg() == 'spring response/damping_ratio overflowed or underflowed finite range'
		}
	}
	// Normal constants whose slow root underflows: refused as new_spring would refuse them.
	if _ := spring_from_response(2.0 * math.pi * 1e150, 1e200) {
		assert false
	} else {
		assert err.msg() == 'overdamped roots overflowed or underflowed finite range'
	}

	// Zero-value Spring{} must fail cleanly on all fallible methods without mutating state.
	mut uninit := Spring{}
	uninit.set_reduced_motion(.snap)
	assert !uninit.is_settled()
	if _ := uninit.sample(0.0) {
		assert false
	} else {
		assert err.msg() == 'spring must be created with new_spring'
	}
	if _ := uninit.sample(0.016) {
		assert false
	} else {
		assert err.msg() == 'spring must be created with new_spring'
	}
	if _ := uninit.advance(0.016) {
		assert false
	} else {
		assert err.msg().len > 0
	}
	if _ := uninit.set_target(10.0) {
		assert false
	} else {
		assert err.msg().len > 0
	}
	if _ := uninit.set_velocity(5.0) {
		assert false
	} else {
		assert err.msg().len > 0
	}
	if _ := uninit.snap(3.0) {
		assert false
	} else {
		assert err.msg() == 'spring must be created with new_spring'
	}
	assert uninit.state() == SpringState{}

	// Starting within position_epsilon snaps cleanly to target.
	close := new_spring(snappy(), 9.9995, 10.0)!
	assert close.is_settled() && close.state().position == 10.0 && close.state().velocity == 0.0

	// Failed mutations must leave state untouched.
	mut s := new_spring(snappy(), 0.0, 10.0)!
	before := s.state()
	if _ := s.sample(-0.01) {
		assert false
	} else {
		assert err.msg().len > 0
	}
	if _ := s.sample(math.nan()) {
		assert false
	} else {
		assert err.msg().len > 0
	}
	if _ := s.advance(math.inf(1)) {
		assert false
	} else {
		assert err.msg().len > 0
	}
	if _ := s.set_target(math.nan()) {
		assert false
	} else {
		assert err.msg().len > 0
	}
	if _ := s.set_velocity(math.inf(-1)) {
		assert false
	} else {
		assert err.msg().len > 0
	}
	if _ := s.snap(math.nan()) {
		assert false
	} else {
		assert err.msg().len > 0
	}
	assert s.state() == before

	// A retarget whose displacement overflows, and a step whose target + x overflows,
	// are refused without moving the spring.
	mut wide := new_spring(snappy(), 1e308, 1e308)!
	wide_before := wide.state()
	if _ := wide.set_target(-1e308) {
		assert false
	} else {
		assert err.msg() == 'spring target must be finite with finite displacement'
	}
	assert wide.state() == wide_before
	// zeta = 0.05: x(1.5) is about 9.26e306, finite, but 1.79e308 + x passes max_f64.
	mut top := new_spring(SpringConfig{ stiffness: 1.0, damping: 0.1 }, 1.79e308, 1.79e308)!
	top.set_velocity(1e307)!
	top_before := top.state()
	if _ := top.advance(1.5) {
		assert false
	} else {
		assert err.msg() == 'spring evaluation overflowed finite range'
	}
	assert top.state() == top_before
}

fn test_fast_release_preserves_small_phase_correction() {
	h := math.ldexp(1.0, -60)
	start := math.ldexp(1.0, 60)
	mut s := new_spring(SpringConfig{
		stiffness: 6.0 * h
		damping:   2.0 * h
	}, start, 0.0)!
	s.set_velocity(-start)!
	st := s.sample(1.0)!
	assert approx(st.position, -1.0, 1e-14)
	assert !st.settled
}
