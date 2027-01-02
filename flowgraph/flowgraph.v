// Module flowgraph is the state of a node editor, such as a builder for AI agent workflows or a
// shader, audio or data pipeline: nodes with typed ports, edges, a selection and integer positions.
// It has no imports, no global state and no floats, and it draws nothing.
module flowgraph

pub const default_max_nodes = 256
pub const max_nodes_limit = 2048 // Highest Config.max_nodes.
pub const default_max_edges = 1024
pub const max_edges_limit = 8192 // Highest Config.max_edges.
pub const max_ports_per_node = 32
pub const max_id_bytes = 128
pub const max_label_bytes = 256

// PortDir says whether data enters a node through the port or leaves it.
pub enum PortDir {
	input
	output
}

@[params]
pub struct Config {
pub:
	max_nodes int  = default_max_nodes // 1 to max_nodes_limit.
	max_edges int  = default_max_edges // 0 to max_edges_limit.
	acyclic   bool = true              // Refuse an edge that would close a cycle.
}

// Port is one end of an edge. An edge joins an output port to an input port of another node.
pub struct Port {
pub:
	id        string // Distinct within its node.
	dir       PortDir
	kind      string // The type of data; '*' connects to every kind.
	max_edges int    // Edges on this port, or 0 for no limit below Config.max_edges.
}

// NodeInput describes a new node. Ids and kinds are UTF-8 without white space or controls.
pub struct NodeInput {
pub:
	id    string
	label string // One line of text.
	x     i64
	y     i64
	ports []Port
}

// Node is a copy of a node in the graph.
pub struct Node {
pub:
	id       string
	label    string
	x        i64
	y        i64
	ports    []Port
	selected bool
}

// Edge joins the output port from_port of from_node to the input port to_port of to_node.
pub struct Edge {
pub:
	id        string
	from_node string
	from_port string
	to_node   string
	to_port   string
}

// Graph holds nodes and edges in the order they were added. Value copies are independent.
// Construct it with new: Graph{} and a graph decoded from JSON fail closed.
pub struct Graph {
	initialized bool   @[skip]
	cfg         Config @[skip]
mut:
	// Value copies share arrays, so a change replaces an array instead of writing into it.
	node_recs []Node @[skip]
	edge_recs []Edge @[skip]
	links     []Link @[skip] // The node positions of each edge in edge_recs.
}

// Link holds the positions in node_recs of the nodes that an edge joins.
struct Link {
	from int
	to   int
}

// new creates a Graph without nodes or edges.
pub fn new(cfg Config) !Graph {
	if cfg.max_nodes < 1 || cfg.max_nodes > max_nodes_limit || cfg.max_edges < 0
		|| cfg.max_edges > max_edges_limit {
		return error('flowgraph: max_nodes or max_edges is out of range')
	}
	return Graph{ initialized: true, cfg: cfg }
}

// is_initialized reports whether the graph came from new.
pub fn (g &Graph) is_initialized() bool { return g.initialized }

// node_count returns the number of nodes.
pub fn (g &Graph) node_count() int { return g.node_recs.len }

// edge_count returns the number of edges.
pub fn (g &Graph) edge_count() int { return g.edge_recs.len }

// nodes returns a copy of every node, in the order they were added.
pub fn (g &Graph) nodes() []Node {
	mut out := []Node{cap: g.node_recs.len}
	for n in g.node_recs { out << Node{ ...n, ports: n.ports.clone() } }
	return out
}

// edges returns a copy of every edge, in the order they were added.
pub fn (g &Graph) edges() []Edge { return g.edge_recs.clone() }

// selected_ids returns the ids of the selected nodes, in the order they were added.
pub fn (g &Graph) selected_ids() []string { return g.node_recs.filter(it.selected).map(it.id) }

// find_node returns a copy of the node, or none if the id is malformed or not in the graph.
pub fn (g &Graph) find_node(id string) ?Node {
	check_id('node id', id) or { return none }
	i := g.index_of(id)
	if i < 0 { return none }
	return Node{ ...g.node_recs[i], ports: g.node_recs[i].ports.clone() }
}

