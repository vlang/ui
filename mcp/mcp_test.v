module mcp

import math
import x.json2
import ui

@[heap]
struct Recorder {
mut:
	calls []string
	allow bool = true
}

fn fixture() ui.Element {
	return ui.Element{
		kind:     .screen
		id:       'root'
		children: [
			ui.Element{
				kind:     .view
				id:       'form'
				children: [
					ui.Element{
						kind: .label
						id:   'title'
						text: 'Sign In'
					},
					ui.Element{
						kind:                .text_field
						id:                  'user'
						text:                'alice'
						accessibility_label: 'User name'
					},
					ui.Element{
						kind:                .text_field
						id:                  'pass'
						secure:              true
						text:                'hunter2'
						accessibility_label: 'Password'
						accessibility_value: 'hunter2'
					},
					ui.Element{
						kind:      .button
						id:        'go'
						action_id: 'submit'
						text:      'Go\nnow'
					},
					ui.Element{
						kind:     .text_area
						id:       'notes'
						readonly: true
						text:     'fixed'
					},
					ui.Element{
						kind:      .slider
						id:        'vol'
						value:     5
						min_value: 0
						max_value: 10
					},
					ui.Element{
						kind:      .slider
						id:        'odd'
						min_value: 10
						max_value: 0
					},
					ui.Element{
						kind:    .checkbox
						id:      'agree'
						checked: true
					},
				]
			},
			ui.Element{
				kind:     .view
				id:       'panel'
				hidden:   true
				children: [
					ui.Element{
						kind: .button
						id:   'secret_btn'
						text: 'Hidden'
					},
					ui.Element{
						kind:      .button
						id:        'dup'
						action_id: 'dup_hidden'
					},
					ui.Element{
						kind:   .text_field
						id:     'hidden_pass'
						secure: true
						text:   'swordfish'
					},
				]
			},
			ui.Element{
				kind:     .view
				id:       'locked'
				enabled:  false
				children: [
					ui.Element{
						kind: .button
						id:   'locked_btn'
					},
					ui.Element{
						kind: .text_field
						id:   'locked_field'
					},
					ui.Element{
						kind: .slider
						id:   'locked_slider'
					},
				]
			},
			ui.Element{
				kind:      .button
				id:        'dup'
				action_id: 'dup_visible'
			},
			ui.Element{
				kind:      .view
				id:        'tap'
				clickable: true
			},
			ui.Element{
				kind:      .image
				id:        'pic'
				clickable: true
			},
			ui.Element{
				kind:               .switch_control
				id:                 'sw'
				accessibility_role: 'menuitemcheckbox'
			},
			ui.Element{
				kind: .view
				id:   'plain'
			},
		]
	}
}

fn recording_ctx(mut rec Recorder) AppContext {
	return AppContext{
		root:         fixture()
		on_action:    fn [mut rec] (id string) bool {
			rec.calls << 'action ${id}'
			return rec.allow
		}
		on_set_text:  fn [mut rec] (id string, text string) bool {
			rec.calls << 'text ${id} ${text}'
			return rec.allow
		}
		on_set_value: fn [mut rec] (id string, value f64) bool {
			rec.calls << 'value ${id} ${value}'
			return rec.allow
		}
		on_focus:     fn [mut rec] (id string) bool {
			rec.calls << 'focus ${id}'
			return rec.allow
		}
	}
}

fn rpc(ctx AppContext, raw string) map[string]json2.Any {
	out := handle_message(raw, ctx)
	assert out != '', raw
	assert !out.contains('\n'), 'replies must stay on one line'
	return (json2.decode[json2.Any](out) or { panic('${err}: ${out}') }).as_map()
}

fn get(m map[string]json2.Any, key string) json2.Any {
	return m[key] or { panic('missing ${key} in ${m}') }
}

fn error_code(reply map[string]json2.Any) int {
	e := reply['error'] or { return 0 }
	return int(get(e.as_map(), 'code').f64())
}

fn call_ok(ctx AppContext, tool string, args string) bool {
	text, is_error := call(ctx, tool, args)
	return text == 'ok' && !is_error
}

fn call(ctx AppContext, tool string, args string) (string, bool) {
	reply := rpc(ctx, '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"${tool}","arguments":${args}}}')
	assert error_code(reply) == 0, reply.str()
	result := get(reply, 'result').as_map()
	content := get(result, 'content').as_array()
	assert content.len == 1
	text := get(content[0].as_map(), 'text').str()
	return text, get(result, 'isError').bool()
}

fn ids(list json2.Any) []string {
	return list.as_array().map((it.as_map()['id'] or { json2.Any('') }).str())
}

fn all_ids(node ElementSnapshot) []string {
	mut out := [node.id]
	for child in node.children {
		out << all_ids(child)
	}
	return out
}

