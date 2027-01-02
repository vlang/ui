module tasktree

import x.json2

const not_constructed = 'tasktree: construct the tree with new_tree'
const too_early = 'tasktree: now_ms is before the last change'
const not_in_tree = 'tasktree: id is not in the tree'
const has_children = 'tasktree: a step with children follows them'
const no_progress = 'tasktree: only a running step takes progress'
const not_unsure = 'tasktree: only a running step can be indeterminate'
const bad_parent = 'tasktree: the parent has started or finished as a leaf'

// Op is a call that changes a tree.
enum Op {
	add
	start
	progress
	unsure
	succeed
	fail
	skip
	cancel
}

const all_ops = [Op.add, .start, .progress, .unsure, .succeed, .fail, .skip, .cancel]!
const all_states = [StepState.pending, .running, .succeeded, .failed, .canceled, .skipped]!

fn add_error(mut t TaskTree, spec StepSpec, now_ms u64) string {
	t.add_step(spec, now_ms) or { return err.msg() }
	return ''
}

fn progress_error(mut t TaskTree, id string, basis_points int, now_ms u64) string {
	t.set_progress(id, basis_points, now_ms) or { return err.msg() }
	return ''
}

fn node_error(t TaskTree, id string) string {
	t.node(id) or { return err.msg() }
	return ''
}

// make makes one call on id. add puts 'new' below id.
fn make(mut t TaskTree, op Op, id string, now_ms u64) ! {
	match op {
		.add { t.add_step(StepSpec{ id: 'new', parent_id: id }, now_ms)! }
		.start { t.start(id, false, now_ms)! }
		.progress { t.set_progress(id, 2_500, now_ms)! }
		.unsure { t.set_indeterminate(id, now_ms)! }
		.succeed { t.succeed(id, now_ms)! }
		.fail { t.fail(id, now_ms)! }
		.skip { t.skip(id, now_ms)! }
		.cancel { t.cancel_subtree(id, now_ms)! }
	}
}

// run returns the error of make, or an empty text.
fn run(mut t TaskTree, op Op, id string, now_ms u64) string {
	make(mut t, op, id, now_ms) or { return err.msg() }
	return ''
}

// target returns a step of busy on which op works.
fn target(op Op) string {
	return match op {
		.add { 'work' }
		.progress, .unsure { 'running' }
		else { 'pending' }
	}
}

// contents shows everything in a tree, for checking that nothing changed.
fn contents(t TaskTree) string {
	return '${t.initialized} ${t.last_now_ms} ${t.id_to_idx} ${t.nodes()}'
}

// show writes the state, the progress with ? if indeterminate, and the times of a step.
fn show(step NodeSummary) string {
	mark := if step.indeterminate { '?' } else { '' }
	from := if step.has_started { step.started_at_ms.str() } else { '' }
	to := if step.has_finished { step.finished_at_ms.str() } else { '' }
	return '${step.state} ${step.basis_points}${mark} ${from}-${to}'
}

fn show_node(t TaskTree, id string) !string {
	step := t.node(id)!
	return show(step)
}

// add adds a step without moving the time.
fn add(mut t TaskTree, id string, parent_id string, weight int) ! {
	t.add_step(StepSpec{ id: id, parent_id: parent_id, weight: weight }, t.last_now_ms)!
}

// put adds a leaf and brings it to state without moving the time.
fn put(mut t TaskTree, id string, parent_id string, weight int, state StepState) ! {
	add(mut t, id, parent_id, weight)!
	now := t.last_now_ms
	match state {
		.pending {}
		.running { t.start(id, false, now)! }
		.succeeded { t.succeed(id, now)! }
		.failed { t.fail(id, now)! }
		.canceled { t.cancel_subtree(id, now)! }
		.skipped { t.skip(id, now)! }
	}
}

// busy returns a tree at time 50. The leaves below 'work' have the names of their states.
fn busy() !TaskTree {
	mut t := new_tree(10)
	add(mut t, 'work', '', 2)!
	for id in ['pending', 'running', 'succeeded', 'failed', 'canceled', 'skipped'] {
		add(mut t, id, 'work', 1)!
	}
	add(mut t, 'last', '', 1)!
	t.start('running', false, 20)!
	t.set_progress('running', 4_000, 25)!
	t.start('failed', true, 30)!
	t.set_progress('failed', 6_000, 35)!
	t.set_indeterminate('failed', 36)!
	t.fail('failed', 40)!
	t.succeed('succeeded', 42)!
	t.cancel_subtree('canceled', 45)!
	t.skip('skipped', 50)!
	return t
}

