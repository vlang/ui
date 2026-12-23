module autosave

import x.json2

const not_constructed = 'autosave: construct the ledger with new_autosave'
const time_went_back = 'autosave: now_ms must not go back'
const bad_retries = 'autosave: max_retries must be between 0 and 30'
const bad_wait = 'autosave: max_wait_ms must be 0 or at least idle_delay_ms'
const bad_backoff = 'autosave: retries need 1 <= base_backoff_ms <= max_backoff_ms'
const never_issued = 'autosave: revision was never issued'
const cannot_start = 'autosave: nothing to save, a save in flight or an open conflict'
const wrong_attempt = 'autosave: attempt_id is not the save in flight'
const same_version = 'autosave: remote_version is the base_version of the save'
const still_saving = 'autosave: wait for the save in flight'
const no_conflict = 'autosave: there is no conflict'
const unknown_resolution = 'autosave: unknown conflict resolution'
const no_revisions = 'autosave: revisions are used up'
const no_attempts = 'autosave: attempt ids are used up'

const last_number = u64(18446744073709551615)

const quick = AutosaveConfig{
	idle_delay_ms:   100
	max_wait_ms:     300
	base_backoff_ms: 10
	max_backoff_ms:  40
	max_retries:     3
}

// Call names every method that can fail.
enum Call {
	record_edit
	restore_revision
	due_reason
	poll_save
	begin_manual_save
	complete_save
	fail_save
	report_conflict
	note_external_version
	resolve_conflict
}

const all_calls = [Call.record_edit, .restore_revision, .due_reason, .poll_save, .begin_manual_save,
	.complete_save, .fail_save, .report_conflict, .note_external_version, .resolve_conflict]!

// run makes one call. Those that take an attempt id get the id of the last save.
fn run(mut l AutosaveLedger, call Call, now_ms u64) ! {
	id := l.active.attempt_id
	match call {
		.record_edit { l.record_edit(now_ms)! }
		.restore_revision { l.restore_revision(0, now_ms)! }
		.due_reason { l.due_reason(now_ms)! }
		.poll_save { l.poll_save(now_ms)! }
		.begin_manual_save { l.begin_manual_save(now_ms)! }
		.complete_save { l.complete_save(id, 8, now_ms)! }
		.fail_save { l.fail_save(id, true, now_ms)! }
		.report_conflict { l.report_conflict(id, 8, now_ms)! }
		.note_external_version { l.note_external_version(9, now_ms)! }
		.resolve_conflict { l.resolve_conflict(.keep_local, now_ms)! }
	}
}

// refusal returns the error of a call, or '' when it succeeds, and checks that an error changed
// nothing.
fn refusal(mut l AutosaveLedger, call Call, now_ms u64) string {
	before := l
	run(mut l, call, now_ms) or {
		assert l == before
		return err.msg()
	}
	return ''
}

fn config_error(cfg AutosaveConfig) string {
	new_autosave(cfg, 7, 0) or { return err.msg() }
	return ''
}

fn restore_error(mut l AutosaveLedger, revision u64, now_ms u64) string {
	l.restore_revision(revision, now_ms) or { return err.msg() }
	return ''
}

fn complete_error(mut l AutosaveLedger, id u64, now_ms u64) string {
	l.complete_save(id, 8, now_ms) or { return err.msg() }
	return ''
}

fn fail_error(mut l AutosaveLedger, id u64, now_ms u64) string {
	l.fail_save(id, true, now_ms) or { return err.msg() }
	return ''
}

fn conflict_error(mut l AutosaveLedger, id u64, version u64, now_ms u64) string {
	l.report_conflict(id, version, now_ms) or { return err.msg() }
	return ''
}

fn resolve_error(mut l AutosaveLedger, resolution ConflictResolution, now_ms u64) string {
	l.resolve_conflict(resolution, now_ms) or { return err.msg() }
	return ''
}

// edited returns a ledger at version 7 with revision 1 recorded at 0.
fn edited(cfg AutosaveConfig) !AutosaveLedger {
	mut l := new_autosave(cfg, 7, 0)!
	l.record_edit(0)!
	return l
}

// saving returns a ledger that started to save revision 1 as attempt 1 at 50.
fn saving(cfg AutosaveConfig) !AutosaveLedger {
	mut l := edited(cfg)!
	l.begin_manual_save(50)!
	return l
}

// conflicted returns a ledger whose save of revision 1 met version 8 instead of 7 at 60.
fn conflicted(cfg AutosaveConfig) !AutosaveLedger {
	mut l := saving(cfg)!
	l.report_conflict(1, 8, 60)!
	return l
}

// samples returns a ledger with unsaved changes, one with a save in flight and one in conflict.
fn samples() ![]AutosaveLedger {
	dirty := edited(quick)!
	busy := saving(quick)!
	stopped := conflicted(quick)!
	return [dirty, busy, stopped]
}

// check_due checks the next due time and its reason through every method that reports them.
fn check_due(l AutosaveLedger, due_ms u64, reason SaveReason) ! {
	st := l.status()
	assert st.has_due_time
	assert st.next_due_ms == due_ms
	next := l.next_due_ms() or { last_number }
	assert next == due_ms
	if due_ms > l.last_now_ms {
		early := l.due_reason(due_ms - 1)!
		assert early == .none
	}
	if due_ms >= l.last_now_ms {
		due := l.due_reason(due_ms)!
		assert due == reason
	}
	late := l.due_reason(last_number)!
	assert late == reason
}

fn check_not_due(l AutosaveLedger) ! {
	st := l.status()
	assert !st.has_due_time
	assert st.next_due_ms == 0
	next := l.next_due_ms() or { last_number }
	assert next == last_number
	late := l.due_reason(last_number)!
	assert late == .none
}

fn test_readme_example() {
	mut doc := new_autosave(AutosaveConfig{}, 7, 0)!
	doc.record_edit(100)!
	save := doc.poll_save(1100)!
	assert save.reason == .idle_debounce && save.revision == 1 && save.base_version == 7
	doc.record_edit(1200)!
	written := doc.complete_save(save.attempt_id, 8, 1300)!
	assert written.phase == .dirty && written.next_due_ms == 2200
	undone := doc.restore_revision(1, 1400)!
	assert undone.phase == .clean && undone.can_close
}

