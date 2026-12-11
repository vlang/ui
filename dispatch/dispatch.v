// Module dispatch decides which listeners an event reaches in a tree of nodes, and in which order.
module dispatch

pub const max_nodes = 1024 // Nodes in one Router.
pub const max_listeners = 2048 // Listeners in one Router.
pub const max_depth = 128 // Nodes from a root to a node, both included.
pub const max_id_len = 128 // Bytes in a node id or an event type.
pub const max_payload_len = 1024 // Bytes in Event.payload.

// Phase is where an event is on its way through the tree when a listener runs.
pub enum Phase {
	capture
	at_target
	bubble
}

// Control says how far an event goes after a listener.
pub enum Control {
	propagate
	stop_propagation // The event ends after the other listeners of this node in this phase.
	stop_immediate   // Nothing else runs.
}

// ListenerOptions are the choices for add_listener.
pub struct ListenerOptions {
pub:
	capture bool // Run on the way down to a target below the node, not on the way back up.
	passive bool // Ignore prevent_default from this listener.
	once    bool // Remove the listener after a dispatch that ran it.
}

// ListenerInfo is one registered listener.
pub struct ListenerInfo {
pub:
	id         u64 // At least 1, and never given to another listener of the same Router.
	node_id    string
	event_type string
	capture    bool
	passive    bool
	once       bool
}

// Event is what dispatch sends to the target node.
pub struct Event {
pub:
	event_type string
	target     string
	bubbles    bool = true // Go back up after the target.
	cancelable bool = true // Let listeners prevent the default action.
	payload    string
}

// Step is one call of invoke: the listener to run, its node and what the event carries.
pub struct Step {
pub:
	listener_id       u64
	node_id           string
	event_type        string
	target            string
	phase             Phase
	capture           bool
	passive           bool
	once              bool
	default_prevented bool // An earlier listener prevented the default action.
	payload           string
}

// HandlerOutcome is the answer of invoke to one Step. The zero value lets the event go on.
pub struct HandlerOutcome {
pub:
	control         Control
	prevent_default bool
}

// StepRecord is one Step and its answer.
pub struct StepRecord {
pub:
	step                    Step
	outcome                 HandlerOutcome
	prevent_default_ignored bool // The listener is passive or the event not cancelable.
}

// DispatchReport tells what a dispatch did and which listeners decided it.
pub struct DispatchReport {
pub:
	path              []string     // From the root to the target.
	trace             []StepRecord // The listeners that ran, in order.
	default_prevented bool
	prevented_by      u64 // The first listener that prevented the default action, or 0.
	stopped_by        u64 // The first listener that stopped the event, or 0.
}

struct Node {
	id        string
	parent_id string // Empty for a root.
	depth     int    // 1 for a root.
}

// Visit is a planned Step. Visits with the same stop share a node and a phase.
struct Visit {
	stop int
	step Step
}

// DispatchMark identifies one dispatch by its address. A copy with the mark keeps it allocated.
@[heap]
struct DispatchMark {}

// Router holds the tree and its listeners. Value copies are independent. Construct it with
// new_router: Router{} fails closed, and so does one decoded from JSON, which skips every field.
pub struct Router {
	initialized bool @[skip]
mut:
	// Value copies share the arrays, so they are replaced as a whole. Parents precede children.
	nodes     []Node         @[skip]
	listeners []ListenerInfo @[skip]
	next_id   u64            @[skip]
	active    voidptr        @[skip] // The DispatchMark of the running dispatch. On voidptr, == compares addresses.
}

// new_router creates a Router without nodes.
pub fn new_router() Router { return Router{ initialized: true, next_id: 1 } }

// node_count returns the number of nodes.
pub fn (r &Router) node_count() int { return r.nodes.len }

// listener_count returns the number of listeners on all nodes.
pub fn (r &Router) listener_count() int { return r.listeners.len }

// has_node reports whether a node is in the tree.
pub fn (r &Router) has_node(node_id string) bool { return r.depth_of(node_id) > 0 }

// listeners_for returns the listeners of one node in the order they were added.
pub fn (r &Router) listeners_for(node_id string) []ListenerInfo {
	return r.listeners.filter(it.node_id == node_id)
}

