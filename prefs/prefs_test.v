module prefs

import math
import x.json2

const not_constructed = 'prefs: construct the store with new_store'
const not_defined = 'prefs: key is not defined'
const defaults_refused = 'prefs: only define sets the defaults layer'
const unknown_layer = 'prefs: unknown layer'
const value_range = 'prefs: value must be within min and max'
const default_range = 'prefs: default_value must be within min and max'
const other_bounds = 'prefs: int_min and int_max are for .integer keys, num_min and num_max for .number keys'
const controls = 'must not contain control characters or line separators'
const all_layers = [Layer.defaults, .user, .workspace, .session]!
const upper_layers = [Layer.user, .workspace, .session]!

// store_of defines the given keys in a new store.
fn store_of(specs []KeySpec) !Store {
	mut s := new_store()
	for spec in specs {
		s.define(spec)!
	}
	return s
}

fn define_error(mut s Store, spec KeySpec) string {
	s.define(spec) or { return err.msg() }
	return ''
}

// spec_error tries to define one key in a new store and expects a rejected one to add nothing.
fn spec_error(spec KeySpec) string {
	mut s := new_store()
	message := define_error(mut s, spec)
	count := if message == '' { 1 } else { 0 }
	assert s.key_count() == count
	return message
}

fn set_error(mut s Store, layer Layer, key string, value Value) string {
	s.set(layer, key, value) or { return err.msg() }
	return ''
}

fn unset_error(mut s Store, layer Layer, key string) string {
	s.unset(layer, key) or { return err.msg() }
	return ''
}

fn reset_error(mut s Store, layer Layer) string {
	s.reset_layer(layer) or { return err.msg() }
	return ''
}

fn resolve_error(s Store, key string) string {
	s.resolve(key) or { return err.msg() }
	return ''
}

fn get_error(s Store, layer Layer, key string) string {
	s.get_at(layer, key) or { return err.msg() }
	return ''
}

fn overrides_error(s Store, layer Layer) string {
	s.overrides_in(layer) or { return err.msg() }
	return ''
}

fn describe_error(s Store) string {
	s.describe_all() or { return err.msg() }
	return ''
}

// contents lists what each layer holds for each key: 'a: d|u|-|s' has nothing in .workspace.
fn contents(s Store) ![]string {
	mut lines := []string{}
	for key in s.keys() {
		mut parts := []string{}
		for layer in all_layers {
			held := s.get_at(layer, key)!
			part := if held.is_set { display_text(held.value) } else { '-' }
			parts << part
		}
		joined := parts.join('|')
		lines << '${key}: ${joined}'
	}
	return lines
}

// in_effect is the value in effect and its layer, such as 'dark@user'.
fn in_effect(s Store, key string) !string {
	top := s.resolve(key)!
	assert top.key == key && top.overridden == (top.source != .defaults)
	shown := display_text(top.value)
	return '${shown}@${top.source}'
}

// check_fails_closed expects an unconstructed store to be empty and to refuse every other call.
fn check_fails_closed(store Store) {
	mut s := store
	assert s.key_count() == 0 && s.keys().len == 0
	defining := define_error(mut s, KeySpec{ key: 'a' })
	assert defining == not_constructed
	for layer in all_layers {
		setting := set_error(mut s, layer, 'a', text_value('x'))
		unsetting := unset_error(mut s, layer, 'a')
		resetting := reset_error(mut s, layer)
		getting := get_error(s, layer, 'a')
		listing := overrides_error(s, layer)
		assert setting == not_constructed
		assert unsetting == not_constructed
		assert resetting == not_constructed
		assert getting == not_constructed
		assert listing == not_constructed
	}
	resolving := resolve_error(s, 'a')
	describing := describe_error(s)
	assert resolving == not_constructed
	assert describing == not_constructed
	assert s.key_count() == 0 && s.keys().len == 0
}

fn test_zero_value_fails_closed() {
	check_fails_closed(Store{})
}

fn test_json_decoding_cannot_fill_in_a_store() {
	value := '{"kind":"text","text_val":"forged"}'
	specs := '"specs":[{"key":"a","default_value":${value}}]'
	layers := '"user":{"a":${value}},"workspace":{"a":${value}},"session":{"a":${value}}'
	decoded := json2.decode[Store]('{"initialized":true,${specs},${layers}}')!
	check_fails_closed(decoded)
	assert !decoded.initialized && decoded.specs.len == 0
	assert decoded.user.len == 0 && decoded.workspace.len == 0 && decoded.session.len == 0
}