fn test_snapshot_redacts_secure_elements_and_omits_hidden_subtrees() {
	snap := snapshot_tree(fixture(), false)
	assert snap.id == 'root' && snap.role == 'window' && !snap.hidden && snap.enabled
	visible := all_ids(snap)
	assert 'panel' !in visible && 'secret_btn' !in visible && 'hidden_pass' !in visible
	assert 'locked_btn' in visible
	pass := snap.children[0].children[2]
	assert pass.id == 'pass' && pass.redacted && pass.text == '' && pass.value == ''
	assert pass.label == 'Password'
	user := snap.children[0].children[1]
	assert user.text == 'alice' && !user.redacted
	full := snapshot_tree(fixture(), true)
	panel := full.children[1]
	assert panel.id == 'panel' && panel.hidden
	// Children inherit hidden and disabled from their ancestors.
	assert panel.children.all(it.hidden)
	assert panel.children[2].text == '' && panel.children[2].redacted
	locked := full.children[2]
	assert !locked.enabled && locked.children.all(!it.enabled && !it.hidden)
	// A hidden root keeps itself but none of its subtree.
	hidden_root := snapshot_tree(ui.Element{ kind: .screen, hidden: true, children: [fixture()] },
		false)
	assert hidden_root.hidden && hidden_root.children.len == 0
	for text in [json2.Any(full.to_json()).json_str(),
		summaries_json(find_elements(fixture(), include_hidden: true))] {
		assert !text.contains('hunter2') && !text.contains('swordfish')
	}
}

fn test_find_filters_and_secure_search_isolation() {
	root := fixture()
	assert find_elements(root, text_contains: 'hunter').len == 0
	assert find_elements(root, text_contains: 'swordfish', include_hidden: true).len == 0
	assert find_elements(root, text_contains: 'PASSWORD').map(it.id) == ['pass']
	assert find_elements(root, text_contains: 'sign in').map(it.id) == ['title']
	assert find_elements(root, kind: 'button').map(it.id) == ['go', 'locked_btn', 'dup']
	assert find_elements(root, kind: 'button', include_hidden: true).map(it.id) == [
		'go',
		'secret_btn',
		'dup',
		'locked_btn',
		'dup',
	]
	assert find_elements(root, role: 'textbox').map(it.id) == ['user', 'pass', 'notes', 'locked_field']
	assert find_elements(root, id: 'secret_btn').len == 0
	assert find_elements(root, id: 'secret_btn', include_hidden: true)[0].hidden
	assert find_elements(root, interactive_only: true).map(it.id) == ['user', 'pass', 'go', 'notes',
		'vol', 'odd', 'agree', 'locked_btn', 'locked_field', 'locked_slider', 'dup', 'tap', 'pic',
		'sw']
	assert find_elements(root, kind: 'view', interactive_only: true).map(it.id) == ['tap']
	assert find_elements(root, id: 'go')[0].action_id == 'submit'
	assert find_elements(root, id: 'user')[0].action_id == 'user'
	assert find_elements(root, kind: 'nonsense').len == 0
}

fn test_default_roles_cover_every_kind() {
	expected := {
		ui.Kind.screen:  'window'
		.view:           'group'
		.label:          'text'
		.image:          'img'
		.button:         'button'
		.checkbox:       'checkbox'
		.dropdown:       'combobox'
		.text_field:     'textbox'
		.text_area:      'textbox'
		.scroll:         'region'
		.slider:         'slider'
		.switch_control: 'switch'
		.toggle_button:  'button'
		.opengl:         'img'
	}
	for kind, role in expected {
		assert role_of(ui.Element{ kind: kind }) == role
		assert role_of(ui.Element{ kind: kind, accessibility_role: 'note' }) == 'note'
	}
	for kind in [ui.Kind.button, .checkbox, .dropdown, .text_field, .text_area, .slider,
		.switch_control, .toggle_button] {
		assert is_interactive(ui.Element{ kind: kind })
	}
	for kind in [ui.Kind.screen, .view, .label, .image, .scroll, .opengl] {
		assert !is_interactive(ui.Element{ kind: kind })
	}
	assert is_interactive(ui.Element{ kind: .view, button_behavior: true })
	assert is_interactive(ui.Element{ kind: .image, clickable: true })
	assert !is_interactive(ui.Element{ kind: .image, button_behavior: true })
	assert !is_interactive(ui.Element{ kind: .label, clickable: true })
}

fn test_element_json_shape() {
	m := find_elements(fixture(), id: 'vol')[0].to_json()
	assert get(m, 'slider_value').f64() == 5
	assert get(m, 'max_value').f64() == 10
	assert get(m, 'frame').as_array().len == 4
	assert 'checked' !in m && 'readonly' !in m && 'children' !in m
	assert get(find_elements(fixture(), id: 'agree')[0].to_json(), 'checked').bool()
	assert 'readonly' in find_elements(fixture(), id: 'user')[0].to_json()
	nan := ui.Element{
		kind:  .slider
		value: math.nan()
		frame: ui.Rect{
			x: math.inf(1)
		}
	}
	assert summaries_json(find_elements(nan)).contains('"slider_value":null')
}

fn test_request_ids_and_envelope() {
	ctx := AppContext{
		root: fixture()
	}
	assert handle_message('{"jsonrpc":"2.0","id":7,"method":"ping"}', ctx) == '{"jsonrpc":"2.0","id":7,"result":{}}'
	assert handle_message('{"jsonrpc":"2.0","id":"a\\u0062c","method":"ping"}', ctx) == '{"jsonrpc":"2.0","id":"a\\u0062c","result":{}}'
	assert handle_message('{"method":"ping","id": 12345678901234567890 ,"jsonrpc":"2.0"}',
		ctx) == '{"jsonrpc":"2.0","id":12345678901234567890,"result":{}}'
	assert handle_message('{"jsonrpc":"2.0","id":-15,"method":"ping"}', ctx) == '{"jsonrpc":"2.0","id":-15,"result":{}}'
	// MCP ids are JSON Schema integers, which judges the value, so these spellings are integers too.
	for tok in ['1.0', '1e3', '-1.5e3', '1E+2', '10e-1', '2.50e1', '-0', '0.0e-5',
		'7e0000000000000000000001'] {
		assert handle_message('{"jsonrpc":"2.0","id":${tok},"method":"ping"}', ctx) == '{"jsonrpc":"2.0","id":${tok},"result":{}}'
	}
	init_params := '{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"t","version":"1"}}'
	init := rpc(ctx, '{"jsonrpc":"2.0","id":1,"method":"initialize","params":${init_params}}')
	result := get(init, 'result').as_map()
	assert get(result, 'protocolVersion').str() == '2024-11-05'
	assert get(result, 'serverInfo').json_str() == '{"name":"ui-mcp","version":"0.1.0"}'
	assert get(result, 'capabilities').json_str() == '{"resources":{"listChanged":false},"tools":{"listChanged":false}}'
	named := rpc(AppContext{ server_name: 'a"b' }, '{"jsonrpc":"2.0","id":1,"method":"initialize","params":${init_params}}')
	assert get(get(get(named, 'result').as_map(), 'serverInfo').as_map(), 'name').str() == 'a"b'
}

