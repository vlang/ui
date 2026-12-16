# clock

`ui.clock` provides a logical-time `VirtualClock` and a bounded catch-up `FixedRateDomain` for deterministic UI scheduling and headless tests that run without sleeping. The clock supports one-shot timers with `after`, `debounce`, leading and trailing `throttle`, cancellation with `cancel` and `cancel_key`, and time control with `advance`, `advance_to`, and `step_next`. The module is opt-in, has zero imports, and keeps no global mutable state.

## Example

```v
import ui.clock

fn main() {
	mut c := clock.new_clock(0)!
	c.debounce(150, 'search', 'v')!
	c.advance(100)!
	c.debounce(150, 'search', 'vlang')! // resets deadline to 250 ms
	assert c.advance(100)!.len == 0
	due := c.advance(50)!
	assert due.len == 1 && due[0].payload == 'vlang' && due[0].scheduled_ms == 250
}
```

## Semantics

- `VirtualClock` fires due timers in `(scheduled_ms, id)` order. It rejects negative durations, backward time jumps, and `i64` deadline overflows. Pending timers and active throttle keys each have a cap of `max_timers` (4096). Mutations copy on write to keep value copies independent, and the clock releases backing storage when drained or emptied.
- `debounce(delay_ms, key, payload)` replaces any pending timer for `key` with a fresh deadline at `now_ms() + delay_ms`.
- `throttle(interval_ms, key, payload)` fires immediately outside cooldown and returns a `ThrottleResult` with `fired` set to true and `event` populated. During cooldown, calls coalesce into one timer scheduled for the cooldown boundary, with `fired` set to false and `trailing_id` populated. When the trailing timer fires, the next cooldown is calculated from its `scheduled_ms`.
- `new_fixed_rate(period_ms, max_catch_up, origin_ms)` tracks a monotonic step grid. `drain(at_ms)` returns at most `max_catch_up` (`0..4096`) newest grid timestamps and counts older skipped ticks in `dropped_steps`.
- Non-empty timer keys reject invalid UTF-8, ASCII and Unicode `White_Space`, and C0, DEL, and C1 controls. Payloads reject invalid UTF-8 and allow only `\t`, `\n`, and `\r` among those control characters.