fn test_readme_example() {
	mut build := new_tree(0)
	build.add_step(StepSpec{ id: 'compile', weight: 3 }, 0)!
	build.add_step(StepSpec{ id: 'test' }, 0)!
	build.add_step(StepSpec{ id: 'unit', parent_id: 'test' }, 0)!
	build.add_step(StepSpec{ id: 'browser', parent_id: 'test' }, 0)!
	build.start('compile', false, 100)!
	build.set_progress('compile', 5_000, 400)! // 50 percent.
	assert build.summary().basis_points == 3_750 // (3 * 5000 + 1 * 0) / 4
	build.skip('browser', 500)!
	build.succeed('unit', 600)!
	test := build.node('test')!
	assert test.state == .succeeded && build.summary().basis_points == 6_250
}

fn test_tree_without_steps() {
	t := new_tree(7)
	assert t.is_initialized() && t.len() == 0 && t.nodes().len == 0
	assert t.summary() == TreeSummary{}
	assert t.summary().state == .pending && t.summary().basis_points == 0
	assert node_error(t, 'a') == not_in_tree
}

fn check_unusable(t TaskTree) {
	before := contents(t)
	for op in all_ops {
		mut other := t
		problem := run(mut other, op, 'a', 9)
		assert problem == not_constructed, '${op}'
		assert contents(other) == before, '${op}'
	}
	mut rootless := t
	top := add_error(mut rootless, StepSpec{ id: 'b' }, 9)
	assert top == not_constructed && contents(rootless) == before
	assert node_error(t, 'a') == not_constructed
	assert !t.is_initialized() && t.len() == 0 && t.nodes().len == 0
	assert t.summary() == TreeSummary{}
}

fn test_zero_value_is_unusable() {
	check_unusable(TaskTree{})
}

fn test_json_cannot_make_a_tree() {
	recs := '"recs":[{"step":{"id":"a","depth":1,"weight":1},"children":[]}]'
	decoded := json2.decode[TaskTree]('{"initialized":true,${recs},"id_to_idx":{"a":0},"last_now_ms":5}')!
	check_unusable(decoded)
	assert contents(decoded) == contents(TaskTree{})
}

fn test_new_steps() {
	mut t := new_tree(5)
	t.add_step(StepSpec{ id: 'a' }, 6)!
	t.add_step(StepSpec{ id: 'b', parent_id: 'a', weight: 9 }, 7)!
	nodes := t.nodes()
	assert t.len() == 2 && nodes.len == 2 && t.last_now_ms == 7
	assert nodes[0] == NodeSummary{
		id:          'a'
		depth:       1
		weight:      1
		leaf_counts: StateCounts{
			pending: 1
		}
	}
	assert nodes[1] == NodeSummary{
		id:          'b'
		parent_id:   'a'
		depth:       2
		weight:      9
		is_leaf:     true
		leaf_counts: StateCounts{
			pending: 1
		}
	}
	before := contents(t)
	again := add_error(mut t, StepSpec{ id: 'b' }, 8)
	orphan := add_error(mut t, StepSpec{ id: 'c', parent_id: 'x' }, 8)
	own := add_error(mut t, StepSpec{ id: 'c', parent_id: 'c' }, 8)
	assert again == 'tasktree: id is already in the tree'
	assert orphan == 'tasktree: parent_id is not in the tree' && own == orphan
	assert contents(t) == before
}

// expected_after returns what show gives for a leaf of busy after op at time 60, or the error.
fn expected_after(op Op, state StepState) string {
	refused := 'tasktree: a ${state} step cannot'
	if op == .add {
		return if state == .pending { 'pending 0 -' } else { bad_parent }
	}
	if state == .pending {
		return match op {
			.start { 'running 0 60-' }
			.progress { no_progress }
			.unsure { not_unsure }
			.succeed { 'succeeded 10000 60-60' }
			.fail { 'failed 0 60-60' }
			.skip { 'skipped 0 60-60' }
			else { 'canceled 0 60-60' }
		}
	}
	if state == .running {
		return match op {
			.start { '${refused} start' }
			.progress { 'running 2500 20-' }
			.unsure { 'running 4000? 20-' }
			.succeed { 'succeeded 10000 20-60' }
			.fail { 'failed 4000 20-60' }
			.skip { '${refused} become skipped' }
			else { 'canceled 4000 20-60' }
		}
	}
	unchanged := match state {
		.succeeded { 'succeeded 10000 42-42' }
		.failed { 'failed 6000 30-40' }
		.canceled { 'canceled 0 45-45' }
		else { 'skipped 0 50-50' }
	}
	return match op {
		.start { '${refused} start' }
		.progress { no_progress }
		.unsure { not_unsure }
		.succeed { '${refused} become succeeded' }
		.fail { '${refused} become failed' }
		.skip { '${refused} become skipped' }
		else { unchanged }
	}
}

fn test_every_change_in_every_state() {
	for state in all_states {
		for op in all_ops {
			mut t := busy()!
			before := contents(t)
			problem := run(mut t, op, '${state}', 60)
			if problem == '' {
				step := show_node(t, '${state}')!
				assert step == expected_after(op, state), '${op} ${state}'
				assert t.last_now_ms == 60, '${op} ${state}'
			} else {
				assert problem == expected_after(op, state), '${op} ${state}'
				assert contents(t) == before, '${op} ${state}'
			}
		}
	}
}

