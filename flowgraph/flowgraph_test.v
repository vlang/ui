module flowgraph

import x.json2

const not_constructed = 'flowgraph: construct the graph with new'
const bad_config = 'flowgraph: max_nodes or max_edges is out of range'
const node_taken = 'flowgraph: node id is already in use'
const nodes_full = 'flowgraph: the graph is full of nodes'
const edges_full = 'flowgraph: the graph is full of edges'
const edge_taken = 'flowgraph: edge id is already in use'
const missing_node = 'flowgraph: both nodes must be in the graph'
const self_loop = 'flowgraph: an edge must join two different nodes'
const no_port = 'flowgraph: no such output or input port'
const kind_mismatch = 'flowgraph: the port kinds do not match'
const already_joined = 'flowgraph: the ports are already connected'
const from_full = 'flowgraph: from_port is full'
const to_full = 'flowgraph: to_port is full'
const closes_cycle = 'flowgraph: edge creates a cycle'
const has_cycle = 'flowgraph: graph contains a cycle'
const unknown_node = 'flowgraph: node is not in the graph'
const overflow = 'flowgraph: the move would leave the i64 range'
const too_many_ports = 'flowgraph: a node has too many ports'
const bad_dir = 'flowgraph: port dir is invalid'
const negative_cap = 'flowgraph: port max_edges must not be negative'
const repeated_port = 'flowgraph: port ids repeat'
const bad_label = 'flowgraph: label needs 1 to 256 bytes of UTF-8 without controls'
// The 25 code points with the Unicode White_Space property.
const white_space = [u32(0x09), 0x0a, 0x0b, 0x0c, 0x0d, 0x20, 0x85, 0xa0, 0x1680, 0x2000, 0x2001,
	0x2002, 0x2003, 0x2004, 0x2005, 0x2006, 0x2007, 0x2008, 0x2009, 0x200a, 0x2028, 0x2029, 0x202f,
	0x205f, 0x3000]!
// The bidi formatting controls that Trojan Source uses to hide code.
const bidi_controls = [u32(0x061c), 0x200e, 0x200f, 0x202a, 0x202b, 0x202c, 0x202d, 0x202e, 0x2066,
	0x2067, 0x2068, 0x2069]!
// Neighbors of the refused code points and ranges, which every id and label accepts.
const accepted_neighbors = [u32(0x21), 0x7e, 0xa1, 0x061b, 0x061d, 0x167f, 0x1681, 0x1fff, 0x200b,
	0x200d, 0x2010, 0x2027, 0x2030, 0x205e, 0x2060, 0x2065, 0x206a, 0x2fff, 0x3001, 0xd7ff, 0xe000,
	0xfffd, 0x10000, 0x10ffff]!
const bad_utf8 = ['\x80', '\xbf', '\xc0\x80', '\xc1\xbf', '\xc2', '\xc2\x41', '\xe0\x80\x80', '\xe0\x9f\xbf',
	'\xe1\x80', '\xe1\x80\x41', '\xed\xa0\x80', '\xed\xbf\xbf', '\xf0\x80\x80\x80', '\xf0\x8f\xbf\xbf',
	'\xf0\x90\x80', '\xf1\x80\x80\x41', '\xf4\x90\x80\x80', '\xf5\x80\x80\x80', '\xf8\x90\x80\x80',
	'\xff']!
const from_ports = ['out', 'out', 'out', 'out', 'out', 'out', 'out', 'in']!
const to_ports = ['in', 'in', 'in', 'in', 'in', 'in', 'in', 'out']!
const kinds = ['a', 'a', 'b', '*']!
const caps = [0, 0, 1, 2]!

// Op is a call that changes a graph.
enum Op {
	add
	remove
	connect
	disconnect
	mark
	clear
	move
}

const all_ops = [Op.add, .remove, .connect, .disconnect, .mark, .clear, .move]!
// The mix of calls in the random test, weighted toward connect so that graphs fill up.
const op_mix = [Op.add, .add, .add, .remove, .connect, .connect, .connect, .connect, .connect,
	.disconnect, .mark, .mark, .clear, .move, .move]!
// Every refusal the random test has to reach, with the least number of times it must happen.
const refusal_floors = {
	node_taken:     1000
	missing_node:   600
	self_loop:      600
	nodes_full:     500
	no_port:        350
	edges_full:     300
	kind_mismatch:  300
	overflow:       240
	unknown_node:   150
	edge_taken:     150
	already_joined: 70
	closes_cycle:   35
	to_full:        20
	from_full:      20
}

fn bad_id(what string) string {
	return 'flowgraph: ${what} needs 1 to 128 bytes of UTF-8 without white space or controls'
}

fn inp(id string, kind string, max_edges int) Port {
	return Port{
		id:        id
		dir:       .input
		kind:      kind
		max_edges: max_edges
	}
}

fn outp(id string, kind string, max_edges int) Port {
	return Port{
		id:        id
		dir:       .output
		kind:      kind
		max_edges: max_edges
	}
}

// spec describes a node with the input port 'in' and the output port 'out', both of kind 'v'.
fn spec(id string) NodeInput {
	return NodeInput{
		id:    id
		label: 'Node ${id}'
		ports: [inp('in', 'v', 0), outp('out', 'v', 0)]
	}
}

fn link(id string, from_node string, from_port string, to_node string, to_port string) Edge {
	return Edge{
		id:        id
		from_node: from_node
		from_port: from_port
		to_node:   to_node
		to_port:   to_port
	}
}

// wire joins the port 'out' of from_node to the port 'in' of to_node.
fn wire(id string, from_node string, to_node string) Edge {
	return link(id, from_node, 'out', to_node, 'in')
}

// state shows every field, so that a failed call can be checked to change nothing.
fn state(g Graph) string {
	return '${g.initialized} ${g.cfg} ${g.node_recs} ${g.edge_recs} ${g.links}'
}

fn graph_with(cfg Config, ids []string) !Graph {
	mut g := new(cfg)!
	for id in ids {
		g.add_node(spec(id))!
	}
	return g
}

// base_graph has the nodes a, b and c, the edge ab from a to b, and a selected.
fn base_graph() !Graph {
	mut g := graph_with(Config{}, ['a', 'b', 'c'])!
	g.connect(wire('ab', 'a', 'b'))!
	g.set_selected('a', true)!
	return g
}

