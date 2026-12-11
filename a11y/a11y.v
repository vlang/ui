// Module a11y provides a bounded ARIA-style accessibility tree model, relation-graph
// derivation (owns, labelled_by, described_by, controls, flow_to), and deterministic
// WCAG/ARIA tree auditing, with zero imports and zero global mutable state.
module a11y

pub const max_nodes = 4096
pub const max_depth = 64

const interactive_roles = ['button', 'checkbox', 'combobox', 'link', 'listbox', 'menuitem',
	'menuitemcheckbox', 'menuitemradio', 'option', 'radio', 'searchbox', 'slider', 'spinbutton',
	'switch', 'tab', 'textbox', 'tree', 'treeitem']!
const labelling_containers = ['dialog', 'form', 'group', 'region', 'window']!

// LiveRegion describes ARIA live-region announcement politeness.
pub enum LiveRegion {
	off
	polite
	assertive
}

// RelationKind identifies a directed accessibility edge between two nodes.
pub enum RelationKind {
	owns
	labelled_by
	described_by
	controls
	flow_to
}

// Relation represents one deduplicated directed edge from source_id to target_id.
pub struct Relation {
pub:
	source_id string
	target_id string
	kind      RelationKind
}

// Node represents a semantic accessibility node in a tree.
pub struct Node {
pub:
	id            string
	role          string
	name          string
	description   string
	heading_level int
	focusable     bool
	disabled      bool
	hidden        bool
	live          LiveRegion
	labelled_by   []string
	described_by  []string
	controls      []string
	flow_to       []string
	children      []Node
}

// Severity classifies an audit finding.
pub enum Severity {
	error
	warning
}

// Rule names the accessibility invariant violated by a Finding.
pub enum Rule {
	duplicate_id
	self_relation
	dangling_relation
	missing_name
	hidden_focusable
	invalid_heading_level
	heading_skip
	multiple_main
}

// Finding reports one concrete accessibility violation discovered by audit_tree.
pub struct Finding {
pub:
	rule     Rule
	severity Severity
	node_id  string
	message  string
}

struct NodeIndex {
mut:
	by_id  map[string]Node
	hidden map[string]bool
	dups   map[string]bool
}

struct ValidateState {
mut:
	count int
}

struct AuditState {
mut:
	seen_dup     map[string]bool
	last_heading int
	main_count   int
	findings     []Finding
}

// validate_tree checks tree depth (<= max_depth), total node count (<= max_nodes), valid
// lowercase ASCII roles, valid UTF-8/non-whitespace IDs and relation targets, valid UTF-8
// name/description text, and heading_level in 0..6.
pub fn validate_tree(root Node) ! {
	mut st := ValidateState{}
	validate_node(root, 0, mut st)!
}

// derive_relations returns the deduplicated visible accessibility relation graph for root:
// parent->child owns edges, unambiguous visible explicit ARIA relation edges, and inferred
// labelled_by edges from unnamed interactive controls to their nearest labelled container ancestor
// (an intermediate labelled container with no id or a duplicate id shields outer containers).
pub fn derive_relations(root Node) ![]Relation {
	validate_tree(root)!
	mut idx := NodeIndex{}
	index_nodes(root, false, mut idx)
	mut out := []Relation{}
	mut seen := map[string]bool{}
	collect_relations(root, '', '', idx, mut out, mut seen)
	return out
}

// audit_tree validates root and checks 8 deterministic project accessibility rules (deliberately
// stricter than raw W3C accname): duplicate_id and hidden_focusable across all subtrees, plus
// self_relation, dangling_relation (missing, hidden, or ambiguous duplicate targets), missing_name
// across the 18 supported interactive widget roles, invalid_heading_level, heading_skip, and
// multiple_main on visible nodes.
pub fn audit_tree(root Node) ![]Finding {
	validate_tree(root)!
	mut idx := NodeIndex{}
	index_nodes(root, false, mut idx)
	mut st := AuditState{}
	audit_walk(root, false, idx, mut st)
	return st.findings
}

