# reactive

`ui.reactive` is an optional reactive state model written in plain V with no dependencies. Nothing else in `ui` uses it, so it costs nothing unless you import it:

```v
import ui.reactive
```

## API

- `new_model() &Model` creates an empty model.
- `Value` is `bool`, `f64`, `i64`, `int`, `string`, or `[]string`.
- `set(key, val) !` stores a value and notifies observers, or queues the write while a batch is open.
- `get(key) ?Value` returns a pending batch write, a stored value, or a computed result.
- `has(key) bool` reports whether a key is pending in an open batch, stored, or computed. It never runs a computed function.
- `define_computed(key, deps, compute) !` and `remove_computed(key) !` manage derived keys. `compute` is a `ComputedFn`, `fn (m &Model) Value`.
- `begin_batch()` and `end_batch() !` group writes into one notification pass.
- `subscribe(key, cb) SubscriptionToken`, `unsubscribe(token) bool`, and `observer_count() int` manage observers. `cb` is an `ObserverFn`, `fn (key string, val Value)`.

## Behavior

- **Waves.** A `set` outside a batch, or the outermost `end_batch`, starts a flush. A flush applies pending writes in waves. Each wave stores the new values, orders the changed keys and their dependents topologically (lexically within a level), evaluates each key once, and then calls observers.
- **Diamonds.** Within a wave each computed key whose evaluation reaches no cycle is evaluated at most once (including reads from observers in that wave when no nested batch is open), so a key reached through two paths has one consistent value and its observers fire once.
- **Observers.** Observers of a key fire in registration order. Observers on a computed key fire whenever any of its dependencies changed in that wave, even if the computed result stayed equal. A wave uses the observers registered when it started: one added during a wave waits for the next wave, and one removed during a wave does not fire.
- **Writes from observers.** An observer may write keys not yet notified in the current flush; those writes run in a new wave. Writing a different value to a key already notified in the flush returns a feedback error, while writing back the same value does nothing. A flush that passes 1024 waves returns an error and drops the remaining writes.
- **Batches.** Batches nest, and `get` and `has` see pending writes whenever a batch is open (including an explicit batch opened inside an observer). A batch that leaves every key at its original value notifies nothing. An `end_batch` without a matching `begin_batch` returns an error.
- **Equality.** Unchanged writes are ignored. Values compare by variant and content, so `int(1)` and `i64(1)` differ, and NaN equals NaN.
- **Copies.** `[]string` values are copied on `set`, on `get`, and for each observer, so no caller can change stored state through a slice.
- **Computed keys.** Computed functions must only read the model: `set`, `define_computed`, `remove_computed`, and `end_batch` return an error while one runs, `begin_batch`, `subscribe`, and `unsubscribe` are ignored without changing state while one runs (`subscribe` returns a zero token and `unsubscribe` returns `false`), and `define_computed` and `remove_computed` also fail while observers run. A computed key cannot be `set` or defined over a stored or pending key. A definition that would create a direct or transitive cycle is rejected, and the previous definition stays. A computed function that reads a key already being evaluated gets `none`, and that result is never reused.
- **Tokens.** A token removes only its own observer, and only on the model that issued it.

## Example

```v
import ui.reactive

fn main() {
	mut m := reactive.new_model()
	m.define_computed('total', ['price', 'qty'], fn (src &reactive.Model) reactive.Value {
		price := src.get('price') or { return reactive.Value(0) }
		qty := src.get('qty') or { return reactive.Value(0) }
		return reactive.Value((price as int) * (qty as int))
	})!
	token := m.subscribe('total', fn (key string, val reactive.Value) {
		if val is int {
			println('${key} = ${val}')
		}
	})
	m.begin_batch()
	m.set('price', 3)!
	m.set('qty', 4)!
	m.end_batch()! // prints "total = 12" once
	m.unsubscribe(token)
}
```