fn test_readme_example() {
	mut store := new_store()
	store.define(KeySpec{ key: 'editor.tab_size', default_value: int_value(4), has_min: true, int_min: 1 })!
	store.define(KeySpec{ key: 'sync.token', default_value: text_value(''), secret: true })!
	store.set(.user, 'editor.tab_size', int_value(2))!
	store.set(.workspace, 'editor.tab_size', int_value(8))!
	size := store.resolve('editor.tab_size')!
	assert size.value.int_val == 8 && size.source == .workspace
	rows := store.describe_all()!
	assert rows.map(it.display) == ['8', '[REDACTED]']
}

fn test_empty_store() {
	mut s := new_store()
	rows := s.describe_all()!
	assert s.key_count() == 0 && s.keys().len == 0 && rows.len == 0
	for layer in upper_layers {
		listed := s.overrides_in(layer)!
		cleared := s.reset_layer(layer)!
		assert listed.len == 0 && cleared == 0
	}
	resolving := resolve_error(s, 'a')
	assert resolving == not_defined
}

fn test_the_highest_layer_that_is_set_wins() {
	// Bit i of mask sets upper_layers[i].
	expected := ['0@defaults', '1@user', '2@workspace', '2@workspace', '3@session', '3@session',
		'3@session', '3@session']
	for mask in 0 .. 8 {
		for order in [[0, 1, 2], [2, 1, 0]] {
			mut s := store_of([KeySpec{ key: 'a', default_value: int_value(0) }])!
			for i in order {
				if ((mask >> i) & 1) == 1 {
					s.set(upper_layers[i], 'a', int_value(i + 1))!
				}
			}
			shown := in_effect(s, 'a')!
			assert shown == expected[mask]
			for i, layer in upper_layers {
				held := s.get_at(layer, 'a')!
				listed := s.overrides_in(layer)!
				is_set := ((mask >> i) & 1) == 1
				value := if is_set { int_value(i + 1) } else { Value{} }
				count := if is_set { 1 } else { 0 }
				assert held.is_set == is_set && held.value == value && listed.len == count
			}
			base := s.get_at(.defaults, 'a')!
			assert base.is_set && base.value == int_value(0)
		}
	}
}

fn test_keys_cascade_one_by_one() {
	s := populated()!
	mut shown := []string{}
	for key in s.keys() {
		top := in_effect(s, key)!
		shown << top
	}
	assert shown == ['as@session', 'bw@workspace', 'cu@user', 'dd@defaults']
	rows := s.describe_all()!
	assert rows.map(it.display) == ['as', 'bw', 'cu', 'dd']
	assert rows.map(it.source.str()) == ['session', 'workspace', 'user', 'defaults']
	assert rows.map(it.overridden) == [true, true, true, false]
	in_user := s.overrides_in(.user)!
	in_workspace := s.overrides_in(.workspace)!
	in_session := s.overrides_in(.session)!
	assert in_user == ['a', 'b', 'c'] && in_workspace == ['a', 'b'] && in_session == ['a']
}

fn test_setting_the_default_value_still_overrides() {
	mut s := store_of([KeySpec{ key: 'a', default_value: bool_value(true) }])!
	before := s.resolve('a')!
	assert !before.overridden && before.source == .defaults
	s.set(.user, 'a', bool_value(true))!
	after := s.resolve('a')!
	listed := s.overrides_in(.user)!
	assert after.overridden && after.source == .user && after.value == before.value
	assert listed == ['a']
}

fn test_unset_shows_the_layers_below() {
	mut s := populated()!
	mut seen := []string{}
	for layer in [Layer.session, .workspace, .user] {
		removed := s.unset(layer, 'a')!
		again := s.unset(layer, 'a')!
		assert removed && !again
		shown := in_effect(s, 'a')!
		seen << shown
	}
	assert seen == ['aw@workspace', 'au@user', 'ad@defaults']
	left := contents(s)!
	assert left == ['a: ad|-|-|-', 'b: bd|bu|bw|-', 'c: cd|cu|-|-', 'd: dd|-|-|-']
	never_set := s.unset(.user, 'd')!
	unknown := unset_error(mut s, .user, 'missing')
	assert !never_set && unknown == not_defined
}

fn test_reset_layer_clears_only_that_layer() {
	expected := [
		['a: ad|-|aw|as', 'b: bd|-|bw|-', 'c: cd|-|-|-', 'd: dd|-|-|-'],
		['a: ad|au|-|as', 'b: bd|bu|-|-', 'c: cd|cu|-|-', 'd: dd|-|-|-'],
		['a: ad|au|aw|-', 'b: bd|bu|bw|-', 'c: cd|cu|-|-', 'd: dd|-|-|-'],
	]
	for i, layer in upper_layers {
		mut s := populated()!
		cleared := s.reset_layer(layer)!
		again := s.reset_layer(layer)!
		left := contents(s)!
		assert cleared == 3 - i && again == 0 && left == expected[i]

		// The layer can be used again.
		s.set(layer, 'd', text_value('new'))!
		listed := s.overrides_in(layer)!
		assert listed == ['d']
	}
}

