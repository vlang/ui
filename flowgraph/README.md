# `ui.flowgraph`

Opt-in state for node editors, such as a visual builder for AI agent workflows or a shader, audio or data pipeline (`import ui.flowgraph`). It keeps nodes with typed input and output ports, the edges between them, a selection and integer positions, and it returns a deterministic execution order. The module has no imports, no global state and no floats, and it draws nothing.

```v
import ui.flowgraph

mut g := flowgraph.new()!
text_out := flowgraph.Port{ id: 'out', dir: .output, kind: 'string' }
text_in := flowgraph.Port{ id: 'in', dir: .input, kind: 'string' }
g.add_node(flowgraph.NodeInput{ id: 'prompt', label: 'Prompt', ports: [text_out] })!
g.add_node(flowgraph.NodeInput{ id: 'model', label: 'Model', x: 240, ports: [text_in, text_out] })!
g.add_node(flowgraph.NodeInput{ id: 'tool', label: 'Search', x: 480, ports: [text_in, text_out] })!
g.connect(flowgraph.Edge{ id: 'e1', from_node: 'prompt', from_port: 'out', to_node: 'model', to_port: 'in' })!
g.connect(flowgraph.Edge{ id: 'e2', from_node: 'model', from_port: 'out', to_node: 'tool', to_port: 'in' })!
assert g.topo_order()! == ['prompt', 'model', 'tool']
back := flowgraph.Edge{ id: 'e3', from_node: 'tool', from_port: 'out', to_node: 'model', to_port: 'in' }
g.connect(back) or { assert err.msg() == 'flowgraph: edge creates a cycle' }
assert g.edge_count() == 2 && g.upstream('tool')! == ['prompt', 'model']
g.set_selected('tool', true)!
moved := g.move_selected(16, -8)!
assert moved == 1 && g.nodes()[2].x == 496 && g.nodes()[2].y == -8
```

- **Edges**: `connect` joins an `output` port to an `input` port of another node. The kinds must be equal unless one of them is `'*'`, the same two ports can be joined once, and a port with `max_edges` above 0 takes at most that many edges. With `acyclic` (the default), an edge that would close a cycle is refused. `remove_node` also removes the edges of the node.
- **Order**: `topo_order` lists every node so that each edge goes forward. Among the nodes that are ready, the one added first comes first, so the result does not depend on the order of the edges. With `acyclic: false` it returns an error while there is a cycle. `upstream` and `downstream` return the nodes that reach a node or that it reaches, in the order they were added, without the node itself.
- **Selection**: `set_selected` changes one node and `clear_selection` returns how many were selected. `move_selected` adds `dx` and `dy` to every selected node and returns how many it moved. If a coordinate would leave the `i64` range, it returns an error and moves none.
- **Limits**: `Config` takes `max_nodes` from 1 to 2048 (default 256) and `max_edges` from 0 to 8192 (default 1024). A node has at most 32 ports, with distinct ids. Ids and kinds have 1 to 128 bytes of UTF-8 without white space, control characters or bidi controls. Labels have 1 to 256 bytes on one line, without control characters or bidi controls. Failed calls change nothing and never repeat a refused id, and value copies are independent. On `Graph{}` and a graph decoded from JSON, every call that can fail returns an error, while `is_initialized` returns `false`, the counts 0, `nodes`, `edges` and `selected_ids` empty arrays and `find_node` `none`.