// add_node adds an unselected node with a copy of its ports.
pub fn (mut g Graph) add_node(node NodeInput) ! {
	g.check_init()!
	check_id('node id', node.id)!
	check_text('label', node.label, false)!
	check_ports(node.ports)!
	if g.index_of(node.id) >= 0 { return error('flowgraph: node id is already in use') }
	if g.node_recs.len >= g.cfg.max_nodes { return error('flowgraph: the graph is full of nodes') }
	g.node_recs = g.node_recs.clone()
	g.node_recs << Node{ id: node.id, label: node.label, x: node.x, y: node.y, ports: node.ports.clone() }
}

// remove_node removes the node and its edges. It returns false if the node is not in the graph.
pub fn (mut g Graph) remove_node(id string) !bool {
	g.check_init()!
	check_id('node id', id)!
	at := g.index_of(id)
	if at < 0 { return false }
	g.node_recs = g.node_recs.filter(it.id != id)
	g.edge_recs = g.edge_recs.filter(it.from_node != id && it.to_node != id)
	// The nodes after the removed one move down by one position.
	g.links = g.links.filter(it.from != at && it.to != at).map(Link{
		from: if it.from > at { it.from - 1 } else { it.from }
		to:   if it.to > at { it.to - 1 } else { it.to }
	})
	return true
}

// connect adds an edge from an output port to an input port of another node. The kinds must
// match unless one is '*', and neither port may be joined to the other yet or be full.
pub fn (mut g Graph) connect(edge Edge) ! {
	g.check_init()!
	check_id('edge id', edge.id)!
	check_id('from_node', edge.from_node)!
	check_id('from_port', edge.from_port)!
	check_id('to_node', edge.to_node)!
	check_id('to_port', edge.to_port)!
	if g.edge_recs.len >= g.cfg.max_edges { return error('flowgraph: the graph is full of edges') }
	if g.edge_recs.any(it.id == edge.id) { return error('flowgraph: edge id is already in use') }
	src_at := g.index_of(edge.from_node)
	dst_at := g.index_of(edge.to_node)
	if src_at < 0 || dst_at < 0 { return error('flowgraph: both nodes must be in the graph') }
	if src_at == dst_at { return error('flowgraph: an edge must join two different nodes') }
	srcs := g.node_recs[src_at].ports.filter(it.id == edge.from_port && it.dir == .output)
	dsts := g.node_recs[dst_at].ports.filter(it.id == edge.to_port && it.dir == .input)
	if srcs.len == 0 || dsts.len == 0 { return error('flowgraph: no such output or input port') }
	src, dst := srcs[0], dsts[0]
	if src.kind != dst.kind && src.kind != '*' && dst.kind != '*' {
		return error('flowgraph: the port kinds do not match')
	}
	mut outs, mut ins := 0, 0
	for i, l in g.links {
		same_src := l.from == src_at && g.edge_recs[i].from_port == edge.from_port
		same_dst := l.to == dst_at && g.edge_recs[i].to_port == edge.to_port
		if same_src && same_dst { return error('flowgraph: the ports are already connected') }
		if same_src { outs++ }
		if same_dst { ins++ }
	}
	if src.max_edges > 0 && outs >= src.max_edges { return error('flowgraph: from_port is full') }
	if dst.max_edges > 0 && ins >= dst.max_edges { return error('flowgraph: to_port is full') }
	// The edge closes a cycle exactly when from_node can already be reached from to_node.
	if g.cfg.acyclic && g.reach(dst_at, true)[src_at] {
		return error('flowgraph: edge creates a cycle')
	}
	// Reserving the exact size copies the edges once; appending to a clone would copy them twice.
	mut edges := []Edge{cap: g.edge_recs.len + 1}
	edges << g.edge_recs
	edges << edge
	mut links := []Link{cap: edges.len}
	links << g.links
	links << Link{ from: src_at, to: dst_at }
	g.edge_recs = edges
	g.links = links
}