fn validate_node(node Node, depth int, mut st ValidateState) ! {
	if depth > max_depth {
		return error('a11y: tree exceeds maximum depth of ${max_depth}')
	}
	st.count++
	if st.count > max_nodes {
		return error('a11y: tree exceeds maximum of ${max_nodes} nodes')
	}
	if !is_valid_role(node.role) {
		return error('a11y: role must be 1..64 lowercase ASCII letters or internal hyphens')
	}
	if node.id != '' && !utf8_valid(node.id, false, false) {
		return error('a11y: node id must be valid UTF-8 without whitespace or controls')
	}
	if !utf8_valid(node.name, true, false) || !utf8_valid(node.description, true, true) {
		return error('a11y: name/description must be valid UTF-8 without disallowed controls')
	}
	if node.heading_level < 0 || node.heading_level > 6 {
		return error('a11y: heading_level must be in 0..6')
	}
	// Each relation list is checked in place: a temporary [labelled_by, described_by, ...]
	// literal aliases the caller's arrays, and -ownership builds free them when it drops.
	if !valid_targets(node.labelled_by) || !valid_targets(node.described_by)
		|| !valid_targets(node.controls) || !valid_targets(node.flow_to) {
		return error('a11y: relation target id must be non-empty valid UTF-8 without whitespace or controls')
	}
	for child in node.children {
		validate_node(child, depth + 1, mut st)!
	}
}

fn valid_targets(targets []string) bool {
	for tid in targets {
		if tid == '' || !utf8_valid(tid, false, false) {
			return false
		}
	}
	return true
}

fn index_nodes(node Node, parent_hidden bool, mut idx NodeIndex) {
	is_hidden := parent_hidden || node.hidden
	if node.id != '' {
		if node.id in idx.by_id {
			idx.dups[node.id] = true
		} else {
			idx.by_id[node.id] = node
			idx.hidden[node.id] = is_hidden
		}
	}
	for child in node.children {
		index_nodes(child, is_hidden, mut idx)
	}
}

fn collect_relations(node Node, parent_id string, label_ancestor_id string, idx NodeIndex, mut out []Relation, mut seen map[string]bool) {
	if node.hidden {
		return
	}
	if parent_id != '' && node.id != '' {
		add_relation(mut out, mut seen, parent_id, node.id, .owns)
	}
	if node.id != '' {
		emit_explicit(mut out, mut seen, node.id, node.labelled_by, .labelled_by, idx)
		emit_explicit(mut out, mut seen, node.id, node.described_by, .described_by, idx)
		emit_explicit(mut out, mut seen, node.id, node.controls, .controls, idx)
		emit_explicit(mut out, mut seen, node.id, node.flow_to, .flow_to, idx)
		if label_ancestor_id != '' && node.role in interactive_roles
			&& !has_visible_text(node.name) && node.labelled_by.len == 0 {
			add_relation(mut out, mut seen, node.id, label_ancestor_id, .labelled_by)
		}
	}
	next_label := if node.role in labelling_containers && has_visible_text(node.name) {
		if node.id in idx.dups { '' } else { node.id }
	} else {
		label_ancestor_id
	}
	for child in node.children {
		collect_relations(child, node.id, next_label, idx, mut out, mut seen)
	}
}

fn emit_explicit(mut out []Relation, mut seen map[string]bool, src string, targets []string, kind RelationKind, idx NodeIndex) {
	for tid in targets {
		if tid in idx.by_id && tid !in idx.dups && !idx.hidden[tid] {
			add_relation(mut out, mut seen, src, tid, kind)
		}
	}
}

fn add_relation(mut out []Relation, mut seen map[string]bool, src string, dst string, kind RelationKind) {
	if src == '' || dst == '' || src == dst {
		return
	}
	key := '${src}\x00${int(kind)}\x00${dst}'
	if key in seen {
		return
	}
	seen[key] = true
	out << Relation{ source_id: src, target_id: dst, kind: kind }
}

