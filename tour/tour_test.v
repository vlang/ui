module tour

import x.json2

const not_created = 'tour: create the tour with new_tour'
const not_running = 'tour: the tour is not running'
const not_active = 'tour: next needs an active tour'
const no_earlier = 'tour: there is no earlier step'
const skipped_now = 'tour: that step is skipped right now'
const unknown_step = 'tour: unknown step id'
const bad_step_id = 'tour: step id must be 1 to 128 bytes of UTF-8 without white space or controls'
const bad_anchor_id = 'tour: anchor_id must be 1 to 128 bytes of UTF-8 without white space or controls'
const bad_anchor = 'tour: anchor must be 1 to 128 bytes of UTF-8 without white space or controls'
const bad_lookup = 'tour: step_id must be 1 to 128 bytes of UTF-8 without white space or controls'
const all_spaces = [u32(0x09), 0x0a, 0x0b, 0x0c, 0x0d, 0x20, 0x85, 0xa0, 0x1680, 0x2000, 0x2001,
	0x2002, 0x2003, 0x2004, 0x2005, 0x2006, 0x2007, 0x2008, 0x2009, 0x200a, 0x2028, 0x2029, 0x202f,
	0x205f, 0x3000]!
const all_bidi = [u32(0x061c), 0x200e, 0x200f, 0x202a, 0x202b, 0x202c, 0x202d, 0x202e, 0x2066,
	0x2067, 0x2068, 0x2069]!
const neighbors = [u32(0x21), 0x7e, 0xa1, 0x061b, 0x061d, 0x7ff, 0x800, 0x167f, 0x1681, 0x1fff,
	0x200b, 0x200d, 0x2010, 0x2027, 0x2030, 0x205e, 0x2060, 0x2065, 0x206a, 0x2fff, 0x3001, 0xd7ff,
	0xe000, 0xffff, 0x10000, 0x10ffff]!

// Call names one changing call, so tests can run the same call on many tours.
struct Call {
	op      string
	step_id string
	anchors []string
	key     TourKey
	clear   bool
}

struct Snap {
	state   TourState
	visited []bool
	anchors []string
}

fn sp(id string, anchor string) StepSpec {
	return StepSpec{
		id:        id
		anchor_id: anchor
	}
}

fn fixed(id string, anchor string) StepSpec {
	return StepSpec{
		id:        id
		anchor_id: anchor
		skippable: false
	}
}

fn five() []StepSpec {
	return [sp('welcome', ''), sp('search', 'search_box'), sp('filter', 'filter_bar'),
		sp('share', 'share_button'), sp('bye', '')]
}

fn make(config TourConfig, steps []StepSpec) Tour {
	return new_tour(config, steps, 0) or { panic(err) }
}

fn run_call(mut t Tour, c Call) !TourState {
	if c.op == 'start' { return t.start()! }
	if c.op == 'next' { return t.next()! }
	if c.op == 'prev' { return t.prev()! }
	if c.op == 'jump' { return t.jump_to(c.step_id)! }
	if c.op == 'dismiss' { return t.dismiss()! }
	if c.op == 'key' { return t.handle_key(c.key)! }
	if c.op == 'reset' { return t.reset(c.clear)! }
	if c.op == 'anchors' { return t.set_anchors(c.anchors)! }
	return error('test: unknown call')
}

fn call_err(mut t Tour, c Call) string {
	run_call(mut t, c) or { return err.msg() }
	return ''
}

// expect_err runs a call that must fail and checks that it changed nothing.
fn expect_err(mut t Tour, c Call, want string) {
	before := snap(t)
	got := call_err(mut t, c)
	assert got == want
	assert snap(t) == before
}

fn new_err(config TourConfig, steps []StepSpec) string {
	new_tour(config, steps, 0) or { return err.msg() }
	return ''
}

fn visited_err(t Tour, id string) string {
	t.is_step_visited(id) or { return err.msg() }
	return ''
}

fn snap(t Tour) Snap {
	return Snap{
		state:   t.state()
		visited: t.visited.clone()
		anchors: t.anchors.clone()
	}
}

fn every_call() []Call {
	return [Call{
		op:      'anchors'
		anchors: ['search_box']
	}, Call{
		op: 'start'
	}, Call{
		op: 'next'
	}, Call{
		op: 'prev'
	}, Call{
		op:      'jump'
		step_id: 'search'
	}, Call{
		op: 'dismiss'
	}, Call{
		op:  'key'
		key: .next
	}, Call{
		op:    'reset'
		clear: true
	}]
}

fn check_fails_closed(t Tour) {
	mut probe := t
	for c in every_call() {
		expect_err(mut probe, c, not_created)
	}
	assert visited_err(probe, 'welcome') == not_created
	assert !probe.is_initialized()
	assert probe.state() == TourState{
		current_index: -1
	}
	assert !probe.state().should_auto_show && probe.state().phase == .idle
}

