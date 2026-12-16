module main

import a11y

fn test_derive_relations_owns_explicit_and_inferred_label_ancestor() {
	tree := a11y.Node{
		id:       'dlg'
		role:     'dialog'
		name:     'Account Settings'
		children: [
			a11y.Node{ id: 'lbl_email', role: 'label', name: 'Email' },
			a11y.Node{ id: 'help_email', role: 'note', name: 'Used for alerts' },
			a11y.Node{
				id:           'input_email'
				role:         'textbox'
				focusable:    true
				labelled_by:  ['lbl_email', 'lbl_email', 'input_email']
				described_by: ['help_email']
				controls:     ['panel_preview']
				flow_to:      ['btn_save']
			},
			a11y.Node{ id: 'panel_preview', role: 'region', name: 'Preview' },
			// Unnamed interactive control without explicit labelled_by inherits dialog as inferred labelled_by.
			a11y.Node{ id: 'search_box', role: 'searchbox', focusable: true },
			// Named interactive control does not get inferred ancestor labelled_by.
			a11y.Node{ id: 'btn_save', role: 'button', name: 'Save', focusable: true },
			// Hidden subtree and hidden targets are excluded from relation graph.
			a11y.Node{
				id:       'secret_group'
				role:     'group'
				hidden:   true
				children: [
					a11y.Node{ id: 'hidden_btn', role: 'button', name: 'Ghost' },
				]
			},
		]
	}
	rels := a11y.derive_relations(tree)!
	// Expected deduplicated edges: 6 owns + 1 labelled_by(explicit) + 1 described_by + 1 controls + 1 flow_to + 1 labelled_by(inferred).
	assert a11y.Relation{ source_id: 'dlg', target_id: 'input_email', kind: .owns } in rels
	assert a11y.Relation{ source_id: 'input_email', target_id: 'lbl_email', kind: .labelled_by } in rels
	assert a11y.Relation{ source_id: 'input_email', target_id: 'help_email', kind: .described_by } in rels
	assert a11y.Relation{ source_id: 'input_email', target_id: 'panel_preview', kind: .controls } in rels
	assert a11y.Relation{ source_id: 'input_email', target_id: 'btn_save', kind: .flow_to } in rels
	assert a11y.Relation{ source_id: 'search_box', target_id: 'dlg', kind: .labelled_by } in rels
	// No duplicate labelled_by, no inferred label on btn_save, no hidden edges.
	assert rels.filter(it.source_id == 'input_email' && it.kind == .labelled_by).len == 1
	assert a11y.Relation{ source_id: 'btn_save', target_id: 'dlg', kind: .labelled_by } !in rels
	assert rels.filter(it.target_id == 'secret_group' || it.target_id == 'hidden_btn').len == 0

	// Nearest labelled container wins over outer labelled container; hidden/missing explicit targets are omitted.
	nested := a11y.Node{
		id:       'outer_dlg'
		role:     'dialog'
		name:     'Outer'
		children: [
			a11y.Node{
				id:       'inner_grp'
				role:     'group'
				name:     'Inner'
				children: [
					a11y.Node{ id: 'q', role: 'menuitemcheckbox' },
				]
			},
			a11y.Node{
				role:     'group'
				name:     'Unaddressed Inner'
				children: [
					a11y.Node{ id: 'shielded', role: 'button' },
				]
			},
			a11y.Node{
				id:           'ref_bad'
				role:         'button'
				name:         'B'
				labelled_by:  [
					'hid_t',
					'gone_t',
				]
				described_by: [
					'hid_t',
					'gone_t',
				]
				controls:     [
					'hid_t',
					'gone_t',
				]
				flow_to:      [
					'hid_t',
					'gone_t',
				]
			},
			a11y.Node{ id: 'hid_t', role: 'region', hidden: true },
		]
	}
	nrels := a11y.derive_relations(nested)!
	assert a11y.Relation{ source_id: 'q', target_id: 'inner_grp', kind: .labelled_by } in nrels
	assert a11y.Relation{ source_id: 'q', target_id: 'outer_dlg', kind: .labelled_by } !in nrels
	// Unnamed-id inner labelled group shields outer_dlg instead of mislinking shielded -> outer_dlg.
	assert a11y.Relation{ source_id: 'shielded', target_id: 'outer_dlg', kind: .labelled_by } !in nrels
	assert nrels.filter(it.source_id == 'ref_bad').len == 0

	// Unnamed tree inside a named group gets inferred labelled_by; duplicate container ID shields
	// outer containers and emits neither inferred nor explicit ambiguous labelled_by edges.
	tree_grp := a11y.Node{
		id:       'files_grp'
		role:     'group'
		name:     'Files'
		children: [
			a11y.Node{
				id:        'file_tree'
				role:      'tree'
				focusable: true
				children:  [a11y.Node{ id: 'doc_item', role: 'treeitem', name: 'Documents' }]
			},
			a11y.Node{
				id:       'dup_g'
				role:     'group'
				name:     'Ambiguous'
				children: [
					a11y.Node{ id: 'dup_g', role: 'label', name: 'Unrelated', hidden: true },
					a11y.Node{ id: 'dup_child', role: 'button' },
					a11y.Node{ id: 'dup_ref', role: 'button', labelled_by: ['dup_g'] },
				]
			},
		]
	}
	tg_rels := a11y.derive_relations(tree_grp)!
	assert a11y.Relation{ source_id: 'file_tree', target_id: 'files_grp', kind: .labelled_by } in tg_rels
	assert tg_rels.filter(it.source_id == 'dup_child' && it.kind == .labelled_by).len == 0
	assert tg_rels.filter(it.source_id == 'dup_ref' && it.kind == .labelled_by).len == 0
	tg_rules := a11y.audit_tree(tree_grp)!.map(it.rule)
	assert a11y.Rule.missing_name in tg_rules && a11y.Rule.dangling_relation in tg_rules
}

