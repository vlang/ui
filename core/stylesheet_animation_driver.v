@[has_globals]
module ui

import math

__global g_style_prev_elements = map[string]Element{}
__global g_style_prev_valid = false

struct StyleTransitionRun {
	start      AnimationProperty
	target     AnimationProperty
	spec       StyleTransition
	started_at i64
}

struct StylePropertyStop {
	at    f64
	value AnimationProperty
}

struct StyleKeyframeTrack {
	property string
	stops    []StylePropertyStop
}

struct StyleKeyframeRun {
	name   string
	slot   int
	tracks []StyleKeyframeTrack
mut:
	spec       StyleAnimation
	started_at i64
	paused_at  i64
	paused     bool
	finished   bool
	// ended_early marks a finite run ended by reduced motion so it keeps its end.
	ended_early bool
	// A run that starts paused holds its initial pose until playback begins.
	// Later pauses preserve the mode that produced the displayed pose.
	pause_mode EffectiveMotionMode
}

struct StyleElementAnimations {
mut:
	transitions map[string]StyleTransitionRun
	animations  []StyleKeyframeRun
}

fn style_animation_history_exists() bool {
	return g_style_prev_valid
}

fn clear_style_animations() {
	mut runtime := animation_runtime()
	runtime.mutex.lock()
	runtime.style_runs = map[string]StyleElementAnimations{}
	runtime.mutex.unlock()
	reset_style_animation_history()
}

// A sheet that changes restyles every window.
fn clear_all_style_animations() {
	clear_style_animations()
	mut runtime := animation_runtime()
	runtime.mutex.lock()
	for id in g_parked_window_scopes.keys() {
		g_parked_window_scopes[id] = WindowScope{
			...g_parked_window_scopes[id]
			style_runs:          map[string]StyleElementAnimations{}
			style_prev_elements: map[string]Element{}
			style_prev_valid:    false
		}
	}
	runtime.mutex.unlock()
}

fn reset_style_animation_history() {
	g_style_prev_elements = map[string]Element{}
	g_style_prev_valid = false
}

// CSS owns a separate set of timelines. Removing a rule never cancels an
// imperative animation on the same element, and each comma entry keeps its clock.
fn style_animation_drive(current Element) {
	style_animation_drive_at(current, animation_now_ms())
}

fn style_animation_drive_at(current Element, now i64) {
	motion_mode := effective_motion_mode()
	mut runtime := animation_runtime()
	runtime.mutex.lock()
	mut seen := map[string]bool{}
	mut changed := walk_style_animations(current, []Stylesheet{}, now, motion_mode, mut seen)
	for id, _ in runtime.style_runs {
		if id !in seen {
			runtime.style_runs.delete(id)
			changed = true
		}
	}
	needs_frames := changed
		|| (runtime.drive_frames && !runtime.driver_running && style_runs_need_frames(runtime.style_runs, now, motion_mode))
	runtime.mutex.unlock()
	g_style_prev_elements = index_elements_by_id(current)
	g_style_prev_valid = true
	if needs_frames { schedule_animation_frames() }
}

fn index_elements_by_id(root Element) map[string]Element {
	mut out := map[string]Element{}
	mut stack := [root]
	for stack.len > 0 {
		el := stack.pop()
		if el.id.len > 0 { out[el.id] = el }
		for child in el.children { stack << child }
	}
	return out
}

fn style_animation_timeline_equal(a StyleAnimation, b StyleAnimation) bool {
	if StyleAnimation{ ...a, timing_fn: unsafe { nil }, play_state: '', timing_bezier: [4]f64{}, timing_bezier_id: 0 } != StyleAnimation{ ...b, timing_fn: unsafe { nil }, play_state: '', timing_bezier: [4]f64{}, timing_bezier_id: 0 } {
		return false
	}
	pa, pb := u64(voidptr(a.timing_fn)), u64(voidptr(b.timing_fn))
	if a.timing_bezier_id != 0 && b.timing_bezier_id != 0 && pa == a.timing_bezier_id && pb == b.timing_bezier_id {
		return a.timing_bezier[0] == b.timing_bezier[0] && a.timing_bezier[1] == b.timing_bezier[1]
			&& a.timing_bezier[2] == b.timing_bezier[2] && a.timing_bezier[3] == b.timing_bezier[3]
	}
	return pa == pb
}

