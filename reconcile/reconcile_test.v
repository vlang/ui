module reconcile

import x.json2

const too_many_keys = 'reconcile: a list must not have more than 4096 keys'
const too_many_ops = 'reconcile: a plan must not have more than 8192 ops'
const list_full = 'reconcile: the list would have more than 4096 keys'
const same_key_twice = 'reconcile: a list must not have the same key twice'
const bad_key_len = 'reconcile: a key must have 1 to 128 bytes'
const key_not_utf8 = 'reconcile: a key must be valid UTF-8'
const key_has_space = 'reconcile: a key must not contain white space or control characters'
const unknown_kind = 'reconcile: unknown op kind'
const bad_insert = 'reconcile: an insert needs a key not in the list and from_index -1'
const bad_source = 'reconcile: the key must be in the list and from_index its old index'
const bad_before_key = 'reconcile: before_key is not in the list'
const bad_remove = 'reconcile: a remove must not have to_index or before_key'
const bad_to_index = 'reconcile: to_index must be the new index of the key'
const key_in_two_ops = 'reconcile: a key must appear in at most one op'
const removal_order = 'reconcile: removals must come first in descending old index order'
const placing_order = 'reconcile: moves and insertions must run in descending new index order'
const anchor_touched = 'reconcile: a later op must not touch an earlier before_key'

fn plan_error(old_keys []string, new_keys []string) string {
	plan(old_keys, new_keys) or { return err.msg() }
	return ''
}

fn apply_error(old_keys []string, ops []Op) string {
	apply_plan(old_keys, Plan{ ops: ops }) or { return err.msg() }
	return ''
}

// steps shows ops as 'move d 3>0 a', with before_key last, separated by commas.
fn steps(p Plan) string {
	mut parts := []string{}
	for op in p.ops {
		parts << '${op.kind} ${op.key} ${op.from_index}>${op.to_index} ${op.before_key}'.trim_space()
	}
	return parts.join(', ')
}

// letters splits 'abc' into keys of one letter.
fn letters(text string) []string {
	return text.split('')
}

fn numbered(prefix string, count int) []string {
	mut keys := []string{cap: count}
	for i in 0 .. count {
		keys << '${prefix}${i}'
	}
	return keys
}

// lists_of returns every list of up to longest different keys, in every order, shortest first.
fn lists_of(keys []string, longest int) [][]string {
	mut all := [[]string{}]
	mut at := 0
	for at < all.len {
		list := all[at].clone()
		at++
		if list.len == longest {
			continue
		}
		for key in keys {
			if key !in list {
				mut longer := list.clone()
				longer << key
				all << longer
			}
		}
	}
	return all
}

// old_indexes returns the old index of every new key that was in the old list.
fn old_indexes(old_keys []string, new_keys []string) []int {
	mut indexes := []int{}
	for key in new_keys {
		index := old_keys.index(key)
		if index >= 0 {
			indexes << index
		}
	}
	return indexes
}

// longest_rising tries every subsequence of values above last and returns the greatest length.
fn longest_rising(values []int, last int) int {
	if values.len == 0 {
		return 0
	}
	rest := values[1..].clone()
	without := longest_rising(rest, last)
	if values[0] <= last {
		return without
	}
	including := 1 + longest_rising(rest, values[0])
	return if including > without { including } else { without }
}

// longest_rising_by_table gives the same for long lists, in quadratic time.
fn longest_rising_by_table(values []int) int {
	mut best := 0
	mut ending := []int{len: values.len}
	for i, value in values {
		mut longest := 0
		for k in 0 .. i {
			if values[k] < value && ending[k] > longest {
				longest = ending[k]
			}
		}
		ending[i] = longest + 1
		if ending[i] > best {
			best = ending[i]
		}
	}
	return best
}

