// Drives a ui element tree in memory, with no window or renderer, the way a user would.
module headless

import math
import ui

// Bounds is a frame in root coordinates: every ancestor's origin is added in.
pub struct Bounds {
pub:
	x      f64
	y      f64
	width  f64
	height f64
}

// contains is half-open so controls sharing an edge never both claim a point on it.
pub fn (b Bounds) contains(px f64, py f64) bool {
	return b.has_area() && math.is_finite(b.x) && math.is_finite(b.y) && px >= b.x
		&& px < b.x + b.width && py >= b.y && py < b.y + b.height
}

fn (b Bounds) has_area() bool {
	return math.is_finite(b.width) && math.is_finite(b.height) && b.width > 0 && b.height > 0
}

// ElementView flags are effective: inside a hidden or disabled view, an element is too.
pub struct ElementView {
pub:
	id          string
	action_id   string
	submit_id   string
	kind        ui.Kind
	text        string // empty for a secure field in ElementView snapshots
	placeholder string
	label       string // accessible name: accessibility_label, text, placeholder or tooltip
	bounds      Bounds
	enabled     bool
	hidden      bool
	readonly    bool
	secure      bool
	checked     bool
	value       f64
	focused     bool
}

// Node is an element with what it inherits. One flattening per build means lookups,
// the focus ring and the audit all agree on what is visible and enabled.
struct Node {
	el        ui.Element
	bounds    Bounds
	enabled   bool
	hidden    bool
	in_scroll bool   // scroll content may legitimately reach past the window
	parent    int    // -1 for the root
	path      string // reconciliation identity from the root; see child_segments
mut:
	end int // one past the last descendant, so children are walked without copies
}

fn flatten(root ui.Element) []Node {
	mut nodes := []Node{}
	flatten_into(root, 0, 0, true, false, false, -1, path_segment(root, 0), mut nodes)
	return nodes
}

fn flatten_into(el ui.Element, ox f64, oy f64, enabled bool, hidden bool, in_scroll bool, parent int, path string, mut nodes []Node) {
	index := nodes.len
	b := Bounds{ox + el.frame.x, oy + el.frame.y, el.frame.width, el.frame.height}
	nodes << Node{
		el:        el
		bounds:    b
		enabled:   enabled && el.enabled
		hidden:    hidden || el.hidden
		in_scroll: in_scroll
		parent:    parent
		path:      path
	}
	segs := child_segments(el.children)
	for i, child in el.children {
		flatten_into(child, b.x, b.y, enabled && el.enabled, hidden || el.hidden, in_scroll
			|| el.kind == .scroll, index, path + '/' + segs[i], mut nodes)
	}
	nodes[index].end = nodes.len
}

// path_segment mirrors the backends' reconciliation key (the parent-local key, else the child
// index) and adds the id, so neither a control sharing an id and local key under another parent
// nor duplicate sibling keys (which headless tolerates) alias it. Hex keeps the separators
// (`/`, `.`, `#`) unique.
fn path_segment(el ui.Element, index int) string {
	slot := if el.key != '' { 'k:' + el.key.bytes().hex() } else { 'i:${index}' }
	return slot + '.' + el.id.bytes().hex()
}

// child_segments numbers fully duplicate siblings (same key and id) by their order among
// themselves and their count, so every path names one node, and a change in that count at any
// level of a path changes it, which drops focus rather than guessing which twin is which.
fn child_segments(children []ui.Element) []string {
	mut plain := []string{cap: children.len}
	mut total := map[string]int{}
	for i, child in children {
		seg := path_segment(child, i)
		plain << seg
		total[seg]++
	}
	mut seen := map[string]int{}
	mut segs := []string{cap: children.len}
	for seg in plain {
		segs << seg + '#${seen[seg]}:${total[seg]}'
		seen[seg]++
	}
	return segs
}

// Native controls and button views take keyboard focus; raw pointer surfaces do not.
fn focusable(el ui.Element) bool {
	return el.kind in [.button, .checkbox, .dropdown, .text_field, .text_area, .slider,
		.switch_control, .toggle_button] || (el.kind == .view && el.button_behavior)
}

// Raw pointer surfaces emit pointer:down / pointer:up in root coordinates (matching ui backends).
fn pointer_target(el ui.Element) bool {
	return el.kind in [.view, .image, .opengl] && (el.clickable || el.draggable)
}

fn interactive(el ui.Element) bool {
	return focusable(el) || pointer_target(el)
}

fn action_of(el ui.Element) string {
	return if el.action_id != '' { el.action_id } else { el.id }
}

fn pointer_event(phase string, action string, x f64, y f64) string {
	return 'pointer:${phase}:${action}:${x}:${y}'
}

// A secure field's text is never its name, which also keeps it out of ElementView.label.
fn accessible_name(el ui.Element) string {
	text := if el.secure { '' } else { el.text }
	for name in [el.accessibility_label, text, el.placeholder, el.tooltip] {
		if name.trim_space() != '' {
			return name
		}
	}
	return ''
}

