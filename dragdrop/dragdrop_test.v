module main

import dragdrop

fn target(id string, accepts []string, allowed []dragdrop.Effect) dragdrop.TargetSpec {
	return dragdrop.TargetSpec{
		id:        id
		accepts:   accepts
		allowed:   allowed
		positions: [.before, .inside, .after]
	}
}

fn cards(item_ids []string) dragdrop.Payload {
	return dragdrop.Payload{
		source_id: 'list'
		types:     ['card']
		item_ids:  item_ids
		allowed:   [.move, .copy]
	}
}

fn session_of(specs []dragdrop.TargetSpec) !dragdrop.Session {
	mut s := dragdrop.new_session()
	for spec in specs {
		s.register_target(spec)!
	}
	return s
}

// register_error returns the message of a rejected target, or '' when it was accepted.
fn register_error(mut s dragdrop.Session, spec dragdrop.TargetSpec) string {
	s.register_target(spec) or { return err.msg() }
	return ''
}

fn begin_error(mut s dragdrop.Session, payload dragdrop.Payload) string {
	s.begin(payload) or { return err.msg() }
	return ''
}

fn hover_error(mut s dragdrop.Session, id string) string {
	s.hover(id, .inside, .none) or { return err.msg() }
	return ''
}

fn step_error(mut s dragdrop.Session, delta int) string {
	s.step_target(delta, .inside, .none) or { return err.msg() }
	return ''
}

fn drop_error(mut s dragdrop.Session) string {
	s.drop() or { return err.msg() }
	return ''
}

fn can_drop_error(s dragdrop.Session, id string) string {
	s.can_drop(id, .inside, .none) or { return err.msg() }
	return ''
}

// summary lists everything the queries report, to compare before and after a failed call.
fn summary(s dragdrop.Session) string {
	return '${s.target_count()} ${s.is_active()} "${s.hovered_target_id()}" ${s.hovered_position()} ${s.hovered_effect()}'
}

fn test_zero_value_fails_closed() {
	mut zero := dragdrop.Session{}
	before := summary(zero)
	assert before == '0 false "" before none'
	assert register_error(mut zero, target('a', ['card'], [.move])) != ''
	assert begin_error(mut zero, cards(['c1'])) != ''
	assert hover_error(mut zero, 'a') != ''
	assert step_error(mut zero, 1) != ''
	assert drop_error(mut zero) != ''
	assert can_drop_error(zero, 'a').contains('new_session')
	if _ := zero.unregister_target('a') {
		assert false
	}
	if _ := zero.clear_hover() {
		assert false
	}
	if _ := zero.cancel() {
		assert false
	}
	assert summary(zero) == before
}

