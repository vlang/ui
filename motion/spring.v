module motion

import math

// ReducedMotion controls whether a spring animates or snaps directly to its target.
pub enum ReducedMotion {
	allow
	snap
}

// SpringConfig defines the physical parameters and settling thresholds of a
// damped harmonic spring (`m*x'' + c*x' + k*(x - target) = 0`).
pub struct SpringConfig {
pub:
	mass             f64 = 1.0
	stiffness        f64 = 180.0
	damping          f64 = 24.0
	position_epsilon f64 = 0.001
	velocity_epsilon f64 = 0.001
}

// SpringState is one instantaneous sample of a spring's motion.
pub struct SpringState {
pub:
	position f64
	velocity f64
	target   f64
	settled  bool
}

// Spring evaluates a 1D damped harmonic spring in closed form.
pub struct Spring {
	cfg    SpringConfig
	omega0 f64 // natural angular frequency sqrt(k / m)
	gamma  f64 // decay rate c / (2 * m)
	zeta   f64 // damping ratio gamma / omega0
	// Overdamped hyperbolic rate sqrt(gamma^2 - omega0^2) and roots r1, r2 < 0 when zeta > 1.
	q  f64
	r1 f64
	r2 f64
	// Underdamped angular frequency when zeta < 1.
	omega_d f64
mut:
	cur     SpringState
	disp    f64 // exact relative displacement (position - target) preserved across steps
	reduced ReducedMotion = .allow
}

// Cody-Waite split of ln(2) for accurate (a*b*c*d/den) * exp(-k) exponent scaling.
const ln2_hi = 6.93147180369123816490e-01
const ln2_lo = 1.90821492927058770002e-10
// Past exp(-4500), even (max_f64^4 / min_subnormal) * exp(-k) underflows below 2^-1075.
const exp_zero_cutoff = 4500.0
const hyperbolic_cutoff = 1.0
// Small changes need expm1 to retain the low bits of the displacement.
const short_step = 0.25
// Smallest normal f64; below it a product or a constant has lost precision bits.
const min_normal = 2.2250738585072014e-308

fn is_finite(x f64) bool {
	return !math.is_nan(x) && !math.is_inf(x, 0)
}

fn is_finite_pos(x f64) bool {
	return is_finite(x) && x > 0.0
}

fn settled_state(pos f64) SpringState {
	return SpringState{pos, 0.0, pos, true}
}

// scaled_exp_neg computes (a * b * c * d / den) * exp(-k) in frexp/ldexp space so
// extreme factors neither overflow intermediately nor underflow before scaling.
fn scaled_exp_neg(a f64, b f64, c f64, d f64, den f64, k f64) f64 {
	if a == 0.0 || b == 0.0 || c == 0.0 || d == 0.0 {
		return 0.0
	}
	if math.is_nan(k) {
		return math.nan()
	}
	if k > exp_zero_cutoff {
		return 0.0
	}
	ma, ea := math.frexp(a)
	mb, eb := math.frexp(b)
	mc, ec := math.frexp(c)
	md, ed := math.frexp(d)
	m_den, e_den := math.frexp(den)
	m := (ma * mb * mc * md) / m_den
	total_exp := ea + eb + ec + ed - e_den
	if k <= 0.0 {
		return math.ldexp(m, total_exp)
	}
	n := int(math.floor(k / math.ln2))
	r := (k - f64(n) * ln2_hi) - f64(n) * ln2_lo
	return math.ldexp(m * math.exp(-r), total_exp - n)
}

// overdamped_mode returns the position and velocity terms c * exp(r * dt) and
// r * c * exp(r * dt) of one overdamped mode with amplitude c = (xc * x0 + v) / (2q).
// The numerator is combined before scaling so a pure opposite mode cancels to exactly
// zero instead of leaking the rounding error of two huge separately scaled terms. An
// overflowed numerator, or an xc * x0 that underflowed and lost its bits, falls back to
// scaling its x0 and v parts separately.
fn overdamped_mode(xc f64, x0 f64, v f64, r f64, q f64, dt f64) (f64, f64) {
	k := (-r) * dt
	p := xc * x0
	num := p + v
	if is_finite(num) && math.abs(p) >= min_normal {
		return scaled_exp_neg(num, 0.5, 1.0, 1.0, q, k), scaled_exp_neg(num, 0.5, r, 1.0, q, k)
	}
	pos := scaled_exp_neg(x0, xc, 0.5, 1.0, q, k) + scaled_exp_neg(v, 0.5, 1.0, 1.0, q, k)
	return pos, scaled_exp_neg(x0, xc, 0.5, r, q, k) + scaled_exp_neg(v, 0.5, r, 1.0, q, k)
}