fn walk_style_animations(current Element, ancestor_sheets []Stylesheet, now i64, motion_mode EffectiveMotionMode, mut seen map[string]bool) bool {
	mut changed := false
	mut sheets := ancestor_sheets.clone()
	if !stylesheet_is_empty(current.stylesheet) { sheets << current.stylesheet }
	if current.id.len > 0 {
		seen[current.id] = true
		mut runtime := animation_runtime()
		mut state := runtime.style_runs[current.id] or { StyleElementAnimations{} }
		mut covered := map[string]bool{}
		if old_el := g_style_prev_elements[current.id] {
			displayed, _ := apply_style_animation_node(old_el, now, motion_mode)
			state = runtime.style_runs[current.id] or { state }
			for spec in current.style_transitions {
				props := if spec.properties.len == 0 || spec.properties == ['all'] {
					all_animatable_properties()
				} else {
					spec.properties
				}
				for prop in props {
					for name in css_anim_properties(prop) { covered[name] = true }
				}
				for target in changed_transition_targets(old_el, current, spec) {
					_, snap := reduced_motion_transition_duration(target.name, spec.duration, motion_mode)
					if snap {
						state.transitions.delete(target.name)
						continue
					}
					state.transitions[target.name] = StyleTransitionRun{
						start:      style_property_value(displayed, target.name)
						target:     target
						spec:       spec
						started_at: now
					}
					changed = true
				}
			}
		}
		for name, _ in state.transitions {
			if name !in covered {
				state.transitions.delete(name)
				changed = true
			}
		}
		mut next := []StyleKeyframeRun{}
		mut used := map[int]bool{}
		// CSS matches repeated names from the end, retaining the last existing
		// clock when an earlier duplicate is inserted or removed.
		for slot := current.style_animations.len - 1; slot >= 0; slot-- {
			spec := current.style_animations[slot]
			if spec.name.len == 0 || spec.name == 'none' || spec.duration <= 0
				|| (!spec.infinite && spec.iteration_count <= 0) {
				continue
			}
			keyframes := find_keyframes(sheets, spec.name) or { continue }
			tracks := build_keyframe_tracks(sheets, keyframes, current)
			if tracks.len == 0 { continue }
			mut found := false
			for previous_index := state.animations.len - 1; previous_index >= 0; previous_index-- {
				previous := state.animations[previous_index]
				if previous_index in used || previous.name != spec.name { continue }
				used[previous_index] = true
				// Re-resolve computed keyframe values on each build so variable,
				// scope and underlying-value changes take effect without a restart.
				mut kf_run := StyleKeyframeRun{ ...previous, slot: slot, tracks: tracks }
				// Ignore play_state and parsed cubic-bezier closure identity across rebuilds.
				if !style_animation_timeline_equal(previous.spec, spec) || previous.tracks != tracks {
					kf_run.finished = false
					kf_run.ended_early = false
					changed = true
				}
				paused := spec.play_state == 'paused'
				if paused && !kf_run.paused {
					kf_run.paused_at = now
					kf_run.pause_mode = motion_mode
					changed = true
				}
				if !paused && kf_run.paused {
					kf_run.started_at += now - kf_run.paused_at
					changed = true
				}
				kf_run.paused = paused
				kf_run.spec = spec
				next.prepend(kf_run)
				found = true
				break
			}
			if found { continue }
			next.prepend(StyleKeyframeRun{
				name:       spec.name
				slot:       slot
				spec:       spec
				tracks:     tracks
				started_at: now
				paused_at:  now
				paused:     spec.play_state == 'paused'
				pause_mode: .full
			})
			changed = true
		}
		if next.len != state.animations.len { changed = true }
		state.animations = next
		if state.animations.len > 0 || state.transitions.len > 0 {
			runtime.style_runs[current.id] = state
		} else {
			runtime.style_runs.delete(current.id)
		}
	}
	for child in current.children {
		child_changed := walk_style_animations(child, sheets, now, motion_mode, mut seen)
		changed = changed || child_changed
	}
	return changed
}

fn changed_transition_targets(old_el Element, current Element, spec StyleTransition) []AnimationProperty {
	mut targets := []AnimationProperty{}
	props := if spec.properties.len == 0 || spec.properties == ['all'] {
		all_animatable_properties()
	} else {
		spec.properties
	}
	for prop in props {
		for name in css_anim_properties(prop) {
			if !is_animatable_property(name, .number) && !is_animatable_property(name, .color) {
				continue
			}
			old := style_property_value(old_el, name)
			target := style_property_value(current, name)
			if old != target { targets << target }
		}
	}
	return targets
}

fn style_property_value(el Element, name string) AnimationProperty {
	if is_animatable_property(name, .color) {
		return animation_color_property(name, animation_color_property_value(el, name))
	}
	return animation_number_property(name, animation_number_property_value(el, name))
}

