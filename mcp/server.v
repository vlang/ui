module mcp

import math
import x.json2
import ui

// AppContext callbacks receive ids so the app remains the only writer.
// A nil callback or a false return refuses the action.
pub struct AppContext {
pub:
	root           ui.Element
	build          fn () ui.Element         = unsafe { nil } // when set, wins over root
	server_name    string                   = 'ui-mcp'
	server_version string                   = '0.1.0'
	on_action      fn (string) bool         = unsafe { nil } // action_id, else id, as the EventFn gets
	on_set_text    fn (string, string) bool = unsafe { nil } // id, the key of ui.set_text
	on_set_value   fn (string, f64) bool    = unsafe { nil } // id, the key of ui.set_slider_value
	on_focus       fn (string) bool         = unsafe { nil } // id, the key of ui.focus
	on_set_checked fn (string, bool) bool   = unsafe { nil } // id, the key of ui.set_control_checked
	// Readers of live state, which a user may have changed since the tree was
	// declared. A nil reader leaves the declared state in the replies. They are
	// never asked about a secure element or an id one shares.
	live_text    fn (string) string = unsafe { nil } // ui.text
	live_value   fn (string) f64    = unsafe { nil } // ui.slider_value
	live_checked fn (string) bool   = unsafe { nil } // ui.control_checked
}

pub struct FramedChunk {
pub:
	lines     []string
	remainder string
}

struct ToolArg {
	name     string
	kind     string
	required bool
}

struct Tool {
	name  string
	about string
	args  []ToolArg
}

const max_batch_bytes = 4 * 1024 * 1024
const max_batch_lines = 4096
const root_error = 'message root must be an object' // the guard's one refusal of valid JSON
const id_arg = ToolArg{'id', 'string', true}
const resource_list = '{"resources":[{"uri":"ui://tree","name":"tree","mimeType":"application/json"},{"uri":"ui://interactive","name":"interactive","mimeType":"application/json"}]}'

// One table drives both tools/list and argument checking, so the schema a
// client reads is the schema the server enforces.
const tools = [
	Tool{'ui_tree', 'Return the semantic UI tree as JSON.', [ToolArg{'include_hidden', 'boolean', false}]},
	Tool{'ui_find', 'Return a JSON array of elements matching every given filter; text_contains ignores case.', [
		ToolArg{'id', 'string', false},
		ToolArg{'kind', 'string', false},
		ToolArg{'role', 'string', false},
		ToolArg{'text_contains', 'string', false},
		ToolArg{'interactive_only', 'boolean', false},
		ToolArg{'include_hidden', 'boolean', false},
	]},
	Tool{'ui_activate', 'Activate a visible, enabled element as a click would. Dropdowns need ui_select instead.', [id_arg]},
	Tool{'ui_select', 'Choose one of the options of a dropdown.', [
		id_arg,
		ToolArg{'option', 'string', true},
	]},
	Tool{'ui_set_text', 'Replace the text of an editable text field or area.', [
		id_arg,
		ToolArg{'text', 'string', true},
	]},
	Tool{'ui_set_value', 'Set a slider with ordered, non-NaN bounds to a value within its range.', [
		id_arg,
		ToolArg{'value', 'number', true},
	]},
	Tool{'ui_focus', 'Move keyboard focus to a visible, enabled element.', [id_arg]},
]!

// handle_message answers one JSON-RPC message and returns '' when no reply is
// due. Notifications never run tools: an action whose outcome nobody can see
// is not one a client should be able to trigger.
pub fn handle_message(raw string, ctx &AppContext) string {
	spans, decoder := scan_json_object(raw, JsonLimits{}) or {
		root := err.msg().starts_with(root_error)
		kind := if root { 'Invalid Request' } else { 'Parse error' }
		return fail('null', if root { -32600 } else { -32700 }, '${kind}: ${err.msg()}')
	}
	span := spans['id'] or { Span{} }
	id := if 'id' in spans { raw[span.start..span.end] } else { '' }
	if id != '' && id[0] != `"` && !is_integer_number(decoder[span.start..span.end].trim_space()) {
		return fail('null', -32600, 'Invalid Request: id must be a string or integer')
	}
	if id == '' && is_valid_notification(raw, spans) { return '' }
	reply_id := if id == '' { 'null' } else { id }
	msg := json2.decode[json2.Any](decoder) or {
		return fail(reply_id, -32700, 'Parse error: ${err.msg()}')
	}
	obj := msg.as_map()
	method_any := obj['method'] or { json2.null }
	method := string_of(method_any) or { '' }
	version := string_of(obj['jsonrpc'] or { json2.null }) or { '' }
	params := obj['params'] or { json2.Any(map[string]json2.Any{}) }
	structured := params is map[string]json2.Any || params is []json2.Any
	if method_any !is string || version != '2.0' || !structured {
		return fail(reply_id, -32600, 'Invalid Request: needs jsonrpc "2.0", a method string, and object or array params')
	}
	if params !is map[string]json2.Any {
		return fail(id, -32602, 'Invalid params: params must be an object')
	}
	if method in ['tools/list', 'resources/list'] && 'cursor' in params.as_map() {
		return fail(id, -32602, 'Invalid params: lists come whole with no nextCursor, so no cursor is valid')
	}
	return match method {
		'initialize' { initialize_reply(id, params.as_map(), ctx) }
		'ping' { reply(id, '{}') }
		'tools/list' { reply(id, tools_list()) }
		'tools/call' { call_tool(id, params.as_map(), ctx) }
		'resources/list' { reply(id, resource_list) }
		'resources/read' { read_resource(id, params.as_map(), ctx) }
		else { fail(id, -32601, 'Method not found: ${method}') }
	}
}

