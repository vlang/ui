// Module tasktree computes the progress of work that has stages, steps and substeps. The
// application reports what happens to the steps without children, and each level above gets a
// state, a weighted progress, times and counts. It has no imports, no global state and no floats,
// and it never reads a clock: every change takes the time as now_ms.
module tasktree

pub const basis_points_max = 10_000 // 100.00 percent.
pub const max_nodes = 256 // Steps in one TaskTree, on all levels together.
pub const max_depth = 16 // Levels, counting the top-level steps as level 1.
pub const max_weight = 1_000_000
pub const max_id_len = 128 // Bytes.

pub enum StepState {
	pending
	running
	succeeded
	failed
	canceled
	skipped
}

// StepSpec describes a new step. Its id is UTF-8 without white space or control characters.
pub struct StepSpec {
pub:
	id        string // 1 to max_id_len bytes.
	parent_id string // Empty for a top-level step.
	weight    int = 1 // From 1 to max_weight: its share of the parent's progress among its siblings.
}

// StateCounts counts steps by state.
pub struct StateCounts {
pub:
	pending   int
	running   int
	succeeded int
	failed    int
	canceled  int
	skipped   int
}

// NodeSummary describes one step. If it has children, everything from state on comes from them.
pub struct NodeSummary {
pub:
	id             string
	parent_id      string
	depth          int // 1 for a top-level step.
	weight         int
	is_leaf        bool // It has no children.
	state          StepState
	basis_points   int         // 0 to basis_points_max.
	indeterminate  bool        // It is running, and it or a step below it cannot tell how far it is.
	has_started    bool        // A skipped step counts as started and finished when it was skipped.
	started_at_ms  u64         // The earliest start among the children, or 0 before any.
	has_finished   bool        // Its state is succeeded, failed, canceled or skipped.
	finished_at_ms u64         // The latest finish among the children, or 0 unless has_finished.
	leaf_counts    StateCounts // The leaves below it, or the step itself if it is a leaf.
}

// TreeSummary describes the whole tree, as if the top-level steps had one parent.
pub struct TreeSummary {
pub:
	total_nodes   int
	state         StepState
	basis_points  int
	indeterminate bool
	leaf_counts   StateCounts
}

// NodeRec holds what was reported for a step. The state in step stays pending once it has children.
struct NodeRec {
	step     NodeSummary
	children []int
}

// TaskTree holds the steps and the time of the last change. Value copies are independent.
// Construct it with new_tree: TaskTree{} and a tree decoded from JSON fail closed.
pub struct TaskTree {
	initialized bool @[skip]
mut:
	// Value copies share arrays and maps, so a change replaces them. Parents precede children.
	recs        []NodeRec      @[skip]
	id_to_idx   map[string]int @[skip]
	last_now_ms u64            @[skip]
}

// new_tree creates a TaskTree without steps. No change may have a time before start_ms.
pub fn new_tree(start_ms u64) TaskTree {
	return TaskTree{ initialized: true, last_now_ms: start_ms }
}

// is_initialized reports whether the tree came from new_tree.
pub fn (t &TaskTree) is_initialized() bool { return t.initialized }

// len returns the number of steps on all levels.
pub fn (t &TaskTree) len() int { return t.recs.len }

// summary describes the whole tree. It is TreeSummary{} for a tree without steps.
pub fn (t &TaskTree) summary() TreeSummary {
	if t.recs.len == 0 { return TreeSummary{} }
	total := roll_up(NodeSummary{}, t.nodes().filter(it.depth == 1))
	return TreeSummary{
		total_nodes:   t.recs.len
		state:         total.state
		basis_points:  total.basis_points
		indeterminate: total.indeterminate
		leaf_counts:   total.leaf_counts
	}
}

// node describes one step.
pub fn (t &TaskTree) node(id string) !NodeSummary {
	i := t.find(id, t.last_now_ms)!
	return t.nodes()[i]
}

// nodes returns a new array that describes every step, in the order they were added.
pub fn (t &TaskTree) nodes() []NodeSummary {
	mut all := t.recs.map(it.step)
	// Going backward, all children of a step are complete before the step itself.
	for i := all.len - 1; i >= 0; i-- {
		step := all[i]
		if t.recs[i].children.len > 0 {
			parts := t.recs[i].children.map(all[it])
			all[i] = roll_up(step, parts)
		} else {
			all[i] = NodeSummary{ ...step, is_leaf: true, leaf_counts: count_one(step.state) }
		}
	}
	return all
}