// fewest_moves searches every order of the letters in start, one move at a time, and returns how
// many moves each order needs. It knows nothing about subsequences.
fn fewest_moves(start string) map[string]int {
	mut found := map[string]int{}
	found[start] = 0
	mut queue := [start]
	mut at := 0
	for at < queue.len {
		order := queue[at]
		at++
		for i in 0 .. order.len {
			rest := order[..i] + order[i + 1..]
			for k in 0 .. order.len {
				moved := rest[..k] + order[i..i + 1] + rest[k..]
				if moved !in found {
					found[moved] = found[order] + 1
					queue << moved
				}
			}
		}
	}
	return found
}

// carry_out follows the documented steps on a plain array, the way a container would, and returns
// the list, or what is wrong with a step.
fn carry_out(old_keys []string, new_keys []string, ops []Op) ![]string {
	mut list := old_keys.clone()
	mut settled := map[string]bool{}
	mut last_from := old_keys.len
	mut last_to := new_keys.len
	for op in ops {
		if op.key in settled {
			return error('${op.key} is changed after a step relied on it')
		}
		settled[op.key] = true
		if op.kind == .remove {
			if last_to != new_keys.len || op.from_index >= last_from {
				return error('${op.key} is removed out of order')
			}
			last_from = op.from_index
			if list[op.from_index] != op.key || op.to_index != -1 || op.before_key != '' {
				return error('${op.key} is removed with wrong fields')
			}
			list.delete(op.from_index)
			continue
		}
		if op.to_index >= last_to || new_keys[op.to_index] != op.key {
			return error('${op.key} has a wrong to_index')
		}
		last_to = op.to_index
		current := list.index(op.key)
		if op.kind == .move {
			if current < 0 || old_keys[op.from_index] != op.key {
				return error('${op.key} is moved from a wrong place')
			}
			list.delete(current)
		} else if current >= 0 || op.from_index != -1 {
			return error('${op.key} is inserted but not new')
		}
		target := if op.before_key == '' { list.len } else { list.index(op.before_key) }
		if target < 0 {
			return error('${op.key} goes in front of a key that is not there')
		}
		if op.before_key != '' {
			settled[op.before_key] = true
		}
		list.insert(target, op.key)
	}
	return list
}

// flaw returns what is wrong with the plan for two lists, or ''. stay is the number of keys that
// can stay put.
fn flaw(old_keys []string, new_keys []string, stay int) !string {
	p := plan(old_keys, new_keys)!
	list := carry_out(old_keys, new_keys, p.ops) or { return err.msg() }
	if list != new_keys {
		return 'the steps lead to ${list}'
	}
	applied := apply_plan(old_keys, p)!
	if applied != new_keys {
		return 'apply_plan returned ${applied}'
	}
	retained := old_indexes(old_keys, new_keys).len
	if p.moved_count != retained - stay {
		return '${p.moved_count} moves instead of ${retained - stay}'
	}
	if p.removed_count != old_keys.len - retained || p.inserted_count != new_keys.len - retained {
		return 'a key in both lists is removed or inserted'
	}
	removes := p.ops.filter(it.kind == .remove).len
	moves := p.ops.filter(it.kind == .move).len
	inserts := p.ops.filter(it.kind == .insert).len
	if removes != p.removed_count || moves != p.moved_count || inserts != p.inserted_count {
		return 'the counts do not match the ops'
	}
	touched := p.ops.map(it.key)
	untouched := new_keys.filter(it !in touched)
	if p.kept_keys != untouched || p.kept_count != untouched.len {
		return 'kept_keys is ${p.kept_keys}'
	}
	if p.unchanged != (old_keys == new_keys) {
		return 'unchanged is ${p.unchanged}'
	}
	return ''
}

fn malformed() []string {
	mut list := []string{}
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
		list << bytes.bytestr()
	}
	return list
}

// check_refused puts key in every place that takes one.
fn check_refused(key string, want string) {
	planned_from := plan_error(['a', key], ['a'])
	planned_to := plan_error(['a'], ['a', key])
	applied_to := apply_error(['a', key], [])
	inserted := apply_error(['a'], [Op{ kind: .insert, key: key, to_index: 1 }])
	name := key.bytes().hex()
	assert planned_from == want, name
	assert planned_to == want, name
	assert applied_to == want, name
	assert inserted == want, name
}

