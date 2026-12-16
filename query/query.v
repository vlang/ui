// Module query provides deterministic semantic UI tree validation, pre-order
// selector queries, keyed structural diffing, and secret-redacted tree snapshots.
module query

pub const max_nodes = 4096
pub const max_depth = 64
pub const max_props = 64

// Node is a pure-data semantic UI tree node for queries, diffs, and agent snapshots.
pub struct Node {
pub:
	id       string
	role     string
	label    string
	value    string
	enabled  bool = true
	visible  bool = true
	focused  bool
	secure   bool
	props    map[string]string
	children []Node
}

// Selector filters nodes during find_all traversal. Empty string fields and none
// optionals are wildcards. By default hidden subtrees (!visible) are skipped.
pub struct Selector {
pub:
	id             string
	role           string
	label_contains string
	value          ?string
	enabled        ?bool
	visible        ?bool
	focused        ?bool
	prop_key       string
	prop_value     ?string
	ancestor_role  string
	include_hidden bool
}

// Match pairs an isolated deep copy of a matching Node with its root-to-node child index path.
pub struct Match {
pub:
	path []int
	node Node
}

// DiffKind classifies one structural or property change between two validated trees.
pub enum DiffKind {
	added
	removed
	moved
	changed
}

// DiffOp describes one deterministic change for a keyed node (non-empty id) between two trees.
// Raw values are never embedded in DiffOp so secure fields cannot leak through diff logs.
pub struct DiffOp {
pub:
	kind     DiffKind
	id       string
	role     string
	old_path []int
	new_path []int
	fields   []string
}

// DescribeOptions configures deterministic single-line-per-node snapshot output.
pub struct DescribeOptions {
pub:
	include_hidden bool
}

struct ValidateState {
mut:
	count int
	ids   map[string]bool
}

struct IndexedNode {
	path []int
	node Node
}

// validate_tree verifies bounds (max_nodes, max_depth, max_props), non-empty roles,
// unique non-empty ids, and well-formed UTF-8 without disallowed whitespace or controls.
pub fn validate_tree(root Node) ! {
	mut st := ValidateState{}
	validate_node(root, 0, mut st)!
}

// find_by_id validates root and returns the unique node with id (including hidden subtrees),
// failing closed if root is invalid or id is empty or absent.
pub fn find_by_id(root Node, id string) !Match {
	validate_tree(root)!
	if id == '' { return error('query: id must be non-empty') }
	mut path := []int{}
	return find_by_id_walk(root, id, mut path) or { error('query: node not found') }
}

// find_all validates root and returns all nodes matching sel in deterministic pre-order.
// Unless sel.include_hidden is true, invisible nodes and their descendants are skipped.
pub fn find_all(root Node, sel Selector) ![]Match {
	validate_tree(root)!
	if sel.prop_value != none && sel.prop_key == '' {
		return error('query: Selector.prop_value requires a non-empty prop_key')
	}
	mut out := []Match{}
	mut path := []int{}
	mut ancestors := []string{}
	find_all_walk(root, sel, mut path, mut ancestors, mut out)
	return out
}

// diff_trees validates before and after, then matches nodes by non-empty id so a
// path change can be recognized as a move. Removed nodes follow before pre-order.
// The other operations follow after pre-order, with moves preceding field changes.
pub fn diff_trees(before Node, after Node) ![]DiffOp {
	validate_tree(before)!
	validate_tree(after)!
	mut old_order := []string{}
	mut old_idx := map[string]IndexedNode{}
	mut path := []int{}
	index_keyed(before, mut path, mut old_order, mut old_idx)
	mut new_order := []string{}
	mut new_idx := map[string]IndexedNode{}
	index_keyed(after, mut path, mut new_order, mut new_idx)

	mut ops := []DiffOp{}
	for id in old_order {
		if id !in new_idx {
			e := old_idx[id]
			ops << DiffOp{ kind: .removed, id: id, role: e.node.role, old_path: e.path.clone() }
		}
	}
	for id in new_order {
		ae := new_idx[id]
		if id !in old_idx {
			ops << DiffOp{ kind: .added, id: id, role: ae.node.role, new_path: ae.path.clone() }
			continue
		}
		be := old_idx[id]
		if be.path != ae.path {
			ops << DiffOp{ kind: .moved, id: id, role: ae.node.role, old_path: be.path.clone(), new_path: ae.path.clone() }
		}
		changed := diff_node_fields(be.node, ae.node)
		if changed.len > 0 {
			ops << DiffOp{ kind: .changed, id: id, role: ae.node.role, old_path: be.path.clone(), new_path: ae.path.clone(), fields: changed }
		}
	}
	return ops
}

