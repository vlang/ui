module overlay

import x.json2

const not_constructed = 'overlay: construct the stack with new_stack'
const not_open = 'overlay: layer is not open'
const nothing_closed = 'false||'

fn plain(id string, kind LayerKind) LayerSpec {
	return LayerSpec{ id: id, kind: kind, return_focus_id: '${id}-opener' }
}

fn blocking(id string, kind LayerKind) LayerSpec {
	return LayerSpec{ ...plain(id, kind), modal: true }
}

fn stack_of(specs []LayerSpec) !Stack {
	mut s := new_stack()
	for spec in specs {
		s.open(spec)!
	}
	return s
}

fn summary(result DismissResult) string {
	return '${result.dismissed}|${result.layer_id}|${result.return_focus_id}'
}

// open_error returns the message of a rejected layer, or '' when it opened.
fn open_error(mut s Stack, spec LayerSpec) string {
	s.open(spec) or { return err.msg() }
	return ''
}

fn close_error(mut s Stack, id string) string {
	s.close(id) or { return err.msg() }
	return ''
}

fn clear_error(mut s Stack) string {
	s.clear() or { return err.msg() }
	return ''
}

fn inert_error(s Stack, id string) string {
	s.is_inert(id) or { return err.msg() }
	return ''
}

fn test_zero_value_fails_closed() {
	mut zero := Stack{}
	assert open_error(mut zero, plain('a', .popover)) == not_constructed
	assert close_error(mut zero, 'a') == not_constructed
	assert clear_error(mut zero) == not_constructed
	assert inert_error(zero, '') == not_constructed
	assert inert_error(zero, 'a') == not_constructed
	if _ := zero.dismiss_escape() {
		assert false
	}
	if _ := zero.dismiss_backdrop() {
		assert false
	}
	if _ := zero.dismiss_top_non_modals() {
		assert false
	}
	if _ := zero.top() {
		assert false
	}
	assert zero.count() == 0 && zero.ids().len == 0
	assert !zero.contains('a') && !zero.contains('')
	assert zero.active_modal_id() == ''
}

fn test_json_decoding_cannot_fill_in_a_stack() {
	mut decoded := json2.decode[Stack]('{"initialized":true,"layers":[{"id":"bad id","kind":"modal"}]}')!
	assert decoded.ids().len == 0
	assert open_error(mut decoded, plain('next', .popover)) == not_constructed
	assert decoded.ids().len == 0
}

fn test_empty_stack() {
	mut s := new_stack()
	assert summary(s.dismiss_escape()!) == nothing_closed
	assert summary(s.dismiss_backdrop()!) == nothing_closed
	assert s.dismiss_top_non_modals()!.len == 0
	assert close_error(mut s, 'a') == not_open
	assert close_error(mut s, '') == not_open
	assert !s.is_inert('')!
	assert inert_error(s, 'a') == not_open
	assert s.active_modal_id() == ''
	if _ := s.top() {
		assert false
	}
	s.clear()!
	assert s.count() == 0
}

fn test_readme_example() {
	mut layers := new_stack()
	layers.open(LayerSpec{ id: 'settings', modal: true, return_focus_id: 'gear' })!
	layers.open(LayerSpec{ id: 'fonts', kind: .popover, return_focus_id: 'font' })!
	assert layers.is_inert('')!
	assert !layers.is_inert('settings')! && !layers.is_inert('fonts')!
	closed := layers.dismiss_escape()!
	assert closed.layer_id == 'fonts' && closed.return_focus_id == 'font'
	assert layers.ids() == ['settings']
}

fn test_dismissal_looks_only_at_the_top_layer() {
	mut s := stack_of([
		plain('page-menu', .popover),
		LayerSpec{ ...blocking('form', .modal), dismiss_on_backdrop: false },
		LayerSpec{ ...plain('hint', .tooltip), dismiss_on_escape: false },
	])!
	top := s.top() or { panic('no top layer') }
	assert top.id == 'hint' && top.kind == .tooltip && !top.dismiss_on_escape

	// The layers below allow Escape, but the one on top does not.
	assert summary(s.dismiss_escape()!) == nothing_closed
	assert s.ids() == ['page-menu', 'form', 'hint']
	assert summary(s.dismiss_backdrop()!) == 'true|hint|hint-opener'

	// The modal layer keeps a backdrop press from the popover below it.
	assert summary(s.dismiss_backdrop()!) == nothing_closed
	assert s.ids() == ['page-menu', 'form']
	assert summary(s.dismiss_escape()!) == 'true|form|form-opener'
	assert summary(s.dismiss_backdrop()!) == 'true|page-menu|page-menu-opener'
	assert s.count() == 0
}

