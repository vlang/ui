module optimistic

import x.json2

const not_constructed = 'optimistic: construct the ledger with new_ledger'
const not_pending = 'optimistic: id is not pending'
const too_many = 'optimistic: too many pending mutations'
const letters = ['a', 'b', 'c', 'd']!

// typed depends on the order of the actions, so a wrong order shows up in the state.
fn typed(text string, piece string) string {
	return text + piece
}

fn add_item(items []string, item string) []string {
	mut next := items.clone()
	next << item
	return next
}

fn count_item(stock map[string]int, item string) map[string]int {
	mut next := stock.clone()
	next[item] = stock[item] + 1
	return next
}

// show lists the confirmed state, the pending mutations and the next id.
fn show(l Ledger[string, string]) string {
	mut parts := [l.committed_state]
	for entry in l.entries {
		parts << '${entry.id}${entry.action}'
	}
	parts << '/${l.next_id}'
	return parts.join(' ')
}

// staged returns a ledger with the confirmed state S and the mutations 1a, 2b, 3c and 4d.
fn staged() !Ledger[string, string] {
	mut l := new_ledger[string, string]('S', LedgerConfig{})!
	for letter in letters {
		l.stage(letter)!
	}
	return l
}

fn config_error(limit int) string {
	new_ledger[string, string]('S', LedgerConfig{ max_pending: limit }) or { return err.msg() }
	return ''
}

fn committed_error(l Ledger[string, string]) string {
	l.committed() or { return err.msg() }
	return ''
}

fn state_error(l Ledger[string, string]) string {
	l.state(typed) or { return err.msg() }
	return ''
}

fn preview_error(l Ledger[string, string], id u64) string {
	l.preview_without(id, typed) or { return err.msg() }
	return ''
}

fn stage_error(mut l Ledger[string, string], action string) string {
	l.stage(action) or { return err.msg() }
	return ''
}

fn ack_error(mut l Ledger[string, string], id u64) string {
	l.ack(id, 'wrong') or { return err.msg() }
	return ''
}

fn ack_through_error(mut l Ledger[string, string], id u64) string {
	l.ack_through(id, 'wrong') or { return err.msg() }
	return ''
}

fn reject_error(mut l Ledger[string, string], id u64) string {
	l.reject(id) or { return err.msg() }
	return ''
}

fn rebase_error(mut l Ledger[string, string]) string {
	l.rebase('wrong') or { return err.msg() }
	return ''
}

fn clear_error(mut l Ledger[string, string]) string {
	l.clear_pending() or { return err.msg() }
	return ''
}

fn test_readme_example() {
	mut list := new_ledger[[]string, string](['milk'], LedgerConfig{})!
	eggs := list.stage('eggs')!
	tea := list.stage('tea')!
	both := list.state(add_item)!
	assert both == ['milk', 'eggs', 'tea']
	list.ack(tea, ['milk', 'tea'])!
	rebased := list.state(add_item)!
	assert rebased == ['milk', 'tea', 'eggs']
	list.reject(eggs)!
	rolled_back := list.state(add_item)!
	assert rolled_back == ['milk', 'tea']
}

fn test_new_ledger() {
	l := new_ledger[string, string]('S', LedgerConfig{})!
	committed := l.committed()!
	state := l.state(typed)!
	assert committed == 'S' && state == 'S' && show(l) == 'S /1'
	assert l.pending_count() == 0 && !l.has_pending()
	assert l.pending().len == 0 && l.pending_ids().len == 0
	assert !l.is_pending(0) && !l.is_pending(1)
}

fn test_configured_limits() {
	for limit in [min_int, -1, 0, 257, max_int] {
		message := config_error(limit)
		assert message == 'optimistic: max_pending must be between 1 and 256'
	}
	for limit in [1, 2, 255, 256] {
		message := config_error(limit)
		assert message == ''
	}
}

fn test_stage_keeps_the_order() {
	mut l := new_ledger[string, string]('S', LedgerConfig{})!
	first := l.stage('a')!
	assert l.has_pending()
	second := l.stage('b')!
	third := l.stage('a')! // An equal action is still a separate mutation.
	assert first == 1 && second == 2 && third == 3
	assert show(l) == 'S 1a 2b 3a /4'
	assert l.pending_count() == 3 && l.has_pending()
	assert l.pending_ids() == [u64(1), 2, 3]
	assert l.is_pending(1) && l.is_pending(2) && l.is_pending(3)
	assert !l.is_pending(0) && !l.is_pending(4)
	pending := l.pending()
	assert pending.len == 3 && pending[1].id == 2 && pending[1].action == 'b'
}

