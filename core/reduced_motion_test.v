@[has_globals]
module ui

import math

$if macos && !ui_custom_rendering ?&& !ui_headless ? {
	import macos
}

__global g_rm_test_events = []AnimationEvent{}

fn rm_test_event_handler(event AnimationEvent) {
	g_rm_test_events << event
}

fn rm_test_tile() Element {
	return view('rm_tile', rect(10, 20, 100, 40), BoxStyle{
		bg:      0x000000
		opacity: 1.0
	}, [])
}

fn rm_test_root(el Element) Element {
	return screen(0xffffff, [el])
}

fn rm_test_find(el Element, id string) Element {
	if el.id == id {
		return el
	}
	for child in el.children {
		found := rm_test_find(child, id)
		if found.id == id {
			return found
		}
	}
	return Element{}
}

fn rm_test_reset() {
	reset_widget_animations()
	clear_global_stylesheet()
	g_rm_test_events = []AnimationEvent{}
}

fn test_prefers_reduced_motion_media_query_parse_and_validation() {
	reduce_sheet := parse_stylesheet('@media (prefers-reduced-motion: reduce) { Button { background: #112233; } }')!
	assert reduce_sheet.rules.len == 1
	assert reduce_sheet.rules[0].media.len == 1
	assert reduce_sheet.rules[0].media[0].conditions == [
		MediaCondition{
			feature: 'prefers-reduced-motion'
			op:      ''
			value:   'reduce'
		},
	]

	no_pref_sheet := parse_stylesheet('@media (prefers-reduced-motion: no-preference) { Button { background: #445566; } }')!
	assert no_pref_sheet.rules[0].media[0].conditions == [
		MediaCondition{
			feature: 'prefers-reduced-motion'
			op:      ''
			value:   'no-preference'
		},
	]

	quoted := parse_stylesheet('@media (prefers-reduced-motion: "REDUCE"), not (prefers-reduced-motion: NO-PREFERENCE) { Button { background: #223344; } }')!
	assert quoted.rules[0].media.len == 2
	assert quoted.rules[0].media[0].conditions[0].value == 'reduce'
	assert quoted.rules[0].media[1].negate
	assert quoted.rules[0].media[1].conditions[0].value == 'no-preference'

	for invalid in [
		'@media (prefers-reduced-motion: none) { Button { background: red; } }',
		'@media (prefers-reduced-motion: always) { Button { background: red; } }',
		'@media (prefers-reduced-motion) { Button { background: red; } }',
		'@media (min-prefers-reduced-motion: reduce) { Button { background: red; } }',
		'@container (prefers-reduced-motion: reduce) { Button { background: red; } }',
	] {
		if _ := parse_stylesheet(invalid) {
			assert false, 'invalid reduced-motion query must fail: ${invalid}'
		}
	}

	// Hand-constructed conditions with unknown values fail closed.
	bogus := MediaQuery{
		conditions: [MediaCondition{
			feature: 'prefers-reduced-motion'
			value:   'invalid'
		}]
	}
	assert !media_query_matches(bogus, StyleQueryEnv{ reduced_motion: true })
	assert !media_query_matches(bogus, StyleQueryEnv{ reduced_motion: false })
	// So do an operator the parser refuses and a bad value under `not`.
	min_op := MediaQuery{
		conditions: [MediaCondition{
			feature: 'prefers-reduced-motion'
			op:      'min'
			value:   'reduce'
		}]
	}
	assert !media_query_matches(min_op, StyleQueryEnv{ reduced_motion: true })
	negated := MediaQuery{
		negate:     true
		conditions: [MediaCondition{
			feature: 'prefers-reduced-motion'
			value:   'invalid'
		}]
	}
	assert !media_query_matches(negated, StyleQueryEnv{ reduced_motion: true })
	assert !media_query_matches(negated, StyleQueryEnv{ reduced_motion: false })
}