fn css_anim_properties(name string) []string {
	l := name.to_lower().trim_space()
	match l {
		'x' { return ['x'] }
		'y' { return ['y'] }
		'width' { return ['width'] }
		'height' { return ['height'] }
		'rotation' { return ['rotation'] }
		'opacity' { return ['box.opacity'] }
		'background', 'background-color' { return ['background'] }
		'corner-radius', 'border-radius' { return ['corner_radius'] }
		'color' { return ['text_color'] }
		'font-size' { return ['font_size'] }
		'border-color' { return ['box.border_color'] }
		'border-width' {
			return ['box.border_left', 'box.border_top', 'box.border_right', 'box.border_bottom']
		}
		'padding-left' { return ['padding_left'] }
		else { return [l] }
	}
}

fn all_animatable_properties() []string {
	// A conservative subset of commonly transitioned properties.
	return ['x', 'y', 'width', 'height', 'rotation', 'background', 'corner_radius', 'text_color',
		'font_size', 'box.opacity', 'box.border_color', 'box.border_left', 'box.border_top',
		'box.border_right', 'box.border_bottom', 'box.shadow.opacity', 'box.shadow.blur', 'box.shadow.x',
		'box.shadow.y', 'padding_left']
}

fn find_keyframes(sheets []Stylesheet, name string) ?StyleKeyframes {
	for i := sheets.len - 1; i >= 0; i-- {
		if kf := sheets[i].keyframes[name] { return kf }
	}
	if has_global_stylesheet() {
		if kf := global_stylesheet().keyframes[name] { return kf }
	}
	return none
}

fn build_keyframe_tracks(sheets []Stylesheet, kf StyleKeyframes, declared Element) []StyleKeyframeTrack {
	mut stops := map[string][]StylePropertyStop{}
	for frame in kf.stops {
		for value in keyframe_targets_for_element(sheets, frame, declared) {
			mut track := stops[value.name] or { []StylePropertyStop{} }
			if track.len > 0 && track.last().at == frame.stop { track.delete_last() }
			track << StylePropertyStop{ at: frame.stop, value: value }
			stops[value.name] = track
		}
	}
	mut tracks := []StyleKeyframeTrack{}
	for property, values in stops {
		mut track := values.clone()
		underlying := style_property_value(declared, property)
		if track[0].at != 0 { track.prepend(StylePropertyStop{ at: 0, value: underlying }) }
		if track.last().at != 1 { track << StylePropertyStop{ at: 1, value: underlying } }
		tracks << StyleKeyframeTrack{ property: property, stops: track }
	}
	return tracks
}

@[markused]
fn keyframe_targets(sheets []Stylesheet, stop StyleKeyframe) []AnimationProperty {
	return keyframe_targets_for_element(sheets, stop, Element{})
}

fn keyframe_targets_for_element(sheets []Stylesheet, stop StyleKeyframe, declared Element) []AnimationProperty {
	mut scopes := []Stylesheet{}
	if has_global_stylesheet() { scopes << global_stylesheet() }
	scopes << sheets
	qenv := stylesheet_query_env(stylesheet_dark_mode(), stylesheet_live_dpi())
	lctx := StyleLengthCtx{
		win_w:  qenv.width
		win_h:  qenv.height
		cont_w: declared.frame.width
		cont_h: declared.frame.height
		insets: qenv.insets
	}
	mut targets := []AnimationProperty{}
	for decl in stop.declarations {
		value := cascade_resolve_value(decl.value, scopes, stylesheet_dark_mode(), declared.style_custom_properties, map[string]string{}) or { continue }
		for name in css_anim_properties(decl.prop) {
			if is_animatable_property(name, .color) {
				token := component_theme_token(value) or { continue }
				targets << animation_color_property(name, token.over(0xffffff))
			} else if is_animatable_property(name, .number) {
				mut number := 0.0
				if name == 'box.opacity' {
					raw := value.trim_space()
					percent := raw.ends_with('%')
					n := query_plain_number(if percent { raw[..raw.len - 1] } else { raw }) or { continue }
					number = unit_clamp(if percent { n / 100 } else { n })
				} else {
					number = style_length_px(value, lctx) or { continue }
				}
				targets << animation_number_property(name, number)
			}
		}
	}
	return normalized_animation_properties(targets)
}

fn keyframe_run_is_opacity_only(run StyleKeyframeRun) bool {
	return run.tracks.len > 0 && run.tracks.all(is_reduced_motion_opacity_property(it.property))
}

