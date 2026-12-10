// Module prefs keeps typed preferences in four layers, checks every value against a declared key
// and tells which layer a value came from. It reads and writes no files and has no global state.
module prefs

import math

pub const max_keys = 512 // Keys defined in one Store.
pub const max_key_len = 128 // Bytes in a key.
pub const max_text_len = 1024 // Upper limit and default of KeySpec.max_len.
pub const max_choices = 64 // Choices of one key.
pub const redacted_text = '[REDACTED]' // Description.display of every secret key.

// Layer is where a value is set. A later layer wins over an earlier one.
pub enum Layer {
	defaults // KeySpec.default_value. Only define sets it.
	user
	workspace
	session
}

// ValueKind is the type of a value.
pub enum ValueKind {
	boolean
	integer
	number
	text
}

// Value is one typed value. Only the field of its kind counts: a Store clears the others.
pub struct Value {
pub:
	kind     ValueKind
	bool_val bool
	int_val  i64
	num_val  f64
	text_val string
}

// KeySpec declares a key. The kind of default_value is the kind of the key.
pub struct KeySpec {
pub:
	key           string
	default_value Value
	has_min       bool // Apply int_min to an .integer key or num_min to a .number key.
	has_max       bool // Apply int_max to an .integer key or num_max to a .number key.
	int_min       i64
	int_max       i64
	num_min       f64
	num_max       f64
	max_len       int      // Bytes in a .text value. 0 means max_text_len.
	choices       []string // The only values a .text key accepts. Empty accepts any.
	secret        bool     // describe_all hides the value.
}

// Resolved is the value in effect for a key. It holds the real value of a secret key.
pub struct Resolved {
pub:
	key        string
	value      Value
	source     Layer // The layer that value came from.
	overridden bool  // source is not .defaults, even if value equals the default.
	secret     bool
}

// LayerValue is what one layer holds for a key. When is_set is false, value means nothing.
pub struct LayerValue {
pub:
	is_set bool
	value  Value
}

// Description is a key to show or log: display is redacted_text if the key is secret.
pub struct Description {
pub:
	key        string
	kind       ValueKind
	display    string
	source     Layer
	overridden bool
	secret     bool
}

// Store holds the defined keys and what each layer sets. Value copies are independent. Construct it
// with new_store: Store{} fails closed, and so does one decoded from JSON, which skips every field.
pub struct Store {
	initialized bool @[skip]
mut:
	// The array and the maps are cloned before a change, since value copies share them.
	specs     []KeySpec        @[skip] // Sorted by key.
	user      map[string]Value @[skip]
	workspace map[string]Value @[skip]
	session   map[string]Value @[skip]
}

// bool_value returns a .boolean value.
pub fn bool_value(v bool) Value { return Value{ kind: .boolean, bool_val: v } }

// int_value returns an .integer value.
pub fn int_value(v i64) Value { return Value{ kind: .integer, int_val: v } }

// num_value returns a .number value.
pub fn num_value(v f64) Value { return Value{ kind: .number, num_val: v } }

// text_value returns a .text value.
pub fn text_value(v string) Value { return Value{ kind: .text, text_val: v } }

// new_store creates a Store without keys.
pub fn new_store() Store { return Store{ initialized: true } }

// key_count returns the number of defined keys.
pub fn (s &Store) key_count() int { return s.specs.len }

// keys returns the defined keys in byte order.
pub fn (s &Store) keys() []string { return s.specs.map(it.key) }

// define declares a key. Its default has to meet its constraints too.
pub fn (mut s Store) define(spec KeySpec) ! {
	s.check_initialized()!
	check_key(spec.key)!
	if spec.key in s.keys() { return error('prefs: key is already defined') }
	if s.specs.len >= max_keys { return error('prefs: at most ${max_keys} keys can be defined') }
	check_constraints(spec)!
	fallback := checked(spec, 'default_value', spec.default_value)!
	mut next := s.specs.clone()
	// The caller may go on changing its own array of choices.
	next << KeySpec{ ...spec, default_value: fallback, choices: spec.choices.clone() }
	next.sort(a.key < b.key)
	s.specs = next
}