fn tools_list() string {
	mut items := []string{}
	for t in tools {
		props := t.args.map('"${it.name}":{"type":"${it.kind}"}').join(',')
		required := t.args.filter(it.required).map('"${it.name}"').join(',')
		items << '{"name":"${t.name}","description":${jstr(t.about)},"inputSchema":{"type":"object","properties":{${props}},"required":[${required}],"additionalProperties":false}}'
	}
	return '{"tools":[${items.join(',')}]}'
}

fn call_tool(id string, params map[string]json2.Any, ctx &AppContext) string {
	name := string_of(params['name'] or { json2.null }) or { '' }
	raw_args := params['arguments'] or { json2.Any(map[string]json2.Any{}) }
	tool := tools.filter(it.name == name)
	if tool.len == 0 || raw_args !is map[string]json2.Any {
		return fail(id, -32602, 'Invalid params: needs a known tool name and an arguments object')
	}
	args := raw_args.as_map()
	check_args(tool[0], args) or { return fail(id, -32602, 'Invalid params: ${err.msg()}') }
	str := fn [args] (key string) string {
		return string_of(args[key] or { json2.null }) or { '' }
	}
	flag := fn [args] (key string) bool {
		val := args[key] or { json2.Any(false) }
		return val is bool && val
	}
	text, is_error := match name {
		'ui_tree' {
			tree_json(ctx.tree(), flag('include_hidden')), false
		}
		'ui_find' {
			summaries_json(find_elements(ctx.tree(),
				id:               str('id')
				kind:             str('kind')
				role:             str('role')
				text_contains:    str('text_contains')
				interactive_only: flag('interactive_only')
				include_hidden:   flag('include_hidden')
			)), false
		}
		else {
			text_arg := if name == 'ui_select' { 'option' } else { 'text' }
			act(ctx, name, str('id'), str(text_arg), number_of(args['value'] or { json2.null }) or { 0 })
		}
	}
	return reply(id, '{"content":[{"type":"text","text":${jstr(text)}}],"isError":${is_error}}')
}

fn check_args(tool Tool, args map[string]json2.Any) ! {
	for key, val in args {
		arg := tool.args.filter(it.name == key)
		if arg.len == 0 { return error('${tool.name} has no argument `${key}`') }
		ok := match arg[0].kind {
			'string' { val is string }
			'boolean' { val is bool }
			else { number_of(val) != none }
		}
		if !ok { return error('`${key}` must be a ${arg[0].kind}') }
	}
	for arg in tool.args {
		if arg.required && arg.name !in args {
			return error('${tool.name} requires `${arg.name}`')
		}
	}
}