fn config_err(cfg Config) string {
	g := new(cfg) or { return err.msg() }
	return g.is_initialized().str()
}

fn add_err(mut g Graph, node NodeInput) string {
	g.add_node(node) or { return err.msg() }
	return ''
}

fn connect_err(mut g Graph, e Edge) string {
	g.connect(e) or { return err.msg() }
	return ''
}

fn refuse_add(mut g Graph, node NodeInput, want string) {
	before := state(g)
	got := add_err(mut g, node)
	assert got == want
	assert state(g) == before
}

fn refuse_connect(mut g Graph, e Edge, want string) {
	before := state(g)
	got := connect_err(mut g, e)
	assert got == want
	assert state(g) == before
}

fn remove_result(mut g Graph, id string) string {
	removed := g.remove_node(id) or { return err.msg() }
	return removed.str()
}

fn disconnect_result(mut g Graph, id string) string {
	removed := g.disconnect(id) or { return err.msg() }
	return removed.str()
}

fn select_result(mut g Graph, id string, selected bool) string {
	g.set_selected(id, selected) or { return err.msg() }
	return ''
}

fn clear_result(mut g Graph) string {
	count := g.clear_selection() or { return err.msg() }
	return count.str()
}

fn move_result(mut g Graph, dx i64, dy i64) string {
	count := g.move_selected(dx, dy) or { return err.msg() }
	return count.str()
}

fn topo_result(g Graph) string {
	order := g.topo_order() or { return err.msg() }
	return '${order}'
}

fn upstream_result(g Graph, id string) string {
	ids := g.upstream(id) or { return err.msg() }
	return '${ids}'
}

fn downstream_result(g Graph, id string) string {
	ids := g.downstream(id) or { return err.msg() }
	return '${ids}'
}

fn must_find(g Graph, id string) Node {
	return g.find_node(id) or { panic('${id} is missing') }
}

fn id_problem(id string) string {
	check_id('node id', id) or { return err.msg() }
	return ''
}

fn label_problem(label string) string {
	check_text('label', label, false) or { return err.msg() }
	return ''
}

// run makes one change that succeeds on base_graph.
fn run(mut g Graph, op Op) string {
	match op {
		.add {
			g.add_node(spec('d')) or { return err.msg() }
		}
		.remove {
			removed := g.remove_node('b') or { return err.msg() }
			if !removed {
				return 'b was not removed'
			}
		}
		.connect {
			g.connect(wire('bc', 'b', 'c')) or { return err.msg() }
		}
		.disconnect {
			removed := g.disconnect('ab') or { return err.msg() }
			if !removed {
				return 'ab was not removed'
			}
		}
		.mark {
			g.set_selected('c', true) or { return err.msg() }
		}
		.clear {
			count := g.clear_selection() or { return err.msg() }
			if count != 1 {
				return 'cleared ${count}'
			}
		}
		.move {
			count := g.move_selected(3, 4) or { return err.msg() }
			if count != 1 {
				return 'moved ${count}'
			}
		}
	}
	return ''
}

fn check_unusable(g Graph) {
	before := state(g)
	for op in all_ops {
		mut c := g
		got := run(mut c, op)
		assert got == not_constructed, '${op}'
		assert state(c) == before, '${op}'
	}
	assert topo_result(g) == not_constructed
	assert upstream_result(g, 'a') == not_constructed
	assert downstream_result(g, 'a') == not_constructed
	assert !g.is_initialized() && g.node_count() == 0 && g.edge_count() == 0
	assert g.nodes().len == 0 && g.edges().len == 0 && g.selected_ids().len == 0
	if _ := g.find_node('a') {
		assert false
	}
	assert state(g) == before
}

fn test_readme_example() ! {
	mut g := new()!
	text_out := Port{
		id:   'out'
		dir:  .output
		kind: 'string'
	}
	text_in := Port{
		id:   'in'
		dir:  .input
		kind: 'string'
	}
	g.add_node(NodeInput{ id: 'prompt', label: 'Prompt', ports: [text_out] })!
	g.add_node(NodeInput{ id: 'model', label: 'Model', x: 240, ports: [text_in, text_out] })!
	g.add_node(NodeInput{ id: 'tool', label: 'Search', x: 480, ports: [text_in, text_out] })!
	g.connect(Edge{ id: 'e1', from_node: 'prompt', from_port: 'out', to_node: 'model', to_port: 'in' })!
	g.connect(Edge{ id: 'e2', from_node: 'model', from_port: 'out', to_node: 'tool', to_port: 'in' })!
	assert g.topo_order()! == ['prompt', 'model', 'tool']
	back := Edge{
		id:        'e3'
		from_node: 'tool'
		from_port: 'out'
		to_node:   'model'
		to_port:   'in'
	}
	g.connect(back) or { assert err.msg() == 'flowgraph: edge creates a cycle' }
	assert g.edge_count() == 2 && g.upstream('tool')! == ['prompt', 'model']
	g.set_selected('tool', true)!
	moved := g.move_selected(16, -8)!
	assert moved == 1 && g.nodes()[2].x == 496 && g.nodes()[2].y == -8
}

fn test_new_checks_its_limits() ! {
	g := new()!
	assert g.cfg.max_nodes == default_max_nodes && g.cfg.max_edges == default_max_edges
	assert g.cfg.acyclic && g.is_initialized() && g.node_count() == 0 && g.edge_count() == 0
	assert default_max_nodes == 256 && max_nodes_limit == 2048 && default_max_edges == 1024
	assert max_edges_limit == 8192 && max_ports_per_node == 32 && max_id_bytes == 128
	assert max_label_bytes == 256
	for cfg in [Config{
		max_nodes: 1
	}, Config{
		max_nodes: max_nodes_limit
	}, Config{
		max_edges: 0
	}, Config{
		max_edges: max_edges_limit
	}, Config{
		acyclic: false
	}] {
		assert config_err(cfg) == 'true', '${cfg}'
	}
	for cfg in [Config{
		max_nodes: 0
	}, Config{
		max_nodes: -1
	}, Config{
		max_nodes: max_nodes_limit + 1
	}, Config{
		max_edges: -1
	}, Config{
		max_edges: max_edges_limit + 1
	}] {
		assert config_err(cfg) == bad_config, '${cfg}'
	}
}

fn test_zero_value_fails_closed() {
	check_unusable(Graph{})
}