fn test_config_limits() {
	assert max_retry_limit == 30
	assert config_error(AutosaveConfig{}) == ''
	for retries in [0, 1, 29, 30] {
		assert config_error(AutosaveConfig{ max_retries: retries }) == ''
	}
	for retries in [-2147483647, -1, 31, 2147483647] {
		assert config_error(AutosaveConfig{ max_retries: retries }) == bad_retries
	}
	assert config_error(AutosaveConfig{ idle_delay_ms: 5, max_wait_ms: 4 }) == bad_wait
	assert config_error(AutosaveConfig{ idle_delay_ms: 5, max_wait_ms: 5 }) == ''
	assert config_error(AutosaveConfig{ idle_delay_ms: 5, max_wait_ms: 0 }) == ''
	assert config_error(AutosaveConfig{ idle_delay_ms: 0, max_wait_ms: 0 }) == ''
	assert config_error(AutosaveConfig{ idle_delay_ms: 0, max_wait_ms: 1 }) == ''
	assert config_error(AutosaveConfig{ idle_delay_ms: last_number, max_wait_ms: 0 }) == ''
	for retries in [1, 30] {
		assert config_error(AutosaveConfig{ ...quick, base_backoff_ms: 0, max_retries: retries }) == bad_backoff
		assert config_error(AutosaveConfig{ ...quick, base_backoff_ms: 41, max_retries: retries }) == bad_backoff
		assert config_error(AutosaveConfig{ ...quick, base_backoff_ms: 40, max_retries: retries }) == ''
		assert config_error(AutosaveConfig{ ...quick, base_backoff_ms: 1, max_retries: retries }) == ''
	}
	assert config_error(AutosaveConfig{ ...quick, base_backoff_ms: 0, max_backoff_ms: 0, max_retries: 0 }) == ''
	assert config_error(AutosaveConfig{ ...quick, base_backoff_ms: 41, max_retries: 0 }) == ''
}

fn test_new_ledger_is_clean() {
	mut l := new_autosave(quick, 7, 5)!
	assert l.is_initialized()
	assert l.status() == SaveStatus{
		phase:          .clean
		remote_version: 7
		can_close:      true
	}
	check_not_due(l)!
	nothing := l.poll_save(1000)!
	assert nothing == SaveAttempt{}
	assert nothing.reason == .none
	assert refusal(mut l, .begin_manual_save, 1000) == cannot_start
}

fn check_fails_closed(original AutosaveLedger) {
	mut l := original
	assert !l.is_initialized()
	assert l.status() == SaveStatus{}
	assert !l.status().can_close
	next := l.next_due_ms() or { last_number }
	assert next == last_number
	for call in all_calls {
		for now in [u64(0), 100, last_number] {
			assert refusal(mut l, call, now) == not_constructed
		}
	}
	assert l == original
}

fn test_zero_value_fails_closed() {
	check_fails_closed(AutosaveLedger{})
}

fn test_decoded_ledger_fails_closed() {
	config := '"config":{"idle_delay_ms":1,"max_wait_ms":2,"max_retries":1}'
	numbers := '"local_revision":3,"saved_revision":2,"max_issued_revision":4,"remote_version":8'
	times := '"last_now_ms":5,"has_dirty_origin":true,"first_dirty_ms":1,"last_edit_ms":2'
	active := '"active":{"attempt_id":1,"revision":3}'
	for phase in ['"clean"', '"dirty"', '"saving"', '"conflict"', '2'] {
		source := '{"initialized":true,"phase":${phase},${config},${numbers},${times},${active}}'
		decoded := json2.decode[AutosaveLedger](source)!
		check_fails_closed(decoded)
	}
}

fn test_time_must_not_go_back() {
	originals := samples()!
	for original in originals {
		for call in all_calls {
			mut l := original
			l.last_now_ms = 80
			for now in [u64(0), 79] {
				assert refusal(mut l, call, now) == time_went_back
			}
			// The same time again is fine, whatever else the call may object to.
			message := refusal(mut l, call, 80)
			assert message != time_went_back
		}
	}
	// Every call that succeeds moves the clock, except due_reason.
	mut l := edited(quick)!
	l.due_reason(40)!
	assert l.last_now_ms == 0
	l.poll_save(10)!
	assert l.last_now_ms == 10
	l.record_edit(11)!
	assert l.last_now_ms == 11
	l.restore_revision(1, 12)!
	assert l.last_now_ms == 12
	l.note_external_version(7, 13)!
	assert l.last_now_ms == 13
	l.begin_manual_save(14)!
	assert l.last_now_ms == 14
	l.record_edit(15)!
	l.complete_save(1, 8, 16)!
	assert l.last_now_ms == 16
	l.poll_save(200)!
	assert l.last_now_ms == 200
	l.fail_save(2, false, 201)!
	assert l.last_now_ms == 201
	l.note_external_version(9, 202)!
	assert l.last_now_ms == 202
	l.resolve_conflict(.accept_remote, 203)!
	assert l.last_now_ms == 203
	l.record_edit(204)!
	l.begin_manual_save(205)!
	l.report_conflict(3, 10, 206)!
	assert l.last_now_ms == 206
}

fn test_a_pause_makes_a_save_due() {
	mut l := edited(quick)!
	check_due(l, 100, .idle_debounce)!
	l.record_edit(60)!
	check_due(l, 160, .idle_debounce)!
	early := l.poll_save(159)!
	assert early == SaveAttempt{}
	assert l.status().phase == .dirty
	save := l.poll_save(160)!
	assert save == SaveAttempt{
		attempt_id:    1
		revision:      2
		base_version:  7
		started_at_ms: 160
		reason:        .idle_debounce
	}
	assert l.status() == SaveStatus{
		phase:             .saving
		local_revision:    2
		remote_version:    7
		dirty:             true
		in_flight:         true
		active_attempt_id: 1
	}
	check_not_due(l)!
	again := l.poll_save(1000)!
	assert again == SaveAttempt{}
	done := l.complete_save(1, 8, 1000)!
	assert done == SaveStatus{
		phase:          .clean
		local_revision: 2
		saved_revision: 2
		remote_version: 8
		can_close:      true
	}
	assert done == l.status()
	check_not_due(l)!
}