fn test_only_define_sets_the_defaults_layer() {
	mut s := populated()!
	setting := set_error(mut s, .defaults, 'a', text_value('x'))
	unsetting := unset_error(mut s, .defaults, 'a')
	resetting := reset_error(mut s, .defaults)
	listing := overrides_error(s, .defaults)
	assert setting == defaults_refused && unsetting == defaults_refused
	assert resetting == defaults_refused && listing == defaults_refused
	check_untouched(s)!
}

// An unsafe cast can give an enum a number without a name, here one past the last and two far off.
fn test_layers_without_a_name_are_refused() {
	for number in [4, 42, -1] {
		layer := unsafe { Layer(number) }
		mut s := populated()!
		setting := set_error(mut s, layer, 'a', text_value('x'))
		unsetting := unset_error(mut s, layer, 'a')
		resetting := reset_error(mut s, layer)
		getting := get_error(s, layer, 'a')
		listing := overrides_error(s, layer)
		assert setting == unknown_layer
		assert unsetting == unknown_layer
		assert resetting == unknown_layer
		assert getting == unknown_layer
		assert listing == unknown_layer
		check_untouched(s)!
	}
}

fn test_kinds_without_a_name_are_refused() {
	for number in [4, 42, -1] {
		kind := unsafe { ValueKind(number) }
		odd := Value{ kind: kind, bool_val: true, int_val: 1, num_val: 1, text_val: 'x' }
		mut s := populated()!
		plain := define_error(mut s, KeySpec{ key: 'e', default_value: odd })
		bounded := define_error(mut s, KeySpec{ key: 'e', default_value: odd, has_min: true })
		assert plain == 'prefs: unknown kind'
		assert bounded == 'prefs: unknown kind'
		check_untouched(s)!
		for own in [bool_value(false), int_value(0), num_value(0), text_value('')] {
			mut single := store_of([KeySpec{ key: 'a', default_value: own }])!
			setting := set_error(mut single, .user, 'a', odd)
			top := single.resolve('a')!
			assert setting == 'prefs: value has the wrong kind'
			assert top.value == own && top.source == .defaults
		}
	}
}

fn test_rejected_changes_change_nothing() {
	mut s := populated()!
	duplicate := define_error(mut s, KeySpec{ key: 'a', default_value: int_value(1) })
	bad_default := define_error(mut s, KeySpec{ key: 'e', default_value: num_value(math.nan()) })
	assert duplicate == 'prefs: key is already defined'
	assert bad_default == 'prefs: default_value must be finite'
	check_untouched(s)!
	for layer in upper_layers {
		wrong_kind := set_error(mut s, layer, 'a', int_value(1))
		two_lines := set_error(mut s, layer, 'a', text_value('two\nlines'))
		unknown := set_error(mut s, layer, 'missing', text_value('x'))
		assert wrong_kind == 'prefs: value has the wrong kind'
		assert two_lines == 'prefs: value ${controls}' && unknown == not_defined
		check_untouched(s)!
	}
}

fn test_key_limit_and_order() {
	mut s := new_store()
	for i in 0 .. max_keys {
		number := max_keys - 1 - i
		s.define(KeySpec{ key: 'k${number:03d}' })!
	}
	assert s.key_count() == 512
	extra := define_error(mut s, KeySpec{ key: 'extra' })
	resolving := resolve_error(s, 'extra')
	assert extra == 'prefs: at most 512 keys can be defined' && resolving == not_defined
	assert s.key_count() == 512
	keys := s.keys()
	rows := s.describe_all()!
	for i in 0 .. max_keys {
		assert keys[i] == 'k${i:03d}' && rows[i].key == keys[i]
	}
	for key in ['k300', 'k007', 'k511'] {
		s.set(.user, key, bool_value(true))!
	}
	listed := s.overrides_in(.user)!
	assert listed == ['k007', 'k300', 'k511']

	// Byte order puts upper case first and a longer key after its prefix.
	e_acute := rune(0xe9).str()
	mut mixed := new_store()
	for key in ['ab', 'b', e_acute, 'a', 'B', 'a.b'] {
		mixed.define(KeySpec{ key: key })!
	}
	assert mixed.keys() == ['B', 'a', 'a.b', 'ab', 'b', e_acute]
}

fn test_kinds_are_never_converted() {
	samples := [bool_value(true), int_value(1), num_value(1), text_value('1')]
	assert samples.map(it.kind.str()) == ['boolean', 'integer', 'number', 'text']
	for own in samples {
		for other in samples {
			mut s := store_of([KeySpec{ key: 'a', default_value: own }])!
			message := set_error(mut s, .user, 'a', other)
			held := s.get_at(.user, 'a')!
			fits := other.kind == own.kind
			expected := if fits { '' } else { 'prefs: value has the wrong kind' }
			assert message == expected && held.is_set == fits
			top := s.resolve('a')!
			assert top.value == own
		}
	}
}