fn test_json_cannot_make_a_graph() ! {
	recs := '"node_recs":[{"id":"a","label":"A","x":1,"y":2,"ports":[],"selected":true}],"edge_recs":[]'
	cfg := '"cfg":{"max_nodes":9,"max_edges":9,"acyclic":false}'
	decoded := json2.decode[Graph]('{"initialized":true,${cfg},${recs}}')!
	check_unusable(decoded)
	assert state(decoded) == state(Graph{})
}

fn test_ids_refuse_controls_white_space_and_bidi() {
	want := bad_id('node id')
	assert white_space.len == 25 && bidi_controls.len == 12
	for code in 0 .. 0x20 {
		assert id_problem('a' + rune(code).str()) == want, '${code}'
	}
	assert id_problem('a\x7f') == want
	for code in 0x80 .. 0xa0 {
		assert id_problem('a' + rune(code).str() + 'b') == want, '${code}'
	}
	for code in white_space {
		assert id_problem('a' + rune(code).str()) == want, code.hex()
		assert id_problem(rune(code).str() + 'a') == want, code.hex()
	}
	for code in bidi_controls {
		assert id_problem('a' + rune(code).str() + 'b') == want, code.hex()
	}
	for code in accepted_neighbors {
		assert id_problem('a' + rune(code).str()) == '', code.hex()
	}
	assert id_problem('') == want
	assert id_problem('x'.repeat(max_id_bytes)) == ''
	assert id_problem('x'.repeat(max_id_bytes + 1)) == want
	// A four-byte character that ends exactly at the limit, and one that crosses it.
	assert id_problem('x'.repeat(max_id_bytes - 4) + rune(0x1f600).str()) == ''
	assert id_problem('x'.repeat(max_id_bytes - 3) + rune(0x1f600).str()) == want
}

fn test_labels_allow_spaces_but_not_controls() {
	for code in 0 .. 0x20 {
		assert label_problem('a' + rune(code).str()) == bad_label, '${code}'
	}
	assert label_problem('a\x7f') == bad_label
	for code in 0x80 .. 0xa0 {
		assert label_problem(rune(code).str()) == bad_label, '${code}'
	}
	for code in bidi_controls {
		assert label_problem('a' + rune(code).str()) == bad_label, code.hex()
	}
	for code in white_space {
		line_break := code < 0x20 || code == 0x85 || code == 0x2028 || code == 0x2029
		want := if line_break { bad_label } else { '' }
		assert label_problem('a' + rune(code).str() + 'b') == want, code.hex()
	}
	for code in accepted_neighbors {
		assert label_problem(rune(code).str()) == '', code.hex()
	}
	assert label_problem('') == bad_label
	assert label_problem('Two words') == ''
	assert label_problem('x'.repeat(max_label_bytes)) == ''
	assert label_problem('x'.repeat(max_label_bytes + 1)) == bad_label
}

fn test_malformed_utf8_is_refused() {
	for raw in bad_utf8 {
		assert id_problem(raw) == bad_id('node id'), raw.bytes().hex()
		assert id_problem('id' + raw) == bad_id('node id'), raw.bytes().hex()
		assert label_problem(raw + 'x') == bad_label, raw.bytes().hex()
		assert label_problem('label ' + raw) == bad_label, raw.bytes().hex()
	}
	for good in ['\xc2\xa1', '\xdf\xbf', '\xe0\xa0\x80', '\xed\x9f\xbf', '\xee\x80\x80', '\xf0\x90\x80\x80',
		'\xf4\x8f\xbf\xbf'] {
		assert id_problem(good) == '', good.bytes().hex()
	}
}

fn test_every_id_is_checked() ! {
	mut g := graph_with(Config{}, ['a', 'b'])!
	g.set_selected('a', true)!
	bad := 'a b'
	sample := spec('c')
	refuse_add(mut g, NodeInput{ ...sample, id: bad }, bad_id('node id'))
	refuse_add(mut g, NodeInput{ ...sample, label: '' }, bad_label)
	refuse_add(mut g, NodeInput{ ...sample, label: 'a\nb' }, bad_label)
	refuse_add(mut g, NodeInput{ ...sample, ports: [inp(bad, 'v', 0)] }, bad_id('port id'))
	refuse_add(mut g, NodeInput{ ...sample, ports: [inp('in', bad, 0)] }, bad_id('port kind'))
	refuse_add(mut g, NodeInput{ ...sample, ports: [inp('in', '', 0)] }, bad_id('port kind'))
	w := wire('ab2', 'a', 'b')
	refuse_connect(mut g, Edge{ ...w, id: bad }, bad_id('edge id'))
	refuse_connect(mut g, Edge{ ...w, from_node: bad }, bad_id('from_node'))
	refuse_connect(mut g, Edge{ ...w, from_port: bad }, bad_id('from_port'))
	refuse_connect(mut g, Edge{ ...w, to_node: bad }, bad_id('to_node'))
	refuse_connect(mut g, Edge{ ...w, to_port: '' }, bad_id('to_port'))
	before := state(g)
	removed := remove_result(mut g, bad)
	disconnected := disconnect_result(mut g, bad)
	selected := select_result(mut g, bad, false)
	assert removed == bad_id('node id') && disconnected == bad_id('edge id')
	assert selected == bad_id('node id')
	assert upstream_result(g, bad) == bad_id('node id')
	assert downstream_result(g, '') == bad_id('node id')
	assert state(g) == before
	for id in [bad, '', 'x'.repeat(max_id_bytes + 1), 'zz'] {
		if _ := g.find_node(id) {
			assert false, id
		}
	}
	// A wildcard kind is an ordinary id.
	g.add_node(NodeInput{ ...sample, ports: [inp('in', '*', 0)] })!
}

fn test_port_checks() ! {
	mut g := new()!
	mut ports := []Port{}
	for k in 0 .. max_ports_per_node {
		ports << inp('p${k}', 'v', 0)
	}
	g.add_node(NodeInput{ id: 'full', label: 'Full', ports: ports })!
	mut too_many := ports.clone()
	too_many << inp('extra', 'v', 0)
	refuse_add(mut g, NodeInput{ id: 'over', label: 'Over', ports: too_many }, too_many_ports)
	refuse_add(mut g, NodeInput{ id: 'dup', label: 'Dup', ports: [inp('p', 'v', 0), outp('p', 'w', 0)] },
		repeated_port)
	refuse_add(mut g, NodeInput{ id: 'neg', label: 'Neg', ports: [outp('p', 'v', -1)] }, negative_cap)
	g.add_node(NodeInput{ id: 'bare', label: 'No ports' })!
	g.add_node(NodeInput{ id: 'wide', label: 'Wide', ports: [inp('p', 'v', max_int)] })!
	assert must_find(g, 'full').ports.len == max_ports_per_node
	assert must_find(g, 'bare').ports.len == 0
}

