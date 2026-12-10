# query

`ui.query` provides deterministic semantic UI tree validation, pre-order selector queries, keyed structural diffing, and secret-redacted single-line-per-node snapshots for UI tests and automated inspection. It is opt-in, has zero imports, and keeps no global mutable state.

## Example

```v
import ui.query

fn main() {
	tree := query.Node{
		id:       'root'
		role:     'window'
		children: [query.Node{
			id:       'login'
			role:     'dialog'
			children: [
				query.Node{ id: 'pwd', role: 'text_field', label: 'Password', value: 's3cr3t', secure: true },
				query.Node{ id: 'go', role: 'button', label: 'Sign in', focused: true },
			]
		}]
	}
	hits := query.find_all(tree, query.Selector{ role: 'button', ancestor_role: 'dialog' })!
	assert hits.len == 1 && hits[0].node.id == 'go' && hits[0].path == [0, 1]
	snap := query.describe_tree(tree, query.DescribeOptions{})!
	assert snap.contains('value="[REDACTED]"') && !snap.contains('s3cr3t')
}
```

## Semantics

- **Validation bounds:** `validate_tree` enforces `max_nodes` (4096), `max_depth` (64 levels, depth `0..63`), `max_props` (64 per node), non-empty `role`, unique non-empty `id`s, valid UTF-8 without ASCII or Unicode `White_Space` or C0/DEL/C1 controls in `id`/`role`/`prop_key`, and valid UTF-8 without disallowed controls in `label`/`value`/`prop_value` (allowing `\t`, `\n`, `\r`).
- **Selector queries and isolation:** `find_by_id` searches the full validated tree and returns an error if `id` is empty or absent. `find_all` walks in pre-order, skipping invisible subtrees (`!visible`) unless `include_hidden: true`, and refuses `Selector.value` matching against `secure: true` nodes so secrets cannot be probed through queries. Both return deep-cloned `Node` copies with non-empty `secure` values redacted to `[REDACTED]`.
- **Keyed structural diff:** `diff_trees(before, after)` tracks every node with a non-empty `id`. It emits `.removed` in `before` pre-order, then visits each node in `after` pre-order to emit `.added` for a new ID or the applicable `.moved` and `.changed` operations for an existing ID, in that order. A move records a path change. A change lists field names, with sorted `prop:<key>` entries for changed properties.
- **Redacted snapshots:** `describe_tree` emits one escaped line per node (escaping `\`, `"`, `\n`, `\r`, `\t`, `U+2028`, and `U+2029` across roles, ids, labels, values, and sorted props), always replacing non-empty `Node.value` on `secure: true` nodes with `[REDACTED]` (labels and props print escaped).