fn test_only_the_field_of_the_kind_is_kept() {
	noise := 'hidden\n'.repeat(1000)
	expected := [bool_value(true), int_value(7), num_value(1.5), text_value('kept')]
	for clean in expected {
		text := if clean.kind == .text { 'kept' } else { noise }
		number := if clean.kind == .number { f64(1.5) } else { math.nan() }
		mixed := Value{ kind: clean.kind, bool_val: true, int_val: 7, num_val: number, text_val: text }
		mut s := store_of([KeySpec{ key: 'a', default_value: mixed }])!
		s.set(.session, 'a', mixed)!
		base := s.get_at(.defaults, 'a')!
		top := s.resolve('a')!
		assert base.value == clean && top.value == clean && top.source == .session
	}
}

fn test_integer_range() {
	both := KeySpec{
		key:           'a'
		default_value: int_value(0)
		has_min:       true
		has_max:       true
		int_min:       -3
		int_max:       5
	}
	mut s := store_of([both])!
	for value in [i64(-3), 0, 5] {
		s.set(.user, 'a', int_value(value))!
		top := s.resolve('a')!
		assert top.value.int_val == value
	}
	for value in [i64(-4), 6, min_i64, max_i64] {
		message := set_error(mut s, .user, 'a', int_value(value))
		top := s.resolve('a')!
		assert message == value_range && top.value.int_val == 5
	}
	for value in [i64(-4), 6] {
		message := spec_error(KeySpec{ ...both, default_value: int_value(value) })
		assert message == default_range
	}

	// A min above max fits no default. A min equal to max fits one.
	for value in [i64(2), 3, 4, 5, 6] {
		reversed := spec_error(KeySpec{ ...both, default_value: int_value(value), int_min: 5, int_max: 3 })
		assert reversed == default_range
	}
	single := spec_error(KeySpec{ ...both, default_value: int_value(5), int_min: 5 })
	assert single == ''

	// Each bound counts only with its own flag.
	mut partial := new_store()
	partial.define(KeySpec{ ...both, key: 'min', has_max: false })!
	partial.define(KeySpec{ ...both, key: 'max', has_min: false })!
	partial.define(KeySpec{ ...both, key: 'none', has_min: false, has_max: false })!
	min_low := set_error(mut partial, .user, 'min', int_value(-4))
	min_high := set_error(mut partial, .user, 'min', int_value(max_i64))
	max_low := set_error(mut partial, .user, 'max', int_value(min_i64))
	max_high := set_error(mut partial, .user, 'max', int_value(6))
	none_low := set_error(mut partial, .user, 'none', int_value(min_i64))
	none_high := set_error(mut partial, .user, 'none', int_value(max_i64))
	assert min_low == value_range && min_high == '' && max_low == '' && max_high == value_range
	assert none_low == '' && none_high == ''
}

fn test_number_range() {
	both := KeySpec{
		key:           'a'
		default_value: num_value(0.5)
		has_min:       true
		has_max:       true
		num_min:       -0.25
		num_max:       1.5
	}
	mut s := store_of([both])!
	for value in [-0.25, 0.0, 1.5] {
		s.set(.user, 'a', num_value(value))!
		top := s.resolve('a')!
		assert top.value.num_val == value
	}
	for value in [-0.2500001, 1.5000001, -1e300, 1e300] {
		message := set_error(mut s, .user, 'a', num_value(value))
		top := s.resolve('a')!
		assert message == value_range && top.value.num_val == 1.5
	}
	for value in [-0.5, 2.0] {
		message := spec_error(KeySpec{ ...both, default_value: num_value(value) })
		assert message == default_range
	}
	reversed := spec_error(KeySpec{ ...both, num_min: 1.0, num_max: 0.0 })
	single := spec_error(KeySpec{ ...both, num_min: 0.5, num_max: 0.5 })
	assert reversed == default_range && single == ''
	mut partial := new_store()
	partial.define(KeySpec{ ...both, key: 'min', has_max: false })!
	partial.define(KeySpec{ ...both, key: 'max', has_min: false })!
	min_low := set_error(mut partial, .user, 'min', num_value(-0.5))
	min_high := set_error(mut partial, .user, 'min', num_value(1e300))
	max_low := set_error(mut partial, .user, 'max', num_value(-1e300))
	max_high := set_error(mut partial, .user, 'max', num_value(2.0))
	assert min_low == value_range && min_high == '' && max_low == '' && max_high == value_range
}

