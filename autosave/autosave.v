// Module autosave decides when a document is saved and whether it can close. The caller passes in
// every timestamp, does the saving and reports the result, so a test can replay any schedule.
module autosave

pub const max_retry_limit = 30 // The largest AutosaveConfig.max_retries.

// SavePhase is what the ledger is waiting for.
pub enum SavePhase {
	clean      // Nothing: the document is saved.
	dirty      // A pause in the changes, or max_wait_ms.
	saving     // The result of the save in flight.
	retry_wait // The end of the delay after a failed save.
	conflict   // resolve_conflict: the remote has a version this document is not based on.
	failed     // A change or begin_manual_save: there are no automatic retries left.
}

// SaveReason is why a save is due or was started.
pub enum SaveReason {
	none
	idle_debounce
	max_wait
	retry_due
	manual_flush
}

// ConflictResolution is what the application did with the two texts of a conflict.
pub enum ConflictResolution {
	keep_local    // Kept the local text, which is to replace the remote one.
	accept_remote // Replaced the local text with the remote one.
	mark_merged   // Replaced the local text with a merge of both.
}

// AutosaveConfig describes an AutosaveLedger. new_autosave checks it.
pub struct AutosaveConfig {
pub:
	idle_delay_ms   u64 = 1000  // How long changes have to pause before a save.
	max_wait_ms     u64 = 10000 // The longest that changes put off a save, or 0 for no limit.
	base_backoff_ms u64 = 1000  // The delay before the first retry. It doubles with each failure.
	max_backoff_ms  u64 = 30000 // The longest delay before a retry.
	max_retries     int = 3     // Automatic retries after a failure, up to max_retry_limit.
}

// SaveAttempt is one save for the application to carry out.
pub struct SaveAttempt {
pub:
	attempt_id    u64 // From 1. 0 means that poll_save had nothing to start.
	revision      u64 // The local revision to write.
	base_version  u64 // The remote version this save may replace.
	started_at_ms u64
	reason        SaveReason
}

// ConflictInfo describes an open conflict.
pub struct ConflictInfo {
pub:
	local_revision   u64
	expected_version u64 // The remote version the local text is based on.
	remote_version   u64 // The version the remote has instead.
}

// SaveStatus is a snapshot for a status line, a close prompt and the next timer.
pub struct SaveStatus {
pub:
	phase                SavePhase
	local_revision       u64
	saved_revision       u64
	remote_version       u64
	dirty                bool // There are unsaved changes or a conflict.
	can_close            bool // The phase is clean and the ledger is initialized.
	in_flight            bool
	active_attempt_id    u64 // 0 without a save in flight.
	consecutive_failures int // Stops at max_retry_limit + 1.
	has_due_time         bool
	next_due_ms          u64 // 0 without a due time.
	has_conflict         bool
	conflict             ConflictInfo // All zero without a conflict.
}

// AutosaveLedger tracks one document. Construct it with new_autosave: AutosaveLedger{} fails
// closed, and so does one decoded from JSON, which skips every field.
pub struct AutosaveLedger {
	initialized bool           @[skip]
	config      AutosaveConfig @[skip]
mut:
	phase                SavePhase   @[skip]
	last_now_ms          u64         @[skip]
	local_revision       u64         @[skip]
	saved_revision       u64         @[skip]
	max_issued_revision  u64         @[skip]
	remote_version       u64         @[skip]
	expected_version     u64         @[skip]
	remote_replaced      bool        @[skip] // The remote no longer has the text of saved_revision.
	has_dirty_origin     bool        @[skip] // There was a change since the last save started or the document was last clean.
	first_dirty_ms       u64         @[skip] // The first such change.
	last_edit_ms         u64         @[skip]
	active               SaveAttempt @[skip] // The last save that started, also after its result.
	next_retry_ms        u64         @[skip]
	consecutive_failures int         @[skip]
}

// new_autosave checks cfg and returns a clean ledger at revision 0.
pub fn new_autosave(cfg AutosaveConfig, initial_version u64, start_ms u64) !AutosaveLedger {
	if cfg.max_retries < 0 || cfg.max_retries > max_retry_limit {
		return error('autosave: max_retries must be between 0 and ${max_retry_limit}')
	}
	if cfg.max_wait_ms > 0 && cfg.max_wait_ms < cfg.idle_delay_ms {
		return error('autosave: max_wait_ms must be 0 or at least idle_delay_ms')
	}
	if cfg.max_retries > 0 && (cfg.base_backoff_ms == 0 || cfg.max_backoff_ms < cfg.base_backoff_ms) {
		return error('autosave: retries need 1 <= base_backoff_ms <= max_backoff_ms')
	}
	return AutosaveLedger{
		initialized:    true
		config:         cfg
		remote_version: initial_version
		last_now_ms:    start_ms
	}
}

// record_edit reports a change of the text and returns its new revision.
pub fn (mut l AutosaveLedger) record_edit(now_ms u64) !u64 {
	l.check_time(now_ms)!
	l.move_to(l.next_revision()!, now_ms)
	return l.local_revision
}