fn check_accepted(key string) ! {
	p := plan(['a', key], [key, 'b'])!
	result := apply_plan(['a', key], p)!
	assert result == [key, 'b'], key.bytes().hex()
	assert p.kept_keys == [key], key.bytes().hex()
}

fn test_readme_example() {
	old_keys := ['a', 'b', 'c', 'd']
	new_keys := ['d', 'a', 'x', 'c']
	p := plan(old_keys, new_keys)!
	mut lines := []string{}
	for op in p.ops {
		lines << '${op.kind} ${op.key} ${op.before_key}'
	}
	assert lines == ['remove b ', 'insert x c', 'move d a']
	assert p.kept_keys == ['a', 'c']
	result := apply_plan(old_keys, p)!
	assert result == new_keys
}

fn test_steps() {
	for row in [
		['abcd', 'dxac', 'remove b 1>-1, insert x -1>1 a, move d 3>0 x'],
		['abcde', 'bd', 'remove e 4>-1, remove c 2>-1, remove a 0>-1'],
		['bd', 'abcde', 'insert e -1>4, insert c -1>2 d, insert a -1>0 b'],
		['abcd', 'bcda', 'move a 0>3'],
		['abcd', 'dabc', 'move d 3>0 a'],
		['abcd', 'acbd', 'move c 2>1 b'],
		['ab', 'ba', 'move b 1>0 a'],
		['abc', 'cba', 'move b 1>1 a, move c 2>0 b'],
		['ab', 'xy', 'remove b 1>-1, remove a 0>-1, insert y -1>1, insert x -1>0 y'],
		['abc', 'abc', ''],
	] {
		p := plan(letters(row[0]), letters(row[1]))!
		got := steps(p)
		assert got == row[2], '${row[0]} to ${row[1]}'
	}
}

fn test_empty_lists() {
	none_at_all := plan([], [])!
	assert none_at_all.unchanged && none_at_all.ops.len == 0 && none_at_all.kept_keys.len == 0
	still_empty := apply_plan([], none_at_all)!
	assert still_empty.len == 0

	filled := plan([], ['a', 'b'])!
	assert steps(filled) == 'insert b -1>1, insert a -1>0 b'
	assert filled.inserted_count == 2 && filled.kept_count == 0 && !filled.unchanged
	full := apply_plan([], filled)!
	assert full == ['a', 'b']

	emptied := plan(['a', 'b'], [])!
	assert steps(emptied) == 'remove b 1>-1, remove a 0>-1'
	assert emptied.removed_count == 2 && emptied.kept_count == 0 && !emptied.unchanged
	empty := apply_plan(['a', 'b'], emptied)!
	assert empty.len == 0
}

// The number of moves is compared with a search over the moves themselves and with a search over
// all subsequences.
fn test_every_order_of_six_keys() {
	old_keys := letters('abcdef')
	needed := fewest_moves('abcdef')
	orders := lists_of(old_keys, 6).filter(it.len == 6)
	assert orders.len == 720 && needed.len == 720
	for new_keys in orders {
		name := new_keys.join('')
		stay := longest_rising(old_indexes(old_keys, new_keys), -1)
		assert 6 - stay == needed[name], name
		problem := flaw(old_keys, new_keys, stay)!
		assert problem == '', name
	}
}

// Every combination of removals, moves and insertions between lists of up to five keys.
fn test_every_pair_of_short_lists() {
	lists := lists_of(letters('abcde'), 5)
	assert lists.len == 326
	for old_keys in lists {
		for new_keys in lists {
			stay := longest_rising(old_indexes(old_keys, new_keys), -1)
			problem := flaw(old_keys, new_keys, stay)!
			assert problem == '', '${old_keys} to ${new_keys}'
		}
	}
}