fn test_unnamed_port_dir_is_refused() ! {
	mut g := new()!
	for raw in [42, -1, 2] {
		values := [raw]
		dir := unsafe { PortDir(values[0]) }
		port := Port{
			id:   'p'
			dir:  dir
			kind: 'v'
		}
		refuse_add(mut g, NodeInput{ id: 'a', label: 'A', ports: [port] }, bad_dir)
	}
	assert g.node_count() == 0
}

fn test_added_ports_are_copies() ! {
	mut g := new()!
	mut mine := [inp('in', 'v', 0), outp('out', 'v', 0)]
	g.add_node(NodeInput{ id: 'own', label: 'Own', ports: mine })!
	mine[0] = outp('swapped', 'w', 1)
	found := must_find(g, 'own')
	assert found.ports[0] == inp('in', 'v', 0) && mine[0].id == 'swapped'
}

fn test_node_limits() ! {
	mut g := new(max_nodes: 3)!
	for id in ['a', 'b', 'c'] {
		g.add_node(spec(id))!
	}
	refuse_add(mut g, spec('d'), nodes_full)
	refuse_add(mut g, spec('a'), node_taken)
	removed := remove_result(mut g, 'b')
	assert removed == 'true'
	g.add_node(spec('d'))!
	ids := g.nodes().map(it.id)
	assert ids == ['a', 'c', 'd']
	mut big := new(max_nodes: max_nodes_limit)!
	for k in 0 .. max_nodes_limit {
		big.add_node(spec('n${k}'))!
	}
	refuse_add(mut big, spec('one_more'), nodes_full)
	assert big.node_count() == max_nodes_limit
}

fn test_edge_limits() ! {
	mut g := graph_with(Config{ max_edges: 2 }, ['a', 'b', 'c', 'd'])!
	g.connect(wire('ab', 'a', 'b'))!
	g.connect(wire('bc', 'b', 'c'))!
	refuse_connect(mut g, wire('cd', 'c', 'd'), edges_full)
	removed := disconnect_result(mut g, 'ab')
	assert removed == 'true'
	g.connect(wire('cd', 'c', 'd'))!
	mut closed := graph_with(Config{ max_edges: 0 }, ['a', 'b'])!
	refuse_connect(mut closed, wire('ab', 'a', 'b'), edges_full)
	// One source with 32 outputs and 9 sinks with 32 inputs have 9216 distinct pairs of ports.
	mut big := new(max_edges: max_edges_limit, acyclic: false)!
	mut outs := []Port{}
	mut ins := []Port{}
	for k in 0 .. max_ports_per_node {
		outs << outp('o${k}', 'v', 0)
		ins << inp('i${k}', 'v', 0)
	}
	big.add_node(NodeInput{ id: 'src', label: 'Source', ports: outs })!
	for s in 0 .. 9 {
		big.add_node(NodeInput{ id: 's${s}', label: 'Sink', ports: ins })!
	}
	mut count := 0
	for s in 0 .. 8 {
		for o in 0 .. max_ports_per_node {
			for i in 0 .. max_ports_per_node {
				big.connect(link('e${count}', 'src', 'o${o}', 's${s}', 'i${i}'))!
				count++
			}
		}
	}
	assert count == max_edges_limit && big.edge_count() == max_edges_limit
	refuse_connect(mut big, link('last', 'src', 'o0', 's8', 'i0'), edges_full)
}

fn typed_graph() !Graph {
	mut g := new()!
	g.add_node(NodeInput{
		id:    'src'
		label: 'Source'
		ports: [outp('text', 'string', 0), outp('num', 'int', 0), outp('any', '*', 0),
			outp('upper', 'String', 0), inp('back', 'string', 0)]
	})!
	g.add_node(NodeInput{
		id:    'dst'
		label: 'Sink'
		ports: [inp('text', 'string', 0), inp('num', 'int', 0), inp('any', '*', 0),
			outp('out', 'string', 0)]
	})!
	return g
}

fn test_connect_checks_ports_and_kinds() ! {
	mut g := typed_graph()!
	g.connect(link('e1', 'src', 'text', 'dst', 'text'))!
	refuse_connect(mut g, link('e1', 'src', 'num', 'dst', 'num'), edge_taken)
	refuse_connect(mut g, link('e2', 'src', 'text', 'dst', 'text'), already_joined)
	refuse_connect(mut g, link('e2', 'src', 'num', 'dst', 'text'), kind_mismatch)
	refuse_connect(mut g, link('e2', 'src', 'text', 'dst', 'num'), kind_mismatch)
	refuse_connect(mut g, link('e2', 'src', 'upper', 'dst', 'text'), kind_mismatch)
	refuse_connect(mut g, link('e2', 'src', 'back', 'dst', 'text'), no_port)
	refuse_connect(mut g, link('e2', 'src', 'text', 'dst', 'out'), no_port)
	refuse_connect(mut g, link('e2', 'src', 'nope', 'dst', 'text'), no_port)
	refuse_connect(mut g, link('e2', 'src', 'text', 'dst', 'nope'), no_port)
	refuse_connect(mut g, link('e2', 'src', 'text', 'nope', 'text'), missing_node)
	refuse_connect(mut g, link('e2', 'nope', 'text', 'dst', 'text'), missing_node)
	refuse_connect(mut g, link('e2', 'src', 'text', 'src', 'back'), self_loop)
	refuse_connect(mut g, link('e2', 'dst', 'out', 'src', 'back'), closes_cycle)
	// '*' on either side matches every kind.
	g.connect(link('e2', 'src', 'any', 'dst', 'text'))!
	g.connect(link('e3', 'src', 'text', 'dst', 'any'))!
	g.connect(link('e4', 'src', 'num', 'dst', 'any'))!
	g.connect(link('e5', 'src', 'num', 'dst', 'num'))!
	ids := g.edges().map(it.id)
	assert ids == ['e1', 'e2', 'e3', 'e4', 'e5']
	// dst waits for all five edges from src, and it is listed once.
	assert g.topo_order()! == ['src', 'dst'] && g.downstream('src')! == ['dst']
}