// set stores a value for a defined key in any layer but .defaults.
pub fn (mut s Store) set(layer Layer, key string, value Value) ! {
	s.check_writable(layer)!
	stored := checked(s.spec_of(key)!, 'value', value)!
	s.write(layer, key, LayerValue{ is_set: true, value: stored })
}

// unset removes a key from any layer but .defaults and reports whether it was set there.
pub fn (mut s Store) unset(layer Layer, key string) !bool {
	s.check_writable(layer)!
	if !s.get_at(layer, key)!.is_set { return false }
	s.write(layer, key, LayerValue{})
	return true
}

// reset_layer unsets every key in any layer but .defaults and returns how many were set.
pub fn (mut s Store) reset_layer(layer Layer) !int {
	overrides := s.overrides_in(layer)!
	match layer {
		.defaults {} // Refused by overrides_in.
		.user { s.user = map[string]Value{} }
		.workspace { s.workspace = map[string]Value{} }
		.session { s.session = map[string]Value{} }
	}
	return overrides.len
}

// resolve returns the value in effect for a key and the layer it came from.
pub fn (s &Store) resolve(key string) !Resolved { return s.winner(s.spec_of(key)!) }

// get_at returns what one layer holds for a key, whatever the others hold. .defaults is always set.
pub fn (s &Store) get_at(layer Layer, key string) !LayerValue {
	check_layer(layer)!
	return s.value_in(layer, s.spec_of(key)!)
}

// overrides_in returns the keys set in any layer but .defaults, in byte order.
pub fn (s &Store) overrides_in(layer Layer) ![]string {
	s.check_writable(layer)!
	mut keys := []string{}
	for spec in s.specs {
		if s.value_in(layer, spec).is_set { keys << spec.key }
	}
	return keys
}

// describe_all returns every key in byte order with its value as text, or redacted_text if secret.
pub fn (s &Store) describe_all() ![]Description {
	s.check_initialized()!
	mut rows := []Description{cap: s.specs.len}
	for spec in s.specs {
		top := s.winner(spec)
		display := if spec.secret { redacted_text } else { display_text(top.value) }
		rows << Description{
			key:        spec.key
			kind:       top.value.kind
			display:    display
			source:     top.source
			overridden: top.overridden
			secret:     spec.secret
		}
	}
	return rows
}

fn (s &Store) check_initialized() ! {
	if !s.initialized { return error('prefs: construct the store with new_store') }
}

fn (s &Store) check_writable(layer Layer) ! {
	s.check_initialized()!
	check_layer(layer)!
	if layer == .defaults { return error('prefs: only define sets the defaults layer') }
}

// check_layer refuses a number without a name, which an unsafe cast can put in an enum.
fn check_layer(layer Layer) ! {
	if layer !in [.defaults, .user, .workspace, .session] { return error('prefs: unknown layer') }
}

fn (s &Store) spec_of(key string) !KeySpec {
	s.check_initialized()!
	check_key(key)!
	for spec in s.specs {
		if spec.key == key { return spec }
	}
	return error('prefs: key is not defined')
}

fn (s &Store) value_in(layer Layer, spec KeySpec) LayerValue {
	mut value := spec.default_value
	match layer {
		.defaults {}
		.user { value = s.user[spec.key] or { return LayerValue{} } }
		.workspace { value = s.workspace[spec.key] or { return LayerValue{} } }
		.session { value = s.session[spec.key] or { return LayerValue{} } }
	}
	return LayerValue{ is_set: true, value: value }
}

fn (s &Store) winner(spec KeySpec) Resolved {
	mut source := Layer.defaults
	for layer in [Layer.user, .workspace, .session] {
		if s.value_in(layer, spec).is_set { source = layer }
	}
	top := s.value_in(source, spec).value
	return Resolved{ key: spec.key, value: top, source: source, overridden: source != .defaults, secret: spec.secret }
}

fn (mut s Store) write(layer Layer, key string, entry LayerValue) {
	match layer {
		.defaults {} // Refused by check_writable.
		.user { s.user = with_entry(s.user, key, entry) }
		.workspace { s.workspace = with_entry(s.workspace, key, entry) }
		.session { s.session = with_entry(s.session, key, entry) }
	}
}

// with_entry returns a copy of values with key set to entry, or without key if entry is not set.
fn with_entry(values map[string]Value, key string, entry LayerValue) map[string]Value {
	mut next := values.clone()
	if entry.is_set { next[key] = entry.value } else { next.delete(key) }
	return next
}