// two_sum returns a + b and the exact rounding error of that sum.
fn two_sum(a f64, b f64) (f64, f64) {
	s := a + b
	bb := s - a
	return s, (a - (s - bb)) + (b - bb)
}

// sum3 adds three terms so that any two of them can cancel exactly, since
// compensated_sum3 keeps both rounding errors. Near max_f64 a partial sum, two_sum's
// s - a, or the total before the errors are added back can overflow while the sum
// fits. Halving the terms is exact for normal numbers, and once they are halved no
// step can overflow unless the sum itself does.
fn sum3(a f64, b f64, c f64) f64 {
	sum := compensated_sum3(a, b, c)
	if is_finite(sum) || !is_finite(a) || !is_finite(b) || !is_finite(c) {
		return sum
	}
	return 2.0 * compensated_sum3(0.5 * a, 0.5 * b, 0.5 * c)
}

fn compensated_sum3(a f64, b f64, c f64) f64 {
	s, e1 := two_sum(a, b)
	t, e2 := two_sum(s, c)
	return t + (e1 + e2)
}

fn sinc(u f64) f64 {
	if math.abs(u) < 1e-4 {
		u2 := u * u
		return 1.0 - u2 / 6.0 + (u2 * u2) / 120.0
	}
	return math.sin(u) / u
}

fn sinhc(u f64) f64 {
	if math.abs(u) < 1e-4 {
		u2 := u * u
		return 1.0 + u2 / 6.0 + (u2 * u2) / 120.0
	}
	return math.sinh(u) / u
}

// spring_from_response builds a SpringConfig from a perceptual response period
// (seconds) and damping ratio (< 1 bouncy, == 1 critically damped, > 1 gentle).
pub fn spring_from_response(response f64, damping_ratio f64) !SpringConfig {
	if !is_finite_pos(response) {
		return error('spring response must be finite and > 0')
	}
	if !is_finite_pos(damping_ratio) {
		return error('spring damping_ratio must be finite and > 0')
	}
	omega := (2.0 * math.pi) / response
	stiffness := omega * omega
	// Multiply 2*omega first so large damping_ratio values do not overflow unnecessarily.
	damping := (2.0 * omega) * damping_ratio
	// A subnormal stiffness or damping has lost the bits that set the damping ratio.
	if !is_finite(stiffness) || !is_finite(damping) || stiffness < min_normal
		|| damping < min_normal {
		return error('spring response/damping_ratio overflowed or underflowed finite range')
	}
	cfg := SpringConfig{
		mass:      1.0
		stiffness: stiffness
		damping:   damping
	}
	// Derive the rates as new_spring does, so every returned config is one it accepts.
	new_spring(cfg, 0.0, 0.0)!
	return cfg
}

// snappy returns a crisp, critically damped preset with no overshoot.
pub fn snappy() SpringConfig {
	return SpringConfig{
		stiffness: 300.0
		damping:   2.0 * math.sqrt(300.0)
	}
}

// gentle returns a slower, slightly overdamped preset for large surfaces.
pub fn gentle() SpringConfig {
	return SpringConfig{
		stiffness: 120.0
		damping:   26.0
	}
}

// bouncy returns an underdamped preset with noticeable overshoot.
pub fn bouncy() SpringConfig {
	return SpringConfig{
		stiffness: 220.0
		damping:   14.0
	}
}

// stiff returns a fast, tightly damped preset for small interactive controls.
pub fn stiff() SpringConfig {
	return SpringConfig{
		stiffness: 450.0
		damping:   38.0
	}
}