fn test_steady_changes_are_saved_after_max_wait() {
	mut l := edited(quick)!
	for now in [u64(90), 180] {
		l.record_edit(now)!
		check_due(l, now + 100, .idle_debounce)!
	}
	// At 200 both limits meet at 300, and the pause wins.
	l.record_edit(200)!
	check_due(l, 300, .idle_debounce)!
	l.record_edit(201)!
	check_due(l, 300, .max_wait)!
	l.record_edit(299)!
	check_due(l, 300, .max_wait)!
	save := l.poll_save(300)!
	assert save.reason == .max_wait
	assert save.revision == 6
	l.complete_save(1, 8, 310)!
	// The next change starts a new wait.
	l.record_edit(500)!
	l.record_edit(590)!
	check_due(l, 690, .idle_debounce)!
	l.record_edit(750)!
	check_due(l, 800, .max_wait)!
}

fn test_delays_of_zero_and_equal_limits() {
	at_once := edited(AutosaveConfig{ ...quick, idle_delay_ms: 0 })!
	check_due(at_once, 0, .idle_debounce)!
	mut unlimited := edited(AutosaveConfig{ ...quick, max_wait_ms: 0 })!
	for now in 1 .. 50 {
		unlimited.record_edit(u64(now) * 99)!
	}
	check_due(unlimited, 49 * 99 + 100, .idle_debounce)!
	mut equal := edited(AutosaveConfig{ ...quick, max_wait_ms: 100 })!
	check_due(equal, 100, .idle_debounce)!
	equal.record_edit(1)!
	check_due(equal, 100, .max_wait)!
}

fn test_due_times_stop_at_the_maximum() {
	near_end := last_number - 5
	mut l := new_autosave(quick, 7, near_end)!
	l.record_edit(near_end)!
	check_due(l, last_number, .idle_debounce)!
	save := l.poll_save(last_number)!
	assert save.attempt_id == 1
	l.fail_save(1, true, last_number)!
	check_due(l, last_number, .retry_due)!

	exact := AutosaveConfig{ ...quick, idle_delay_ms: 5, max_wait_ms: 0 }
	mut fits := new_autosave(exact, 7, near_end)!
	fits.record_edit(near_end)!
	check_due(fits, last_number, .idle_debounce)!

	longest := AutosaveConfig{ ...quick, idle_delay_ms: last_number, max_wait_ms: last_number }
	mut slow := edited(longest)!
	check_due(slow, last_number, .idle_debounce)!
	slow.record_edit(3)!
	check_due(slow, last_number, .idle_debounce)!
}

fn test_manual_save() {
	mut l := edited(quick)!
	save := l.begin_manual_save(1)!
	assert save == SaveAttempt{
		attempt_id:    1
		revision:      1
		base_version:  7
		started_at_ms: 1
		reason:        .manual_flush
	}
	assert refusal(mut l, .begin_manual_save, 2) == cannot_start
	l.complete_save(1, 8, 3)!
	assert refusal(mut l, .begin_manual_save, 4) == cannot_start
	mut blocked := conflicted(quick)!
	assert refusal(mut blocked, .begin_manual_save, 60) == cannot_start
}

fn test_change_during_a_save() {
	mut l := saving(quick)!
	second := l.record_edit(70)!
	assert second == 2
	third := l.record_edit(90)!
	assert third == 3
	assert l.status().phase == .saving
	assert l.status().active_attempt_id == 1
	check_not_due(l)!
	stale := l.complete_save(1, 8, 150)!
	assert stale.phase == .dirty
	assert stale.dirty
	assert !stale.can_close
	assert stale.local_revision == 3
	assert stale.saved_revision == 1
	assert stale.remote_version == 8
	// The pause counts from the last change at 90, and max_wait_ms from the one at 70.
	check_due(l, 190, .idle_debounce)!
	l.record_edit(280)!
	check_due(l, 370, .max_wait)!
	next := l.poll_save(370)!
	assert next.attempt_id == 2
	assert next.revision == 4
	assert next.base_version == 8
}

fn test_undo_during_a_save() {
	// Back at the old saved text, which the completed save has replaced.
	mut l := saving(quick)!
	undone := l.restore_revision(0, 60)!
	assert undone.phase == .saving
	assert !undone.dirty
	assert !undone.can_close
	mut other := l
	stale := l.complete_save(1, 8, 70)!
	assert stale.phase == .dirty
	assert stale.saved_revision == 1
	assert stale.local_revision == 0
	// The undo at 60 is a change during the save, so the pause counts from it.
	check_due(l, 160, .idle_debounce)!
	save := l.poll_save(160)!
	assert save.revision == 0
	assert save.base_version == 8
	clean := l.complete_save(2, 9, 180)!
	assert clean.can_close
	// The next wait starts with the next change.
	l.record_edit(500)!
	l.record_edit(590)!
	check_due(l, 690, .idle_debounce)!

	// The same undo, but the save failed, so the old text is still the saved one.
	for retryable in [true, false] {
		mut failing := other
		settled := failing.fail_save(1, retryable, 70)!
		assert settled.phase == .clean
		assert settled.can_close
		assert settled.consecutive_failures == 0
		check_not_due(failing)!
		// The document was clean, so max_wait_ms no longer counts from the undo at 60.
		failing.record_edit(330)!
		check_due(failing, 430, .idle_debounce)!
	}
	// A change after the undo is a change during the save like any other.
	other.record_edit(65)!
	other.complete_save(1, 8, 100)!
	check_due(other, 165, .idle_debounce)!
}

fn test_undo_during_a_save_keeps_the_first_change() {
	mut l := new_autosave(AutosaveConfig{ ...quick, max_wait_ms: 150 }, 7, 0)!
	l.record_edit(0)!
	l.begin_manual_save(1)!
	l.record_edit(10)!
	undone := l.restore_revision(0, 20)!
	assert undone.phase == .saving
	l.record_edit(100)!
	l.record_edit(140)!
	mut failing := l
	done := l.complete_save(1, 8, 150)!
	assert done.next_due_ms == 160
	check_due(l, 160, .max_wait)!
	save := l.poll_save(160)!
	assert save.attempt_id == 2
	assert save.reason == .max_wait
	assert save.revision == 4
	// After a failure the next change ends the retry delay, and the wait still counts from 10.
	failing.fail_save(1, true, 150)!
	failing.record_edit(155)!
	check_due(failing, 160, .max_wait)!
}

fn test_undo_to_the_text_being_saved() {
	mut l := saving(quick)!
	l.record_edit(60)!
	l.restore_revision(1, 70)!
	done := l.complete_save(1, 8, 80)!
	assert done.phase == .clean
	assert done.can_close
	l.record_edit(350)!
	l.record_edit(370)!
	check_due(l, 470, .idle_debounce)!
}

