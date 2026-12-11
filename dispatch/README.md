# `ui.dispatch`

Opt-in event routing for a tree of nodes (`import ui.dispatch`): an event goes down from the root to its target (capture), runs the target's listeners and goes back up (bubble). It has no imports and no global state, and nothing in `ui` calls it: the application adds its nodes, finds the target and acts on the report.

## Usage

```v
import ui.dispatch

mut r := dispatch.new_router()
r.add_node('window', '')!
r.add_node('row', 'window')!
pick := r.add_listener('row', 'click', dispatch.ListenerOptions{})!
r.add_listener('window', 'click', dispatch.ListenerOptions{})!
click := dispatch.Event{ event_type: 'click', target: 'row' }
report := r.dispatch(click, fn (_ dispatch.Step) dispatch.HandlerOutcome {
	return dispatch.HandlerOutcome{ control: .stop_propagation, prevent_default: true }
})!
println(report.trace.len) // 1: the listener on window did not run.
println(report.stopped_by == pick && report.default_prevented) // true
```

- **Order**: listeners with `capture` run on the way down, the others on the way back up, which an event with `bubbles: false` skips. At the target both kinds run. Listeners of one node run in the order they were added. This differs from the current DOM standard, where the target's capture listeners run first: `stopPropagation()` in one of them still lets the target's remaining capture listeners finish and skips its non-capture listeners, and `stopImmediatePropagation()` stops the remaining capture listeners too.
- **Answers**: `.stop_propagation` still runs the other listeners of that node in that phase, and `.stop_immediate` runs nothing more. `prevent_default` is ignored, and marked so in the trace, if the listener is `passive` or the event has `cancelable: false`. A `once` listener is removed when `dispatch` ends, but only if it ran. Inside `invoke`, calling `add_node`, `remove_node`, `add_listener`, `remove_listener` or `dispatch` on the same router returns an error and leaves the router unchanged, while the calls that only read it work. If the application assigns a different router to the variable inside `invoke`, the running `dispatch` still makes its remaining calls and leaves the replacement untouched.
- **Limits**: 1024 nodes, 2048 listeners, 128 nodes from a root to a node, 128 bytes in an id or event type and 1024 in a payload. Ids and event types are non-empty UTF-8 without white space or control characters. A payload is UTF-8 and may have tabs and line breaks but no other control characters.
- **Safety**: failed calls leave the router as it was, also when `invoke` returns a `Control` without a name. If `invoke` is nil, such as a missing entry of a map of functions, `dispatch` returns an error and changes nothing. Value copies are independent, but one made inside `invoke` keeps refusing those five calls after `dispatch` has returned, so make copies before or after. On `Router{}` and a router decoded from JSON, `add_node`, `remove_node`, `add_listener`, `remove_listener`, `path_to` and `dispatch` return errors, while `node_count` and `listener_count` return `0`, `has_node` returns `false` and `listeners_for` returns an empty array.