fn test_long_shuffled_lists() {
	mut seed := u32(12345)
	for size in [10, 33, 64, 100, 257] {
		pool := numbered('k', size + size / 2)
		old_keys := pool[..size].clone()
		mut shuffled := pool.clone()
		for i := shuffled.len - 1; i > 0; i-- {
			seed = seed * 1664525 + 1013904223
			other := int((seed >> 8) % u32(i + 1))
			key := shuffled[i]
			shuffled[i] = shuffled[other]
			shuffled[other] = key
		}
		new_keys := shuffled[..size].clone()
		stay := longest_rising_by_table(old_indexes(old_keys, new_keys))
		problem := flaw(old_keys, new_keys, stay)!
		assert problem == '', 'size ${size}'
	}
}

fn test_arguments_are_left_alone() {
	old_keys := ['a', 'b', 'c', 'd']
	new_keys := ['d', 'x', 'a', 'c']
	p := plan(old_keys, new_keys)!
	before := steps(p)
	mut result := apply_plan(old_keys, p)!
	result[0] = 'changed'
	mut copied := apply_plan(old_keys, Plan{})!
	assert copied == old_keys
	copied[0] = 'changed'
	assert old_keys == ['a', 'b', 'c', 'd'] && new_keys == ['d', 'x', 'a', 'c']
	assert steps(p) == before && p.kept_keys == ['a', 'c']
}

fn test_longest_lists() {
	old_keys := numbered('old', max_items)
	same := plan(old_keys, old_keys)!
	assert same.unchanged && same.kept_count == max_items

	// All removals and all insertions make the longest plan.
	new_keys := numbered('new', max_items)
	replaced := plan(old_keys, new_keys)!
	assert replaced.ops.len == 2 * max_items
	assert replaced.removed_count == max_items && replaced.inserted_count == max_items
	result := apply_plan(old_keys, replaced)!
	assert result == new_keys

	backwards := old_keys.reverse()
	reversed := plan(old_keys, backwards)!
	assert reversed.moved_count == max_items - 1 && reversed.kept_count == 1
	turned := apply_plan(old_keys, reversed)!
	assert turned == backwards
}

fn test_lists_that_are_too_long() {
	longer := numbered('k', max_items + 1)
	from_longer := plan_error(longer, [])
	to_longer := plan_error([], longer)
	applied := apply_error(longer, [])
	assert from_longer == too_many_keys && to_longer == too_many_keys && applied == too_many_keys
	too_long_plan := apply_error(['a'], []Op{len: 2 * max_items + 1})
	longest_plan := apply_error(['a'], []Op{len: 2 * max_items})
	assert too_long_plan == too_many_ops && longest_plan == bad_source
}

fn test_an_insert_into_a_full_list() {
	full := numbered('k', max_items)
	addition := Op{ kind: .insert, key: 'x', to_index: max_items - 1 }
	refused := apply_error(full, [addition])
	assert refused == list_full
	room := full[..max_items - 1].clone()
	fits := apply_plan(room, Plan{ ops: [addition] })!
	assert fits.len == max_items && fits.last() == 'x'
	// A removal makes room, but only once it was carried out.
	removal := Op{ kind: .remove, key: 'k0', from_index: 0 }
	swapped := apply_plan(full, Plan{ ops: [removal, addition] })!
	assert swapped.len == max_items && swapped[0] == 'k1' && swapped.last() == 'x'
	too_early := apply_error(full, [addition, removal])
	assert too_early == list_full
}

fn test_key_length() {
	two_bytes := rune(0xe9).str()
	for key in ['k', 'k'.repeat(max_key_len), two_bytes.repeat(max_key_len / 2)] {
		check_accepted(key)!
	}
	for key in ['', 'k'.repeat(max_key_len + 1), two_bytes.repeat(max_key_len / 2) + 'k'] {
		check_refused(key, bad_key_len)
	}
}

fn test_the_same_key_twice() {
	for keys in [['a', 'a'], ['a', 'b', 'a'], ['b', 'a', 'a']] {
		from_twice := plan_error(keys, ['a'])
		to_twice := plan_error(['a'], keys)
		applied := apply_error(keys, [])
		assert from_twice == same_key_twice && to_twice == same_key_twice
		assert applied == same_key_twice
	}
	// Keys are compared byte by byte.
	for key in ['A', 'a1', rune(0xe1).str()] {
		check_accepted(key)!
	}
}