fn test_close_anywhere_ignores_dismiss_flags() {
	mut s := stack_of([
		plain('a', .drawer),
		LayerSpec{ id: 'b', modal: true, dismiss_on_escape: false, dismiss_on_backdrop: false },
		plain('c', .popover),
		plain('d', .tooltip),
	])!
	assert close_error(mut s, 'missing') == not_open
	assert close_error(mut s, '') == not_open
	assert s.ids() == ['a', 'b', 'c', 'd']
	assert summary(s.close('b')!) == 'true|b|'
	assert s.ids() == ['a', 'c', 'd'] && !s.contains('b') && s.contains('c')
	assert close_error(mut s, 'b') == not_open
	assert summary(s.close('d')!) == 'true|d|d-opener'
	assert summary(s.close('a')!) == 'true|a|a-opener'
	assert s.ids() == ['c']

	// A closed id can open again, now on top.
	s.open(plain('a', .drawer))!
	assert s.ids() == ['c', 'a']
	s.open(blocking('b', .modal))!
	s.clear()!
	assert s.count() == 0 && s.active_modal_id() == '' && !s.is_inert('')!
	s.open(plain('a', .drawer))!
	assert s.ids() == ['a']
}

fn test_dismiss_top_non_modals_stops_at_the_modal_layer() {
	mut s := stack_of([
		plain('below', .popover),
		blocking('form', .modal),
		LayerSpec{ ...plain('menu', .popover), dismiss_on_escape: false, dismiss_on_backdrop: false },
		plain('side', .drawer),
		plain('hint', .tooltip),
	])!
	assert s.dismiss_top_non_modals()!.map(summary(it)) == ['true|hint|hint-opener',
		'true|side|side-opener', 'true|menu|menu-opener']
	assert s.ids() == ['below', 'form']
	assert s.dismiss_top_non_modals()!.len == 0
	assert s.ids() == ['below', 'form']
	s.close('form')!
	s.open(plain('other', .popover))!
	assert s.dismiss_top_non_modals()!.map(it.layer_id) == ['other', 'below']
	assert s.count() == 0
}

fn test_inertness_follows_the_top_most_modal_layer() {
	mut s := stack_of([plain('a', .popover), plain('b', .drawer)])!
	assert s.active_modal_id() == ''
	assert !s.is_inert('')! && !s.is_inert('a')! && !s.is_inert('b')!
	assert inert_error(s, 'missing') == not_open

	s.open(blocking('m1', .modal))!
	s.open(plain('c', .popover))!
	assert s.active_modal_id() == 'm1'
	assert s.is_inert('')! && s.is_inert('a')! && s.is_inert('b')!
	assert !s.is_inert('m1')! && !s.is_inert('c')!
	assert inert_error(s, 'missing') == not_open

	s.open(blocking('m2', .drawer))!
	s.open(plain('d', .tooltip))!
	assert s.active_modal_id() == 'm2'
	assert s.is_inert('')! && s.is_inert('a')! && s.is_inert('m1')! && s.is_inert('c')!
	assert !s.is_inert('m2')! && !s.is_inert('d')!

	s.close('m2')!
	assert s.active_modal_id() == 'm1'
	assert s.is_inert('b')! && !s.is_inert('m1')! && !s.is_inert('c')! && !s.is_inert('d')!
	s.close('m1')!
	assert s.active_modal_id() == ''
	assert !s.is_inert('')! && !s.is_inert('a')!
}