// add_step adds a pending step. A leaf that has started or finished cannot become a parent.
pub fn (mut t TaskTree) add_step(spec StepSpec, now_ms u64) ! {
	t.check_time(now_ms)!
	if t.recs.len >= max_nodes { return error('tasktree: the tree already has ${max_nodes} steps') }
	check_id('id', spec.id)!
	if spec.id in t.id_to_idx { return error('tasktree: id is already in the tree') }
	check_range('weight', spec.weight, 1, max_weight)!
	mut parent, mut depth := -1, 1
	if spec.parent_id != '' {
		check_id('parent_id', spec.parent_id)!
		parent = t.id_to_idx[spec.parent_id] or { return error('tasktree: parent_id is not in the tree') }
		depth = t.recs[parent].step.depth + 1
		if depth > max_depth { return error('tasktree: more than ${max_depth} levels') }
		if t.recs[parent].step.state != .pending {
			return error('tasktree: the parent has started or finished as a leaf')
		}
	}
	t.recs = t.recs.clone()
	if parent >= 0 {
		mut children := t.recs[parent].children.clone()
		children << t.recs.len
		t.recs[parent] = NodeRec{ step: t.recs[parent].step, children: children }
	}
	step := NodeSummary{ id: spec.id, parent_id: spec.parent_id, depth: depth, weight: spec.weight }
	t.id_to_idx = t.id_to_idx.clone()
	t.id_to_idx[spec.id] = t.recs.len
	t.recs << NodeRec{ step: step }
	t.last_now_ms = now_ms
}

// start moves a pending leaf to running. With indeterminate it cannot tell how far it is.
pub fn (mut t TaskTree) start(id string, indeterminate bool, now_ms u64) ! {
	i, step := t.find_leaf(id, now_ms)!
	if step.state != .pending { return error('tasktree: a ${step.state} step cannot start') }
	running := NodeSummary{ ...step, state: .running, has_started: true, started_at_ms: now_ms }
	t.replace(i, NodeSummary{ ...running, indeterminate: indeterminate }, now_ms)
}

// set_progress sets how far a running leaf is, which may be less than before, and ends
// indeterminate. At basis_points_max the leaf still runs until succeed.
pub fn (mut t TaskTree) set_progress(id string, basis_points int, now_ms u64) ! {
	i, step := t.find_leaf(id, now_ms)!
	if step.state != .running { return error('tasktree: only a running step takes progress') }
	check_range('basis_points', basis_points, 0, basis_points_max)!
	t.replace(i, NodeSummary{ ...step, basis_points: basis_points, indeterminate: false }, now_ms)
}

// set_indeterminate marks a running leaf that cannot tell how far it is. It keeps its progress.
pub fn (mut t TaskTree) set_indeterminate(id string, now_ms u64) ! {
	i, step := t.find_leaf(id, now_ms)!
	if step.state != .running { return error('tasktree: only a running step can be indeterminate') }
	t.replace(i, NodeSummary{ ...step, indeterminate: true }, now_ms)
}

// succeed finishes a pending or running leaf with full progress.
pub fn (mut t TaskTree) succeed(id string, now_ms u64) ! { t.close(id, .succeeded, now_ms)! }

// fail finishes a pending or running leaf, which keeps its progress.
pub fn (mut t TaskTree) fail(id string, now_ms u64) ! { t.close(id, .failed, now_ms)! }

// skip finishes a pending leaf that is not needed. Its parent's progress leaves it out.
pub fn (mut t TaskTree) skip(id string, now_ms u64) ! { t.close(id, .skipped, now_ms)! }

// cancel_subtree cancels every pending or running leaf below a step, or the step itself if it is
// a leaf, and returns how many it canceled. They keep their progress.
pub fn (mut t TaskTree) cancel_subtree(id string, now_ms u64) !int {
	top := t.find(id, now_ms)!
	mut next := t.recs.clone()
	mut subtree, mut canceled := [top], 0
	for k := 0; k < subtree.len; k++ {
		rec := next[subtree[k]]
		subtree << rec.children
		if rec.children.len == 0 && rec.step.state in [.pending, .running] {
			next[subtree[k]] = NodeRec{ step: finish(rec.step, .canceled, now_ms) }
			canceled++
		}
	}
	t.recs = next
	t.last_now_ms = now_ms
	return canceled
}

fn (t &TaskTree) check_time(now_ms u64) ! {
	if !t.initialized { return error('tasktree: construct the tree with new_tree') }
	if now_ms < t.last_now_ms { return error('tasktree: now_ms is before the last change') }
}

fn (t &TaskTree) find(id string, now_ms u64) !int {
	t.check_time(now_ms)!
	check_id('id', id)!
	return t.id_to_idx[id] or { return error('tasktree: id is not in the tree') }
}

fn (t &TaskTree) find_leaf(id string, now_ms u64) !(int, NodeSummary) {
	i := t.find(id, now_ms)!
	if t.recs[i].children.len > 0 { return error('tasktree: a step with children follows them') }
	return i, t.recs[i].step
}

fn (mut t TaskTree) replace(i int, leaf NodeSummary, now_ms u64) {
	t.recs = t.recs.clone()
	t.recs[i] = NodeRec{ step: leaf }
	t.last_now_ms = now_ms
}