fn test_audit_tree_clean_and_all_eight_rules() {
	clean := a11y.Node{
		id:       'app'
		role:     'main'
		children: [
			a11y.Node{ id: 'h1', role: 'heading', name: 'Home', heading_level: 1 },
			a11y.Node{ id: 'h2', role: 'heading', name: 'Profile', heading_level: 2 },
			a11y.Node{ id: 'lbl', role: 'label', name: 'Username' },
			a11y.Node{
				id:          'user_input'
				role:        'textbox'
				focusable:   true
				labelled_by: ['lbl']
			},
			a11y.Node{
				id:       'hidden_pane'
				role:     'region'
				hidden:   true
				children: [
					// Disabled focusable control in hidden subtree is not flagged.
					a11y.Node{ id: 'dis_btn', role: 'button', name: 'Off', focusable: true, disabled: true },
				]
			},
		]
	}
	assert a11y.audit_tree(clean)!.len == 0

	// Trigger all 8 rules deterministically in one tree.
	flawed := a11y.Node{
		id:       'root'
		role:     'main'
		children: [
			a11y.Node{ id: 'dup', role: 'heading', name: 'Top', heading_level: 1 },
			a11y.Node{ id: 'dup', role: 'heading', name: 'Skipped', heading_level: 3 },
			a11y.Node{ id: 'bad_h', role: 'heading', name: 'NoLevel', heading_level: 0 },
			a11y.Node{
				id:           'self_ctrl'
				role:         'button'
				name:         'Loop'
				focusable:    true
				labelled_by:  ['self_ctrl']
				described_by: ['missing_id']
			},
			a11y.Node{ id: 'unnamed_btn', role: 'button', focusable: true },
			a11y.Node{
				id:          'hidden_lbl_btn'
				role:        'button'
				focusable:   true
				labelled_by: ['hid_lbl']
			},
			a11y.Node{
				id:       'hid_wrap'
				role:     'group'
				hidden:   true
				children: [
					a11y.Node{ id: 'hid_lbl', role: 'label', name: 'Hidden Label' },
					a11y.Node{ id: 'hid_focus', role: 'button', name: 'Trap', focusable: true },
				]
			},
			a11y.Node{ id: 'second_main', role: 'main' },
		]
	}
	findings := a11y.audit_tree(flawed)!
	mut rules := map[a11y.Rule]int{}
	for f in findings {
		rules[f.rule]++
	}
	assert rules[.duplicate_id] == 1
	assert rules[.self_relation] == 1
	assert rules[.dangling_relation] == 2
	assert rules[.missing_name] == 2
	assert rules[.hidden_focusable] == 1
	assert rules[.invalid_heading_level] == 1
	assert rules[.heading_skip] == 1
	assert rules[.multiple_main] == 1

	// Supported interactive widget roles (including menuitemcheckbox, menuitemradio, option, tree, treeitem) require names.
	for role in ['menuitemcheckbox', 'menuitemradio', 'option', 'tree', 'treeitem'] {
		rf := a11y.audit_tree(a11y.Node{ id: 'w', role: role, focusable: true })!
		assert rf.len == 1 && rf[0].rule == .missing_name
	}
	// Whitespace-only Unicode name is treated as missing_name.
	ws_f := a11y.audit_tree(a11y.Node{ id: 'ws', role: 'button', name: '\u00a0 \u3000' })!
	assert ws_f.len == 1 && ws_f[0].rule == .missing_name

	// Ambiguous duplicate IDs produce the exact same required findings regardless of sibling order.
	hid_dup := a11y.Node{ id: 'amb', role: 'label', hidden: true }
	vis_dup := a11y.Node{ id: 'amb', role: 'label', name: 'Save' }
	ref_btn := a11y.Node{ id: 'b', role: 'button', labelled_by: ['amb'] }
	t_hv := a11y.Node{ id: 'root', role: 'group', children: [hid_dup, vis_dup, ref_btn] }
	t_vh := a11y.Node{ id: 'root', role: 'group', children: [vis_dup, hid_dup, ref_btn] }
	want_dup_rules := [a11y.Rule.duplicate_id, .dangling_relation, .missing_name]
	assert a11y.audit_tree(t_hv)!.map(it.rule) == want_dup_rules
	assert a11y.audit_tree(t_vh)!.map(it.rule) == want_dup_rules
	assert a11y.derive_relations(t_hv)!.filter(it.kind == .labelled_by).len == 0
	assert a11y.derive_relations(t_vh)!.filter(it.kind == .labelled_by).len == 0
}