fn test_bad_ids_are_refused_without_echo() {
	mut s := session_of([target('keep', ['card'], [.move])])!
	mut bad := [
		[u8(0xc2)].bytestr(), // Truncated at the end of the string.
		[u8(0xe2), 0x82].bytestr(),
		[u8(0xf0), 0x9f, 0x98].bytestr(),
		[u8(0x80)].bytestr(), // A stray continuation byte.
		[u8(0xc3), 0x28].bytestr(), // A lead byte without its continuation.
		[u8(0xc0), 0xaf].bytestr(), // Overlong forms.
		[u8(0xe0), 0x80, 0xaf].bytestr(),
		[u8(0xf0), 0x80, 0x80, 0xaf].bytestr(),
		[u8(0xed), 0xa0, 0x80].bytestr(), // The first and last surrogates.
		[u8(0xed), 0xbf, 0xbf].bytestr(),
		[u8(0xf4), 0x90, 0x80, 0x80].bytestr(), // Above U+10FFFF.
		[u8(0xf8), 0x88, 0x80, 0x80, 0x80].bytestr(),
		[u8(0x00)].bytestr(), // The ends of C0, DEL and the ends of C1.
		[u8(0x1f)].bytestr(),
		[u8(0x7f)].bytestr(),
		[u8(0xc2), 0x80].bytestr(),
		[u8(0xc2), 0x9f].bytestr(),
	]
	// All 25 White_Space code points.
	mut spaces := [0x20, 0x85, 0xa0, 0x1680, 0x2028, 0x2029, 0x202f, 0x205f, 0x3000]
	for code in 0x09 .. 0x0e {
		spaces << code
	}
	for code in 0x2000 .. 0x200b {
		spaces << code
	}
	assert spaces.len == 25
	for code in spaces {
		bad << rune(code).str()
	}
	before := summary(s)
	for part in bad {
		for text in ['secret${part}', '${part}secret'] {
			messages := [
				register_error(mut s, target(text, ['card'], [.move])),
				register_error(mut s, target('x', [text], [.move])),
				begin_error(mut s, dragdrop.Payload{ ...cards([]), source_id: text }),
				begin_error(mut s, dragdrop.Payload{ ...cards([]), types: ['card', text] }),
				begin_error(mut s, cards(['c1', text])),
			]
			for message in messages {
				assert message != '' && !message.contains('secret')
			}
		}
	}
	assert register_error(mut s, target('', ['card'], [.move])) != ''
	assert begin_error(mut s, dragdrop.Payload{ ...cards([]), source_id: '' }) != ''
	assert begin_error(mut s, cards([''])) != ''
	repeated := begin_error(mut s, cards(['secret', 'c2', 'secret']))
	assert repeated != '' && !repeated.contains('secret')
	duplicate := register_error(mut s, target('keep', ['image/*'], [.copy]))
	assert duplicate != '' && !duplicate.contains('keep')
	assert summary(s) == before

	// U+200B is not White_Space, and ids are case-sensitive.
	for id in ['Keep', 'é', '項目', '😀', rune(0x200b).str()] {
		assert register_error(mut s, target(id, ['card'], [.move])) == ''
	}
	assert s.target_count() == 6
}

fn test_lists_and_limits() {
	mut s := dragdrop.new_session()
	assert dragdrop.max_targets == 256 && dragdrop.max_types == 16
	assert dragdrop.max_payload_items == 256 && dragdrop.max_text_len == 1024
	many_types := []string{len: dragdrop.max_types + 1, init: 'kind${index}'}
	most_types := many_types[..dragdrop.max_types].clone()
	many_items := []string{len: dragdrop.max_payload_items + 1, init: 'item${index}'}
	most_items := many_items[..dragdrop.max_payload_items].clone()
	longest := 'x'.repeat(dragdrop.max_text_len)

	for spec in [
		target('t', [], [.move]),
		target('t', many_types, [.move]),
		target(longest + 'x', ['card'], [.move]),
		target('t', ['card'], []),
		target('t', ['card'], [.none]),
		target('t', ['card'], [.move, .none]),
		target('t', ['card'], [.move, .copy, .link, .move]),
		dragdrop.TargetSpec{ ...target('t', ['card'], [.move]), positions: [] },
		dragdrop.TargetSpec{
			...target('t', ['card'], [.move])
			positions: [.before, .inside, .after, .before]
		},
	] {
		assert register_error(mut s, spec) != ''
	}
	assert s.target_count() == 0
	assert register_error(mut s, target(longest, most_types, [.move, .copy, .link])) == ''
	for i in 1 .. dragdrop.max_targets {
		s.register_target(target('t${i}', ['card'], [.move]))!
	}
	assert s.target_count() == dragdrop.max_targets
	assert register_error(mut s, target('extra', ['card'], [.move])) != ''
	assert s.target_count() == dragdrop.max_targets
	assert can_drop_error(s, 'extra') != ''

	for payload in [
		cards(many_items),
		cards([longest + 'x']),
		dragdrop.Payload{ ...cards([]), source_id: longest + 'x' },
		dragdrop.Payload{ ...cards([]), types: [] },
		dragdrop.Payload{ ...cards([]), types: many_types },
		dragdrop.Payload{ ...cards([]), allowed: [] },
		dragdrop.Payload{ ...cards([]), allowed: [.copy, .none] },
		dragdrop.Payload{ ...cards([]), allowed: [.move, .copy, .link, .move] },
	] {
		assert begin_error(mut s, payload) != ''
		assert !s.is_active()
	}
	s.begin(dragdrop.Payload{ ...cards(most_items), source_id: longest, types: most_types })!
	assert s.is_active()
	s.cancel()!
	s.begin(cards([longest]))!
	assert s.hover('t1', .after, .none)! == .move
	assert s.drop()!.item_ids == [longest]
}