fn test_notifications_are_silent_and_run_nothing() {
	mut rec := &Recorder{}
	ctx := recording_ctx(mut rec)
	assert handle_message('{"jsonrpc":"2.0","method":"notifications/initialized"}', ctx) == ''
	assert handle_message('{"jsonrpc":"2.0","method":"notifications/initialized","params":{"_meta":{"number":1e400}}}',
		ctx) == ''
	assert handle_message('{"jsonrpc":"2.0","method":"no/such/method"}', ctx) == ''
	assert handle_message('{"jsonrpc":"2.0","method":"tools/call","params":{"name":"ui_activate","arguments":{"id":"go"}}}',
		ctx) == ''
	assert handle_message('{"jsonrpc":"2.0","method":"ping","params":[1]}', ctx) == ''
	// Scalar params make an invalid request, not a notification, so it is answered.
	assert handle_message('{"jsonrpc":"2.0","method":"tools/call","params":false}', ctx).starts_with('{"jsonrpc":"2.0","id":null,"error":{"code":-32600,')
	assert rec.calls.len == 0
}

fn test_protocol_errors() {
	ctx := AppContext{
		root: fixture()
	}
	for raw in ['', 'not json', '[1,', '[] x', '{"jsonrpc":"2.0","id":1,"method":"ping"',
		'{"id":1,"id":2}', '{"jsonrpc":"2.0","id":01,"method":"ping"}'] {
		reply := rpc(ctx, raw)
		assert error_code(reply) == -32700, raw
		assert get(reply, 'id') is json2.Null
		assert get(get(reply, 'error').as_map(), 'message').str().starts_with('Parse error: '), raw
	}
	// Valid JSON that is not an object is an invalid request, not a parse error.
	for raw in ['[]', '[1]', ' 1 ', '"x"', 'null', 'true'] {
		reply := rpc(ctx, raw)
		assert error_code(reply) == -32600 && get(reply, 'id') is json2.Null, raw
		assert get(get(reply, 'error').as_map(), 'message').str().starts_with('Invalid Request: '), raw
	}
	// Valid JSON that x.json2 cannot hold still names the request it belongs to, and
	// that parse error comes before the jsonrpc, method, params and cursor checks.
	for raw in ['{"jsonrpc":"2.0","id":9,"method":"ping","params":{"x":1e400}}',
		'{"jsonrpc":"2.0","id":9,"method":"ping","params":1e400}',
		'{"jsonrpc":"1.0","id":9,"method":"ping","params":{"x":-1e400}}',
		'{"jsonrpc":"2.0","id":9,"method":"tools/list","params":{"cursor":1e400}}',
		'{"jsonrpc":"2.0","id":9,"method":"resources/list","params":{"cursor":1e400}}'] {
		big := rpc(ctx, raw)
		assert error_code(big) == -32700 && get(big, 'id').f64() == 9, raw
	}
	assert error_code(rpc(ctx, '{"jsonrpc":"2.0","method":"ping","params":1e400}')) == -32700
	assert handle_message('{"jsonrpc":"2.0","id":1e400,"method":"ping"}', ctx).starts_with('{"jsonrpc":"2.0","id":1e400,"error":{"code":-32700,')
	// The decoder adjusts the exponent for mantissa digits beyond the first
	// 18. Crossing the signed integer limit must not turn overflow into zero.
	for n in [25, 26] {
		token := '1' + '0'.repeat(n) + 'e2147483639'
		assert handle_message('{"jsonrpc":"2.0","id":${token},"method":"ping"}', ctx).starts_with('{"jsonrpc":"2.0","id":${token},"error":{"code":-32700,')
		assert error_code(rpc(ctx, '{"jsonrpc":"2.0","id":9,"method":"ping","params":{"x":${token}}}')) == -32700
	}
	for token in ['0e2147483639', '1E+000000000000000000002', '1.00e0'] {
		assert handle_message('{"jsonrpc":"2.0","id":${token},"method":"ping"}', ctx) == '{"jsonrpc":"2.0","id":${token},"result":{}}'
	}
	assert error_code(rpc(ctx, '{"jsonrpc":"2.0","id":1e-2147483639,"method":"ping"}')) == -32600
	assert error_code(rpc(ctx, '{"jsonrpc":"2.0","id":1.5,"method":"ping","params":1e2147483639}')) == -32600
	assert handle_message('{"jsonrpc":"2.0","method":"ping","params":{"x":1e2147483639}}', ctx) == ''
	// The id check still comes first.
	assert error_code(rpc(ctx, '{"jsonrpc":"2.0","id":1.5,"method":"ping","params":1e400}')) == -32600
	for raw in ['{"jsonrpc":"2.0","id":null,"method":"ping"}',
		'{"jsonrpc":"2.0","id":{},"method":"ping"}', '{"jsonrpc":"2.0","id":[1],"method":"ping"}',
		'{"jsonrpc":"2.0","id":true,"method":"ping"}', '{"jsonrpc":"2.0","id":1.5,"method":"ping"}',
		'{"jsonrpc":"2.0","id":-1.05e1,"method":"ping"}', '{"jsonrpc":"2.0","id":15e-1,"method":"ping"}',
		'{"jsonrpc":"2.0","id":15E-1,"method":"ping"}', '{"jsonrpc":"2.0","id":0.05,"method":"ping"}',
		'{"jsonrpc":"2.0","id":100e-3,"method":"ping"}',
		'{"jsonrpc":"2.0","id":1e-99999999999,"method":"ping"}',
		'{"jsonrpc":"2.0","id":-0.5e0,"method":"ping"}',
		// f64 would round these two to integers; the check reads the digits.
		'{"jsonrpc":"2.0","id":9007199254740993.5,"method":"ping"}',
		'{"jsonrpc":"2.0","id":1.0000000000000001,"method":"ping"}',
		'{"jsonrpc":"2.0","method":"ping","params":false}',
		'{"jsonrpc":"2.0","method":"ping","params":null}',
		'{"jsonrpc":"2.0","method":"ping","params":"x"}'] {
		reply := rpc(ctx, raw)
		assert error_code(reply) == -32600 && get(reply, 'id') is json2.Null, raw
	}
	for raw in ['{"jsonrpc":"2.0","id":1,"method":"initialize"}',
		'{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{}}}',
		'{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"t"}}}'] {
		assert error_code(rpc(ctx, raw)) == -32602, raw
	}
	for raw in ['{"id":3,"method":"ping"}', '{"jsonrpc":"1.0","id":3,"method":"ping"}',
		'{"jsonrpc":2,"id":3,"method":"ping"}', '{"jsonrpc":"2.0","id":3}',
		'{"jsonrpc":"2.0","id":3,"method":5}', '{"jsonrpc":"2.0","id":3,"method":"ping","params":"x"}',
		'{"jsonrpc":"2.0","id":3,"method":"ping","params":null}'] {
		reply := rpc(ctx, raw)
		assert error_code(reply) == -32600 && get(reply, 'id').f64() == 3, raw
	}
	// Invalid requests are answered even without an id, as JSON-RPC requires.
	assert error_code(rpc(ctx, '{"method":"ping"}')) == -32600
	assert error_code(rpc(ctx, '{"jsonrpc":"2.0","id":1,"method":"nope"}')) == -32601
	assert error_code(rpc(ctx, '{"jsonrpc":"2.0","id":1,"method":""}')) == -32601
	assert error_code(rpc(ctx, '{"jsonrpc":"2.0","id":1,"method":"ping","params":[1]}')) == -32602
	// No list ever carries a nextCursor, so every cursor is an invalid parameter.
	for method in ['tools/list', 'resources/list'] {
		assert error_code(rpc(ctx, '{"jsonrpc":"2.0","id":1,"method":"${method}","params":{}}')) == 0
		for cursor in ['"x"', '1', '""'] {
			raw := '{"jsonrpc":"2.0","id":1,"method":"${method}","params":{"cursor":${cursor}}}'
			assert error_code(rpc(ctx, raw)) == -32602, raw
		}
	}
}

