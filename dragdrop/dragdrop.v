// Module dragdrop tracks one typed drag at a time between registered drop targets, for the
// pointer and the keyboard. It has no imports and no global state, and it draws nothing.
module dragdrop

pub const max_targets = 256 // Targets in one Session.
pub const max_types = 16 // Types of one payload, and accepted types of one target.
pub const max_payload_items = 256 // Item ids of one payload.
pub const max_text_len = 1024 // Bytes in an id. Each name in a type has at most 127.

// Effect is what a drop does with the dragged items. none means that a drop is refused.
pub enum Effect {
	none
	copy
	move
	link
}

// DropPosition is where the items land relative to the target.
pub enum DropPosition {
	before
	inside
	after
}

// Payload describes what is dragged. Types are names such as `card` or `image/png`.
pub struct Payload {
pub:
	source_id string
	types     []string
	item_ids  []string // May be empty when source_id alone says what is dragged.
	allowed   []Effect
}

// TargetSpec describes a place to drop. accepts takes the same names as Payload.types and
// also wildcards such as `image/*`. The order of allowed is the target's preference.
pub struct TargetSpec {
pub:
	id              string
	accepts         []string
	allowed         []Effect
	allow_self_drop bool // Accept a drag that comes from this id or carries it as an item.
	positions       []DropPosition
}

// DropOutcome is a finished drop for the caller to apply.
pub struct DropOutcome {
pub:
	source_id string
	target_id string
	position  DropPosition
	effect    Effect
	item_ids  []string
}

struct Hover {
	target_id string
	position  DropPosition
	effect    Effect
}

// Session holds the drop targets and at most one active drag. Value copies are independent
// of each other. Zero-value Session{} fails closed; construct with new_session.
pub struct Session {
	initialized bool
mut:
	targets []TargetSpec // Replaced, never written in place, since value copies share it.
	active  bool
	payload Payload
	over    Hover // The hovered target; its id is empty without one.
}

// new_session creates a Session without targets or an active drag.
pub fn new_session() Session {
	return Session{ initialized: true }
}

// register_target adds a validated copy of spec as the last target, also during a drag.
pub fn (mut s Session) register_target(spec TargetSpec) ! {
	s.check_init()!
	check_id('target id', spec.id)!
	accepts := normalize_types('accepts', spec.accepts, true)!
	check_allowed(spec.allowed)!
	if spec.positions.len == 0 || spec.positions.len > 3 {
		return error('dragdrop: positions must have 1 to 3 entries')
	}
	if s.targets.any(it.id == spec.id) {
		return error('dragdrop: target id is already registered')
	}
	if s.targets.len >= max_targets {
		return error('dragdrop: session already has ${max_targets} targets')
	}
	mut next := s.targets.clone()
	next << TargetSpec{
		...spec
		accepts:   accepts
		allowed:   spec.allowed.clone()
		positions: spec.positions.clone()
	}
	s.targets = next
}

// unregister_target removes a target and reports whether it was registered. Removing the
// hovered target clears the hover and keeps the drag active.
pub fn (mut s Session) unregister_target(id string) !bool {
	s.check_init()!
	next := s.targets.filter(it.id != id)
	found := next.len < s.targets.len
	s.targets = next
	if s.over.target_id == id {
		s.over = Hover{}
	}
	return found
}

// target_count returns the number of registered targets.
pub fn (s &Session) target_count() int {
	return s.targets.len
}

// begin starts a drag with a validated copy of payload.
pub fn (mut s Session) begin(payload Payload) ! {
	s.check_init()!
	if s.active {
		return error('dragdrop: a drag is already active')
	}
	check_id('source id', payload.source_id)!
	types := normalize_types('types', payload.types, false)!
	check_allowed(payload.allowed)!
	if payload.item_ids.len > max_payload_items {
		return error('dragdrop: payload has more than ${max_payload_items} items')
	}
	for i, id in payload.item_ids {
		check_id('item id', id)!
		if payload.item_ids[..i].contains(id) {
			return error('dragdrop: payload repeats an item id')
		}
	}
	s.payload = Payload{
		...payload
		types:    types
		item_ids: payload.item_ids.clone()
		allowed:  payload.allowed.clone()
	}
	s.active = true
}

