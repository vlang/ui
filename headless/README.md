# Headless test driver

`ui.headless` mounts an app's build and event functions in memory and drives the element tree the way a user would: it clicks, hit-tests, moves keyboard focus and reads back what is on screen. It also audits a tree for layout and accessibility defects. It opens no window, takes no focus, needs no graphical session, and adds nothing to apps that do not import it.

```v
import ui
import ui.headless

@[heap]
struct App {
mut:
	count int
}

fn test_counter() {
	mut app := &App{}
	mut d := headless.mount(fn [app] () ui.Element {
		return ui.view('window', ui.rect(0, 0, 320, 200), ui.BoxStyle{}, [
			ui.label('count', '${app.count}', ui.rect(20, 20, 100, 24), ui.TextStyle{}),
			ui.button('plus', 'Add', ui.rect(20, 60, 80, 32), ui.BoxStyle{}, ui.TextStyle{}),
		])
	}, fn [mut app] (event string) {
		if event == 'plus' {
			app.count++
		}
	})
	pressed := d.click('plus')!
	assert pressed == 'plus'
	tapped := d.click_at(30, 70)!
	assert tapped == 'plus'
	assert d.find('count')?.text == '2'
	assert d.events() == ['plus', 'plus']
	assert d.audit().len == 0
}
```

## Driver

`mount` builds the first tree at once. Every interaction that goes ahead (`click`, `click_at`, `focus`, `tab`, `shift_tab`, `activate_focused`) rebuilds the tree, and emitted events pass to `on_event` and append to `events()`. A refused interaction returns its error before any event or rebuild. `refresh()` rebuilds after the app changes state on its own. A nil build function gives an empty screen and a nil event function only records events.

Positions are in root coordinates: each element's frame is offset by the frames of all its ancestors. An element inside a hidden view is hidden, and one inside a disabled view is disabled. The disabled rule is stricter than AppKit and the custom renderer, which apply `enabled` to each element on its own, so there a control inside a disabled view still takes presses. `find(id)` returns an `ElementView` for the first visible match (falling back to the first hidden match if none is visible) with these effective flags. `ElementView.text` and `ElementView.label` omit text from `secure: true` fields; `root()` returns the raw `ui.Element` tree built by the application.

`click(id)` activates an element directly by semantic lookup (bypassing scroll clipping and overlay occlusion) and refuses an element that is missing, hidden, disabled, not interactive, without area, or at a non-finite position. `click_at(x, y)` performs pointer hit-testing from root coordinates and fails when the topmost element is occluded by a non-interactive overlay or is disabled. On activation, clickable or draggable views, images, and OpenGL surfaces emit `pointer:down:<action>:<x>:<y>` and `pointer:up:<action>:<x>:<y>` (plus `<action>` when a view also has `button_behavior`); text fields, text areas, and dropdowns move focus without emitting a change event (returning `''`); and action controls (buttons, button views, checkboxes, switches, toggle buttons, and discrete slider clicks) emit `action_id` or `id` (discrete headless slider clicks emit unconditionally rather than computing a drag value change). `hit_test(x, y)` returns the topmost element at a point. Later siblings are drawn over earlier ones and children over their parents. A scroll clips its children to its frame (a zero-area scroll clips all children); other views let children overflow and take presses outside their frame, as the custom renderer does. AppKit's `hitTest:` stops at every view's frame, so there a press outside a parent's frame never reaches its children. A view with a transparent or zero-opacity fill and no action of its own lets the press reach what is beneath it. A press on a non-interactive child inside a composed interactive parent reaches the parent only when the point lies inside the parent's bounds. A press gives keyboard focus to the pressed control when it can take focus, buttons included, while the custom renderer moves focus only to text fields and text areas. A focusable control without an id takes focus where headless cannot follow it, so a press on one drops focus.

`tab()` and `shift_tab()` move focus by tree position through the visible, enabled, focusable controls that have an id, and wrap around at either end; both rebuild even when the ring is empty. Focus follows a path from the root that holds, at each level, the parent-local `key` the backends reconcile native views by (or the child index when unkeyed), plus the id. Adding the id is a headless rule, since `reconciliation_child_key` reads no id: renaming an ancestor drops focus here, while the backends keep the same native view. A keyed control keeps focus when siblings are inserted ahead of it, and focus never moves to another control that merely shares its id or local key under a different parent. Fully duplicate siblings (same key and id) under one parent are told apart by their order among themselves, and focus is dropped when their number changes at any level of its path. Native controls and button views take focus; raw pointer surfaces (`clickable`/`draggable`) answer pointer presses only. `activate_focused()` acts as Return: a text field emits its `submit_id` when set and emits nothing (`''`) otherwise, text areas and dropdowns emit nothing (`''`), and other focusable controls emit their action. Focus is dropped when the focused element disappears, is hidden, or is disabled, and when its path changes: an unkeyed control shifted to another index, or a keyed control replaced by one with another key, is a new native view, so focus does not pass to it.

## Audit

`audit(root)` and `Driver.audit()` return an `AuditIssue` for each defect. Hidden subtrees are skipped. Edges that touch exactly, within floating-point rounding, are neither overlaps nor out of bounds. Apart from duplicate ids, the rules apply to visible, enabled controls only; elements with `accessibility_role == 'presentation'` (such as modal dismiss backdrops) are skipped, and raw draggable surfaces (even when also `clickable`) and OpenGL surfaces are audited only when they declare an accessibility role; plain clickable views and images always are:

- `duplicate_id`: a non-empty id is used by more than one visible element, reported once for each extra use.
- `zero_size_interactive`: a control has no width or height, or a non-finite one, so it cannot be pressed.
- `out_of_bounds`: when the root has a size, a control reaches outside it. Content inside a scroll is not checked, since it is meant to extend past the window.
- `interactive_overlap`: two sibling interactive controls overlap with real area. The start and end thumbs of a stock range `styled_slider` are exempt, since it stacks them on purpose when the values meet or nearly meet.
- `missing_accessible_label`: a control has no text, placeholder, tooltip, or accessibility label. The text of a secure field does not count as its name.

Run the module tests inside a checkout named `ui` with `v test headless`. `make test` runs `v test .`, which includes them.
