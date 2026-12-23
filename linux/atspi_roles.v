module ui

// Pure-V ATK/AT-SPI2 role, state, and tree-diff mapping for custom-rendered
// widgets, free of C imports so every OS can test it. Values match ATK 2.60.4+.

pub const atk_role_invalid = 0
pub const atk_role_alert = 2
pub const atk_role_calendar = 5
pub const atk_role_check_box = 7
pub const atk_role_color_chooser = 9
pub const atk_role_combo_box = 11
pub const atk_role_dialog = 16
pub const atk_role_drawing_area = 18
pub const atk_role_image = 26
pub const atk_role_label = 28
pub const atk_role_list = 30
pub const atk_role_list_item = 31
pub const atk_role_menu = 32
pub const atk_role_menu_item = 34
pub const atk_role_page_tab = 36
pub const atk_role_page_tab_list = 37
pub const atk_role_panel = 38
pub const atk_role_password_text = 39
pub const atk_role_progress_bar = 41
pub const atk_role_push_button = 42
pub const atk_role_radio_button = 43
pub const atk_role_scroll_bar = 47
pub const atk_role_scroll_pane = 48
pub const atk_role_separator = 49
pub const atk_role_slider = 50
pub const atk_role_spin_button = 52
pub const atk_role_statusbar = 53
pub const atk_role_table = 54
pub const atk_role_text = 60
pub const atk_role_toggle_button = 61
pub const atk_role_tool_bar = 62
pub const atk_role_tool_tip = 63
pub const atk_role_tree = 64
pub const atk_role_unknown = 66
pub const atk_role_window = 68
pub const atk_role_application = 73
pub const atk_role_entry = 77
pub const atk_role_heading = 81
pub const atk_role_link = 86

pub const atk_state_checked = 4
pub const atk_state_enabled = 7
pub const atk_state_expanded = 9
pub const atk_state_focusable = 10
pub const atk_state_focused = 11
pub const atk_state_sensitive = 22
pub const atk_state_showing = 23
pub const atk_state_visible = 28
pub const atk_state_invalid_entry = 33

pub const atk_relation_described_by = 14

// Packed (bit_index << 8) | atk_state_type keeps AtkStateSet and diffs in sync.
const atspi_state_specs = [u16((0 << 8) | atk_state_visible), u16((0 << 8) | atk_state_showing),
	u16((1 << 8) | atk_state_enabled), u16((1 << 8) | atk_state_sensitive),
	u16((2 << 8) | atk_state_focusable), u16((3 << 8) | atk_state_focused),
	u16((4 << 8) | atk_state_checked), u16((5 << 8) | atk_state_expanded),
	u16((6 << 8) | atk_state_invalid_entry)]!

pub struct AtspiStateSnapshot {
pub:
	id           string
	parent_id    string
	name         string
	role         int
	visible      bool
	enabled      bool
	focusable    bool
	focused      bool
	checked      bool
	expanded     bool
	invalid      bool
	described_by string
}

pub struct AtspiSyncState {
pub:
	focused_id       string
	open_dropdown_id string
	invalid_ids      map[string]bool
	described_by     map[string]string
	// live_checked returns the value a mounted checkbox, switch or toggle button
	// shows, or none to use the declared one.
	live_checked fn (id string) ?bool = unsafe { nil }
}

pub struct AtspiStateChange {
pub:
	state int
	value bool
}

pub struct AtspiNodeDiff {
pub:
	id                   string
	snapshot             AtspiStateSnapshot
	name_changed         bool
	role_changed         bool
	parent_changed       bool
	described_by_changed bool
	state_changes        []AtspiStateChange
}

pub struct AtspiTreeDiff {
pub:
	added   []AtspiStateSnapshot
	updated []AtspiNodeDiff
	removed []string
}

pub struct AtspiTreeTracker {
mut:
	entries map[string]AtspiStateSnapshot
}

// atspi_role_for_kind maps every Kind exhaustively so new Kinds force a role decision.
pub fn atspi_role_for_kind(kind Kind) int {
	return match kind {
		.screen { atk_role_window }
		.view { atk_role_panel }
		.label { atk_role_label }
		.image { atk_role_image }
		.button { atk_role_push_button }
		.checkbox { atk_role_check_box }
		.dropdown { atk_role_combo_box }
		.text_field { atk_role_entry }
		.text_area { atk_role_text }
		.scroll { atk_role_scroll_pane }
		.slider { atk_role_slider }
		// ATK_ROLE_SWITCH requires ATK 2.56+; toggle_button works on all distros.
		.switch_control, .toggle_button { atk_role_toggle_button }
		.opengl { atk_role_drawing_area }
	}
}