fn reduced_motion_transition_duration(property string, duration f64, mode EffectiveMotionMode) (f64, bool) {
	if mode == .full { return duration, duration <= 0.0 }
	if mode == .crossfade && is_reduced_motion_opacity_property(property) {
		clamped := math.min(duration, reduced_motion_crossfade_max_seconds)
		return clamped, clamped <= 0.0
	}
	return 0.0, true
}

fn reduced_motion_keyframe_timing(run StyleKeyframeRun, mode EffectiveMotionMode) (f64, f64, bool, bool) {
	if run.ended_early { return 0.0, run.spec.iteration_count, false, true }
	eff_mode := if run.paused { run.pause_mode } else { mode }
	if eff_mode == .full {
		return run.spec.duration, run.spec.iteration_count, run.spec.infinite, false
	}
	count := if run.spec.infinite { 1.0 } else { run.spec.iteration_count }
	if style_keyframe_is_crossfade(run, mode) {
		duration := math.min(run.spec.duration * count, reduced_motion_crossfade_max_seconds)
		return duration, 1.0, false, duration <= 0.0
	}
	return 0.0, count, false, true
}

fn style_keyframe_final_step(count f64) (f64, f64) {
	mut cycle := math.floor(count)
	mut position := math.fmod(count, 1)
	if position == 0 {
		position = 1
		cycle = math.max(cycle - 1, 0)
	}
	return cycle, position
}

fn style_keyframe_directed(direction string, cycle f64, position f64) f64 {
	reversed := direction == 'reverse'
		|| (direction == 'alternate' && math.fmod(cycle, 2) == 1)
		|| (direction == 'alternate-reverse' && math.fmod(cycle, 2) == 0)
	return if reversed { 1 - position } else { position }
}

fn style_keyframe_is_crossfade(run StyleKeyframeRun, mode EffectiveMotionMode) bool {
	eff_mode := if run.paused { run.pause_mode } else { mode }
	return !run.ended_early && eff_mode == .crossfade
		&& run.spec.fill_mode in ['forwards', 'both'] && keyframe_run_is_opacity_only(run)
}

fn style_keyframe_crossfade_endpoints(run StyleKeyframeRun) (f64, f64) {
	final_count := if run.spec.infinite { 1.0 } else { run.spec.iteration_count }
	end_cycle, end_pos := style_keyframe_final_step(final_count)
	return style_keyframe_directed(run.spec.direction, 0, 0), style_keyframe_directed(run.spec.direction,
		end_cycle, end_pos)
}

// Iterations are evaluated arithmetically, so fractional and large finite
// counts remain finite without allocating copies of their keyframes.
fn style_keyframe_position(run StyleKeyframeRun, now i64, mode EffectiveMotionMode) (f64, bool, bool) {
	eff_duration, eff_count, eff_infinite, snap := reduced_motion_keyframe_timing(run, mode)
	final_count := if run.spec.infinite { 1.0 } else { run.spec.iteration_count }
	clock := if run.paused { run.paused_at } else { now }
	elapsed := f64(clock - run.started_at) / 1000.0 - run.spec.delay
	mut position := 0.0
	mut cycle := 0.0
	mut finished := false
	if snap {
		finished = true
		if run.spec.fill_mode !in ['forwards', 'both'] { return 0, false, true }
		cycle, position = style_keyframe_final_step(final_count)
	} else if elapsed < 0 {
		if run.spec.fill_mode !in ['backwards', 'both'] { return 0, false, false }
	} else if style_keyframe_is_crossfade(run, mode) {
		if elapsed >= eff_duration {
			finished = true
			cycle, position = style_keyframe_final_step(final_count)
		} else {
			start_at, end_at := style_keyframe_crossfade_endpoints(run)
			return start_at + (end_at - start_at) * unit_clamp(elapsed / eff_duration), true, false
		}
	} else {
		iterations := elapsed / eff_duration
		if !eff_infinite && iterations >= eff_count {
			finished = true
			if run.spec.fill_mode !in ['forwards', 'both'] { return 0, false, true }
			cycle, position = style_keyframe_final_step(eff_count)
		} else {
			cycle = math.floor(iterations)
			position = math.fmod(iterations, 1)
		}
	}
	return style_keyframe_directed(run.spec.direction, cycle, position), true, finished
}

fn style_apply_property_pair(el Element, from AnimationProperty, to AnimationProperty, progress f64) Element {
	start := apply_animation_targets(el, AnimationTargets{ properties: [from] }, 1)
	return apply_animation_targets(start, AnimationTargets{ properties: [to] }, progress)
}