fn test_malformed_keys() {
	for bytes in malformed() {
		for key in [bytes, 'id' + bytes, bytes + 'id', 'id' + bytes + 'id'] {
			check_refused(key, key_not_utf8)
		}
	}
	for code in [0x7ff, 0x800, 0xd7ff, 0xe000, 0xffff, 0x10000, 0x10ffff] {
		check_accepted('id' + rune(code).str())!
	}
}

fn test_white_space_and_controls() {
	mut refused := [0x20, 0xa0, 0x1680, 0x2028, 0x2029, 0x202f, 0x205f, 0x3000]
	for code in 0x2000 .. 0x200b {
		refused << code
	}
	// The other 6 of the 25 White_Space code points are among the 65 controls.
	assert refused.len == 19
	for code in 0 .. 0x20 {
		refused << code
	}
	for code in 0x7f .. 0xa0 {
		refused << code
	}
	assert refused.len == 84
	mut count := 0
	for code in 0 .. 0x110000 {
		if is_space_or_control(u32(code)) {
			count++
		}
	}
	assert count == refused.len
	for code in refused {
		// rune(0).str() would be an empty string.
		text := if code < 0x80 { [u8(code)].bytestr() } else { rune(code).str() }
		for key in [text, 'a' + text, text + 'a', 'a' + text + 'a'] {
			check_refused(key, key_has_space)
		}
	}
	for code in [0x21, 0x7e, 0xa1, 0x167f, 0x1681, 0x1fff, 0x200b, 0x2027, 0x202a, 0x202e, 0x2030,
		0x205e, 0x2060, 0x2fff, 0x3001] {
		check_accepted(rune(code).str())!
	}
}

// An unsafe cast can give an enum a number without a name, here one past the last and two far off.
fn test_kinds_without_a_name_are_refused() {
	for number in [3, 42, -1] {
		kind := unsafe { OpKind(number) }
		as_remove := apply_error(['a', 'b'], [Op{ kind: kind, key: 'a', from_index: 0 }])
		as_move := apply_error(['a', 'b'], [Op{ kind: kind, key: 'a', from_index: 0, to_index: 1 }])
		as_insert := apply_error(['a', 'b'], [Op{ kind: kind, key: 'x', to_index: 2 }])
		assert as_remove == unknown_kind, 'kind ${number}'
		assert as_move == unknown_kind, 'kind ${number}'
		assert as_insert == unknown_kind, 'kind ${number}'
	}
}

struct BadOp {
	op   Op
	want string
}

