@[has_globals]
module ui

// Sparse per-field validation presentation and commit-phase host state.
// State lives outside ui.Element so ordinary elements carry zero extra fields
// and showing or clearing an error never remounts an active text editor.
// The immediate backend (Linux, Android, and macOS or Windows with
// -d ui_custom_rendering) draws the caption and fires commits; the native
// backends only store this state.

// FieldCommitFn runs when a field commits its value on Enter or when focus
// leaves a field whose text changed since focus entered it.
pub type FieldCommitFn = fn (string)

// FieldErrorEntry keeps the error the framework draws apart from the due error,
// so Enter still keeps focus in an invalid field whose app draws its own message.
pub struct FieldErrorEntry {
pub:
	shown_error     string
	due_error       string
	app_draws_error bool
}

const field_error_color = u32(0xb91c1c)
const field_error_caption_gap = 2.0
const field_error_caption_font_size = 11.0

// Sparse maps keyed by field id: a field gets an entry only once it has an
// error or a commit handler, or while it holds focus (its text on entry).
__global g_field_errors = map[string]FieldErrorEntry{}
__global g_field_entry_text = map[string]string{}
__global g_field_commit_handlers = map[string]FieldCommitFn{}

// store_field_error replaces id's entry, or removes it when nothing is due, and
// asks the immediate backend for a repaint. An entry that stays the same asks
// for none, so a view that sets its errors on every build still goes idle.
fn store_field_error(id string, entry FieldErrorEntry) {
	if id == '' || entry == field_error_entry(id) {
		return
	}
	if entry.due_error == '' {
		g_field_errors.delete(id)
	} else {
		g_field_errors[id] = entry
	}
	$if (android || linux || freebsd || openbsd || netbsd || dragonfly || solaris || ((macos || windows) && ui_custom_rendering ?)) && !ui_headless ? {
		invalidate_custom_paint()
	}
}

// set_field_error records a framework-drawn validation message for id.
// Passing an empty message clears the field's error entry. An empty id is
// ignored, here and in the functions below.
pub fn set_field_error(id string, message string) {
	set_field_error_timing(id, message, false)
}

// set_field_error_timing records the field's due error while optionally
// letting the application draw its own message instead of the framework caption.
pub fn set_field_error_timing(id string, due string, app_draws bool) {
	if due == '' {
		clear_field_error(id)
		return
	}
	store_field_error(id, FieldErrorEntry{
		shown_error:     if app_draws { '' } else { due }
		due_error:       due
		app_draws_error: app_draws
	})
}

// clear_field_error removes any recorded error entry for id.
pub fn clear_field_error(id string) {
	store_field_error(id, FieldErrorEntry{})
}

// field_error returns the error message the framework should draw for id.
pub fn field_error(id string) string {
	return (g_field_errors[id] or { FieldErrorEntry{} }).shown_error
}

// field_due_error returns the due validation error for id regardless of
// whether the framework or the application draws it.
pub fn field_due_error(id string) string {
	return (g_field_errors[id] or { FieldErrorEntry{} }).due_error
}

// field_has_due_error reports whether id currently has an active due error.
pub fn field_has_due_error(id string) bool {
	return field_due_error(id) != ''
}

// field_error_entry returns the full validation presentation state for id.
pub fn field_error_entry(id string) FieldErrorEntry {
	return g_field_errors[id] or { FieldErrorEntry{} }
}

// on_field_commit registers the commit handler invoked on Enter or on blur
// when the field's text changed since focus entered.
pub fn on_field_commit(id string, handler fn (string)) {
	if id == '' {
		return
	}
	if voidptr(handler) == unsafe { nil } {
		g_field_commit_handlers.delete(id)
		return
	}
	g_field_commit_handlers[id] = handler
}

// clear_field_commit removes the commit handler registered for id.
pub fn clear_field_commit(id string) {
	if id == '' {
		return
	}
	g_field_commit_handlers.delete(id)
}

// reset_field_validation_host_state clears all sparse field validation maps
// for isolated unit and host tests.
pub fn reset_field_validation_host_state() {
	g_field_errors = map[string]FieldErrorEntry{}
	g_field_entry_text = map[string]string{}
	g_field_commit_handlers = map[string]FieldCommitFn{}
}

// field_validation_note_focus_enter snapshots current_text on focus entry.
// Cloning isolates the snapshot from manualfree text-value replacements.
fn field_validation_note_focus_enter(id string, current_text string) {
	if id == '' {
		return
	}
	g_field_entry_text[id] = current_text.clone()
}

fn field_validation_forget_entry(id string) {
	g_field_entry_text.delete(id)
}

fn field_validation_clear_entries() {
	g_field_entry_text = map[string]string{}
}

// field_validation_invoke_commit reports whether id has a handler to call.
fn field_validation_invoke_commit(id string, text_value string) bool {
	handler := g_field_commit_handlers[id] or { return false }
	handler(text_value.clone())
	return true
}

// field_validation_commit_if_changed fires commit on blur only when the text
// differs from the focus-entry snapshot so untouched Tab-through stays silent.
// It reports whether a handler ran.
fn field_validation_commit_if_changed(id string, current_text string) bool {
	entry := g_field_entry_text[id] or { return false }
	changed := current_text != entry
	// The snapshot goes before user code runs, so a handler that moves focus
	// cannot commit the same change twice.
	field_validation_forget_entry(id)
	return changed && field_validation_invoke_commit(id, current_text)
}

// field_validation_commit_enter always commits on Enter (even when unchanged)
// and reports whether an active due error requires keeping focus in the field.
// The field has no snapshot while handlers run, so one that clears the text
// and moves focus on does not commit the cleared text as well.
fn field_validation_commit_enter(id string, current_text string) bool {
	field_validation_forget_entry(id)
	field_validation_invoke_commit(id, current_text)
	return field_has_due_error(id)
}

fn field_validation_should_retain_focus(id string) bool {
	return field_has_due_error(id)
}

// field_error_caption_rect places the single-line error caption directly below
// the field frame without mutating the element's declared geometry.
fn field_error_caption_rect(field_frame Rect) Rect {
	return rect(field_frame.x, field_frame.y + field_frame.height + field_error_caption_gap,
		field_frame.width, font_line_height(field_error_caption_font_size))
}