fn test_parents_change_only_through_children() {
	for op in all_ops {
		if op in [.add, .cancel] {
			continue
		}
		mut t := busy()!
		before := contents(t)
		problem := run(mut t, op, 'work', 60)
		assert problem == has_children && contents(t) == before, '${op}'
	}
}

fn test_pending_leaf_becomes_a_parent() {
	mut t := busy()!
	add(mut t, 'x', 'last', 1)!
	add(mut t, 'y', 'last', 3)!
	t.start('y', true, 60)!
	t.set_progress('y', 1_000, 61)!
	last := t.node('last')!
	assert !last.is_leaf && show(last) == 'running 750 60-'
	assert last.leaf_counts == StateCounts{
		pending: 1
		running: 1
	}
	// A parent takes more children in any state.
	t.succeed('x', 70)!
	t.succeed('y', 70)!
	full := show_node(t, 'last')!
	assert full == 'succeeded 10000 60-70'
	add(mut t, 'z', 'last', 4)!
	longer := show_node(t, 'last')!
	assert longer == 'running 5000 60-'
}

fn test_unknown_ids() {
	mut t := busy()!
	before := contents(t)
	for op in all_ops {
		problem := run(mut t, op, 'nobody', 60)
		want := if op == .add { 'tasktree: parent_id is not in the tree' } else { not_in_tree }
		assert problem == want && contents(t) == before, '${op}'
	}
	assert node_error(t, 'nobody') == not_in_tree
}

fn test_time_never_goes_back() {
	for op in all_ops {
		mut t := busy()!
		before := contents(t)
		early := run(mut t, op, target(op), 49)
		assert early == too_early && contents(t) == before, '${op}'
		same := run(mut t, op, target(op), 50)
		assert same == '' && contents(t) != before, '${op}'
		mut later := busy()!
		moved := run(mut later, op, target(op), 70)
		stale := add_error(mut later, StepSpec{ id: 'more' }, 69)
		assert moved == '' && stale == too_early && later.last_now_ms == 70, '${op}'
	}
	mut empty := new_tree(10)
	first := add_error(mut empty, StepSpec{ id: 'a' }, 9)
	assert first == too_early && empty.len() == 0
}

fn test_first_and_last_possible_time() {
	mut t := new_tree(0)
	add(mut t, 'top', '', 1)!
	add(mut t, 'a', 'top', 1)!
	add(mut t, 'b', 'top', 1)!
	mut late := t
	t.start('b', false, 0)!
	t.start('a', false, 5)!
	zero := show_node(t, 'top')!
	assert zero == 'running 0 0-'
	late.start('a', false, max_u64)!
	running := show_node(late, 'top')!
	assert running == 'running 0 ${max_u64}-'
	late.fail('a', max_u64)!
	failed := show_node(late, 'top')!
	assert failed == 'failed 0 ${max_u64}-${max_u64}'
}

fn check_refused(id string, problem string) ! {
	mut t := busy()!
	before := contents(t)
	want := 'tasktree: ' + problem.replace('@', 'id')
	adding := add_error(mut t, StepSpec{ id: id }, 60)
	assert adding == want && node_error(t, id) == want
	for op in all_ops {
		if op == .add && id == '' {
			continue // An empty parent_id means a top-level step.
		}
		got := run(mut t, op, id, 60)
		if op == .add {
			assert got == 'tasktree: ' + problem.replace('@', 'parent_id')
		} else {
			assert got == want, '${op}'
		}
	}
	assert contents(t) == before
}

fn check_accepted(id string) ! {
	mut t := busy()!
	add(mut t, id, '', 1)!
	t.add_step(StepSpec{ id: 'below', parent_id: id }, 60)!
	t.start('below', false, 61)!
	step := t.node(id)!
	assert step.id == id && show(step) == 'running 0 61-'
	canceled := t.cancel_subtree(id, 62)!
	assert canceled == 1
}

fn test_id_length() {
	length := 'length of @ must be 1 to 128'
	check_refused('', length)!
	check_refused('x'.repeat(129), length)!
	check_accepted('x')!
	check_accepted('x'.repeat(128))!
	// The limit counts bytes, and this letter has two.
	check_accepted(rune(0xe9).str().repeat(64))!
	check_refused(rune(0xe9).str().repeat(65), length)!
}