fn test_port_capacity() ! {
	mut g := new()!
	for id, cap in {
		'one':  1
		'two':  2
		'many': 0
		'more': 0
	} {
		g.add_node(NodeInput{ id: id, label: id, ports: [outp('out', 'v', cap)] })!
	}
	for id, cap in {
		'a': 1
		'b': 0
		'c': 2
		'd': 0
	} {
		g.add_node(NodeInput{ id: id, label: id, ports: [inp('in', 'v', cap)] })!
	}
	g.connect(wire('e1', 'one', 'b'))!
	refuse_connect(mut g, wire('e2', 'one', 'c'), from_full)
	g.connect(wire('e3', 'two', 'a'))!
	refuse_connect(mut g, wire('e4', 'many', 'a'), to_full)
	g.connect(wire('e5', 'two', 'c'))!
	refuse_connect(mut g, wire('e6', 'two', 'b'), from_full)
	g.connect(wire('e7', 'many', 'c'))!
	refuse_connect(mut g, wire('e8', 'more', 'c'), to_full)
	// max_edges 0 sets no limit of its own.
	g.connect(wire('e9', 'many', 'b'))!
	g.connect(wire('e10', 'many', 'd'))!
	g.connect(wire('e11', 'more', 'b'))!
	assert g.edge_count() == 7
	removed := disconnect_result(mut g, 'e1')
	assert removed == 'true'
	g.connect(wire('e12', 'one', 'd'))!
}

fn test_port_capacity_is_per_port() ! {
	mut g := new()!
	g.add_node(NodeInput{
		id:    'src'
		label: 'Source'
		ports: [outp('free', 'v', 0), outp('one', 'v', 1)]
	})!
	g.add_node(NodeInput{
		id:    'dst'
		label: 'Sink'
		ports: [inp('free', 'v', 0), inp('one', 'v', 1)]
	})!
	g.connect(link('e1', 'src', 'free', 'dst', 'free'))!
	// An edge on one port uses no capacity of another port of the same node.
	g.connect(link('e2', 'src', 'one', 'dst', 'one'))!
	refuse_connect(mut g, link('e3', 'src', 'one', 'dst', 'free'), from_full)
	refuse_connect(mut g, link('e4', 'src', 'free', 'dst', 'one'), to_full)
	assert g.edge_count() == 2
	// Two inputs that take one edge each can be filled from different nodes.
	mut join := graph_with(Config{}, ['a', 'b', 'c'])!
	join.add_node(NodeInput{
		id:    'd'
		label: 'Join'
		ports: [inp('p', 'v', 1), inp('q', 'v', 1)]
	})!
	join.connect(link('ap', 'a', 'out', 'd', 'p'))!
	join.connect(link('bq', 'b', 'out', 'd', 'q'))!
	assert join.edge_count() == 2
	refuse_connect(mut join, link('cp', 'c', 'out', 'd', 'p'), to_full)
	refuse_connect(mut join, link('cq', 'c', 'out', 'd', 'q'), to_full)
}

fn test_cycles_are_refused() ! {
	mut g := graph_with(Config{}, ['a', 'b', 'c', 'd'])!
	g.connect(wire('ab', 'a', 'b'))!
	g.connect(wire('bc', 'b', 'c'))!
	refuse_connect(mut g, wire('ca', 'c', 'a'), closes_cycle)
	refuse_connect(mut g, wire('ba', 'b', 'a'), closes_cycle)
	refuse_connect(mut g, wire('cb', 'c', 'b'), closes_cycle)
	// A second path to c is not a cycle.
	g.connect(wire('ac', 'a', 'c'))!
	g.connect(wire('dc', 'd', 'c'))!
	assert g.topo_order()! == ['a', 'b', 'd', 'c']
	first := disconnect_result(mut g, 'bc')
	second := disconnect_result(mut g, 'ac')
	again := disconnect_result(mut g, 'ac')
	assert first == 'true' && second == 'true' && again == 'false'
	g.connect(wire('ca', 'c', 'a'))!
	assert g.topo_order()! == ['d', 'c', 'a', 'b']
}

fn test_cycles_when_allowed() ! {
	mut g := graph_with(Config{ acyclic: false }, ['a', 'b', 'c', 'd'])!
	g.connect(wire('ab', 'a', 'b'))!
	g.connect(wire('bc', 'b', 'c'))!
	g.connect(wire('ca', 'c', 'a'))!
	g.connect(wire('cd', 'c', 'd'))!
	refuse_connect(mut g, wire('aa', 'a', 'a'), self_loop)
	assert topo_result(g) == has_cycle
	assert g.upstream('a')! == ['b', 'c']
	assert g.downstream('a')! == ['b', 'c', 'd']
	assert g.upstream('d')! == ['a', 'b', 'c']
	assert g.downstream('d')!.len == 0
	removed := disconnect_result(mut g, 'ca')
	assert removed == 'true'
	assert g.topo_order()! == ['a', 'b', 'c', 'd']
}

fn test_topo_order_ignores_edge_order() ! {
	ids := ['e', 'c', 'a', 'd', 'b']
	pairs := [['a', 'b'], ['c', 'b'], ['e', 'd'], ['d', 'b']]
	for shift in 0 .. pairs.len {
		for reverse in [false, true] {
			mut g := graph_with(Config{}, ids)!
			for k in 0 .. pairs.len {
				mut j := (k + shift) % pairs.len
				if reverse {
					j = pairs.len - 1 - j
				}
				p := pairs[j]
				g.connect(wire(p[0] + p[1], p[0], p[1]))!
			}
			assert g.topo_order()! == ['e', 'c', 'a', 'd', 'b'], '${shift} ${reverse}'
		}
	}
	// Without edges, the order is the order the nodes were added in.
	plain := graph_with(Config{}, ['c', 'a', 'b'])!
	assert plain.topo_order()! == ['c', 'a', 'b']
	// b waits for both of its sources, even though it was added before a.
	mut join := graph_with(Config{}, ['x', 'b', 'a'])!
	join.connect(wire('ab', 'a', 'b'))!
	join.connect(wire('xb', 'x', 'b'))!
	assert join.topo_order()! == ['x', 'a', 'b']
	empty := new()!
	assert empty.topo_order()!.len == 0
}