fn test_ops_that_do_not_hold() {
	old_keys := ['a', 'b', 'c']
	for i, bad in [
		BadOp{ op: Op{ kind: .remove, key: 'a' }, want: bad_source },
		BadOp{ op: Op{ kind: .remove, key: 'a', from_index: 1 }, want: bad_source },
		BadOp{ op: Op{ kind: .remove, key: 'a', from_index: 3 }, want: bad_source },
		BadOp{ op: Op{ kind: .remove, key: 'a', from_index: max_int }, want: bad_source },
		BadOp{ op: Op{ kind: .remove, key: 'a', from_index: min_int }, want: bad_source },
		BadOp{ op: Op{ kind: .remove, key: 'x', from_index: 0 }, want: bad_source },
		BadOp{ op: Op{ kind: .remove, key: '', from_index: 0 }, want: bad_source },
		BadOp{ op: Op{ kind: .remove, key: 'a', from_index: 0, to_index: 0 }, want: bad_remove },
		BadOp{ op: Op{ kind: .remove, key: 'a', from_index: 0, before_key: 'b' }, want: bad_remove },
		BadOp{ op: Op{ kind: .move, key: 'a', to_index: 2 }, want: bad_source },
		BadOp{ op: Op{ kind: .move, key: 'a', from_index: 1, to_index: 2 }, want: bad_source },
		BadOp{ op: Op{ kind: .move, key: 'x', from_index: 0, to_index: 2 }, want: bad_source },
		BadOp{ op: Op{ kind: .move, key: '', from_index: 0, to_index: 2 }, want: bad_source },
		BadOp{ op: Op{ kind: .move, key: 'a', from_index: 0, to_index: 0, before_key: 'a' }, want: bad_before_key },
		BadOp{ op: Op{ kind: .move, key: 'a', from_index: 0, to_index: 2, before_key: 'x' }, want: bad_before_key },
		BadOp{ op: Op{ kind: .move, key: 'a', from_index: 0 }, want: placing_order },
		BadOp{ op: Op{ kind: .move, key: 'a', from_index: 0, to_index: 1 }, want: bad_to_index },
		BadOp{ op: Op{ kind: .move, key: 'a', from_index: 0, to_index: 3 }, want: bad_to_index },
		BadOp{ op: Op{ kind: .move, key: 'a', from_index: 0, to_index: max_int }, want: placing_order },
		BadOp{ op: Op{ kind: .insert, key: 'a', to_index: 3 }, want: bad_insert },
		BadOp{ op: Op{ kind: .insert, key: 'x', from_index: 0, to_index: 3 }, want: bad_insert },
		BadOp{ op: Op{ kind: .insert, key: 'x', to_index: 3, before_key: 'x' }, want: bad_before_key },
		BadOp{ op: Op{ kind: .insert, key: 'x', to_index: 3, before_key: 'y' }, want: bad_before_key },
		BadOp{ op: Op{ kind: .insert, key: 'x' }, want: placing_order },
		BadOp{ op: Op{ kind: .insert, key: 'x', to_index: 2 }, want: bad_to_index },
		BadOp{ op: Op{ kind: .insert, key: 'x', to_index: 4 }, want: bad_to_index },
	] {
		got := apply_error(old_keys, [bad.op])
		assert got == bad.want, 'row ${i}'
		assert old_keys == ['a', 'b', 'c']
	}
}

struct BadOps {
	ops  []Op
	want string
}

fn test_ops_that_contradict_each_other() {
	old_keys := ['a', 'b', 'c']
	remove_a := Op{ kind: .remove, key: 'a', from_index: 0 }
	remove_b := Op{ kind: .remove, key: 'b', from_index: 1 }
	remove_c := Op{ kind: .remove, key: 'c', from_index: 2 }
	a_to_end := Op{ kind: .move, key: 'a', from_index: 0, to_index: 2 }
	a_to_middle := Op{ kind: .move, key: 'a', from_index: 0, to_index: 1 }
	a_to_front := Op{ kind: .move, key: 'a', from_index: 0, to_index: 0, before_key: 'b' }
	a_again := Op{ kind: .insert, key: 'a', to_index: 0, before_key: 'b' }
	b_to_front := Op{ kind: .move, key: 'b', from_index: 1, to_index: 0, before_key: 'a' }
	x_at_2 := Op{ kind: .insert, key: 'x', to_index: 2 }
	x_at_3 := Op{ kind: .insert, key: 'x', to_index: 3 }
	x_before_b := Op{ kind: .insert, key: 'x', to_index: 2, before_key: 'b' }
	x_in_front := Op{ kind: .insert, key: 'x', to_index: 0, before_key: 'a' }
	y_at_3 := Op{ kind: .insert, key: 'y', to_index: 3 }
	y_at_4 := Op{ kind: .insert, key: 'y', to_index: 4 }
	for i, bad in [
		BadOps{ ops: [remove_a, a_again], want: key_in_two_ops },
		BadOps{ ops: [remove_a, a_to_front], want: key_in_two_ops },
		BadOps{ ops: [a_to_end, a_to_end], want: key_in_two_ops },
		BadOps{ ops: [remove_a, remove_a], want: key_in_two_ops },
		BadOps{ ops: [a_to_end, remove_a], want: key_in_two_ops },
		BadOps{ ops: [x_at_3, x_at_3], want: key_in_two_ops },
		BadOps{ ops: [remove_a, remove_b], want: removal_order },
		BadOps{ ops: [remove_c, remove_a, remove_b], want: removal_order },
		BadOps{ ops: [a_to_middle, remove_b], want: removal_order },
		BadOps{ ops: [x_at_2, remove_a], want: removal_order },
		BadOps{ ops: [x_before_b, b_to_front], want: anchor_touched },
		BadOps{ ops: [x_in_front, y_at_4], want: placing_order },
		BadOps{ ops: [b_to_front, y_at_3], want: placing_order },
		BadOps{ ops: [x_at_3, y_at_3], want: placing_order },
		BadOps{ ops: [remove_a, x_in_front], want: bad_before_key },
		// The inserted key was never in the old list, so it has no old index.
		BadOps{ ops: [x_at_3, Op{ kind: .remove, key: 'x', from_index: 3 }], want: bad_source },
	] {
		got := apply_error(old_keys, bad.ops)
		assert got == bad.want, 'row ${i}'
		assert old_keys == ['a', 'b', 'c']
	}
	// The same steps in the right order are fine, and so is a move that is not needed.
	removed := apply_plan(old_keys, Plan{ ops: [remove_b, remove_a] })!
	placed := apply_plan(old_keys, Plan{ ops: [y_at_4, x_in_front] })!
	stayed := apply_plan(old_keys, Plan{ ops: [a_to_front] })!
	assert removed == ['c'] && placed == ['x', 'a', 'b', 'c', 'y'] && stayed == old_keys
}