fn test_ids_without_white_space_and_controls() {
	problem := '@ has white space or a control character'
	for code in 0 .. 0x21 {
		check_refused([u8(0x61), u8(code), 0x62].bytestr(), problem)!
	}
	check_refused([u8(0x7f)].bytestr(), problem)!
	for code in 0x80 .. 0xa1 {
		check_refused([u8(0x61), 0xc2, u8(code)].bytestr(), problem)!
	}
	for code in 0x2000 .. 0x200b {
		check_refused('a' + rune(code).str(), problem)!
	}
	for code in [0x1680, 0x2028, 0x2029, 0x202f, 0x205f, 0x3000] {
		check_refused(rune(code).str() + 'a', problem)!
	}
	for code in [0x21, 0x7e, 0xa1, 0x7ff, 0x800, 0x167f, 0x1681, 0x1fff, 0x200b, 0x2027, 0x202a,
		0x202e, 0x2030, 0x205e, 0x2060, 0x2fff, 0x3001, 0xd7ff, 0xe000, 0xffff, 0x10000, 0x10ffff] {
		check_accepted(rune(code).str())!
	}
}

fn test_malformed_utf8_in_ids() {
	for raw in [
		[u8(0x80)],
		[u8(0xbf)],
		[u8(0xc0), 0x80],
		[u8(0xc1), 0xbf],
		[u8(0xc2)],
		[u8(0xc2), 0x41],
		[u8(0xe0), 0x80, 0x80],
		[u8(0xe0), 0x9f, 0xbf],
		[u8(0xe1), 0x80],
		[u8(0xe1), 0x80, 0x41],
		[u8(0xed), 0xa0, 0x80],
		[u8(0xed), 0xbf, 0xbf],
		[u8(0xf0), 0x80, 0x80, 0x80],
		[u8(0xf0), 0x8f, 0xbf, 0xbf],
		[u8(0xf0), 0x90, 0x80],
		[u8(0xf1), 0x80, 0x80, 0x41],
		[u8(0xf4), 0x90, 0x80, 0x80],
		[u8(0xf5), 0x80, 0x80, 0x80],
		[u8(0xf8), 0x90, 0x80, 0x80],
		[u8(0xff)],
	] {
		check_refused(raw.bytestr(), '@ is not valid UTF-8')!
		check_refused('id' + raw.bytestr(), '@ is not valid UTF-8')!
	}
}

fn test_step_limit() {
	mut t := new_tree(0)
	for i in 0 .. 256 {
		add(mut t, 's${i}', '', max_weight)!
	}
	before := contents(t)
	top := add_error(mut t, StepSpec{ id: 'more' }, 1)
	below := add_error(mut t, StepSpec{ id: 'more', parent_id: 's0' }, 1)
	assert top == 'tasktree: the tree already has 256 steps' && below == top
	assert t.len() == 256 && contents(t) == before
	for i in 0 .. 256 {
		t.succeed('s${i}', 2)!
	}
	assert t.summary() == TreeSummary{
		total_nodes:  256
		state:        .succeeded
		basis_points: 10_000
		leaf_counts:  StateCounts{
			succeeded: 256
		}
	}
}

fn test_depth_limit() {
	mut t := new_tree(0)
	add(mut t, 's1', '', 1)!
	for depth in 2 .. 17 {
		add(mut t, 's${depth}', 's${depth - 1}', 1)!
	}
	before := contents(t)
	deeper := add_error(mut t, StepSpec{ id: 's17', parent_id: 's16' }, 1)
	assert deeper == 'tasktree: more than 16 levels' && contents(t) == before
	t.start('s16', true, 3)!
	for node in t.nodes() {
		assert node.id == 's${node.depth}' && show(node) == 'running 0? 3-'
	}
	t.set_progress('s16', 1_234, 4)!
	for node in t.nodes() {
		assert show(node) == 'running 1234 3-' && node.is_leaf == (node.depth == 16)
	}
	canceled := t.cancel_subtree('s1', 5)!
	assert canceled == 1
	for node in t.nodes() {
		assert show(node) == 'canceled 1234 3-5'
	}
}

fn test_weight_limits() {
	mut t := new_tree(0)
	before := contents(t)
	for weight in [-1, 0, 1_000_001] {
		problem := add_error(mut t, StepSpec{ id: 'a', weight: weight }, 1)
		assert problem == 'tasktree: weight must be 1 to 1000000' && contents(t) == before
	}
	add(mut t, 'a', '', 1)!
	add(mut t, 'b', '', 1_000_000)!
	assert t.nodes().map(it.weight) == [1, 1_000_000]
}

fn test_progress_limits() {
	mut t := new_tree(0)
	add(mut t, 'a', '', 1)!
	t.start('a', true, 1)!
	before := contents(t)
	for points in [-1, 10_001] {
		problem := progress_error(mut t, 'a', points, 2)
		assert problem == 'tasktree: basis_points must be 0 to 10000' && contents(t) == before
	}
	// Progress may go back, and a full step keeps running.
	for points in [10_000, 5, 0] {
		t.set_progress('a', points, 2)!
		got := show_node(t, 'a')!
		assert got == 'running ${points} 1-'
	}
}

