@[has_globals]
module ui

fn testsuite_begin() {
	// The system's reduced motion setting would skip the animations.
	set_reduced_motion_policy(.allow)
}

// A box that slides to x over a second, in a window that reuses the same ids.
fn sliding_tree(x int) Element {
	return screen(0xffffff, [
		Element{
			...view('box', rect(x, 0, 10, 10), BoxStyle{}, [])
			style_transitions: [
				StyleTransition{
					properties: ['x']
					duration:   1.0
				},
			]
		},
	])
}

fn spinning_tree() Element {
	return with_stylesheet(screen(0xffffff, [
		Element{
			...view('box', rect(0, 0, 10, 10), BoxStyle{}, [])
			style_animations: [
				StyleAnimation{
					name:            'spin'
					duration:        1.0
					iteration_count: 1
					infinite:        true
				},
			]
		},
	]), Stylesheet{
		keyframes: {
			'spin': StyleKeyframes{
				name:  'spin'
				stops: [
					StyleKeyframe{
						stop:         0
						declarations: [StyleDeclaration{
							prop:  'rotation'
							value: '0'
						}]
					},
					StyleKeyframe{
						stop:         1
						declarations: [StyleDeclaration{
							prop:  'rotation'
							value: '360'
						}]
					},
				]
			}
		}
	})
}

fn box_x(root Element, now i64) f64 {
	return apply_widget_animations_at(root, now).children[0].frame.x
}

fn reset_window_scopes() {
	set_window_scope(0)
	g_parked_window_scopes = map[u64]WindowScope{}
	g_animation_runtime.runs = map[string]AnimationRun{}
	clear_style_animations()
	reset_field_validation_host_state()
	reset_compiled_vml_bindings()
}

// Every frame of an animation rebuilds all the windows, one after the other.
fn test_building_another_window_leaves_a_transition_running() {
	reset_window_scopes()
	style_animation_drive_at(sliding_tree(0), 1000)
	set_window_scope(1)
	style_animation_drive_at(sliding_tree(500), 1000)
	assert box_x(sliding_tree(500), 1000) == 500

	set_window_scope(0)
	style_animation_drive_at(sliding_tree(100), 1000)
	for now in [i64(1250), 1500] {
		set_window_scope(1)
		style_animation_drive_at(sliding_tree(500), now)
		assert box_x(sliding_tree(500), now) == 500
		set_window_scope(0)
		style_animation_drive_at(sliding_tree(100), now)
		x := box_x(sliding_tree(100), now)
		assert x > 0 && x < 100
	}
	assert box_x(sliding_tree(100), 2001) == 100
	assert !animations_need_frames(5000)
	reset_window_scopes()
}

fn test_building_another_window_does_not_restart_keyframes() {
	reset_window_scopes()
	style_animation_drive_at(spinning_tree(), 1000)
	set_window_scope(1)
	style_animation_drive_at(screen(0xffffff, [view('other', rect(0, 0, 1, 1), BoxStyle{}, [])]),
		1100)
	set_window_scope(0)
	style_animation_drive_at(spinning_tree(), 1200)
	assert animation_runtime().style_runs['box'].animations[0].started_at == 1000
	reset_window_scopes()
}

fn test_the_driver_follows_every_window_until_it_closes() {
	reset_window_scopes()
	set_window_scope(1)
	style_animation_drive_at(spinning_tree(), 1000)
	set_window_scope(2)
	start_widget_animation_at('box', animation(duration: 1, x: 50).repeating(), 1000, false)
	set_window_scope(0)
	assert animation_runtime().runs.len == 0 && animation_runtime().style_runs.len == 0
	assert animations_need_frames(90_000)
	drop_window_scope(1)
	assert animations_need_frames(90_000)
	drop_window_scope(2)
	assert !animations_need_frames(90_000)
	assert g_parked_window_scopes.len == 0
	reset_window_scopes()
}

fn test_animations_reach_only_the_window_that_started_them() {
	reset_window_scopes()
	still := screen(0xffffff, [view('box', rect(0, 0, 10, 10), BoxStyle{}, [])])
	set_window_scope(1)
	start_widget_animation_at('box', animation(duration: 1, x: 50), 1000, false)
	assert box_x(still, 1000) == 0
	set_window_scope(0)
	assert box_x(still, 1500) == 0
	set_window_scope(1)
	assert box_x(still, 1500) == 25
	reset_window_scopes()
}

fn test_a_new_sheet_restyles_every_window() {
	for change in [fn () {
		set_global_stylesheet(Stylesheet{})
	}, clear_global_stylesheet] {
		reset_window_scopes()
		style_animation_drive_at(spinning_tree(), 1000)
		set_window_scope(1)
		style_animation_drive_at(spinning_tree(), 1000)
		set_window_scope(0)
		assert animation_runtime().style_runs.len == 1
		assert g_parked_window_scopes[1].style_runs.len == 1
		change()
		for window in [u64(0), 1] {
			set_window_scope(window)
			assert animation_runtime().style_runs.len == 0 && !style_animation_history_exists()
		}
	}
	reset_window_scopes()
}

fn test_fields_and_bindings_belong_to_their_window() {
	reset_window_scopes()
	set_field_error('name', 'Required')
	register_compiled_vml_binding('bold', 'pressed', 'app.bold')
	set_window_scope(1)
	assert field_error('name') == ''
	assert compiled_vml_binding_registry().bindings.len == 0
	set_field_error('name', 'Too long')
	reset_compiled_vml_bindings()
	set_window_scope(0)
	assert field_error('name') == 'Required'
	assert compiled_vml_binding_registry().bindings['bold'].target == 'app.bold'
	reset_window_scopes()
}