// disconnect removes the edge. It returns false if the edge is not in the graph.
pub fn (mut g Graph) disconnect(edge_id string) !bool {
	g.check_init()!
	check_id('edge id', edge_id)!
	at := g.edge_recs.map(it.id).index(edge_id)
	if at < 0 { return false }
	g.edge_recs = g.edge_recs.clone()
	g.edge_recs.delete(at)
	g.links = g.links.clone()
	g.links.delete(at)
	return true
}

// set_selected selects or deselects one node.
pub fn (mut g Graph) set_selected(id string, selected bool) ! {
	g.check_init()!
	check_id('node id', id)!
	i := g.index_of(id)
	if i < 0 { return error('flowgraph: node is not in the graph') }
	g.node_recs = g.node_recs.clone()
	g.node_recs[i] = with_selected(g.node_recs[i], selected)
}

// clear_selection deselects every node and returns how many were selected.
pub fn (mut g Graph) clear_selection() !int {
	g.check_init()!
	count := g.node_recs.filter(it.selected).len
	g.node_recs = g.node_recs.map(with_selected(it, false))
	return count
}

// move_selected moves the selected nodes by dx and dy and returns how many. If a coordinate would
// leave the i64 range, it returns an error and moves none.
pub fn (mut g Graph) move_selected(dx i64, dy i64) !int {
	g.check_init()!
	// The receiver keeps its own array until every sum has been checked.
	mut nodes := g.node_recs.clone()
	mut count := 0
	for i, n in nodes {
		if n.selected {
			nodes[i] = Node{ ...n, x: checked_add_i64(n.x, dx)!, y: checked_add_i64(n.y, dy)! }
			count++
		}
	}
	g.node_recs = nodes
	return count
}

// topo_order returns every node id so that each edge goes from an earlier node to a later one.
// Of the nodes that are ready, the one added first comes first, whatever the order of the edges.
pub fn (g &Graph) topo_order() ![]string {
	g.check_init()!
	first, rest := g.chains(true)
	mut indegree := []int{len: g.node_recs.len}
	for l in g.links { indegree[l.to]++ }
	mut order := []string{cap: indegree.len}
	for order.len < indegree.len {
		pick := indegree.index(0)
		if pick < 0 { return error('flowgraph: graph contains a cycle') }
		indegree[pick] = -1
		order << g.node_recs[pick].id
		for k := first[pick]; k >= 0; k = rest[k] { indegree[g.links[k].to]-- }
	}
	return order
}

// upstream returns the ids of the nodes that reach node_id, in the order they were added.
pub fn (g &Graph) upstream(node_id string) ![]string { return g.related(node_id, false) }

// downstream returns the ids of the nodes that node_id reaches, in the order they were added.
pub fn (g &Graph) downstream(node_id string) ![]string { return g.related(node_id, true) }

fn (g &Graph) related(node_id string, forward bool) ![]string {
	g.check_init()!
	check_id('node id', node_id)!
	start := g.index_of(node_id)
	if start < 0 { return error('flowgraph: node is not in the graph') }
	seen := g.reach(start, forward)
	mut ids := []string{}
	for i, n in g.node_recs { if seen[i] && i != start { ids << n.id } }
	return ids
}

fn (g &Graph) check_init() ! {
	if !g.initialized { return error('flowgraph: construct the graph with new') }
}

fn (g &Graph) index_of(id string) int {
	for i, n in g.node_recs { if n.id == id { return i } }
	return -1
}

// chains links the edges that leave each node, or enter it unless forward: first holds an edge
// position per node and rest the next one per edge, or -1 at the end. connect calls this for every
// edge, so it makes two flat arrays and compares no ids.
fn (g &Graph) chains(forward bool) ([]int, []int) {
	mut first := []int{len: g.node_recs.len, init: -1}
	mut rest := []int{len: g.links.len}
	for k, l in g.links {
		at := if forward { l.from } else { l.to }
		rest[k] = first[at]
		first[at] = k
	}
	return first, rest
}