fn test_type_names_and_wildcards() {
	mut s := dragdrop.new_session()
	for name in ['*', '*/*', '*/png', 'image/', '/png', 'image//png', 'image/png/x', 'image/p*',
		'image/**', 'image*', '.card', 'image/+xml', 'text/plain;charset=utf-8', 'a,b', 'a:b',
		'kärtchen'] {
		assert register_error(mut s, target('t', [name], [.move])) != ''
		assert begin_error(mut s, dragdrop.Payload{ ...cards([]), types: [name] }) != ''
	}
	// Only a target may use a wildcard.
	assert begin_error(mut s, dragdrop.Payload{ ...cards([]), types: ['image/*'] }) != ''
	s.register_target(target('exact', ['Image/PNG', 'Card'], [.move]))!
	s.register_target(target('family', ['IMAGE/*'], [.move]))!
	s.register_target(target('vector', ['image/svg+xml'], [.move]))!
	for row in [
		['image/png', 'move move none'],
		['IMAGE/Png', 'move move none'],
		['image/svg+xml', 'none move move'],
		['image', 'none none none'],
		['imagery/png', 'none none none'],
		['image/png2', 'none move none'],
		['cArD', 'move none none'],
		['card/png', 'none none none'],
	] {
		s.begin(dragdrop.Payload{ ...cards([]), types: [row[0]] })!
		mut got := []string{}
		for id in ['exact', 'family', 'vector'] {
			got << s.can_drop(id, .inside, .none)!.str()
		}
		assert got.join(' ') == row[1], row[0]
		s.cancel()!
	}
	// One matching type is enough.
	s.begin(dragdrop.Payload{ ...cards([]), types: ['text/plain', 'image/gif'] })!
	assert s.can_drop('family', .inside, .none)! == .move
	assert s.can_drop('exact', .inside, .none)! == .none

	// RFC 6838 allows 127 characters in each name. A payload has no wildcards, so it carries
	// a type of the family instead.
	longest := 'x'.repeat(127)
	mut limits := dragdrop.new_session()
	for form in ['@', '@/png', 'image/@', '@/*'] {
		accepted := form.replace('@', longest)
		too_long := form.replace('@', longest + 'x')
		carried := accepted.replace('*', 'gif')
		too_long_carried := too_long.replace('*', 'gif')
		assert register_error(mut limits, target(form, [too_long], [.move])) != '', form
		assert begin_error(mut limits, dragdrop.Payload{ ...cards([]), types: [too_long_carried] }) != '', form
		limits.register_target(target(form, [accepted], [.move]))!
		limits.begin(dragdrop.Payload{ ...cards([]), types: [carried] })!
		assert limits.can_drop(form, .inside, .none)! == .move, form
		limits.cancel()!
	}
}

fn test_effect_position_and_self_drop_rules() {
	mut s := session_of([
		target('board', ['card'], [.copy, .move]),
		target('wide', ['card'], [.move, .link]),
		target('linker', ['card'], [.link]),
		dragdrop.TargetSpec{ ...target('gap', ['card'], [.move]), positions: [.before, .after] },
		target('list', ['card'], [.move]),
		target('c1', ['card'], [.move]),
		dragdrop.TargetSpec{ ...target('c2', ['card'], [.move]), allow_self_drop: true },
	])!
	assert s.can_drop('board', .inside, .move)! == .none // No drag yet.
	assert can_drop_error(s, 'missing') != ''
	s.begin(cards(['c1', 'c2']))!
	assert can_drop_error(s, 'missing') != ''

	// The preferred effect wins when both sides allow it, else the target's order decides.
	assert s.can_drop('board', .inside, .move)! == .move
	assert s.can_drop('board', .inside, .copy)! == .copy
	assert s.can_drop('board', .inside, .link)! == .copy
	assert s.can_drop('board', .inside, .none)! == .copy
	assert s.can_drop('wide', .inside, .link)! == .move
	assert s.can_drop('wide', .inside, .copy)! == .move
	assert s.can_drop('linker', .inside, .link)! == .none

	assert s.can_drop('gap', .before, .move)! == .move
	assert s.can_drop('gap', .inside, .move)! == .none
	assert s.can_drop('gap', .after, .move)! == .move

	assert s.can_drop('list', .inside, .move)! == .none // The source.
	assert s.can_drop('c1', .after, .move)! == .none // A dragged item.
	assert s.can_drop('c2', .after, .move)! == .move
	assert summary(s) == '7 true "" before none'

	s.cancel()!
	s.begin(dragdrop.Payload{ ...cards([]), source_id: 'c2' })!
	assert s.can_drop('c2', .before, .move)! == .move
	assert s.can_drop('list', .before, .move)! == .move
}

