# `ui.tour`

Opt-in state for a guided tour (coachmarks): a fixed list of steps, each shown next to a mounted anchor such as a toolbar button, or as a centered card (`import ui.tour`). It tracks the current step, steps whose anchor is not mounted, and the tour version the user has already completed or dismissed. It has no imports, no global state and reads no clock. It draws nothing: draw a card only while `phase` is `.active` (a popover next to `current_anchor_id`, or a centered card when that is `''`), and pass the ids of the anchors on screen to `set_anchors` whenever they change.

## Usage

```v
import ui.tour

steps := [tour.StepSpec{ id: 'welcome' }, tour.StepSpec{ id: 'search', anchor_id: 'search_box' },
	tour.StepSpec{ id: 'share', anchor_id: 'share_button' }]
mut t := tour.new_tour(tour.TourConfig{ version: 2 }, steps, 1)!
assert t.state().should_auto_show
t.set_anchors(['search_box'])!
first := t.start()!
assert first.current_step_id == 'welcome' && !first.can_go_prev
second := t.next()!
assert second.current_anchor_id == 'search_box' && second.can_go_prev
done := t.next()!
assert done.phase == .completed && done.seen_version == 2
```

- **Availability**: a step is available when its `anchor_id` is `''` or in the last `set_anchors` list. Under `missing_anchor: .skip` (the default), `start`, `next`, `prev` and `set_anchors` pass over an unavailable step when it is `skippable` (the default) and pause on it when it is not. Under `.pause` they never pass over a step and pause on an unavailable one. A paused tour becomes active when `set_anchors` mounts the anchor of its step.
- **Moving**: `next` needs an active tour and completes it when every later step is passed over or there is none. `prev` and `jump_to` also work while paused. `prev` is an error when there is no earlier step to stop at, and `jump_to` is an error for a step that `.skip` passes over right now. `can_go_prev` and `can_go_next` are `true` exactly when `prev` and `next` would succeed. `handle_key` maps `.next`, `.prev` and `.escape` to `next`, `prev` and `dismiss`.
- **When the current anchor goes away**: under `.skip`, `set_anchors` moves off a skippable step, first to the nearest later step that is not passed over, or else to the nearest earlier one. If that step is not skippable and its anchor is missing too, the tour pauses there. The tour pauses in place when there is no such step (until a later call mounts an anchor that gives it one), when the current step is not skippable, and under `.pause`.
- **Seen version**: completing or dismissing updates `seen_version` to `max(seen_version, version)` (never lowering a higher saved value), and `should_auto_show` is `true` while the tour is idle and `seen_version < version`. Save `seen_version` and pass it to `new_tour` next time; raising `version` above the saved `seen_version` offers the tour again. `dismiss` needs `allow_dismiss` and a running tour. `reset(false)` makes the tour idle and forgets visited steps, and `reset(true)` also sets `seen_version` to 0.
- **Restarting**: `start` changes nothing on an active tour, or on a paused one with `resume_on_start` (the default), which keeps waiting for its anchor. Otherwise it forgets visited steps and starts from the first step that is not passed over, or pauses on the first step when every step is passed over. `visited_count` and `is_step_visited` cover the steps shown as active since then.
- **Limits and safety**: a tour has at most 64 steps, and a `set_anchors` list at most 1024 entries, duplicates included. Duplicates are then dropped. Step ids, anchor ids and the ids passed to `jump_to` and `is_step_visited` have 1 to 128 bytes of UTF-8 without white space, controls or the 12 bidirectional controls of Unicode. Step ids are unique. Failed calls change nothing, and errors never repeat the input. Value copies of a tour are independent. On `Tour{}` and a tour decoded from JSON, the eight changing calls and `is_step_visited` return errors, `is_initialized` returns `false` and `state` returns `TourState{ current_index: -1 }`.
