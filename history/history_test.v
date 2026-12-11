module history

struct DocState {
	title string
	body  string
	count int
}

fn test_basic_push_undo_redo_and_labels() {
	mut h := new_timeline('a')
	assert h.current() == 'a'
	assert !h.can_undo() && !h.can_redo()
	assert h.undo_count() == 0 && h.redo_count() == 0
	assert h.undo_label() == none && h.redo_label() == none
	assert !h.is_dirty()
	assert h.generation() == 1
	assert h.max_depth() == default_max_depth

	h.push('Type B', 'ab')!
	h.push('Type C', 'abc')!
	assert h.current() == 'abc'
	assert h.can_undo() && !h.can_redo()
	assert h.undo_count() == 2 && h.redo_count() == 0
	assert h.undo_label()? == 'Type C'
	assert h.redo_label() == none
	assert h.is_dirty()

	assert h.undo()! == 'ab'
	assert h.current() == 'ab'
	assert h.undo_count() == 1 && h.redo_count() == 1
	assert h.undo_label()? == 'Type B'
	assert h.redo_label()? == 'Type C'
	assert h.is_dirty()

	assert h.undo()! == 'a'
	assert !h.can_undo() && h.can_redo()
	assert h.undo_label() == none && h.redo_label()? == 'Type B'
	assert !h.is_dirty()

	assert h.redo()! == 'ab'
	assert h.redo()! == 'abc'
	assert h.can_undo() && !h.can_redo()
	assert h.is_dirty()
}

fn test_branch_truncates_redo_and_preserves_struct_values() {
	base := DocState{
		title: 'Draft'
		body:  ''
		count: 0
	}
	mut h := new_timeline(base)
	h.push('Edit 1', DocState{ title: 'Draft', body: 'hi', count: 1 })!
	h.push('Edit 2', DocState{ title: 'Draft', body: 'hi!', count: 2 })!
	h.undo()!
	assert h.redo_count() == 1
	// Pushing after undo discards the redo branch.
	h.push('Alt 2', DocState{ title: 'Final', body: 'hi?', count: 3 })!
	assert !h.can_redo() && h.redo_count() == 0
	assert h.undo_count() == 2
	assert h.current() == DocState{
		title: 'Final'
		body:  'hi?'
		count: 3
	}
	assert h.undo_label()? == 'Alt 2'
	assert h.undo()! == DocState{
		title: 'Draft'
		body:  'hi'
		count: 1
	}
}

fn test_max_depth_eviction_and_config_validation() {
	if _ := new_timeline_with_config('x', Config{ max_depth: 0 }) {
		assert false
	} else {
		assert err.msg() == 'history: max_depth must be > 0'
	}
	if _ := new_timeline_with_config('x', Config{ max_depth: -5 }) {
		assert false
	} else {
		assert err.msg() == 'history: max_depth must be > 0'
	}

	mut h := new_timeline_with_config(0, Config{ max_depth: 3 })!
	assert h.max_depth() == 3
	// max_int max_depth must not overflow entries.len checks.
	mut max_h := new_timeline_with_config(0, Config{ max_depth: max_int })!
	max_h.push('One', 1)!
	assert max_h.undo_count() == 1 && max_h.current() == 1
	for i in 1 .. 7 {
		h.push('Step ${i}', i)!
	}
	// Only the 3 most recent undo steps remain (baseline evicted to 3 -> 4 -> 5 -> 6).
	assert h.undo_count() == 3
	assert h.redo_count() == 0
	assert h.current() == 6
	assert h.undo()! == 5
	assert h.undo()! == 4
	assert h.undo()! == 3
	assert !h.can_undo()
	// Original baseline (gen 1) was evicted, so timeline remains dirty even at oldest kept state.
	assert h.is_dirty()
	if _ := h.undo() {
		assert false
	} else {
		assert err.msg() == 'history: nothing to undo'
	}
}