// restore_revision reports an undo or redo to an issued revision. The current one is not a change.
// saved_revision is clean. Between keep_local or mark_merged and a written save it is renumbered.
pub fn (mut l AutosaveLedger) restore_revision(revision u64, now_ms u64) !SaveStatus {
	l.check_time(now_ms)!
	if revision > l.max_issued_revision {
		return error('autosave: revision was never issued')
	}
	if revision != l.local_revision {
		unsaved := revision == l.saved_revision && l.remote_replaced && l.phase != .conflict
		target := if unsaved { l.next_revision()! } else { revision }
		l.move_to(target, now_ms)
	}
	l.last_now_ms = now_ms
	return l.status()
}

// due_reason returns why a save is due at now_ms, or .none. It changes nothing.
pub fn (l &AutosaveLedger) due_reason(now_ms u64) !SaveReason {
	l.check_time(now_ms)!
	due_ms, reason := l.schedule()
	return if now_ms >= due_ms { reason } else { SaveReason.none }
}

// poll_save starts a save if one is due and returns SaveAttempt{}, with reason .none, if not.
pub fn (mut l AutosaveLedger) poll_save(now_ms u64) !SaveAttempt {
	reason := l.due_reason(now_ms)!
	if reason == .none {
		l.last_now_ms = now_ms
		return SaveAttempt{}
	}
	return l.start_save(reason, now_ms)!
}

// begin_manual_save saves unsaved changes at once, also while a retry waits or after the last one.
pub fn (mut l AutosaveLedger) begin_manual_save(now_ms u64) !SaveAttempt {
	l.check_time(now_ms)!
	if l.phase != .dirty && l.phase != .retry_wait && l.phase != .failed {
		return error('autosave: nothing to save, a save in flight or an open conflict')
	}
	return l.start_save(.manual_flush, now_ms)!
}

// complete_save reports that the save in flight was written as new_remote_version.
pub fn (mut l AutosaveLedger) complete_save(attempt_id u64, new_remote_version u64, now_ms u64) !SaveStatus {
	l.check_attempt(attempt_id, now_ms)!
	l.saved_revision = l.active.revision
	l.remote_version = new_remote_version
	l.remote_replaced = false
	l.last_now_ms = now_ms
	l.phase = .dirty // Changes made during the save, undos included, keep their times.
	if l.local_revision == l.saved_revision {
		l.move_to(l.local_revision, now_ms)
	}
	return l.status()
}

// fail_save reports that the save in flight wrote nothing, and whether a retry could help.
pub fn (mut l AutosaveLedger) fail_save(attempt_id u64, retryable bool, now_ms u64) !SaveStatus {
	l.check_attempt(attempt_id, now_ms)!
	l.last_now_ms = now_ms
	if l.local_revision == l.saved_revision {
		l.phase = .clean
		l.has_dirty_origin = false
	} else if retryable && l.consecutive_failures < l.config.max_retries {
		l.phase = .retry_wait
		delay := retry_delay(l.config.base_backoff_ms, l.config.max_backoff_ms, l.consecutive_failures)
		l.next_retry_ms = add_capped(now_ms, delay)
	} else {
		l.phase = .failed
	}
	if l.phase != .clean && l.consecutive_failures <= max_retry_limit {
		l.consecutive_failures++
	}
	return l.status()
}

// report_conflict reports that the remote refused the save in flight because it has remote_version.
pub fn (mut l AutosaveLedger) report_conflict(attempt_id u64, remote_version u64, now_ms u64) !SaveStatus {
	l.check_attempt(attempt_id, now_ms)!
	if remote_version == l.active.base_version {
		return error('autosave: remote_version is the base_version of the save')
	}
	l.phase = .dirty
	return l.note_external_version(remote_version, now_ms)!
}

// note_external_version reports the remote version seen outside of a save. A new one opens a
// conflict or, on a clean document, takes a new, clean revision for the text installed with it.
pub fn (mut l AutosaveLedger) note_external_version(remote_version u64, now_ms u64) !SaveStatus {
	l.check_time(now_ms)!
	if l.phase == .saving {
		return error('autosave: wait for the save in flight')
	}
	if l.phase == .clean && remote_version != l.remote_version {
		l.saved_revision = l.next_revision()!
		l.local_revision = l.saved_revision
	} else if remote_version != l.remote_version {
		if l.phase != .conflict {
			l.expected_version = l.remote_version
		}
		l.phase = .conflict
		l.has_dirty_origin = false
		l.consecutive_failures = 0
	}
	l.remote_version = remote_version
	l.last_now_ms = now_ms
	return l.status()
}