fn audit_walk(node Node, parent_hidden bool, idx NodeIndex, mut st AuditState) {
	is_hidden := parent_hidden || node.hidden
	if node.id != '' && node.id in idx.dups && node.id !in st.seen_dup {
		st.seen_dup[node.id] = true
		st.findings << Finding{.duplicate_id, .error, node.id, 'duplicate node id in accessibility tree'}
	}
	if is_hidden {
		if node.focusable && !node.disabled {
			st.findings << Finding{.hidden_focusable, .error, node.id, 'focusable control is inside a hidden subtree'}
		}
		for child in node.children {
			audit_walk(child, true, idx, mut st)
		}
		return
	}
	// Per-field calls keep the labelled_by/described_by/controls/flow_to finding order without
	// a temporary array literal whose -ownership drop would free the node's own lists.
	audit_targets(node.id, node.labelled_by, idx, mut st)
	audit_targets(node.id, node.described_by, idx, mut st)
	audit_targets(node.id, node.controls, idx, mut st)
	audit_targets(node.id, node.flow_to, idx, mut st)
	if node.role in interactive_roles && !has_accessible_name(node, idx) {
		st.findings << Finding{.missing_name, .error, node.id, 'interactive control has no accessible name or valid labelled_by target'}
	}
	if node.role == 'heading' {
		if node.heading_level == 0 {
			st.findings << Finding{.invalid_heading_level, .error, node.id, 'heading role requires heading_level in 1..6'}
		} else {
			if st.last_heading > 0 && node.heading_level > st.last_heading + 1 {
				st.findings << Finding{.heading_skip, .warning, node.id, 'heading level skips one or more levels'}
			}
			st.last_heading = node.heading_level
		}
	}
	if node.role == 'main' {
		st.main_count++
		if st.main_count > 1 {
			st.findings << Finding{.multiple_main, .warning, node.id, 'more than one visible main landmark in tree'}
		}
	}
	for child in node.children {
		audit_walk(child, false, idx, mut st)
	}
}

fn audit_targets(node_id string, targets []string, idx NodeIndex, mut st AuditState) {
	for tid in targets {
		if node_id != '' && tid == node_id {
			st.findings << Finding{.self_relation, .error, node_id, 'accessibility relation references its own node id'}
		} else if tid !in idx.by_id || tid in idx.dups || idx.hidden[tid] {
			st.findings << Finding{.dangling_relation, .error, node_id, 'accessibility relation target is missing, hidden, or ambiguous'}
		}
	}
}

fn has_accessible_name(node Node, idx NodeIndex) bool {
	if has_visible_text(node.name) {
		return true
	}
	for tid in node.labelled_by {
		if tid == node.id || tid in idx.dups { continue }
		if target := idx.by_id[tid] {
			if !idx.hidden[tid] && has_visible_text(target.name) {
				return true
			}
		}
	}
	return false
}

fn is_valid_role(role string) bool {
	if role == '' || role.len > 64 {
		return false
	}
	for c in role {
		if !((c >= `a` && c <= `z`) || c == `-`) {
			return false
		}
	}
	return role[0] != `-` && role[role.len - 1] != `-`
}

fn has_visible_text(s string) bool {
	mut i := 0
	for i < s.len {
		c := s[i]
		n := if c < 0x80 { 0 } else { utf8_char_len(c) - 1 }
		is_ws := c <= 0x20
			|| (n == 1 && i + 1 < s.len && c == 0xc2 && (s[i + 1] == 0x85 || s[i + 1] == 0xa0))
			|| (n == 2 && i + 2 < s.len && is_unicode_ws3(c, s[i + 1], s[i + 2]))
		if !is_ws { return true }
		i += n + 1
	}
	return false
}

fn utf8_valid(s string, allow_space bool, allow_multiline bool) bool {
	mut i := 0
	for i < s.len {
		c := s[i]
		is_ml := allow_multiline && (c == `\t` || c == `\n` || c == `\r`)
		if (!is_ml && c < 0x20) || c == 0x7f || (!allow_space && c == ` `) { return false }
		if c == 0xc2 && i + 1 < s.len && s[i + 1] >= 0x80 && s[i + 1] <= 0x9f { return false }
		n := if c < 0x80 { 0 } else { utf8_char_len(c) - 1 }
		b := if n > 0 && i + 1 < s.len { s[i + 1] } else { u8(0x80) }
		if (c >= 0x80 && c < 0xc2) || c > 0xf4 || i + n >= s.len || (c == 0xe0 && b < 0xa0)
			|| (c == 0xed && b > 0x9f) || (c == 0xf0 && b < 0x90) || (c == 0xf4 && b > 0x8f)
			|| (n > 0 && s[i + 1..i + n + 1].bytes().any(it & 0xc0 != 0x80)) {
			return false
		}
		if !allow_multiline && n == 2 && c == 0xe2 && b == 0x80
			&& (s[i + 2] == 0xa8 || s[i + 2] == 0xa9) {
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