fn test_state_applies_every_action_and_changes_nothing() {
	l := staged()!
	once := l.state(typed)!
	again := l.state(typed)!
	committed := l.committed()!
	assert once == 'Sabcd' && again == 'Sabcd' && committed == 'S'
	assert show(l) == 'S 1a 2b 3c 4d /5'
}

fn test_ack_rebases_the_others() {
	for i, want in ['N 2b 3c 4d /5=Nbcd', 'N 1a 3c 4d /5=Nacd', 'N 1a 2b 4d /5=Nabd',
		'N 1a 2b 3c /5=Nabc'] {
		id := u64(i + 1)
		mut l := staged()!
		l.ack(id, 'N')!
		state := l.state(typed)!
		assert '${show(l)}=${state}' == want
		assert !l.is_pending(id) && l.pending_count() == 3
	}
}

// The server handled 3 first, then 1, 4 and 2, and each answer holds its state at that point.
fn test_acks_out_of_order() {
	mut l := staged()!
	l.ack(3, 'Sc')!
	after_third := l.state(typed)!
	assert after_third == 'Scabd'
	l.ack(1, 'Sca')!
	after_first := l.state(typed)!
	assert after_first == 'Scabd'
	l.ack(4, 'Scad')!
	after_fourth := l.state(typed)!
	assert after_fourth == 'Scadb'
	l.ack(2, 'Scadb')!
	assert show(l) == 'Scadb /5' && !l.has_pending()
}

fn test_ack_through_takes_the_older_ones() {
	for i, want in ['N 2b 3c 4d /5=1', 'N 3c 4d /5=2', 'N 4d /5=3', 'N /5=4'] {
		mut l := staged()!
		removed := l.ack_through(u64(i + 1), 'N')!
		assert '${show(l)}=${removed}' == want
	}
}

fn test_ack_through_counts_only_what_was_pending() {
	mut l := staged()!
	l.reject(1)!
	l.ack(3, 'Sc')!
	removed := l.ack_through(4, 'Scbd')!
	assert removed == 2 && show(l) == 'Scbd /5'
}

// The answer to 1 arrives after an answer to 2 that already contains 1.
fn test_late_answer_is_refused() {
	mut l := staged()!
	l.ack_through(2, 'Sab')!
	late_ack := ack_error(mut l, 1)
	late_ack_through := ack_through_error(mut l, 1)
	late_reject := reject_error(mut l, 1)
	assert late_ack == not_pending && late_ack_through == not_pending && late_reject == not_pending
	assert show(l) == 'Sab 3c 4d /5'
}

fn test_reject_removes_one_as_previewed() {
	for i, want in ['S 2b 3c 4d /5=Sbcd', 'S 1a 3c 4d /5=Sacd', 'S 1a 2b 4d /5=Sabd',
		'S 1a 2b 3c /5=Sabc'] {
		id := u64(i + 1)
		mut l := staged()!
		preview := l.preview_without(id, typed)!
		assert show(l) == 'S 1a 2b 3c 4d /5'
		l.reject(id)!
		state := l.state(typed)!
		assert '${show(l)}=${state}' == want && preview == state
	}
}

fn test_rebase_keeps_every_mutation() {
	mut l := staged()!
	l.rebase('N')!
	state := l.state(typed)!
	assert state == 'Nabcd' && show(l) == 'N 1a 2b 3c 4d /5'
	mut idle := new_ledger[string, string]('S', LedgerConfig{})!
	idle.rebase('N')!
	assert show(idle) == 'N /1'
}

fn test_clear_pending() {
	mut l := staged()!
	dropped := l.clear_pending()!
	state := l.state(typed)!
	assert dropped == 4 && state == 'S' && show(l) == 'S /5'
	nothing := l.clear_pending()!
	assert nothing == 0 && show(l) == 'S /5'
}