fn test_readme_example() {
	steps := [StepSpec{ id: 'welcome' }, StepSpec{ id: 'search', anchor_id: 'search_box' },
		StepSpec{ id: 'share', anchor_id: 'share_button' }]
	mut t := new_tour(TourConfig{ version: 2 }, steps, 1)!
	assert t.state().should_auto_show
	t.set_anchors(['search_box'])!
	first := t.start()!
	assert first.current_step_id == 'welcome' && !first.can_go_prev
	second := t.next()!
	assert second.current_anchor_id == 'search_box' && second.can_go_prev
	done := t.next()!
	assert done.phase == .completed && done.seen_version == 2
}

fn test_new_tour_checks_config_and_steps() {
	assert new_err(TourConfig{ version: 0 }, five()) == 'tour: version must be at least 1'
	for number in [-1, 2, 7] {
		policy := unsafe { MissingAnchorPolicy(number) }
		assert new_err(TourConfig{ missing_anchor: policy }, five()) == 'tour: unknown missing_anchor policy'
	}
	steps_msg := 'tour: a tour needs 1 to 64 steps'
	assert new_err(TourConfig{}, []StepSpec{}) == steps_msg
	mut many := []StepSpec{}
	for i in 0 .. max_steps_limit {
		many << sp('step${i}', 'anchor${i}')
	}
	full := new_tour(TourConfig{}, many, 0)!
	assert full.state().total_steps == 64 && full.state().available_steps == 0
	many << sp('extra', '')
	assert new_err(TourConfig{}, many) == steps_msg
	assert new_err(TourConfig{}, [sp('a', ''), sp('b', 'x'), sp('a', 'y')]) == 'tour: step ids must be unique'
	assert new_err(TourConfig{}, [sp('', '')]) == bad_step_id
	assert new_err(TourConfig{}, [sp('ok', ''), sp('a b', '')]) == bad_step_id
	assert new_err(TourConfig{}, [sp('ok', ''), sp('a', 'x y')]) == bad_anchor_id
	long_id := 'x'.repeat(max_id_len)
	long_anchor := 'y'.repeat(max_id_len)
	assert new_err(TourConfig{}, [sp(long_id, long_anchor)]) == ''
	assert new_err(TourConfig{}, [sp(long_id + 'x', '')]) == bad_step_id
	assert new_err(TourConfig{}, [sp('a', long_anchor + 'y')]) == bad_anchor_id
	assert new_err(TourConfig{ version: max_u32 }, five()) == ''
}

fn test_a_new_tour_is_idle() {
	t := new_tour(TourConfig{}, five(), 0)!
	assert t.is_initialized()
	assert t.state() == TourState{
		phase:            .idle
		version:          1
		seen_version:     0
		should_auto_show: true
		current_index:    -1
		total_steps:      5
		available_steps:  2
	}
	assert visited_err(t, 'welcome') == ''
	assert !t.is_step_visited('bye')!
	assert visited_err(t, 'nope') == unknown_step
	assert visited_err(t, '') == bad_lookup
	mut caller := five()
	mut kept := new_tour(TourConfig{}, caller, 0)!
	caller[0] = sp('other', 'gone')
	started := kept.start()!
	assert started.current_step_id == 'welcome' && started.current_anchor_id == ''
}

fn test_zero_value_fails_closed() {
	check_fails_closed(Tour{})
}

fn test_json_decoding_cannot_fill_in_a_tour() {
	steps := '"steps":[{"id":"welcome"}],"step_index":{"welcome":0}'
	fields := '"phase":"active","current_index":0,"seen_version":3,"anchors":["a"],"visited":[true]'
	config := '"config":{"version":2,"allow_dismiss":true}'
	decoded := json2.decode[Tour]('{"initialized":true,${config},${steps},${fields}}')!
	check_fails_closed(decoded)
	assert !decoded.initialized && decoded.steps.len == 0 && decoded.step_index.len == 0
	assert decoded.anchors.len == 0 && decoded.visited.len == 0 && decoded.phase == .idle
	assert decoded.current_index == 0 && decoded.seen_version == 0
}

