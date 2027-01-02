@[has_globals]
module ui

// Ids are unique within one window only, so whatever the library remembers by id from
// one build to the next belongs to the window it was built for. The state of the
// current window lives where the rest of the code looks for it; that of the others is
// parked here until their turn comes. Window 0 is the main one, and the only one on
// backends that have no others.
struct WindowScope {
mut:
	runs                  map[string]AnimationRun
	style_runs            map[string]StyleElementAnimations
	style_prev_elements   map[string]Element
	style_prev_valid      bool
	field_errors          map[string]FieldErrorEntry
	field_entry_text      map[string]string
	field_commit_handlers map[string]FieldCommitFn
	vml_bindings          map[string]CompiledVmlBinding
}

__global g_window_scope = u64(0)

// Guarded by the animation runtime's mutex, like the runs it holds: the animation
// driver looks through them from a thread of its own.
__global g_parked_window_scopes = map[u64]WindowScope{}

// set_window_scope makes the remembered state of a window the current one.
fn set_window_scope(id u64) {
	if id == g_window_scope {
		return
	}
	mut runtime := animation_runtime()
	mut bindings := compiled_vml_binding_registry()
	runtime.mutex.lock()
	g_parked_window_scopes[g_window_scope] = WindowScope{
		runs:                  runtime.runs.move()
		style_runs:            runtime.style_runs.move()
		style_prev_elements:   g_style_prev_elements.move()
		style_prev_valid:      g_style_prev_valid
		field_errors:          g_field_errors.move()
		field_entry_text:      g_field_entry_text.move()
		field_commit_handlers: g_field_commit_handlers.move()
		vml_bindings:          bindings.bindings.move()
	}
	mut next := g_parked_window_scopes[id] or { WindowScope{} }
	runtime.runs = next.runs.move()
	runtime.style_runs = next.style_runs.move()
	g_style_prev_elements = next.style_prev_elements.move()
	g_style_prev_valid = next.style_prev_valid
	g_field_errors = next.field_errors.move()
	g_field_entry_text = next.field_entry_text.move()
	g_field_commit_handlers = next.field_commit_handlers.move()
	bindings.bindings = next.vml_bindings.move()
	g_parked_window_scopes.delete(id)
	g_window_scope = id
	runtime.mutex.unlock()
}

// drop_window_scope forgets a window that has closed. Its animations would otherwise
// keep the driver going.
fn drop_window_scope(id u64) {
	runtime := animation_runtime()
	runtime.mutex.lock()
	g_parked_window_scopes.delete(id)
	runtime.mutex.unlock()
}