// new_spring validates config and returns a Spring starting at initial moving toward target.
pub fn new_spring(config SpringConfig, initial f64, target f64) !Spring {
	if !is_finite_pos(config.mass) || !is_finite_pos(config.stiffness) {
		return error('spring mass and stiffness must be finite and > 0')
	}
	if !is_finite_pos(config.damping) {
		return error('spring damping must be finite and > 0')
	}
	if !is_finite_pos(config.position_epsilon) || !is_finite_pos(config.velocity_epsilon) {
		return error('spring epsilons must be finite and > 0')
	}
	if !is_finite(initial) || !is_finite(target) || !is_finite(initial - target) {
		return error('spring initial and target must be finite with finite displacement')
	}
	// Take square roots before dividing so extreme stiffness/mass ratios stay finite.
	omega0 := math.sqrt(config.stiffness) / math.sqrt(config.mass)
	gamma := if config.mass <= 0.5 * math.max_f64 {
		config.damping / (2.0 * config.mass)
	} else {
		(config.damping * 0.5) / config.mass
	}
	// zeta may round to 0 when gamma is tiny next to omega0; both rates still describe the spring.
	zeta := gamma / omega0
	if !is_finite_pos(omega0) || !is_finite_pos(gamma) || !is_finite(zeta) {
		return error('spring parameters overflowed or underflowed finite dynamics')
	}
	mut omega_d := 0.0
	mut q := 0.0
	mut r1 := 0.0
	mut r2 := 0.0
	if zeta < 1.0 {
		// fma forms 1 - zeta^2 with one rounding, accurate both near 0 and near 1.
		omega_d = omega0 * math.sqrt(math.fma(-zeta, zeta, 1.0))
		if !is_finite_pos(omega_d) {
			return error('underdamped frequency underflowed finite range')
		}
	} else if zeta > 1.0 {
		// The roots come from c, m and k themselves, not from the rounded gamma and k/m:
		// with s = sqrt(c^2 - 4mk), r2 = -(c + s) / (2m) and, by Vieta's formula (which
		// avoids the cancellation in -c + s), r1 = -2k / (c + s). c^2 - 4mk is formed in
		// units of 2^(2e) (e from c). Recover the rounding error of m*k before
		// rescaling: even one lost bit can introduce a spurious slow mode.
		mc, e := math.frexp(config.damping)
		mk, ek := math.frexp(config.stiffness)
		mm, em := math.frexp(config.mass)
		scale := em + ek + 2 - 2 * e
		product := mm * mk
		residual := math.fma(-mm, mk, product)
		gap := math.fma(mc, mc, -math.ldexp(product, scale)) + math.ldexp(residual, scale)
		if gap > 0.0 {
			sg := math.sqrt(gap)
			sum := mc + sg
			q = math.ldexp(sg / mm, e - em - 1)
			r2 = -math.ldexp(sum / mm, e - em - 1)
			r1 = -math.ldexp(mk / sum, ek + 1 - e)
		} else {
			// Rounding right at critical can leave c^2 - 4mk <= 0 while zeta > 1; the
			// factored zeta form still gives that sliver a small positive q.
			q = omega0 * math.sqrt((zeta - 1.0) * (zeta + 1.0))
			r2 = -gamma - q
			r1 = -(omega0 / (-r2)) * omega0
		}
		if !is_finite_pos(q) || !is_finite(r1) || !is_finite(r2) || r1 >= 0.0 || r2 >= 0.0 {
			return error('overdamped roots overflowed or underflowed finite range')
		}
	}
	d0 := initial - target
	already_settled := math.abs(d0) <= config.position_epsilon
	cur := if already_settled {
		settled_state(target)
	} else {
		SpringState{
			position: initial
			velocity: 0.0
			target:   target
			settled:  false
		}
	}
	return Spring{
		cfg:     config
		omega0:  omega0
		gamma:   gamma
		zeta:    zeta
		q:       q
		r1:      r1
		r2:      r2
		omega_d: omega_d
		cur:     cur
		disp:    if already_settled { 0.0 } else { d0 }
	}
}

// state returns the spring's current state.
pub fn (s &Spring) state() SpringState {
	return s.cur
}

// config returns the spring's validated physical configuration.
pub fn (s &Spring) config() SpringConfig {
	return s.cfg
}

// reduced_motion returns the spring's reduced-motion policy.
pub fn (s &Spring) reduced_motion() ReducedMotion {
	return s.reduced
}

// is_settled reports whether the spring has come to rest at its target.
pub fn (s &Spring) is_settled() bool {
	return s.cur.settled
}