fn test_undo_to_the_saved_text() {
	mut l := edited(quick)!
	l.record_edit(10)!
	clean := l.restore_revision(0, 20)!
	assert clean == SaveStatus{
		phase:          .clean
		remote_version: 7
		can_close:      true
	}
	check_not_due(l)!
	redone := l.restore_revision(1, 500)!
	assert redone.phase == .dirty
	assert redone.local_revision == 1
	check_due(l, 600, .idle_debounce)!
	l.restore_revision(2, 590)!
	check_due(l, 690, .idle_debounce)!
	l.restore_revision(1, 680)!
	l.restore_revision(2, 770)!
	check_due(l, 800, .max_wait)!
	before := l
	assert restore_error(mut l, 3, 800) == never_issued
	assert restore_error(mut l, last_number, 800) == never_issued
	assert l == before
	// Numbers are not reused after an undo.
	l.restore_revision(0, 800)!
	next := l.record_edit(800)!
	assert next == 3
}

fn test_only_the_save_in_flight_can_be_answered() {
	mut l := saving(quick)!
	l.complete_save(1, 8, 60)!
	l.record_edit(60)!
	idle := l
	l.begin_manual_save(70)!
	mut waiting := l
	waiting.fail_save(2, true, 80)!
	mut stopped := l
	stopped.report_conflict(2, 9, 80)!
	for id in [u64(0), 1, 3, last_number] {
		before := l
		assert complete_error(mut l, id, 80) == wrong_attempt
		assert fail_error(mut l, id, 80) == wrong_attempt
		assert conflict_error(mut l, id, 9, 80) == wrong_attempt
		assert l == before
	}
	fresh := new_autosave(quick, 7, 0)!
	for original in [fresh, idle, waiting, stopped] {
		mut quiet := original
		for id in [u64(0), 1, 2, 3] {
			assert complete_error(mut quiet, id, 80) == wrong_attempt
			assert fail_error(mut quiet, id, 80) == wrong_attempt
			assert conflict_error(mut quiet, id, 9, 80) == wrong_attempt
		}
		assert quiet == original
	}
	done := l.complete_save(2, 9, 80)!
	assert done.can_close
}

// retry_delays fails one save again and again and returns the delay before each retry.
fn retry_delays(cfg AutosaveConfig) ![]u64 {
	mut delays := []u64{}
	mut l := saving(cfg)!
	for {
		now := l.last_now_ms
		st := l.fail_save(l.active.attempt_id, true, now)!
		assert st.consecutive_failures == delays.len + 1
		if st.phase == .failed {
			break
		}
		assert st.phase == .retry_wait
		check_due(l, st.next_due_ms, .retry_due)!
		delays << st.next_due_ms - now
		save := l.poll_save(st.next_due_ms)!
		assert save.reason == .retry_due
		assert save.revision == 1
		assert save.attempt_id == u64(delays.len) + 1
	}
	check_not_due(l)!
	return delays
}

fn check_delays(cfg AutosaveConfig, expected []u64) ! {
	delays := retry_delays(cfg)!
	assert delays == expected
}

fn test_retry_delays_double_up_to_the_maximum() {
	check_delays(quick, [u64(10), 20, 40])!
	check_delays(AutosaveConfig{ ...quick, max_retries: 5 }, [u64(10), 20, 40, 40, 40])!
	check_delays(AutosaveConfig{ ...quick, max_backoff_ms: 39 }, [u64(10), 20, 39])!
	check_delays(AutosaveConfig{ ...quick, max_backoff_ms: 10 }, [u64(10), 10, 10])!
	check_delays(AutosaveConfig{ ...quick, max_retries: 1 }, [u64(10)])!
	check_delays(AutosaveConfig{ ...quick, max_retries: 0 }, []u64{})!

	longest := retry_delays(AutosaveConfig{
		...quick
		base_backoff_ms: 1
		max_backoff_ms:  last_number / 4
		max_retries:     max_retry_limit
	})!
	assert longest.len == 30
	for i, delay in longest {
		assert delay == u64(1) << i
	}
}

fn test_long_retry_delays_do_not_overflow() {
	half := last_number / 2
	mut l := saving(AutosaveConfig{ ...quick, base_backoff_ms: half, max_backoff_ms: last_number })!
	// At time 0 each due time is the delay itself.
	l.last_now_ms = 0
	for delay in [half, last_number - 1, last_number] {
		waiting := l.fail_save(l.active.attempt_id, true, 0)!
		assert waiting.next_due_ms == delay
		l.begin_manual_save(0)!
	}
	mut over := saving(AutosaveConfig{
		...quick
		base_backoff_ms: half + 2
		max_backoff_ms:  last_number - 1
	})!
	over.fail_save(1, true, 50)!
	over.begin_manual_save(50)!
	capped := over.fail_save(2, true, 50)!
	assert capped.next_due_ms == last_number
}

fn test_failed_until_a_change_or_a_manual_save() {
	mut l := saving(quick)!
	failed := l.fail_save(1, false, 60)!
	assert failed == SaveStatus{
		phase:                .failed
		local_revision:       1
		remote_version:       7
		dirty:                true
		consecutive_failures: 1
	}
	check_not_due(l)!
	nothing := l.poll_save(5000)!
	assert nothing == SaveAttempt{}

	mut manual := l
	save := manual.begin_manual_save(5000)!
	assert save.attempt_id == 2
	assert save.reason == .manual_flush
	done := manual.complete_save(2, 8, 5001)!
	assert done.can_close
	assert done.consecutive_failures == 0

	mut changed := l
	changed.record_edit(5000)!
	assert changed.status().phase == .dirty
	assert changed.status().consecutive_failures == 0
	check_due(changed, 5100, .idle_debounce)!

	mut undone := l
	clean := undone.restore_revision(0, 5000)!
	assert clean.can_close
	assert clean.consecutive_failures == 0

	// The text is the one that failed, so there is nothing new to try.
	mut same := l
	again := same.restore_revision(1, 5000)!
	assert again == failed
	assert again.phase == .failed
	assert again.consecutive_failures == 1
	check_not_due(same)!
}