fn test_numbers_must_be_finite() {
	free := KeySpec{ key: 'a', default_value: num_value(0) }
	mut s := store_of([free])!
	for bad in [math.nan(), math.inf(1), math.inf(-1)] {
		setting := set_error(mut s, .user, 'a', num_value(bad))
		held := s.get_at(.user, 'a')!
		assert setting == 'prefs: value must be finite' && !held.is_set
		as_default := spec_error(KeySpec{ ...free, default_value: num_value(bad) })
		as_min := spec_error(KeySpec{ ...free, has_min: true, num_min: bad })
		as_max := spec_error(KeySpec{ ...free, has_max: true, num_max: bad })
		unused := spec_error(KeySpec{ ...free, num_min: bad, num_max: bad })
		assert as_default == 'prefs: default_value must be finite'
		assert as_min == 'prefs: min and max must be finite'
		assert as_max == 'prefs: min and max must be finite'
		assert unused == ''
	}
}

fn test_constraints_must_fit_the_kind() {
	for value in [bool_value(false), text_value('')] {
		with_min := spec_error(KeySpec{ key: 'a', default_value: value, has_min: true })
		with_max := spec_error(KeySpec{ key: 'a', default_value: value, has_max: true })
		assert with_min == 'prefs: only .integer and .number keys can have a min or max'
		assert with_max == 'prefs: only .integer and .number keys can have a min or max'
	}
	for value in [bool_value(false), int_value(0), num_value(0)] {
		with_len := spec_error(KeySpec{ key: 'a', default_value: value, max_len: 1 })
		with_choices := spec_error(KeySpec{ key: 'a', default_value: value, choices: ['0'] })
		assert with_len == 'prefs: only .text keys can have max_len or choices'
		assert with_choices == 'prefs: only .text keys can have max_len or choices'
	}
}

fn test_bounds_must_be_of_the_kind_of_the_key() {
	for has_bounds in [false, true] {
		number := KeySpec{ key: 'a', default_value: num_value(1.5), has_min: has_bounds, has_max: has_bounds, num_max: 2 }
		integer := KeySpec{ key: 'a', default_value: int_value(1), has_min: has_bounds, has_max: has_bounds, int_max: 2 }
		for bound in [i64(1), -1, min_i64, max_i64] {
			as_min := spec_error(KeySpec{ ...number, int_min: bound })
			as_max := spec_error(KeySpec{ ...number, int_max: bound })
			assert as_min == other_bounds && as_max == other_bounds
		}
		for bound in [0.5, -0.5, math.nan(), math.inf(1), math.inf(-1)] {
			as_min := spec_error(KeySpec{ ...integer, num_min: bound })
			as_max := spec_error(KeySpec{ ...integer, num_max: bound })
			assert as_min == other_bounds && as_max == other_bounds
		}
		own_number := spec_error(number)
		own_integer := spec_error(integer)
		assert own_number == '' && own_integer == ''
	}
	for value in [bool_value(false), text_value('')] {
		plain := KeySpec{ key: 'a', default_value: value }
		int_min := spec_error(KeySpec{ ...plain, int_min: 1 })
		int_max := spec_error(KeySpec{ ...plain, int_max: 1 })
		num_min := spec_error(KeySpec{ ...plain, num_min: math.nan() })
		num_max := spec_error(KeySpec{ ...plain, num_max: 0.5 })
		assert int_min == other_bounds && int_max == other_bounds
		assert num_min == other_bounds && num_max == other_bounds
	}
}

fn test_text_length() {
	e_acute := rune(0xe9).str() // Two bytes: lengths count bytes.
	longest := e_acute.repeat(512)
	assert longest.len == max_text_len
	for limit in [0, max_text_len] {
		mut s := store_of([KeySpec{ key: 'a', default_value: text_value(longest), max_len: limit }])!
		s.set(.user, 'a', text_value(longest))!
		too_long := set_error(mut s, .user, 'a', text_value(longest + 'x'))
		top := s.resolve('a')!
		assert too_long == 'prefs: value must not be longer than 1024 bytes'
		assert top.value.text_val == longest && top.source == .user
	}
	for limit in [-1, 1025] {
		message := spec_error(KeySpec{ key: 'a', default_value: text_value(''), max_len: limit })
		assert message == 'prefs: max_len must be from 0 to 1024'
	}
	mut limited := store_of([KeySpec{ key: 'a', default_value: text_value(''), max_len: 4 }])!
	for text in ['', 'four', e_acute + e_acute, ' two'] {
		limited.set(.user, 'a', text_value(text))!
		top := limited.resolve('a')!
		assert top.value.text_val == text
	}
	for text in ['fives', e_acute + e_acute + 'x'] {
		message := set_error(mut limited, .user, 'a', text_value(text))
		assert message == 'prefs: value must not be longer than 4 bytes'
	}
	long_default := spec_error(KeySpec{ key: 'a', default_value: text_value('fives'), max_len: 4 })
	assert long_default == 'prefs: default_value must not be longer than 4 bytes'
}

