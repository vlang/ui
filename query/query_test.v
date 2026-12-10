module query

struct KidsBuf {
mut:
	kids []Node
}

fn sample_tree() Node {
	return Node{
		id:       'root'
		role:     'window'
		label:    'App'
		children: [
			Node{
				id:       'nav'
				role:     'toolbar'
				children: [
					Node{
						id:    'btn_home'
						role:  'button'
						label: 'Home'
						props: {
							'variant': 'ghost'
						}
					},
					Node{
						id:      'btn_disabled'
						role:    'button'
						label:   'Locked'
						enabled: false
					},
				]
			},
			Node{
				id:       'login'
				role:     'dialog'
				label:    'Sign in'
				children: [
					Node{
						id:    'user'
						role:  'text_field'
						label: 'Email'
						value: 'ada@example.com'
					},
					Node{
						id:     'pwd'
						role:   'text_field'
						label:  'Password'
						value:  'top-secret'
						secure: true
					},
					Node{
						id:      'submit'
						role:    'button'
						label:   'Sign in now'
						focused: true
						props:   {
							'kind': 'primary'
						}
					},
				]
			},
			Node{
				id:       'hidden_panel'
				role:     'panel'
				visible:  false
				children: [
					Node{
						id:    'hidden_btn'
						role:  'button'
						label: 'Secret Action'
					},
				]
			},
		]
	}
}

fn test_find_by_id_find_all_selectors_hidden_and_isolation() {
	tree := sample_tree()

	// Empty ids are reserved for anonymous nodes, so lookup must reject them.
	if _ := find_by_id(tree, '') {
		assert false, 'expected empty id error'
	}
	if _ := find_by_id(Node{ role: 'window' }, '') {
		assert false, 'expected empty id error even when anonymous nodes exist'
	}
	if _ := find_by_id(tree, 'missing') {
		assert false, 'expected missing id error'
	}
	sub := find_by_id(tree, 'submit')!
	assert sub.path == [1, 2] && sub.node.label == 'Sign in now' && sub.node.focused
	hid := find_by_id(tree, 'hidden_btn')!
	assert hid.path == [2, 0]
	pwd := find_by_id(tree, 'pwd')!
	assert pwd.node.value == '[REDACTED]'
	// A parent match can expose descendants, so it must redact and isolate the whole subtree.
	dlg := find_by_id(tree, 'login')!
	assert dlg.node.children[1].value == '[REDACTED]'
	mut props_copy := sub.node.props
	props_copy['kind'] = 'tampered'
	assert tree.children[1].children[2].props['kind'] == 'primary'
	mut buf := KidsBuf{
		kids: dlg.node.children
	}
	buf.kids[0] = Node{
		role: 'tampered'
	}
	assert tree.children[1].children[0].role == 'text_field'

	// The visible order reflects the tree, even when a hidden parent has a visible child.
	vis_btns := find_all(tree, Selector{ role: 'button' })!
	assert vis_btns.map(it.node.id) == ['btn_home', 'btn_disabled', 'submit']
	all_btns := find_all(tree, Selector{ role: 'button', include_hidden: true })!
	assert all_btns.map(it.node.id) == ['btn_home', 'btn_disabled', 'submit', 'hidden_btn']
	dlg_btns := find_all(tree, Selector{ role: 'button', ancestor_role: 'dialog' })!
	assert dlg_btns.map(it.node.id) == ['submit']
	en_btns := find_all(tree, Selector{ role: 'button', enabled: true })!
	assert en_btns.map(it.node.id) == ['btn_home', 'submit']
	foc := find_all(tree, Selector{ focused: true })!
	assert foc.map(it.node.id) == ['submit']
	vis_false := find_all(tree, Selector{ visible: false, include_hidden: true })!
	assert vis_false.map(it.node.id) == ['hidden_panel']
	lbl := find_all(tree, Selector{ label_contains: 'Sign' })!
	assert lbl.map(it.node.id) == ['login', 'submit']
	by_prop := find_all(tree, Selector{ prop_key: 'kind', prop_value: 'primary' })!
	assert by_prop.map(it.node.id) == ['submit']
	by_prop_miss := find_all(tree, Selector{ prop_key: 'kind', prop_value: 'secondary' })!
	assert by_prop_miss.len == 0
	by_key_only := find_all(tree, Selector{ prop_key: 'variant' })!
	assert by_key_only.map(it.node.id) == ['btn_home']

	// Neither plaintext nor the redaction placeholder should let a selector probe a secret.
	by_val := find_all(tree, Selector{ value: 'ada@example.com' })!
	assert by_val.map(it.node.id) == ['user']
	by_id := find_all(tree, Selector{ id: 'btn_home' })!
	assert by_id.map(it.node.id) == ['btn_home']
	assert find_all(tree, Selector{ value: 'top-secret' })!.len == 0
	assert find_all(tree, Selector{ value: '[REDACTED]' })!.len == 0
	assert find_all(tree, Selector{ visible: false })!.len == 0
	if _ := find_all(tree, Selector{ prop_value: 'primary' }) {
		assert false, 'expected prop_value without prop_key to fail'
	}
}