fn bad_ids() []string {
	mut out := []string{}
	raw := [[u8(0x80)], [u8(0xbf)], [u8(0xc0), 0xaf], [u8(0xc1), 0xbf], [u8(0xe0), 0x80, 0xaf],
		[u8(0xe0), 0x9f, 0xbf], [u8(0xf0), 0x80, 0x80, 0xaf], [u8(0xf0), 0x8f, 0xbf, 0xbf],
		[u8(0xed), 0xa0, 0x80], [u8(0xed), 0xbf, 0xbf], [u8(0xf4), 0x90, 0x80, 0x80],
		[u8(0xf5), 0x80, 0x80, 0x80], [u8(0xff)], [u8(0xc2)], [u8(0xe2), 0x80], [u8(0xf0), 0x9f,
			0x98], [u8(0xc2), 0x41], [u8(0xe2), 0x28, 0xa1]]
	for chunk in raw {
		out << 'id' + chunk.bytestr()
	}
	for c in 0 .. 0x20 {
		out << 'id' + [u8(c)].bytestr() + 'x'
	}
	out << 'id' + [u8(0x7f)].bytestr()
	for c in 0x80 .. 0xa0 {
		out << 'id' + [u8(0xc2), u8(c)].bytestr()
	}
	for code in all_spaces {
		out << 'a' + utf32_to_str(code) + 'b'
	}
	for code in all_bidi {
		out << 'a' + utf32_to_str(code) + 'b'
	}
	return out
}

fn test_ids_refuse_bad_utf8_controls_white_space_and_bidi() {
	bad := bad_ids()
	assert bad.len == 18 + 32 + 1 + 32 + 25 + 12
	mut t := make(TourConfig{ missing_anchor: .pause }, five())
	t.set_anchors(['search_box'])!
	t.start()!
	for b in bad {
		probe := 'probe' + b
		assert new_err(TourConfig{}, [sp(probe, '')]) == bad_step_id
		assert new_err(TourConfig{}, [sp('ok', probe)]) == bad_anchor_id
		before := snap(t)
		for c in [Call{
			op:      'anchors'
			anchors: ['search_box', probe]
		}, Call{
			op:      'jump'
			step_id: probe
		}] {
			msg := call_err(mut t, c)
			assert msg in [bad_anchor, bad_lookup] && !msg.contains('probe')
		}
		assert visited_err(t, probe) == bad_lookup
		assert snap(t) == before
	}
}

fn test_neighbors_of_refused_characters_are_accepted() {
	for code in neighbors {
		id := 'a' + utf32_to_str(code) + 'b'
		anchor := 'x' + utf32_to_str(code)
		mut t := new_tour(TourConfig{}, [sp('first', ''), sp(id, anchor)], 0)!
		mounted := t.set_anchors([anchor])!
		assert mounted.available_steps == 2
		t.start()!
		jumped := t.jump_to(id)!
		assert jumped.current_step_id == id && jumped.current_anchor_id == anchor
		assert t.is_step_visited(id)!
	}
}

fn test_a_full_run_completes_and_records_the_version() {
	mut t := make(TourConfig{}, five())
	t.set_anchors(['search_box', 'filter_bar', 'share_button'])!
	first := t.start()!
	assert first == TourState{
		phase:           .active
		version:         1
		current_index:   0
		current_step_id: 'welcome'
		total_steps:     5
		available_steps: 5
		visited_count:   1
		can_go_next:     true
	}
	second := t.next()!
	assert second.current_index == 1 && second.current_anchor_id == 'search_box' && second.can_go_prev
	back := t.prev()!
	assert back.current_index == 0 && back.visited_count == 2 && !back.can_go_prev
	expect_err(mut t, Call{ op: 'prev' }, no_earlier)
	for _ in 0 .. 4 {
		t.next()!
	}
	assert t.state().current_step_id == 'bye' && t.state().visited_count == 5
	done := t.next()!
	assert done == TourState{
		phase:           .completed
		version:         1
		seen_version:    1
		current_index:   -1
		total_steps:     5
		available_steps: 5
		visited_count:   5
	}
	expect_err(mut t, Call{ op: 'next' }, not_active)
	expect_err(mut t, Call{ op: 'prev' }, not_running)
	expect_err(mut t, Call{ op: 'jump', step_id: 'bye' }, not_running)
	expect_err(mut t, Call{ op: 'dismiss' }, not_running)
	assert t.is_step_visited('share')!
	again := t.start()!
	assert again.phase == .active && again.current_index == 0 && again.visited_count == 1
	assert !t.is_step_visited('share')!
}

fn test_should_auto_show_follows_the_version() {
	unseen := new_tour(TourConfig{ version: 1 }, five(), 0)!
	seen := new_tour(TourConfig{ version: 1 }, five(), 1)!
	assert unseen.state().should_auto_show && !seen.state().should_auto_show
	mut bumped := new_tour(TourConfig{ version: 2 }, five(), 1)!
	assert bumped.state().should_auto_show && bumped.state().seen_version == 1
	bumped.start()!
	assert !bumped.state().should_auto_show
	finished := bumped.dismiss()!
	assert finished.seen_version == 2 && !finished.should_auto_show
	idle := bumped.reset(false)!
	assert idle.phase == .idle && idle.seen_version == 2 && !idle.should_auto_show
	cleared := bumped.reset(true)!
	assert cleared.seen_version == 0 && cleared.should_auto_show
	mut newer := new_tour(TourConfig{ version: 2 }, [sp('only', '')], 5)!
	assert !newer.state().should_auto_show
	newer.start()!
	got1 := newer.next()!
	assert got1.seen_version == 5
	mut top := new_tour(TourConfig{ version: max_u32 }, [sp('only', '')], max_u32 - 1)!
	assert top.state().should_auto_show
	top.start()!
	got2 := top.next()!
	assert got2.seen_version == max_u32
}