fn test_coalescing_and_barriers() {
	mut h := new_timeline('')
	h.push_coalesced('Typing', 'type', 'h')!
	g1 := h.generation()
	h.push_coalesced('Typing', 'type', 'he')!
	h.push_coalesced('Typing more', 'type', 'hel')!
	assert h.undo_count() == 1
	assert h.current() == 'hel'
	assert h.undo_label()? == 'Typing more'
	assert h.generation() > g1

	// Different key starts a new step.
	h.push_coalesced('Delete', 'del', 'he')!
	assert h.undo_count() == 2

	// Empty key never coalesces.
	h.push_coalesced('Paste 1', '', 'he1')!
	h.push_coalesced('Paste 2', '', 'he12')!
	assert h.undo_count() == 4

	// seal_coalesce acts as a barrier.
	h.push_coalesced('Drag', 'drag', 'd1')!
	h.seal_coalesce()
	h.push_coalesced('Drag', 'drag', 'd2')!
	assert h.undo_count() == 6

	// Regular push acts as a barrier.
	h.push_coalesced('Drag', 'drag', 'd3')!
	h.push('Format', 'D3')!
	h.push_coalesced('Drag', 'drag', 'D4')!
	assert h.undo_count() == 8

	// Undo + redo seals the restored tip so subsequent edits do not merge into it.
	h.undo()!
	h.redo()!
	h.push_coalesced('Drag', 'drag', 'D5')!
	assert h.undo_count() == 9

	// mark_saved acts as a coalescing barrier so undo can always return to the saved state.
	h.mark_saved()!
	assert !h.is_dirty()
	h.push_coalesced('Drag', 'drag', 'D6')!
	assert h.undo_count() == 10
	assert h.is_dirty()
	assert h.undo()! == 'D5'
	assert !h.is_dirty()

	// Coalescing after undo seals the prior active key so a same-key push discards redo
	// and starts a new step instead of overwriting the undone entry.
	mut u := new_timeline('')
	u.push_coalesced('Type', 'type', 'a')!
	u.push_coalesced('Edit', 'edit', 'b')!
	u.undo()!
	u.push_coalesced('Edit', 'edit', 'c')!
	assert u.redo_count() == 0 && u.undo_count() == 2
	assert u.undo()! == 'a'

	// Empty group commit and rolled-back group both seal coalescing on the prior entry.
	mut e := new_timeline('')
	e.push_coalesced('Type', 'k', 'a')!
	e.begin_group('noop')!
	e.commit_group()!
	e.push_coalesced('Type', 'k', 'ab')!
	assert e.undo_count() == 2 && e.undo()! == 'a'

	mut r := new_timeline('')
	r.push_coalesced('Type', 'k', 'a')!
	r.begin_group('abort')!
	r.seal_coalesce()
	r.push('x', 'zz')!
	r.rollback_group()!
	r.push_coalesced('Type', 'k', 'ab')!
	assert r.undo_count() == 2 && r.undo()! == 'a'
}

