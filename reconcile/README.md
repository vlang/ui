# `ui.reconcile`

Opt-in planner for lists of keyed siblings (`import ui.reconcile`). It has no imports and no global state. Given the keys of a list before and after a change, it returns the removals, moves and insertions that lead from one to the other, with as few moves as possible. It works on keys only: the application or container carries out the steps.

## Usage

```v
import ui.reconcile

old_keys := ['a', 'b', 'c', 'd']
new_keys := ['d', 'a', 'x', 'c']
plan := reconcile.plan(old_keys, new_keys)!
for op in plan.ops {
	println('${op.kind} ${op.key} ${op.before_key}') // remove b, insert x c, move d a
}
assert plan.kept_keys == ['a', 'c']
result := reconcile.apply_plan(old_keys, plan)!
assert result == new_keys
```

## Semantics

- **Order**: carry out `ops` as listed. A key has at most one op. Removals come first, from the last old index to the first, so `from_index` is also the current index of each removal. Moves and insertions follow, from the last new index to the first.
- **Position**: put a moved or inserted key in front of `before_key`, or at the end if that is `''`. That key is in the list by then and no later op touches it. For a move, `from_index` is the index in the old list, not the current one.
- **Moves**: a key in both lists is kept or moved, never removed and inserted again. The kept keys are a longest increasing subsequence of old indexes, so no plan of single-key moves has fewer. If several are equally long, the same lists still always give the same plan.
- **Checking**: `apply_plan` returns the new list and leaves its arguments alone. The plan can come from anywhere: it must keep the rules under Order and Position, so a second op for a key, ops out of order and a `before_key` that is missing or touched by a later op are errors. So are unknown kinds, invalid keys, wrong indexes and lists over the limits. The moves do not have to be the fewest possible. The counts, `kept_keys` and `unchanged` are not read, so `Plan{}` returns a copy of the list.
- **Limits**: a list has at most 4096 keys, without duplicates. A key is UTF-8 of 1 to 128 bytes without white space or control characters, which is stricter than `Element.key`. Errors do not repeat keys.