// angular_frequency returns the spring's undamped natural frequency sqrt(k / m).
pub fn (s &Spring) angular_frequency() f64 {
	return s.omega0
}

// damping_ratio returns zeta = c / (2 * sqrt(m * k)).
pub fn (s &Spring) damping_ratio() f64 {
	return s.zeta
}

// set_reduced_motion updates the reduced-motion policy. Enabling .snap settles
// an initialized spring immediately at its target with zero velocity.
pub fn (mut s Spring) set_reduced_motion(policy ReducedMotion) {
	s.reduced = policy
	if policy == .snap && s.omega0 > 0.0 {
		s.disp = 0.0
		s.cur = settled_state(s.cur.target)
	}
}

// set_target retargets the spring while preserving position and velocity when
// outside settling tolerance. If both the new displacement and current velocity
// are already within epsilons (or under ReducedMotion.snap), it settles at target.
pub fn (mut s Spring) set_target(target f64) ! {
	if s.omega0 <= 0.0 {
		return error('spring must be created with new_spring')
	}
	if !is_finite(target) {
		return error('spring target must be finite')
	}
	if s.reduced == .snap {
		s.disp = 0.0
		s.cur = settled_state(target)
		return
	}
	delta_t := s.cur.target - target
	new_disp := if target == s.cur.target {
		s.disp
	} else if is_finite(delta_t) && (s.cur.position - s.cur.target) != s.disp {
		delta_t + s.disp
	} else {
		s.cur.position - target
	}
	if !is_finite(new_disp) {
		return error('spring target must be finite with finite displacement')
	}
	if math.abs(new_disp) <= s.cfg.position_epsilon
		&& math.abs(s.cur.velocity) <= s.cfg.velocity_epsilon {
		s.disp = 0.0
		s.cur = settled_state(target)
		return
	}
	s.disp = new_disp
	s.cur = SpringState{
		position: s.cur.position
		velocity: s.cur.velocity
		target:   target
		settled:  false
	}
}

// set_velocity injects an instantaneous velocity (for example from a drag release).
// Under ReducedMotion.snap the spring stays settled at its target.
pub fn (mut s Spring) set_velocity(velocity f64) ! {
	if s.omega0 <= 0.0 {
		return error('spring must be created with new_spring')
	}
	if !is_finite(velocity) {
		return error('spring velocity must be finite')
	}
	if s.reduced == .snap {
		s.disp = 0.0
		s.cur = settled_state(s.cur.target)
		return
	}
	if math.abs(s.disp) <= s.cfg.position_epsilon && math.abs(velocity) <= s.cfg.velocity_epsilon {
		s.disp = 0.0
		s.cur = settled_state(s.cur.target)
		return
	}
	s.cur = SpringState{
		position: s.cur.position
		velocity: velocity
		target:   s.cur.target
		settled:  false
	}
}

// snap moves both position and target immediately to position with zero velocity.
pub fn (mut s Spring) snap(position f64) ! {
	if s.omega0 <= 0.0 {
		return error('spring must be created with new_spring')
	}
	if !is_finite(position) {
		return error('spring snap position must be finite')
	}
	s.disp = 0.0
	s.cur = settled_state(position)
}