// atspi_role_for_aria resolves ARIA role strings, failing closed to atk_role_unknown.
pub fn atspi_role_for_aria(role string) int {
	return match role.trim_space().to_lower() {
		'button' { atk_role_push_button }
		'togglebutton', 'toggle_button', 'switch' { atk_role_toggle_button }
		'checkbox' { atk_role_check_box }
		'radio' { atk_role_radio_button }
		'slider' { atk_role_slider }
		'spinbutton' { atk_role_spin_button }
		'combobox' { atk_role_combo_box }
		'progressbar' { atk_role_progress_bar }
		'textbox', 'text_field', 'entry', 'searchbox' { atk_role_entry }
		'password' { atk_role_password_text }
		'textarea', 'text_area', 'document' { atk_role_text }
		'text', 'label', 'note' { atk_role_label }
		'heading' { atk_role_heading }
		'img', 'image' { atk_role_image }
		'link' { atk_role_link }
		'list', 'listbox' { atk_role_list }
		'listitem', 'option', 'treeitem' { atk_role_list_item }
		'row', 'cell', 'gridcell', 'columnheader' { atk_role_list_item }
		'menu', 'menubar' { atk_role_menu }
		'menuitem', 'menuitemcheckbox', 'menuitemradio' { atk_role_menu_item }
		'tab' { atk_role_page_tab }
		'tablist' { atk_role_page_tab_list }
		'toolbar' { atk_role_tool_bar }
		'tooltip' { atk_role_tool_tip }
		'tree' { atk_role_tree }
		'table', 'grid' { atk_role_table }
		'dialog', 'alertdialog' { atk_role_dialog }
		'alert' { atk_role_alert }
		'status', 'log' { atk_role_statusbar }
		'group', 'radiogroup', 'rowgroup', 'form', 'panel' { atk_role_panel }
		'region', 'navigation', 'search', 'presentation', 'none' { atk_role_panel }
		'scrollbar' { atk_role_scroll_bar }
		'separator' { atk_role_separator }
		'calendar' { atk_role_calendar }
		'colorchooser' { atk_role_color_chooser }
		'canvas' { atk_role_drawing_area }
		'window' { atk_role_window }
		else { atk_role_unknown }
	}
}

// atspi_role_for_element reads accessibility_role first (fail-closed if unknown), else kind.
pub fn atspi_role_for_element(el Element) int {
	if el.accessibility_role.trim_space() != '' {
		return atspi_role_for_aria(el.accessibility_role)
	}
	if el.kind == .view && el.button_behavior {
		return atk_role_push_button
	}
	if el.kind == .text_field && el.secure {
		return atk_role_password_text
	}
	return atspi_role_for_kind(el.kind)
}

// atspi_effective_name resolves name priority: accessibility_label -> text (non-secure) -> id.
pub fn atspi_effective_name(el Element) string {
	if el.accessibility_label.trim_space() != '' {
		return el.accessibility_label
	}
	return if !el.secure && el.text.trim_space() != '' { el.text } else { el.id }
}

fn atspi_has_token(raw string, wanted []string) bool {
	if raw == '' {
		return false
	}
	for part in raw.replace(';', ',').split(',') {
		if part.trim_space().to_lower() in wanted {
			return true
		}
	}
	return false
}

// atspi_state_snapshot builds the deterministic ATK state snapshot for one element.
pub fn atspi_state_snapshot(el Element, focused_id string, invalid bool) AtspiStateSnapshot {
	role_id := atspi_role_for_element(el)
	active := !el.hidden && el.enabled
	focusable_role := el.button_behavior || role_id in [atk_role_push_button, atk_role_toggle_button,
		atk_role_check_box, atk_role_radio_button, atk_role_slider, atk_role_spin_button,
		atk_role_combo_box, atk_role_entry, atk_role_password_text, atk_role_text, atk_role_link,
		atk_role_page_tab, atk_role_menu_item, atk_role_list_item]
	// Native toggle kinds own checked directly; composed views use value tokens.
	checked := el.checked || (el.kind !in [.checkbox, .switch_control, .toggle_button]
		&& atspi_has_token(el.accessibility_value, ['checked', 'on', 'pressed']))
	return AtspiStateSnapshot{
		id:        el.id
		name:      atspi_effective_name(el)
		role:      role_id
		visible:   !el.hidden
		enabled:   el.enabled
		focusable: active && focusable_role
		focused:   active && (el.focused || (el.id != '' && el.id == focused_id))
		checked:   checked
		expanded:  atspi_has_token(el.accessibility_value, ['expanded'])
		invalid:   invalid
	}
}