fn test_diff_trees_removed_added_moved_changed_and_secure_non_leak() {
	before := Node{
		id:       'root'
		role:     'window'
		children: [
			Node{
				id:    'a'
				role:  'button'
				label: 'A'
				props: {
					'k1': 'v1'
					'k2': ''
				}
			},
			Node{
				id:     'pwd'
				role:   'text_field'
				value:  'old-secret'
				secure: true
			},
			Node{
				id:    'gone'
				role:  'label'
				label: 'Bye'
			},
		]
	}
	after := Node{
		id:       'root'
		role:     'window'
		children: [
			Node{
				id:     'pwd'
				role:   'text_field'
				value:  'new-secret'
				secure: true
			},
			Node{
				id:      'a'
				role:    'button'
				label:   'A2'
				enabled: false
				props:   {
					'k1': 'v1'
					'k3': 'added'
				}
			},
			Node{
				id:    'fresh'
				role:  'badge'
				label: 'New'
			},
		]
	}

	assert diff_trees(before, before)!.len == 0
	ops := diff_trees(before, after)!
	assert ops.len == 6
	// The fixed operation order lets consumers compare diffs across runs.
	assert ops[0].kind == .removed && ops[0].id == 'gone' && ops[0].old_path == [2]
	assert ops[1].kind == .moved && ops[1].id == 'pwd' && ops[1].old_path == [1]
		&& ops[1].new_path == [0]
	assert ops[2].kind == .changed && ops[2].id == 'pwd' && ops[2].fields == ['value']
	assert ops[3].kind == .moved && ops[3].id == 'a' && ops[3].old_path == [0]
		&& ops[3].new_path == [1]
	assert ops[4].kind == .changed && ops[4].id == 'a'
		&& ops[4].fields == ['label', 'enabled', 'prop:k2', 'prop:k3']
	assert ops[5].kind == .added && ops[5].id == 'fresh' && ops[5].new_path == [2]

	// Inserting an anonymous sibling still shifts the path of a keyed node.
	f1 := Node{
		id:       'r'
		role:     'window'
		children: [Node{
			id:      'x'
			role:    'label'
			visible: true
			focused: false
			secure:  false
		}]
	}
	f2 := Node{
		id:       'r'
		role:     'window'
		children: [Node{
			role: 'spacer'
		}, Node{
			id:      'x'
			role:    'text_field'
			visible: false
			focused: true
			secure:  true
		}]
	}
	fops := diff_trees(f1, f2)!
	assert fops.len == 2 && fops[0].kind == .moved && fops[0].old_path == [0]
		&& fops[0].new_path == [1]
	assert fops[1].kind == .changed && fops[1].fields == ['role', 'visible', 'focused', 'secure']
}

