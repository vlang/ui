# `ui.a11y`

Opt-in pure-V ARIA accessibility tree model, relation-graph derivation, and deterministic WCAG/ARIA tree auditor (`import ui.a11y`), with zero imports and zero global mutable state.

## Usage

```v
import ui.a11y

tree := a11y.Node{
	id:       'root'
	role:     'main'
	children: [
		a11y.Node{ id: 'title', role: 'heading', name: 'Settings', heading_level: 1 },
		a11y.Node{ id: 'save', role: 'button', name: 'Save', focusable: true },
	]
}
assert a11y.audit_tree(tree)!.len == 0
rels := a11y.derive_relations(tree)!
assert rels.len == 2
```

## Semantics

- **Validation**: `validate_tree` enforces `max_nodes` (4096), `max_depth` (64), lowercase ASCII letter/hyphen roles (`1..64` bytes), valid UTF-8 identifiers without Unicode `White_Space` or C0/DEL/C1 controls, single-line UTF-8 `name` (rejecting ASCII and Unicode `U+2028`/`U+2029` line breaks), multiline UTF-8 `description`, and `heading_level` in `0..6`.
- **Relation Graph**: `derive_relations` walks visible nodes and emits deduplicated `owns` (parent to child), unambiguous visible explicit `labelled_by`/`described_by`/`controls`/`flow_to` edges (omitting self-edges and missing, hidden, or duplicate-ID targets), and inferred `labelled_by` edges from unnamed interactive controls to their nearest labelled container ancestor (`dialog`/`form`/`group`/`region`/`window`; an intermediate labelled container with no `id` or a duplicate `id` shields outer containers without emitting an ambiguous target). Inferred edges are graph hints only and do not satisfy `missing_name` in `audit_tree`.
- **Automated Audit**: `audit_tree` enforces 8 deterministic project accessibility rules that are deliberately stricter than raw W3C accname: `duplicate_id` and `hidden_focusable` across all subtrees, plus visible-node checks for `self_relation`, `dangling_relation` (missing, hidden, or duplicate-ID targets), `missing_name` across the 18 supported interactive widget roles (`button`, `checkbox`, `combobox`, `link`, `listbox`, `menuitem`, `menuitemcheckbox`, `menuitemradio`, `option`, `radio`, `searchbox`, `slider`, `spinbutton`, `switch`, `tab`, `textbox`, `tree`, `treeitem`; container/range roles like `grid`, `progressbar`, `scrollbar`, `table`, and `toolbar` stay outside this check), `invalid_heading_level`, `heading_skip`, and `multiple_main`.