// can_drop returns the effect a drop would have, without changing the hover. It is preferred
// when both sides allow that, otherwise the first effect in the target's order that the
// payload allows too. It is none without an active drag and when the target refuses the
// position, the types, the effects or a self-drop. An unknown target is an error.
pub fn (s &Session) can_drop(target_id string, pos DropPosition, preferred Effect) !Effect {
	s.check_init()!
	return s.negotiate(s.find(target_id)!, pos, preferred)
}

// hover points the active drag at a target and returns the effect that can_drop gives. A
// refusing target is still hovered, with effect none, so the caller can show the refusal.
pub fn (mut s Session) hover(target_id string, pos DropPosition, preferred Effect) !Effect {
	s.check_active()!
	effect := s.negotiate(s.find(target_id)!, pos, preferred)
	s.over = Hover{target_id, pos, effect}
	return effect
}

// clear_hover forgets the hovered target and keeps the drag active. Without a hover it does
// nothing, so a late pointer-leave event is harmless.
pub fn (mut s Session) clear_hover() ! {
	s.check_init()!
	s.over = Hover{}
}

// step_target hovers the delta-th next (or, when negative, previous) target that would take
// the drag at pos, and returns its id. It goes through targets in registration order and
// wraps around at both ends. Without a hover, 1 is the first such target and -1 the last.
pub fn (mut s Session) step_target(delta int, pos DropPosition, preferred Effect) !string {
	s.check_active()!
	if delta == 0 {
		return error('dragdrop: delta must not be 0')
	}
	mut ready := []Hover{}
	mut rank := 0
	mut on_ready := false
	for target in s.targets {
		effect := s.negotiate(target, pos, preferred)
		if target.id == s.over.target_id {
			rank = ready.len
			on_ready = effect != .none
		}
		if effect != .none {
			ready << Hover{target.id, pos, effect}
		}
	}
	if ready.len == 0 {
		return error('dragdrop: no registered target takes this drag')
	}
	// When the hovered target is not in ready, rank already names the one after it. Taking
	// the remainder of skip before adding keeps the sum in range for every int.
	skip := if delta > 0 && !on_ready { delta - 1 } else { delta }
	at := (rank + skip % ready.len + ready.len) % ready.len
	s.over = ready[at]
	return s.over.target_id
}

// drop ends the drag on the hovered target and returns what to apply. Without a hover, or
// when the hovered target refuses, it is an error and the drag stays active.
pub fn (mut s Session) drop() !DropOutcome {
	s.check_active()!
	if s.over.effect == .none {
		return error('dragdrop: no hovered target takes this drag')
	}
	outcome := DropOutcome{
		source_id: s.payload.source_id
		target_id: s.over.target_id
		position:  s.over.position
		effect:    s.over.effect
		item_ids:  s.payload.item_ids.clone()
	}
	s.cancel()!
	return outcome
}

// cancel ends the drag without a drop and keeps the targets. Without a drag it does nothing.
pub fn (mut s Session) cancel() ! {
	s.check_init()!
	s.active = false
	s.payload = Payload{}
	s.over = Hover{}
}

// is_active reports whether a drag is in progress.
pub fn (s &Session) is_active() bool {
	return s.active
}

// hovered_target_id returns the hovered target, or an empty string without one.
pub fn (s &Session) hovered_target_id() string {
	return s.over.target_id
}

// hovered_effect returns the effect a drop would have now, or none without a hover.
pub fn (s &Session) hovered_effect() Effect {
	return s.over.effect
}

// hovered_position returns the hovered position, which is before when nothing is hovered.
pub fn (s &Session) hovered_position() DropPosition {
	return s.over.position
}

// reorder_index returns the index an item has after it moves from from_index to just before
// or after the item at target_index. Both indices refer to the list before the move.
pub fn reorder_index(item_count int, from_index int, target_index int, pos DropPosition) !int {
	// No index passes when item_count is 0 or negative.
	if from_index < 0 || from_index >= item_count || target_index < 0 || target_index >= item_count {
		return error('dragdrop: index is out of range')
	}
	if pos == .inside {
		return error('dragdrop: a list position must be before or after')
	}
	gap := if pos == .after { target_index + 1 } else { target_index }
	// Taking the item out first shifts every later gap down by one.
	return if from_index < gap { gap - 1 } else { gap }
}

