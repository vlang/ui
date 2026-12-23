# motion

`ui.motion` is an optional, pure-V closed-form spring physics sub-module with no external dependencies and no global state. Nothing else in `ui` imports it, so desktop and mobile builds compile none of it unless you import it:

```v
import ui.motion
```

## API

- `SpringConfig` configures `mass`, `stiffness`, `damping`, `position_epsilon`, and `velocity_epsilon`.
- `spring_from_response(response, damping_ratio) !SpringConfig` converts a perceptual response period (seconds) and damping ratio (`< 1` bouncy, `1` critically damped, `> 1` overdamped) into a `SpringConfig`, and refuses a pair whose stiffness or damping overflows or underflows or whose config `new_spring` would refuse.
- Presets: `snappy()`, `gentle()`, `bouncy()`, and `stiff()`.
- `new_spring(config, initial, target) !Spring` validates finite positive parameters and constructs a spring.
- `sample(dt) !SpringState` evaluates `dt >= 0` seconds ahead without mutating the spring; `advance(dt) !SpringState` steps the spring forward and returns the new state.
- `set_target(target) !` retargets mid-flight while preserving position and velocity when outside settling tolerance (settling immediately if both displacement and velocity are already within epsilons or under `.snap`); `set_velocity(v) !` injects gesture release velocity; `snap(pos) !` jumps immediately to rest.
- `set_reduced_motion(ReducedMotion)` toggles `.allow` vs `.snap`. To bridge an existing `ui` component's `reduce_motion bool`: `s.set_reduced_motion(if reduce_motion { .snap } else { .allow })`.
- Read-only queries: `state()`, `config()`, `reduced_motion()`, `is_settled()`, `angular_frequency()`, and `damping_ratio()`.

## Behavior

- **Closed-form dynamics.** Each step solves `m*x'' + c*x' + k*(x - target) = 0` analytically across underdamped (`zeta < 1`), critically damped (`zeta == 1`), and overdamped (`zeta > 1`) regimes, tracking exact relative displacement across steps. Before settling, stepping by `dt1` then `dt2` matches stepping directly by `dt1 + dt2` up to rounding: each step rounds the displacement to its float spacing, so steps that each move it by less than half a spacing (1 at a displacement of `1e16`) leave it where it was.
- **Settling.** A spring settles only when both `|position - target| <= position_epsilon` and `|velocity| <= velocity_epsilon`, preventing false early stops at high-velocity crossings or turnaround peaks. `new_spring` starts settled at `target` when `|initial - target| <= position_epsilon`. Once settled, `position` snaps to `target` and `velocity` to `0.0`.
- **Large time steps.** Exponential scaling avoids premature underflow for large displacements and settles cleanly once the decaying terms underflow; intermediate angle or magnitude overflows return an error.
- **Reduced motion.** When `.snap` is active, target changes, velocity injections, and steps immediately return `target` with `velocity = 0.0` and `settled = true`.
- **Validation.** Non-finite inputs (`NaN`, `Inf`), non-positive physical constants or epsilons, overflowed displacements, rates that overflow or underflow to zero, and negative `dt` return errors without mutating state. All fallible methods (`sample`, `advance`, `set_target`, `set_velocity`, `snap`) reject a zero-value `Spring{}` without mutating state.

## Example

```v
import ui.motion

fn main() {
	cfg := motion.spring_from_response(0.35, 0.85)!
	mut s := motion.new_spring(cfg, 0.0, 100.0)!
	for !s.is_settled() {
		st := s.advance(1.0 / 120.0)!
		println('pos=${st.position:.2f} vel=${st.velocity:.2f}')
	}
}
```