// progress_of returns what a parent shows for running children with the given weights and progress.
fn progress_of(weights []int, points []int) !int {
	mut t := new_tree(0)
	add(mut t, 'top', '', 1)!
	for i, weight in weights {
		add(mut t, 's${i}', 'top', weight)!
		t.start('s${i}', false, 0)!
		t.set_progress('s${i}', points[i], 0)!
	}
	top := t.node('top')!
	assert t.summary().basis_points == top.basis_points
	return top.basis_points
}

fn test_weighted_progress() {
	quarter := progress_of([1, 3], [5_000, 1_000])!
	assert quarter == 2_000
	// 86667 / 10
	three := progress_of([1, 2, 7], [3_333, 6_667, 10_000])!
	assert three == 8_666
	thirds := progress_of([1, 1, 1], [10_000, 10_000, 0])!
	assert thirds == 6_666
	// Rounding down keeps the last basis point until every step has it.
	almost := progress_of([max_weight, 1], [10_000, 9_999])!
	assert almost == 9_999
	least := progress_of([max_weight, 1], [0, 10_000])!
	assert least == 0
}

fn test_progress_of_several_levels() {
	mut t := new_tree(0)
	add(mut t, 'a', '', max_weight)!
	add(mut t, 'b', '', 2)!
	add(mut t, 'a1', 'a', 1)!
	add(mut t, 'a2', 'a', 2)!
	add(mut t, 'a21', 'a2', max_weight)!
	add(mut t, 'a22', 'a2', max_weight)!
	add(mut t, 'a23', 'a2', max_weight)!
	t.succeed('a21', 1)!
	t.succeed('a22', 2)!
	assert t.nodes().map(it.basis_points) == [4_444, 0, 0, 6_666, 10_000, 10_000, 0]
	// (1000000 * 4444 + 2 * 0) / 1000002
	assert t.summary().basis_points == 4_443
	t.skip('b', 3)!
	assert t.summary().basis_points == 4_444
	assert t.summary().leaf_counts == StateCounts{
		pending:   2
		succeeded: 2
		skipped:   1
	}
}

fn test_skipped_steps_do_not_count() {
	mut t := new_tree(0)
	add(mut t, 'top', '', 5)!
	put(mut t, 'a', 'top', 100, .skipped)!
	put(mut t, 'b', 'top', 1, .running)!
	add(mut t, 'rest', '', 5)!
	t.set_progress('b', 5_000, 1)!
	half := show_node(t, 'top')!
	assert half == 'running 5000 0-' && t.summary().basis_points == 2_500
	mut none_needed := new_tree(0)
	add(mut none_needed, 'top', '', 5)!
	put(mut none_needed, 'a', 'top', 1, .skipped)!
	put(mut none_needed, 'b', 'top', 1, .skipped)!
	top := show_node(none_needed, 'top')!
	assert top == 'skipped 10000 0-0'
	assert none_needed.summary().state == .skipped && none_needed.summary().basis_points == 10_000
	// A skipped parent does not count for the steps above it either.
	add(mut none_needed, 'rest', '', 1)!
	assert none_needed.summary().state == .pending && none_needed.summary().basis_points == 0
}

struct StateRow {
	children []StepState
	want     string
}

fn test_state_of_a_parent() {
	for row in [
		StateRow{[StepState.failed, .running, .canceled], 'running 0'},
		StateRow{[StepState.succeeded, .canceled, .failed], 'failed 3333'},
		StateRow{[StepState.pending, .failed], 'failed 0'},
		StateRow{[StepState.succeeded, .pending, .canceled], 'canceled 3333'},
		StateRow{[StepState.skipped, .canceled], 'canceled 0'},
		StateRow{[StepState.skipped, .skipped], 'skipped 10000'},
		StateRow{[StepState.succeeded, .skipped], 'succeeded 10000'},
		StateRow{[StepState.succeeded, .succeeded], 'succeeded 10000'},
		StateRow{[StepState.pending, .skipped], 'pending 0'},
		StateRow{[StepState.succeeded, .pending], 'running 5000'},
		StateRow{[StepState.skipped, .pending, .succeeded], 'running 5000'},
	] {
		mut t := new_tree(0)
		add(mut t, 'top', '', 1)!
		for i, state in row.children {
			put(mut t, 's${i}', 'top', 1, state)!
		}
		top := t.node('top')!
		assert '${top.state} ${top.basis_points}' == row.want
		assert t.summary().state == top.state && t.summary().basis_points == top.basis_points
	}
}

fn test_indeterminate_reaches_every_level() {
	mut t := new_tree(0)
	add(mut t, 'top', '', 1)!
	add(mut t, 'mid', 'top', 1)!
	add(mut t, 'a', 'mid', 1)!
	add(mut t, 'b', 'mid', 1)!
	t.start('a', true, 1)!
	t.start('b', false, 1)!
	assert t.nodes().map(it.indeterminate) == [true, true, true, false]
	assert t.summary().indeterminate
	t.set_progress('a', 1_000, 2)!
	assert t.nodes().map(it.indeterminate) == [false, false, false, false]
	assert !t.summary().indeterminate
	t.set_indeterminate('b', 3)!
	assert t.summary().indeterminate && t.summary().basis_points == 500
	mut failed := t
	failed.fail('b', 4)!
	assert !failed.summary().indeterminate && failed.summary().state == .running
	t.succeed('b', 4)!
	assert !t.summary().indeterminate && t.summary().basis_points == 5_500
}