fn test_choices() {
	theme := KeySpec{
		key:           'theme'
		default_value: text_value('light')
		choices:       [
			'light',
			'dark',
			'',
		]
	}
	mut s := store_of([theme])!
	for text in ['dark', '', 'light'] {
		s.set(.user, 'theme', text_value(text))!
		top := s.resolve('theme')!
		assert top.value.text_val == text
	}
	for text in ['Dark', 'dar', 'dark ', 'blue'] {
		message := set_error(mut s, .user, 'theme', text_value(text))
		top := s.resolve('theme')!
		assert message == 'prefs: value must be one of the choices' && top.value.text_val == 'light'
	}
	missing := spec_error(KeySpec{ ...theme, default_value: text_value('blue') })
	repeated := spec_error(KeySpec{ ...theme, choices: ['light', 'dark', 'light'] })
	too_long := spec_error(KeySpec{ ...theme, choices: ['light', 'darker'], max_len: 5 })
	assert missing == 'prefs: default_value must be one of the choices'
	assert repeated == 'prefs: choices must not repeat'
	assert too_long == 'prefs: choice must not be longer than 5 bytes'

	mut many := []string{}
	for i in 0 .. max_choices {
		many << 'choice ${i}'
	}
	exact := spec_error(KeySpec{ key: 'a', default_value: text_value('choice 63'), choices: many })
	many << 'one more'
	extra := spec_error(KeySpec{ key: 'a', default_value: text_value('choice 63'), choices: many })
	assert many.len == 65 && exact == '' && extra == 'prefs: at most 64 choices'
}

fn test_the_caller_cannot_change_stored_choices() {
	mut choices := ['light', 'dark']
	mut s := store_of([KeySpec{ key: 'theme', default_value: text_value('light'), choices: choices }])!
	choices[1] = 'blue'
	changed := set_error(mut s, .user, 'theme', text_value('blue'))
	original := set_error(mut s, .user, 'theme', text_value('dark'))
	assert changed == 'prefs: value must be one of the choices' && original == ''
}

fn test_secrets_are_redacted_in_every_layer() {
	for value in [bool_value(true), int_value(4711), num_value(47.11), text_value('hunter2')] {
		mut s := new_store()
		s.define(KeySpec{ key: 'open', default_value: value })!
		s.define(KeySpec{ key: 'secret', default_value: value, secret: true })!
		for layer in all_layers {
			if layer != .defaults {
				s.set(layer, 'open', value)!
				s.set(layer, 'secret', value)!
			}
			rows := s.describe_all()!
			assert rows.map(it.key) == ['open', 'secret']
			assert rows.map(it.secret) == [false, true]
			assert rows[0].display == display_text(value) && rows[1].display == '[REDACTED]'
			for row in rows {
				assert row.kind == value.kind && row.source == layer
				assert row.overridden == (layer != .defaults)
			}

			// The application itself still reads the real value.
			top := s.resolve('secret')!
			plain := s.resolve('open')!
			held := s.get_at(layer, 'secret')!
			assert top.secret && !plain.secret && top.value == value && held.value == value
		}
	}
}

fn test_errors_never_repeat_keys_or_values() {
	secret := 'hunter2'
	mut s := new_store()
	s.define(KeySpec{ key: 'choice', default_value: text_value('a'), choices: ['a'], secret: true })!
	s.define(KeySpec{ key: 'short', default_value: text_value('a'), max_len: 4, secret: true })!
	s.define(KeySpec{ key: 'size', default_value: int_value(1), has_max: true, int_max: 9 })!
	s.define(KeySpec{ key: secret })!
	mut messages := []string{}
	messages << set_error(mut s, .user, 'choice', text_value(secret))
	messages << set_error(mut s, .user, 'choice', text_value(secret + '\n'))
	messages << set_error(mut s, .user, 'short', text_value(secret))
	messages << set_error(mut s, .user, 'size', text_value(secret))
	messages << set_error(mut s, .user, 'size', int_value(4711))
	messages << set_error(mut s, .user, secret, text_value(secret))
	messages << set_error(mut s, .user, secret + '.x', text_value(secret))
	messages << set_error(mut s, .user, secret + ' ', text_value(secret))
	messages << unset_error(mut s, .user, secret + '.x')
	messages << resolve_error(s, secret + '.x')
	messages << get_error(s, .user, secret + '\n')
	messages << define_error(mut s, KeySpec{ key: secret })
	messages << spec_error(KeySpec{ key: 'b', default_value: text_value(secret), max_len: 4 })
	messages << spec_error(KeySpec{ key: 'b', default_value: text_value(secret), choices: ['a'] })
	messages << spec_error(KeySpec{
		key:           'b'
		default_value: text_value('')
		choices:       [
			secret,
			secret,
		]
	})
	for message in messages {
		assert message.starts_with('prefs: ')
		assert !message.contains(secret) && !message.contains('4711')
	}
	assert messages.len == 15 && s.key_count() == 4
}