fn test_dismiss_needs_permission_and_a_running_tour() {
	mut t := make(TourConfig{}, five())
	expect_err(mut t, Call{ op: 'dismiss' }, not_running)
	t.start()!
	gone := t.dismiss()!
	assert gone.phase == .dismissed && gone.current_index == -1 && gone.seen_version == 1
	expect_err(mut t, Call{ op: 'dismiss' }, not_running)
	mut paused := make(TourConfig{}, [fixed('a', 'x')])
	got3 := paused.start()!
	assert got3.phase == .paused
	got4 := paused.dismiss()!
	assert got4.phase == .dismissed
	mut kept := make(TourConfig{ allow_dismiss: false }, five())
	kept.start()!
	before := snap(kept)
	expect_err(mut kept, Call{ op: 'dismiss' }, 'tour: this tour cannot be dismissed')
	expect_err(mut kept, Call{ op: 'key', key: .escape }, 'tour: this tour cannot be dismissed')
	assert snap(kept) == before
}

fn test_handle_key_maps_to_next_prev_and_dismiss() {
	mut t := make(TourConfig{}, five())
	t.start()!
	got5 := t.handle_key(.next)!
	assert got5.current_step_id == 'bye'
	got6 := t.handle_key(.prev)!
	assert got6.current_step_id == 'welcome'
	expect_err(mut t, Call{ op: 'key', key: .prev }, no_earlier)
	before := snap(t)
	for number in [-1, 3, 9] {
		expect_err(mut t, Call{ op: 'key', key: unsafe { TourKey(number) } }, 'tour: unknown key')
	}
	assert snap(t) == before
	got7 := t.handle_key(.escape)!
	assert got7.phase == .dismissed
	expect_err(mut t, Call{ op: 'key', key: .next }, not_active)
	mut zero := Tour{}
	for number in [3, 9] {
		expect_err(mut zero, Call{ op: 'key', key: unsafe { TourKey(number) } }, not_created)
	}
}

fn test_reset_returns_to_idle() {
	mut t := new_tour(TourConfig{ version: 3 }, five(), 2)!
	t.start()!
	t.next()!
	idle := t.reset(false)!
	assert idle.phase == .idle && idle.current_index == -1 && idle.visited_count == 0
	assert idle.seen_version == 2 && idle.should_auto_show
	assert !t.is_step_visited('welcome')!
	t.start()!
	t.dismiss()!
	got8 := t.reset(false)!
	assert got8.seen_version == 3
	got9 := t.reset(true)!
	assert got9.seen_version == 0
}

fn test_skip_passes_over_unmounted_skippable_steps() {
	mut t := make(TourConfig{}, five())
	t.set_anchors(['share_button'])!
	got10 := t.start()!
	assert got10.current_step_id == 'welcome'
	jumped := t.next()!
	assert jumped.current_step_id == 'share' && jumped.available_steps == 3 && jumped.can_go_prev
	got11 := t.prev()!
	assert got11.current_step_id == 'welcome'
	t.next()!
	got12 := t.next()!
	assert got12.current_step_id == 'bye'
	got13 := t.next()!
	assert got13.phase == .completed
	assert !t.is_step_visited('search')! && t.state().visited_count == 3

	mut late := make(TourConfig{}, [sp('a', 'x'), sp('b', 'y'), sp('c', '')])
	first := late.start()!
	assert first.current_step_id == 'c' && !first.can_go_prev
	expect_err(mut late, Call{ op: 'prev' }, no_earlier)

	mut blank := make(TourConfig{}, [sp('a', 'x'), sp('b', 'y')])
	waiting := blank.start()!
	assert waiting.phase == .paused && waiting.current_step_id == 'a' && waiting.visited_count == 0
	assert !waiting.can_go_next && !waiting.can_go_prev
	expect_err(mut blank, Call{ op: 'next' }, not_active)
	shown := blank.set_anchors(['y'])!
	assert shown.phase == .active && shown.current_step_id == 'b' && shown.visited_count == 1
}