fn test_open_rejects_without_changing_the_stack() {
	mut s := stack_of([plain('a', .popover)])!
	assert open_error(mut s, LayerSpec{ id: 'm' }) == 'overlay: a layer of kind .modal must set modal'
	assert open_error(mut s, LayerSpec{ modal: true }) == 'overlay: id must not be empty'
	assert open_error(mut s, blocking('a', .modal)) == 'overlay: id is already open'
	assert s.ids() == ['a'] && s.active_modal_id() == ''

	// Every other kind may be modal or not.
	for kind in [LayerKind.drawer, .popover, .tooltip] {
		assert open_error(mut s, plain('${kind}-plain', kind)) == ''
		assert open_error(mut s, blocking('${kind}-modal', kind)) == ''
		assert s.active_modal_id() == '${kind}-modal'
	}

	mut full := new_stack()
	for i in 0 .. max_layers {
		full.open(plain('layer-${i}', .popover))!
	}
	assert full.count() == 64
	assert open_error(mut full, plain('extra', .popover)) == 'overlay: at most 64 layers can be open'
	assert full.count() == 64 && !full.contains('extra')
	full.close('layer-0')!
	full.open(plain('extra', .popover))!
	assert full.count() == 64 && full.contains('extra')
}

// check_rejected tries bad text in both id fields. Comparing whole messages also shows
// that they never repeat the text.
fn check_rejected(bad string, reason string) {
	mut s := new_stack()
	for candidate in [bad, 'id' + bad, 'id' + bad + 'x'] {
		assert open_error(mut s, plain(candidate, .popover)) == 'overlay: id ${reason}'
		focus := LayerSpec{ id: 'ok', kind: .popover, return_focus_id: candidate }
		assert open_error(mut s, focus) == 'overlay: return_focus_id ${reason}'
	}
	assert s.count() == 0
}

fn test_id_text() {
	// The other six White_Space code points are control characters, checked below.
	for code in [0x20, 0xa0, 0x1680, 0x2000, 0x2001, 0x2002, 0x2003, 0x2004, 0x2005, 0x2006, 0x2007,
		0x2008, 0x2009, 0x200a, 0x2028, 0x2029, 0x202f, 0x205f, 0x3000] {
		check_rejected(rune(code).str(), 'must not contain white space')
	}
	for code in 0 .. 0xa0 {
		if code < 0x20 || code >= 0x7f {
			check_rejected(rune(code).str(), 'must not contain control characters')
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
		check_rejected(bytes.bytestr(), 'must be valid UTF-8')
	}

	// Neighbors of every rejected range, and the edges of each UTF-8 width.
	mut s := new_stack()
	for code in [0x21, 0x7e, 0xa1, 0x7ff, 0x800, 0x167f, 0x1681, 0x1fff, 0x200b, 0x2027, 0x202a,
		0x202e, 0x2030, 0x205e, 0x2060, 0x2fff, 0x3001, 0xd7ff, 0xe000, 0xffff, 0x10000, 0x10ffff] {
		id := rune(code).str()
		s.open(LayerSpec{ id: id, kind: .popover, return_focus_id: id })!
		assert summary(s.close(id)!) == 'true|${id}|${id}'
	}
}

fn test_copies_are_independent() {
	mut base := new_stack()
	for i in 0 .. 9 {
		// Some of these sizes leave spare capacity, where a shared array would show.
		base.open(plain('layer-${i}', .popover))!
		before := base.ids()
		mut left := base
		mut right := base
		left.open(plain('left', .popover))!
		right.open(plain('right', .popover))!
		assert left.ids()[i + 1] == 'left' && right.ids()[i + 1] == 'right'
		assert base.ids() == before
	}
	before := base.ids()
	mut closing := base
	closing.close('layer-0')!
	assert base.ids() == before && closing.count() == 8
	mut escaping := base
	escaping.dismiss_escape()!
	escaping.open(plain('new', .popover))!
	assert base.ids() == before && escaping.ids()[8] == 'new'
	mut pressing := base
	pressing.dismiss_backdrop()!
	pressing.open(plain('new', .popover))!
	assert base.ids() == before && pressing.ids()[8] == 'new'
	mut emptying := base
	emptying.dismiss_top_non_modals()!
	emptying.open(plain('new', .popover))!
	assert base.ids() == before && emptying.ids() == ['new']
	mut clearing := base
	clearing.clear()!
	clearing.open(plain('new', .popover))!
	assert base.ids() == before && clearing.ids() == ['new']

	mut listed := base.ids()
	listed[0] = 'changed'
	assert base.ids() == before
}
