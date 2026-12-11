// Module history provides a generic, snapshot-based transactional undo/redo
// timeline with labeled steps, edit coalescing, nested groups, savepoint
// tracking, and bounded history depth.
module history

// default_max_depth is the default maximum number of undo steps retained.
pub const default_max_depth = 256

// Config configures a Timeline's retention bounds.
pub struct Config {
pub:
	max_depth int = default_max_depth
}

struct Entry[T] {
	label string
	state T
	gen   u64
}

struct GroupFrame[T] {
	label      string
	base_state T
	base_gen   u64
	dirty      bool
}

// Timeline[T] manages undo/redo snapshots of value state T.
pub struct Timeline[T] {
mut:
	entries    []Entry[T]
	cursor     int
	max_depth  int
	saved_gen  u64
	next_gen   u64
	active_key string
	groups     []GroupFrame[T]
	live_state T
	live_gen   u64
}

// new_timeline creates a clean Timeline[T] starting at initial with default_max_depth.
pub fn new_timeline[T](initial T) Timeline[T] {
	return Timeline[T]{
		entries:   [
			Entry[T]{
				state: initial
				gen:   1
			},
		]
		cursor:    0
		max_depth: default_max_depth
		saved_gen: 1
		next_gen:  2
	}
}

// new_timeline_with_config validates cfg and creates a clean Timeline[T] at initial.
pub fn new_timeline_with_config[T](initial T, cfg Config) !Timeline[T] {
	if cfg.max_depth <= 0 {
		return error('history: max_depth must be > 0')
	}
	return Timeline[T]{
		entries:   [
			Entry[T]{
				state: initial
				gen:   1
			},
		]
		cursor:    0
		max_depth: cfg.max_depth
		saved_gen: 1
		next_gen:  2
	}
}

fn (t &Timeline[T]) require_init() ! {
	if t.entries.len == 0 {
		return error('history: timeline must be created with new_timeline')
	}
}

fn (mut t Timeline[T]) alloc_gen() u64 {
	g := t.next_gen
	t.next_gen++
	return g
}

// copy_entries_with allocates a fresh exact-size slice holding src[start..end]
// followed by last so value copies of Timeline[T] never alias mutations and
// evicted or truncated snapshots are released promptly.
fn copy_entries_with[T](src []Entry[T], start int, end int, last Entry[T]) []Entry[T] {
	mut out := []Entry[T]{cap: (end - start) + 1}
	for i in start .. end {
		out << src[i]
	}
	out << last
	return out
}

// copy_groups allocates an exact-size copy of src[..count] (or an empty slice when
// count == 0) so closed group frames release their backing storage immediately.
fn copy_groups[T](src []GroupFrame[T], count int, mark_top_dirty bool) []GroupFrame[T] {
	if count <= 0 {
		return []GroupFrame[T]{}
	}
	mut out := []GroupFrame[T]{cap: count}
	for i in 0 .. count - 1 {
		out << src[i]
	}
	top := src[count - 1]
	out << GroupFrame[T]{
		...top
		dirty: top.dirty || mark_top_dirty
	}
	return out
}

fn (mut t Timeline[T]) append_entry(label string, key string, state T, gen u64) {
	keep := t.cursor + 1
	start := if keep > t.max_depth { keep - t.max_depth } else { 0 }
	t.entries = copy_entries_with(t.entries, start, keep, Entry[T]{
		label: label
		state: state
		gen:   gen
	})
	t.cursor = t.entries.len - 1
	t.active_key = key
}

// push records a new labeled snapshot and discards any redo history ahead of the cursor.
// Inside an open group transaction, it updates the live state without adding a separate step.
pub fn (mut t Timeline[T]) push(label string, state T) ! {
	t.require_init()!
	gen := t.alloc_gen()
	if t.groups.len > 0 {
		t.live_state = state
		t.live_gen = gen
		if !t.groups[t.groups.len - 1].dirty {
			t.groups = copy_groups(t.groups, t.groups.len, true)
		}
		return
	}
	t.append_entry(label, '', state, gen)
}

// push_coalesced merges into the current tip entry when key is non-empty and matches
// the active coalescing key (not sealed by push, undo, redo, mark_saved, seal_coalesce,
// or a group boundary). Otherwise it records a new entry tagged with key.
pub fn (mut t Timeline[T]) push_coalesced(label string, key string, state T) ! {
	t.require_init()!
	if key == '' || t.groups.len > 0 {
		t.push(label, state)!
		return
	}
	gen := t.alloc_gen()
	if t.cursor > 0 && t.active_key == key {
		t.entries = copy_entries_with(t.entries, 0, t.cursor, Entry[T]{
			label: label
			state: state
			gen:   gen
		})
		return
	}
	t.append_entry(label, key, state, gen)
}

// seal_coalesce prevents subsequent push_coalesced calls from merging into the current tip.
pub fn (mut t Timeline[T]) seal_coalesce() {
	t.active_key = ''
}

// undo steps back one entry, seals coalescing, and returns the restored state.
pub fn (mut t Timeline[T]) undo() !T {
	t.require_init()!
	if t.groups.len > 0 {
		return error('history: cannot undo while a group transaction is open')
	}
	if t.cursor == 0 {
		return error('history: nothing to undo')
	}
	t.cursor--
	t.active_key = ''
	return t.entries[t.cursor].state
}