// add_node adds a node below parent_id, which has to exist, or another root if it is empty.
pub fn (mut r Router) add_node(node_id string, parent_id string) ! {
	r.check_changeable()!
	check_text('node_id', node_id, true)!
	if r.has_node(node_id) { return error('dispatch: node_id is already in the tree') }
	if parent_id != '' { r.check_node('parent_id', parent_id)! }
	if r.nodes.len >= max_nodes { return error('dispatch: too many nodes') }
	depth := r.depth_of(parent_id) + 1
	if depth > max_depth { return error('dispatch: the tree would be too deep') }
	mut next := r.nodes.clone()
	next << Node{ id: node_id, parent_id: parent_id, depth: depth }
	r.nodes = next
}

// remove_node removes a node, all nodes below it and their listeners, and counts the nodes.
pub fn (mut r Router) remove_node(node_id string) !int {
	r.check_changeable()!
	r.check_node('node_id', node_id)!
	mut removed := map[string]bool{}
	removed[node_id] = true
	for node in r.nodes {
		if node.parent_id in removed { removed[node.id] = true }
	}
	r.nodes = r.nodes.filter(it.id !in removed)
	r.listeners = r.listeners.filter(it.node_id !in removed)
	return removed.len
}

// add_listener adds a listener to a node and returns its id. Equal listeners are not merged.
pub fn (mut r Router) add_listener(node_id string, event_type string, opts ListenerOptions) !u64 {
	r.check_changeable()!
	r.check_node('node_id', node_id)!
	check_text('event_type', event_type, true)!
	if r.listeners.len >= max_listeners { return error('dispatch: too many listeners') }
	if r.next_id == max_u64 { return error('dispatch: no listener ids are left') }
	id := r.next_id
	mut next := r.listeners.clone()
	next << ListenerInfo{
		id:         id
		node_id:    node_id
		event_type: event_type
		capture:    opts.capture
		passive:    opts.passive
		once:       opts.once
	}
	r.listeners = next
	r.next_id++
	return id
}

// remove_listener removes a listener and reports whether it was there.
pub fn (mut r Router) remove_listener(id u64) !bool {
	r.check_changeable()!
	kept := r.listeners.filter(it.id != id)
	found := kept.len < r.listeners.len
	r.listeners = kept
	return found
}

// path_to returns the ids from the root down to target_id, both included.
pub fn (r &Router) path_to(target_id string) ![]string {
	r.check_initialized()!
	r.check_node('target', target_id)!
	mut path := []string{}
	mut wanted := target_id
	// Parents come before their children, so one pass from the end meets the whole path.
	for i := r.nodes.len - 1; i >= 0; i-- {
		if r.nodes[i].id == wanted {
			path << wanted
			wanted = r.nodes[i].parent_id
		}
	}
	return path.reverse()
}

// dispatch calls invoke for each listener that event reaches, all chosen before the first call.
// Inside invoke, every call that would change this router is an error, dispatch included. Listeners
// with once are removed at the end if they ran. After an error the router is as it was.
pub fn (mut r Router) dispatch(event Event, invoke fn (Step) HandlerOutcome) !DispatchReport {
	r.check_changeable()!
	if voidptr(invoke) == unsafe { nil } { return error('dispatch: invoke callback is nil') }
	check_text('event_type', event.event_type, true)!
	check_text('payload', event.payload, false)!
	path := r.path_to(event.target)!
	mut trace := []StepRecord{}
	mut finished := []u64{}
	mut prevented_by := u64(0)
	mut stopped_by := u64(0)
	mut last_stop := 0
	mut replaced := false
	visits := r.plan(event, path)
	mark := voidptr(&DispatchMark{})
	r.active = mark
	defer {
		if !replaced { r.active = unsafe { nil } } // Else invoke assigned another router to r.
	}
	for visit in visits {
		if stopped_by != 0 && visit.stop != last_stop { break }
		last_stop = visit.stop
		step := Step{ ...visit.step, default_prevented: prevented_by != 0 }
		outcome := invoke(step)
		if r.active != mark { replaced = true } // Lasts if a later call puts a marked copy back.
		if outcome.control !in [.propagate, .stop_propagation, .stop_immediate] {
			return error('dispatch: invoke returned an unknown control')
		}
		prevents := outcome.prevent_default && event.cancelable && !step.passive
		ignored := outcome.prevent_default && !prevents
		trace << StepRecord{ step: step, outcome: outcome, prevent_default_ignored: ignored }
		if prevents && prevented_by == 0 { prevented_by = step.listener_id }
		if step.once { finished << step.listener_id }
		if outcome.control != .propagate && stopped_by == 0 { stopped_by = step.listener_id }
		if outcome.control == .stop_immediate { break }
	}
	if !replaced && finished.len > 0 { r.listeners = r.listeners.filter(it.id !in finished) }
	return DispatchReport{
		path:              path
		trace:             trace
		default_prevented: prevented_by != 0
		prevented_by:      prevented_by
		stopped_by:        stopped_by
	}
}