fn test_descriptions_show_values_as_text() {
	minus_zero := math.f64_from_bits(u64(1) << 63)
	assert minus_zero.str() == '-0.0'
	values := [bool_value(true), bool_value(false), int_value(min_i64), int_value(0), num_value(0.5),
		num_value(-2.25), num_value(0), num_value(minus_zero), text_value(''), text_value(' a b ')]
	expected := ['true', 'false', '-9223372036854775808', '0', '0.5', '-2.25', '0.0', '0.0', '',
		' a b ']
	for i, value in values {
		s := store_of([KeySpec{ key: 'a', default_value: value }])!
		rows := s.describe_all()!
		assert rows.len == 1 && rows[0].display == expected[i] && rows[0].kind == value.kind
	}
}

// check_key_rejected tries a bad key in every call that takes one.
fn check_key_rejected(key string, reason string) ! {
	mut s := store_of([KeySpec{ key: 'ok' }])!
	defining := define_error(mut s, KeySpec{ key: key })
	setting := set_error(mut s, .user, key, bool_value(true))
	unsetting := unset_error(mut s, .user, key)
	resolving := resolve_error(s, key)
	getting := get_error(s, .user, key)
	assert defining == 'prefs: key ${reason}'
	assert setting == 'prefs: key ${reason}'
	assert unsetting == 'prefs: key ${reason}'
	assert resolving == 'prefs: key ${reason}'
	assert getting == 'prefs: key ${reason}'
	assert s.keys() == ['ok']
}

// check_text_rejected tries bad text as a value, as a default and as a choice.
fn check_text_rejected(text string, reason string) ! {
	mut s := store_of([KeySpec{ key: 'ok', default_value: text_value('') }])!
	setting := set_error(mut s, .user, 'ok', text_value(text))
	as_default := spec_error(KeySpec{ key: 'a', default_value: text_value(text) })
	as_choice := spec_error(KeySpec{ key: 'a', default_value: text_value(''), choices: ['', text] })
	held := s.get_at(.user, 'ok')!
	assert setting == 'prefs: value ${reason}'
	assert as_default == 'prefs: default_value ${reason}'
	assert as_choice == 'prefs: choice ${reason}'
	assert !held.is_set
}

// check_both_rejected puts bad alone, at the end and in the middle of a key and a text.
fn check_both_rejected(bad string, reason string) ! {
	for candidate in [bad, 'ok' + bad, 'ok' + bad + 'x'] {
		check_key_rejected(candidate, reason)!
		check_text_rejected(candidate, reason)!
	}
}

// The two loops hold all 25 White_Space code points: 17 that only keys refuse, then six controls
// and the two separators.
fn test_white_space() {
	for code in [0x20, 0xa0, 0x1680, 0x2000, 0x2001, 0x2002, 0x2003, 0x2004, 0x2005, 0x2006, 0x2007,
		0x2008, 0x2009, 0x200a, 0x202f, 0x205f, 0x3000] {
		space := rune(code).str()
		for key in [space, 'ok' + space, 'ok' + space + 'x', space + 'ok'] {
			check_key_rejected(key, 'must not contain white space')!
		}

		// Text keeps its spaces as they are.
		for text in [space, space + 'two' + space + 'words' + space] {
			s := store_of([KeySpec{ key: 'a', default_value: text_value(text), choices: [text] }])!
			top := s.resolve('a')!
			assert top.value.text_val == text
		}
	}
	for code in [0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x85, 0x2028, 0x2029] {
		check_both_rejected(rune(code).str(), controls)!
	}
	check_key_rejected('', 'must not be empty')!
}

fn test_controls_and_malformed_utf8() {
	for code in 0 .. 0xa0 {
		if code < 0x20 || code >= 0x7f {
			check_both_rejected(rune(code).str(), controls)!
		}
	}
	for bytes in [
		[u8(0x80)], // stray continuation
		[u8(0xbf)],
		[u8(0xc2)], // truncated
		[u8(0xe2), 0x82],
		[u8(0xf0), 0x9f, 0x98],
		[u8(0xc2), 0x41], // not a continuation
		[u8(0xe2), 0x82, 0xc2],
		[u8(0xc0), 0xaf], // overlong
		[u8(0xc1), 0xbf],
		[u8(0xe0), 0x9f, 0xbf],
		[u8(0xf0), 0x8f, 0xbf, 0xbf],
		[u8(0xed), 0xa0, 0x80], // surrogates
		[u8(0xed), 0xbf, 0xbf],
		[u8(0xf4), 0x90, 0x80, 0x80], // above U+10FFFF
		[u8(0xf5), 0x80, 0x80, 0x80],
		[u8(0xff)],
	] {
		check_both_rejected(bytes.bytestr(), 'must be valid UTF-8')!
	}
}