// reach marks the positions that start reaches, or that reach it unless forward, in one or more
// steps.
fn (g &Graph) reach(start int, forward bool) []bool {
	first, rest := g.chains(forward)
	mut seen := []bool{len: first.len}
	mut stack := [start]
	for stack.len > 0 {
		for k := first[stack.pop()]; k >= 0; k = rest[k] {
			next := if forward { g.links[k].to } else { g.links[k].from }
			if !seen[next] {
				seen[next] = true
				stack << next
			}
		}
	}
	return seen
}

fn with_selected(n Node, selected bool) Node { return Node{ ...n, selected: selected } }

// checked_add_i64 refuses a sum outside i64 instead of letting it wrap around.
fn checked_add_i64(a i64, b i64) !i64 {
	if (b > 0 && a > max_i64 - b) || (b < 0 && a < min_i64 - b) {
		return error('flowgraph: the move would leave the i64 range')
	}
	return a + b
}

fn check_ports(ports []Port) ! {
	if ports.len > max_ports_per_node { return error('flowgraph: a node has too many ports') }
	for i, p in ports {
		check_id('port id', p.id)!
		check_id('port kind', p.kind)!
		// A value cast from an int can lie outside the enum.
		if p.dir !in [PortDir.input, .output] { return error('flowgraph: port dir is invalid') }
		if p.max_edges < 0 { return error('flowgraph: port max_edges must not be negative') }
		if ports[..i].any(it.id == p.id) { return error('flowgraph: port ids repeat') }
	}
}

fn check_id(what string, id string) ! { check_text(what, id, true)! }

// check_text accepts RFC 3629 UTF-8 without C0, DEL, C1, U+2028, U+2029 or the bidi controls that
// can hide code (Trojan Source), and for an id without any Unicode White_Space. Its errors never
// repeat the text, which may come from a file.
fn check_text(what string, s string, is_id bool) ! {
	limit := if is_id { max_id_bytes } else { max_label_bytes }
	mut ok := s != '' && s.len <= limit
	mut i := 0
	for ok && i < s.len {
		code, width := decode_at(s, i)
		ok = width > 0 && !refused(code, is_id)
		i += width
	}
	rule := if is_id { 'white space or controls' } else { 'controls' }
	if !ok { return error('flowgraph: ${what} needs 1 to ${limit} bytes of UTF-8 without ${rule}') }
}

// refused covers all of White_Space for an id: the code points missing from its list are C0, C1,
// U+2028 and U+2029, which every text refuses.
fn refused(code u32, is_id bool) bool {
	return code < 0x20 || (code >= 0x7f && code <= 0x9f) || code == 0x2028 || code == 0x2029
		|| code in [u32(0x061c), 0x200e, 0x200f]! || (code >= 0x202a && code <= 0x202e)
		|| (code >= 0x2066 && code <= 0x2069) || (is_id && code >= 0x2000 && code <= 0x200a)
		|| (is_id && code in [u32(0x20), 0xa0, 0x1680, 0x202f, 0x205f, 0x3000]!)
}

// decode_at returns the code point at byte i and its width, or width 0 when malformed.
fn decode_at(text string, i int) (u32, int) {
	lead := u32(text[i])
	if lead < 0x80 { return lead, 1 }
	width := utf8_char_len(text[i])
	// width > text.len - i cannot overflow, unlike i + width > text.len.
	if lead < 0xc2 || lead > 0xf4 || width > text.len - i { return 0, 0 }
	mut code := lead & (u32(0x7f) >> u32(width))
	for k in i + 1 .. i + width {
		if (text[k] & 0xc0) != 0x80 { return 0, 0 }
		code = (code << 6) | u32(text[k] & 0x3f)
	}
	if (width == 3 && code < 0x800) || (width == 4 && code < 0x10000) { return 0, 0 }
	if code > 0x10ffff || (code >= 0xd800 && code <= 0xdfff) { return 0, 0 }
	return code, width
}