fn (mut t TaskTree) close(id string, state StepState, now_ms u64) ! {
	i, step := t.find_leaf(id, now_ms)!
	if step.state != .pending && (step.state != .running || state == .skipped) {
		return error('tasktree: a ${step.state} step cannot become ${state}')
	}
	t.replace(i, finish(step, state, now_ms), now_ms)
}

// finish returns leaf in a final state. A leaf that never ran starts and finishes at now_ms.
fn finish(leaf NodeSummary, state StepState, now_ms u64) NodeSummary {
	return NodeSummary{
		...leaf
		state:          state
		basis_points:   if state == .succeeded { basis_points_max } else { leaf.basis_points }
		indeterminate:  false
		has_started:    true
		started_at_ms:  if leaf.has_started { leaf.started_at_ms } else { now_ms }
		has_finished:   true
		finished_at_ms: now_ms
	}
}

// roll_up returns step with what its children, parts, add up to. No sum can reach 2^42.
fn roll_up(step NodeSummary, parts []NodeSummary) NodeSummary {
	mut states, mut leaves := StateCounts{}, StateCounts{}
	mut done, mut weight := u64(0), u64(0)
	mut first_start, mut last_finish := max_u64, u64(0)
	for part in parts {
		states = states.plus(count_one(part.state))
		leaves = leaves.plus(part.leaf_counts)
		if part.state != .skipped {
			done += u64(part.weight) * u64(part.basis_points)
			weight += u64(part.weight)
		}
		if part.has_started && part.started_at_ms < first_start { first_start = part.started_at_ms }
		if part.finished_at_ms > last_finish { last_finish = part.finished_at_ms }
	}
	state := states.combined()
	indeterminate := parts.any(it.indeterminate) // Only running steps are, so state is running too.
	has_started := parts.any(it.has_started)
	has_finished := state !in [.pending, .running]
	return NodeSummary{
		...step
		state:          state
		basis_points:   if weight == 0 { basis_points_max } else { int(done / weight) }
		indeterminate:  indeterminate
		has_started:    has_started
		started_at_ms:  if has_started { first_start } else { u64(0) }
		has_finished:   has_finished
		finished_at_ms: if has_finished { last_finish } else { u64(0) }
		leaf_counts:    leaves
	}
}

// combined returns the state of a parent whose children have the counted states.
fn (c StateCounts) combined() StepState {
	if c.running > 0 { return .running }
	if c.failed > 0 { return .failed }
	if c.canceled > 0 { return .canceled }
	if c.pending > 0 { return if c.succeeded > 0 { .running } else { .pending } }
	return if c.succeeded > 0 { .succeeded } else { .skipped }
}

fn (c StateCounts) plus(other StateCounts) StateCounts {
	return StateCounts{
		pending:   c.pending + other.pending
		running:   c.running + other.running
		succeeded: c.succeeded + other.succeeded
		failed:    c.failed + other.failed
		canceled:  c.canceled + other.canceled
		skipped:   c.skipped + other.skipped
	}
}

fn count_one(state StepState) StateCounts {
	return match state {
		.pending { StateCounts{ pending: 1 } }
		.running { StateCounts{ running: 1 } }
		.succeeded { StateCounts{ succeeded: 1 } }
		.failed { StateCounts{ failed: 1 } }
		.canceled { StateCounts{ canceled: 1 } }
		.skipped { StateCounts{ skipped: 1 } }
	}
}

fn check_range(label string, value int, low int, high int) ! {
	if value < low || value > high { return error('tasktree: ${label} must be ${low} to ${high}') }
}

// check_id refuses controls and all 25 White_Space code points. Its errors never repeat the id.
fn check_id(label string, id string) ! {
	check_range('length of ${label}', id.len, 1, max_id_len)!
	mut i := 0
	for i < id.len {
		code, width := decode_at(id, i)
		if width == 0 { return error('tasktree: ${label} is not valid UTF-8') }
		if code <= 0x20 || (code >= 0x7f && code <= 0xa0) || (code >= 0x2000 && code <= 0x200a)
			|| code in [u32(0x1680), 0x2028, 0x2029, 0x202f, 0x205f, 0x3000] {
			return error('tasktree: ${label} has white space or a control character')
		}
		i += width
	}
}

// decode_at returns the code point at byte i and its width, or width 0 when malformed.
fn decode_at(text string, i int) (u32, int) {
	lead := u32(text[i])
	if lead < 0x80 { return lead, 1 }
	width := utf8_char_len(text[i])
	if lead < 0xc2 || lead > 0xf4 || width > text.len - i { return 0, 0 }
	mut code := lead & (u32(0x7f) >> u32(width))
	for k in i + 1 .. i + width {
		if (text[k] & 0xc0) != 0x80 { return 0, 0 }
		code = (code << 6) | u32(text[k] & 0x3f)
	}
	if (width == 3 && code < 0x800) || (width == 4 && code < 0x10000) { return 0, 0 } // Overlong.
	if code > 0x10ffff || (code >= 0xd800 && code <= 0xdfff) { return 0, 0 }
	return code, width
}