fn test_prefers_reduced_motion_media_query_matches_env_and_policy() {
	previous := reduced_motion_policy()
	defer {
		set_reduced_motion_policy(previous)
	}

	sheet := parse_stylesheet('
		@media (prefers-reduced-motion: reduce) { Button { background: #111111; } }
		@media (prefers-reduced-motion: no-preference) { Button { background: #222222; } }
	')!
	reduced_env := StyleQueryEnv{
		width:          800
		height:         600
		reduced_motion: true
	}
	full_env := StyleQueryEnv{
		width:          800
		height:         600
		reduced_motion: false
	}
	assert media_list_matches(sheet.rules[0].media, reduced_env)
	assert !media_list_matches(sheet.rules[0].media, full_env)
	assert !media_list_matches(sheet.rules[1].media, reduced_env)
	assert media_list_matches(sheet.rules[1].media, full_env)

	btn := Element{
		kind:    .button
		id:      'btn'
		enabled: true
	}
	root := view('root', rect(0, 0, 200, 100), BoxStyle{}, [btn])

	set_reduced_motion_policy(.allow)
	assert !stylesheet_query_env(false, 1.0).reduced_motion
	assert apply_stylesheet(root, sheet, StyleMatchEnv{}).children[0].box.bg == 0x222222

	set_reduced_motion_policy(.reduce_instant)
	assert stylesheet_query_env(false, 1.0).reduced_motion
	assert apply_stylesheet(root, sheet, StyleMatchEnv{}).children[0].box.bg == 0x111111

	set_reduced_motion_policy(.reduce_crossfade)
	assert stylesheet_query_env(false, 1.0).reduced_motion
	assert apply_stylesheet(root, sheet, StyleMatchEnv{}).children[0].box.bg == 0x111111
}

fn test_reduced_motion_policy_overrides_and_system_query() {
	previous := reduced_motion_policy()
	defer {
		set_reduced_motion_policy(previous)
	}

	assert previous == .follow_system
	sys := system_reduced_motion()
	assert effective_reduced_motion() == sys

	set_reduced_motion_policy(.allow)
	assert reduced_motion_policy() == .allow
	assert !effective_reduced_motion()

	set_reduced_motion_policy(.reduce_instant)
	assert reduced_motion_policy() == .reduce_instant
	assert effective_reduced_motion()

	set_reduced_motion_policy(.reduce_crossfade)
	assert reduced_motion_policy() == .reduce_crossfade
	assert effective_reduced_motion()

	set_reduced_motion_policy(.follow_system)
	assert reduced_motion_policy() == .follow_system
	assert effective_reduced_motion() == sys
}

fn test_reduce_instant_snaps_imperative_animation_and_fires_complete() {
	previous := reduced_motion_policy()
	defer {
		set_reduced_motion_policy(previous)
		rm_test_reset()
	}

	set_reduced_motion_policy(.reduce_instant)
	rm_test_reset()
	root := rm_test_root(rm_test_tile())
	move := animation(AnimationConfig{
		duration: 2.0
		delay:    0.5
		x:        110
		y:        120
		width:    240
		rotation: 90
		on_event: rm_test_event_handler
	})
	start_widget_animation_at('rm_tile', move, 1_000, false)

	// Frame 1 lands on the final state and delivers complete immediately.
	frame1 := rm_test_find(apply_widget_animations_at(root, 1_000), 'rm_tile')
	assert frame1.frame.x == 110
	assert frame1.frame.y == 120
	assert frame1.frame.width == 240
	assert frame1.rotation == 90
	assert animation_info('rm_tile').status == .completed
	assert animation_info('rm_tile').progress == 1.0
	assert !custom_animations_need_frame(root)
	assert g_rm_test_events.map(it.kind) == [.start, .progress, .complete]
	assert g_rm_test_events.last().progress == 1.0

	// Subsequent frames keep the retained target without refiring complete.
	frame2 := rm_test_find(apply_widget_animations_at(root, 1_016), 'rm_tile')
	assert frame2.frame.x == 110
	assert g_rm_test_events.filter(it.kind == .complete).len == 1

	// Repeating animations also snap and complete instead of looping forever.
	rm_test_reset()
	repeating := animation(AnimationConfig{
		duration: 1.0
		x:        150
		repeat:   true
		on_event: rm_test_event_handler
	})
	start_widget_animation_at('rm_tile', repeating, 2_000, false)
	snapped_rep := rm_test_find(apply_widget_animations_at(root, 2_000), 'rm_tile')
	assert snapped_rep.frame.x == 150
	assert animation_info('rm_tile').status == .completed
	assert !animations_need_frames(2_000)
	assert g_rm_test_events.filter(it.kind == .complete).len == 1

	// Sequence and parallel compounds snap to their full terminal state.
	rm_test_reset()
	step1 := animation(AnimationConfig{ duration: 1.0, x: 110 })
	step2 := animation(AnimationConfig{ duration: 1.0, y: 120 })
	seq := (step1 + step2).with_event_handler(rm_test_event_handler)
	start_widget_animation_at('rm_tile', seq, 3_000, false)
	snapped_seq := rm_test_find(apply_widget_animations_at(root, 3_000), 'rm_tile')
	assert snapped_seq.frame.x == 110
	assert snapped_seq.frame.y == 120
	assert g_rm_test_events.filter(it.kind == .complete).len == 1

	// Non-retaining fill_mode still fires start and complete once and reverts.
	rm_test_reset()
	non_retaining := animation(AnimationConfig{
		duration:  1.0
		fill_mode: 'none'
		x:         200
		on_event:  rm_test_event_handler
	})
	start_widget_animation_at('rm_tile', non_retaining, 4_000, false)
	reverted := rm_test_find(apply_widget_animations_at(root, 4_000), 'rm_tile')
	assert reverted.frame.x == 10
	assert animation_info('rm_tile').status == .idle
	assert g_rm_test_events.filter(it.kind == .start).len == 1
	assert g_rm_test_events.filter(it.kind == .complete).len == 1
}

fn test_reduce_crossfade_snaps_motion_and_clamps_opacity_to_120ms() {
	previous := reduced_motion_policy()
	defer {
		set_reduced_motion_policy(previous)
		rm_test_reset()
	}

	set_reduced_motion_policy(.reduce_crossfade)
	root := rm_test_root(rm_test_tile())

	// Positional/transform animations snap immediately even under crossfade.
	rm_test_reset()
	move := animation(AnimationConfig{
		duration: 1.0
		x:        110
		rotation: 45
		on_event: rm_test_event_handler
	})
	start_widget_animation_at('rm_tile', move, 1_000, false)
	snapped := rm_test_find(apply_widget_animations_at(root, 1_000), 'rm_tile')
	assert snapped.frame.x == 110
	assert snapped.rotation == 45
	assert animation_info('rm_tile').status == .completed
	assert g_rm_test_events.last().kind == .complete

	// Mixed motion + opacity animations also snap so geometry never drifts.
	rm_test_reset()
	mixed := animation(AnimationConfig{
		duration:   1.0
		x:          90
		properties: [animation_number_property('box.opacity', 0.2)]
		on_event:   rm_test_event_handler
	})
	start_widget_animation_at('rm_tile', mixed, 1_000, false)
	snapped_mixed := rm_test_find(apply_widget_animations_at(root, 1_000), 'rm_tile')
	assert snapped_mixed.frame.x == 90
	assert math.close(snapped_mixed.box.opacity, 0.2)
	assert animation_info('rm_tile').status == .completed

	// Opacity-only crossfades clamp duration to <= 120 ms and finish cleanly.
	rm_test_reset()
	fade := animation(AnimationConfig{
		duration:   1.0
		properties: [animation_number_property('box.opacity', 0.2)]
		on_event:   rm_test_event_handler
	})
	start_widget_animation_at('rm_tile', fade, 1_000, false)
	// The frame driver stops once the clamped crossfade is over, not after 1 s.
	assert animations_need_frames(1_150)
	assert !animations_need_frames(1_200)
	at_start := rm_test_find(apply_widget_animations_at(root, 1_000), 'rm_tile')
	assert math.close(at_start.box.opacity, 1.0)
	assert animation_info('rm_tile').status == .running
	assert custom_animations_need_frame(root)

	at_mid := rm_test_find(apply_widget_animations_at(root, 1_060), 'rm_tile')
	assert math.close(at_mid.box.opacity, 0.6)
	assert math.close(animation_info('rm_tile').progress, 0.5)
	assert animation_info('rm_tile').status == .running

	at_end := rm_test_find(apply_widget_animations_at(root, 1_120), 'rm_tile')
	assert math.close(at_end.box.opacity, 0.2)
	assert animation_info('rm_tile').status == .completed
	assert !custom_animations_need_frame(root)
	assert g_rm_test_events.filter(it.kind == .complete).len == 1

	// Opacity fades already shorter than 120 ms keep their shorter duration.
	rm_test_reset()
	short_fade := animation(AnimationConfig{
		duration:   0.05
		properties: [animation_number_property('box.opacity', 0.0)]
		on_event:   rm_test_event_handler
	})
	start_widget_animation_at('rm_tile', short_fade, 2_000, false)
	short_mid := rm_test_find(apply_widget_animations_at(root, 2_025), 'rm_tile')
	assert math.close(short_mid.box.opacity, 0.5)
	short_end := rm_test_find(apply_widget_animations_at(root, 2_050), 'rm_tile')
	assert math.close(short_end.box.opacity, 0.0)
	assert animation_info('rm_tile').status == .completed

	// Repeating opacity crossfades complete once instead of flashing forever.
	rm_test_reset()
	rep_fade := animation(AnimationConfig{
		duration:   1.0
		repeat:     true
		properties: [animation_number_property('box.opacity', 0.2)]
		on_event:   rm_test_event_handler
	})
	start_widget_animation_at('rm_tile', rep_fade, 3_000, false)
	rep_end := rm_test_find(apply_widget_animations_at(root, 3_120), 'rm_tile')
	assert math.close(rep_end.box.opacity, 0.2)
	assert animation_info('rm_tile').status == .completed
	assert g_rm_test_events.filter(it.kind == .complete).len == 1
}

fn test_allow_policy_preserves_full_animation_duration() {
	previous := reduced_motion_policy()
	defer {
		set_reduced_motion_policy(previous)
		rm_test_reset()
	}

	set_reduced_motion_policy(.allow)
	rm_test_reset()
	root := rm_test_root(rm_test_tile())
	start_widget_animation_at('rm_tile', animation(AnimationConfig{
		duration: 1.0
		x:        110
	}), 1_000, false)
	mid := rm_test_find(apply_widget_animations_at(root, 1_500), 'rm_tile')
	assert mid.frame.x == 60
	assert animation_info('rm_tile').status == .running
	end := rm_test_find(apply_widget_animations_at(root, 2_000), 'rm_tile')
	assert end.frame.x == 110
	assert animation_info('rm_tile').status == .completed
}

fn test_stylesheet_transitions_and_keyframes_respect_reduced_motion() {
	previous := reduced_motion_policy()
	defer {
		set_reduced_motion_policy(previous)
		rm_test_reset()
	}

	// Transitions under .reduce_instant snap immediately with no pending runs.
	set_reduced_motion_policy(.reduce_instant)
	rm_test_reset()
	set_global_stylesheet(parse_stylesheet('
		View { transition: x 1s linear, opacity 1s linear; }
		View.active { opacity: 0.2; }
	')!)
	el1 := view('target', rect(0, 0, 100, 40), BoxStyle{ opacity: 1.0 }, [])
	s1 := apply_stylesheet(el1, global_stylesheet(), StyleMatchEnv{})
	style_animation_drive_at(s1, 0)
	el2 := with_classes(view('target', rect(100, 0, 100, 40), BoxStyle{}, []), 'active')
	s2 := apply_stylesheet(el2, global_stylesheet(), StyleMatchEnv{})
	style_animation_drive_at(s2, 0)
	snapped_tr := apply_widget_animations_at(s2, 0)
	assert snapped_tr.frame.x == 100
	assert math.close(snapped_tr.box.opacity, 0.2)
	assert !custom_animations_need_frame(s2)

	// Transitions under .reduce_crossfade snap x and clamp opacity to 120 ms.
	set_reduced_motion_policy(.reduce_crossfade)
	rm_test_reset()
	set_global_stylesheet(parse_stylesheet('
		View { transition: x 1s linear, opacity 1s linear; }
		View.active { opacity: 0.2; }
	')!)
	s1_cf := apply_stylesheet(el1, global_stylesheet(), StyleMatchEnv{})
	style_animation_drive_at(s1_cf, 0)
	s2_cf := apply_stylesheet(el2, global_stylesheet(), StyleMatchEnv{})
	style_animation_drive_at(s2_cf, 0)
	assert animations_need_frames(150)
	assert !animations_need_frames(200)
	cf_mid := apply_widget_animations_at(s2_cf, 60)
	assert cf_mid.frame.x == 100
	assert math.close(cf_mid.box.opacity, 0.6)
	assert custom_animations_need_frame(s2_cf)
	cf_end := apply_widget_animations_at(s2_cf, 120)
	assert math.close(cf_end.box.opacity, 0.2)
	assert !custom_animations_need_frame(s2_cf)

	// Positional keyframes snap to their final frame under both reduced policies.
	for policy in [ReducedMotionPolicy.reduce_instant, .reduce_crossfade] {
		set_reduced_motion_policy(policy)
		rm_test_reset()
		set_global_stylesheet(parse_stylesheet('
			@keyframes slide { from { x: 0; } to { x: 100; } }
			View { animation: slide 1s linear forwards; }
		')!)
		kf_el := apply_stylesheet(view('target', rect(0, 0, 100, 40), BoxStyle{}, []),
			global_stylesheet(), StyleMatchEnv{})
		style_animation_drive_at(kf_el, 0)
		// A snapped keyframe asks the frame driver for no frames at all.
		assert !animations_need_frames(0)
		kf_out := apply_widget_animations_at(kf_el, 0)
		assert kf_out.frame.x == 100
		assert !custom_animations_need_frame(kf_el)
	}

	// Infinite decorative keyframes stop cleanly under reduced motion.
	set_reduced_motion_policy(.reduce_instant)
	rm_test_reset()
	set_global_stylesheet(parse_stylesheet('
		@keyframes spin { from { rotation: 0; } to { rotation: 360; } }
		View { animation: spin 1s linear infinite; }
	')!)
	spin_el := apply_stylesheet(view('target', rect(0, 0, 100, 40), BoxStyle{}, []),
		global_stylesheet(), StyleMatchEnv{})
	style_animation_drive_at(spin_el, 0)
	assert !animations_need_frames(0)
	spin_out := apply_widget_animations_at(spin_el, 0)
	assert spin_out.rotation == 0
	assert !custom_animations_need_frame(spin_el)

	// Opacity-only keyframes crossfade over <= 120 ms under .reduce_crossfade.
	set_reduced_motion_policy(.reduce_crossfade)
	rm_test_reset()
	set_global_stylesheet(parse_stylesheet('
		@keyframes fade { from { opacity: 0; } to { opacity: 1; } }
		View { animation: fade 1s linear forwards; }
	')!)
	fade_el := apply_stylesheet(view('target', rect(0, 0, 100, 40), BoxStyle{}, []),
		global_stylesheet(), StyleMatchEnv{})
	style_animation_drive_at(fade_el, 0)
	assert animations_need_frames(150)
	assert !animations_need_frames(200)
	assert math.close(apply_widget_animations_at(fade_el, 0).box.opacity, 0.0)
	assert math.close(apply_widget_animations_at(fade_el, 60).box.opacity, 0.5)
	assert math.close(apply_widget_animations_at(fade_el, 120).box.opacity, 1.0)
	assert !custom_animations_need_frame(fade_el)
}

fn rm_test_keyframe_run(property string, spec StyleAnimation) StyleKeyframeRun {
	return StyleKeyframeRun{
		name:   spec.name
		tracks: [StyleKeyframeTrack{
			property: property
		}]
		spec:   spec
	}
}

fn test_reduced_keyframes_keep_full_motion_end_and_paused_pose() {
	// A crossfade fades directly from the start pose to the full-motion final
	// pose within 120 ms, so it reaches the same end state without replaying
	// multiple cycles.
	for count in [2.0, 1.5] {
		run := rm_test_keyframe_run('box.opacity', StyleAnimation{
			name:            'blink'
			duration:        0.3
			iteration_count: count
			direction:       'alternate'
			fill_mode:       'forwards'
		})
		full, _, full_done := style_keyframe_position(run, 10_000, .full)
		assert full_done
		assert math.close(full, if count == 2.0 { 0.0 } else { 0.5 })
		early, _, early_done := style_keyframe_position(run, 60, .crossfade)
		assert !early_done
		assert math.close(early, if count == 2.0 { 0.0 } else { 0.25 })
		faded, faded_on, faded_done := style_keyframe_position(run, 130, .crossfade)
		assert faded_on && faded_done
		assert math.close(faded, full)
	}

	// Seven retained iterations of a 1 s fade end at 120 ms, and two of a 0.1 s
	// fade are cut to 120 ms too, since 0.2 s is longer than 120 ms.
	seven := rm_test_keyframe_run('box.opacity', StyleAnimation{
		name:            'blink'
		duration:        1
		iteration_count: 7
		fill_mode:       'forwards'
	})
	_, seven_mid_on, seven_mid_done := style_keyframe_position(seven, 60, .crossfade)
	_, seven_on, seven_done := style_keyframe_position(seven, 120, .crossfade)
	pair := rm_test_keyframe_run('box.opacity', StyleAnimation{
		name:            'blink'
		duration:        0.1
		iteration_count: 2
		fill_mode:       'forwards'
	})
	_, pair_mid_on, pair_mid_done := style_keyframe_position(pair, 60, .crossfade)
	_, pair_on, pair_done := style_keyframe_position(pair, 120, .crossfade)
	assert seven_mid_on && !seven_mid_done && seven_done && seven_on
	assert pair_mid_on && !pair_mid_done && pair_done && pair_on
	// Non-retaining opacity keyframes snap immediately so they never flash and revert.
	non_ret := rm_test_keyframe_run('box.opacity', StyleAnimation{
		name:            'blink'
		duration:        1
		iteration_count: 7
	})
	_, non_ret_on, non_ret_done := style_keyframe_position(non_ret, 0, .crossfade)
	assert non_ret_done && !non_ret_on

	// A fade paused under crossfade holds the pose it showed at 60 ms even if
	// full motion is later allowed.
	mut paused := rm_test_keyframe_run('box.opacity', StyleAnimation{
		name:      'fade'
		duration:  1
		fill_mode: 'forwards'
	})
	shown, _, _ := style_keyframe_position(paused, 60, .crossfade)
	assert math.close(shown, 0.5)
	paused.paused = true
	paused.paused_at = 60
	paused.pause_mode = .crossfade
	held, held_on, held_done := style_keyframe_position(paused, 5_000, .crossfade)
	assert held == shown && held_on && !held_done
	restored, restored_on, restored_done := style_keyframe_position(paused, 5_000, .full)
	assert restored == shown && restored_on && !restored_done
}

fn rm_test_styled(classes ...string) Element {
	return apply_stylesheet(with_classes(view('target', rect(0, 0, 100, 40), BoxStyle{},
		[]), ...classes), global_stylesheet(), StyleMatchEnv{})
}

fn test_paused_keyframes_hold_the_pose_they_showed() {
	previous := reduced_motion_policy()
	defer {
		set_reduced_motion_policy(previous)
		rm_test_reset()
	}
	sheet := parse_stylesheet('
		@keyframes slide { from { x: 0; } to { x: 100; } }
		View { animation: slide 1s linear infinite forwards; }
		View.held { animation: slide 1s linear infinite forwards paused; }
		View.once { animation: slide 1s linear forwards; }
		View.stopped { animation: slide 1s linear forwards paused; }
	')!

	// A run paused before it played holds its first frame under every policy.
	for policy in [ReducedMotionPolicy.allow, .reduce_instant, .reduce_crossfade] {
		set_reduced_motion_policy(policy)
		rm_test_reset()
		set_global_stylesheet(sheet)
		style_animation_drive_at(rm_test_styled('held'), 0)
		assert apply_widget_animations_at(rm_test_styled('held'), 500).frame.x == 0
		style_animation_drive_at(rm_test_styled(), 500)
		expected := if policy == .allow { 0 } else { 100 }
		assert apply_widget_animations_at(rm_test_styled(), 500).frame.x == expected
	}

	// An infinite run that reduced motion shows at its end stays there when
	// it pauses.
	set_reduced_motion_policy(.reduce_instant)
	rm_test_reset()
	set_global_stylesheet(sheet)
	style_animation_drive_at(rm_test_styled(), 0)
	assert apply_widget_animations_at(rm_test_styled(), 0).frame.x == 100
	style_animation_drive_at(rm_test_styled('held'), 250)
	assert apply_widget_animations_at(rm_test_styled('held'), 250).frame.x == 100

	// A run paused under full motion keeps its pose when motion is reduced.
	set_reduced_motion_policy(.allow)
	rm_test_reset()
	set_global_stylesheet(sheet)
	style_animation_drive_at(rm_test_styled('once'), 0)
	style_animation_drive_at(rm_test_styled('stopped'), 250)
	assert apply_widget_animations_at(rm_test_styled('stopped'), 250).frame.x == 25
	set_reduced_motion_policy(.reduce_instant)
	style_animation_drive_at(rm_test_styled('stopped'), 500)
	assert apply_widget_animations_at(rm_test_styled('stopped'), 500).frame.x == 25

	// A crossfade paused under .reduce_crossfade keeps its 60 ms pose when full
	// motion is restored.
	fade_sheet := parse_stylesheet('
		@keyframes fade { from { opacity: 0; } to { opacity: 1; } }
		View { animation: fade 1s linear forwards; }
		View.paused { animation: fade 1s linear forwards paused; }
	')!
	set_reduced_motion_policy(.reduce_crossfade)
	rm_test_reset()
	set_global_stylesheet(fade_sheet)
	style_animation_drive_at(rm_test_styled(), 0)
	style_animation_drive_at(rm_test_styled('paused'), 60)
	at_pause := apply_widget_animations_at(rm_test_styled('paused'), 60).box.opacity
	assert math.close(at_pause, 0.5)
	set_reduced_motion_policy(.allow)
	style_animation_drive_at(rm_test_styled('paused'), 5_000)
	assert math.close(apply_widget_animations_at(rm_test_styled('paused'), 5_000).box.opacity, at_pause)
}

fn test_allowing_motion_again_keeps_reduced_keyframe_ends() {
	previous := reduced_motion_policy()
	defer {
		set_reduced_motion_policy(previous)
		rm_test_reset()
	}

	set_reduced_motion_policy(.reduce_instant)
	rm_test_reset()
	set_global_stylesheet(parse_stylesheet('
		@keyframes slide { from { x: 0; } to { x: 100; } }
		@keyframes spin { from { rotation: 0; } to { rotation: 360; } }
		View { animation: slide 1s linear forwards, spin 1s linear infinite; }
		View.slow { animation: slide 2s linear forwards; }
	')!)
	el := apply_stylesheet(view('target', rect(0, 0, 100, 40), BoxStyle{}, []), global_stylesheet(),
		StyleMatchEnv{})
	style_animation_drive_at(el, 0)
	snapped := apply_widget_animations_at(el, 0)
	assert snapped.frame.x == 100
	assert snapped.rotation == 0
	assert !animations_need_frames(100)

	runtime := g_animation_runtime
	runtime.mutex.lock()
	prev_cb := runtime.refresh_callback
	prev_drive := runtime.drive_frames
	runtime.mutex.unlock()
	configure_animation_driver(rm_test_count_refresh, true)
	defer {
		configure_animation_driver(prev_cb, prev_drive)
	}

	// The finished run stays at its end once motion is allowed; the infinite
	// one plays on its own clock and restarts the frame driver.
	set_reduced_motion_policy(.allow)
	style_animation_drive_at(el, 250)
	assert animations_need_frames(250)
	runtime.mutex.lock()
	driver_up := runtime.driver_running
	runtime.mutex.unlock()
	assert driver_up
	resumed := apply_widget_animations_at(el, 250)
	assert resumed.frame.x == 100
	assert math.close(resumed.rotation, 90)

	// A changed animation clears that, as it clears finished, and keeps its clock.
	longer := apply_stylesheet(with_classes(view('target', rect(0, 0, 100, 40), BoxStyle{},
		[]), 'slow'), global_stylesheet(), StyleMatchEnv{})
	style_animation_drive_at(longer, 500)
	assert apply_widget_animations_at(longer, 500).frame.x == 25
}

fn rm_test_probe_linear(t f64) f64 {
	return t
}

fn rm_test_probe_middle(t f64) f64 {
	if t > 0.25 && t < 0.5 {
		return 0.25 + 4 * (t - 0.25) * (t - 0.25)
	}
	return t
}

__global g_rm_test_easing_calls = 0

fn rm_test_counting_easing(t f64) f64 {
	g_rm_test_easing_calls++
	return t
}

fn test_allowing_motion_again_keeps_reduced_cubic_bezier_ends() {
	previous := reduced_motion_policy()
	defer {
		set_reduced_motion_policy(previous)
		rm_test_reset()
	}
	for policy in [ReducedMotionPolicy.reduce_instant, .reduce_crossfade] {
		for curve in ['cubic-bezier(0.4, 0, 0.2, 1)', 'cubic-bezier(0.68, -0.55, 0.27, 1.55)'] {
			set_reduced_motion_policy(policy)
			rm_test_reset()
			set_global_stylesheet(parse_stylesheet('
				@keyframes s { from { x: 0; } to { x: 100; } }
				View { animation: s 10s ${curve} forwards; }
				View.other { animation: s 10s cubic-bezier(0.1, 0.9, 0.2, 1) forwards; }
			')!)
			el0 := rm_test_styled()
			style_animation_drive_at(el0, 0)
			assert apply_widget_animations_at(el0, 0).frame.x == 100
			// Rebuilding the same cubic-bezier rule after .allow returns must keep x=100.
			set_reduced_motion_policy(.allow)
			el1 := rm_test_styled()
			style_animation_drive_at(el1, 1_100)
			assert !animations_need_frames(1_100)
			assert apply_widget_animations_at(el1, 1_100).frame.x == 100
			el2 := rm_test_styled()
			style_animation_drive_at(el2, 5_000)
			assert !animations_need_frames(5_000)
			assert apply_widget_animations_at(el2, 5_000).frame.x == 100
			// Switching to a genuinely different cubic-bezier curve clears ended_early.
			other := rm_test_styled('other')
			style_animation_drive_at(other, 5_000)
			assert animations_need_frames(5_000)
			assert apply_widget_animations_at(other, 5_000).frame.x < 100
		}
	}

	// Tiny control-point delta (2e-9) on CSS cubic-bezier is detected by exact parameter equality.
	set_reduced_motion_policy(.reduce_instant)
	rm_test_reset()
	set_global_stylesheet(parse_stylesheet('
		@keyframes s { from { x: 0; } to { x: 100; } }
		View { animation: s 1s cubic-bezier(0.4, 0, 0.2, 1) forwards; }
		View.nudged { animation: s 1s cubic-bezier(0.4, 0.000000002, 0.2, 1) forwards; }
	')!)
	style_animation_drive_at(rm_test_styled(), 0)
	assert apply_widget_animations_at(rm_test_styled(), 0).frame.x == 100
	set_reduced_motion_policy(.allow)
	nudged := rm_test_styled('nudged')
	style_animation_drive_at(nudged, 375)
	assert animations_need_frames(375)
	assert apply_widget_animations_at(nudged, 375).frame.x < 100

	// Custom easing callbacks compare by identity without invoking the callback.
	set_reduced_motion_policy(.reduce_instant)
	rm_test_reset()
	set_global_stylesheet(parse_stylesheet('
		@keyframes s { from { x: 0; } to { x: 100; } }
		View { animation: s 1s linear forwards; }
	')!)
	mut a := rm_test_styled()
	a.style_animations[0].timing_fn = rm_test_probe_linear
	style_animation_drive_at(a, 0)
	assert apply_widget_animations_at(a, 0).frame.x == 100
	set_reduced_motion_policy(.allow)
	mut b := rm_test_styled()
	b.style_animations[0].timing_fn = rm_test_probe_middle
	style_animation_drive_at(b, 375)
	assert math.close(apply_widget_animations_at(b, 375).frame.x, 31.25)
	assert animations_need_frames(375)

	// Replacing a delayed easing callback must not invoke it during the delay.
	rm_test_reset()
	set_global_stylesheet(parse_stylesheet('
		@keyframes s { from { x: 0; } to { x: 100; } }
		View { animation: s 1s linear 2s forwards; }
	')!)
	g_rm_test_easing_calls = 0
	mut d1 := rm_test_styled()
	d1.style_animations[0].timing_fn = rm_test_probe_linear
	style_animation_drive_at(d1, 0)
	mut d2 := rm_test_styled()
	d2.style_animations[0].timing_fn = rm_test_counting_easing
	style_animation_drive_at(d2, 500)
	assert g_rm_test_easing_calls == 0

	// Overwriting a parsed cubic-bezier's timing_fn with a custom callback is also detected.
	set_reduced_motion_policy(.reduce_instant)
	rm_test_reset()
	set_global_stylesheet(parse_stylesheet('
		@keyframes s { from { x: 0; } to { x: 100; } }
		View { animation: s 1s cubic-bezier(0.4, 0, 0.2, 1) forwards; }
	')!)
	style_animation_drive_at(rm_test_styled(), 0)
	assert apply_widget_animations_at(rm_test_styled(), 0).frame.x == 100
	set_reduced_motion_policy(.allow)
	mut overridden := rm_test_styled()
	overridden.style_animations[0].timing_fn = rm_test_probe_middle
	style_animation_drive_at(overridden, 375)
	assert math.close(apply_widget_animations_at(overridden, 375).frame.x, 31.25)
	assert animations_need_frames(375)

	// Equivalent signed-zero CSS cubic-bezier curves (0 vs -0) stay equal and do not rewind.
	for mask in 1 .. 16 {
		p0 := if (mask & 1) != 0 { '-0' } else { '0' }
		p1 := if (mask & 2) != 0 { '-0' } else { '0' }
		p2 := if (mask & 4) != 0 { '-0' } else { '0' }
		p3 := if (mask & 8) != 0 { '-0' } else { '0' }
		set_reduced_motion_policy(.reduce_instant)
		rm_test_reset()
		set_global_stylesheet(parse_stylesheet('
			@keyframes s { from { x: 0; } to { x: 100; } }
			View { animation: s 1s cubic-bezier(0, 0, 0, 0) forwards; }
			View.neg { animation: s 1s cubic-bezier(${p0}, ${p1}, ${p2}, ${p3}) forwards; }
		')!)
		style_animation_drive_at(rm_test_styled(), 0)
		assert apply_widget_animations_at(rm_test_styled(), 0).frame.x == 100
		set_reduced_motion_policy(.allow)
		neg := rm_test_styled('neg')
		style_animation_drive_at(neg, 375)
		assert apply_widget_animations_at(neg, 375).frame.x == 100
		assert !animations_need_frames(375)
	}
	set_reduced_motion_policy(.reduce_instant)
	rm_test_reset()
	set_global_stylesheet(parse_stylesheet('
		@keyframes s { from { x: 0; } to { x: 100; } }
		View { animation: s 1s cubic-bezier(0.4, 0, 0.2, 1) forwards; }
		View.neg { animation: s 1s cubic-bezier(0.4, -0, 0.2, 1) forwards; }
	')!)
	style_animation_drive_at(rm_test_styled(), 0)
	assert apply_widget_animations_at(rm_test_styled(), 0).frame.x == 100
	set_reduced_motion_policy(.allow)
	neg_std := rm_test_styled('neg')
	style_animation_drive_at(neg_std, 375)
	assert apply_widget_animations_at(neg_std, 375).frame.x == 100
	assert !animations_need_frames(375)
}

fn test_play_state_change_keeps_reduced_keyframe_ends() {
	previous := reduced_motion_policy()
	defer {
		set_reduced_motion_policy(previous)
		rm_test_reset()
	}
	slide_sheet := parse_stylesheet('
		@keyframes slide { from { x: 0; } to { x: 100; } }
		View { animation: slide 1s linear forwards; }
		View.paused { animation: slide 1s linear forwards paused; }
	')!
	for policy in [ReducedMotionPolicy.reduce_instant, .reduce_crossfade] {
		// Pause after .allow returns: finished reduced run stays at 100.
		set_reduced_motion_policy(policy)
		rm_test_reset()
		set_global_stylesheet(slide_sheet)
		style_animation_drive_at(rm_test_styled(), 0)
		assert apply_widget_animations_at(rm_test_styled(), 0).frame.x == 100
		set_reduced_motion_policy(.allow)
		style_animation_drive_at(rm_test_styled(), 250)
		style_animation_drive_at(rm_test_styled('paused'), 300)
		assert apply_widget_animations_at(rm_test_styled('paused'), 300).frame.x == 100

		// Pause while reduced, allow motion, then resume a minute later: stays at 100.
		set_reduced_motion_policy(policy)
		rm_test_reset()
		set_global_stylesheet(slide_sheet)
		style_animation_drive_at(rm_test_styled(), 0)
		assert apply_widget_animations_at(rm_test_styled(), 0).frame.x == 100
		style_animation_drive_at(rm_test_styled('paused'), 250)
		assert apply_widget_animations_at(rm_test_styled('paused'), 250).frame.x == 100
		set_reduced_motion_policy(.allow)
		style_animation_drive_at(rm_test_styled(), 60_250)
		assert !animations_need_frames(60_250)
		assert apply_widget_animations_at(rm_test_styled(), 60_250).frame.x == 100
	}

	// Opacity crossfade finished at 120 ms also stays at 1.0 across pause/resume after .allow.
	fade_sheet := parse_stylesheet('
		@keyframes fade { from { opacity: 0; } to { opacity: 1; } }
		View { animation: fade 1s linear forwards; }
		View.paused { animation: fade 1s linear forwards paused; }
	')!
	set_reduced_motion_policy(.reduce_crossfade)
	rm_test_reset()
	set_global_stylesheet(fade_sheet)
	style_animation_drive_at(rm_test_styled(), 0)
	assert math.close(apply_widget_animations_at(rm_test_styled(), 120).box.opacity, 1.0)
	set_reduced_motion_policy(.allow)
	style_animation_drive_at(rm_test_styled('paused'), 300)
	assert math.close(apply_widget_animations_at(rm_test_styled('paused'), 300).box.opacity, 1.0)
	style_animation_drive_at(rm_test_styled(), 500)
	assert math.close(apply_widget_animations_at(rm_test_styled(), 500).box.opacity, 1.0)
}

__global g_rm_test_refreshes = 0

fn rm_test_count_refresh() {
	g_rm_test_refreshes++
}

fn test_reduced_motion_does_not_restart_component_loops() {
	previous := reduced_motion_policy()
	runtime := g_animation_runtime
	runtime.mutex.lock()
	previous_callback := runtime.refresh_callback
	previous_drive_frames := runtime.drive_frames
	runtime.mutex.unlock()
	defer {
		configure_animation_driver(previous_callback, previous_drive_frames)
		set_reduced_motion_policy(previous)
		rm_test_reset()
	}
	configure_animation_driver(rm_test_count_refresh, false)

	// A spinner built three times starts its loops once under either policy,
	// so reduced motion does not ask for a frame on every build.
	mut refreshes := []int{}
	for policy in [ReducedMotionPolicy.allow, .reduce_instant] {
		set_reduced_motion_policy(policy)
		rm_test_reset()
		g_rm_test_refreshes = 0
		for _ in 0 .. 3 {
			built := loading_spinner(id: 'busy', frame: rect(0, 0, 16, 16))!
			apply_widget_animations_at(built, animation_now_ms())
		}
		refreshes << g_rm_test_refreshes
	}
	assert refreshes[0] > 0
	assert refreshes[1] == refreshes[0]

	// component_keep_animating leaves a loop that reduced motion ended, and
	// starts it again once motion is allowed.
	set_reduced_motion_policy(.reduce_instant)
	rm_test_reset()
	root := rm_test_root(rm_test_tile())
	loop := animation(duration: 1.0, x: 150, repeat: true)
	component_keep_animating('rm_tile', loop)
	apply_widget_animations_at(root, animation_now_ms())
	assert animation_info('rm_tile').status == .completed
	component_keep_animating('rm_tile', loop)
	assert animation_info('rm_tile').status == .completed
	set_reduced_motion_policy(.allow)
	component_keep_animating('rm_tile', loop)
	assert animation_info('rm_tile').status == .running
}

// rm_test_loop is a loop to x whose event callback and whose step's easing are
// closures made anew on every call, as a component build makes them.
fn rm_test_loop(x f64) Animation {
	mut loop := sequence(animation(
		duration:      1.0
		x:             x
		transition_fn: fn [x] (t f64) f64 {
			return t + 0.0 * x
		}
	))
	loop.repeat = true
	loop.on_event = fn [x] (event AnimationEvent) {
		rm_test_event_handler(AnimationEvent{ ...event, progress: x })
	}
	return loop
}

fn test_reduced_motion_starts_a_changed_component_loop() {
	previous := reduced_motion_policy()
	defer {
		set_reduced_motion_policy(previous)
		rm_test_reset()
	}
	set_reduced_motion_policy(.reduce_instant)
	rm_test_reset()
	root := rm_test_root(rm_test_tile())
	component_keep_animating('rm_tile', rm_test_loop(150))
	assert rm_test_find(apply_widget_animations_at(root, animation_now_ms()), 'rm_tile').frame.x == 150
	// The same loop with new callbacks is left alone; a loop to a new target
	// starts and lands there.
	component_keep_animating('rm_tile', rm_test_loop(150))
	assert animation_info('rm_tile').status == .completed
	component_keep_animating('rm_tile', rm_test_loop(60))
	assert rm_test_find(apply_widget_animations_at(root, animation_now_ms()), 'rm_tile').frame.x == 60
}

fn rm_test_find_class(el Element, class string) ?Element {
	if class in el.classes {
		return el
	}
	for child in el.children {
		if found := rm_test_find_class(child, class) {
			return found
		}
	}
	return none
}

fn rm_test_count_visible_circle_arc_pieces(el Element) int {
	mut count := 0
	for child in el.children {
		// Ring track is two discs (children 0 and 1); static arc pieces follow with empty ids.
		if child.children.len >= 2 && el.accessibility_role == 'progressbar' {
			for i in 2 .. child.children.len {
				part := child.children[i]
				if part.frame.x > feedback_hidden_x / 2 && part.frame.width > 0 {
					count++
				}
			}
		}
	}
	return count
}

fn test_reduced_motion_keeps_a_loading_progress_indicator_visible() {
	previous := reduced_motion_policy()
	defer {
		set_reduced_motion_policy(previous)
		rm_test_reset()
	}
	for policy in [ReducedMotionPolicy.reduce_instant, .reduce_crossfade] {
		set_reduced_motion_policy(policy)
		rm_test_reset()
		built := linear_progress(id: 'lp', frame: rect(0, 0, 200, 4), loading: true)!
		shown := apply_widget_animations_at(built, animation_now_ms())
		bar := rm_test_find_class(shown, 'linear-progress-indicator') or { panic('no indicator') }
		assert bar.frame.width > 0

		circle := progress_circle(id: 'pc', frame: rect(0, 0, 32, 32), diameter: 32, loading: true)!
		shown_circle := apply_widget_animations_at(circle, animation_now_ms())
		assert rm_test_count_visible_circle_arc_pieces(shown_circle) > 0
		assert !custom_animations_need_frame(circle)
	}
	// Switching back to full motion restores the animated loading arc.
	set_reduced_motion_policy(.allow)
	rm_test_reset()
	anim_circle := progress_circle(id: 'pc', frame: rect(0, 0, 32, 32), diameter: 32, loading: true)!
	assert custom_animations_need_frame(anim_circle)
}

fn rm_test_is_monotonic(samples []f64) bool {
	if samples.len < 2 {
		return true
	}
	mut dir := 0
	for i in 1 .. samples.len {
		diff := samples[i] - samples[i - 1]
		if math.abs(diff) <= 1e-6 {
			continue
		}
		step_dir := if diff > 0 { 1 } else { -1 }
		if dir != 0 && step_dir != dir {
			return false
		}
		dir = step_dir
	}
	return true
}

fn test_reduce_crossfade_never_strobes_repeating_or_multi_stop_opacity() {
	previous := reduced_motion_policy()
	defer {
		set_reduced_motion_policy(previous)
		rm_test_reset()
	}
	set_reduced_motion_policy(.reduce_crossfade)

	// 1) Multi-iteration alternating stylesheet blink (6 alternate forwards -> ends at 1.0)
	// must stay steady at 1.0 instead of strobing across 6 cycles in 120 ms.
	rm_test_reset()
	set_global_stylesheet(parse_stylesheet('
		@keyframes blink { from { opacity: 1; } to { opacity: 0; } }
		View.even { animation: blink 1s linear 6 alternate forwards; }
		View.odd { animation: blink 1s linear 5 alternate forwards; }
		@keyframes pulse { 0% { opacity: 1; } 50% { opacity: 0; } 100% { opacity: 0.4; } }
		View.pulse { animation: pulse 1s linear forwards; }
	')!)
	even_el := rm_test_styled('even')
	style_animation_drive_at(even_el, 0)
	mut even_samples := []f64{}
	for frame in 0 .. 10 {
		even_samples << apply_widget_animations_at(even_el, i64(frame * 16)).box.opacity
	}
	assert rm_test_is_monotonic(even_samples)
	for v in even_samples {
		assert math.close(v, 1.0)
	}

	// 2) Odd alternating blink (5 alternate forwards -> ends at 0.0) fades once 1.0 -> 0.0.
	rm_test_reset()
	set_global_stylesheet(parse_stylesheet('
		@keyframes blink { from { opacity: 1; } to { opacity: 0; } }
		View.odd { animation: blink 1s linear 5 alternate forwards; }
	')!)
	odd_el := rm_test_styled('odd')
	style_animation_drive_at(odd_el, 0)
	mut odd_samples := []f64{}
	for frame in 0 .. 10 {
		odd_samples << apply_widget_animations_at(odd_el, i64(frame * 16)).box.opacity
	}
	assert rm_test_is_monotonic(odd_samples)
	assert math.close(odd_samples[0], 1.0)
	assert math.close(odd_samples.last(), 0.0)

	// 3) 3-stop pulse (1.0 -> 0.0 -> 0.4) fades monotonically 1.0 -> 0.4 without dipping to 0.0.
	rm_test_reset()
	set_global_stylesheet(parse_stylesheet('
		@keyframes pulse { 0% { opacity: 1; } 50% { opacity: 0; } 100% { opacity: 0.4; } }
		View.pulse { animation: pulse 1s linear forwards; }
	')!)
	pulse_el := rm_test_styled('pulse')
	style_animation_drive_at(pulse_el, 0)
	mut pulse_samples := []f64{}
	for frame in 0 .. 10 {
		v := apply_widget_animations_at(pulse_el, i64(frame * 16)).box.opacity
		assert v >= 0.399
		pulse_samples << v
	}
	assert rm_test_is_monotonic(pulse_samples)
	assert math.close(pulse_samples.last(), 0.4)

	// 4) Multi-step imperative opacity sequence fades straight from start to final opacity.
	root := rm_test_root(rm_test_tile())
	rm_test_reset()
	blink_seq := sequence(
		animation(duration: 0.2, properties: [animation_number_property('box.opacity', 0.0)]),
		animation(duration: 0.2, properties: [animation_number_property('box.opacity', 1.0)]),
		animation(duration: 0.2, properties: [animation_number_property('box.opacity', 0.0)]),
		animation(duration: 0.2, properties: [animation_number_property('box.opacity', 1.0)]),
		animation(duration: 0.2, properties: [animation_number_property('box.opacity', 0.0)]),
		animation(duration: 0.2, properties: [animation_number_property('box.opacity', 1.0)]),
	)
	start_widget_animation_at('rm_tile', blink_seq, 1_000, false)
	mut seq_even := []f64{}
	for frame in 0 .. 10 {
		seq_even << rm_test_find(apply_widget_animations_at(root, 1_000 + i64(frame * 16)), 'rm_tile').box.opacity
	}
	assert rm_test_is_monotonic(seq_even)
	for v in seq_even {
		assert math.close(v, 1.0)
	}

	rm_test_reset()
	fade_seq := sequence(
		animation(duration: 0.2, properties: [animation_number_property('box.opacity', 0.0)]),
		animation(duration: 0.2, properties: [animation_number_property('box.opacity', 1.0)]),
		animation(duration: 0.2, properties: [animation_number_property('box.opacity', 0.2)]),
	)
	start_widget_animation_at('rm_tile', fade_seq, 2_000, false)
	mut seq_odd := []f64{}
	for frame in 0 .. 10 {
		seq_odd << rm_test_find(apply_widget_animations_at(root, 2_000 + i64(frame * 16)), 'rm_tile').box.opacity
	}
	assert rm_test_is_monotonic(seq_odd)
	assert math.close(seq_odd[0], 1.0)
	assert math.close(seq_odd.last(), 0.2)
}

fn test_reduce_crossfade_non_retaining_opacity_never_flashes() {
	previous := reduced_motion_policy()
	defer {
		set_reduced_motion_policy(previous)
		rm_test_reset()
	}
	set_reduced_motion_policy(.reduce_crossfade)

	// Imperative fill_mode: 'none' opacity tween must stay at declared opacity without dipping.
	rm_test_reset()
	tile := rm_test_tile()
	anim := animation(
		duration:   1.0
		step:       1.0
		fill_mode:  'none'
		properties: [animation_number_property('box.opacity', 0.0)]
		on_event:   rm_test_event_handler
	)
	start_widget_animation_at(tile.id, anim, 0, false)
	mut imp_samples := []f64{}
	for t in [i64(0), 60, 112, 120] {
		imp_samples << apply_widget_animations_at(tile, t).box.opacity
	}
	assert rm_test_is_monotonic(imp_samples)
	for v in imp_samples {
		assert math.close(v, 1.0)
	}
	assert g_rm_test_events.filter(it.kind == .complete).len == 1

	// Stylesheet non-retaining opacity keyframes (default none, explicit none, backwards) must not dip.
	for decl in [
		'animation: blink 1s linear;',
		'animation: blink 1s linear none;',
		'animation: blink 1s linear backwards;',
	] {
		rm_test_reset()
		set_global_stylesheet(parse_stylesheet('
			@keyframes blink { 0% { opacity: 1; } 99.9% { opacity: 1; } 100% { opacity: 0; } }
			View { opacity: 1; ${decl} }
		')!)
		el := rm_test_styled()
		style_animation_drive_at(el, 0)
		mut samples := []f64{}
		for t in [i64(0), 60, 112, 120] {
			samples << apply_widget_animations_at(el, t).box.opacity
		}
		assert rm_test_is_monotonic(samples)
		for v in samples {
			assert math.close(v, 1.0)
		}
		assert !custom_animations_need_frame(el)
	}
}

fn test_reduce_crossfade_opacity_transition_is_linear_without_overshoot() {
	previous := reduced_motion_policy()
	defer {
		set_reduced_motion_policy(previous)
		rm_test_reset()
	}
	set_reduced_motion_policy(.reduce_crossfade)

	// Overshooting cubic-bezier must crossfade linearly from 0.2 to 0.8 with no reversal.
	rm_test_reset()
	set_global_stylesheet(parse_stylesheet('
		View { opacity: 0.2; transition: opacity 600ms cubic-bezier(0.68, -0.55, 0.27, 1.55); }
		View.active { opacity: 0.8; }
	')!)
	s1 := rm_test_styled()
	style_animation_drive_at(s1, 0)
	s2 := rm_test_styled('active')
	style_animation_drive_at(s2, 0)
	assert math.close(apply_widget_animations_at(s2, 60).box.opacity, 0.5)
	mut samples := []f64{}
	for frame in 0 .. 9 {
		v := apply_widget_animations_at(s2, i64(frame * 16)).box.opacity
		assert v >= 0.199 && v <= 0.801
		samples << v
	}
	assert rm_test_is_monotonic(samples)
	assert math.close(samples[0], 0.2)
	assert math.close(samples.last(), 0.8)

	// Extreme overshoot cubic-bezier(0.3, -1.5, 0.7, 2.5) stays strictly inside [0, 1].
	rm_test_reset()
	set_global_stylesheet(parse_stylesheet('
		View { opacity: 0.0; transition: opacity 600ms cubic-bezier(0.3, -1.5, 0.7, 2.5); }
		View.active { opacity: 1.0; }
	')!)
	e1 := rm_test_styled()
	style_animation_drive_at(e1, 0)
	e2 := rm_test_styled('active')
	style_animation_drive_at(e2, 0)
	mut extreme := []f64{}
	for frame in 0 .. 9 {
		v := apply_widget_animations_at(e2, i64(frame * 16)).box.opacity
		assert v >= 0.0 && v <= 1.0
		extreme << v
	}
	assert rm_test_is_monotonic(extreme)
}

fn test_reduce_crossfade_snaps_special_chart_appear() {
	previous := reduced_motion_policy()
	defer {
		set_reduced_motion_policy(previous)
		rm_test_reset()
	}
	slices := [
		PieSlice{ key: 'a', label: 'A', value: 60 },
		PieSlice{ key: 'b', label: 'B', value: 40 },
	]
	for policy in [ReducedMotionPolicy.reduce_instant, .reduce_crossfade] {
		set_reduced_motion_policy(policy)
		rm_test_reset()
		p0, driver := special_chart_appear('rm_chart', 'k', true, false, 1.0)
		assert p0 == 1.0
		apply_widget_animations_at(driver, animation_now_ms() + 16)
		p1, _ := special_chart_appear('rm_chart', 'k', true, false, 1.0)
		assert p1 == 1.0
		assert !custom_animations_need_frame(driver)

		// Even if appear starts under .allow and switches to .reduce_crossfade mid-run,
		// the hidden driver is spatial (x: 1), so it snaps immediately instead of sweeping.
		set_reduced_motion_policy(.allow)
		rm_test_reset()
		start_p, start_driver := special_chart_appear('rm_pie_switch', 'k', true, false, 1.0)
		assert start_p == 0.0
		set_reduced_motion_policy(policy)
		apply_widget_animations_at(start_driver, animation_now_ms() + 16)
		after_p, _ := special_chart_appear('rm_pie_switch', 'k', true, false, 1.0)
		assert after_p == 1.0

		// Pie chart built with appear: true renders its full resting geometry on tick 0 under policy.
		rm_test_reset()
		first := pie_chart(id: 'rm_pie', frame: rect(0, 0, 120, 120), slices: slices, appear: true)!
		apply_widget_animations_at(first, animation_now_ms() + 16)
		second := pie_chart(id: 'rm_pie', frame: rect(0, 0, 120, 120), slices: slices, appear: true)!
		assert first.children.len == second.children.len
	}
}

fn test_reduced_motion_does_not_restart_non_retaining_loops() {
	previous := reduced_motion_policy()
	runtime := g_animation_runtime
	runtime.mutex.lock()
	prev_cb := runtime.refresh_callback
	prev_drive := runtime.drive_frames
	runtime.mutex.unlock()
	defer {
		configure_animation_driver(prev_cb, prev_drive)
		set_reduced_motion_policy(previous)
		rm_test_reset()
	}
	set_reduced_motion_policy(.reduce_instant)
	rm_test_reset()
	configure_animation_driver(rm_test_count_refresh, false)
	g_rm_test_refreshes = 0
	loop := animation(x: 100, repeat: true, fill_mode: 'none')
	tile := rm_test_tile()
	for _ in 0 .. 3 {
		component_keep_animating('rm_tile', loop)
		out := apply_widget_animations_at(tile, animation_now_ms())
		assert out.frame.x == tile.frame.x
	}
	assert g_rm_test_refreshes == 1
	assert animation_info('rm_tile').status == .idle

	// Restoring full motion lets the loop run again.
	set_reduced_motion_policy(.allow)
	component_keep_animating('rm_tile', loop)
	assert animation_info('rm_tile').status == .running
}

fn test_reverted_loop_releases_subtree() {
	previous := reduced_motion_policy()
	defer {
		set_reduced_motion_policy(previous)
		rm_test_reset()
	}
	rm_test_reset()
	set_reduced_motion_policy(.reduce_instant)
	loop := animation(x: 100, repeat: true, fill_mode: 'none')
	tile := view('tmp', rect(0, 0, 50, 50), BoxStyle{}, [rm_test_tile()])
	start_widget_animation_at('tmp', loop, 0, false)
	apply_widget_animations_at(tile, 0)
	// Even while still mounted, the marker retains no element subtrees.
	if run := g_animation_runtime.runs['tmp'] {
		assert run.start.children.len == 0
		assert run.last.children.len == 0
	}
	// Once disappeared, markers are pruned on full-screen passes so transient loops never accumulate.
	for i in 0 .. 32 {
		id := 'tmp_${i}'
		t := view(id, rect(0, 0, 50, 50), BoxStyle{}, [rm_test_tile()])
		start_widget_animation_at(id, loop, i64(i), false)
		apply_widget_animations_at(screen(0xffffff, [t]), i64(i))
		assert g_animation_runtime.runs.len == 1
	}
	apply_widget_animations_at(screen(0xffffff, []), 100)
	assert animation_info('tmp').status == .idle
	assert g_animation_runtime.runs.len == 0
}

fn test_partial_refresh_keeps_mounted_loop() {
	previous := reduced_motion_policy()
	defer {
		set_reduced_motion_policy(previous)
		rm_test_reset()
	}
	rm_test_reset()
	set_reduced_motion_policy(.reduce_instant)
	sibling := view('other', rect(1, 1, 5, 5), BoxStyle{}, [])
	root := screen(0xffffff, [rm_test_tile(), sibling])
	loop := animation(x: 100, repeat: true, fill_mode: 'none', on_event: rm_test_event_handler)
	component_keep_animating('rm_tile', loop)
	apply_widget_animations(root)
	// Subtree refreshes (like AppKit refresh_element) must not prune mounted sibling markers,
	// even if the refreshed subtree itself uses a .screen container.
	apply_widget_animations_for_visibility(sibling, animation_now_ms(), false, false)
	apply_widget_animations_for_visibility(screen(0xffffff, [sibling]), animation_now_ms(),
		false, false)
	component_keep_animating('rm_tile', loop)
	apply_widget_animations(root)
	assert g_rm_test_events.filter(it.kind == .complete).len == 1

	// A hidden custom-renderer branch still mounted under screen keeps its marker too.
	hidden_branch := Element{
		...view('branch', rect(0, 0, 100, 100), BoxStyle{}, [rm_test_tile()])
		hidden: true
	}
	apply_custom_widget_animations(screen(0xffffff, [hidden_branch, sibling]))
	component_keep_animating('rm_tile', loop)
	apply_widget_animations(root)
	assert g_rm_test_events.filter(it.kind == .complete).len == 1

	// Discarding a removed subtree descendant's marker allows remount to complete again,
	// while leaving mounted sibling markers and retained runs intact.
	component_keep_animating('other', loop)
	apply_widget_animations(root)
	assert g_rm_test_events.filter(it.kind == .complete && it.id == 'other').len == 1
	discard_reverted_reduced_runs(['rm_tile'])
	assert 'rm_tile' !in g_animation_runtime.runs
	assert 'other' in g_animation_runtime.runs
	component_keep_animating('rm_tile', loop)
	component_keep_animating('other', loop)
	apply_widget_animations(root)
	assert g_rm_test_events.filter(it.kind == .complete && it.id == 'rm_tile').len == 2
	assert g_rm_test_events.filter(it.kind == .complete && it.id == 'other').len == 1
}

fn test_appkit_refresh_element_discards_removed_reverted_loop() {
	$if macos && !ui_custom_rendering ?&& !ui_headless ? {
		previous := reduced_motion_policy()
		pool := macos.autorelease_pool_new()
		ensure_runtime_classes()
		host := native_new_flipped_view(native_rect(0, 0, 200, 100), BoxStyle{})
		mut st := state()
		prev_root := st.root_view
		st.root_view = host
		defer {
			remove_stale_nodes(map[string]bool{})
			st.root_view = prev_root
			macos.release(host)
			macos.release(pool)
			set_reduced_motion_policy(previous)
			rm_test_reset()
		}
		rm_test_reset()
		set_reduced_motion_policy(.reduce_instant)
		frame := rect(0, 0, 120, 60)
		tile := rm_test_tile()
		sibling := view('other', rect(1, 1, 5, 5), BoxStyle{}, [])
		full := screen(0xffffff, [view('panel', frame, BoxStyle{}, [tile]), sibling])
		loop := animation(x: 100, repeat: true, fill_mode: 'none', on_event: rm_test_event_handler)
		component_keep_animating(tile.id, loop)
		component_keep_animating(sibling.id, loop)
		render_root(full)
		assert g_rm_test_events.filter(it.kind == .complete && it.id == tile.id).len == 1
		assert g_rm_test_events.filter(it.kind == .complete && it.id == sibling.id).len == 1

		// Invalid partial refresh (duplicate sibling id) fails validation and discards nothing.
		refresh_element('panel', view('panel', frame, BoxStyle{}, [sibling]))
		assert tile.id in g_animation_runtime.runs
		assert sibling.id in g_animation_runtime.runs

		// Valid partial refresh removing tile discards only tile's marker, preserving sibling.
		refresh_element('panel', view('panel', frame, BoxStyle{}, []))
		assert tile.id !in g_animation_runtime.runs
		assert sibling.id in g_animation_runtime.runs

		// Remounting tile on the next build completes tile again without restarting sibling.
		component_keep_animating(tile.id, loop)
		component_keep_animating(sibling.id, loop)
		render_root(full)
		assert g_rm_test_events.filter(it.kind == .complete && it.id == tile.id).len == 2
		assert g_rm_test_events.filter(it.kind == .complete && it.id == sibling.id).len == 1

		// Rejected partial refresh must not consume animations or store markers for unmounted tiles.
		refresh_element('panel', view('panel', frame, BoxStyle{}, []))
		assert tile.id !in g_animation_runtime.runs
		g_rm_test_events = []AnimationEvent{}
		component_keep_animating(tile.id, loop)
		refresh_element('panel', view('panel', frame, BoxStyle{}, [tile, sibling]))
		assert tile.id !in st.view_keys
		assert g_rm_test_events.filter(it.kind == .complete && it.id == tile.id).len == 0
		component_keep_animating(tile.id, loop)
		refresh_element('panel', view('panel', frame, BoxStyle{}, [tile]))
		assert tile.id in st.view_keys
		assert g_rm_test_events.filter(it.kind == .complete && it.id == tile.id).len == 1
	}
}

fn test_full_view_root_prunes_and_allows_remount() {
	previous := reduced_motion_policy()
	defer {
		set_reduced_motion_policy(previous)
		rm_test_reset()
	}
	rm_test_reset()
	set_reduced_motion_policy(.reduce_instant)
	tile := rm_test_tile()
	full := view('root', rect(0, 0, 120, 60), BoxStyle{}, [tile])
	empty := view('root', full.frame, BoxStyle{}, [])
	loop := animation(x: 100, repeat: true, fill_mode: 'none', on_event: rm_test_event_handler)
	component_keep_animating(tile.id, loop)
	apply_custom_widget_animations(full)
	apply_custom_widget_animations(empty)
	assert g_animation_runtime.runs.len == 0
	component_keep_animating(tile.id, loop)
	apply_custom_widget_animations(full)
	assert g_rm_test_events.filter(it.kind == .complete).len == 2

	for i in 0 .. 32 {
		id := 'vtmp_${i}'
		t := view(id, rect(0, 0, 50, 50), BoxStyle{}, [])
		start_widget_animation_at(id, loop, i64(i), false)
		apply_custom_widget_animations(view('root', full.frame, BoxStyle{}, [t]))
		assert g_animation_runtime.runs.len == 1
	}
	apply_custom_widget_animations(empty)
	assert g_animation_runtime.runs.len == 0
}

fn test_reduced_motion_adds_no_fields_to_element() {
	$for field in Element.fields {
		assert !field.name.contains('reduced_motion')
		assert !field.name.contains('motion_policy')
	}
}

fn test_active_animations_under_reduced_motion_keep_reverted_cleanup_intact() {
	previous := reduced_motion_policy()
	defer {
		set_reduced_motion_policy(previous)
		rm_test_reset()
	}
	rm_test_reset()
	set_reduced_motion_policy(.allow)
	tile := rm_test_tile()
	root := view('root', rect(0, 0, 120, 60), BoxStyle{}, [tile])
	anim := animation(duration: 1.0, x: 100)
	start_widget_animation_at(tile.id, anim, 0, false)
	for frame in 1 .. 60 {
		out := apply_widget_animations_at(root, i64(frame * 16))
		assert out.children.len == 1
	}
	assert g_animation_runtime.runs.len == 1
	assert animation_info(tile.id).status == .running
}