fn test_restoring_the_current_revision_only_moves_the_clock() {
	clean := new_autosave(quick, 7, 0)!
	mut dirty := edited(quick)!
	dirty.record_edit(60)!
	busy := saving(quick)!
	mut changed := busy
	changed.record_edit(60)!
	mut waiting := busy
	waiting.fail_save(1, true, 60)!
	mut failed := busy
	failed.fail_save(1, false, 60)!
	stopped := conflicted(quick)!
	mut kept := stopped
	kept.resolve_conflict(.keep_local, 60)!
	for original in [clean, dirty, busy, changed, waiting, failed, stopped, kept] {
		mut l := original
		same := l.restore_revision(original.local_revision, 65)!
		assert same == original.status()
		mut expected := original
		expected.last_now_ms = 65
		assert l == expected
	}
	dirty.restore_revision(2, 99)!
	check_due(dirty, 160, .idle_debounce)!
	dirty.record_edit(250)!
	check_due(dirty, 300, .max_wait)!
	waiting.restore_revision(1, 65)!
	assert waiting.status().consecutive_failures == 1
	check_due(waiting, 70, .retry_due)!
}

fn test_change_during_a_retry_delay() {
	mut l := saving(quick)!
	l.fail_save(1, true, 60)!
	check_due(l, 70, .retry_due)!
	mut undone := l
	l.record_edit(65)!
	assert l.status().phase == .dirty
	assert l.status().consecutive_failures == 0
	check_due(l, 165, .idle_debounce)!
	clean := undone.restore_revision(0, 65)!
	assert clean.can_close
	check_not_due(undone)!
	// A change during the failed save already started the wait.
	mut busy := saving(quick)!
	busy.record_edit(55)!
	busy.fail_save(1, true, 60)!
	check_due(busy, 70, .retry_due)!
	busy.record_edit(65)!
	busy.record_edit(300)!
	check_due(busy, 355, .max_wait)!
}

fn test_count_of_failures() {
	// A manual save keeps the count, so it does not bring back used up retries.
	mut l := saving(AutosaveConfig{ ...quick, max_retries: 1 })!
	l.fail_save(1, true, 50)!
	l.begin_manual_save(50)!
	second := l.fail_save(2, true, 50)!
	assert second.phase == .failed
	assert second.consecutive_failures == 2
	for i in 3 .. 40 {
		l.begin_manual_save(50)!
		st := l.fail_save(u64(i), true, 50)!
		assert st.phase == .failed
		counted := if i < 31 { i } else { 31 }
		assert st.consecutive_failures == counted
	}
	// A change during a save starts the count again.
	l.begin_manual_save(50)!
	assert l.status().consecutive_failures == 31
	l.record_edit(50)!
	assert l.status().consecutive_failures == 0
	fresh := l.fail_save(40, true, 50)!
	assert fresh.phase == .retry_wait
	assert fresh.consecutive_failures == 1
	assert fresh.next_due_ms == 60
	// So does a completed save.
	l.begin_manual_save(50)!
	done := l.complete_save(41, 8, 50)!
	assert done.consecutive_failures == 0
}

fn test_report_conflict() {
	mut l := saving(quick)!
	before := l
	assert conflict_error(mut l, 1, 7, 60) == same_version
	assert l == before
	st := l.report_conflict(1, 5, 60)!
	assert st == SaveStatus{
		phase:          .conflict
		local_revision: 1
		remote_version: 5
		dirty:          true
		has_conflict:   true
		conflict:       ConflictInfo{
			local_revision:   1
			expected_version: 7
			remote_version:   5
		}
	}
	check_not_due(l)!
	nothing := l.poll_save(5000)!
	assert nothing == SaveAttempt{}
	assert refusal(mut l, .begin_manual_save, 5000) == cannot_start
	// Failures before the conflict no longer count.
	mut unlucky := saving(quick)!
	unlucky.fail_save(1, true, 60)!
	unlucky.poll_save(70)!
	assert unlucky.status().consecutive_failures == 1
	met := unlucky.report_conflict(2, 8, 80)!
	assert met.consecutive_failures == 0
}

fn test_external_version_while_clean() {
	mut l := saving(quick)!
	l.complete_save(1, 8, 60)!
	same := l.note_external_version(8, 70)!
	assert same.phase == .clean
	assert same.local_revision == 1
	// The text of version 9 is another one than revision 1, so it gets its own number.
	newer := l.note_external_version(9, 80)!
	assert newer == SaveStatus{
		phase:          .clean
		local_revision: 2
		saved_revision: 2
		remote_version: 9
		can_close:      true
	}
	check_not_due(l)!
	for revision in [u64(1), 0] {
		mut undone := l
		old := undone.restore_revision(revision, 90)!
		assert old.phase == .dirty
		assert old.dirty
		assert !old.can_close
		assert old.local_revision == revision
		check_due(undone, 190, .idle_debounce)!
		back := undone.restore_revision(2, 100)!
		assert back.can_close
	}
	next := l.record_edit(90)!
	assert next == 3
	save := l.begin_manual_save(100)!
	assert save.base_version == 9
	assert refusal(mut l, .note_external_version, 110) == still_saving
}

fn test_external_version_while_clean_needs_a_revision() {
	mut l := new_autosave(quick, 7, 0)!
	l.max_issued_revision = last_number - 1
	last := l.note_external_version(8, 10)!
	assert last.can_close
	assert last.local_revision == last_number
	assert last.saved_revision == last_number
	assert refusal(mut l, .note_external_version, 20) == no_revisions
	assert l.status() == last
	assert l.last_now_ms == 10
	// The version it already has needs no number.
	same := l.note_external_version(8, 20)!
	assert same == last
}

fn test_external_version_with_unsaved_changes() {
	dirty := edited(quick)!
	mut waiting := saving(quick)!
	waiting.fail_save(1, true, 50)!
	mut failed := saving(quick)!
	failed.fail_save(1, false, 50)!
	for original in [dirty, waiting, failed] {
		mut l := original
		same := l.note_external_version(7, 60)!
		assert same == original.status()
		met := l.note_external_version(8, 60)!
		assert met.phase == .conflict
		assert met.consecutive_failures == 0
		assert met.remote_version == 8
		assert met.conflict == ConflictInfo{
			local_revision:   1
			expected_version: 7
			remote_version:   8
		}
		check_not_due(l)!
		repeated := l.note_external_version(8, 70)!
		assert repeated == met
		later := l.note_external_version(9, 80)!
		assert later.remote_version == 9
		assert later.conflict == ConflictInfo{
			local_revision:   1
			expected_version: 7
			remote_version:   9
		}
	}
}