fn test_unskippable_steps_pause_under_skip() {
	mut t := make(TourConfig{}, [sp('a', ''), fixed('b', 'x'), sp('c', '')])
	t.start()!
	held := t.next()!
	assert held.phase == .paused && held.current_step_id == 'b' && held.current_anchor_id == 'x'
	assert !held.can_go_next && held.can_go_prev && held.visited_count == 1
	expect_err(mut t, Call{ op: 'next' }, not_active)
	got14 := t.prev()!
	assert got14.current_step_id == 'a'
	got15 := t.jump_to('c')!
	assert got15.current_step_id == 'c'
	back := t.prev()!
	assert back.phase == .paused && back.current_step_id == 'b'
	got16 := t.jump_to('b')!
	assert got16.phase == .paused
	shown := t.set_anchors(['x'])!
	assert shown.phase == .active && shown.current_step_id == 'b' && shown.visited_count == 3

	mut first := make(TourConfig{}, [fixed('a', 'x'), sp('b', '')])
	start := first.start()!
	assert start.phase == .paused && start.current_index == 0
}

fn test_pause_policy_waits_for_each_anchor() {
	mut t := make(TourConfig{ missing_anchor: .pause }, five())
	t.start()!
	held := t.next()!
	assert held.phase == .paused && held.current_step_id == 'search' && held.visited_count == 1
	expect_err(mut t, Call{ op: 'next' }, not_active)
	shown := t.set_anchors(['search_box'])!
	assert shown.phase == .active && shown.current_step_id == 'search' && shown.visited_count == 2
	got17 := t.next()!
	assert got17.phase == .paused
	got18 := t.prev()!
	assert got18.current_step_id == 'search'
	got19 := t.jump_to('share')!
	assert got19.phase == .paused
	got20 := t.jump_to('bye')!
	assert got20.phase == .active
	got21 := t.next()!
	assert got21.phase == .completed

	mut single := make(TourConfig{ missing_anchor: .pause }, [sp('a', 'x'), sp('b', '')])
	got22 := single.start()!
	assert got22.phase == .paused
	got23 := single.set_anchors(['x'])!
	assert got23.phase == .active
	got24 := single.set_anchors([])!
	assert got24.phase == .paused
	assert single.state().current_step_id == 'a'
}

fn test_unmounting_the_current_anchor_moves_or_pauses() {
	mut t := make(TourConfig{}, five())
	t.set_anchors(['search_box', 'filter_bar', 'share_button'])!
	t.start()!
	t.next()!
	got25 := t.set_anchors(['filter_bar', 'share_button'])!
	assert got25.current_step_id == 'filter'
	got26 := t.set_anchors(['share_button'])!
	assert got26.current_step_id == 'share'
	got27 := t.set_anchors(['search_box'])!
	assert got27.current_step_id == 'bye'

	mut back := make(TourConfig{}, [sp('a', 'x'), sp('b', 'y'), sp('c', 'z')])
	back.set_anchors(['x', 'y', 'z'])!
	back.start()!
	back.jump_to('c')!
	got28 := back.set_anchors(['x'])!
	assert got28.current_step_id == 'a'
	empty := back.set_anchors([])!
	assert empty.phase == .paused && empty.current_step_id == 'a'
	got29 := back.set_anchors(['z'])!
	assert got29.current_step_id == 'c'

	mut held := make(TourConfig{}, [sp('a', ''), fixed('b', 'x')])
	held.set_anchors(['x'])!
	held.start()!
	held.next()!
	stays := held.set_anchors([])!
	assert stays.phase == .paused && stays.current_step_id == 'b'

	mut ahead := make(TourConfig{}, [sp('a', 'x'), fixed('b', 'y'), sp('c', '')])
	ahead.set_anchors(['x', 'y'])!
	ahead.start()!
	stop := ahead.set_anchors([])!
	assert stop.phase == .paused && stop.current_step_id == 'b'

	// Ahead comes first, even when that stop has no anchor and the step behind could be shown.
	mut both := make(TourConfig{}, [sp('a', ''), sp('b', 'x'), sp('c', 'z'), fixed('d', 'y')])
	both.set_anchors(['x'])!
	both.start()!
	both.next()!
	blocked := both.set_anchors([])!
	assert blocked.phase == .paused && blocked.current_step_id == 'd' && blocked.visited_count == 2

	mut behind := make(TourConfig{}, [sp('a', ''), fixed('b', 'x'), sp('c', 'y'), sp('d', 'z')])
	behind.set_anchors(['y'])!
	behind.start()!
	behind.jump_to('c')!
	earlier := behind.set_anchors([])!
	assert earlier.phase == .paused && earlier.current_step_id == 'b' && earlier.can_go_prev

	mut wait := make(TourConfig{ missing_anchor: .pause }, five())
	wait.set_anchors(['search_box'])!
	wait.start()!
	wait.next()!
	paused := wait.set_anchors(['share_button'])!
	assert paused.phase == .paused && paused.current_step_id == 'search'
}