fn test_nested_groups_commit_rollback_and_empty_noop() {
	mut h := new_timeline('start')
	h.push('Step 1', 's1')!
	h.push('Step 2', 's2')!
	h.undo()!
	assert h.current() == 's1' && h.redo_count() == 1

	// Empty group commit is a no-op and preserves redo history (including after a rolled-back inner group).
	h.mark_saved()!
	clean_g := h.generation()
	h.begin_group('No-op')!
	assert h.in_group() && h.group_depth() == 1
	assert !h.can_undo() && !h.can_redo()
	assert h.undo_label() == none && h.redo_label() == none
	h.begin_group('Rolled back child')!
	h.push('Discarded', 'nope')!
	assert h.is_dirty() && h.generation() != clean_g
	h.rollback_group()!
	// Inner rollback must restore live_gen and clean status while outer group stays open.
	assert h.group_depth() == 1 && !h.is_dirty() && h.generation() == clean_g
	h.commit_group()!
	assert !h.in_group() && h.group_depth() == 0
	assert h.current() == 's1' && h.undo_count() == 1 && h.redo_count() == 1

	// Outer group made dirty ONLY via a committed nested inner group still commits atomically.
	mut nested_only := new_timeline('init')
	nested_only.begin_group('Outer Only')!
	nested_only.begin_group('Inner Edit')!
	nested_only.push('Leaf', 'leaf')!
	nested_only.commit_group()!
	nested_only.commit_group()!
	assert nested_only.undo_count() == 1 && nested_only.current() == 'leaf'
	assert nested_only.undo_label()? == 'Outer Only'

	// An outer group dirtied before an empty or rolled-back inner group must keep its dirty
	// flag and live generation, or committing it would silently drop the outer edit.
	mut kept := new_timeline('base')
	kept.begin_group('Outer Edit')!
	kept.push('Edit', 'edited')!
	edited_g := kept.generation()
	kept.begin_group('Empty child')!
	kept.commit_group()!
	kept.begin_group('Aborted child')!
	kept.push('Temp', 'temp')!
	kept.rollback_group()!
	assert kept.generation() == edited_g && kept.is_dirty()
	assert kept.current() == 'edited'
	kept.commit_group()!
	assert kept.undo_count() == 1 && kept.current() == 'edited'
	assert kept.undo_label()? == 'Outer Edit'

	// Outer group with nested inner rollback keeps outer edits and commits as one atomic step.
	h.begin_group('Batch Rename')!
	h.push('Inner A', 'a1')!
	assert h.current() == 'a1'
	h.begin_group('Speculative')!
	assert h.group_depth() == 2
	h.push_coalesced('Temp', 'k', 'bad')!
	assert h.current() == 'bad'
	h.rollback_group()!
	assert h.group_depth() == 1
	assert h.current() == 'a1'
	h.begin_group('Final Polish')!
	h.push('Inner B', 'a2')!
	h.commit_group()!
	assert h.group_depth() == 1
	assert h.current() == 'a2'
	h.commit_group()!
	assert !h.in_group()
	assert h.current() == 'a2'
	assert h.undo_count() == 2 && h.redo_count() == 0
	assert h.undo_label()? == 'Batch Rename'
	assert h.undo()! == 's1'
	assert h.redo()! == 'a2'

	// Outer rollback restores pre-group state, generation, dirty state, and redo branch.
	h.undo()! // back to s1, redo has a2
	h.mark_saved()!
	saved_g := h.generation()
	assert !h.is_dirty() && h.redo_count() == 1
	h.begin_group('Abortable')!
	h.push('Mut 1', 'tmp1')!
	h.begin_group('Nested')!
	h.push('Mut 2', 'tmp2')!
	h.commit_group()!
	assert h.is_dirty()
	h.rollback_group()!
	assert !h.in_group()
	assert h.current() == 's1'
	assert h.generation() == saved_g
	assert !h.is_dirty()
	assert h.redo_count() == 1
	assert h.redo_label()? == 'Batch Rename'

	// Group commit acts as a coalescing barrier (even if push_coalesced ran inside).
	h.begin_group('Wrap')!
	h.push_coalesced('Inside', 'same', 'w1')!
	h.commit_group()!
	h.push_coalesced('After', 'same', 'w2')!
	assert h.undo_count() == 3

	// Closing a group clears live_state and releases group-frame storage on both commit and rollback.
	mut evict := new_timeline_with_config('', Config{ max_depth: 1 })!
	evict.begin_group('outer')!
	evict.push('step1', 'outer snapshot')!
	evict.begin_group('inner')!
	evict.push('step2', 'evicted snapshot')!
	inner_buf := uint(evict.groups.data)
	evict.commit_group()!
	assert uint(evict.groups.data) != inner_buf
	outer_buf := uint(evict.groups.data)
	evict.commit_group()!
	assert evict.groups.cap == 0 && uint(evict.groups.data) != outer_buf
	evict.push('next', 'next')!
	evict.push('last', 'last')!
	assert evict.undo()! == 'next'
	assert evict.live_state != 'evicted snapshot'
	evict.begin_group('abort')!
	evict.push('temp', 'aborted snapshot')!
	abort_buf := uint(evict.groups.data)
	evict.rollback_group()!
	assert evict.live_state != 'aborted snapshot'
	assert evict.groups.cap == 0 && uint(evict.groups.data) != abort_buf
	evict.reset('fresh')!
	assert evict.groups.cap == 0 && uint(evict.groups.data) != abort_buf
}