// resolve_conflict closes the conflict: accept_remote at a new, clean revision, the others dirty.
pub fn (mut l AutosaveLedger) resolve_conflict(resolution ConflictResolution, now_ms u64) !SaveStatus {
	l.check_time(now_ms)!
	if l.phase != .conflict {
		return error('autosave: there is no conflict')
	}
	if resolution !in [.keep_local, .accept_remote, .mark_merged] {
		return error('autosave: unknown conflict resolution')
	}
	// Another text needs a new number, and so does a kept one that would count as saved.
	renumber := resolution != .keep_local || l.local_revision == l.saved_revision
	revision := if renumber { l.next_revision()! } else { l.local_revision }
	if resolution == .accept_remote {
		l.saved_revision = revision
	}
	l.remote_replaced = revision != l.saved_revision
	l.phase = .dirty
	l.move_to(revision, now_ms)
	return l.status()
}

// is_initialized reports whether the ledger came from new_autosave.
pub fn (l &AutosaveLedger) is_initialized() bool {
	return l.initialized
}

// next_due_ms returns when to call poll_save next, also if that has passed, or none without a schedule.
pub fn (l &AutosaveLedger) next_due_ms() ?u64 {
	due_ms, reason := l.schedule()
	if reason == .none {
		return none
	}
	return due_ms
}

// status returns a snapshot, or SaveStatus{} for an uninitialized ledger.
pub fn (l &AutosaveLedger) status() SaveStatus {
	due_ms, reason := l.schedule()
	conflict := ConflictInfo{l.local_revision, l.expected_version, l.remote_version}
	return SaveStatus{
		phase:                l.phase
		local_revision:       l.local_revision
		saved_revision:       l.saved_revision
		remote_version:       l.remote_version
		dirty:                l.local_revision != l.saved_revision || l.phase == .conflict
		can_close:            l.initialized && l.phase == .clean
		in_flight:            l.phase == .saving
		active_attempt_id:    if l.phase == .saving { l.active.attempt_id } else { u64(0) }
		consecutive_failures: l.consecutive_failures
		has_due_time:         reason != .none
		next_due_ms:          due_ms
		has_conflict:         l.phase == .conflict
		conflict:             if l.phase == .conflict { conflict } else { ConflictInfo{} }
	}
}

fn (l &AutosaveLedger) check_time(now_ms u64) ! {
	if !l.initialized {
		return error('autosave: construct the ledger with new_autosave')
	}
	if now_ms < l.last_now_ms {
		return error('autosave: now_ms must not go back')
	}
}

fn (l &AutosaveLedger) check_attempt(attempt_id u64, now_ms u64) ! {
	l.check_time(now_ms)!
	if l.phase != .saving || attempt_id != l.active.attempt_id {
		return error('autosave: attempt_id is not the save in flight')
	}
}

fn (mut l AutosaveLedger) next_revision() !u64 {
	if l.max_issued_revision == max_u64 {
		return error('autosave: revisions are used up')
	}
	l.max_issued_revision++
	return l.max_issued_revision
}

fn (l &AutosaveLedger) schedule() (u64, SaveReason) {
	if l.phase == .retry_wait {
		return l.next_retry_ms, SaveReason.retry_due
	}
	if l.phase != .dirty {
		return u64(0), SaveReason.none
	}
	idle_due := add_capped(l.last_edit_ms, l.config.idle_delay_ms)
	max_due := add_capped(l.first_dirty_ms, l.config.max_wait_ms)
	if l.config.max_wait_ms > 0 && max_due < idle_due {
		return max_due, SaveReason.max_wait
	}
	return idle_due, SaveReason.idle_debounce
}

fn (mut l AutosaveLedger) start_save(reason SaveReason, now_ms u64) !SaveAttempt {
	if l.active.attempt_id == max_u64 {
		return error('autosave: attempt ids are used up')
	}
	l.active = SaveAttempt{l.active.attempt_id + 1, l.local_revision, l.remote_version, now_ms, reason}
	l.phase = .saving
	l.has_dirty_origin = false
	l.last_now_ms = now_ms
	return l.active
}

// move_to makes revision the current text. A conflict stays open and a save in flight goes on.
fn (mut l AutosaveLedger) move_to(revision u64, now_ms u64) {
	l.local_revision = revision
	l.last_now_ms = now_ms
	if l.phase == .conflict {
		return
	}
	if l.phase != .saving {
		l.phase = if revision == l.saved_revision { SavePhase.clean } else { SavePhase.dirty }
	}
	l.first_dirty_ms = if l.has_dirty_origin { l.first_dirty_ms } else { now_ms }
	l.has_dirty_origin = l.phase != .clean
	l.last_edit_ms = now_ms
	l.consecutive_failures = 0
}

fn retry_delay(base_ms u64, longest_ms u64, doublings int) u64 {
	// Shifting the maximum down, not the delay up, keeps the comparison from overflowing.
	return if base_ms > longest_ms >> doublings { longest_ms } else { base_ms << doublings }
}

fn add_capped(time_ms u64, span_ms u64) u64 {
	return if time_ms > max_u64 - span_ms { max_u64 } else { time_ms + span_ms }
}