fn test_describe_tree_redaction_escaping_sorted_props_and_hidden() {
	tree := Node{
		id:       'root'
		role:     'window'
		label:    'Line1\n"Line2"\\end\t!'
		props:    {
			'z_key': 'last'
			'a_key': 'first\r\n'
		}
		children: [
			Node{
				id:     'secret'
				role:   'text_field'
				value:  'hunter2'
				secure: true
			},
			Node{
				id:      'secret_empty'
				role:    'text_field'
				secure:  true
				enabled: false
			},
			Node{
				id:      'ghost'
				role:    'panel'
				visible: false
			},
		]
	}
	snap := describe_tree(tree, DescribeOptions{})!
	lines := snap.split('\n')
	assert lines.len == 3
	assert lines[0] == 'window #root "Line1\\n\\"Line2\\"\\\\end\\t!" a_key="first\\r\\n" z_key="last"'
	assert lines[1] == '  text_field #secret value="[REDACTED]" [secure]'
	assert lines[2] == '  text_field #secret_empty [disabled] [secure]'
	assert !snap.contains('hunter2')

	with_hidden := describe_tree(tree, DescribeOptions{ include_hidden: true })!
	assert with_hidden.split('\n').len == 4
	assert with_hidden.ends_with('  panel #ghost [hidden]')
	// A hidden root suppresses the entire snapshot by default.
	assert describe_tree(Node{ role: 'window', visible: false }, DescribeOptions{})! == ''
	assert describe_tree(Node{ role: 'window', visible: false }, DescribeOptions{ include_hidden: true })! == 'window [hidden]'

	// Unicode line separators can break the one-line format even without ASCII newlines.
	sep_tree := Node{
		id:    'c\\d'
		role:  'a"b'
		label: 'L\xe2\x80\xa8M\xe2\x80\xa9R'
		value: 'v\xe2\x80\xa8w'
		props: {
			'e"f': 'g\xe2\x80\xa9h'
		}
	}
	sep_snap := describe_tree(sep_tree, DescribeOptions{})!
	assert !sep_snap.contains('\xe2\x80\xa8') && !sep_snap.contains('\xe2\x80\xa9')
	assert sep_snap == 'a\\"b #c\\\\d "L\\u2028M\\u2029R" value="v\\u2028w" e\\"f="g\\u2029h"'
}

fn test_validate_tree_bounds_duplicates_unicode_whitespace_and_controls() {
	// Uniqueness applies to ids because lookup and diffing use them as keys.
	validate_tree(Node{
		role:     'column'
		children: [Node{
			role: 'spacer'
		}, Node{
			role: 'spacer'
		}]
	})!
	if _ := validate_tree(Node{
		id:       'dup'
		role:     'window'
		children: [Node{
			id:   'dup'
			role: 'label'
		}]
	}) {
		assert false, 'expected duplicate id rejection'
	}

	// Invalid identifiers and text must be rejected before entering a snapshot or diff.
	bad_nodes := [
		Node{
			role: ''
		},
		Node{
			role: 'bad role'
		},
		Node{
			role: 'bad\xc2\xa0role'
		},
		Node{
			role: 'bad\xe1\x9a\x80role'
		},
		Node{
			role: 'bad\xe2\x80\x83role'
		},
		Node{
			role: 'bad\xe2\x80\xa8role'
		},
		Node{
			role: 'bad\xe2\x80\xafrole'
		},
		Node{
			role: 'bad\xe2\x81\x9frole'
		},
		Node{
			role: 'bad\xe3\x80\x80role'
		},
		Node{
			id:   'bad\xc2\xa0id'
			role: 'label'
		},
		Node{
			id:   'bad\xc2\x85id'
			role: 'label'
		},
		Node{
			role:  'label'
			label: 'bad\x00nul'
		},
		Node{
			role:  'label'
			label: 'bad\x0bvt'
		},
		Node{
			role:  'label'
			value: 'bad\xc2\x80c1'
		},
		Node{
			role:  'label'
			label: 'bad\xffutf8'
		},
		Node{
			role:  'label'
			props: {
				'': 'v'
			}
		},
		Node{
			role:  'label'
			props: {
				'k\xc2\xa01': 'v'
			}
		},
		Node{
			role:  'label'
			props: {
				'k': 'v\x07'
			}
		},
	]
	mut rejected := 0
	for bad in bad_nodes {
		if _ := validate_tree(bad) {
			assert false, 'expected validate_tree to reject ${bad}'
		} else {
			rejected++
		}
	}
	assert rejected == bad_nodes.len
	// Skipping validation in any entry point could expose data from an invalid tree.
	bad_tree := Node{
		role: ''
	}
	mut entry_rejected := 0
	if _ := find_by_id(bad_tree, 'x') {
		assert false
	} else {
		entry_rejected++
	}
	if _ := find_all(bad_tree, Selector{}) {
		assert false
	} else {
		entry_rejected++
	}
	if _ := diff_trees(bad_tree, Node{ role: 'window' }) {
		assert false
	} else {
		entry_rejected++
	}
	if _ := diff_trees(Node{ role: 'window' }, bad_tree) {
		assert false
	} else {
		entry_rejected++
	}
	if _ := describe_tree(bad_tree, DescribeOptions{}) {
		assert false
	} else {
		entry_rejected++
	}
	assert entry_rejected == 5

	// Restricting controls and whitespace must still permit ordinary Unicode and multiline labels.
	validate_tree(Node{
		id:    'ok_\xc2\xa1'
		role:  'label'
		label: 'Hello\nWorld\t!'
	})!

	// The deepest allowed tree counts the root as one of its 64 levels.
	mut deep_ok := Node{
		role: 'leaf'
	}
	for _ in 1 .. max_depth {
		deep_ok = Node{
			role:     'box'
			children: [deep_ok]
		}
	}
	validate_tree(deep_ok)!
	deep_bad := Node{
		role:     'box'
		children: [deep_ok]
	}
	if _ := validate_tree(deep_bad) {
		assert false, 'expected max_depth overflow rejection'
	}

	// The prop bound permits exactly 64 properties on one node.
	mut props_ok := map[string]string{}
	for i in 0 .. max_props {
		props_ok['p${i}'] = 'v'
	}
	validate_tree(Node{
		role:  'box'
		props: props_ok
	})!
	props_ok['extra'] = 'v'
	if _ := validate_tree(Node{
		role:  'box'
		props: props_ok
	}) {
		assert false, 'expected max_props overflow rejection'
	}

	// The total node bound counts the root and every child.
	mut kids := []Node{cap: max_nodes}
	for i in 0 .. max_nodes - 1 {
		kids << Node{
			id:   'n${i}'
			role: 'item'
		}
	}
	validate_tree(Node{
		id:       'root'
		role:     'list'
		children: kids
	})!
	kids << Node{
		id:   'overflow'
		role: 'item'
	}
	if _ := validate_tree(Node{
		id:       'root'
		role:     'list'
		children: kids
	}) {
		assert false, 'expected max_nodes overflow rejection'
	}
}

