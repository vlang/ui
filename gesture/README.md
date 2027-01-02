# `ui.gesture`

Opt-in pure-V deterministic pointer gesture recognizer and simultaneous-gesture arbitrator (`import ui.gesture`), using only stdlib `math` and zero global mutable state.

## Usage

```v
import ui.gesture

mut rec := gesture.new_recognizer(gesture.Config{}, [.tap, .double_tap, .pan, .swipe, .long_press])!
_ = rec.feed(gesture.PointerEvent{ pointer_id: 1, phase: .down, x: 40, y: 40, time_ms: 100 })!
_ = rec.feed(gesture.PointerEvent{ pointer_id: 1, phase: .up, x: 42, y: 41, time_ms: 140 })!
// Wait past double_tap_interval_ms (300 ms) so a second tap can no longer form a double tap.
events := rec.tick(450)!
if events.len != 1 || events[0].kind != .tap || events[0].tap_count != 1 {
	panic('expected one single tap after the double-tap window')
}
```

## Semantics

- With both `.tap` and `.double_tap` enabled, the first release defers `.tap` so a matching second tap can emit `.double_tap` on its own. A `tick(now_ms)` past `double_tap_interval_ms` emits the deferred tap. A second interaction outside the time or distance window, beyond tap slop, or transitioning into pan, swipe, long press, or cancel emits the deferred tap before any new gesture. With `.tap` alone, `.up` emits a tap immediately.
- Movement past `tap_slop` cancels tap and long-press eligibility. A move that reaches `pan_threshold` begins `.pan` with `.began`, followed by `.changed` and either `.ended` or `.cancelled`. A release that reaches `swipe_min_distance` within `swipe_max_ms` emits `.swipe` after any `.pan` `.ended` event. Swipes report a cardinal `Direction`, with exact 45-degree ties resolved horizontally.
- Call `tick(now_ms)` before feeding a later pointer sample when a tap can expire or a press can reach `long_press_ms`. A press held within `tap_slop` for that long can emit `.long_press` with `.recognized`, followed by `.ended` or `.cancelled`. The recognized long press takes precedence over pan, swipe, and tap for that interaction.
- Pan velocity is the step from the previous sample time. Samples that share a `time_ms` repeat the current velocity, and the next later sample includes their movement. A release at the last position keeps the velocity of the last movement, ready to hand to a fling or spring, if it comes within `release_window_ms` (50 ms) of that movement, and reports `0.0` after a longer pause. Swipe velocity is averaged over the whole gesture. `vx` and `vy` are in pixels per second and are `0.0` for `.cancelled`. Ticks advance the logical clock while leaving pointer sample times intact.
- Logical `time_ms` must be non-negative and monotonically non-decreasing across `feed` and `tick` until `reset()`. Secondary `pointer_id` events are ignored while a primary pointer is active. Cancelled pan and long-press events report the last tracked pointer coordinates. A zero-value `Recognizer{}`, empty kind lists, non-finite coordinates or thresholds, non-positive thresholds, backward timestamps, and `f64` delta, distance, or velocity overflows return errors before state changes. All emitted `GestureEvent` floats are finite. Copies of a `Recognizer` track gestures independently.