// atspi_state_mask packs active states into a C-safe bitmask for GLib AtkObjects.
pub fn atspi_state_mask(snap AtspiStateSnapshot) u32 {
	return u32(snap.visible) | (u32(snap.enabled) << 1) | (u32(snap.focusable) << 2) | (u32(snap.focused) << 3) | (u32(snap.checked) << 4) | (u32(snap.expanded) << 5) | (u32(snap.invalid) << 6)
}

fn atspi_states_from_mask(mask u32) []int {
	mut out := []int{cap: atspi_state_specs.len}
	for spec in atspi_state_specs {
		if mask & (u32(1) << u32(spec >> 8)) != 0 {
			out << int(spec & 0xff)
		}
	}
	return out
}

// active_states returns every ATK_STATE_* constant active on this snapshot.
pub fn (snap AtspiStateSnapshot) active_states() []int {
	return atspi_states_from_mask(atspi_state_mask(snap))
}

// sync_snapshots diffs frame snapshots against tracked state and updates in place.
pub fn (mut tracker AtspiTreeTracker) sync_snapshots(snapshots []AtspiStateSnapshot) AtspiTreeDiff {
	mut next := map[string]AtspiStateSnapshot{}
	mut added := []AtspiStateSnapshot{}
	mut updated := []AtspiNodeDiff{}
	for snap in snapshots {
		if snap.id == '' || snap.id in next {
			continue
		}
		next[snap.id] = snap
		if prev := tracker.entries[snap.id] {
			cur_mask := atspi_state_mask(snap)
			changed := atspi_state_mask(prev) ^ cur_mask
			mut changes := []AtspiStateChange{}
			for spec in atspi_state_specs {
				bit := u32(1) << u32(spec >> 8)
				if changed & bit != 0 {
					changes << AtspiStateChange{int(spec & 0xff), cur_mask & bit != 0}
				}
			}
			if prev.name != snap.name || prev.role != snap.role || prev.parent_id != snap.parent_id
				|| prev.described_by != snap.described_by || changes.len > 0 {
				updated << AtspiNodeDiff{snap.id, snap, prev.name != snap.name, prev.role != snap.role, prev.parent_id != snap.parent_id, prev.described_by != snap.described_by, changes}
			}
		} else {
			added << snap
		}
	}
	mut removed := tracker.entries.keys().filter(it !in next)
	removed.sort()
	tracker.entries = next.move()
	return AtspiTreeDiff{added, updated, removed}
}

fn atspi_collect_tree(el Element, parent_id string, sync_ctx AtspiSyncState, mut seen map[string]bool, mut out []AtspiStateSnapshot) {
	if el.hidden {
		return
	}
	mut next_parent := parent_id
	// A repeated id is skipped like a missing one: its children keep parent_id.
	if el.id != '' && el.id !in seen {
		seen[el.id] = true
		base := atspi_state_snapshot(el, sync_ctx.focused_id, el.id in sync_ctx.invalid_ids)
		open_dd := el.kind == .dropdown && sync_ctx.open_dropdown_id == el.id
		mut checked := base.checked
		if el.kind in [.checkbox, .switch_control, .toggle_button]
			&& sync_ctx.live_checked != unsafe { nil } {
			checked = sync_ctx.live_checked(el.id) or { base.checked }
		}
		out << AtspiStateSnapshot{
			...base
			parent_id:    parent_id
			checked:      checked
			expanded:     base.expanded || open_dd
			described_by: sync_ctx.described_by[el.id] or { '' }
		}
		next_parent = el.id
	}
	for child in el.children {
		atspi_collect_tree(child, next_parent, sync_ctx, mut seen, mut out)
	}
}

// sync_tree walks a declarative Element tree and returns its AT-SPI diff.
pub fn (mut tracker AtspiTreeTracker) sync_tree(root Element, sync_ctx AtspiSyncState) AtspiTreeDiff {
	mut collected := []AtspiStateSnapshot{}
	mut seen := map[string]bool{}
	atspi_collect_tree(root, '', sync_ctx, mut seen, mut collected)
	return tracker.sync_snapshots(collected)
}

// clear removes every tracked snapshot and returns the sorted removed ids.
pub fn (mut tracker AtspiTreeTracker) clear() []string {
	return tracker.sync_snapshots([]).removed
}

// len returns the number of accessible nodes currently tracked.
pub fn (tracker &AtspiTreeTracker) len() int {
	return tracker.entries.len
}

// snapshot returns the currently tracked snapshot for id, if mounted.
pub fn (tracker &AtspiTreeTracker) snapshot(id string) ?AtspiStateSnapshot {
	return tracker.entries[id] or { return none }
}