fn test_changes_keep_a_conflict_open() {
	mut l := conflicted(quick)!
	second := l.record_edit(70)!
	assert second == 2
	assert l.status().phase == .conflict
	assert l.status().conflict == ConflictInfo{
		local_revision:   2
		expected_version: 7
		remote_version:   8
	}
	undone := l.restore_revision(0, 80)!
	assert undone.phase == .conflict
	assert undone.local_revision == undone.saved_revision
	assert undone.conflict.local_revision == 0
	assert undone.dirty
	assert !undone.can_close
	check_not_due(l)!
}

fn test_keep_local() {
	mut l := conflicted(quick)!
	l.record_edit(70)!
	kept := l.resolve_conflict(.keep_local, 500)!
	assert kept == SaveStatus{
		phase:          .dirty
		local_revision: 2
		remote_version: 8
		dirty:          true
		has_due_time:   true
		next_due_ms:    600
	}
	check_due(l, 600, .idle_debounce)!
	l.record_edit(590)!
	l.record_edit(680)!
	l.record_edit(770)!
	check_due(l, 800, .max_wait)!
	save := l.poll_save(800)!
	assert save.base_version == 8
	assert refusal(mut l, .resolve_conflict, 800) == no_conflict

	// The text of saved_revision needs a new number to be saved over the remote one.
	mut undone := conflicted(quick)!
	undone.restore_revision(0, 70)!
	renumbered := undone.resolve_conflict(.keep_local, 80)!
	assert renumbered.phase == .dirty
	assert renumbered.local_revision == 2
	assert renumbered.saved_revision == 0
	check_due(undone, 180, .idle_debounce)!
}

fn test_accept_remote() {
	mut l := conflicted(quick)!
	accepted := l.resolve_conflict(.accept_remote, 70)!
	assert accepted == SaveStatus{
		phase:          .clean
		local_revision: 2
		saved_revision: 2
		remote_version: 8
		can_close:      true
	}
	check_not_due(l)!
	nothing := l.poll_save(80)!
	assert nothing == SaveAttempt{}
	next := l.record_edit(500)!
	assert next == 3
	back := l.restore_revision(2, 510)!
	assert back.can_close
	assert back.local_revision == 2
	l.record_edit(900)!
	l.record_edit(990)!
	check_due(l, 1090, .idle_debounce)!
}

fn test_undo_after_accept_remote_is_not_clean() {
	// Revision 1 is the text from before the conflict, and 0 the one saved before it.
	for revision in [u64(1), 0] {
		mut l := conflicted(quick)!
		l.resolve_conflict(.accept_remote, 70)!
		undone := l.restore_revision(revision, 80)!
		assert undone == SaveStatus{
			phase:          .dirty
			local_revision: revision
			saved_revision: 2
			remote_version: 8
			dirty:          true
			has_due_time:   true
			next_due_ms:    180
		}
		check_due(l, 180, .idle_debounce)!
		mut redone := l
		clean := redone.restore_revision(2, 90)!
		assert clean.can_close
		save := l.poll_save(180)!
		assert save.revision == revision
		assert save.base_version == 8
		written := l.complete_save(2, 9, 190)!
		assert written.can_close
		assert written.saved_revision == revision
	}
	// The remote text gets a new number also when the conflict is at saved_revision.
	mut l := conflicted(quick)!
	l.restore_revision(0, 70)!
	accepted := l.resolve_conflict(.accept_remote, 80)!
	assert accepted.can_close
	assert accepted.local_revision == 2
	assert accepted.saved_revision == 2
	undone := l.restore_revision(0, 90)!
	assert undone.phase == .dirty
	assert !undone.can_close
}

fn test_mark_merged() {
	mut l := conflicted(quick)!
	merged := l.resolve_conflict(.mark_merged, 70)!
	assert merged.phase == .dirty
	assert merged.local_revision == 2
	assert merged.saved_revision == 0
	assert merged.remote_version == 8
	assert merged.conflict == ConflictInfo{}
	check_due(l, 170, .idle_debounce)!
	save := l.poll_save(170)!
	assert save.revision == 2
	assert save.base_version == 8
	done := l.complete_save(2, 9, 180)!
	assert done.can_close
}

fn test_undo_after_a_resolution_is_not_clean() {
	for resolution in [ConflictResolution.keep_local, .mark_merged] {
		mut l := conflicted(quick)!
		resolved := l.resolve_conflict(resolution, 70)!
		// The remote has the text of version 8, so revision 0 is not saved any more.
		undone := l.restore_revision(0, 80)!
		assert undone.phase == .dirty
		assert !undone.can_close
		assert undone.local_revision == resolved.local_revision + 1
		check_due(l, 180, .idle_debounce)!

		mut full := l
		full.max_issued_revision = last_number
		before := full
		assert restore_error(mut full, 0, 90) == no_revisions
		assert full == before

		// The same holds while the save is in flight, and after it failed.
		l.begin_manual_save(90)!
		busy := l.restore_revision(0, 95)!
		assert busy.dirty
		mut failing := l
		failed := failing.fail_save(2, true, 100)!
		assert failed.phase == .retry_wait

		// A written save ends it.
		written := l.complete_save(2, 9, 100)!
		assert written.phase == .dirty
		saved := written.saved_revision
		l.record_edit(110)!
		clean := l.restore_revision(saved, 120)!
		assert clean.can_close
		assert clean.local_revision == saved

		// So does accepting the remote text of a second conflict.
		failing.note_external_version(10, 130)!
		failing.resolve_conflict(.accept_remote, 140)!
		current := failing.status().saved_revision
		failing.record_edit(150)!
		accepted := failing.restore_revision(current, 160)!
		assert accepted.can_close
	}
}

fn test_unknown_resolution() {
	mut l := conflicted(quick)!
	mut undone := l
	undone.restore_revision(0, 70)!
	for value in [3, 42] {
		unknown := unsafe { ConflictResolution(value) }
		before := l
		assert resolve_error(mut l, unknown, 80) == unknown_resolution
		assert l == before
		undone_before := undone
		assert resolve_error(mut undone, unknown, 80) == unknown_resolution
		assert undone == undone_before
	}
}

