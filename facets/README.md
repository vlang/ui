# `ui.facets`

Opt-in state and counts for a filter sidebar, as in shops, issue trackers and log viewers (`import ui.facets`). The model keeps which values are checked in each group, and `evaluate` returns the matching items and the number beside every value. It has no imports and no global state, and it draws nothing.

## Usage

```v
import ui.facets

labels := facets.GroupSpec{ key: 'label', mode: .conjunctive }
mut sidebar := facets.new_model([facets.GroupSpec{ key: 'status' }, labels])!
open := facets.FacetValue{ group: 'status', value: 'open' }
closed := facets.FacetValue{ group: 'status', value: 'closed' }
bug := facets.FacetValue{ group: 'label', value: 'bug' }
ui := facets.FacetValue{ group: 'label', value: 'ui' }
sidebar.toggle('status', 'open')!
sidebar.toggle('label', 'bug')!
result := sidebar.evaluate([[open, bug, ui], [open, bug], [closed, bug]])!
assert result.matched_indices == [0, 1]
assert result.groups[0].buckets.map('${it.value} ${it.count}') == ['open 2', 'closed 1']
assert result.groups[1].buckets.map('${it.value} ${it.count}') == ['bug 2', 'ui 1']
```

- **Matching**: an item has to pass every group with a selection. It passes a `.disjunctive` group (the default) with at least one of the selected values, and a `.conjunctive` group only with all of them.
- **Counts**: a bucket counts the items that have its value and pass all other groups. In a conjunctive group they have to pass that group too. So `closed 1` above is what checking `closed` as well would add, while `ui 1` is what would be left after checking `ui`. A pair that an item lists twice counts once.
- **Buckets**: a group has the values of all `items` and the selected ones. The rule is to keep a bucket iff `count > 0 || spec.include_zero || selected`, so a checked value without items can still be unchecked. `.count_desc` puts equal counts in the order of their values, and values compare by bytes. `limit` cuts the list after sorting and can cut off selected values too, which `selected` still returns.
- **Changes**: `select` and `deselect` return whether something changed, `toggle` whether the value is selected now, and `clear_group` and `clear_all` how many values they removed. A value can be selected before any item has it. `selected` sorts by bytes.
- **Limits**: 64 groups, 65536 items, and 1024 values per group (the selected ones included), of which 64 can be selected. Group keys and values have 1 to 128 bytes of UTF-8 without white space or control characters, so use an id such as `help-wanted` and draw its title yourself. Unknown groups are errors, in items too. Failed calls change nothing, and value copies are independent. On `FacetModel{}` and a model decoded from JSON, every call that can fail returns an error, while `is_initialized` returns `false` and `group_count` and `active_count` return 0.
