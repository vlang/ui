module ime

fn test_round_trip_and_focus_notifications() ! {
	mut s := Session{}
	assert !s.is_composing()
	assert s.snapshot() == Snapshot{}
	id := 'search'
	s.begin(id)!
	assert s.is_composing()
	assert s.snapshot() == Snapshot{ target_id: id }
	anchor := Rect{-10, 3, 0, 18}
	s.set_anchor(anchor)!
	text := 'a\u304b\U0001f600z'
	clauses := [Clause{1, 4}, Clause{4, 8}]
	s.update(text, 1, 8, clauses, 4)!
	expected := Snapshot{
		target_id:    id
		text:         text
		marked_start: 1
		marked_end:   8
		clauses:      clauses.clone()
		cursor_byte:  4
		anchor:       anchor
	}
	assert s.snapshot() == expected
	s.begin(id)!
	assert s.snapshot() == expected
	s.update_for(id, text, 1, 8, clauses, 4)!
	assert s.snapshot() == expected
	final_text := '\u6f22\u5b57'
	committed := s.commit(final_text)!
	assert committed == final_text
	assert !s.is_composing()
	assert s.snapshot() == Snapshot{}
	double_commit := if _ := s.commit(final_text) { true } else { false }
	assert !double_commit
}

fn test_idle_guards_and_repeat_cancel() {
	mut s := Session{}
	id := 'x'
	updated := if _ := s.update(id, 0, 1, []Clause{}, 0) { true } else { false }
	assert !updated
	anchored := if _ := s.set_anchor(Rect{}) { true } else { false }
	assert !anchored
	committed := if _ := s.commit(id) { true } else { false }
	assert !committed
	cancelled := if _ := s.cancel_for(id) { true } else { false }
	assert !cancelled
	s.cancel()
	s.cancel()
	assert s.snapshot() == Snapshot{}
}

fn test_retarget_discards_preedit_and_rejects_late_events() ! {
	mut s := Session{}
	old := 'field'
	id := 'field2'
	s.begin(old)!
	s.update(old, 0, 5, [Clause{0, 5}], 3)!
	s.set_anchor(Rect{0, 0, 10, 10})!
	s.begin(id)!
	assert s.snapshot() == Snapshot{ target_id: id }
	s.set_anchor_for(id, Rect{1, 2, 3, 4})!
	s.update_for(id, id, 1, 6, [Clause{2, 5}], 0)!
	before := s.snapshot()
	for stale in [old, '', 'Field2', 'field29'] {
		updated := if _ := s.update_for(stale, old, 0, 5, []Clause{}, 0) { true } else { false }
		assert !updated
		anchored := if _ := s.set_anchor_for(stale, Rect{}) { true } else { false }
		assert !anchored
		committed := if _ := s.commit_for(stale, old) { true } else { false }
		assert !committed
		cancelled := if _ := s.cancel_for(stale) { true } else { false }
		assert !cancelled
		assert s.snapshot() == before
	}
	s.cancel_for(id)!
	assert !s.is_composing()
	assert s.snapshot() == Snapshot{}
	repeated_cancel := if _ := s.cancel_for(id) { true } else { false }
	assert !repeated_cancel
}

fn test_empty_update_clears_preedit_but_keeps_focus_and_anchor() ! {
	mut s := Session{}
	id := 'id'
	empty := ''
	s.begin(id)!
	s.update(id, 0, 2, [Clause{0, 1}], 2)!
	s.set_anchor(Rect{})!
	s.update(empty, 0, 0, []Clause{}, 0)!
	assert s.is_composing()
	assert s.snapshot() == Snapshot{ target_id: id, anchor: Rect{} }
	committed := s.commit_for(id, empty)!
	assert committed == ''
	assert s.snapshot() == Snapshot{}
}