fn test_start_resumes_or_restarts_a_paused_tour() {
	steps := [sp('a', ''), sp('b', ''), fixed('c', 'x'), sp('d', '')]
	mut resume := make(TourConfig{}, steps)
	resume.start()!
	resume.next()!
	got30 := resume.next()!
	assert got30.phase == .paused
	again := resume.start()!
	assert again.phase == .paused && again.current_step_id == 'c' && again.visited_count == 2
	mut restart := make(TourConfig{ resume_on_start: false }, steps)
	restart.start()!
	restart.next()!
	restart.next()!
	fresh := restart.start()!
	assert fresh.phase == .active && fresh.current_step_id == 'a' && fresh.visited_count == 1
	active := restart.next()!
	got31 := restart.start()!
	assert got31 == active
}

fn test_jump_to_moves_a_running_tour() {
	mut t := make(TourConfig{}, five())
	t.set_anchors(['search_box'])!
	expect_err(mut t, Call{ op: 'jump', step_id: 'search' }, not_running)
	t.start()!
	got32 := t.jump_to('search')!
	assert got32.current_index == 1
	before := snap(t)
	expect_err(mut t, Call{ op: 'jump', step_id: 'share' }, skipped_now)
	expect_err(mut t, Call{ op: 'jump', step_id: 'nope' }, unknown_step)
	expect_err(mut t, Call{ op: 'jump', step_id: '' }, bad_lookup)
	assert snap(t) == before
	got33 := t.jump_to('bye')!
	assert got33.current_index == 4
	got34 := t.jump_to('welcome')!
	assert got34.visited_count == 3

	mut fixed_tour := make(TourConfig{}, [sp('a', ''), fixed('b', 'x')])
	fixed_tour.start()!
	got35 := fixed_tour.jump_to('b')!
	assert got35.phase == .paused
	got36 := fixed_tour.jump_to('a')!
	assert got36.phase == .active
	mut wait := make(TourConfig{ missing_anchor: .pause }, five())
	wait.start()!
	got37 := wait.jump_to('share')!
	assert got37.phase == .paused
}

fn test_set_anchors_limits_and_duplicates() {
	mut t := make(TourConfig{}, five())
	mut most := []string{}
	for i in 0 .. max_anchors_limit {
		most << 'anchor${i}'
	}
	most[7] = 'share_button'
	got38 := t.set_anchors(most)!
	assert got38.available_steps == 3
	before := snap(t)
	most << 'search_box'
	expect_err(mut t, Call{ op: 'anchors', anchors: most }, 'tour: too many anchors')
	expect_err(mut t, Call{ op: 'anchors', anchors: ['search_box', ''] }, bad_anchor)
	expect_err(mut t, Call{ op: 'anchors', anchors: ['z'.repeat(max_id_len + 1)] }, bad_anchor)
	assert snap(t) == before
	twice := t.set_anchors(['search_box', 'search_box', 'z'.repeat(max_id_len)])!
	assert twice.available_steps == 3 && t.anchors == ['search_box', 'z'.repeat(max_id_len)]
	// The limit is on the length of the list, duplicates included.
	same := []string{len: max_anchors_limit + 1, init: 'share_button'}
	expect_err(mut t, Call{ op: 'anchors', anchors: same }, 'tour: too many anchors')
	t.set_anchors(same[1..])!
	assert t.anchors == ['share_button'] && t.state().available_steps == 3
	mut list := ['filter_bar']
	t.set_anchors(list)!
	list[0] = 'share_button'
	assert t.anchors == ['filter_bar'] && t.state().available_steps == 3
}

fn test_failed_calls_change_nothing() {
	mut t := make(TourConfig{ allow_dismiss: false }, [sp('a', ''), sp('b', 'x'), fixed('c', 'y')])
	t.set_anchors(['x'])!
	t.start()!
	t.next()!
	t.next()!
	assert t.state().phase == .paused && t.state().current_step_id == 'c'
	before := snap(t)
	for c in [Call{
		op: 'next'
	}, Call{
		op: 'dismiss'
	}, Call{
		op:  'key'
		key: .escape
	}, Call{
		op:      'jump'
		step_id: 'zz'
	}, Call{
		op:      'anchors'
		anchors: ['y', 'bad id']
	}] {
		msg := call_err(mut t, c)
		assert msg != ''
		assert snap(t) == before
	}
}

fn populated() Tour {
	mut base := make(TourConfig{}, five())
	base.set_anchors(['search_box', 'share_button']) or { panic(err) }
	base.start() or { panic(err) }
	base.next() or { panic(err) }
	return base
}

