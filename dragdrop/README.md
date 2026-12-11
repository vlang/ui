# `ui.dragdrop`

Opt-in state for one typed drag between registered drop targets (`import ui.dragdrop`), with no imports and no global state. It decides which targets take a drag and with what effect; it draws nothing, reads no events and moves no data.

## Usage

```v
import ui.dragdrop

mut s := dragdrop.new_session()
s.register_target(dragdrop.TargetSpec{ id: 'done', accepts: ['card'], allowed: [.move], positions: [.inside] })!
s.register_target(dragdrop.TargetSpec{ id: 'album', accepts: ['image/*'], allowed: [.copy], positions: [.inside] })!
s.begin(dragdrop.Payload{ source_id: 'todo', types: ['card'], item_ids: ['c1'], allowed: [.move, .copy] })!
assert s.hover('done', .inside, .copy)! == .move // Pointer: `done` only allows a move.
assert s.step_target(1, .inside, .none)! == 'done' // Keyboard: `album` does not take cards.
outcome := s.drop()!
assert outcome.target_id == 'done' && outcome.effect == .move && outcome.item_ids == ['c1']
```

## Semantics

- **Types**: a type is an ASCII name such as `card` or `image/png`, compared without case. Each name, before or after the slash, has at most 127 characters (RFC 6838). Targets may also accept a family such as `image/*`. `*`, `*/*` and MIME parameters are errors. One matching type is enough.
- **Effects**: the preferred effect applies when both sides allow it, otherwise the first one in the target's `allowed` that the payload allows too. Pass `.none` for no preference. A result of `.none` means that the target refuses the drag.
- **Self-drop**: a target whose id is the `source_id` or one of the `item_ids` refuses unless it sets `allow_self_drop`. The session does not know about trees, so the caller has to keep a folder out of its own descendants.
- **Keyboard**: `step_target` goes through the targets that take the drag, in registration order, and wraps around. From a target that refuses, it goes to the nearest one that does not.
- **Ending**: `drop` fails and keeps the drag when nothing is hovered or the hovered target refuses. `cancel` and `clear_hover` do nothing when there is nothing to end. Targets stay registered.
- **Lists**: `reorder_index` gives an item's index after a `.before` or `.after` move, which is the `to` that `reorder_move` in `ui` takes.
- **Safety**: ids must be UTF-8 without white space or control characters, in at most `max_text_len` (1024) bytes. Invalid input and values over the `max_*` limits are errors that change nothing and do not repeat the input. `Session{}` fails closed, and value copies are independent.