fn test_a_plan_for_another_list() {
	p := plan(['a', 'b', 'c'], ['c', 'a'])!
	for other in [['a', 'c', 'b'], ['b', 'a', 'c'], ['a', 'b'], ['c', 'a'], []string{}] {
		refused := apply_error(other, p.ops)
		assert refused == bad_source, '${other}'
	}
}

fn test_only_ops_are_read() {
	old_keys := ['a', 'b', 'c']
	p := plan(old_keys, ['c', 'a', 'x'])!
	bare := apply_plan(old_keys, Plan{ ops: p.ops })!
	odd := apply_plan(old_keys, Plan{
		ops:         p.ops
		kept_keys:   ['', 'b b']
		moved_count: -1
		kept_count:  max_int
		unchanged:   true
	})!
	assert bare == ['c', 'a', 'x'] && odd == bare
}

fn test_json() {
	old_keys := ['a', 'b', 'c', 'd']
	new_keys := ['d', 'x', 'a', 'c']
	p := plan(old_keys, new_keys)!
	decoded := json2.decode[Plan](json2.encode(p))!
	assert steps(decoded) == steps(p) && decoded.kept_keys == p.kept_keys
	assert decoded.moved_count == p.moved_count && decoded.unchanged == p.unchanged
	result := apply_plan(old_keys, decoded)!
	assert result == new_keys

	empty := json2.decode[Plan]('{}')!
	copied := apply_plan(old_keys, empty)!
	assert copied == old_keys

	for row in [
		['{"kind":"insert","key":"b b","from_index":-1,"to_index":4,"before_key":""}', key_has_space],
		['{"kind":"insert","key":"","from_index":-1,"to_index":4,"before_key":""}', bad_key_len],
		['{"kind":"insert","key":"a","from_index":-1,"to_index":4,"before_key":""}', bad_insert],
		['{"kind":"move","key":"a","from_index":2,"to_index":3,"before_key":""}', bad_source],
		['{"kind":"move","key":"a","from_index":0,"to_index":0,"before_key":"a"}', bad_before_key],
		['{"kind":"move","key":"a","from_index":0,"to_index":9,"before_key":""}', bad_to_index],
		['{"kind":"remove","key":"a","from_index":0,"to_index":0,"before_key":""}', bad_remove],
	] {
		changed := json2.decode[Plan]('{"ops":[' + row[0] + '],"unchanged":true}')!
		refused := apply_error(old_keys, changed.ops)
		assert refused == row[1], row[0]
	}
}
