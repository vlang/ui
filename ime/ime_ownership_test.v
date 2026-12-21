// vtest vflags: -ownership
module ime

fn test_borrow_slices_and_reuse_after_commit() ! {
	mut s := Session{}
	mut raw := '[\u304bX]'.clone()
	mut pieces := [Clause{0, 3}, Clause{3, 4}]
	s.begin(raw[1..raw.len - 1])!
	s.update(raw[1..raw.len - 1], 0, 4, pieces, 3)!
	s.set_anchor(Rect{-1, 2, 0, 12})!
	pieces[1] = Clause{0, 4}
	mut first := s.snapshot()
	assert first.clauses[1] == Clause{3, 4}
	first.clauses[0] = Clause{1, 3}
	assert s.snapshot().clauses[0] == Clause{0, 3}
	kept := s.snapshot()
	committed := s.commit(raw[1..raw.len - 1])!
	assert !s.is_composing()
	raw = '[other]'.clone()
	s.begin(raw[1..raw.len - 1])!
	s.update(kept.text, 0, 4, kept.clauses, 0)!
	assert s.snapshot().target_id == 'other'
	assert kept.target_id == '\u304bX'
	assert kept.text == committed
	assert committed == '\u304bX'
	s.cancel()
	assert kept.clauses[1] == Clause{3, 4}
	assert pieces[1] == Clause{0, 4}
	assert raw == '[other]'
}

fn test_guarded_borrows_across_rejection_and_restart() ! {
	mut s := Session{}
	raw := '<field>'.clone()
	id := raw[1..raw.len - 1]
	draft := 'draft'.clone()
	parts := [Clause{1, 3}]
	s.begin(id)!
	s.set_anchor_for(raw[1..raw.len - 1], Rect{1, 2, 3, 4})!
	s.update_for(raw[1..raw.len - 1], draft, 0, 5, parts, 3)!
	updated := if _ := s.update_for(draft, id, 0, 5, parts, 3) { true } else { false }
	assert !updated
	committed := if _ := s.commit_for(draft, raw[1..raw.len - 1]) { true } else { false }
	assert !committed
	cancelled := if _ := s.cancel_for(draft) { true } else { false }
	assert !cancelled
	before := s.snapshot()
	assert before.text == draft
	result := s.commit_for(id, raw[1..raw.len - 1])!
	s.begin(result)!
	s.update_for(result, draft, 0, 5, parts, 0)!
	s.cancel_for(raw[1..raw.len - 1])!
	assert !s.is_composing()
	assert result == id
	assert raw == '<field>'
	assert parts == before.clauses
	assert text_bridge_for(.macos, .custom_drawn) == .hybrid
	assert text_capabilities_for(.macos).ime.preedit
}