fn test_tools_list_matches_the_table() {
	reply := rpc(AppContext{}, '{"jsonrpc":"2.0","id":1,"method":"tools/list"}')
	list := get(get(reply, 'result').as_map(), 'tools').as_array()
	assert list.map(get(it.as_map(), 'name').str()) == ['ui_tree', 'ui_find', 'ui_activate', 'ui_select',
		'ui_set_text', 'ui_set_value', 'ui_focus']
	set_value := get(list[5].as_map(), 'inputSchema')
	assert set_value.json_str() == '{"additionalProperties":false,"properties":{"id":{"type":"string"},"value":{"type":"number"}},"required":["id","value"],"type":"object"}'
	find := get(list[1].as_map(), 'inputSchema').as_map()
	assert get(find, 'required').as_array().len == 0
	assert get(find, 'properties').as_map().len == 6
}

fn test_tool_call_parameter_errors() {
	mut rec := &Recorder{}
	ctx := recording_ctx(mut rec)
	for params in ['{}', '{"name":1}', '{"name":"nope"}', '{"name":"ui_tree","arguments":[]}',
		'{"name":"ui_tree","arguments":"x"}', '{"name":"ui_tree","arguments":{"include_hidden":1}}',
		'{"name":"ui_tree","arguments":{"includeHidden":true}}',
		'{"name":"ui_find","arguments":{"id":7}}', '{"name":"ui_activate","arguments":{}}',
		'{"name":"ui_activate","arguments":{"id":null}}',
		'{"name":"ui_set_text","arguments":{"id":"user"}}',
		'{"name":"ui_set_value","arguments":{"id":"vol","value":"7"}}',
		'{"name":"ui_focus","arguments":{"id":"user","extra":1}}'] {
		reply := rpc(ctx, '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":${params}}')
		assert error_code(reply) == -32602, params
	}
	assert rec.calls.len == 0
}