fn test_upstream_and_downstream() ! {
	mut g := graph_with(Config{}, ['sink', 'mid', 'src', 'side', 'alone'])!
	g.connect(wire('e1', 'src', 'mid'))!
	g.connect(wire('e2', 'mid', 'sink'))!
	g.connect(wire('e3', 'side', 'sink'))!
	g.connect(wire('e4', 'src', 'sink'))!
	assert g.upstream('sink')! == ['mid', 'src', 'side']
	assert g.downstream('src')! == ['sink', 'mid']
	assert g.upstream('mid')! == ['src']
	assert g.downstream('mid')! == ['sink']
	assert g.upstream('alone')!.len == 0
	assert g.downstream('alone')!.len == 0
	assert upstream_result(g, 'nope') == unknown_node
	assert downstream_result(g, 'nope') == unknown_node
}

fn test_remove_node_drops_its_edges() ! {
	mut g := graph_with(Config{}, ['a', 'b', 'c'])!
	g.connect(wire('ab', 'a', 'b'))!
	g.connect(wire('bc', 'b', 'c'))!
	g.connect(wire('ac', 'a', 'c'))!
	g.set_selected('b', true)!
	removed := remove_result(mut g, 'b')
	assert removed == 'true'
	node_ids := g.nodes().map(it.id)
	edge_ids := g.edges().map(it.id)
	assert node_ids == ['a', 'c'] && edge_ids == ['ac']
	assert g.selected_ids().len == 0
	removed_again := remove_result(mut g, 'b')
	assert removed_again == 'false'
	// The id is free again, and the node comes last.
	g.add_node(spec('b'))!
	// Once a is taken, b and c are both ready, and b has lost its place before c.
	assert g.topo_order()! == ['a', 'c', 'b']
	g.connect(wire('cb', 'c', 'b'))!
	assert g.topo_order()! == ['a', 'c', 'b']
	assert g.downstream('a')! == ['c', 'b']
}

fn test_selection() ! {
	mut g := graph_with(Config{}, ['a', 'b', 'c'])!
	assert g.selected_ids().len == 0
	g.set_selected('c', true)!
	g.set_selected('a', true)!
	assert g.selected_ids() == ['a', 'c']
	g.set_selected('a', true)!
	g.set_selected('c', false)!
	assert g.selected_ids() == ['a']
	assert must_find(g, 'a').selected && !must_find(g, 'c').selected
	before := state(g)
	missing := select_result(mut g, 'zz', true)
	assert missing == unknown_node && state(g) == before
	g.set_selected('b', true)!
	cleared := clear_result(mut g)
	assert cleared == '2' && g.selected_ids().len == 0 && !must_find(g, 'a').selected
	cleared_again := clear_result(mut g)
	assert cleared_again == '0'
}

fn test_move_selected_is_all_or_nothing() ! {
	mut g := new()!
	g.add_node(NodeInput{ ...spec('a'), x: 10, y: -10 })!
	g.add_node(NodeInput{ ...spec('b'), x: max_i64 - 5, y: min_i64 + 5 })!
	g.add_node(spec('c'))!
	none_selected := move_result(mut g, 1, 1)
	assert none_selected == '0'
	g.set_selected('a', true)!
	g.set_selected('b', true)!
	both := move_result(mut g, 5, -5)
	assert both == '2'
	a := must_find(g, 'a')
	b := must_find(g, 'b')
	c := must_find(g, 'c')
	assert a.x == 15 && a.y == -15 && b.x == max_i64 && b.y == min_i64 && c.x == 0 && c.y == 0
	// a could move, but b cannot, so neither moves.
	before := state(g)
	right := move_result(mut g, 1, 0)
	down := move_result(mut g, 0, -1)
	far := move_result(mut g, max_i64, max_i64)
	assert right == overflow && down == overflow && far == overflow
	assert state(g) == before
	g.set_selected('b', false)!
	to_corner := move_result(mut g, max_i64 - 15, min_i64 + 15)
	assert to_corner == '1'
	moved := must_find(g, 'a')
	assert moved.x == max_i64 && moved.y == min_i64
	from_corner := move_result(mut g, min_i64, max_i64)
	assert from_corner == '1'
	back := must_find(g, 'a')
	assert back.x == -1 && back.y == -1
}

fn test_copies_are_independent() ! {
	for op in all_ops {
		base := base_graph()!
		before := state(base)
		mut changed := base
		problem := run(mut changed, op)
		assert problem == '', '${op}'
		assert state(changed) != before, '${op}'
		assert state(base) == before, '${op}'
		mut original := base_graph()!
		kept := original
		problem2 := run(mut original, op)
		assert problem2 == '', '${op}'
		assert state(kept) == before, '${op}'
	}
}

fn test_copies_grow_apart() ! {
	// Several sizes, so that some arrays have spare capacity that a shared append would reuse.
	for size in 0 .. 7 {
		mut base := new()!
		base.add_node(spec('x'))!
		base.add_node(spec('y'))!
		for k in 0 .. size {
			base.add_node(spec('n${k}'))!
			base.connect(wire('w${k}', 'x', 'n${k}'))!
		}
		before := state(base)
		mut left := base
		mut right := base
		left.add_node(spec('l'))!
		right.add_node(spec('r'))!
		left.connect(wire('el', 'x', 'y'))!
		right.connect(wire('er', 'y', 'x'))!
		assert state(base) == before, '${size}'
		assert left.nodes().last().id == 'l' && right.nodes().last().id == 'r', '${size}'
		assert left.edges().last().id == 'el' && right.edges().last().id == 'er', '${size}'
	}
}

fn test_results_are_copies() ! {
	g := base_graph()!
	before := state(g)
	mut nodes := g.nodes()
	nodes[0] = Node{}
	mut edges := g.edges()
	edges[0] = Edge{}
	mut ids := g.selected_ids()
	ids[0] = 'zz'
	listed := g.nodes()
	found := must_find(g, 'b')
	unsafe {
		mut listed_ports := &Port(listed[0].ports.data)
		listed_ports[0] = Port{
			id: 'changed'
		}
		mut found_ports := &Port(found.ports.data)
		found_ports[0] = Port{
			id: 'changed'
		}
	}
	assert listed[0].ports[0].id == 'changed' && found.ports[0].id == 'changed'
	assert nodes[0].id == '' && edges[0].id == '' && ids[0] == 'zz'
	assert state(g) == before
}