fn test_times_of_a_parent() {
	mut t := new_tree(0)
	add(mut t, 'top', '', 1)!
	add(mut t, 'a', 'top', 1)!
	add(mut t, 'b', 'top', 1)!
	add(mut t, 'c', 'top', 1)!
	mut seen := []string{}
	seen << show_node(t, 'top')!
	t.start('b', false, 10)!
	t.start('a', false, 20)!
	seen << show_node(t, 'top')!
	t.fail('b', 30)!
	seen << show_node(t, 'top')!
	t.succeed('a', 40)!
	seen << show_node(t, 'top')!
	// Work goes on after a failure.
	t.start('c', false, 50)!
	seen << show_node(t, 'top')!
	reopened := t.node('top')!
	assert !reopened.has_finished && reopened.finished_at_ms == 0
	t.succeed('c', 60)!
	seen << show_node(t, 'top')!
	assert seen == ['pending 0 -', 'running 0 10-', 'running 0 10-', 'failed 3333 10-40',
		'running 3333 10-', 'failed 6666 10-60']
}

fn test_cancel_subtree() {
	mut t := busy()!
	add(mut t, 'deep', 'work', 1)!
	add(mut t, 'deep1', 'deep', 1)!
	add(mut t, 'deep2', 'deep', 1)!
	t.succeed('deep1', 55)!
	mut whole := t
	deep := t.cancel_subtree('deep', 60)!
	assert deep == 1
	// (0 + 4000 + 10000 + 6000 + 0 + 5000) / 6 without the skipped step.
	assert t.nodes().map(show(it)) == ['running 4166 20-', 'pending 0 -', 'running 4000 20-',
		'succeeded 10000 42-42', 'failed 6000 30-40', 'canceled 0 45-45', 'skipped 0 50-50',
		'pending 0 -', 'canceled 5000 55-60', 'succeeded 10000 55-55', 'canceled 0 60-60']
	// Outside 'work', 'last' stays pending.
	rest := whole.cancel_subtree('work', 61)!
	assert rest == 3
	assert whole.nodes().map(show(it)) == ['failed 4166 20-61', 'canceled 0 61-61',
		'canceled 4000 20-61', 'succeeded 10000 42-42', 'failed 6000 30-40', 'canceled 0 45-45',
		'skipped 0 50-50', 'pending 0 -', 'canceled 5000 55-61', 'succeeded 10000 55-55',
		'canceled 0 61-61']
	shown := whole.nodes()
	again := whole.cancel_subtree('work', 70)!
	assert again == 0 && whole.nodes() == shown && whole.last_now_ms == 70
}

fn test_copies_are_independent() {
	for op in all_ops {
		base := busy()!
		before := contents(base)
		mut changed := base
		problem := run(mut changed, op, target(op), 60)
		assert problem == '' && contents(changed) != before, '${op}'
		assert contents(base) == before && node_error(base, 'new') == not_in_tree, '${op}'
		mut original := busy()!
		kept := original
		problem2 := run(mut original, op, target(op), 60)
		assert problem2 == '' && contents(kept) == before, '${op}'
	}
}

fn test_copies_grow_apart() {
	mut base := new_tree(0)
	add(mut base, 'top', '', 1)!
	add(mut base, 'a', 'top', 1)!
	before := contents(base)
	mut left := base
	mut right := base
	// The new steps get different positions, so a shared array or map would mix them up.
	add(mut left, 'l', 'top', 1)!
	add(mut right, 'r0', '', 1)!
	add(mut right, 'r', 'top', 1)!
	left.start('l', false, 60)!
	right.skip('r', 70)!
	assert left.nodes().map(it.id) == ['top', 'a', 'l']
	assert right.nodes().map(it.id) == ['top', 'a', 'r0', 'r']
	left_top := show_node(left, 'top')!
	right_top := show_node(right, 'top')!
	assert left_top == 'running 0 60-' && right_top == 'pending 0 70-'
	assert node_error(left, 'r') == not_in_tree && node_error(right, 'l') == not_in_tree
	assert node_error(base, 'l') == not_in_tree && contents(base) == before
}

fn test_returned_steps_are_copies() {
	t := busy()!
	before := contents(t)
	mut nodes := t.nodes()
	nodes[0] = NodeSummary{}
	nodes.delete_last()
	assert nodes.len == 7 && contents(t) == before
}