fn test_cancel_and_copy_isolation() ! {
	mut s := Session{}
	id := 'name'.clone()
	text := 'test'.clone()
	mut input := [Clause{0, 2}, Clause{2, 4}]
	s.begin(id)!
	s.update(text, 0, 4, input, 2)!
	input[0] = Clause{1, 2}
	mut view := s.snapshot()
	assert view.clauses[0] == Clause{0, 2}
	view.clauses[1] = Clause{3, 4}
	view.target_id = 'changed'
	view.text = 'other'
	kept := s.snapshot()
	assert kept.clauses == [Clause{0, 2}, Clause{2, 4}]
	assert kept.target_id == id
	assert kept.text == text
	s.update(text, 0, 0, []Clause{}, 4)!
	assert s.snapshot().clauses.len == 0
	s.cancel()
	assert s.snapshot() == Snapshot{}
	assert kept.clauses.len == 2
	assert kept.text == text
}

fn test_rejected_targets_and_anchors_are_atomic() ! {
	mut s := Session{}
	id := 'focus'
	s.begin(id)!
	s.update(id, 0, 5, [Clause{0, 5}], 1)!
	s.set_anchor(Rect{min_int, max_int, max_int, 0})!
	before := s.snapshot()
	for bad in ['', 'i'.repeat(max_target_id_len + 1), '\u00e9'.repeat(max_target_id_len / 2) + 'x'] {
		began := if _ := s.begin(bad) { true } else { false }
		assert !began
		assert s.snapshot() == before
	}
	for rect in [Rect{1, 2, -1, 0}, Rect{3, 4, 0, min_int}] {
		anchored := if _ := s.set_anchor(rect) { true } else { false }
		assert !anchored
		assert s.snapshot() == before
	}
}

fn test_invalid_utf8_is_rejected_everywhere() ! {
	mut s := Session{}
	id := 'editor'
	s.begin(id)!
	s.update(id, 0, 6, [Clause{0, 6}], 6)!
	before := s.snapshot()
	// Include truncated tails, stray continuations, overlongs and non-scalars.
	for bad in ['\x80', 'a\xbf', '\xc0\x80', '\xc1\xbf', '\xc2', '\xdfx', '\xe1', '\xe1\x80', '\xe0\x9f\xbf',
		'\xed\xa0\x80', '\xed\xbf\xbf', '\xe1\x80a', '\xe1\xff\x80', '\xf0\x8f\xbf\xbf', '\xf1',
		'\xf1\x80', '\xf1\x80\x80', '\xf2\x80\x80a', '\xf3\x80a\x80', '\xf4\x90\x80\x80', '\xf5\x80\x80\x80',
		'\xff'] {
		began := if _ := s.begin(bad) { true } else { false }
		assert !began
		updated := if _ := s.update(bad, 0, bad.len, []Clause{}, 0) { true } else { false }
		assert !updated
		committed := if _ := s.commit(bad) { true } else { false }
		assert !committed
		assert s.snapshot() == before
	}
}

fn test_valid_utf8_edges_and_embedded_nul() ! {
	mut s := Session{}
	for valid in ['a\x00b', '\x7f', '\xc2\x80', '\xdf\xbf', '\xe0\xa0\x80', '\xed\x9f\xbf', '\xef\xbf\xbd',
		'\xef\xbf\xbf', '\xf0\x90\x80\x80', '\xf4\x8f\xbf\xbf'] {
		s.begin(valid)!
		s.update(valid, 0, valid.len, [Clause{0, valid.len}], valid.len)!
		assert s.snapshot().text == valid
		committed := s.commit_for(valid, valid)!
		assert committed == valid
	}
}

fn test_every_byte_offset_and_integer_extremes() ! {
	mut s := Session{}
	id := 'editor'
	text := 'a\u00e9\u4e00\U0001f642'
	assert text.len == 10
	s.begin(id)!
	for pos in [0, 1, 3, 6, 10] {
		s.update(text, pos, pos, []Clause{}, pos)!
		assert s.snapshot().cursor_byte == pos
	}
	before := s.snapshot()
	for pos in [min_int, -1, 2, 4, 5, 7, 8, 9, 11, max_int] {
		start_ok := if _ := s.update(text, pos, 10, []Clause{}, 0) { true } else { false }
		assert !start_ok
		end_ok := if _ := s.update(text, 0, pos, []Clause{}, 0) { true } else { false }
		assert !end_ok
		cursor_ok := if _ := s.update(text, 0, 10, []Clause{}, pos) { true } else { false }
		assert !cursor_ok
		clause_start_ok := if _ := s.update(text, 0, 10, [Clause{pos, 10}], 0) {
			true
		} else {
			false
		}
		assert !clause_start_ok
		clause_end_ok := if _ := s.update(text, 0, 10, [Clause{0, pos}], 0) { true } else { false }
		assert !clause_end_ok
		assert s.snapshot() == before
	}
	reversed_ok := if _ := s.update(text, 6, 3, []Clause{}, 1) { true } else { false }
	assert !reversed_ok
	assert s.snapshot() == before
}