fn style_apply_track_at(el Element, track StyleKeyframeTrack, position f64, spec StyleAnimation) Element {
	for stop in 1 .. track.stops.len {
		left := track.stops[stop - 1]
		right := track.stops[stop]
		if position > right.at && stop < track.stops.len - 1 { continue }
		progress := unit_clamp((position - left.at) / (right.at - left.at))
		eased := apply_animation_transition(Animation{ transition: spec.timing, transition_fn: spec.timing_fn }, progress)
		return style_apply_property_pair(el, left.value, right.value, eased)
	}
	return el
}

// Called under the animation runtime mutex, alongside the imperative pass.
fn apply_style_animation_node(declared Element, now i64, motion_mode EffectiveMotionMode) (Element, bool) {
	mut runtime := animation_runtime()
	mut state := runtime.style_runs[declared.id] or { return declared, false }
	mut out := declared
	for i in 0 .. state.animations.len {
		mut kf_run := state.animations[i]
		position, contributes, finished := style_keyframe_position(kf_run, now, motion_mode)
		if finished && motion_mode != .full && !kf_run.spec.infinite {
			kf_run.ended_early = true
		}
		kf_run.finished = finished
		state.animations[i] = kf_run
		if !contributes { continue }
		clock := if kf_run.paused { kf_run.paused_at } else { now }
		elapsed := f64(clock - kf_run.started_at) / 1000.0 - kf_run.spec.delay
		if !finished && elapsed >= 0 && style_keyframe_is_crossfade(kf_run, motion_mode) {
			eff_duration, _, _, _ := reduced_motion_keyframe_timing(kf_run, motion_mode)
			start_at, end_at := style_keyframe_crossfade_endpoints(kf_run)
			t := unit_clamp(elapsed / eff_duration)
			for track in kf_run.tracks {
				from_val := style_property_value(style_apply_track_at(out, track, start_at, kf_run.spec), track.property)
				to_val := style_property_value(style_apply_track_at(out, track, end_at, kf_run.spec), track.property)
				out = style_apply_property_pair(out, from_val, to_val, t)
			}
			continue
		}
		for track in kf_run.tracks {
			out = style_apply_track_at(out, track, position, kf_run.spec)
		}
	}
	// CSS transitions have precedence over keyframe animation values.
	for name, run in state.transitions {
		eff_duration, snap := reduced_motion_transition_duration(name, run.spec.duration,
			motion_mode)
		if snap {
			state.transitions.delete(name)
			continue
		}
		elapsed := f64(now - run.started_at) / 1000.0 - run.spec.delay
		if elapsed >= eff_duration {
			state.transitions.delete(name)
			continue
		}
		progress := unit_clamp(elapsed / eff_duration)
		// Crossfade fades linearly so overshooting cubic-bezier curves never reverse or clip.
		mut eased := progress
		if motion_mode != .crossfade {
			eased = apply_animation_transition(Animation{ transition: run.spec.timing, transition_fn: run.spec.timing_fn }, progress)
		}
		out = style_apply_property_pair(out, run.start, run.target, eased)
	}
	runtime.style_runs[declared.id] = state
	return out, true
}

fn style_animation_needs_frame(id string) bool {
	runtime := animation_runtime()
	state := runtime.style_runs[id] or { return false }
	return state.transitions.len > 0 || state.animations.any(!it.paused && !it.finished)
}

fn style_runs_need_frames(style_runs map[string]StyleElementAnimations, now i64, motion_mode EffectiveMotionMode) bool {
	for _, state in style_runs {
		for name, run in state.transitions {
			eff_duration, snap := reduced_motion_transition_duration(name, run.spec.duration,
				motion_mode)
			if snap { continue }
			if f64(now - run.started_at) <= (eff_duration + run.spec.delay) * 1000 + 34 {
				return true
			}
		}
		for run in state.animations {
			if run.paused || run.finished { continue }
			eff_duration, eff_count, eff_infinite, snap := reduced_motion_keyframe_timing(run,
				motion_mode)
			if snap { continue }
			if eff_infinite || f64(now - run.started_at) <= (eff_duration * eff_count + run.spec.delay) * 1000 + 34 {
				return true
			}
		}
	}
	return false
}

fn element_has_style_animation_specs(el Element) bool {
	if el.style_transitions.len > 0 || el.style_animations.len > 0 || el.style_transition_values.len > 0 || el.style_animation_values.len > 0 {
		return true
	}
	return el.children.any(element_has_style_animation_specs(it))
}