fn (s &Session) check_init() ! {
	if !s.initialized {
		return error('dragdrop: session must be created with new_session')
	}
}

fn (s &Session) check_active() ! {
	s.check_init()!
	if !s.active {
		return error('dragdrop: no drag is active')
	}
}

fn (s &Session) find(id string) !TargetSpec {
	for target in s.targets {
		if target.id == id {
			return target
		}
	}
	return error('dragdrop: target is not registered')
}

fn (s &Session) negotiate(target TargetSpec, pos DropPosition, preferred Effect) Effect {
	is_self := target.id == s.payload.source_id || target.id in s.payload.item_ids
	if !s.active || pos !in target.positions || (is_self && !target.allow_self_drop)
		|| !s.payload.types.any(accepts_type(target.accepts, it)) {
		return .none
	}
	shared := target.allowed.filter(it in s.payload.allowed)
	if shared.len == 0 {
		return .none
	}
	return if preferred in shared { preferred } else { shared[0] }
}

// accepts_type compares normalized names. A wildcard keeps its slash, so `image/*` takes
// neither `image` nor `imagery/png`.
fn accepts_type(accepts []string, name string) bool {
	return accepts.any(it == name || (it.ends_with('/*') && name.starts_with(it[..it.len - 1])))
}

fn check_allowed(allowed []Effect) ! {
	if allowed.len == 0 || allowed.len > 3 || allowed.any(it == .none) {
		return error('dragdrop: allowed must have 1 to 3 entries, each copy, move or link')
	}
}

// normalize_types returns the names in lower case. Errors never repeat the rejected text.
fn normalize_types(label string, names []string, wildcards bool) ![]string {
	if names.len == 0 || names.len > max_types {
		return error('dragdrop: ${label} must have 1 to ${max_types} entries')
	}
	for name in names {
		if name == '' || name.len > max_text_len || !is_type(name, wildcards) {
			return error('dragdrop: ${label} has a malformed type')
		}
	}
	return names.map(it.to_lower_ascii())
}

// is_type takes one or two restricted names of RFC 6838: ASCII, at most 127 characters each.
fn is_type(name string, wildcards bool) bool {
	parts := name.split('/')
	for i, part in parts {
		if wildcards && i == 1 && part == '*' {
			continue
		}
		if part == '' || part.len > 127 || !part[0].is_alnum()
			|| !part.bytes().all(it.is_alnum() || r'!#$&-^_.+'.contains_u8(it)) {
			return false
		}
	}
	return parts.len <= 2
}

// check_id requires UTF-8 without control characters or any of the 25 White_Space code
// points. Errors never repeat the rejected text.
fn check_id(label string, text string) ! {
	if text == '' || text.len > max_text_len {
		return error('dragdrop: ${label} must have 1 to ${max_text_len} bytes')
	}
	mut i := 0
	for i < text.len {
		code, width := decode_at(text, i)
		if code <= 0x20 || (code >= 0x7f && code <= 0xa0) || (code >= 0x2000 && code <= 0x200a)
			|| code in [u32(0x1680), 0x2028, 0x2029, 0x202f, 0x205f, 0x3000] {
			return error('dragdrop: ${label} must be UTF-8 without white space or control characters')
		}
		i += width
	}
}

// decode_at returns the code point at byte i and its width. A malformed sequence decodes as
// U+0000, which check_id refuses like any other control character.
fn decode_at(text string, i int) (u32, int) {
	lead := u32(text[i])
	if lead < 0x80 {
		return lead, 1
	}
	width := utf8_char_len(text[i])
	if lead < 0xc2 || lead > 0xf4 || i + width > text.len {
		return u32(0), 1
	}
	mut code := lead & (u32(0x7f) >> width)
	for next in text[i + 1..i + width] {
		if next < 0x80 || next > 0xbf {
			return u32(0), 1
		}
		code = (code << 6) | u32(next & 0x3f)
	}
	overlong := (width == 3 && code < 0x800) || (width == 4 && code < 0x10000)
	if overlong || code > 0x10ffff || (code >= 0xd800 && code <= 0xdfff) {
		return u32(0), 1
	}
	return code, width
}
