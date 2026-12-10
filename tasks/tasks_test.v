module main

import tasks

fn test_begin_supersede_one_shot_claim_and_cross_scope_isolation() {
	mut scope := tasks.new_scope('search-panel')!
	assert scope.scope_id() == 'search-panel'
	assert scope.revision() == 0
	assert !scope.is_disposed()
	assert scope.pending_count() == 0
	assert scope.pending_keys() == []string{}

	t1 := scope.begin('query')!
	assert t1.scope_id == 'search-panel' && t1.key == 'query' && t1.serial == 1 && t1.revision == 0
	assert scope.is_current(t1)!
	assert scope.pending_count() == 1

	// Starting a second request on the same key supersedes the first.
	t2 := scope.begin('query')!
	assert t2.serial == 2 && t2.revision == 0
	assert !scope.is_current(t1)!
	assert !scope.claim(t1)!
	assert scope.is_current(t2)!

	// Unrelated keys coexist and pending_keys returns sorted names.
	t_side := scope.begin('facets')!
	assert scope.pending_keys() == ['facets', 'query']

	// claim is one-shot: first succeeds, replay returns false, other key stays live.
	assert scope.claim(t2)!
	assert !scope.is_current(t2)!
	assert !scope.claim(t2)!
	assert scope.is_current(t_side)!
	assert scope.pending_keys() == ['facets']

	// Tokens from a different scope (even with matching key/serial/revision) or forged serial=0 never match.
	mut other := tasks.new_scope('profile-panel')!
	_ := other.begin('pad1')!
	_ := other.begin('pad2')!
	other_tok := other.begin('facets')!
	assert other_tok.serial == t_side.serial && other_tok.revision == t_side.revision
	assert !scope.is_current(other_tok)!
	assert !scope.claim(other_tok)!
	assert !scope.is_current(tasks.TaskToken{ scope_id: 'search-panel', key: 'facets', serial: 0, revision: 0 })!
	assert !scope.claim(tasks.TaskToken{ scope_id: 'search-panel', key: 'facets', serial: 0, revision: 0 })!
	assert scope.is_current(t_side)!
}

fn test_cancel_revisions_disposal_and_copy_on_write_isolation() {
	mut s1 := tasks.new_scope('doc-editor')!
	ta := s1.begin('save')!
	tb := s1.begin('lint')!

	// Value copy isolates pending map mutations across begin, claim, cancel, cancel_all, advance_revision, and dispose.
	mut s2 := s1
	assert s2.cancel('save')!
	assert !s2.cancel('save')!
	assert !s2.is_current(ta)!
	assert s1.is_current(ta)!
	assert s2.cancel_all()! == 1
	assert s2.cancel_all()! == 0
	assert s2.pending_count() == 0
	assert s1.pending_count() == 2 && s1.is_current(tb)!

	// Copy-on-write on begin, claim, advance_revision, and dispose does not affect the original copy.
	mut s3 := s1
	tc := s3.begin('preview')!
	assert !s1.is_current(tc)!
	mut s3_claim := s1
	assert s3_claim.claim(ta)!
	assert !s3_claim.is_current(ta)!
	assert s1.is_current(ta)!
	mut s4 := s1
	assert s4.advance_revision()! == 1
	assert s4.dispose()! == 0 && s4.is_disposed()
	assert !s1.is_disposed() && s1.revision() == 0 && s1.pending_count() == 2

	// Direct copy-on-write checks on fresh populated copies for cancel_all, advance_revision, and dispose.
	mut c1 := s1
	assert c1.cancel_all()! == 2
	assert s1.is_current(ta)! && s1.is_current(tb)!
	mut c2 := s1
	assert c2.advance_revision()! == 1
	assert s1.is_current(ta)! && s1.is_current(tb)!
	mut c3 := s1
	assert c3.dispose()! == 2
	assert s1.is_current(ta)! && s1.is_current(tb)!

	// Restarting a key after claim, cancel, or cancel_all keeps serial monotonic so old tokens never replay.
	mut s_mono := tasks.new_scope('mono-panel')!
	m1 := s_mono.begin('q')!
	assert s_mono.claim(m1)!
	m2 := s_mono.begin('q')!
	assert m2.serial > m1.serial && !s_mono.is_current(m1)! && !s_mono.claim(m1)!
	assert s_mono.cancel('q')!
	m3 := s_mono.begin('q')!
	assert m3.serial > m2.serial && !s_mono.is_current(m2)! && !s_mono.claim(m2)!
	assert s_mono.cancel_all()! == 1
	m4 := s_mono.begin('q')!
	assert m4.serial > m3.serial && !s_mono.is_current(m3)! && !s_mono.claim(m3)!

	// Distinct per-instance scope_id rejects tokens from a disposed instance; reusing the exact
	// same scope_id starts deterministically from (serial=1, revision=0) because there is no global state.
	mut inst1 := tasks.new_scope('panel#1')!
	old_inst := inst1.begin('load')!
	assert inst1.dispose()! == 1
	mut inst2 := tasks.new_scope('panel#2')!
	new_inst := inst2.begin('load')!
	assert !inst2.claim(old_inst)! && inst2.claim(new_inst)!
	mut reused := tasks.new_scope('panel#1')!
	reused_tok := reused.begin('load')!
	assert reused_tok == old_inst

	// advance_revision invalidates all pending tokens and bumps monotonic revision.
	rev1 := s1.advance_revision()!
	assert rev1 == 1 && s1.revision() == 1
	assert s1.pending_count() == 0
	assert !s1.is_current(ta)! && !s1.claim(ta)!
	assert !s1.is_current(tb)! && !s1.claim(tb)!

	td := s1.begin('save')!
	assert td.revision == 1 && td.serial == 3
	assert s1.is_current(td)!

	// Stale token with matching serial but old revision fails even if key exists in new revision.
	forged_old_rev := tasks.TaskToken{ scope_id: 'doc-editor', key: 'save', serial: td.serial, revision: 0 }
	assert !s1.is_current(forged_old_rev)!
	assert !s1.claim(forged_old_rev)!

	// dispose permanently closes the scope and drops pending tasks idempotently.
	assert s1.dispose()! == 1
	assert s1.is_disposed()
	assert s1.pending_count() == 0
	assert s1.dispose()! == 0
	assert !s1.is_current(td)!
	assert !s1.claim(td)!
	assert !s1.cancel('save')!
	if _ := s1.begin('after-dispose') {
		assert false
	}
	if _ := s1.advance_revision() {
		assert false
	}
}