fn test_validation_depth_node_caps_roles_white_space_and_utf8() {
	// Invalid roles and heading_level bounds.
	for bad_role in ['', 'Button', '-button', 'button-', 'bad role', 'a'.repeat(65)] {
		if _ := a11y.validate_tree(a11y.Node{ role: bad_role }) {
			assert false
		}
	}
	if _ := a11y.validate_tree(a11y.Node{ role: 'heading', heading_level: -1 }) {
		assert false
	}
	if _ := a11y.validate_tree(a11y.Node{ role: 'heading', heading_level: 7 }) {
		assert false
	}
	if _ := a11y.validate_tree(a11y.Node{ role: 'button', labelled_by: [''] }) {
		assert false
	}

	// The README documents these exact caps, so pin the literals, not only the symbols.
	assert a11y.max_depth == 64 && a11y.max_nodes == 4096

	// Depth cap (max_depth = 64 -> depth 65 fails).
	mut deep := a11y.Node{ role: 'group' }
	for _ in 0 .. a11y.max_depth + 1 {
		deep = a11y.Node{ role: 'group', children: [deep] }
	}
	if _ := a11y.validate_tree(deep) {
		assert false
	}

	// Node count cap (max_nodes = 4096 -> 4097 fails).
	mut many := []a11y.Node{cap: a11y.max_nodes}
	for _ in 0 .. a11y.max_nodes {
		many << a11y.Node{ role: 'generic' }
	}
	if _ := a11y.validate_tree(a11y.Node{ role: 'group', children: many }) {
		assert false
	}

	// All 25 Unicode White_Space code points, C0/DEL/C1, and 8 malformed UTF-8 sequences rejected in IDs.
	bad_samples := [
		'\t',
		'\n',
		'\x0b',
		'\x0c',
		'\r',
		' ',
		'\u0085',
		'\u00a0',
		'\u1680',
		'\u2000',
		'\u2001',
		'\u2002',
		'\u2003',
		'\u2004',
		'\u2005',
		'\u2006',
		'\u2007',
		'\u2008',
		'\u2009',
		'\u200a',
		'\u2028',
		'\u2029',
		'\u202f',
		'\u205f',
		'\u3000',
		'\x00',
		'\x1f',
		'\x7f',
		'\u0080',
		'\u009f',
		[u8(0x80)].bytestr(),
		[u8(0xc0), 0xaf].bytestr(),
		[u8(0xc2)].bytestr(),
		[u8(0xe0), 0x80, 0x80].bytestr(),
		[u8(0xed), 0xa0, 0x80].bytestr(),
		[u8(0xf0), 0x80, 0x80, 0x80].bytestr(),
		[u8(0xf4), 0x90, 0x80, 0x80].bytestr(),
		[u8(0xf5), 0x80, 0x80, 0x80].bytestr(),
	]
	for sample in bad_samples {
		probe := 'id${sample}end'
		if _ := a11y.validate_tree(a11y.Node{ id: probe, role: 'button' }) {
			assert false
		} else {
			assert !err.msg().contains('\n') && !err.msg().contains('\r')
				&& !err.msg().contains(probe)
		}
		if _ := a11y.validate_tree(a11y.Node{ role: 'button', labelled_by: [probe] }) {
			assert false
		} else {
			assert !err.msg().contains(probe)
		}
	}
	// Disallowed control / malformed UTF-8 in name and description fails closed without echoing input.
	for bad_txt in ['bad\x00name', 'bad\x7fname', 'bad\u0085name', [u8(0xed), 0xa0, 0x80].bytestr()] {
		if _ := a11y.validate_tree(a11y.Node{ role: 'button', name: bad_txt }) {
			assert false
		} else {
			assert !err.msg().contains(bad_txt)
		}
		if _ := a11y.validate_tree(a11y.Node{ role: 'button', description: bad_txt }) {
			assert false
		} else {
			assert !err.msg().contains(bad_txt)
		}
	}
	// Multiline descriptions are allowed while single-line names reject ASCII and Unicode line breaks.
	a11y.validate_tree(a11y.Node{ role: 'button', name: 'OK', description: 'Line 1\nLine 2' })!
	for bad_line in ['Line 1\nLine 2', 'a\u2028b', 'a\u2029b'] {
		if _ := a11y.validate_tree(a11y.Node{ role: 'button', name: bad_line }) {
			assert false
		}
	}
	// Digits in roles are rejected; valid non-ASCII UTF-8 and exact upper bounds pass cleanly.
	if _ := a11y.validate_tree(a11y.Node{ role: '1' }) {
		assert false
	}
	a11y.validate_tree(a11y.Node{ id: 'ключ', role: 'a'.repeat(64), name: '日本語 😀', description: 'é' })!
	a11y.validate_tree(a11y.Node{ role: 'heading', heading_level: 6 })!
	mut exact_depth := a11y.Node{ role: 'group' }
	for _ in 0 .. a11y.max_depth {
		exact_depth = a11y.Node{ role: 'group', children: [exact_depth] }
	}
	a11y.validate_tree(exact_depth)!
	exact_nodes := []a11y.Node{len: a11y.max_nodes - 1, init: a11y.Node{ role: 'generic' }}
	a11y.validate_tree(a11y.Node{ role: 'group', children: exact_nodes })!
}

// relation_node builds a non-interactive node with a single target in one relation field, so
// each field's validation and audit coverage is tested independently of the others.
fn relation_node(field string, target string) a11y.Node {
	return match field {
		'labelled_by' { a11y.Node{ id: 'n', role: 'region', labelled_by: [target] } }
		'described_by' { a11y.Node{ id: 'n', role: 'region', described_by: [target] } }
		'controls' { a11y.Node{ id: 'n', role: 'region', controls: [target] } }
		else { a11y.Node{ id: 'n', role: 'region', flow_to: [target] } }
	}
}

fn test_every_relation_field_is_validated_and_audited() {
	for field in ['labelled_by', 'described_by', 'controls', 'flow_to'] {
		for bad_target in ['', 'has space'] {
			if _ := a11y.validate_tree(relation_node(field, bad_target)) {
				assert false, '${field} accepted an invalid target'
			}
		}
		assert a11y.audit_tree(relation_node(field, 'gone'))!.map(it.rule) == [
			a11y.Rule.dangling_relation,
		], field
		assert a11y.audit_tree(relation_node(field, 'n'))!.map(it.rule) == [
			a11y.Rule.self_relation,
		], field
	}
}
