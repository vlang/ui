# fsm

`ui.fsm` provides a deterministic, validated finite state machine (`Machine`) for UI workflows and agent-inspectable state charts, including guarded transitions, wildcard fallbacks, copy-on-write bounded history, static reachability/dead-end analysis, and BFS shortest-path planning. It is opt-in, has zero imports, and keeps no global mutable state.

## Example

```v
import ui.fsm

fn main() {
	mut m := fsm.new_machine(fsm.MachineSpec{
		initial:      'idle'
		states:       ['idle', 'loading', 'ready', 'done']
		final_states: ['done']
		transitions:  [
			fsm.TransitionSpec{ from: 'idle', event: 'fetch', to: 'loading', action: 'start_req' },
			fsm.TransitionSpec{ from: 'loading', event: 'ok', to: 'ready', guard: 'valid' },
			fsm.TransitionSpec{ from: 'loading', event: 'ok', to: 'idle' },
			fsm.TransitionSpec{ from: '*', event: 'close', to: 'done' },
		]
	})!
	res := m.send('fetch', {})!
	assert res.to == 'loading' && res.action == 'start_req'
	assert m.available_events({ 'valid': true })! == ['close', 'ok']
	assert m.shortest_path('done')!.len == 1
}
```

## Semantics

- Exact `from == state()` transitions take precedence over wildcard `from == '*'` transitions. Within each tier, enabled guarded transitions outrank the unguarded fallback. If multiple guarded transitions match in the winning tier, `send`, `can`, and `available_events` return an error.
- `new_machine` enforces caps on states (256), transitions (1024), and history (1024). It validates unique states and `(from, event, guard)` keys, requires declared initial and final states and transition targets, and rejects outgoing transitions from final states. Identifiers must use valid UTF-8 and exclude controls and Unicode `White_Space`. `send`, `can`, and `available_events` cap guard maps at 128 entries.
- `available_events`, `reachable_states`, `dead_end_states`, and `shortest_path` expose static and runtime workflow structure for tests and agents. `send` and `reset` give each modified machine its own history so value copies stay isolated.