fn test_accepted_neighbors_and_key_length() {
	// Neighbors of every rejected range, and the edges of each UTF-8 width.
	mut s := new_store()
	for code in [0x21, 0x7e, 0xa1, 0x7ff, 0x800, 0x167f, 0x1681, 0x1fff, 0x200b, 0x2027, 0x202a,
		0x202e, 0x2030, 0x205e, 0x2060, 0x2fff, 0x3001, 0xd7ff, 0xe000, 0xffff, 0x10000, 0x10ffff] {
		name := rune(code).str()
		s.define(KeySpec{ key: name, default_value: text_value(''), choices: ['', name] })!
		s.set(.user, name, text_value(name))!
		top := s.resolve(name)!
		assert top.value.text_val == name && top.source == .user
	}
	assert s.key_count() == 22
	long_key := rune(0xe9).str().repeat(64)
	assert long_key.len == max_key_len
	s.define(KeySpec{ key: long_key })!
	s.set(.user, long_key, bool_value(true))!
	shown := in_effect(s, long_key)!
	assert shown == 'true@user'
	check_key_rejected(long_key + 'x', 'must not be longer than 128 bytes')!
}

// populated returns a store in which each key is set in one layer fewer than the one before.
fn populated() !Store {
	mut s := new_store()
	for key in ['d', 'b', 'a', 'c'] {
		s.define(KeySpec{ key: key, default_value: text_value(key + 'd') })!
	}
	for key in ['a', 'b', 'c'] {
		s.set(.user, key, text_value(key + 'u'))!
	}
	for key in ['a', 'b'] {
		s.set(.workspace, key, text_value(key + 'w'))!
	}
	s.set(.session, 'a', text_value('as'))!
	return s
}

// check_untouched expects base to be as populated left it.
fn check_untouched(base Store) ! {
	found := contents(base)!
	assert found == ['a: ad|au|aw|as', 'b: bd|bu|bw|-', 'c: cd|cu|-|-', 'd: dd|-|-|-']
}

// Each change gets a fresh copy, so no earlier change has already separated its storage.
fn test_every_change_leaves_the_original_alone() {
	base := populated()!
	check_untouched(base)!

	mut defining := base
	defining.define(KeySpec{ key: '0' })!
	check_untouched(base)!
	assert defining.keys() == ['0', 'a', 'b', 'c', 'd']

	for layer in upper_layers {
		mut replacing := base
		replacing.set(layer, 'a', text_value('new'))!
		check_untouched(base)!
		replaced := replacing.get_at(layer, 'a')!
		assert replaced.value.text_val == 'new'

		mut adding := base
		adding.set(layer, 'd', text_value('new'))!
		check_untouched(base)!
		added := adding.get_at(layer, 'd')!
		assert added.is_set && added.value.text_val == 'new'

		mut removing := base
		removed := removing.unset(layer, 'a')!
		check_untouched(base)!
		left := removing.get_at(layer, 'a')!
		assert removed && !left.is_set

		mut resetting := base
		resetting.reset_layer(layer)!
		check_untouched(base)!
		listed := resetting.overrides_in(layer)!
		assert listed.len == 0
	}
}

fn test_two_copies_grow_apart() {
	// Some of these sizes leave spare capacity, where a shared array would show.
	mut base := new_store()
	for i in 0 .. 9 {
		mut left := base
		mut right := base
		left.define(KeySpec{ key: 'x.left' })!
		right.define(KeySpec{ key: 'x.right' })!
		assert left.keys().last() == 'x.left' && right.keys().last() == 'x.right'
		assert base.key_count() == i
		key := 'key-${i}'
		base.define(KeySpec{ key: key })!
		for layer in upper_layers {
			mut first := base
			mut second := base
			first.set(layer, key, bool_value(true))!
			second.set(layer, key, bool_value(false))!
			in_first := in_effect(first, key)!
			in_second := in_effect(second, key)!
			in_base := in_effect(base, key)!
			assert in_first == 'true@${layer}' && in_second == 'false@${layer}'
			assert in_base == 'false@defaults'
		}
	}
}

fn test_returned_arrays_are_copies() {
	base := populated()!
	mut keys := base.keys()
	keys[0] = 'changed'
	mut listed := base.overrides_in(.user)!
	listed[0] = 'changed'
	mut rows := base.describe_all()!
	rows[0] = Description{ key: 'changed' }
	check_untouched(base)!
	again := base.overrides_in(.user)!
	assert base.keys() == ['a', 'b', 'c', 'd'] && again == ['a', 'b', 'c']
}