fn test_identifiers_reject_all_white_space_controls_and_malformed_utf8() {
	mut spaces := [rune(0x20), rune(0x85), rune(0xa0), rune(0x1680), rune(0x2028), rune(0x2029),
		rune(0x202f), rune(0x205f), rune(0x3000)]
	for cp in 0x09 .. 0x0e {
		spaces << rune(cp)
	}
	for cp in 0x2000 .. 0x200b {
		spaces << rune(cp)
	}
	assert spaces.len == 25
	mut rejected := 0
	for r in spaces {
		s := 'a' + r.str() + 'b'
		mut props := map[string]string{}
		props[s] = 'v'
		for n in [Node{ role: s }, Node{ id: s, role: 'x' }, Node{ role: 'x', props: props }] {
			validate_tree(n) or {
				assert !err.msg().contains('\n') && !err.msg().contains('\r')
				rejected++
			}
		}
	}
	assert rejected == 75

	// DEL is outside the C0 range, so it needs coverage in both identifiers and text.
	mut del_rejected := 0
	for n in [Node{ role: 'a\x7fb' }, Node{ id: 'a\x7fb', role: 'x' },
		Node{ role: 'x', label: 'a\x7fb' }, Node{ role: 'x', value: 'a\x7fb' }, Node{
			role:  'x'
			props: {
				'a\x7fb': 'v'
			}
		}, Node{
			role:  'x'
			props: {
				'k': 'a\x7fb'
			}
		}] {
		validate_tree(n) or { del_rejected++ }
	}
	assert del_rejected == 6

	// These byte sequences must be rejected before snapshot consumers decode them.
	bad := ['\xc3', '\xe2\x82', '\x80', '\xc0\xaf', '\xe0\x80\x80', '\xed\xa0\x80', '\xf0\x80\x80\x80',
		'\xf4\x90\x80\x80']
	mut bad_rejected := 0
	for s in bad {
		validate_tree(Node{ role: 'x', label: s }) or { bad_rejected++ }
	}
	assert bad_rejected == bad.len

	// Errors may be logged, so rejected newlines must stay out of their messages.
	validate_tree(Node{ role: 'label', id: 'bad\nid' }) or { assert !err.msg().contains('\n') }
	validate_tree(Node{
		role:  'label'
		props: {
			'bad\nkey': 'v'
		}
	}) or {
		assert !err.msg().contains('\n')
	}
	find_by_id(Node{ role: 'label' }, 'bad\nid') or { assert !err.msg().contains('\n') }
}