fn test_hover_drop_and_cancel() {
	mut s := session_of([
		target('board', ['card'], [.copy, .move]),
		target('photos', ['image/*'], [.copy]),
	])!
	assert hover_error(mut s, 'board') != ''
	assert step_error(mut s, 1) != ''
	assert drop_error(mut s) != ''
	s.clear_hover()!
	s.cancel()!
	assert summary(s) == '2 false "" before none'

	s.begin(cards(['c1', 'c2']))!
	assert begin_error(mut s, cards(['other'])) != ''
	assert drop_error(mut s) != ''
	assert summary(s) == '2 true "" before none'
	assert s.hover('board', .after, .move)! == .move
	assert summary(s) == '2 true "board" after move'
	assert hover_error(mut s, 'missing') != ''
	assert begin_error(mut s, cards(['other'])) != ''
	assert summary(s) == '2 true "board" after move'

	// A refusing target is hovered, but a drop on it fails and the drag goes on.
	assert s.hover('photos', .inside, .copy)! == .none
	assert summary(s) == '2 true "photos" inside none'
	assert drop_error(mut s) != ''
	assert summary(s) == '2 true "photos" inside none'
	s.hover('board', .after, .move)!
	s.clear_hover()!
	assert summary(s) == '2 true "" before none'

	s.hover('board', .after, .move)!
	assert s.drop()! == dragdrop.DropOutcome{
		source_id: 'list'
		target_id: 'board'
		position:  .after
		effect:    .move
		item_ids:  ['c1', 'c2']
	}
	assert summary(s) == '2 false "" before none'
	assert drop_error(mut s) != ''

	s.begin(cards([]))!
	s.hover('board', .after, .copy)!
	s.cancel()!
	assert summary(s) == '2 false "" before none'

	// Removing the hovered target clears the hover; removing another one does not.
	s.begin(cards([]))!
	s.hover('board', .inside, .copy)!
	assert s.unregister_target('photos')!
	assert !s.unregister_target('photos')!
	assert summary(s) == '1 true "board" inside copy'
	assert s.unregister_target('board')!
	assert summary(s) == '0 true "" before none'
	s.register_target(target('late', ['card'], [.move]))!
	assert s.step_target(1, .inside, .none)! == 'late'
	assert s.drop()!.item_ids.len == 0
}

fn test_step_target_wraps_and_skips() {
	mut s := session_of([
		target('a', ['card'], [.copy, .move]),
		target('b', ['image/*'], [.move]),
		target('c', ['card'], [.move]),
		dragdrop.TargetSpec{ ...target('d', ['card'], [.move]), positions: [.inside] },
		target('e', ['image/*'], [.move]),
	])!
	s.begin(cards([]))!
	for row in [['1', 'a'], ['2', 'c'], ['4', 'a'], ['-1', 'd'], ['-3', 'a']] {
		s.clear_hover()!
		assert s.step_target(row[0].int(), .inside, .none)! == row[1], row[0]
	}
	s.clear_hover()!
	for want in ['a', 'c', 'd', 'a', 'c'] {
		assert s.step_target(1, .inside, .none)! == want
	}
	for want in ['a', 'd', 'c', 'a'] {
		assert s.step_target(-1, .inside, .none)! == want
	}
	assert s.step_target(2, .inside, .none)! == 'd'
	assert s.step_target(-5, .inside, .none)! == 'a'

	// A step from a target that refuses goes to its nearest neighbor that does not.
	for row in [['b', '1', 'c'], ['b', '-1', 'a'], ['e', '1', 'a'], ['e', '-1', 'd']] {
		s.hover(row[0], .inside, .none)!
		assert s.step_target(row[1].int(), .inside, .none)! == row[2], row.str()
	}

	// The position and the preferred effect apply to each step.
	s.hover('c', .before, .none)!
	assert s.step_target(1, .before, .move)! == 'a'
	assert summary(s) == '5 true "a" before move'
	assert s.step_target(max_int, .inside, .none)! == 'c'
	s.hover('a', .inside, .none)!
	assert s.step_target(min_int, .inside, .none)! == 'c'

	before := summary(s)
	assert step_error(mut s, 0) != ''
	assert summary(s) == before
	for id in ['a', 'd'] {
		assert s.unregister_target(id)!
	}
	assert s.step_target(1, .inside, .none)! == 'c'
	assert s.unregister_target('c')!
	s.hover('b', .after, .none)!
	assert step_error(mut s, 1) != ''
	assert summary(s) == '2 true "b" after none'
}

