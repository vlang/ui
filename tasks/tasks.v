// Module tasks provides a deterministic, copy-on-write async task scope and one-shot
// cancellation token ledger for rejecting stale results across re-queries, view revisions,
// and surface disposal, with zero imports and zero global mutable state.
module tasks

pub const max_pending = 1024

// TaskToken identifies one started task generation within a named Scope and revision.
pub struct TaskToken {
pub:
	scope_id string
	key      string
	serial   u64
	revision u64
}

// Scope tracks latest in-flight task tokens per key across monotonic revisions and disposal.
// Scope has no internal locking or global state: callers must serialize access (for example on
// the UI thread) and assign a distinct scope_id to each recreated surface instance because
// new_scope starts deterministically at revision 0 and serial 0.
// Zero-value Scope{} fails closed on lifecycle operations; construct with new_scope.
pub struct Scope {
	id string
mut:
	rev      u64
	serial   u64
	disposed bool
	pending  map[string]u64
}

// new_scope creates a validated Scope identified by scope_id starting at revision 0 and serial 0.
// Callers reopening a disposed surface should pass a distinct scope_id per instance (such as
// 'search-panel#2') so tokens from an earlier disposed instance cannot match the new scope.
pub fn new_scope(scope_id string) !Scope {
	validate_ident(scope_id)!
	return Scope{
		id: scope_id
	}
}

// scope_id returns the scope identifier (empty for an uninitialized zero value).
pub fn (s &Scope) scope_id() string {
	return s.id
}

// revision returns the scope's current monotonic revision number.
pub fn (s &Scope) revision() u64 {
	return s.rev
}

// is_disposed reports whether dispose has permanently closed the scope.
pub fn (s &Scope) is_disposed() bool {
	return s.disposed
}

// pending_count returns the number of currently active task keys in the scope.
pub fn (s &Scope) pending_count() int {
	return s.pending.len
}

// pending_keys returns the sorted list of currently active task keys.
pub fn (s &Scope) pending_keys() []string {
	mut keys := []string{cap: s.pending.len}
	for k, _ in s.pending {
		keys << k
	}
	keys.sort()
	return keys
}

// begin starts a new task generation for key, superseding any earlier pending token for key.
pub fn (mut s Scope) begin(key string) !TaskToken {
	s.check_init()!
	if s.disposed {
		return error('tasks: scope is disposed')
	}
	validate_ident(key)!
	if key !in s.pending && s.pending.len >= max_pending {
		return error('tasks: scope exceeds ${max_pending} pending task keys')
	}
	if s.serial == max_u64 {
		return error('tasks: task serial counter exhausted')
	}
	next_serial := s.serial + 1
	mut next_pending := s.pending.clone()
	next_pending[key] = next_serial
	s = Scope{
		id:       s.id
		rev:      s.rev
		serial:   next_serial
		disposed: false
		pending:  next_pending
	}
	return TaskToken{
		scope_id: s.id
		key:      key
		serial:   next_serial
		revision: s.rev
	}
}

// is_current reports whether token is still the latest active generation for its key in this scope.
pub fn (s &Scope) is_current(token TaskToken) !bool {
	s.check_init()!
	if s.disposed || token.serial == 0 || token.scope_id != s.id || token.revision != s.rev {
		return false
	}
	return (s.pending[token.key] or { u64(0) }) == token.serial
}

// claim validates and consumes token in one step on a caller-serialized Scope so a matching
// completion commits at most once.
pub fn (mut s Scope) claim(token TaskToken) !bool {
	if !s.is_current(token)! {
		return false
	}
	mut next_pending := s.pending.clone()
	next_pending.delete(token.key)
	s = Scope{
		id:       s.id
		rev:      s.rev
		serial:   s.serial
		disposed: false
		pending:  next_pending
	}
	return true
}

// cancel removes a pending task key so its in-flight token can no longer commit.
pub fn (mut s Scope) cancel(key string) !bool {
	s.check_init()!
	validate_ident(key)!
	if s.disposed || key !in s.pending {
		return false
	}
	mut next_pending := s.pending.clone()
	next_pending.delete(key)
	s = Scope{
		id:       s.id
		rev:      s.rev
		serial:   s.serial
		disposed: false
		pending:  next_pending
	}
	return true
}

// cancel_all clears all pending task keys and returns how many were cancelled.
pub fn (mut s Scope) cancel_all() !int {
	s.check_init()!
	dropped := s.pending.len
	if dropped == 0 {
		return 0
	}
	s = Scope{
		id:       s.id
		rev:      s.rev
		serial:   s.serial
		disposed: s.disposed
		pending:  map[string]u64{}
	}
	return dropped
}

// advance_revision increments the scope revision and invalidates all pending tokens.
pub fn (mut s Scope) advance_revision() !u64 {
	s.check_init()!
	if s.disposed {
		return error('tasks: scope is disposed')
	}
	if s.rev == max_u64 {
		return error('tasks: revision counter exhausted')
	}
	next_rev := s.rev + 1
	s = Scope{
		id:       s.id
		rev:      next_rev
		serial:   s.serial
		disposed: false
		pending:  map[string]u64{}
	}
	return next_rev
}

// dispose permanently closes the scope, clears all pending tasks, and returns how many were dropped.
pub fn (mut s Scope) dispose() !int {
	s.check_init()!
	dropped := s.pending.len
	if s.disposed && dropped == 0 {
		return 0
	}
	s = Scope{
		id:       s.id
		rev:      s.rev
		serial:   s.serial
		disposed: true
		pending:  map[string]u64{}
	}
	return dropped
}

fn (s &Scope) check_init() ! {
	if s.id == '' {
		return error('tasks: scope must be created with new_scope')
	}
}

fn validate_ident(s string) ! {
	if s == '' || s.len > 256 || !utf8_no_ws_ctrl(s) {
		return error('tasks: identifier must be 1..256 valid UTF-8 bytes without whitespace or controls')
	}
}

fn utf8_no_ws_ctrl(s string) bool {
	mut i := 0
	for i < s.len {
		c := s[i]
		if c <= 0x20 || c == 0x7f { return false }
		if c == 0xc2 && i + 1 < s.len && s[i + 1] >= 0x80 && s[i + 1] <= 0x9f { return false }
		n := if c < 0x80 { 0 } else { utf8_char_len(c) - 1 }
		b := if n > 0 && i + 1 < s.len { s[i + 1] } else { u8(0x80) }
		if (c >= 0x80 && c < 0xc2) || c > 0xf4 || i + n >= s.len || (c == 0xe0 && b < 0xa0)
			|| (c == 0xed && b > 0x9f) || (c == 0xf0 && b < 0x90) || (c == 0xf4 && b > 0x8f)
			|| (n > 0 && s[i + 1..i + n + 1].bytes().any(it & 0xc0 != 0x80)) {
			return false
		}
		if (n == 1 && c == 0xc2 && b == 0xa0) || (n == 2 && is_unicode_ws3(c, b, s[i + 2])) {
			return false
		}
		i += n + 1
	}
	return true
}

fn is_unicode_ws3(c u8, b u8, b2 u8) bool {
	return (c == 0xe1 && b == 0x9a && b2 == 0x80) || (c == 0xe2 && b == 0x81 && b2 == 0x9f)
		|| (c == 0xe3 && b == 0x80 && b2 == 0x80)
		|| (c == 0xe2 && b == 0x80 && ((b2 >= 0x80 && b2 <= 0x8a) || b2 in [u8(0xa8), 0xa9, 0xaf]))
}