fn test_tree_and_find_tools() {
	ctx := AppContext{
		root: fixture()
	}
	text, is_error := call(ctx, 'ui_tree', '{}')
	assert !is_error
	tree := json2.decode[json2.Any](text) or { panic(err) }
	assert get(tree.as_map(), 'id').str() == 'root'
	assert !text.contains('"panel"') && text.contains('"locked_btn"')
	assert text.contains('Go\\nnow')
	with_hidden, _ := call(ctx, 'ui_tree', '{"include_hidden":true}')
	assert with_hidden.contains('"secret_btn"') && !with_hidden.contains('swordfish')
	found, find_error := call(ctx, 'ui_find', '{"kind":"text_field","text_contains":"","interactive_only":true}')
	assert !find_error
	assert ids(json2.decode[json2.Any](found) or { panic(err) }) == ['user', 'pass', 'locked_field']
	none_found, _ := call(ctx, 'ui_find', '{"text_contains":"hunter2","include_hidden":true}')
	assert none_found == '[]'
}

fn test_activate() {
	mut rec := &Recorder{}
	ctx := recording_ctx(mut rec)
	assert call_ok(ctx, 'ui_activate', '{"id":"go"}')
	assert call_ok(ctx, 'ui_activate', '{"id":"tap"}')
	// The visible duplicate wins over an earlier hidden one.
	assert call_ok(ctx, 'ui_activate', '{"id":"dup"}')
	assert rec.calls == ['action submit', 'action tap', 'action dup_visible']
	rec.calls.clear()
	for id, reason in {
		'nope':       'no element has id'
		'':           'no element has id'
		'secret_btn': 'is hidden'
		'locked_btn': 'is disabled'
		'title':      'is not interactive'
		'plain':      'is not interactive'
	} {
		text, is_error := call(ctx, 'ui_activate', '{"id":"${id}"}')
		assert is_error && text.contains(reason), text
	}
	assert rec.calls.len == 0
	rec.allow = false
	text, is_error := call(ctx, 'ui_activate', '{"id":"go"}')
	assert is_error && text.contains('declined') && rec.calls == ['action submit']
	nil_text, nil_error := call(AppContext{ root: fixture() }, 'ui_activate', '{"id":"go"}')
	assert nil_error && nil_text.contains('declined')
}

// LiveControls stands in for the state a backend keeps outside the tree.
@[heap]
struct LiveControls {
mut:
	texts   map[string]string
	values  map[string]f64
	checked map[string]bool
	reads   []string
	events  []string
}

fn live_ctx(mut live LiveControls) AppContext {
	return AppContext{
		root:           ui.Element{
			kind:     .view
			id:       'form'
			children: [
				ui.Element{ kind: .text_field, id: 'user', text: 'declared' },
				ui.Element{ kind: .text_field, id: 'pass', secure: true, text: 'declared' },
				ui.Element{ kind: .text_field, id: 'twin' },
				ui.Element{
					kind:     .view
					hidden:   true
					children: [
						ui.Element{ kind: .text_field, id: 'twin', secure: true },
						ui.Element{ kind: .text_field, id: 'unmounted', text: 'kept' },
					]
				},
				ui.dropdown('size', 'S', [
					'S',
					'M',
				], ui.Rect{}, ui.BoxStyle{}, ui.TextStyle{}),
				ui.slider(id: 'vol', value: 5),
				ui.switch_control(id: 'wifi', action_id: 'wifi_changed'),
				ui.toggle_button(
					id:                 'left'
					title:              'Left'
					group:              'align'
					allow_no_selection: false
				),
			]
		}
		live_text:      fn [mut live] (id string) string {
			live.reads << id
			return live.texts[id]
		}
		live_value:     fn [mut live] (id string) f64 {
			return live.values[id]
		}
		live_checked:   fn [mut live] (id string) bool {
			return live.checked[id]
		}
		on_set_text:    fn [mut live] (id string, text string) bool {
			live.texts[id] = text
			return true
		}
		on_set_checked: fn [mut live] (id string, checked bool) bool {
			live.checked[id] = checked
			return true
		}
		on_action:      fn [mut live] (id string) bool {
			live.events << '${id} ${live.checked['wifi']} ${live.texts['size']}'
			return true
		}
	}
}

fn test_replies_show_live_state() {
	mut live := &LiveControls{
		texts:   {
			'user':      'typed'
			'pass':      'hunter2'
			'twin':      'hunter2'
			'unmounted': ''
			'size':      'M'
		}
		values:  {
			'vol': 7.5
		}
		checked: {
			'wifi': true
		}
	}
	ctx := live_ctx(mut live)
	find := fn [ctx] (id string) ElementSummary {
		return find_elements(ctx.tree(), id: id, include_hidden: true)[0]
	}
	assert find('user').text == 'typed'
	assert find('size').text == 'M' && find('size').options == ['S', 'M']
	assert find('vol').slider_value == 7.5 && find('vol').value == '7.5'
	assert find('wifi').checked && find('wifi').value == 'on'
	assert !find('left').checked && find('left').value == 'released'
	assert find('unmounted').text == 'kept'
	// Neither a secure field nor a plain element sharing its id is ever read.
	text, _ := call(ctx, 'ui_tree', '{"include_hidden":true}')
	assert !text.contains('hunter2')
	assert 'pass' !in live.reads && 'twin' !in live.reads
	assert call_ok(ctx, 'ui_set_text', '{"id":"user","text":"set"}')
	assert find('user').text == 'set'
	found, _ := call(ctx, 'ui_find', '{"text_contains":"declared"}')
	assert found == '[]'
}