// act targets the first visible element with the id, else the first hidden
// one, so a hidden duplicate is reported as hidden rather than as missing.
fn act(ctx &AppContext, tool string, id string, text string, value f64) (string, bool) {
	found := if id == '' {
		[]ElementSummary{}
	} else {
		find_elements(ctx.tree(), id: id, include_hidden: true)
	}
	if found.len == 0 { return 'no element has id `${id}`', true }
	visible := found.filter(!it.hidden)
	el := if visible.len > 0 { visible[0] } else { found[0] }
	if el.hidden { return 'element `${id}` is hidden', true }
	if !el.enabled { return 'element `${id}` is disabled', true }
	if tool in ['ui_activate', 'ui_focus'] && !el.interactive {
		return 'element `${id}` is not interactive', true
	}
	if tool == 'ui_activate' {
		if el.kind == 'dropdown' {
			return 'element `${id}` is a dropdown: choose an option with ui_select', true
		}
		if el.is_checkable() { return toggle(ctx, el) }
	}
	if tool == 'ui_select' {
		if el.kind != 'dropdown' { return 'element `${id}` is not a dropdown', true }
		if text !in el.options { return 'element `${id}` has no such option', true }
	}
	if tool == 'ui_set_text' {
		if el.kind !in ['text_field', 'text_area'] {
			return 'element `${id}` is not a text field or area', true
		}
		if el.readonly { return 'element `${id}` is read-only', true }
	}
	if tool == 'ui_set_value' {
		if el.kind != 'slider' { return 'element `${id}` is not a slider', true }
		if !math.is_finite(value) { return 'element `${id}` cannot take a non-finite value', true }
		// NaN fails every comparison, so slider_clamped_value would echo any value; an
		// inverted range pins the slider at min. Ordered infinite bounds (0..+inf) work.
		if math.is_nan(el.min_value) || math.is_nan(el.max_value) || el.min_value > el.max_value {
			return 'element `${id}` has NaN or unordered bounds ${el.min_value}..${el.max_value}', true
		}
		if ui.slider_clamped_value(value, el.min_value, el.max_value) != value {
			return 'element `${id}` only takes ${el.min_value}..${el.max_value}', true
		}
	}
	accepted := match tool {
		'ui_activate' { ctx.on_action != unsafe { nil } && ctx.on_action(el.action_id) }
		// Handlers read the selection with ui.text, so it changes before the action fires.
		'ui_select' {
			ctx.on_set_text != unsafe { nil } && ctx.on_action != unsafe { nil }
				&& ctx.on_set_text(el.id, text) && ctx.on_action(el.action_id)
		}
		'ui_set_text' { ctx.on_set_text != unsafe { nil } && ctx.on_set_text(el.id, text) }
		'ui_set_value' { ctx.on_set_value != unsafe { nil } && ctx.on_set_value(el.id, value) }
		else { ctx.on_focus != unsafe { nil } && ctx.on_focus(el.id) }
	}
	return if accepted { 'ok' } else { 'the application declined ${tool} on `${id}`' }, !accepted
}

// toggle changes the live state before the action fires, as a click does:
// handlers read it with ui.switch_active or ui.toggle_button_pressed. Without
// the callbacks for that it refuses, since the handler would see no change.
fn toggle(ctx &AppContext, el ElementSummary) (string, bool) {
	if ctx.live_checked == unsafe { nil } || ctx.on_set_checked == unsafe { nil } {
		return 'the application cannot toggle `${el.id}`: it sets no live_checked or on_set_checked', true
	}
	checked := !el.checked || el.stays_pressed
	accepted := ctx.on_action != unsafe { nil } && ctx.on_set_checked(el.id, checked)
		&& ctx.on_action(el.action_id)
	return if accepted { 'ok' } else { 'the application declined ui_activate on `${el.id}`' }, !accepted
}

// is_integer_number reads the digits exactly, with no f64 rounding: JSON Schema counts 1.0 and 1e3 as integers.
fn is_integer_number(tok string) bool {
	t := tok.to_lower()
	m := t.all_before('e').trim_left('-')
	digits := m.replace('.', '')
	point := f64(m.all_before('.').len) + if t.contains('e') { t.all_after('e').f64() } else { 0 }
	return (tok[0] == `-` || tok[0].is_digit()) && digits[int(math.clamp(point, 0, digits.len))..].trim_left('0') == ''
}

fn is_valid_notification(raw string, spans map[string]Span) bool {
	jspan := spans['jsonrpc'] or { return false }
	mspan := spans['method'] or { return false }
	ver := json2.decode[string](raw[jspan.start..jspan.end]) or { return false }
	params := if pspan := spans['params'] { raw[pspan.start] } else { `{` }
	return ver == '2.0' && raw[mspan.start] == `"` && params in [`{`, `[`]
}

fn initialize_reply(id string, params map[string]json2.Any, ctx &AppContext) string {
	pv := params['protocolVersion'] or { json2.null }
	caps := params['capabilities'] or { json2.null }
	info := params['clientInfo'] or { json2.null }
	if pv !is string || caps !is map[string]json2.Any || info !is map[string]json2.Any {
		return fail(id, -32602, 'Invalid params: initialize requires protocolVersion, capabilities, and clientInfo')
	}
	ci := info.as_map()
	if (ci['name'] or { json2.null }) !is string || (ci['version'] or { json2.null }) !is string {
		return fail(id, -32602, 'Invalid params: clientInfo requires name and version strings')
	}
	return reply(id, '{"protocolVersion":"2024-11-05","capabilities":{"tools":{"listChanged":false},"resources":{"listChanged":false}},"serverInfo":{"name":${jstr(ctx.server_name)},"version":${jstr(ctx.server_version)}}}')
}

fn tree_json(root ui.Element, include_hidden bool) string {
	if root.hidden && !include_hidden { return 'null' }
	return json2.Any(snapshot_tree(root, include_hidden).to_json()).json_str()
}

