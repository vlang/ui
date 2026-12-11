module headless

import math
import ui

pub enum AuditKind {
	duplicate_id
	zero_size_interactive
	out_of_bounds
	interactive_overlap
	missing_accessible_label
}

pub struct AuditIssue {
pub:
	kind     AuditKind
	id       string
	other_id string
	message  string
}

// f64 layout leaves rounding dust; an edge exactly on another must not count as crossing it.
const audit_epsilon = 1e-6

// audit reports layout and accessibility defects a user would hit. Hidden subtrees are
// skipped, and control rules see only enabled interactive elements: no noise on clean trees.
pub fn audit(root ui.Element) []AuditIssue {
	return audit_nodes(flatten(root))
}

// audit checks the driver's current tree with the same rules as the free `audit`.
pub fn (d &Driver) audit() []AuditIssue {
	return audit_nodes(d.nodes)
}

// audited_control selects controls that participate in layout and accessibility checks:
// presentation-role surfaces (stock modal/sheet/popover backdrops) are skipped. Raw draggable
// and OpenGL surfaces are often plumbing (slider tracks, canvases), so they are audited only
// when they declare an accessibility role, and being clickable too does not opt one in.
fn audited_control(el ui.Element) bool {
	if el.accessibility_role == 'presentation' {
		return false
	}
	return focusable(el) || (pointer_target(el) && (el.accessibility_role != ''
		|| (el.kind != .opengl && !el.draggable)))
}

fn audit_nodes(nodes []Node) []AuditIssue {
	mut issues := []AuditIssue{}
	if nodes.len == 0 { // a Driver{} made without mount has no tree yet
		return issues
	}
	area := nodes[0].bounds // the window; with no size there is nothing to be outside of
	mut seen := map[string]bool{}
	mut siblings := map[int][]int{}
	for i, n in nodes {
		if n.hidden {
			continue
		}
		id := n.el.id
		if id != '' {
			if id in seen {
				issues << AuditIssue{.duplicate_id, id, id, 'more than one visible element has id `${id}`'}
			}
			seen[id] = true
		}
		if !n.enabled || !audited_control(n.el) {
			continue
		}
		b := n.bounds
		if !b.has_area() {
			issues << AuditIssue{.zero_size_interactive, id, '', '`${id}` is ${b.width} x ${b.height} and cannot be clicked'}
		} else {
			siblings[n.parent] << i
			if area.has_area() && !n.in_scroll && !inside(b, area) { // scroll content may reach past
				issues << AuditIssue{.out_of_bounds, id, '', '`${id}` reaches outside the ${area.width} x ${area.height} window'}
			}
		}
		if accessible_name(n.el) == '' {
			issues << AuditIssue{.missing_accessible_label, id, '', '`${id}` has no text, placeholder, tooltip or accessibility label'}
		}
	}
	for parent, group in siblings {
		for a in 0 .. group.len {
			for c in a + 1 .. group.len {
				under := nodes[group[a]]
				over := nodes[group[c]]
				if collide(under.bounds, over.bounds)
					&& !range_thumbs(nodes[parent].el.id, under.el, over.el) {
					issues << AuditIssue{.interactive_overlap, under.el.id, over.el.id, '`${under.el.id}` and `${over.el.id}` overlap'}
				}
			}
		}
	}
	return issues
}

fn inside(b Bounds, outer Bounds) bool {
	return b.x >= outer.x - audit_epsilon && b.y >= outer.y - audit_epsilon
		&& b.x + b.width <= outer.x + outer.width + audit_epsilon
		&& b.y + b.height <= outer.y + outer.height + audit_epsilon
}

// range_thumbs is the start and end thumb pair of one stock range styled_slider, which stacks
// them on purpose when the values meet or nearly meet: the thumb drawn on top takes the press.
// The ids alone are not enough, so other controls given them are still checked.
fn range_thumbs(slider string, a ui.Element, b ui.Element) bool {
	start := ui.styled_slider_thumb_id(slider, .start)
	end := ui.styled_slider_thumb_id(slider, .end)
	return slider != '' && stock_thumb(a) && stock_thumb(b)
		&& ((a.id == start && b.id == end) || (a.id == end && b.id == start))
}

// stock_thumb is the shape styled_slider gives each thumb: a draggable view with the
// slider-thumb class and the slider role.
fn stock_thumb(el ui.Element) bool {
	return el.kind == .view && el.draggable && el.accessibility_role == 'slider'
		&& 'slider-thumb' in el.classes
}

// collide is any real-area overlap between two sibling interactive controls.
fn collide(under Bounds, over Bounds) bool {
	w := math.min(under.x + under.width, over.x + over.width) - math.max(under.x, over.x)
	h := math.min(under.y + under.height, over.y + over.height) - math.max(under.y, over.y)
	return w > audit_epsilon && h > audit_epsilon
}