fn test_revisions_run_out() {
	mut l := edited(quick)!
	l.max_issued_revision = last_number - 1
	last := l.record_edit(10)!
	assert last == last_number
	assert refusal(mut l, .record_edit, 20) == no_revisions
	l.note_external_version(8, 20)!
	mut undone := l
	undone.restore_revision(0, 30)!
	assert refusal(mut undone, .resolve_conflict, 40) == no_revisions
	for original in [l, undone] {
		for resolution in [ConflictResolution.mark_merged, .accept_remote] {
			mut full := original
			assert resolve_error(mut full, resolution, 40) == no_revisions
			assert full == original
			assert full.status().has_conflict
			// With one number left both work.
			mut room := original
			room.max_issued_revision = last_number - 1
			resolved := room.resolve_conflict(resolution, 40)!
			assert resolved.local_revision == last_number
			assert resolved.can_close == (resolution == .accept_remote)
		}
	}
	// This text has a number already.
	kept := l.resolve_conflict(.keep_local, 30)!
	assert kept.local_revision == last_number
	l.begin_manual_save(40)!
	done := l.complete_save(1, 9, 50)!
	assert done.can_close
}

fn test_attempt_ids_run_out() {
	mut l := edited(quick)!
	l.active = SaveAttempt{
		attempt_id: last_number - 1
	}
	save := l.begin_manual_save(10)!
	assert save.attempt_id == last_number
	l.fail_save(last_number, true, 20)!
	assert refusal(mut l, .begin_manual_save, 25) == no_attempts
	// A poll before the due time needs no id.
	early := l.poll_save(29)!
	assert early == SaveAttempt{}
	assert refusal(mut l, .poll_save, 30) == no_attempts
	assert l.last_now_ms == 29
	undone := l.restore_revision(0, 30)!
	assert undone.can_close
}

fn test_copies_are_independent() {
	originals := samples()!
	for original in originals {
		base := original
		mut changed := 0
		for call in all_calls {
			mut twin := base
			if refusal(mut twin, call, 400) == '' && call != .due_reason {
				assert twin != original
				changed++
			}
			assert base == original
		}
		assert changed >= 4
	}
}

// EventKind is what a due time can depend on.
enum EventKind {
	change
	save_started
	clean
	resolved
}

struct Event {
	kind EventKind
	at   u64
}

// Session plays an application, a remote and other writers against one ledger. Texts are numbers
// that are never used twice, so equal numbers mean equal texts. The application follows the README:
// it writes only over base_version, and it installs a remote text in the step that reports it. The
// model keeps no due time. It looks for one in the list of events, by the rule in the README.
struct Session {
	cfg AutosaveConfig
mut:
	l         AutosaveLedger
	seed      u64
	now       u64
	phase     SavePhase
	text      int   // On screen.
	last_text int   // The last number used.
	texts     []int // The application's undo history: the text of each revision.
	remote    []int // The text of each remote version.
	known     int   // The remote version the application knows.
	saved     int   // The revision last written or accepted.
	local     int
	events    []Event // All of them, in order.
	failures  int
	retry_at  u64
	save      SaveAttempt
	saves     int
}

fn (mut s Session) random(n int) int {
	s.seed = s.seed * 48271 % 2147483647
	return int(s.seed % u64(n))
}

fn (mut s Session) new_text() int {
	s.last_text++
	return s.last_text
}

// add_text makes a new text the latest revision.
fn (mut s Session) add_text() {
	text := s.new_text()
	s.texts << text
	s.local = s.texts.len - 1
}

fn (mut s Session) happened(kind EventKind) {
	s.events << Event{kind, s.now}
}

// settle ends a step without a save in flight or a conflict.
fn (mut s Session) settle() {
	s.phase = .dirty
	if s.local == s.saved {
		s.phase = .clean
		s.happened(.clean)
	}
}

// moved notes that the text changed to the one of revision s.local.
fn (mut s Session) moved() {
	s.text = s.texts[s.local]
	s.happened(.change)
	if s.phase == .conflict {
		return
	}
	s.failures = 0
	if s.phase != .saving {
		s.settle()
	}
}

fn (mut s Session) edit() ! {
	s.add_text()
	revision := s.l.record_edit(s.now)!
	assert revision == u64(s.local)
	s.moved()
}

fn (mut s Session) undo_or_redo() ! {
	// The saved and the current text are the most interesting ones to go back to.
	targets := [s.saved, s.local, s.random(s.texts.len), s.random(s.texts.len)]
	target := targets[s.random(4)]
	if target == s.local {
		// The text stays the same, so this is not a change.
		s.l.restore_revision(u64(target), s.now)!
		return
	}
	s.local = target
	if s.phase != .conflict && target == s.saved && s.texts[target] != s.remote[s.known] {
		s.texts << s.texts[target]
		s.local = s.texts.len - 1
	}
	s.l.restore_revision(u64(target), s.now)!
	s.moved()
}

fn (mut s Session) started(save SaveAttempt) {
	s.saves++
	assert save.attempt_id == u64(s.saves)
	assert save.revision == u64(s.local)
	assert save.base_version == u64(s.known)
	assert save.started_at_ms == s.now
	s.save = save
	s.phase = .saving
	s.happened(.save_started)
}

// wait returns the time of the first change since the last save started or the document was last
// clean, and that of the last change. After keep_local or mark_merged, both count from the resolution.
fn (s &Session) wait() (u64, u64) {
	last := s.events[s.events.len - 1].at
	mut first := last
	for i := s.events.len - 1; i >= 0 && s.events[i].kind == .change; i-- {
		first = s.events[i].at
	}
	return first, last
}

// due returns the due time and reason that the README gives for the current phase.
fn (s &Session) due() (u64, SaveReason) {
	if s.phase == .retry_wait {
		return s.retry_at, SaveReason.retry_due
	}
	if s.phase != .dirty {
		return last_number, SaveReason.none
	}
	first, last := s.wait()
	pause := last + s.cfg.idle_delay_ms
	limit := first + s.cfg.max_wait_ms
	if s.cfg.max_wait_ms != 0 && limit < pause {
		return limit, SaveReason.max_wait
	}
	return pause, SaveReason.idle_debounce
}

fn (mut s Session) poll() ! {
	due_ms, reason := s.due()
	if reason != .none && s.random(2) == 0 && due_ms > s.now {
		s.now = due_ms
	}
	save := s.l.poll_save(s.now)!
	if reason == .none || s.now < due_ms {
		assert save == SaveAttempt{}
		return
	}
	assert save.reason == reason
	s.started(save)
}