fn test_activate_toggles_before_the_action() {
	mut live := &LiveControls{}
	ctx := live_ctx(mut live)
	live.texts['size'] = 'S'
	assert call_ok(ctx, 'ui_activate', '{"id":"wifi"}')
	assert call_ok(ctx, 'ui_activate', '{"id":"wifi"}')
	assert live.events == ['wifi_changed true S', 'wifi_changed false S']
	// A group that needs a selection keeps its pressed member pressed.
	for _ in 0 .. 2 {
		assert call_ok(ctx, 'ui_activate', '{"id":"left"}')
		assert live.checked['left']
	}
	live.events.clear()
	for partial in [AppContext{ ...ctx, on_set_checked: unsafe { nil } },
		AppContext{ ...ctx, live_checked: unsafe { nil } }] {
		text, is_error := call(partial, 'ui_activate', '{"id":"wifi"}')
		assert is_error && text.contains('cannot toggle'), text
	}
	assert live.events.len == 0 && !live.checked['wifi']
}

fn test_select() {
	mut live := &LiveControls{}
	ctx := live_ctx(mut live)
	assert call_ok(ctx, 'ui_select', '{"id":"size","option":"M"}')
	assert live.events == ['size false M']
	for tool, args in {
		'ui_activate': '{"id":"size"}'
		'ui_select':   '{"id":"size","option":"XL"}'
	} {
		_, is_error := call(ctx, tool, args)
		assert is_error, tool
	}
	text, is_error := call(ctx, 'ui_select', '{"id":"user","option":"M"}')
	assert is_error && text.contains('is not a dropdown')
	_, no_action := call(AppContext{ ...ctx, on_action: unsafe { nil } }, 'ui_select', '{"id":"size","option":"S"}')
	assert no_action && live.texts['size'] == 'M' && live.events.len == 1
}

fn test_set_text() {
	mut rec := &Recorder{}
	ctx := recording_ctx(mut rec)
	assert call_ok(ctx, 'ui_set_text', '{"id":"user","text":"bob"}')
	assert call_ok(ctx, 'ui_set_text', '{"id":"pass","text":"s3cret"}')
	assert rec.calls == ['text user bob', 'text pass s3cret']
	rec.calls.clear()
	for id, reason in {
		'nope':         'no element has id'
		'hidden_pass':  'is hidden'
		'locked_field': 'is disabled'
		'go':           'is not a text field or area'
		'vol':          'is not a text field or area'
		'notes':        'is read-only'
	} {
		text, is_error := call(ctx, 'ui_set_text', '{"id":"${id}","text":"x"}')
		assert is_error && text.contains(reason), text
	}
	assert rec.calls.len == 0
	rec.allow = false
	_, declined := call(ctx, 'ui_set_text', '{"id":"user","text":"x"}')
	assert declined && rec.calls == ['text user x']
	_, nil_error := call(AppContext{ root: fixture() }, 'ui_set_text', '{"id":"user","text":"x"}')
	assert nil_error
}

fn test_set_value() {
	mut rec := &Recorder{}
	ctx := recording_ctx(mut rec)
	for value in ['7.5', '0', '10', '5'] {
		assert call_ok(ctx, 'ui_set_value', '{"id":"vol","value":${value}}')
	}
	assert rec.calls == ['value vol 7.5', 'value vol 0.0', 'value vol 10.0', 'value vol 5.0']
	rec.calls.clear()
	for args, reason in {
		'{"id":"nope","value":1}':          'no element has id'
		'{"id":"locked_slider","value":1}': 'is disabled'
		'{"id":"user","value":1}':          'is not a slider'
		'{"id":"vol","value":10.5}':        'only takes 0.0..10.0'
		'{"id":"vol","value":-1e-9}':       'only takes 0.0..10.0'
		// ui pins an inverted slider at min_value, but no value is valid for it.
		'{"id":"odd","value":10}':          'NaN or unordered bounds 10.0..0.0'
		'{"id":"odd","value":0}':           'NaN or unordered bounds 10.0..0.0'
	} {
		text, is_error := call(ctx, 'ui_set_value', args)
		assert is_error && text.contains(reason), text
	}
	// JSON cannot carry NaN or infinity, so the finite check is reached directly.
	for value in [math.nan(), math.inf(1), math.inf(-1)] {
		text, is_error := act(ctx, 'ui_set_value', 'vol', '', value)
		assert is_error && text.contains('non-finite'), text
	}
	hidden := AppContext{
		root:         ui.Element{
			kind:     .view
			hidden:   true
			children: [ui.Element{
				kind: .slider
				id:   's'
			}]
		}
		on_set_value: ctx.on_set_value
	}
	text, is_error := call(hidden, 'ui_set_value', '{"id":"s","value":1}')
	assert is_error && text.contains('is hidden')
	assert rec.calls.len == 0
	rec.allow = false
	_, declined := call(ctx, 'ui_set_value', '{"id":"vol","value":1}')
	assert declined && rec.calls == ['value vol 1.0']
	_, nil_error := call(AppContext{ root: fixture() }, 'ui_set_value', '{"id":"vol","value":1}')
	assert nil_error
}

// slider_call sends value to a lone slider declared with the given bounds.
fn slider_call(ctx AppContext, min f64, max f64, value string) (string, bool) {
	root := ui.slider(id: 's', min: min, max: max)
	return call(AppContext{ root: root, on_set_value: ctx.on_set_value }, 'ui_set_value',
		'{"id":"s","value":${value}}')
}