pub struct Driver {
	build    ui.BuildFn = unsafe { nil }
	on_event ui.EventFn = unsafe { nil }
mut:
	tree         ui.Element
	nodes        []Node
	transcript   []string
	focused_path string // '' when nothing has keyboard focus
	focused_idx  int = -1
}

// mount builds at once. A nil build gives an empty screen; a nil on_event only records.
pub fn mount(build ui.BuildFn, on_event ui.EventFn) Driver {
	mut d := Driver{
		build:    build
		on_event: on_event
	}
	d.refresh()
	return d
}

// refresh rebuilds from app state. Focus stays on the node with the same path (see
// child_segments) and never moves to another control by bare id: it is dropped when that path
// is gone, hidden, disabled or no longer focusable.
pub fn (mut d Driver) refresh() {
	d.tree = if isnil(d.build) { ui.Element{} } else { d.build() }
	d.nodes = flatten(d.tree)
	mut at := -1
	for i, n in d.nodes {
		if d.focused_path != '' && n.path == d.focused_path {
			at = i
			break
		}
	}
	d.set_focus(if at >= 0 && takes_focus(d.nodes[at]) { at } else { -1 })
}

fn takes_focus(n Node) bool {
	return !n.hidden && n.enabled && n.el.id != '' && focusable(n.el)
}

// set_focus gives keyboard focus to node idx, or drops it for -1.
fn (mut d Driver) set_focus(idx int) {
	d.focused_idx = idx
	d.focused_path = if idx >= 0 { d.nodes[idx].path } else { '' }
}

// root is the raw tree from the last build, secure text included.
pub fn (d &Driver) root() ui.Element {
	return d.tree
}

// events returns a copy of every event emitted so far, so callers cannot rewrite history.
pub fn (d &Driver) events() []string {
	return d.transcript.clone()
}

// clear_events forgets the recorded events; on_event has already seen them.
pub fn (mut d Driver) clear_events() {
	d.transcript.clear()
}

// focused_id is the id of the control with keyboard focus, or '' when none has it.
pub fn (d &Driver) focused_id() string {
	return if d.focused_idx >= 0 { d.nodes[d.focused_idx].el.id } else { '' }
}

// node_idx prefers the first visible match for id, falling back to the first hidden copy.
fn (d &Driver) node_idx(id string) ?int {
	if id == '' {
		return none
	}
	mut first_hidden := -1
	for i, n in d.nodes {
		if n.el.id == id {
			if !n.hidden {
				return i
			}
			if first_hidden < 0 {
				first_hidden = i
			}
		}
	}
	return if first_hidden >= 0 { first_hidden } else { none }
}

fn (d &Driver) view_of(idx int) ElementView {
	n := d.nodes[idx]
	el := n.el
	return ElementView{
		id:          el.id
		action_id:   el.action_id
		submit_id:   el.submit_id
		kind:        el.kind
		text:        if el.secure { '' } else { el.text }
		placeholder: el.placeholder
		label:       accessible_name(el)
		bounds:      n.bounds
		enabled:     n.enabled
		hidden:      n.hidden
		readonly:    el.readonly
		secure:      el.secure
		checked:     el.checked
		value:       el.value
		focused:     idx == d.focused_idx
	}
}

// find returns the first visible element with id in drawing order, or the first hidden one.
pub fn (d &Driver) find(id string) ?ElementView {
	return d.view_of(d.node_idx(id)?)
}

// usable_idx is the check shared by every action a user could take on an id.
fn (d &Driver) usable_idx(id string) !int {
	idx := d.node_idx(id) or { return error('no element has id `${id}`') }
	n := d.nodes[idx]
	if n.hidden || !n.enabled {
		return error('`${id}` is ' + if n.hidden { 'hidden' } else { 'disabled' })
	}
	return idx
}

// hit walks the last-drawn child first, so later siblings cover earlier ones and children
// cover parents. A scroll always clips to its bounds (zero-area clips everything); a clear
// view with no action never blocks a press.
fn (d &Driver) hit(i int, x f64, y f64) ?int {
	if i >= d.nodes.len { // a Driver{} made without mount has no tree yet
		return none
	}
	n := d.nodes[i]
	if n.hidden || (n.el.kind == .scroll && !n.bounds.contains(x, y)) {
		return none
	}
	mut kids := []int{}
	for j := i + 1; j < n.end; j = d.nodes[j].end {
		kids << j
	}
	for k := kids.len - 1; k >= 0; k-- {
		if found := d.hit(kids[k], x, y) {
			// A press on a non-interactive child inside a composed parent reaches the parent
			// only while the point lies inside the parent's own bounds.
			return if interactive(n.el) && !interactive(d.nodes[found].el) && n.bounds.contains(x, y) {
				i
			} else {
				found
			}
		}
	}
	if n.bounds.contains(x, y) && (interactive(n.el) || (!n.el.box.transparent
		&& n.el.box.opacity > 0)) {
		return i
	}
	return none
}