// describe_tree validates root and renders a deterministic single-line-per-node snapshot.
// Non-empty values on secure nodes are always redacted to "[REDACTED]".
pub fn describe_tree(root Node, opts DescribeOptions) !string {
	validate_tree(root)!
	mut lines := []string{}
	describe_walk(root, 0, opts, mut lines)
	return lines.join('\n')
}

fn validate_node(node Node, depth int, mut st ValidateState) ! {
	if depth >= max_depth { return error('query: tree depth exceeds ${max_depth} levels') }
	st.count++
	if st.count > max_nodes { return error('query: tree exceeds ${max_nodes} nodes') }
	if node.role == '' || !utf8_valid(node.role, false, false) {
		return error('query: node role must be non-empty valid UTF-8 without whitespace or controls')
	}
	if node.id != '' {
		if !utf8_valid(node.id, false, false) {
			return error('query: node id must be valid UTF-8 without whitespace or controls')
		}
		if node.id in st.ids { return error('query: duplicate node id') }
		st.ids[node.id] = true
	}
	if !utf8_valid(node.label, true, true) || !utf8_valid(node.value, true, true) {
		return error('query: node label and value must be valid UTF-8 without disallowed controls')
	}
	if node.props.len > max_props { return error('query: node exceeds ${max_props} props') }
	for k, v in node.props {
		if k == '' || !utf8_valid(k, false, false) || !utf8_valid(v, true, true) {
			return error('query: invalid prop key or value')
		}
	}
	for child in node.children { validate_node(child, depth + 1, mut st)! }
}

fn clone_node(node Node) Node {
	return Node{
		...node
		value:    if node.secure && node.value != '' { '[REDACTED]' } else { node.value }
		props:    node.props.clone()
		children: node.children.map(clone_node(it))
	}
}

fn find_by_id_walk(node Node, id string, mut path []int) ?Match {
	if node.id == id {
		return Match{ path: path.clone(), node: clone_node(node) }
	}
	for i, child in node.children {
		path << i
		if found := find_by_id_walk(child, id, mut path) {
			path.pop()
			return found
		}
		path.pop()
	}
	return none
}

fn find_all_walk(node Node, sel Selector, mut path []int, mut ancestors []string, mut out []Match) {
	if !sel.include_hidden && !node.visible { return }
	if node_matches(node, sel, ancestors) {
		out << Match{ path: path.clone(), node: clone_node(node) }
	}
	ancestors << node.role
	for i, child in node.children {
		path << i
		find_all_walk(child, sel, mut path, mut ancestors, mut out)
		path.pop()
	}
	ancestors.pop()
}

fn node_matches(node Node, sel Selector, ancestors []string) bool {
	if (sel.id != '' && node.id != sel.id) || (sel.role != '' && node.role != sel.role)
		|| (sel.label_contains != '' && !node.label.contains(sel.label_contains))
		|| (sel.ancestor_role != '' && sel.ancestor_role !in ancestors) {
		return false
	}
	if v := sel.value {
		if node.secure || node.value != v { return false }
	}
	if en := sel.enabled {
		if node.enabled != en { return false }
	}
	if vis := sel.visible {
		if node.visible != vis { return false }
	}
	if foc := sel.focused {
		if node.focused != foc { return false }
	}
	if sel.prop_key != '' {
		val := node.props[sel.prop_key] or { return false }
		if pv := sel.prop_value {
			if val != pv { return false }
		}
	}
	return true
}

fn index_keyed(node Node, mut path []int, mut order []string, mut idx map[string]IndexedNode) {
	if node.id != '' {
		order << node.id
		idx[node.id] = IndexedNode{ path: path.clone(), node: node }
	}
	for i, child in node.children {
		path << i
		index_keyed(child, mut path, mut order, mut idx)
		path.pop()
	}
}

