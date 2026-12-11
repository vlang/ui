# history

`ui.history` is an optional, pure-V transactional undo/redo sub-module with zero imports and no global state. Nothing else in `ui` imports it, so desktop and mobile builds compile none of it unless you import it:

```v
import ui.history
```

## API

- `new_timeline[T](initial)` and `new_timeline_with_config[T](initial, Config{ max_depth }) !Timeline[T]` create a clean timeline starting at `initial` (default `default_max_depth = 256`; `max_depth <= 0` returns an error).
- `push(label, state) !` records a labeled snapshot and discards any redo branch.
- `push_coalesced(label, key, state) !` merges consecutive edits with the same non-empty `key` at the tip into one undo step, stopping at `seal_coalesce()`, `push()`, `undo()`, `redo()`, `mark_saved()`, or group boundaries.
- `undo() !T` and `redo() !T` move the cursor and return the restored state.
- `begin_group(label) !`, `commit_group() !`, and `rollback_group() !` group nested edits into one atomic labeled step or roll them back cleanly; empty groups preserve redo history.
- `mark_saved() !` records the current generation as the clean savepoint; `is_dirty()` stays accurate across undo, redo, branch truncation, and `max_depth` eviction. `reset(initial) !` clears history to a clean baseline.
- Read-only queries: `current()`, `can_undo()`, `can_redo()`, `undo_count()`, `redo_count()`, `undo_label()`, `redo_label()`, `is_dirty()`, `in_group()`, `group_depth()`, `generation()`, and `max_depth()`.

## Behavior

- **Zero-value safety.** All fallible methods reject a zero-value `Timeline[T]{}` without mutating state; read-only queries return safe defaults.
- **Fail-closed transactions.** While a group is open, `can_undo()` and `can_redo()` are `false`, and `undo`, `redo`, `mark_saved`, and `reset` return errors without mutating state.
- **Bounded memory.** Exceeding `max_depth` evicts the oldest entries into a fresh backing slice so dropped snapshots do not stay pinned. Snapshots are stored by value; callers placing slices, maps, or references inside `T` should pass immutable or cloned values.

## Example

```v
import ui.history

fn main() {
	mut h := history.new_timeline('hello')
	h.push_coalesced('Typing', 'type', 'hello w')!
	h.push_coalesced('Typing', 'type', 'hello world')!
	h.begin_group('Shout')!
	h.push('Upper', 'HELLO WORLD')!
	h.push('Bang', 'HELLO WORLD!')!
	h.commit_group()!
	println(h.undo()!) // hello world
	println(h.undo()!) // hello
}
```