fn (s &Spring) evaluate(dt f64) !(SpringState, f64) {
	if s.omega0 <= 0.0 {
		return error('spring must be created with new_spring')
	}
	if !is_finite(dt) || dt < 0.0 {
		return error('spring dt must be finite and >= 0')
	}
	if s.reduced == .snap || s.cur.settled {
		return settled_state(s.cur.target), 0.0
	}
	if dt == 0.0 {
		return s.cur, s.disp
	}
	x0 := s.disp
	v0 := s.cur.velocity
	gdt := s.gamma * dt
	mut x := 0.0
	mut v := 0.0
	if s.zeta > 1.0 && s.q * dt > hyperbolic_cutoff {
		// Two-exponential form for large q*dt avoids cosh/sinh overflow and cancellation.
		x1, v1 := overdamped_mode(-s.r2, x0, v0, s.r1, s.q, dt)
		x2, v2 := overdamped_mode(s.r1, x0, -v0, s.r2, s.q, dt)
		x = x1 + x2
		v = v1 + v2
	} else {
		// Scale every term in frexp/ldexp space before adding or multiplying by trig/hyperbolic factors.
		sx0 := scaled_exp_neg(x0, 1.0, 1.0, 1.0, 1.0, gdt)
		sv0 := scaled_exp_neg(v0, 1.0, 1.0, 1.0, 1.0, gdt)
		x_decay_t := scaled_exp_neg(x0, s.gamma, dt, 1.0, 1.0, gdt)
		v_decay_t := scaled_exp_neg(v0, dt, 1.0, 1.0, 1.0, gdt)
		v_damp_t := scaled_exp_neg(v0, s.gamma, dt, 1.0, 1.0, gdt)
		x_accel_t := scaled_exp_neg(x0, s.omega0, s.omega0, dt, 1.0, gdt)
		if sx0 != 0.0 || sv0 != 0.0 || x_decay_t != 0.0 || v_decay_t != 0.0 || v_damp_t != 0.0
			|| x_accel_t != 0.0 {
			// A short time does not imply a small change after a fast release: when the
			// velocity term rivals x0, the change alone can overflow, so the terms go to sum3.
			small_release := math.abs(v_decay_t) <= 0.5 * math.abs(x0)
			if s.zeta < 1.0 {
				theta := s.omega_d * dt
				c := math.cos(theta)
				sc := sinc(theta)
				x = if gdt <= short_step && theta <= short_step && small_release {
					h := math.sin(0.5 * theta)
					x0 + (x0 * (math.expm1(-gdt) * c - 2.0 * h * h) + (v_decay_t + x_decay_t) * sc)
				} else if !small_release && theta < 1e-4 {
					// Retain cos(theta) - sinc(theta) even when both round to one.
					t2 := theta * theta
					diff := t2 * (-1.0 / 3.0 + t2 / 30.0)
					(sx0 + v_decay_t) * sc + (sx0 * diff + x_decay_t * sc)
				} else {
					sum3(sx0 * c, v_decay_t * sc, x_decay_t * sc)
				}
				v = sv0 * c - (v_damp_t + x_accel_t) * sc
			} else if s.zeta == 1.0 {
				x = if gdt <= short_step && small_release {
					x0 + (x0 * math.expm1(-gdt) + (v_decay_t + x_decay_t))
				} else {
					sum3(sx0, v_decay_t, x_decay_t)
				}
				v = sv0 - v_damp_t - x_accel_t
			} else {
				// q < gamma, so u = q * dt is short whenever gamma * dt is.
				u := s.q * dt
				c := math.cosh(u)
				sh := sinhc(u)
				x = if gdt <= short_step && small_release {
					h := math.sinh(0.5 * u)
					x0 + (x0 * (math.expm1(-gdt) * c + 2.0 * h * h) + (v_decay_t + x_decay_t) * sh)
				} else {
					// sh can exceed 1, so v_decay_t * sh can overflow while the sum fits;
					// then add the opposing damping term to it before scaling.
					vs := v_decay_t * sh
					if is_finite(vs) {
						sum3(sx0 * c, vs, x_decay_t * sh)
					} else {
						sx0 * c + (v_decay_t + x_decay_t) * sh
					}
				}
				v = sv0 * c - (v_damp_t + x_accel_t) * sh
			}
		}
	}
	// While the displacement has not moved, the position stays put: target + x can round
	// away from a position set directly (the initial one, or one kept by set_target).
	position := if x == x0 { s.cur.position } else { s.cur.target + x }
	if !is_finite(x) || !is_finite(v) || !is_finite(position) {
		return error('spring evaluation overflowed finite range')
	}
	if math.abs(x) <= s.cfg.position_epsilon && math.abs(v) <= s.cfg.velocity_epsilon {
		return settled_state(s.cur.target), 0.0
	}
	return SpringState{
		position: position
		velocity: v
		target:   s.cur.target
		settled:  false
	}, x
}

// sample evaluates the spring dt seconds ahead without mutating s.
pub fn (s &Spring) sample(dt f64) !SpringState {
	next, _ := s.evaluate(dt)!
	return next
}

// advance steps the spring forward by dt seconds and returns the updated state.
pub fn (mut s Spring) advance(dt f64) !SpringState {
	next, next_disp := s.evaluate(dt)!
	s.cur = next
	s.disp = next_disp
	return next
}