// plan lists what event reaches if nothing stops it. Each node is one stop per way, down and up.
fn (r &Router) plan(event Event, path []string) []Visit {
	matching := r.listeners.filter(it.event_type == event.event_type)
	target := path.len - 1
	last := if event.bubbles { 2 * target } else { target }
	mut visits := []Visit{}
	for stop in 0 .. last + 1 {
		mut phase := Phase.at_target
		mut node_id := event.target
		if stop < target {
			phase = .capture
			node_id = path[stop]
		} else if stop > target {
			phase = .bubble
			node_id = path[2 * target - stop]
		}
		for listener in matching {
			in_phase := phase == .at_target || listener.capture == (phase == .capture)
			if listener.node_id == node_id && in_phase {
				visits << Visit{
					stop: stop
					step: Step{
						listener_id: listener.id
						node_id:     node_id
						event_type:  event.event_type
						target:      event.target
						phase:       phase
						capture:     listener.capture
						passive:     listener.passive
						once:        listener.once
						payload:     event.payload
					}
				}
			}
		}
	}
	return visits
}

fn (r &Router) depth_of(node_id string) int {
	for node in r.nodes {
		if node.id == node_id { return node.depth }
	}
	return 0
}

fn (r &Router) check_initialized() ! {
	if !r.initialized { return error('dispatch: construct the router with new_router') }
}

fn (r &Router) check_changeable() ! {
	r.check_initialized()!
	if r.active != unsafe { nil } { return error('dispatch: cannot modify router during dispatch') }
}

fn (r &Router) check_node(label string, node_id string) ! {
	check_text(label, node_id, true)!
	if !r.has_node(node_id) { return error('dispatch: ${label} is not in the tree') }
}

// check_text accepts UTF-8 (RFC 3629) without controls. Errors never repeat the untrusted text.
fn check_text(label string, text string, identifier bool) ! {
	if identifier && text == '' { return error('dispatch: ${label} is empty') }
	limit := if identifier { max_id_len } else { max_payload_len }
	if text.len > limit { return error('dispatch: ${label} is longer than ${limit} bytes') }
	mut i := 0
	for i < text.len {
		code, width := decode_at(text, i)
		if width == 0 { return error('dispatch: ${label} is not valid UTF-8') }
		if identifier && is_white_space(code) {
			return error('dispatch: ${label} contains white space')
		}
		if (code < 0x20 && code !in [u32(0x09), 0x0a, 0x0d]) || (code >= 0x7f && code <= 0x9f) {
			return error('dispatch: ${label} contains control characters')
		}
		i += width
	}
}

// is_white_space covers the 25 code points with the Unicode property White_Space.
fn is_white_space(code u32) bool {
	return (code >= 0x09 && code <= 0x0d) || (code >= 0x2000 && code <= 0x200a)
		|| code in [u32(0x20), 0x85, 0xa0, 0x1680, 0x2028, 0x2029, 0x202f, 0x205f, 0x3000]
}

// decode_at returns the code point at byte i and its width, or width 0 when malformed.
fn decode_at(text string, i int) (u32, int) {
	lead := u32(text[i])
	if lead < 0x80 { return lead, 1 }
	width := utf8_char_len(text[i])
	if lead < 0xc2 || lead > 0xf4 || width > text.len - i { return 0, 0 }
	mut code := lead & (u32(0x7f) >> u32(width))
	for k in i + 1 .. i + width {
		if (text[k] & 0xc0) != 0x80 { return 0, 0 }
		code = (code << 6) | u32(text[k] & 0x3f)
	}
	if (width == 3 && code < 0x800) || (width == 4 && code < 0x10000) { return 0, 0 } // Overlong.
	if code > 0x10ffff || (code >= 0xd800 && code <= 0xdfff) { return 0, 0 }
	return code, width
}