// Dice gives the same numbers on every run.
struct Dice {
mut:
	seed u64
}

// below returns a number from 0 to n - 1.
fn (mut d Dice) below(n int) int {
	d.seed = (d.seed * 1103515245 + 12345) % 2147483648
	return int((d.seed / 1024) % u64(n))
}

struct ModelNode {
mut:
	id       string
	in_kind  string
	in_max   int
	out_kind string
	out_max  int
	x        i64
	y        i64
	selected bool
}

// Model keeps a graph in the simplest form, so that the test can compare every call with it.
struct Model {
	cfg Config
mut:
	nodes []ModelNode
	edges []Edge
}

fn model_ports(n ModelNode) []Port {
	return [inp('in', n.in_kind, n.in_max), outp('out', n.out_kind, n.out_max)]
}

fn (m &Model) at(id string) int {
	for i, n in m.nodes {
		if n.id == id {
			return i
		}
	}
	return -1
}

// closure tells, by position, whether node j can be reached from node i in one or more steps.
// It uses Warshall's algorithm, so it shares nothing with the walk in reach.
fn (m &Model) closure() [][]bool {
	n := m.nodes.len
	mut r := [][]bool{len: n, init: []bool{len: n}}
	for e in m.edges {
		r[m.at(e.from_node)][m.at(e.to_node)] = true
	}
	for k in 0 .. n {
		for i in 0 .. n {
			if r[i][k] {
				for j in 0 .. n {
					if r[k][j] {
						r[i][j] = true
					}
				}
			}
		}
	}
	return r
}

// related lists the nodes that reach node i, or that node i reaches when down is true.
fn (m &Model) related(r [][]bool, i int, down bool) string {
	mut ids := []string{}
	for j, n in m.nodes {
		linked := if down { r[i][j] } else { r[j][i] }
		if j != i && linked {
			ids << n.id
		}
	}
	return '${ids}'
}

fn (m &Model) as_nodes() []Node {
	mut out := []Node{}
	for n in m.nodes {
		out << Node{
			id:       n.id
			label:    'N'
			x:        n.x
			y:        n.y
			ports:    model_ports(n)
			selected: n.selected
		}
	}
	return out
}

fn (mut m Model) add(n ModelNode) string {
	if m.at(n.id) >= 0 {
		return node_taken
	}
	if m.nodes.len >= m.cfg.max_nodes {
		return nodes_full
	}
	m.nodes << n
	return ''
}

fn (mut m Model) remove(id string) string {
	i := m.at(id)
	if i < 0 {
		return 'false'
	}
	m.nodes.delete(i)
	m.edges = m.edges.filter(it.from_node != id && it.to_node != id)
	return 'true'
}

fn (mut m Model) connect(e Edge) string {
	if m.edges.len >= m.cfg.max_edges {
		return edges_full
	}
	for old in m.edges {
		if old.id == e.id {
			return edge_taken
		}
	}
	a := m.at(e.from_node)
	b := m.at(e.to_node)
	if a < 0 || b < 0 {
		return missing_node
	}
	if a == b {
		return self_loop
	}
	if e.from_port != 'out' || e.to_port != 'in' {
		return no_port
	}
	src := m.nodes[a]
	dst := m.nodes[b]
	if src.out_kind != dst.in_kind && src.out_kind != '*' && dst.in_kind != '*' {
		return kind_mismatch
	}
	mut outs := 0
	mut ins := 0
	for old in m.edges {
		if old.from_node == e.from_node && old.to_node == e.to_node {
			return already_joined
		}
		if old.from_node == e.from_node {
			outs++
		}
		if old.to_node == e.to_node {
			ins++
		}
	}
	if src.out_max > 0 && outs >= src.out_max {
		return from_full
	}
	if dst.in_max > 0 && ins >= dst.in_max {
		return to_full
	}
	if m.cfg.acyclic && m.closure()[b][a] {
		return closes_cycle
	}
	m.edges << e
	return ''
}

fn (mut m Model) disconnect(id string) string {
	for i, e in m.edges {
		if e.id == id {
			m.edges.delete(i)
			return 'true'
		}
	}
	return 'false'
}

fn (mut m Model) mark(id string, selected bool) string {
	i := m.at(id)
	if i < 0 {
		return unknown_node
	}
	m.nodes[i].selected = selected
	return ''
}

fn (mut m Model) clear() string {
	mut count := 0
	for mut n in m.nodes {
		if n.selected {
			count++
			n.selected = false
		}
	}
	return count.str()
}

// wraps tells whether a + b leaves the i64 range, from the sign of the wrapped u64 sum.
fn wraps(a i64, b i64) bool {
	sum := i64(u64(a) + u64(b))
	return (a < 0) == (b < 0) && (sum < 0) != (a < 0)
}

fn (mut m Model) move(dx i64, dy i64) string {
	mut count := 0
	for n in m.nodes {
		if n.selected {
			if wraps(n.x, dx) || wraps(n.y, dy) {
				return overflow
			}
			count++
		}
	}
	for mut n in m.nodes {
		if n.selected {
			n.x += dx
			n.y += dy
		}
	}
	return count.str()
}

// topo takes, again and again, the first remaining node that no remaining node has an edge to.
fn (m &Model) topo() string {
	mut left := m.nodes.map(it.id)
	mut order := []string{}
	for left.len > 0 {
		mut found := -1
		for k, id in left {
			if !m.edges.any(it.to_node == id && it.from_node in left) {
				found = k
				break
			}
		}
		if found < 0 {
			return has_cycle
		}
		order << left[found]
		left.delete(found)
	}
	return '${order}'
}

// random_node names a node of the model, or one that is not in it about once in eight times.
fn random_node(mut dice Dice, m Model) string {
	if dice.below(8) == 0 || m.nodes.len == 0 {
		return 'n9'
	}
	return m.nodes[dice.below(m.nodes.len)].id
}