fn test_ids_are_never_reused() {
	mut l := new_ledger[string, string]('S', LedgerConfig{ max_pending: 1 })!
	first := l.stage('a')!
	l.ack(first, 'Sa')!
	second := l.stage('b')!
	l.reject(second)!
	third := l.stage('c')!
	l.ack_through(third, 'Sac')!
	fourth := l.stage('d')!
	l.clear_pending()!
	l.rebase('N')!
	fifth := l.stage('e')!
	assert [first, second, third, fourth, fifth] == [u64(1), 2, 3, 4, 5]
	assert show(l) == 'N 5e /6'
}

fn test_unknown_ids_change_nothing() {
	mut l := staged()!
	l.ack(2, 'Sb')!
	l.reject(3)!
	for id in [u64(0), 2, 3, 5, 6, max_u64] {
		acking := ack_error(mut l, id)
		acking_through := ack_through_error(mut l, id)
		rejecting := reject_error(mut l, id)
		previewing := preview_error(l, id)
		assert acking == not_pending && acking_through == not_pending
		assert rejecting == not_pending && previewing == not_pending
		assert show(l) == 'Sb 1a 4d /5'
	}
}

fn test_default_limit() {
	mut l := new_ledger[string, string]('', LedgerConfig{})!
	for _ in 0 .. 256 {
		l.stage('.')!
	}
	refused := stage_error(mut l, '!')
	state := l.state(typed)!
	assert refused == too_many && state == '.'.repeat(256)
	assert l.pending_count() == max_pending && l.next_id == 257
	l.ack(256, '')!
	id := l.stage('.')!
	assert id == 257 && l.pending_count() == 256
}

fn test_configured_limit_frees_up() {
	mut l := new_ledger[string, string]('S', LedgerConfig{ max_pending: 2 })!
	l.stage('a')!
	l.stage('b')!
	refused := stage_error(mut l, 'c')
	assert refused == too_many && show(l) == 'S 1a 2b /3'
	l.reject(1)!
	id := l.stage('c')!
	assert id == 3 && show(l) == 'S 2b 3c /4'
	refused_again := stage_error(mut l, 'd')
	assert refused_again == too_many && show(l) == 'S 2b 3c /4'
}

fn test_ids_run_out_without_wrapping() {
	mut l := new_ledger[string, string]('S', LedgerConfig{})!
	l.next_id = max_u64 - 1
	last := l.stage('a')!
	assert last == max_u64 - 1
	refused := stage_error(mut l, 'b')
	assert refused == 'optimistic: no mutation ids are left'
	assert l.next_id == max_u64 && l.pending_ids() == [last]
	l.ack(last, 'Sa')!
	assert l.pending_count() == 0
}

// answer gives one server answer and returns how many mutations it removed.
fn answer(mut l Ledger[string, string], kind int, id u64, server string) !int {
	if kind == 0 {
		l.ack(id, server)!
		return 1
	}
	if kind == 1 {
		removed := l.ack_through(id, server)!
		return removed
	}
	l.reject(id)!
	return 1
}

// Every sequence of three answers to four mutations, compared with a plain list of open ids.
fn test_every_sequence_of_three_answers() {
	base := staged()!
	for sequence in 0 .. 12 * 12 * 12 {
		mut l := base
		mut server := 'S'
		mut unanswered := [u64(1), 2, 3, 4]
		for step, choice in [sequence % 12, (sequence / 12) % 12, sequence / 144] {
			kind := choice / 4
			id := u64(choice % 4 + 1)
			removed := answer(mut l, kind, id, 'N${step}') or { -1 }
			mut rest := []u64{}
			mut want := ''
			for other in unanswered {
				answered := other == id || (kind == 1 && other < id && id in unanswered)
				if !answered {
					rest << other
					want += letters[int(other) - 1]
				}
			}
			if id !in unanswered {
				assert removed == -1
			} else {
				assert removed == unanswered.len - rest.len
				if kind != 2 {
					server = 'N${step}'
				}
			}
			unanswered = rest.clone()
			state := l.state(typed)!
			committed := l.committed()!
			assert state == server + want && committed == server
			assert l.pending_ids() == unanswered
		}
	}
	assert show(base) == 'S 1a 2b 3c 4d /5'
}