// expected_state is the rule for parents in terms of all and any.
fn expected_state(children []StepState) StepState {
	for state in [StepState.running, .failed, .canceled] {
		if state in children {
			return state
		}
	}
	needed := children.filter(it != .skipped)
	if needed.len == 0 {
		return .skipped
	}
	if needed.all(it == .succeeded) {
		return .succeeded
	}
	return if needed.all(it == .pending) { StepState.pending } else { StepState.running }
}

// ModelStep is a step of Model. Times are -1 until they are set.
struct ModelStep {
	parent int // Its index, or -1.
	weight int
mut:
	state  StepState
	points int
	unsure bool
	begin  i64 = -1
	end    i64 = -1
}

// Model is a second implementation. It stores no children and computes each value on its own by
// recursion from the top, where the module makes one pass from the bottom.
struct Model {
mut:
	steps []ModelStep
	now   i64
}

// children returns the steps right below i, or the top-level steps for -1.
fn (m Model) children(i int) []int {
	mut found := []int{}
	for k, step in m.steps {
		if step.parent == i {
			found << k
		}
	}
	return found
}

fn (m Model) is_leaf(i int) bool {
	return i >= 0 && m.children(i).len == 0
}

fn (m Model) leaves(i int) []int {
	if m.is_leaf(i) {
		return [i]
	}
	mut found := []int{}
	for child in m.children(i) {
		found << m.leaves(child)
	}
	return found
}

fn (m Model) depth(i int) int {
	return if i < 0 { 0 } else { 1 + m.depth(m.steps[i].parent) }
}

fn (m Model) state(i int) StepState {
	if m.is_leaf(i) {
		return m.steps[i].state
	}
	mut states := []StepState{}
	for child in m.children(i) {
		states << m.state(child)
	}
	return expected_state(states)
}

fn (m Model) points(i int) int {
	if m.is_leaf(i) {
		return m.steps[i].points
	}
	mut total := i64(0)
	mut part := i64(0)
	for child in m.children(i) {
		if m.state(child) != .skipped {
			total += i64(m.steps[child].weight)
			part += i64(m.steps[child].weight) * i64(m.points(child))
		}
	}
	if total == 0 {
		return 10_000
	}
	return int((part - part % total) / total)
}

fn (m Model) begin(i int) i64 {
	mut first := i64(-1)
	for leaf in m.leaves(i) {
		begin := m.steps[leaf].begin
		if begin >= 0 && (first < 0 || begin < first) {
			first = begin
		}
	}
	return first
}

fn (m Model) end(i int) i64 {
	if m.is_leaf(i) {
		return m.steps[i].end
	}
	mut last := i64(-1)
	if m.state(i) in [.pending, .running] {
		return last
	}
	for child in m.children(i) {
		end := m.end(child)
		if end > last {
			last = end
		}
	}
	return last
}

fn (m Model) count(leaves []int, state StepState) int {
	mut count := 0
	for leaf in leaves {
		if m.steps[leaf].state == state {
			count++
		}
	}
	return count
}

fn (m Model) counts(i int) StateCounts {
	leaves := m.leaves(i)
	return StateCounts{
		pending:   m.count(leaves, .pending)
		running:   m.count(leaves, .running)
		succeeded: m.count(leaves, .succeeded)
		failed:    m.count(leaves, .failed)
		canceled:  m.count(leaves, .canceled)
		skipped:   m.count(leaves, .skipped)
	}
}

fn (m Model) unsure(i int) bool {
	for leaf in m.leaves(i) {
		if m.steps[leaf].unsure {
			return true
		}
	}
	return false
}

fn (m Model) node(i int) NodeSummary {
	begin := m.begin(i)
	end := m.end(i)
	parent := m.steps[i].parent
	return NodeSummary{
		id:             's${i}'
		parent_id:      if parent < 0 { '' } else { 's${parent}' }
		depth:          m.depth(i)
		weight:         m.steps[i].weight
		is_leaf:        m.is_leaf(i)
		state:          m.state(i)
		basis_points:   m.points(i)
		indeterminate:  m.unsure(i)
		has_started:    begin >= 0
		started_at_ms:  if begin < 0 { u64(0) } else { u64(begin) }
		has_finished:   end >= 0
		finished_at_ms: if end < 0 { u64(0) } else { u64(end) }
		leaf_counts:    m.counts(i)
	}
}

fn (m Model) summary() TreeSummary {
	if m.steps.len == 0 {
		return TreeSummary{}
	}
	return TreeSummary{
		total_nodes:   m.steps.len
		state:         m.state(-1)
		basis_points:  m.points(-1)
		indeterminate: m.unsure(-1)
		leaf_counts:   m.counts(-1)
	}
}

// Call is one random call. For add, at is the parent, or -1 for a top-level step.
struct Call {
	op     Op
	at     int
	weight int
	points int
	unsure bool
	now    i64
}

