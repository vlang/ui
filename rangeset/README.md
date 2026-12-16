# rangeset

Opt-in bounded canonical half-open interval sets (`[start, end)`) of `i64`. Use `import ui.rangeset`.

- Coordinates: `min_coord` = -1,000,000,000,000 through `max_coord` = 1,000,000,000,000 inclusive. A span is valid iff `min_coord <= start < end <= max_coord`. `Options.max_spans`: 1 through 16,384 inclusive (default 4,096).
- Spans stay sorted, non-empty, disjoint and non-adjacent: `[a, b)` plus `[b, c)` becomes `[a, c)`.
- A zero or `x.json2`-decoded `RangeSet` is uninitialized (all fields `@[skip]`): `span_count()` and `total_length()` are 0, `is_empty()` is true, `spans()` is empty, and every other call fails with `rangeset: not initialized`. Use `new` or `from_spans`. `max_spans` caps the merged canonical span count, not the length of the slice given to `from_spans`. Errors are fixed ASCII strings that never echo input, such as `rangeset: invalid span`, `rangeset: too many spans` and `rangeset: empty` from `bounds`.
- `contains(point)` accepts `min_coord` through `max_coord` inclusive; `max_coord` is never covered, so it is false. Failed `add`/`remove` leave the set unchanged. A `remove` that splits a span fails with `rangeset: too many spans`, leaving the set unchanged, when the result would exceed `max_spans`.
- `union`, `intersect`, `subtract`, `complement`, `clamp`, `shift` return new sets with the receiver's `max_spans`. `union`, `intersect` and `subtract` need both sets initialized; `complement`, `clamp` and `shift` need the receiver initialized. Any of them fails when its result would exceed the receiver's `max_spans`. `shift` fails if a span would leave the window (an empty set accepts any delta).
- `mut b := a` shares slice storage until one copy is edited. Every mutator builds a fresh span list and assigns it only after all checks pass, so editing either value leaves the other unchanged. Cost: lookups O(log n); `add`, `remove`, `shift`, `spans` O(n); algebra O(n + m); `from_spans` O(n log n).

```v
module main

import ui.rangeset

fn main() {
	mut a := rangeset.new(rangeset.Options{}) or { panic('new failed') }
	a.add(0, 5) or { panic('add failed') }
	a.add(5, 9) or { panic('add failed') }
	mut b := a
	b.remove(2, 3) or { panic('remove failed') }
	hit := a.contains(2) or { panic('contains failed') }
	if a.span_count() != 1 || a.total_length() != 9 || b.span_count() != 2 || !hit {
		panic('rangeset check failed')
	}
}
```