fn read_resource(id string, params map[string]json2.Any, ctx &AppContext) string {
	uri := string_of(params['uri'] or { json2.null }) or { return fail(id, -32602, 'Invalid params: uri must be a string') }
	if uri !in ['ui://tree', 'ui://interactive'] {
		return fail(id, -32002, 'Resource not found: ${uri}')
	}
	text := if uri == 'ui://tree' {
		tree_json(ctx.tree(), false)
	} else {
		summaries_json(find_elements(ctx.tree(), interactive_only: true))
	}
	return reply(id, '{"contents":[{"uri":${jstr(uri)},"mimeType":"application/json","text":${jstr(text)}}]}')
}

// split_framed_lines cuts a stdio chunk into complete lines; remainder holds any partial tail.
pub fn split_framed_lines(chunk string) FramedChunk {
	end := chunk.last_index_u8(`\n`)
	return FramedChunk{
		lines:     if end < 0 {
			[]string{}
		} else {
			chunk[..end].split('\n').map(it.trim_string_right('\r'))
		}
		remainder: chunk[end + 1..]
	}
}

// handle_stdio_batch answers newline-delimited messages, treating an
// unterminated last line as complete. Oversized batches are refused before splitting.
pub fn handle_stdio_batch(input string, ctx &AppContext) string {
	has_tail := input != '' && input[input.len - 1] != `\n`
	// The byte check short-circuits, so an oversized batch is never scanned for lines.
	if input.len > max_batch_bytes || input.count('\n') + int(has_tail) > max_batch_lines {
		return fail('null', -32600, 'Invalid Request: batch exceeds ${max_batch_bytes} bytes or ${max_batch_lines} lines') +
			'\n'
	}
	framed := split_framed_lines(input)
	mut lines := framed.lines.clone()
	lines << framed.remainder // the unterminated last line; the filter below drops an empty one
	mut out := []string{}
	for line in lines.filter(it.trim_space() != '') {
		response := handle_message(line, ctx)
		out << if response == '' { '' } else { response + '\n' }
	}
	return out.join('')
}

fn (ctx &AppContext) tree() ui.Element {
	root := if ctx.build != unsafe { nil } { ctx.build() } else { ctx.root }
	mut secure := map[string]bool{}
	collect_secure_ids(root, mut secure)
	return ctx.with_live_state(root, secure)
}

fn collect_secure_ids(el ui.Element, mut secure map[string]bool) {
	if el.secure { secure[el.id] = true }
	for child in el.children {
		collect_secure_ids(child, mut secure)
	}
}

// with_live_state replaces declared control state with what the controls show.
// Hidden subtrees keep theirs, as a backend may not have mounted them.
fn (ctx &AppContext) with_live_state(el ui.Element, secure map[string]bool) ui.Element {
	if el.hidden { return el }
	mut text := el.text
	mut slider_value := el.value
	mut checked := el.checked
	mut spoken := el.accessibility_value
	if el.id != '' && el.id !in secure {
		if el.kind in [.text_field, .text_area, .dropdown] && ctx.live_text != unsafe { nil } {
			text = ctx.live_text(el.id)
		} else if el.kind == .slider && ctx.live_value != unsafe { nil } {
			slider_value = ctx.live_value(el.id)
			if slider_value != el.value && spoken != '' {
				spoken = slider_value.str().trim_string_right('.0')
			}
		} else if el.kind in [.checkbox, .switch_control, .toggle_button] && ctx.live_checked != unsafe { nil } {
			checked = ctx.live_checked(el.id)
			if checked != el.checked && spoken != '' {
				// The words ui.checkbox, ui.switch_control and ui.toggle_button declare.
				spoken = match el.kind {
					.checkbox {
						if checked { 'checked' } else { 'unchecked' }
					}
					.switch_control {
						if checked { 'on' } else { 'off' }
					}
					else {
						if checked { 'pressed' } else { 'released' }
					}
				}
			}
		}
	}
	return ui.Element{
		...el
		text:                text
		value:               slider_value
		checked:             checked
		accessibility_value: spoken
		children:            el.children.map(ctx.with_live_state(it, secure))
	}
}

fn reply(id string, result string) string {
	return '{"jsonrpc":"2.0","id":${id},"result":${result}}'
}

fn fail(id string, code int, message string) string {
	return '{"jsonrpc":"2.0","id":${id},"error":{"code":${code},"message":${jstr(message)}}}'
}

fn jstr(s string) string {
	return json2.Any(s).json_str()
}

fn string_of(a json2.Any) ?string {
	return if a is string { a } else { none }
}

fn number_of(a json2.Any) ?f64 {
	return match a {
		f64 { a }
		i64 { f64(a) }
		int { f64(a) }
		else { none }
	}
}
