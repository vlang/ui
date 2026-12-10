# `ui.optimistic`

Opt-in ledger for optimistic updates (`import ui.optimistic`): show a change at once, then keep it or take it back when the server answers. It has no imports and no global state. It sends nothing and draws nothing: the application passes in the answers and rebuilds its view from `state`.

## Usage

```v
import ui.optimistic

fn add(items []string, item string) []string {
	mut next := items.clone()
	next << item
	return next
}

mut list := optimistic.new_ledger[[]string, string](['milk'], optimistic.LedgerConfig{})!
eggs := list.stage('eggs')!
tea := list.stage('tea')!
println(list.state(add)!) // ['milk', 'eggs', 'tea']
list.ack(tea, ['milk', 'tea'])! // The server saved tea first.
println(list.state(add)!) // ['milk', 'tea', 'eggs']
list.reject(eggs)!
println(list.state(add)!) // ['milk', 'tea']
```

- **State**: `state(apply)` starts from the confirmed state and applies the pending actions, oldest first. `apply` runs again on every call, so it must depend only on its arguments and return a new value. `committed` leaves the pending actions out, and `preview_without(id, apply)` shows what `reject(id)` would leave.
- **Answers**: `ack(id, confirmed)` replaces the confirmed state and removes that one mutation. Use it when `confirmed` includes `id` and excludes every other pending mutation. `ack_through(id, confirmed)` also removes every older pending mutation. Use it only when `confirmed` includes `id` and every older pending mutation and excludes every mutation that will stay pending. If an answer includes another subset, such as `b` and `c` without the older `a`, neither call fits directly, and the caller has to account for which ids it contains. `reject(id)` only removes the mutation, and `clear_pending` removes all. `rebase(server_state)` replaces the confirmed state and removes none, so `server_state` must exclude every pending mutation. A late answer to a removed mutation returns an error and changes nothing.
- **Limits**: at most 256 mutations are pending, or fewer with `LedgerConfig.max_pending`. Ids start at 1 and are never reused within a ledger. Failed calls change nothing. On `Ledger[T, A]{}` and a ledger decoded from JSON, `committed`, `state`, `preview_without`, `stage`, `ack`, `ack_through`, `reject`, `rebase` and `clear_pending` return errors, while `pending` and `pending_ids` return empty arrays, `pending_count` returns `0`, and `has_pending` and `is_pending` return `false`. Value copies have independent queues, but arrays, maps and references inside states and actions are stored as given, so treat them as immutable.