fn test_clause_order_overlap_and_mark_bounds() ! {
	mut s := Session{}
	text := 'abcdefgh'
	s.begin(text)!
	s.update(text, 1, 7, [Clause{1, 2}, Clause{4, 7}], 8)!
	before := s.snapshot()
	for bad in [[Clause{0, 2}], [Clause{6, 8}], [Clause{2, 2}], [Clause{4, 2}],
		[Clause{1, 5}, Clause{4, 6}], [Clause{4, 6}, Clause{1, 2}]] {
		accepted := if _ := s.update(text, 1, 7, bad, 0) { true } else { false }
		assert !accepted
		assert s.snapshot() == before
	}
}

fn test_caps_are_inclusive_and_measured_in_bytes() ! {
	assert max_target_id_len == 256
	assert max_preedit_bytes == 65536
	assert max_clauses == 256
	mut s := Session{}
	id := '\u00e9'.repeat(max_target_id_len / 2)
	text := '\u00e9'.repeat(max_preedit_bytes / 2)
	mut clauses := []Clause{len: max_clauses, init: Clause{2 * index, 2 * index + 2}}
	s.begin(id)!
	s.update(text, 0, text.len, clauses, text.len)!
	before := s.snapshot()
	assert before.target_id == id
	assert before.text == text
	assert before.clauses == clauses
	clauses << Clause{2 * max_clauses, 2 * max_clauses + 2}
	excess_clauses := if _ := s.update(text, 0, text.len, clauses, 0) { true } else { false }
	assert !excess_clauses
	large := text + 'x'
	excess_text := if _ := s.update(large, 0, 0, []Clause{}, 0) { true } else { false }
	assert !excess_text
	excess_commit := if _ := s.commit(large) { true } else { false }
	assert !excess_commit
	assert s.snapshot() == before
	committed := s.commit(text)!
	assert committed == text
	assert !s.is_composing()
}

fn test_native_text_hosts() {
	for platform in [Platform.macos, .windows, .linux_gtk, .linux_kde, .ios, .android] {
		caps := text_capabilities_for(platform)
		assert caps.native_host
		assert caps.soft_keyboard == (platform in [.ios, .android])
		assert caps.ime == ImeCapabilities{true, true, true}
		assert text_bridge_for(platform, .editable) == .native_host
		assert text_bridge_for(platform, .custom_drawn) == .hybrid
		assert text_bridge_for(platform, .readonly) == .readonly
	}
}

fn test_browser_x11_and_fallback_hosts() {
	for platform in [Platform.web, .wasm] {
		assert text_capabilities_for(platform) == TextCapabilities{true, false, ImeCapabilities{true, false, false}}
		assert text_bridge_for(platform, .editable) == .native_host
		assert text_bridge_for(platform, .custom_drawn) == .hybrid
		assert text_bridge_for(platform, .readonly) == .readonly
	}
	assert text_capabilities_for(.linux_x11) == TextCapabilities{false, false, ImeCapabilities{true, false, true}}
	assert text_bridge_for(.linux_x11, .editable) == .hybrid
	assert text_bridge_for(.linux_x11, .custom_drawn) == .hybrid
	assert text_bridge_for(.linux_x11, .readonly) == .readonly
	for platform in [Platform.tui, .unknown] {
		assert text_capabilities_for(platform) == TextCapabilities{}
		assert text_bridge_for(platform, .editable) == .custom
		assert text_bridge_for(platform, .custom_drawn) == .custom
		assert text_bridge_for(platform, .readonly) == .readonly
	}
}