// random_spec draws the ports and position of a node, one draw per statement because C leaves
// the order of the expressions in a struct literal or an argument list open.
fn random_spec(mut dice Dice, id string) ModelNode {
	// Not a const: V 0.5.2 writes max_i64 into a const array in a form that C refuses.
	coords := [i64(0), 1, -1, 1000, max_i64, min_i64, max_i64 - 1, min_i64 + 1]!
	in_kind := kinds[dice.below(kinds.len)]
	in_max := caps[dice.below(caps.len)]
	out_kind := kinds[dice.below(kinds.len)]
	out_max := caps[dice.below(caps.len)]
	x := coords[dice.below(coords.len)]
	y := coords[dice.below(coords.len)]
	return ModelNode{
		id:       id
		in_kind:  in_kind
		in_max:   in_max
		out_kind: out_kind
		out_max:  out_max
		x:        x
		y:        y
	}
}

fn model_input(n ModelNode) NodeInput {
	return NodeInput{
		id:    n.id
		label: 'N'
		x:     n.x
		y:     n.y
		ports: model_ports(n)
	}
}

// test_graph_near_the_limits builds the largest graph with a cycle check on every edge, so a check
// that rebuilds maps or nested arrays for each call shows up as a slow test.
fn test_graph_near_the_limits() ! {
	mut g := new(max_nodes: max_nodes_limit, max_edges: max_edges_limit)!
	mut ids := []string{cap: max_nodes_limit}
	for i in 0 .. max_nodes_limit {
		ids << 'node${i}'
		g.add_node(spec(ids[i]))!
	}
	// Each node leads to the next four, so many of the checks walk over most of the graph.
	for d in 1 .. 5 {
		for i in 0 .. max_nodes_limit - d {
			g.connect(wire('e${d}-${i}', ids[i], ids[i + d]))!
		}
	}
	last := max_nodes_limit - 1
	assert g.edge_count() == 4 * max_nodes_limit - 10
	assert connect_err(mut g, wire('back', ids[last], ids[0])) == closes_cycle
	assert connect_err(mut g, wire('back', ids[1000], ids[999])) == closes_cycle
	assert g.topo_order()! == ids
	assert g.downstream(ids[0])! == ids[1..]
	assert g.upstream(ids[last])! == ids[..last]
	// Removing a node moves every later one, and its neighbors stay joined by longer edges.
	before := g
	assert g.remove_node(ids[1000])!
	assert g.edge_count() == 4 * max_nodes_limit - 18
	assert connect_err(mut g, wire('back', ids[1001], ids[999])) == closes_cycle
	assert connect_err(mut g, wire('back', ids[last], ids[0])) == closes_cycle
	assert g.topo_order()!.len == last && g.upstream(ids[last])!.len == last - 1
	assert before.topo_order()! == ids
	// Without the edges over the gap, the two halves are apart and can be joined the other way.
	for e in ['e2-999', 'e3-998', 'e3-999', 'e4-997', 'e4-998', 'e4-999'] {
		assert g.disconnect(e)!
	}
	assert g.upstream(ids[1001])! == []
	g.connect(wire('back', ids[last], ids[0]))!
	assert connect_err(mut g, wire('again', ids[999], ids[1001])) == closes_cycle
	mut order := ids[1001..].clone()
	order << ids[..1000]
	assert g.topo_order()! == order
}

fn test_random_graphs_match_the_model() ! {
	deltas := [i64(0), 1, -1, 7, -7, max_i64, min_i64]!
	mut dice := Dice{
		seed: 2026
	}
	mut accepted := 0
	mut cyclic_states := 0
	mut refusals := map[string]int{}
	for _ in 0 .. 500 {
		max_nodes := 2 + dice.below(7)
		max_edges := dice.below(16)
		acyclic := dice.below(2) == 0
		cfg := Config{
			max_nodes: max_nodes
			max_edges: max_edges
			acyclic:   acyclic
		}
		mut g := new(cfg)!
		mut m := Model{
			cfg: cfg
		}
		for k in 0 .. max_nodes {
			n := random_spec(mut dice, 'n${k}')
			added := m.add(n)
			assert added == ''
			g.add_node(model_input(n))!
		}
		for _ in 0 .. 40 {
			op := op_mix[dice.below(op_mix.len)]
			mut got := ''
			mut want := ''
			match op {
				.add {
					id := 'n${dice.below(8)}'
					n := random_spec(mut dice, id)
					want = m.add(n)
					got = add_err(mut g, model_input(n))
				}
				.remove {
					id := random_node(mut dice, m)
					want = m.remove(id)
					got = remove_result(mut g, id)
				}
				.connect {
					id := 'e${dice.below(16)}'
					from_node := random_node(mut dice, m)
					from_port := from_ports[dice.below(from_ports.len)]
					to_node := random_node(mut dice, m)
					to_port := to_ports[dice.below(to_ports.len)]
					e := link(id, from_node, from_port, to_node, to_port)
					want = m.connect(e)
					got = connect_err(mut g, e)
				}
				.disconnect {
					k := dice.below(m.edges.len + 1)
					id := if k < m.edges.len { m.edges[k].id } else { 'e99' }
					want = m.disconnect(id)
					got = disconnect_result(mut g, id)
				}
				.mark {
					id := random_node(mut dice, m)
					selected := dice.below(3) > 0
					want = m.mark(id, selected)
					got = select_result(mut g, id, selected)
				}
				.clear {
					want = m.clear()
					got = clear_result(mut g)
				}
				.move {
					dx := deltas[dice.below(deltas.len)]
					dy := deltas[dice.below(deltas.len)]
					want = m.move(dx, dy)
					got = move_result(mut g, dx, dy)
				}
			}
			assert got == want, '${op}'
			if want.starts_with('flowgraph:') {
				refusals[want]++
			} else {
				accepted++
			}
			assert '${g.nodes()}' == '${m.as_nodes()}', '${op}'
			assert '${g.edges()}' == '${m.edges}', '${op}'
			assert g.node_count() == m.nodes.len && g.edge_count() == m.edges.len
			want_selected := m.nodes.filter(it.selected).map(it.id)
			assert g.selected_ids() == want_selected
			want_order := m.topo()
			assert topo_result(g) == want_order, '${op}'
			if want_order == has_cycle {
				cyclic_states++
			}
			r := m.closure()
			for i, n in m.nodes {
				assert upstream_result(g, n.id) == m.related(r, i, false), '${op} ${n.id}'
				assert downstream_result(g, n.id) == m.related(r, i, true), '${op} ${n.id}'
			}
		}
	}
	// Every outcome has to be common for this test to mean anything.
	assert accepted > 8_000 && cyclic_states > 200
	for message, floor in refusal_floors {
		assert refusals[message] > floor, message
	}
}