// Each change gets a fresh copy, so no earlier change has already separated its storage.
fn test_every_change_leaves_the_original_alone() {
	before := 'S 1a 2b 3c 4d /5'
	base := staged()!

	mut one := base
	one.stage('x')!
	assert show(one) == 'S 1a 2b 3c 4d 5x /6' && show(base) == before

	// Removing one leaves room in the array, where two copies could append to the same slot.
	mut roomy := base
	roomy.reject(4)!
	mut two := roomy
	mut three := roomy
	two.stage('y')!
	three.stage('z')!
	assert show(two) == 'S 1a 2b 3c 5y /6' && show(three) == 'S 1a 2b 3c 5z /6'
	assert show(roomy) == 'S 1a 2b 3c /5' && show(base) == before

	mut acked := base
	acked.ack(1, 'N')!
	assert show(acked) == 'N 2b 3c 4d /5' && show(base) == before

	mut acked_through := base
	acked_through.ack_through(2, 'N')!
	assert show(acked_through) == 'N 3c 4d /5' && show(base) == before

	mut rejected := base
	rejected.reject(1)!
	assert show(rejected) == 'S 2b 3c 4d /5' && show(base) == before

	mut rebased := base
	rebased.rebase('N')!
	assert show(rebased) == 'N 1a 2b 3c 4d /5' && show(base) == before

	mut cleared := base
	cleared.clear_pending()!
	cleared.stage('z')!
	assert show(cleared) == 'S 5z /6' && show(base) == before
}

fn test_returned_arrays_are_copies() {
	l := staged()!
	mut pending := l.pending()
	pending[0] = Pending[string]{
		id:     9
		action: 'changed'
	}
	mut ids := l.pending_ids()
	ids[0] = 9
	assert show(l) == 'S 1a 2b 3c 4d /5' && l.pending_ids() == [u64(1), 2, 3, 4]
}

// V refuses some copies of a bare array or map, so each method that stores or folds one is used.
fn test_array_and_map_states() {
	mut list := new_ledger[[]string, string](['a'], LedgerConfig{})!
	list.stage('b')!
	last := list.stage('c')!
	without_last := list.preview_without(last, add_item)!
	assert without_last == ['a', 'b']
	removed := list.ack_through(last, ['a', 'b', 'c'])!
	acknowledged := list.committed()!
	assert removed == 2 && acknowledged == ['a', 'b', 'c']
	list.rebase(['z'])!
	pushed := list.committed()!
	assert pushed == ['z']

	mut stock := new_ledger[map[string]int, string]({
		'pen': 1
	}, LedgerConfig{})!
	pen := stock.stage('pen')!
	cup := stock.stage('cup')!
	both := stock.state(count_item)!
	assert both.len == 2 && both['pen'] == 2 && both['cup'] == 1
	without_pen := stock.preview_without(pen, count_item)!
	assert without_pen.len == 2 && without_pen['pen'] == 1 && without_pen['cup'] == 1
	answered := {
		'cup': 5
	}
	stock.ack(cup, answered)!
	rebased := stock.state(count_item)!
	assert rebased.len == 2 && rebased['cup'] == 5 && rebased['pen'] == 1
}

fn check_fails_closed(unusable Ledger[string, string]) {
	mut l := unusable
	reading := committed_error(l)
	showing := state_error(l)
	previewing := preview_error(l, 1)
	staging := stage_error(mut l, 'a')
	acking := ack_error(mut l, 1)
	acking_through := ack_through_error(mut l, 1)
	rejecting := reject_error(mut l, 1)
	rebasing := rebase_error(mut l)
	clearing := clear_error(mut l)
	assert reading == not_constructed && showing == not_constructed
	assert previewing == not_constructed && staging == not_constructed
	assert acking == not_constructed && acking_through == not_constructed
	assert rejecting == not_constructed && rebasing == not_constructed
	assert clearing == not_constructed
	assert l.pending_count() == 0 && !l.has_pending()
	assert l.pending().len == 0 && l.pending_ids().len == 0
	assert !l.is_pending(0) && !l.is_pending(1)
	assert l.limit == 0 && l.committed_state == '' && l.next_id == 0
}

fn test_zero_value_fails_closed() {
	check_fails_closed(Ledger[string, string]{})
}

fn test_json_decoding_cannot_fill_in_a_ledger() {
	numbers := '"initialized":true,"limit":5,"next_id":2'
	values := '"committed_state":"forged","entries":[{"id":1,"action":"forged"}]'
	decoded := json2.decode[Ledger[string, string]]('{${numbers},${values}}')!
	check_fails_closed(decoded)
}