fn display_text(value Value) string {
	match value.kind {
		.boolean { return value.bool_val.str() }
		.integer { return value.int_val.str() }
		.number { return if value.num_val == 0 { '0.0' } else { value.num_val.str() } } // No '-0.0'.
		.text { return value.text_val }
	}
}

// The errors below never repeat a key or a value, since either may be a secret.
fn check_key(key string) ! {
	if key == '' { return error('prefs: key must not be empty') }
	spaces := check_line('key', key, max_key_len)!
	if spaces > 0 { return error('prefs: key must not contain white space') }
}

// check_constraints leaves a min above max to checked, since no default fits such a range.
fn check_constraints(spec KeySpec) ! {
	kind := spec.default_value.kind
	if kind !in [.boolean, .integer, .number, .text] { return error('prefs: unknown kind') }
	if (spec.has_min || spec.has_max) && kind != .integer && kind != .number {
		return error('prefs: only .integer and .number keys can have a min or max')
	}
	if (kind != .integer && (spec.int_min != 0 || spec.int_max != 0))
		|| (kind != .number && (spec.num_min != 0 || spec.num_max != 0)) { // NaN is not 0 either.
		return error('prefs: int_min and int_max are for .integer keys, num_min and num_max for .number keys')
	}
	if kind != .text && (spec.max_len != 0 || spec.choices.len > 0) {
		return error('prefs: only .text keys can have max_len or choices')
	}
	if kind == .number && ((spec.has_min && !math.is_finite(spec.num_min))
		|| (spec.has_max && !math.is_finite(spec.num_max))) {
		return error('prefs: min and max must be finite')
	}
	if spec.max_len < 0 || spec.max_len > max_text_len {
		return error('prefs: max_len must be from 0 to ${max_text_len}')
	}
	if spec.choices.len > max_choices { return error('prefs: at most ${max_choices} choices') }
	for i, choice in spec.choices {
		check_line('choice', choice, text_limit(spec))!
		if choice in spec.choices[..i] { return error('prefs: choices must not repeat') }
	}
}

fn text_limit(spec KeySpec) int {
	return if spec.max_len == 0 { max_text_len } else { spec.max_len }
}

// checked returns value with only the field of its kind, so that nothing unchecked is stored.
fn checked(spec KeySpec, label string, value Value) !Value {
	if value.kind != spec.default_value.kind { return error('prefs: ${label} has the wrong kind') }
	if value.kind == .boolean { return bool_value(value.bool_val) }
	if value.kind == .text {
		check_line(label, value.text_val, text_limit(spec))!
		if spec.choices.len > 0 && value.text_val !in spec.choices {
			return error('prefs: ${label} must be one of the choices')
		}
		return text_value(value.text_val)
	}
	is_int := value.kind == .integer
	if !is_int && !math.is_finite(value.num_val) { return error('prefs: ${label} must be finite') }
	below := if is_int { value.int_val < spec.int_min } else { value.num_val < spec.num_min }
	above := if is_int { value.int_val > spec.int_max } else { value.num_val > spec.num_max }
	if (spec.has_min && below) || (spec.has_max && above) {
		return error('prefs: ${label} must be within min and max')
	}
	return if is_int { int_value(value.int_val) } else { num_value(value.num_val) }
}

// check_line accepts one line of UTF-8 (RFC 3629) without controls and counts its white space.
fn check_line(label string, text string, limit int) !int {
	if text.len > limit { return error('prefs: ${label} must not be longer than ${limit} bytes') }
	mut spaces := 0
	mut i := 0
	for i < text.len {
		code, width := decode_at(text, i)
		if width == 0 { return error('prefs: ${label} must be valid UTF-8') }
		if code < 0x20 || (code >= 0x7f && code <= 0x9f) || code == 0x2028 || code == 0x2029 {
			return error('prefs: ${label} must not contain control characters or line separators')
		}
		// With the six controls and two separators rejected above, these are all 25 of White_Space.
		if code == 0x20 || code == 0xa0 || code == 0x1680 || (code >= 0x2000 && code <= 0x200a)
			|| code == 0x202f || code == 0x205f || code == 0x3000 {
			spaces++
		}
		i += width
	}
	return spaces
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