fn test_set_value_refuses_nan_or_unordered_slider_bounds() {
	mut rec := &Recorder{}
	ctx := recording_ctx(mut rec)
	// NaN bounds make ui.slider_clamped_value echo 5 back unchanged, so the
	// bounds themselves must be refused before the callback can run.
	for bounds in [[math.nan(), math.inf(1)], [0.0, math.nan()], [math.nan(), math.nan()]] {
		text, is_error := slider_call(ctx, bounds[0], bounds[1], '5')
		assert is_error && text.contains('NaN or unordered bounds'), text
	}
	assert rec.calls.len == 0
	// Ordered ranges still work when unbounded, infinite at both ends, or degenerate.
	for bounds in [[0.0, math.inf(1)], [math.inf(-1), math.inf(1)], [5.0, 5.0]] {
		text, is_error := slider_call(ctx, bounds[0], bounds[1], '5')
		assert !is_error && text == 'ok', text
	}
	assert rec.calls == ['value s 5.0', 'value s 5.0', 'value s 5.0']
	rec.calls.clear()
	text, is_error := slider_call(ctx, 0, math.inf(1), '-1')
	assert is_error && text.contains('only takes 0.0..+inf'), text
	assert rec.calls.len == 0
}

fn test_focus() {
	mut rec := &Recorder{}
	ctx := recording_ctx(mut rec)
	assert call_ok(ctx, 'ui_focus', '{"id":"user"}')
	assert rec.calls == ['focus user']
	rec.calls.clear()
	for id, reason in {
		'nope':       'no element has id'
		'secret_btn': 'is hidden'
		'locked_btn': 'is disabled'
		'title':      'is not interactive'
		'plain':      'is not interactive'
	} {
		text, is_error := call(ctx, 'ui_focus', '{"id":"${id}"}')
		assert is_error && text.contains(reason), text
	}
	assert rec.calls.len == 0
	rec.allow = false
	_, declined := call(ctx, 'ui_focus', '{"id":"user"}')
	assert declined && rec.calls == ['focus user']
	_, nil_error := call(AppContext{ root: fixture() }, 'ui_focus', '{"id":"user"}')
	assert nil_error
	// Only on_action gets action_id, as the window's EventFn does; the other
	// callbacks get the element id, the key ui.set_text, ui.slider_value and ui.focus take.
	keyed := AppContext{
		...ctx
		root: ui.Element{
			kind:     .view
			children: [ui.Element{
				kind:      .text_field
				id:        'field'
				action_id: 'edit'
			}, ui.Element{
				kind:      .slider
				id:        'volume'
				action_id: 'adjust'
				max_value: 10
			}]
		}
	}
	rec.calls.clear()
	rec.allow = true
	assert call_ok(keyed, 'ui_set_text', '{"id":"field","text":"x"}')
	assert call_ok(keyed, 'ui_focus', '{"id":"field"}')
	assert call_ok(keyed, 'ui_set_value', '{"id":"volume","value":1}')
	assert call_ok(keyed, 'ui_activate', '{"id":"field"}')
	assert rec.calls == ['text field x', 'focus field', 'value volume 1.0', 'action edit']
}

fn test_build_wins_over_root() {
	ctx := AppContext{
		root:     fixture()
		build:    fn () ui.Element {
			return ui.Element{
				kind:     .screen
				id:       'built'
				children: [ui.Element{
					kind: .button
					id:   'fresh'
				}]
			}
		}
		on_focus: fn (id string) bool {
			return id == 'fresh'
		}
	}
	text, _ := call(ctx, 'ui_tree', '{}')
	assert text.contains('"built"') && !text.contains('"form"')
	assert call_ok(ctx, 'ui_focus', '{"id":"fresh"}')
	_, missing := call(ctx, 'ui_focus', '{"id":"user"}')
	assert missing
}

fn test_resources() {
	ctx := AppContext{
		root: fixture()
	}
	list := rpc(ctx, '{"jsonrpc":"2.0","id":1,"method":"resources/list"}')
	resources := get(get(list, 'result').as_map(), 'resources').as_array()
	assert resources.map(get(it.as_map(), 'uri').str()) == ['ui://tree', 'ui://interactive']
	for uri in ['ui://tree', 'ui://interactive'] {
		reply := rpc(ctx, '{"jsonrpc":"2.0","id":2,"method":"resources/read","params":{"uri":"${uri}"}}')
		contents := get(get(reply, 'result').as_map(), 'contents').as_array()
		assert contents.len == 1
		item := contents[0].as_map()
		assert get(item, 'uri').str() == uri
		assert get(item, 'mimeType').str() == 'application/json'
		text := get(item, 'text').str()
		decoded := json2.decode[json2.Any](text) or { panic(err) }
		if uri == 'ui://interactive' {
			assert ids(decoded) == ['user', 'pass', 'go', 'notes', 'vol', 'odd', 'agree', 'locked_btn',
				'locked_field', 'locked_slider', 'dup', 'tap', 'pic', 'sw']
		} else {
			assert get(decoded.as_map(), 'id').str() == 'root'
		}
		assert !text.contains('hunter2') && !text.contains('secret_btn')
	}
	// A hidden root exposes null via both ui://tree and ui_tree (unless include_hidden is true).
	hidden_ctx := AppContext{
		root: ui.Element{
			kind:   .label
			hidden: true
			text:   'hidden-canary'
		}
	}
	hidden_reply := rpc(hidden_ctx, '{"jsonrpc":"2.0","id":4,"method":"resources/read","params":{"uri":"ui://tree"}}')
	hidden_text := get(get(get(hidden_reply, 'result').as_map(), 'contents').as_array()[0].as_map(),
		'text').str()
	assert hidden_text == 'null' && !hidden_text.contains('hidden-canary')
	tool_hidden, tool_hidden_err := call(hidden_ctx, 'ui_tree', '{}')
	assert !tool_hidden_err && tool_hidden == 'null' && !tool_hidden.contains('hidden-canary')
	tool_shown, tool_shown_err := call(hidden_ctx, 'ui_tree', '{"include_hidden":true}')
	assert !tool_shown_err && tool_shown.contains('hidden-canary')
	// Unknown resource URIs return -32002 without invoking build.
	mut rec := &Recorder{}
	counted_ctx := AppContext{
		build: fn [mut rec] () ui.Element {
			rec.calls << 'build'
			return fixture()
		}
	}
	assert error_code(rpc(counted_ctx, '{"jsonrpc":"2.0","id":3,"method":"resources/read","params":{"uri":"ui://nope"}}')) == -32002
	assert rec.calls.len == 0
	for params in ['{}', '{"uri":1}'] {
		reply := rpc(ctx, '{"jsonrpc":"2.0","id":3,"method":"resources/read","params":${params}}')
		assert error_code(reply) == -32602, params
	}
}