// apply makes the call on the model and returns the number of canceled leaves, or -1 if the call
// has to fail.
fn (mut m Model) apply(c Call) int {
	if c.now < m.now || c.at >= m.steps.len {
		return -1
	}
	if c.op == .add {
		if c.at >= 0 && m.is_leaf(c.at) && m.steps[c.at].state != .pending {
			return -1
		}
		m.steps << ModelStep{
			parent: c.at
			weight: c.weight
		}
		m.now = c.now
		return 0
	}
	if c.op == .cancel {
		mut canceled := 0
		for leaf in m.leaves(c.at) {
			if m.steps[leaf].state == .pending || m.steps[leaf].state == .running {
				m.close(leaf, .canceled, c.now)
				canceled++
			}
		}
		m.now = c.now
		return canceled
	}
	state := m.steps[c.at].state
	fits := match c.op {
		.start, .skip { state == .pending }
		.progress, .unsure { state == .running }
		else { state == .pending || state == .running }
	}
	if !fits || !m.is_leaf(c.at) {
		return -1
	}
	match c.op {
		.start {
			m.steps[c.at].state = .running
			m.steps[c.at].unsure = c.unsure
			m.steps[c.at].begin = c.now
		}
		.progress {
			m.steps[c.at].points = c.points
			m.steps[c.at].unsure = false
		}
		.unsure {
			m.steps[c.at].unsure = true
		}
		.succeed {
			m.close(c.at, .succeeded, c.now)
			m.steps[c.at].points = 10_000
		}
		.fail {
			m.close(c.at, .failed, c.now)
		}
		else {
			m.close(c.at, .skipped, c.now)
		}
	}
	m.now = c.now
	return 0
}

fn (mut m Model) close(i int, state StepState, now i64) {
	m.steps[i].state = state
	m.steps[i].unsure = false
	m.steps[i].end = now
	if m.steps[i].begin < 0 {
		m.steps[i].begin = now
	}
}

// make makes the call on the tree. A new step gets the next number as its id.
fn (c Call) make(mut t TaskTree) !int {
	id := if c.at < 0 { '' } else { 's${c.at}' }
	now := u64(c.now)
	match c.op {
		.add { t.add_step(StepSpec{ id: 's${t.len()}', parent_id: id, weight: c.weight }, now)! }
		.start { t.start(id, c.unsure, now)! }
		.progress { t.set_progress(id, c.points, now)! }
		.unsure { t.set_indeterminate(id, now)! }
		.succeed { t.succeed(id, now)! }
		.fail { t.fail(id, now)! }
		.skip { t.skip(id, now)! }
		.cancel { return t.cancel_subtree(id, now)! }
	}
	return 0
}

// Dice gives the same numbers on every run.
struct Dice {
mut:
	seed u64
}

// below returns a number from 0 to n - 1.
fn (mut d Dice) below(n int) int {
	d.seed = (d.seed * 1103515245 + 12345) % 2147483648
	return int((d.seed / 1024) % u64(n))
}

fn random_call(mut d Dice, size int, now i64) Call {
	// Every third call or so adds a step, as long as the tree is small.
	op := if size < 2 || (size < 12 && d.below(3) == 0) { Op.add } else { all_ops[d.below(8)] }
	// One call in 40 is too early, and one in 40 names a step that does not exist.
	step := if d.below(40) == 0 { -1 } else { d.below(3) }
	mut at := if d.below(40) == 0 { size } else { d.below(size + 1) - 1 }
	if at < 0 && op != .add {
		at = 0
	}
	weights := [1, 2, 3, 7, 1_000, max_weight]
	return Call{
		op:     op
		at:     at
		weight: weights[d.below(6)]
		points: d.below(10_001)
		unsure: d.below(2) == 0
		now:    now + i64(step)
	}
}

fn test_random_trees_match_the_model() {
	mut dice := Dice{
		seed: 2026
	}
	mut accepted := 0
	mut refused := 0
	mut parents := map[string]int{}
	for _ in 0 .. 2_000 {
		mut t := new_tree(1)
		mut m := Model{
			now: 1
		}
		for _ in 0 .. 30 {
			call := random_call(mut dice, m.steps.len, m.now)
			want := m.apply(call)
			got := call.make(mut t) or { -1 }
			assert got == want, '${call}'
			if want < 0 {
				refused++
			} else {
				accepted++
			}
			nodes := t.nodes()
			assert nodes.len == m.steps.len && t.len() == nodes.len
			for i, node in nodes {
				assert node == m.node(i), '${call}'
			}
			assert t.summary() == m.summary(), '${call}'
			assert t.last_now_ms == u64(m.now), '${call}'
		}
		for i in 0 .. m.steps.len {
			node := t.node('s${i}')!
			assert node == m.node(i)
			if !node.is_leaf {
				parents['${node.state}']++
			}
		}
	}
	// Both outcomes and parents in every state have to be common for this test to mean anything.
	assert accepted > 20_000 && refused > 10_000
	for state in all_states {
		assert parents['${state}'] > 100, '${state}'
	}
}