fn test_value_copies_and_arrays_are_independent() {
	base := session_of([
		target('a', ['card'], [.move]),
		target('b', ['card'], [.move]),
		target('c', ['card'], [.move]),
	])!
	mut left := base
	mut right := base
	left.register_target(target('left', ['card'], [.move]))!
	right.register_target(target('right', ['card'], [.copy]))!
	assert can_drop_error(left, 'left') == '' && can_drop_error(left, 'right') != ''
	assert can_drop_error(right, 'right') == '' && can_drop_error(right, 'left') != ''
	mut fewer := base
	assert fewer.unregister_target('a')!
	assert can_drop_error(base, 'a') == '' && can_drop_error(base, 'c') == ''
	assert base.target_count() == 3 && fewer.target_count() == 2

	mut started := base
	started.begin(cards(['c1', 'c2']))!
	assert summary(base) == '3 false "" before none'
	mut hovering := started
	hovering.hover('b', .after, .none)!
	assert summary(started) == '3 true "" before none'
	mut stepped := hovering
	assert stepped.step_target(1, .inside, .none)! == 'c'
	mut cleared := hovering
	cleared.clear_hover()!
	mut canceled := hovering
	canceled.cancel()!
	mut dropped := hovering
	outcome := dropped.drop()!
	assert summary(hovering) == '3 true "b" after move'

	// Writing through a returned array must not reach another copy's payload.
	mut returned := unsafe { outcome.item_ids }
	returned[0] = 'changed'
	assert hovering.drop()!.item_ids == ['c1', 'c2']

	// Neither must writes to the arrays that the caller passed in.
	mut ids := ['c1', 'c2']
	mut types := ['card']
	mut effects := [dragdrop.Effect.move]
	mut places := [dragdrop.DropPosition.inside]
	mut s := dragdrop.new_session()
	s.register_target(dragdrop.TargetSpec{
		id:        'a'
		accepts:   types
		allowed:   effects
		positions: places
	})!
	s.begin(dragdrop.Payload{ source_id: 'list', types: types, item_ids: ids, allowed: effects })!
	ids[0] = 'changed'
	types[0] = 'changed'
	effects[0] = .link
	places[0] = .before
	assert s.hover('a', .inside, .none)! == .move
	assert s.drop()!.item_ids == ['c1', 'c2']
}

fn test_reorder_index_matches_moving_the_item() {
	for count in 1 .. 7 {
		for from in 0 .. count {
			for to in 0 .. count {
				// Work it out on a real list: take the item out, then find the target.
				mut rest := []int{len: count, init: index}
				rest.delete(from)
				at := rest.index(to)
				before := if to == from { from } else { at }
				after := if to == from { from } else { at + 1 }
				assert dragdrop.reorder_index(count, from, to, .before)! == before
				assert dragdrop.reorder_index(count, from, to, .after)! == after
			}
		}
	}
	assert dragdrop.reorder_index(max_int, 0, max_int - 1, .after)! == max_int - 1
	for row in [[0, 0, 0], [-1, 0, 0], [-1, -2, -2], [3, -1, 0], [3, 3, 0], [3, 0, -1], [3, 0,
		3]] {
		if _ := dragdrop.reorder_index(row[0], row[1], row[2], .before) {
			assert false, row.str()
		}
	}
	if _ := dragdrop.reorder_index(3, 0, 1, .inside) {
		assert false
	}
}