fn test_stdio_framing() {
	framed := split_framed_lines('{"a":1}\n{"b":\r\n{"c"')
	assert framed.lines == ['{"a":1}', '{"b":']
	assert framed.remainder == '{"c"'
	assert split_framed_lines('partial') == FramedChunk{
		remainder: 'partial'
	}
	assert split_framed_lines('') == FramedChunk{}
	assert split_framed_lines('\n') == FramedChunk{
		lines: ['']
	}
	// Each line loses one CR, the one its CRLF ending brought; any other CR is content.
	assert split_framed_lines('x\r\r\n\r\n').lines == ['x\r', '']
	// A message split across reads is answered once the line completes.
	first := split_framed_lines('{"jsonrpc":"2.0","id":1,')
	second := split_framed_lines(first.remainder + '"method":"ping"}\n')
	assert first.lines.len == 0 && second.lines.len == 1 && second.remainder == ''
	ctx := AppContext{
		root: fixture()
	}
	assert handle_message(second.lines[0], ctx) == '{"jsonrpc":"2.0","id":1,"result":{}}'
	batch := '{"jsonrpc":"2.0","id":1,"method":"ping"}\r\n\n  \n' +
		'{"jsonrpc":"2.0","method":"notifications/initialized"}\n' +
		'{"jsonrpc":"2.0","id":"b","method":"ping"}'
	assert handle_stdio_batch(batch, ctx) == '{"jsonrpc":"2.0","id":1,"result":{}}\n{"jsonrpc":"2.0","id":"b","result":{}}\n'
	assert handle_stdio_batch('', ctx) == ''
	assert handle_stdio_batch('bad\n', ctx).count('\n') == 1
}

fn test_stdio_batch_limits() {
	mut rec := &Recorder{}
	ctx := recording_ctx(mut rec)
	activate := '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"ui_activate","arguments":{"id":"go"}}}\n'
	assert handle_stdio_batch('\n'.repeat(4095) + activate, ctx).count('\n') == 1
	assert rec.calls.len == 1
	rec.calls.clear()
	for batch in ['\n'.repeat(4096) + activate, activate.repeat(4097),
		activate + ' '.repeat(4 * 1024 * 1024)] {
		out := handle_stdio_batch(batch, ctx)
		assert out.count('\n') == 1 && out.contains('-32600') && out.contains('"id":null')
	}
	// An unterminated final line counts as a line. The tail is a valid request,
	// so only the line cap can turn it into a refusal that runs nothing.
	tail := handle_stdio_batch('\n'.repeat(4096) + activate.trim_right('\n'), ctx)
	assert tail.count('\n') == 1 && tail.contains('-32600') && tail.contains('"id":null')
	assert rec.calls.len == 0
	// Four 1 MiB lines make a batch of exactly 4 MiB, which is answered in full;
	// one more byte, even a blank one, refuses the batch.
	ping := '{"jsonrpc":"2.0","id":1,"method":"ping"'
	record := ping + ' '.repeat(1024 * 1024 - ping.len - 2) + '}\n'
	assert record.len == 1024 * 1024
	assert handle_stdio_batch(record.repeat(4), ctx) == '{"jsonrpc":"2.0","id":1,"result":{}}\n'.repeat(4)
	over := handle_stdio_batch(record.repeat(4) + ' ', ctx)
	assert over.count('\n') == 1 && over.contains('-32600') && over.contains('"id":null')
}

fn test_exponent_overflow_never_dispatches_slider_action() {
	mut rec := &Recorder{}
	ctx := recording_ctx(mut rec)
	head := '{"jsonrpc":"2.0","method":"tools/call","params":{"name":"ui_set_value","arguments":{"id":"vol","value":'
	tail := '}},"id":0E+000100000000}'
	huge := '1' + '0'.repeat(26) + 'E+0002147483639'
	bad := handle_message(head + huge + tail, ctx)
	assert bad.starts_with('{"jsonrpc":"2.0","id":0E+000100000000,"error":{"code":-32700,')
	assert rec.calls.len == 0

	ok := handle_message(head + '0E+0002147483639' + tail, ctx)
	assert ok.starts_with('{"jsonrpc":"2.0","id":0E+000100000000,"result":')
	assert rec.calls == ['value vol 0.0']
}