fn test_every_change_leaves_the_original_alone() {
	mut calls := every_call()
	calls << Call{
		op:      'anchors'
		anchors: []
	}
	calls << Call{
		op:      'jump'
		step_id: 'welcome'
	}
	calls << Call{
		op:    'reset'
		clear: false
	}
	for c in calls {
		base := populated()
		before := snap(base)
		mut twin := base
		_ = call_err(mut twin, c)
		assert snap(base) == before
		assert base.is_step_visited('search')! && !base.is_step_visited('share')!
	}
}

fn test_two_copies_that_move_stay_apart() {
	base := populated()
	before := snap(base)
	mut one := base
	mut two := base
	one.next()!
	two.set_anchors(['filter_bar'])!
	assert one.state().current_step_id == 'share' && one.state().visited_count == 3
	assert two.state().current_step_id == 'filter' && two.state().visited_count == 3
	assert !one.is_step_visited('filter')! && !two.is_step_visited('share')!
	assert snap(base) == before
}

// Rng is xorshift32, so every run sees the same operations.
struct Rng {
mut:
	s u32
}

fn (mut r Rng) below(n int) int {
	r.s ^= r.s << 13
	r.s ^= r.s >> 17
	r.s ^= r.s << 5
	return int(r.s % u32(n))
}

// Model restates the README rules with lists of the steps where the tour stops.
struct Model {
mut:
	ids       []string
	anchor_of []string
	must_stop []bool
	skip      bool
	can_close bool
	resume    bool
	version   u32
	seen      u32
	mounted   []string
	phase     string = 'idle'
	at        int    = -1
	shown     []bool
}

fn (m Model) up(i int) bool {
	return m.anchor_of[i] == '' || m.mounted.contains(m.anchor_of[i])
}

fn (m Model) up_count() int {
	mut count := 0
	for i in 0 .. m.ids.len {
		if m.up(i) {
			count++
		}
	}
	return count
}

fn (m Model) stops() []int {
	mut out := []int{}
	for i in 0 .. m.ids.len {
		if !m.skip || m.up(i) || m.must_stop[i] {
			out << i
		}
	}
	return out
}

fn (m Model) after(i int) int {
	for s in m.stops() {
		if s > i {
			return s
		}
	}
	return -1
}

fn (m Model) before(i int) int {
	mut found := -1
	for s in m.stops() {
		if s < i {
			found = s
		}
	}
	return found
}

fn (mut m Model) show_at(i int) {
	m.at = i
	if m.up(i) {
		m.phase = 'active'
		m.shown[i] = true
	} else {
		m.phase = 'paused'
	}
}

fn (mut m Model) refresh() {
	if m.up(m.at) {
		m.show_at(m.at)
	} else if m.skip && !m.must_stop[m.at] && m.after(m.at) >= 0 {
		m.show_at(m.after(m.at))
	} else if m.skip && !m.must_stop[m.at] && m.before(m.at) >= 0 {
		m.show_at(m.before(m.at))
	} else {
		m.phase = 'paused'
	}
}

fn (mut m Model) end(phase string) {
	m.phase = phase
	m.at = -1
	if m.version > m.seen {
		m.seen = m.version
	}
}

fn (m Model) running() bool {
	return m.phase == 'active' || m.phase == 'paused'
}

// apply returns whether the call should succeed, and changes the model only when it does.
fn (mut m Model) apply(c Call) bool {
	match c.op {
		'start' {
			if m.phase != 'active' && !(m.phase == 'paused' && m.resume) {
				m.shown = []bool{len: m.ids.len}
				list := m.stops()
				m.show_at(if list.len > 0 { list[0] } else { 0 })
			}
		}
		'next' {
			if m.phase != 'active' {
				return false
			}
			if m.after(m.at) < 0 {
				m.end('completed')
			} else {
				m.show_at(m.after(m.at))
			}
		}
		'prev' {
			if !m.running() || m.before(m.at) < 0 {
				return false
			}
			m.show_at(m.before(m.at))
		}
		'jump' {
			i := m.ids.index(c.step_id)
			if !m.running() || i < 0 || (m.skip && !m.up(i) && !m.must_stop[i]) {
				return false
			}
			m.show_at(i)
		}
		'dismiss' {
			if !m.can_close || !m.running() {
				return false
			}
			m.end('dismissed')
		}
		'key' {
			name := ['next', 'prev', 'dismiss']
			if int(c.key) < 0 || int(c.key) > 2 {
				return false
			}
			return m.apply(Call{ op: name[int(c.key)] })
		}
		'reset' {
			m.phase = 'idle'
			m.at = -1
			m.shown = []bool{len: m.ids.len}
			if c.clear {
				m.seen = 0
			}
		}
		else {
			if c.anchors.any(it == '' || it.contains(' ')) {
				return false
			}
			mut fresh := []string{}
			for a in c.anchors {
				if !fresh.contains(a) {
					fresh << a
				}
			}
			m.mounted = fresh
			if m.running() {
				m.refresh()
			}
		}
	}
	return true
}

