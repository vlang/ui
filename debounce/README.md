# `ui.debounce`

Opt-in debounce and throttle gate (`import ui.debounce`): a search that waits until the typing pauses, or a scroll handler that runs at most every 100 ms. It has no imports, no global state, no timers and no callbacks. The caller passes in the time, so a test or a virtual clock can replay any schedule without sleeping.

## Usage

```v
import ui.debounce

mut search := debounce.new_gate(debounce.GateConfig{ delay_ms: 150, max_wait_ms: 1000 })!
first := search.trigger(0)! // A key press. Nothing runs yet.
println(first.next_deadline_ms) // 150
second := search.trigger(100)! // Another one moves the deadline.
println(second.next_deadline_ms) // 250
due := search.tick(250)!
println('${due.fire} ${due.merged_count}') // true 2
```

- **Decisions**: run the action when `fire` is true. When `has_deadline` is true, call `tick` at `next_deadline_ms`, for example from a `ui.after` callback. A tick that comes early fires nothing and returns the current deadline, and a late one still fires. `merged_count` is the number of triggers a fire stands for: 1 for a trigger that fires on its own, `k` for `k` merged triggers, and 0 without a fire. Dropped triggers are not counted.
- **Debounce** (the default): each trigger restarts a window of `delay_ms`. `trailing` (on by default) holds the triggers and fires once when the window ends, and `leading` fires at once on the trigger that opens a window. With only `leading`, the other triggers are dropped. `max_wait_ms` limits how long a steady stream is held back, counted from the trigger that opened the window or from the last fire in it. With only `leading`, the first trigger at or after that limit fires.
- **Throttle** (`mode: .throttle`): triggers do not extend the window, and every fire starts a new one, so fires are at least `delay_ms` apart unless `flush` or `cancel` is used. It takes no `max_wait_ms`.
- **Missed ticks**: a trigger that arrives when held triggers are already due joins them, and all of them fire at once as one action.
- **flush and cancel**: `flush` fires held triggers early. A debounce then has no open window, and a throttle starts a new one. Without held triggers it leaves the window alone. `cancel` drops held triggers, closes the window and returns whether any were held.
- **Time and limits**: timestamps are milliseconds, at least 0, and must not go back, also after `cancel`. Use a monotonic clock such as `i64(time.sys_mono_now() / 1_000_000)`. `delay_ms` is 1 to 86400000 (24 hours), and `max_wait_ms` is 0 (no limit) or `delay_ms` to 86400000. `trigger` returns an error when `now_ms` plus the longer of the two exceeds the `i64` range, and when `pending_count` is already `max_u64`, so `merged_count` is always exact. `fire_count` stops at `max_u64`, so it never keeps a `tick` or `flush` from firing. Failed calls change nothing.
- **Uninitialized gates**: on `Gate{}` and a gate decoded from JSON, `trigger`, `tick`, `flush` and `cancel` return errors, while `is_pending` and `has_deadline` return `false`, `pending_count`, `next_deadline_ms` and `fire_count` return 0, and `config` returns `GateConfig{}`. Copies of a gate are independent.