fn test_savepoint_tracks_branch_truncation_and_reset() {
	mut h := new_timeline('v0')
	h.push('v1', 'v1')!
	h.push('v2', 'v2')!
	h.mark_saved()!
	assert !h.is_dirty()

	// Undo past savepoint -> dirty; redo back to savepoint -> clean.
	h.undo()!
	assert h.is_dirty()
	h.redo()!
	assert !h.is_dirty()

	// Undo past savepoint and branch away -> savepoint is unreachable, stays dirty even after undo.
	h.undo()!
	h.push('v2b', 'v2b')!
	assert h.is_dirty()
	h.undo()!
	assert h.is_dirty()
	h.undo()!
	assert h.is_dirty()

	// Value copies of a Timeline stay isolated across coalescing, groups, and savepoints.
	mut orig := new_timeline(0)
	orig.push_coalesced('first', 'typing', 1)!
	mut copy := orig
	orig.push_coalesced('second', 'typing', 2)!
	assert orig.current() == 2 && copy.current() == 1
	copy.mark_saved()!
	copy.push('third', 3)!
	assert copy.is_dirty() && copy.current() == 3 && orig.current() == 2

	// reset() establishes a fresh clean baseline while keeping max_depth.
	mut bounded := new_timeline_with_config('x', Config{ max_depth: 5 })!
	bounded.push('y', 'y')!
	assert bounded.is_dirty()
	bounded.reset('fresh')!
	assert bounded.current() == 'fresh'
	assert !bounded.is_dirty()
	assert !bounded.can_undo() && !bounded.can_redo()
	assert bounded.max_depth() == 5
}

fn test_fail_closed_errors_and_zero_value_safety() {
	// Zero-value Timeline[string]{} never panics on queries and fails on mutations.
	mut z := Timeline[string]{}
	assert z.current() == ''
	assert !z.can_undo() && !z.can_redo()
	assert z.undo_count() == 0 && z.redo_count() == 0
	assert z.undo_label() == none && z.redo_label() == none
	assert !z.is_dirty() && !z.in_group() && z.group_depth() == 0
	assert z.generation() == 0 && z.max_depth() == 0
	z.seal_coalesce()
	if _ := z.push('a', '1') {
		assert false
	} else {
		assert err.msg() == 'history: timeline must be created with new_timeline'
	}
	if _ := z.push_coalesced('a', 'k', '1') {
		assert false
	} else {
		assert err.msg() == 'history: timeline must be created with new_timeline'
	}
	if _ := z.undo() {
		assert false
	} else {
		assert err.msg() == 'history: timeline must be created with new_timeline'
	}
	if _ := z.redo() {
		assert false
	} else {
		assert err.msg() == 'history: timeline must be created with new_timeline'
	}
	if _ := z.begin_group('g') {
		assert false
	} else {
		assert err.msg() == 'history: timeline must be created with new_timeline'
	}
	if _ := z.commit_group() {
		assert false
	} else {
		assert err.msg() == 'history: timeline must be created with new_timeline'
	}
	if _ := z.rollback_group() {
		assert false
	} else {
		assert err.msg() == 'history: timeline must be created with new_timeline'
	}
	if _ := z.mark_saved() {
		assert false
	} else {
		assert err.msg() == 'history: timeline must be created with new_timeline'
	}
	if _ := z.reset('a') {
		assert false
	} else {
		assert err.msg() == 'history: timeline must be created with new_timeline'
	}

	// Valid timeline error paths leave state untouched.
	mut h := new_timeline('a')
	if _ := h.undo() {
		assert false
	} else {
		assert err.msg() == 'history: nothing to undo'
	}
	if _ := h.redo() {
		assert false
	} else {
		assert err.msg() == 'history: nothing to redo'
	}
	if _ := h.commit_group() {
		assert false
	} else {
		assert err.msg() == 'history: no open group to commit'
	}
	if _ := h.rollback_group() {
		assert false
	} else {
		assert err.msg() == 'history: no open group to rollback'
	}

	// Open group blocks undo, redo, mark_saved, and reset cleanly.
	h.push('b', 'b')!
	h.begin_group('tx')!
	h.push('c', 'c')!
	if _ := h.undo() {
		assert false
	} else {
		assert err.msg() == 'history: cannot undo while a group transaction is open'
	}
	if _ := h.redo() {
		assert false
	} else {
		assert err.msg() == 'history: cannot redo while a group transaction is open'
	}
	if _ := h.mark_saved() {
		assert false
	} else {
		assert err.msg() == 'history: cannot mark_saved while a group transaction is open'
	}
	if _ := h.reset('z') {
		assert false
	} else {
		assert err.msg() == 'history: cannot reset while a group transaction is open'
	}
	assert h.in_group() && h.current() == 'c'
	h.commit_group()!
	assert !h.in_group() && h.current() == 'c'
}