fn (m Model) expected() TourState {
	phases := {
		'idle':      TourPhase.idle
		'active':    TourPhase.active
		'paused':    TourPhase.paused
		'completed': TourPhase.completed
		'dismissed': TourPhase.dismissed
	}
	running := m.running()
	return TourState{
		phase:             phases[m.phase]
		version:           m.version
		seen_version:      m.seen
		should_auto_show:  m.phase == 'idle' && m.seen < m.version
		current_index:     if running { m.at } else { -1 }
		current_step_id:   if running { m.ids[m.at] } else { '' }
		current_anchor_id: if running { m.anchor_of[m.at] } else { '' }
		total_steps:       m.ids.len
		available_steps:   m.up_count()
		visited_count:     m.shown.filter(it).len
		can_go_prev:       running && m.before(m.at) >= 0
		can_go_next:       m.phase == 'active'
	}
}

fn random_call(mut r Rng, m Model) Call {
	pool := ['p0', 'p1', 'p2', 'p3', 'p4']
	pick := r.below(100)
	if pick < 15 {
		return Call{
			op: 'start'
		}
	}
	if pick < 35 {
		return Call{
			op: 'next'
		}
	}
	if pick < 47 {
		return Call{
			op: 'prev'
		}
	}
	if pick < 57 {
		k := r.below(m.ids.len + 1)
		return Call{
			op:      'jump'
			step_id: if k < m.ids.len { m.ids[k] } else { 'missing' }
		}
	}
	if pick < 62 {
		return Call{
			op: 'dismiss'
		}
	}
	if pick < 72 {
		return Call{
			op:  'key'
			key: unsafe { TourKey(r.below(4)) }
		}
	}
	if pick < 77 {
		return Call{
			op:    'reset'
			clear: r.below(2) == 0
		}
	}
	mut list := []string{}
	// Drawn before the loop: the V 0.5.2 release evaluates a range bound on every pass, later builds once.
	count := r.below(5)
	for _ in 0 .. count {
		list << pool[r.below(pool.len)]
	}
	if r.below(12) == 0 {
		list << if r.below(2) == 0 { '' } else { 'bad id' }
	}
	return Call{
		op:      'anchors'
		anchors: list
	}
}

fn test_random_operations_match_a_reference_model() {
	mut r := Rng{
		s: 0x7f4a7c15
	}
	mut ops := 0
	mut failures := 0
	for _ in 0 .. 60 {
		n := 1 + r.below(6)
		mut steps := []StepSpec{}
		mut m := Model{
			skip:      r.below(3) != 0
			can_close: r.below(4) != 0
			resume:    r.below(2) == 0
			version:   u32(1 + r.below(3))
			seen:      u32(r.below(4))
			shown:     []bool{len: n}
		}
		for i in 0 .. n {
			anchor := if r.below(3) == 0 { '' } else { 'p${r.below(4)}' }
			skippable := r.below(4) != 0
			steps << StepSpec{
				id:        's${i}'
				anchor_id: anchor
				skippable: skippable
			}
			m.ids << 's${i}'
			m.anchor_of << anchor
			m.must_stop << !skippable
		}
		config := TourConfig{
			version:         m.version
			missing_anchor:  if m.skip { MissingAnchorPolicy.skip } else { .pause }
			allow_dismiss:   m.can_close
			resume_on_start: m.resume
		}
		mut t := new_tour(config, steps, m.seen)!
		for _ in 0 .. 120 {
			c := random_call(mut r, m)
			mut prev_probe := t
			mut next_probe := t
			prev_ok := call_err(mut prev_probe, Call{ op: 'prev' }) == ''
			next_ok := call_err(mut next_probe, Call{ op: 'next' }) == ''
			assert t.state().can_go_prev == prev_ok && t.state().can_go_next == next_ok
			before := snap(t)
			ok := m.apply(c)
			mut returned := TourState{}
			mut succeeded := true
			if result := run_call(mut t, c) {
				returned = result
			} else {
				succeeded = false
			}
			assert succeeded == ok, 'call ${c.op} ${c.step_id} ${c.anchors} ${int(c.key)}'
			if ok {
				assert returned == m.expected()
			} else {
				failures++
				assert snap(t) == before
			}
			assert t.state() == m.expected()
			for i, id in m.ids {
				assert t.is_step_visited(id)! == m.shown[i]
			}
			ops++
		}
	}
	assert ops == 7200 && failures > 100 && ops - failures > 1000
}
