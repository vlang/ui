module mcp

import x.json2
import ui

// ElementSummary describes one element as a client sees it. hidden and
// enabled are effective values: a control inside a hidden or disabled
// container is itself hidden or disabled, whatever its own fields say.
pub struct ElementSummary {
	stays_pressed bool // the pressed member of a toggle group that needs a selection
pub:
	id           string
	action_id    string
	kind         string
	role         string
	label        string
	text         string
	value        string
	redacted     bool
	hidden       bool
	enabled      bool
	interactive  bool
	checked      bool
	readonly     bool
	frame        ui.Rect
	slider_value f64
	min_value    f64
	max_value    f64
	options      []string
}

pub struct ElementSnapshot {
	ElementSummary
pub:
	children []ElementSnapshot
}

// ElementQuery fields left at their zero value do not filter.
@[params]
pub struct ElementQuery {
pub:
	id               string
	kind             string
	role             string
	text_contains    string
	interactive_only bool
	include_hidden   bool
}

// snapshot_tree always returns the root itself; include_hidden decides whether
// hidden descendants appear below it.
pub fn snapshot_tree(root ui.Element, include_hidden bool) ElementSnapshot {
	return snapshot(root, false, true, include_hidden)
}

fn snapshot(el ui.Element, parent_hidden bool, parent_enabled bool, include_hidden bool) ElementSnapshot {
	s := summarize(el, parent_hidden, parent_enabled)
	mut children := []ElementSnapshot{}
	for child in el.children {
		if include_hidden || !(s.hidden || child.hidden) {
			children << snapshot(child, s.hidden, s.enabled, include_hidden)
		}
	}
	return ElementSnapshot{
		ElementSummary: s
		children:       children
	}
}

// find_elements returns matches in depth-first document order.
pub fn find_elements(root ui.Element, query ElementQuery) []ElementSummary {
	mut out := []ElementSummary{}
	find(root, false, true, query, mut out)
	return out
}

fn find(el ui.Element, parent_hidden bool, parent_enabled bool, q ElementQuery, mut out []ElementSummary) {
	s := summarize(el, parent_hidden, parent_enabled)
	if s.hidden && !q.include_hidden {
		return
	}
	if matches(s, q) {
		out << s
	}
	for child in el.children {
		find(child, s.hidden, s.enabled, q, mut out)
	}
}

// matches searches the redacted summary, never the element, so a client cannot
// recover a secure field's text one substring probe at a time.
fn matches(s ElementSummary, q ElementQuery) bool {
	needle := q.text_contains.to_lower()
	return (q.id == '' || s.id == q.id) && (q.kind == '' || s.kind == q.kind)
		&& (q.role == '' || s.role == q.role) && (s.interactive || !q.interactive_only)
		&& (needle == '' || s.label.to_lower().contains(needle)
			|| s.text.to_lower().contains(needle) || s.value.to_lower().contains(needle))
}

fn summarize(el ui.Element, parent_hidden bool, parent_enabled bool) ElementSummary {
	return ElementSummary{
		id:            el.id
		action_id:     if el.action_id != '' { el.action_id } else { el.id }
		kind:          el.kind.str()
		role:          role_of(el)
		label:         el.accessibility_label
		text:          if el.secure { '' } else { el.text }
		value:         if el.secure { '' } else { el.accessibility_value }
		redacted:      el.secure
		hidden:        parent_hidden || el.hidden
		enabled:       parent_enabled && el.enabled
		interactive:   is_interactive(el)
		checked:       el.checked
		readonly:      el.readonly
		frame:         el.frame
		slider_value:  el.value
		min_value:     el.min_value
		max_value:     el.max_value
		options:       if el.kind == .dropdown && !el.secure {
			el.menu.map(it.title)
		} else {
			[]string{}
		}
		stays_pressed: el.kind == .toggle_button && el.checked && el.toggle_group != '' && !el.toggle_allow_no_selection
	}
}

// role_of has no else branch on purpose: a new Kind must not compile until
// someone decides how assistive clients should see it.
fn role_of(el ui.Element) string {
	if el.accessibility_role != '' {
		return el.accessibility_role
	}
	return match el.kind {
		.screen { 'window' }
		.view { 'group' }
		.label { 'text' }
		.image, .opengl { 'img' }
		.button, .toggle_button { 'button' }
		.checkbox { 'checkbox' }
		.dropdown { 'combobox' }
		.text_field, .text_area { 'textbox' }
		.scroll { 'region' }
		.slider { 'slider' }
		.switch_control { 'switch' }
	}
}

fn is_interactive(el ui.Element) bool {
	return el.kind in [.button, .checkbox, .dropdown, .text_field, .text_area, .slider,
		.switch_control, .toggle_button]
		|| (el.kind in [.view, .image] && el.clickable) || (el.kind == .view && el.button_behavior)
}

// is_checkable reports whether a click on the element changes its checked state.
fn (s ElementSummary) is_checkable() bool {
	return s.kind in ['checkbox', 'switch_control', 'toggle_button']
}

// to_json adds kind-specific fields only for the kinds they describe.
fn (s ElementSummary) to_json() map[string]json2.Any {
	mut m := {
		'id':          json2.Any(s.id)
		'action_id':   s.action_id
		'kind':        s.kind
		'role':        s.role
		'label':       s.label
		'text':        s.text
		'value':       s.value
		'redacted':    s.redacted
		'hidden':      s.hidden
		'enabled':     s.enabled
		'interactive': s.interactive
		'frame':       [json2.Any(s.frame.x), s.frame.y, s.frame.width, s.frame.height]
	}
	if s.is_checkable() {
		m['checked'] = s.checked
	}
	if s.kind in ['text_field', 'text_area'] {
		m['readonly'] = s.readonly
	}
	if s.kind == 'dropdown' {
		m['options'] = s.options.map(json2.Any(it))
	}
	if s.kind == 'slider' {
		m['slider_value'] = s.slider_value
		m['min_value'] = s.min_value
		m['max_value'] = s.max_value
	}
	return m
}

fn (s ElementSnapshot) to_json() map[string]json2.Any {
	mut m := s.ElementSummary.to_json()
	m['children'] = s.children.map(json2.Any(it.to_json()))
	return m
}

fn summaries_json(list []ElementSummary) string {
	return json2.Any(list.map(json2.Any(it.to_json()))).json_str()
}