fn diff_node_fields(a Node, b Node) []string {
	mut out := []string{}
	if a.role != b.role { out << 'role' }
	if a.label != b.label { out << 'label' }
	if a.value != b.value { out << 'value' }
	if a.enabled != b.enabled { out << 'enabled' }
	if a.visible != b.visible { out << 'visible' }
	if a.focused != b.focused { out << 'focused' }
	if a.secure != b.secure { out << 'secure' }
	mut keys := a.props.keys()
	for k, _ in b.props {
		if k !in a.props { keys << k }
	}
	keys.sort()
	for k in keys {
		// A missing prop and a present prop with an empty value have the same lookup value.
		if (k in a.props) != (k in b.props) || a.props[k] != b.props[k] {
			out << 'prop:${k}'
		}
	}
	return out
}

fn describe_walk(node Node, depth int, opts DescribeOptions, mut lines []string) {
	if !opts.include_hidden && !node.visible { return }
	mut parts := ['  '.repeat(depth) + escape_text(node.role)]
	if node.id != '' { parts << '#${escape_text(node.id)}' }
	if node.label != '' { parts << '"${escape_text(node.label)}"' }
	if node.value != '' {
		parts << 'value="${if node.secure { '[REDACTED]' } else { escape_text(node.value) }}"'
	}
	if !node.enabled { parts << '[disabled]' }
	if !node.visible { parts << '[hidden]' }
	if node.focused { parts << '[focused]' }
	if node.secure { parts << '[secure]' }
	mut pkeys := node.props.keys()
	pkeys.sort()
	for k in pkeys { parts << '${escape_text(k)}="${escape_text(node.props[k])}"' }
	lines << parts.join(' ')
	for child in node.children { describe_walk(child, depth + 1, opts, mut lines) }
}

fn escape_text(s string) string {
	mut out := []u8{cap: s.len}
	for i := 0; i < s.len; i++ {
		c := s[i]
		if c == 0xe2 && i + 2 < s.len && s[i + 1] == 0x80 && s[i + 2] in [u8(0xa8), 0xa9] {
			out << if s[i + 2] == 0xa8 { '\\u2028'.bytes() } else { '\\u2029'.bytes() }
			i += 2
			continue
		}
		esc := match c {
			`\\` { u8(`\\`) }
			`"` { u8(`"`) }
			`\n` { u8(`n`) }
			`\r` { u8(`r`) }
			`\t` { u8(`t`) }
			else { u8(0) }
		}
		if esc != 0 { out << [u8(`\\`), esc] } else { out << c }
	}
	return out.bytestr()
}

fn utf8_valid(s string, allow_space bool, allow_multiline bool) bool {
	mut i := 0
	for i < s.len {
		c := s[i]
		is_ml := allow_multiline && (c == `\t` || c == `\n` || c == `\r`)
		if (!is_ml && c < 0x20) || c == 0x7f || (!allow_space && c == ` `) {
			return false
		}
		if c == 0xc2 && i + 1 < s.len && s[i + 1] >= 0x80 && s[i + 1] <= 0x9f {
			return false
		}
		n := if c < 0x80 { 0 } else { utf8_char_len(c) - 1 }
		b := if n > 0 && i + 1 < s.len { s[i + 1] } else { u8(0x80) }
		if (c >= 0x80 && c < 0xc2) || c > 0xf4 || i + n >= s.len || (c == 0xe0 && b < 0xa0)
			|| (c == 0xed && b > 0x9f) || (c == 0xf0 && b < 0x90) || (c == 0xf4 && b > 0x8f)
			|| (n > 0 && s[i + 1..i + n + 1].bytes().any(it & 0xc0 != 0x80)) {
			return false
		}
		if !allow_space && ((n == 1 && c == 0xc2 && b == 0xa0)
			|| (n == 2 && is_unicode_ws3(c, b, s[i + 2]))) {
			return false
		}
		i += n + 1
	}
	return true
}

fn is_unicode_ws3(c u8, b u8, b2 u8) bool {
	return (c == 0xe1 && b == 0x9a && b2 == 0x80) || (c == 0xe2 && b == 0x81 && b2 == 0x9f)
		|| (c == 0xe3 && b == 0x80 && b2 == 0x80)
		|| (c == 0xe2 && b == 0x80 && ((b2 >= 0x80 && b2 <= 0x8a) || b2 in [u8(0xa8), 0xa9, 0xaf]))
}