// hit_test returns the topmost element at (x, y) in root coordinates.
pub fn (d &Driver) hit_test(x f64, y f64) ?ElementView {
	return d.view_of(d.hit(0, x, y)?)
}

fn (mut d Driver) emit(event string) {
	if !isnil(d.on_event) {
		d.on_event(event)
	}
	d.transcript << event
}

// press_node runs one click or tap on node idx at root point (x, y): clickable/draggable
// surfaces emit pointer:down and pointer:up; text inputs and dropdowns take focus without
// emitting a change event; other controls (including discrete slider clicks) emit their action.
fn (mut d Driver) press_node(idx int, x f64, y f64) !string {
	n := d.nodes[idx]
	el := n.el
	is_pointer := pointer_target(el)
	is_button_view := el.kind == .view && el.button_behavior
	is_focus_only := el.kind in [.text_field, .text_area, .dropdown]
	action := action_of(el)
	if !is_focus_only && action == '' {
		return error('the element has neither an id nor an action id')
	}
	mut last := ''
	if is_pointer {
		d.emit(pointer_event('down', action, x, y))
		last = pointer_event('up', action, x, y)
		d.emit(last)
	}
	if !is_focus_only && (!is_pointer || is_button_view) {
		last = action
		d.emit(action)
	}
	// A control without an id takes focus where headless cannot follow it, so focus is dropped
	// rather than left on a control that Return would then fire.
	if focusable(el) {
		d.set_focus(if el.id != '' { idx } else { -1 })
	}
	d.refresh()
	return last
}

// click activates id by semantic lookup (bypassing scroll clip and overlays).
// Returns the last emitted event, or '' when clicking only moves focus.
pub fn (mut d Driver) click(id string) !string {
	idx := d.usable_idx(id)!
	n := d.nodes[idx]
	if !interactive(n.el) {
		return error('`${id}` is not interactive')
	}
	if !n.bounds.has_area() {
		return error('`${id}` has no area to click')
	}
	x := n.bounds.x + n.bounds.width / 2.0
	y := n.bounds.y + n.bounds.height / 2.0
	if !math.is_finite(x) || !math.is_finite(y) { // a NaN or infinite origin
		return error('`${id}` is not at a finite position')
	}
	return d.press_node(idx, x, y)
}

// click_at fails when the topmost element is occluded or disabled.
pub fn (mut d Driver) click_at(x f64, y f64) !string {
	idx := d.hit(0, x, y) or { return error('nothing is at (${x}, ${y})') }
	n := d.nodes[idx]
	if !interactive(n.el) || !n.enabled {
		return error(if !interactive(n.el) {
			'`${n.el.id}` covers (${x}, ${y}) and is not interactive'
		} else {
			'`${n.el.id}` at (${x}, ${y}) is disabled'
		})
	}
	return d.press_node(idx, x, y)
}

// focus gives keyboard focus to the first visible element with id, refusing what cannot take it.
pub fn (mut d Driver) focus(id string) ! {
	idx := d.usable_idx(id)!
	if !focusable(d.nodes[idx].el) {
		return error('`${id}` cannot take keyboard focus')
	}
	d.set_focus(idx)
	d.refresh()
}

// tab moves focus to the next control in the ring and returns its id ('' for an empty ring).
pub fn (mut d Driver) tab() string {
	return d.step(1)
}

// shift_tab moves focus to the previous control in the ring and returns its id.
pub fn (mut d Driver) shift_tab() string {
	return d.step(-1)
}

// step moves around the visible, enabled focusable controls by tree position, wrapping.
fn (mut d Driver) step(dir int) string {
	mut ring := []int{}
	for i, n in d.nodes {
		if takes_focus(n) {
			ring << i
		}
	}
	if ring.len == 0 {
		d.refresh()
		return ''
	}
	at := ring.index(d.focused_idx)
	from := if at < 0 && dir < 0 { 0 } else { at } // unfocused: tab lands first, shift_tab last
	next_idx := ring[(from + dir + ring.len) % ring.len]
	d.set_focus(next_idx)
	d.refresh()
	return d.focused_id()
}

// activate_focused is Return on the focused control: a text field emits its submit_id when set
// (or '' with no event when unset); text areas and dropdowns emit no submit event; other
// focusable controls emit their action. refresh keeps focus only on a visible, enabled control
// with an id, so the focused node needs no further checks.
pub fn (mut d Driver) activate_focused() !string {
	if d.focused_idx < 0 {
		return error('nothing has keyboard focus')
	}
	el := d.nodes[d.focused_idx].el
	if el.kind == .text_field {
		mut event := ''
		if el.submit_id != '' {
			event = el.submit_id
			d.emit(event)
		}
		d.refresh()
		return event
	}
	if el.kind in [.text_area, .dropdown] {
		d.refresh()
		return ''
	}
	action := action_of(el)
	d.emit(action)
	d.refresh()
	return action
}
