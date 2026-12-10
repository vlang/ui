// Module optimistic keeps the state a server has confirmed apart from the mutations it has not
// answered yet, and computes the state to show from both. A mutation is staged, shown at once,
// and later acknowledged or rejected by id, in any order. It sends nothing, draws nothing and
// has no imports and no global state.
module optimistic

pub const max_pending = 256 // Pending mutations in one Ledger.

// Pending is a staged mutation that has been neither acknowledged nor rejected.
pub struct Pending[A] {
pub:
	id     u64 // At least 1, and never given to another mutation of the same Ledger.
	action A
}

// LedgerConfig sets how many mutations may be pending at once, from 1 to max_pending.
pub struct LedgerConfig {
pub:
	max_pending int = max_pending
}

// Ledger holds a confirmed state T and the pending actions A on top of it, oldest first.
// Construct it with new_ledger: Ledger[T, A]{} fails closed, and so does one decoded from JSON,
// which skips every field. Value copies have independent queues. Arrays, maps and references in
// T and A are stored as given, so treat them as immutable.
pub struct Ledger[T, A] {
	initialized bool @[skip]
	limit       int  @[skip]
mut:
	committed_state T @[skip]
	// Sorted by id, and replaced as a whole, since value copies share the array.
	entries []Pending[A] @[skip]
	next_id u64          @[skip]
}

// new_ledger creates a Ledger with initial as the confirmed state and nothing pending.
pub fn new_ledger[T, A](initial T, cfg LedgerConfig) !Ledger[T, A] {
	if cfg.max_pending < 1 || cfg.max_pending > max_pending {
		return error('optimistic: max_pending must be between 1 and ${max_pending}')
	}
	return Ledger[T, A]{
		initialized:     true
		limit:           cfg.max_pending
		committed_state: initial
		next_id:         1
	}
}

// pending_count returns the number of pending mutations.
pub fn (l &Ledger[T, A]) pending_count() int {
	return l.entries.len
}

// has_pending reports whether any mutation is pending.
pub fn (l &Ledger[T, A]) has_pending() bool {
	return l.entries.len > 0
}

// pending returns a new array of the pending mutations, oldest first.
pub fn (l &Ledger[T, A]) pending() []Pending[A] {
	return l.entries.clone()
}

// pending_ids returns the ids of the pending mutations, oldest first.
pub fn (l &Ledger[T, A]) pending_ids() []u64 {
	mut ids := []u64{cap: l.entries.len}
	for entry in l.entries {
		ids << entry.id
	}
	return ids
}

// is_pending reports whether id is pending. It is false for 0, which is never an id.
pub fn (l &Ledger[T, A]) is_pending(id u64) bool {
	for entry in l.entries {
		if entry.id == id {
			return true
		}
	}
	return false
}

// committed returns the confirmed state, without any pending mutation.
pub fn (l &Ledger[T, A]) committed() !T {
	l.require_init()!
	return l.committed_state
}

// state returns the state to show: the confirmed state with every pending action applied,
// oldest first. apply runs again on every call, so it must depend only on its arguments and
// return a new value instead of changing them.
pub fn (l &Ledger[T, A]) state(apply fn (T, A) T) !T {
	l.require_init()!
	// V refuses to copy a bare array or map outside unsafe. Nothing here writes through the copy.
	mut current := unsafe { l.committed_state }
	for entry in l.entries {
		current = apply(current, entry.action)
	}
	return current
}

// preview_without returns what state would return after reject(id), and changes nothing.
pub fn (l &Ledger[T, A]) preview_without(id u64, apply fn (T, A) T) !T {
	l.require_pending(id)!
	mut current := unsafe { l.committed_state }
	for entry in l.entries {
		if entry.id != id {
			current = apply(current, entry.action)
		}
	}
	return current
}

// stage adds action after the other pending ones and returns its id. It fails when the
// configured number of mutations is already pending.
pub fn (mut l Ledger[T, A]) stage(action A) !u64 {
	l.require_init()!
	if l.entries.len >= l.limit {
		return error('optimistic: too many pending mutations')
	}
	if l.next_id == max_u64 {
		return error('optimistic: no mutation ids are left')
	}
	id := l.next_id
	mut next := l.entries.clone()
	next << Pending[A]{
		id:     id
		action: action
	}
	l.entries = next
	l.next_id++
	return id
}

// ack makes confirmed the confirmed state and removes id. The other mutations stay pending,
// and state applies them on top of confirmed, so confirmed must not contain them yet.
pub fn (mut l Ledger[T, A]) ack(id u64, confirmed T) ! {
	l.require_pending(id)!
	l.entries = l.without(id, id)
	l.committed_state = unsafe { confirmed }
}

// ack_through makes confirmed the confirmed state, removes id and every older pending mutation,
// and returns how many it removed. Use it when confirmed contains all of them.
pub fn (mut l Ledger[T, A]) ack_through(id u64, confirmed T) !int {
	l.require_pending(id)!
	rest := l.without(1, id)
	removed := l.entries.len - rest.len
	l.entries = rest
	l.committed_state = unsafe { confirmed }
	return removed
}

// reject removes id, which takes its effect out of state. Everything else stays as it is.
pub fn (mut l Ledger[T, A]) reject(id u64) ! {
	l.require_pending(id)!
	l.entries = l.without(id, id)
}

// rebase makes server_state the confirmed state and keeps every mutation pending, for a state
// that arrives on its own, as from a push or a poll.
pub fn (mut l Ledger[T, A]) rebase(server_state T) ! {
	l.require_init()!
	l.committed_state = unsafe { server_state }
}

// clear_pending drops every pending mutation and returns how many there were. The confirmed
// state stays, and later mutations still get new ids.
pub fn (mut l Ledger[T, A]) clear_pending() !int {
	l.require_init()!
	dropped := l.entries.len
	l.entries = []Pending[A]{}
	return dropped
}

fn (l &Ledger[T, A]) require_init() ! {
	if !l.initialized {
		return error('optimistic: construct the ledger with new_ledger')
	}
}

fn (l &Ledger[T, A]) require_pending(id u64) ! {
	l.require_init()!
	if !l.is_pending(id) {
		return error('optimistic: id is not pending')
	}
}

// without returns a new array of the entries whose ids are not in first..last, last included.
fn (l &Ledger[T, A]) without(first u64, last u64) []Pending[A] {
	mut rest := []Pending[A]{cap: l.entries.len}
	for entry in l.entries {
		if entry.id < first || entry.id > last {
			rest << entry
		}
	}
	return rest
}