fn (mut s Session) answer() ! {
	version := s.remote.len - 1
	if version != s.known {
		s.l.report_conflict(s.save.attempt_id, u64(version), s.now)!
		s.met(version)
		return
	}
	s.remote << s.texts[int(s.save.revision)]
	s.known = version + 1
	s.saved = int(s.save.revision)
	s.l.complete_save(s.save.attempt_id, u64(s.known), s.now)!
	s.failures = 0
	s.settle()
}

fn (mut s Session) fail() ! {
	retryable := s.random(5) != 0
	s.l.fail_save(s.save.attempt_id, retryable, s.now)!
	s.settle()
	if s.phase == .clean {
		return
	}
	s.phase = .failed
	if retryable && s.failures < s.cfg.max_retries {
		s.phase = .retry_wait
		doubled := s.cfg.base_backoff_ms << s.failures
		longest := s.cfg.max_backoff_ms
		delay := if doubled < longest { doubled } else { longest }
		s.retry_at = s.now + delay
	}
	s.failures++
}

fn (mut s Session) met(version int) {
	s.known = version
	s.phase = .conflict
	s.failures = 0
}

fn (mut s Session) look_at_remote() ! {
	version := s.remote.len - 1
	s.l.note_external_version(u64(version), s.now)!
	if version == s.known {
		return
	}
	if s.phase != .clean {
		s.met(version)
		return
	}
	s.known = version
	s.text = s.remote[version]
	s.texts << s.text
	s.local = s.texts.len - 1
	s.saved = s.local
}

fn (mut s Session) resolve() ! {
	choice := s.random(3)
	if choice == 0 {
		s.l.resolve_conflict(.accept_remote, s.now)!
		s.texts << s.remote[s.known]
		s.local = s.texts.len - 1
		s.saved = s.local
	} else if choice == 1 {
		s.l.resolve_conflict(.keep_local, s.now)!
		if s.local == s.saved {
			s.texts << s.text
			s.local = s.texts.len - 1
		}
	} else {
		s.l.resolve_conflict(.mark_merged, s.now)!
		s.add_text()
	}
	s.phase = .dirty
	s.happened(.resolved)
	s.moved()
}

// step returns the number of the step it carried out, or -1 when the ledger refused it.
fn (mut s Session) step() !int {
	s.now += u64(s.random(40))
	choice := s.random(10)
	if choice < 3 {
		s.edit()!
		return 0
	}
	if choice == 3 {
		s.undo_or_redo()!
		return 1
	}
	if choice == 4 {
		s.poll()!
		return 2
	}
	if choice == 5 {
		if s.phase != .dirty && s.phase != .retry_wait && s.phase != .failed {
			assert refusal(mut s.l, .begin_manual_save, s.now) == cannot_start
			return -1
		}
		save := s.l.begin_manual_save(s.now)!
		assert save.reason == .manual_flush
		s.started(save)
		return 3
	}
	if choice == 6 || choice == 7 {
		if s.phase != .saving {
			assert refusal(mut s.l, .complete_save, s.now) == wrong_attempt
			assert refusal(mut s.l, .fail_save, s.now) == wrong_attempt
			return -1
		}
		if choice == 6 {
			s.answer()!
			return 4
		}
		s.fail()!
		return 5
	}
	if choice == 8 {
		if s.random(3) == 0 {
			text := s.new_text()
			s.remote << text
		}
		if s.phase == .saving {
			assert refusal(mut s.l, .note_external_version, s.now) == still_saving
			return -1
		}
		s.look_at_remote()!
		return 6
	}
	if s.phase != .conflict {
		assert refusal(mut s.l, .resolve_conflict, s.now) == no_conflict
		return -1
	}
	s.resolve()!
	return 7
}

fn (s &Session) check() ! {
	st := s.l.status()
	assert st.phase == s.phase
	assert st.local_revision == u64(s.local)
	assert st.saved_revision == u64(s.saved)
	assert st.remote_version == u64(s.known)
	assert st.consecutive_failures == s.failures
	assert s.text == s.texts[s.local]
	assert st.can_close == (s.phase == .clean)
	assert st.dirty == (s.phase == .conflict || s.local != s.saved)
	if !st.dirty {
		// What counts as saved is what the remote has.
		assert s.text == s.remote[s.known]
	}
	assert st.in_flight == (s.phase == .saving)
	active := if s.phase == .saving { s.save.attempt_id } else { u64(0) }
	assert st.active_attempt_id == active
	assert st.has_conflict == (s.phase == .conflict)
	if st.has_conflict {
		assert st.conflict.local_revision == u64(s.local)
		assert st.conflict.remote_version == u64(s.known)
	} else {
		assert st.conflict == ConflictInfo{}
	}
	assert s.l.local_revision <= s.l.max_issued_revision
	assert s.l.saved_revision <= s.l.max_issued_revision
	assert s.l.max_issued_revision == u64(s.texts.len - 1)
	due_ms, reason := s.due()
	if reason == .none {
		check_not_due(s.l)!
	} else {
		check_due(s.l, due_ms, reason)!
	}
}

fn test_random_sessions_with_a_remote() {
	configs := [
		quick,
		AutosaveConfig{ ...quick, idle_delay_ms: 30, max_wait_ms: 50 },
		AutosaveConfig{ ...quick, idle_delay_ms: 0, max_wait_ms: 0 },
		AutosaveConfig{ ...quick, idle_delay_ms: 60, max_wait_ms: 60, max_retries: 1 },
		AutosaveConfig{ ...quick, base_backoff_ms: 7, max_backoff_ms: 50, max_retries: 5 },
		AutosaveConfig{ ...quick, base_backoff_ms: 0, max_backoff_ms: 0, max_retries: 0 },
	]
	mut totals := []int{len: 8}
	for cfg in configs {
		for seed in 1 .. 41 {
			mut s := Session{
				cfg:    cfg
				l:      new_autosave(cfg, 0, 0)!
				seed:   u64(seed)
				texts:  [0]
				remote: [0]
			}
			for _ in 0 .. 200 {
				kind := s.step()!
				if kind >= 0 {
					totals[kind]++
				}
				s.check()!
			}
		}
	}
	// Every kind of step was carried out often enough to matter.
	for total in totals {
		assert total > 500
	}
}