// redo steps forward one entry and returns the re-applied state.
pub fn (mut t Timeline[T]) redo() !T {
	t.require_init()!
	if t.groups.len > 0 {
		return error('history: cannot redo while a group transaction is open')
	}
	if t.cursor >= t.entries.len - 1 {
		return error('history: nothing to redo')
	}
	t.cursor++
	return t.entries[t.cursor].state
}

// begin_group starts a (possibly nested) batch transaction and seals coalescing on
// the preceding tip. Pushes inside fold into one labeled step on outermost commit.
pub fn (mut t Timeline[T]) begin_group(label string) ! {
	t.require_init()!
	t.active_key = ''
	if t.groups.len == 0 {
		t.live_state = t.entries[t.cursor].state
		t.live_gen = t.entries[t.cursor].gen
	}
	mut next_groups := []GroupFrame[T]{cap: t.groups.len + 1}
	for frame in t.groups {
		next_groups << frame
	}
	next_groups << GroupFrame[T]{
		label:      label
		base_state: t.live_state
		base_gen:   t.live_gen
		dirty:      false
	}
	t.groups = next_groups
}

// commit_group closes the innermost open group. Committing a dirty outermost group
// appends one atomic entry; an empty group preserves redo history and is_dirty().
pub fn (mut t Timeline[T]) commit_group() ! {
	t.require_init()!
	if t.groups.len == 0 {
		return error('history: no open group to commit')
	}
	frame := t.groups[t.groups.len - 1]
	t.groups = copy_groups(t.groups, t.groups.len - 1, frame.dirty)
	if t.groups.len > 0 {
		return
	}
	if frame.dirty {
		t.append_entry(frame.label, '', t.live_state, t.live_gen)
	}
	t.live_state = T{}
	t.live_gen = 0
}

// rollback_group discards changes made since the matching begin_group call.
pub fn (mut t Timeline[T]) rollback_group() ! {
	t.require_init()!
	if t.groups.len == 0 {
		return error('history: no open group to rollback')
	}
	frame := t.groups[t.groups.len - 1]
	t.groups = copy_groups(t.groups, t.groups.len - 1, false)
	if t.groups.len == 0 {
		t.live_state = T{}
		t.live_gen = 0
		return
	}
	t.live_state = frame.base_state
	t.live_gen = frame.base_gen
}

// mark_saved records the current state as the clean savepoint and seals coalescing.
pub fn (mut t Timeline[T]) mark_saved() ! {
	t.require_init()!
	if t.groups.len > 0 {
		return error('history: cannot mark_saved while a group transaction is open')
	}
	t.saved_gen = t.entries[t.cursor].gen
	t.active_key = ''
}

// reset clears all undo/redo history and sets initial as a clean baseline while
// preserving max_depth.
pub fn (mut t Timeline[T]) reset(initial T) ! {
	t.require_init()!
	if t.groups.len > 0 {
		return error('history: cannot reset while a group transaction is open')
	}
	gen := t.alloc_gen()
	t.entries = [
		Entry[T]{
			state: initial
			gen:   gen
		},
	]
	t.cursor = 0
	t.saved_gen = gen
	t.active_key = ''
}

// current returns the active state (including uncommitted changes inside a group).
pub fn (t &Timeline[T]) current() T {
	if t.entries.len == 0 {
		return T{}
	}
	if t.groups.len > 0 {
		return t.live_state
	}
	return t.entries[t.cursor].state
}

// can_undo reports whether undo() can succeed right now (false during an open group).
pub fn (t &Timeline[T]) can_undo() bool {
	return t.entries.len > 0 && t.groups.len == 0 && t.cursor > 0
}

// can_redo reports whether redo() can succeed right now (false during an open group).
pub fn (t &Timeline[T]) can_redo() bool {
	return t.entries.len > 0 && t.groups.len == 0 && t.cursor < t.entries.len - 1
}

// undo_count returns the number of committed undo steps behind the cursor.
pub fn (t &Timeline[T]) undo_count() int {
	return if t.entries.len == 0 { 0 } else { t.cursor }
}

// redo_count returns the number of committed redo steps ahead of the cursor.
pub fn (t &Timeline[T]) redo_count() int {
	return if t.entries.len == 0 { 0 } else { t.entries.len - 1 - t.cursor }
}

// undo_label returns the label of the step undo() would revert, or none if can_undo() is false.
pub fn (t &Timeline[T]) undo_label() ?string {
	if !t.can_undo() {
		return none
	}
	return t.entries[t.cursor].label
}

// redo_label returns the label of the step redo() would re-apply, or none if can_redo() is false.
pub fn (t &Timeline[T]) redo_label() ?string {
	if !t.can_redo() {
		return none
	}
	return t.entries[t.cursor + 1].label
}

// is_dirty reports whether the active state differs from the last saved generation.
pub fn (t &Timeline[T]) is_dirty() bool {
	if t.entries.len == 0 {
		return false
	}
	return t.generation() != t.saved_gen
}

// in_group reports whether a batch transaction is currently open.
pub fn (t &Timeline[T]) in_group() bool {
	return t.groups.len > 0
}

// group_depth returns the nesting depth of currently open group transactions.
pub fn (t &Timeline[T]) group_depth() int {
	return t.groups.len
}

// generation returns the monotonic generation identifier of the active state (0 if uninitialized).
pub fn (t &Timeline[T]) generation() u64 {
	if t.entries.len == 0 {
		return 0
	}
	if t.groups.len > 0 {
		return t.live_gen
	}
	return t.entries[t.cursor].gen
}

// max_depth returns the configured maximum number of retained undo steps.
pub fn (t &Timeline[T]) max_depth() int {
	return t.max_depth
}