fn test_zero_value_capacity_replacement_white_space_and_utf8() {
	// Zero-value Scope{} reports empty metadata and fails closed on lifecycle methods.
	mut zero := tasks.Scope{}
	assert zero.scope_id() == '' && zero.revision() == 0 && !zero.is_disposed()
	assert zero.pending_count() == 0 && zero.pending_keys() == []string{}
	if _ := zero.begin('k') {
		assert false
	}
	if _ := zero.is_current(tasks.TaskToken{}) {
		assert false
	}
	if _ := zero.claim(tasks.TaskToken{}) {
		assert false
	}
	if _ := zero.cancel('k') {
		assert false
	}
	if _ := zero.cancel_all() {
		assert false
	}
	if _ := zero.advance_revision() {
		assert false
	}
	if _ := zero.dispose() {
		assert false
	}

	// max_pending (1024) enforces cap on new keys while allowing superseding an existing key at capacity.
	mut capped := tasks.new_scope('cap-scope')!
	for i in 0 .. tasks.max_pending {
		_ := capped.begin('k${i}')!
	}
	assert capped.pending_count() == tasks.max_pending
	if _ := capped.begin('overflow-key') {
		assert false
	}
	// Replacing existing key k0 succeeds at capacity.
	replaced := capped.begin('k0')!
	assert capped.pending_count() == tasks.max_pending
	assert capped.claim(replaced)!
	// After claiming one slot, a new key succeeds again.
	fresh := capped.begin('overflow-key')!
	assert capped.is_current(fresh)!

	// Oversized identifier (>256 bytes) and empty identifier fail closed without echoing raw input.
	long_id := 'a'.repeat(257)
	if _ := tasks.new_scope('') {
		assert false
	}
	if _ := tasks.new_scope(long_id) {
		assert false
	} else {
		assert !err.msg().contains(long_id)
	}
	_ := tasks.new_scope('a'.repeat(256))!

	// Reject all 25 Unicode White_Space code points, C0 controls, DEL, C1 controls, and 8 malformed UTF-8 sequences.
	bad_samples := [
		'\t',
		'\n',
		'\x0b',
		'\x0c',
		'\r',
		' ',
		'\u0085',
		'\u00a0',
		'\u1680',
		'\u2000',
		'\u2001',
		'\u2002',
		'\u2003',
		'\u2004',
		'\u2005',
		'\u2006',
		'\u2007',
		'\u2008',
		'\u2009',
		'\u200a',
		'\u2028',
		'\u2029',
		'\u202f',
		'\u205f',
		'\u3000',
		'\x00',
		'\x1f',
		'\x7f',
		'\u0080',
		'\u009f',
		[u8(0x80)].bytestr(),
		[u8(0xc0), 0xaf].bytestr(),
		[u8(0xc2)].bytestr(),
		[u8(0xe0), 0x80, 0x80].bytestr(),
		[u8(0xed), 0xa0, 0x80].bytestr(),
		[u8(0xf0), 0x80, 0x80, 0x80].bytestr(),
		[u8(0xf4), 0x90, 0x80, 0x80].bytestr(),
		[u8(0xf5), 0x80, 0x80, 0x80].bytestr(),
	]
	mut vscope := tasks.new_scope('valid-scope')!
	for sample in bad_samples {
		probe := 'id${sample}end'
		if _ := tasks.new_scope(probe) {
			assert false
		} else {
			assert !err.msg().contains('\n') && !err.msg().contains('\r')
				&& !err.msg().contains(probe)
		}
		if _ := vscope.begin(probe) {
			assert false
		} else {
			assert !err.msg().contains('\n') && !err.msg().contains('\r')
				&& !err.msg().contains(probe)
		}
		if _ := vscope.cancel(probe) {
			assert false
		} else {
			assert !err.msg().contains(probe)
		}
	}
	// Truncated UTF-8 sequence at end of string (no trailing bytes) is rejected cleanly.
	trunc_end := 'id' + [u8(0xc2)].bytestr()
	if _ := vscope.begin(trunc_end) {
		assert false
	} else {
		assert !err.msg().contains(trunc_end)
	}
	// Valid non-ASCII UTF-8 identifiers pass cleanly.
	utok := vscope.begin('検索:αβγ')!
	assert vscope.claim(utok)!
}
