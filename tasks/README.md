# `ui.tasks`

Opt-in pure-V async task scope and one-shot cancellation token ledger
(`import ui.tasks`) for rejecting stale async results across repeated queries,
view revisions, and surface disposal. The module has no imports or global
mutable state.

## Usage

```v
import ui.tasks

mut scope := tasks.new_scope('search-panel')!
first := scope.begin('query')!
second := scope.begin('query')!
assert !scope.claim(first)!  // superseded by second
assert scope.claim(second)!  // commits once
assert !scope.claim(second)! // cannot replay
```

## Semantics

- `begin(key)` supersedes any earlier pending token for that key.
  `is_current(token)` checks whether a token is active. `claim(token)` validates
  and consumes it in one step, returning `false` for stale or replayed tokens.
  Serialize access to each `Scope`, for example on the UI thread, because the
  ledger has no internal locking.
- `advance_revision()` increments the revision and invalidates all pending
  tokens. `dispose()` permanently closes the scope. Subsequent `begin()` and
  `advance_revision()` calls return errors, and prior tokens can no longer be
  claimed.
- Copies of a `Scope` isolate their writes to the pending map. A scope rejects
  tokens from another `scope_id` and allows up to `max_pending` (1024) active
  keys. An existing key can still be superseded at capacity. Identifiers must
  contain 1 to 256 valid UTF-8 bytes without Unicode `White_Space` or C0, DEL, or
  C1 controls.
- `new_scope()` starts at revision `0` and serial `0`. Give each surface
  instance a unique `scope_id` such as `'search-panel#2'` so tokens from an
  earlier instance cannot match when the surface reopens.
