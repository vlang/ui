module ui

import sync

type FrameTask = fn ()

// RenderReason describes why a custom-renderer frame was requested.
pub enum RenderReason {
	build
	paint
	surface
	animation
	timer
	worker
	presentation
}

const build_reason_mask = u8((1 << int(RenderReason.build)) | (1 << int(RenderReason.surface)) | (1 << int(RenderReason.animation)) | (1 << int(RenderReason.worker)))

@[inline]
fn render_reason_bit(reason RenderReason) u8 {
	return u8(1) << u8(reason)
}

// RenderStats separates callbacks from actual work. Skipping builds and draws
// does not imply that the platform event loop stopped waking up.
pub struct RenderStats {
pub:
	callbacks             u64
	builds                u64
	draws                 u64
	flushes               u64
	coalesced             u64
	requests              u64
	generation            u64
	finished_generation   u64
	pending               bool
	in_flight             bool
	pending_reasons       []RenderReason
	next_deadline         i64 = -1
	animation_active      bool
	presentation_required bool
	suspended             bool
	closed                bool
}

struct FrameWork {
	generation u64
	serial     u64
	build      bool
	draw       bool
	reasons    []RenderReason
}

// Each renderer context owns one coordinator. The lock protects only scheduler
// state; builders, drawing and posted callbacks always run outside it.
@[heap]
struct FrameCoordinator {
	mutex &sync.Mutex = sync.new_mutex()
mut:
	callbacks             u64
	builds                u64
	draws                 u64
	flushes               u64
	coalesced             u64
	requests              u64
	generation            u64
	finished_generation   u64
	pending_reasons       []RenderReason
	pending_mask          u8
	presentation_reasons  []RenderReason = [RenderReason.presentation]
	next_serial           u64
	active_serial         u64
	next_deadline         i64 = -1
	animation_active      bool
	presentation_required bool
	suspended             bool
	closed                bool
	tasks                 []FrameTask
	// wake_fn is the loop wake for fully manual refresh modes: invalidate,
	// deadlines and animation continuation call it so a suppressed frame
	// callback still runs. It must only touch the platform loop's own
	// synchronization; it runs under the coordinator mutex.
	wake_fn fn () = unsafe { nil }
}

fn new_frame_coordinator() &FrameCoordinator {
	mut coordinator := &FrameCoordinator{
		pending_reasons: []RenderReason{cap: 8}
		tasks:           []FrameTask{cap: 8}
	}
	coordinator.invalidate(.surface)
	return coordinator
}

// Some platform loops present their swapchain after every callback, even when
// UI issues no commands. Those backends must paint the retained declaration on
// idle callbacks until the embedder can suppress presentation itself; X11 does
// so once sokol honors sapp_set_present_on_demand (see on_init in ui_immediate.c.v).
fn (mut coordinator FrameCoordinator) set_presentation_required(required bool) {
	coordinator.mutex.lock()
	defer { coordinator.mutex.unlock() }
	if !coordinator.closed {
		coordinator.presentation_required = required
	}
}

fn (mut coordinator FrameCoordinator) invalidate(reason RenderReason) {
	coordinator.mutex.lock()
	defer { coordinator.mutex.unlock() }
	coordinator.invalidate_locked(reason)
}

fn (mut coordinator FrameCoordinator) invalidate_locked(reason RenderReason) {
	if coordinator.closed {
		return
	}
	coordinator.requests++
	coordinator.generation++
	bit := render_reason_bit(reason)
	if (coordinator.pending_mask & bit) == 0 {
		coordinator.pending_mask |= bit
		coordinator.pending_reasons << reason
		// New work the loop may not know about: in fully manual refresh modes
		// the frame callback stays suppressed between asks, so new pending work
		// must wake it. Under platform-controlled loops the wake is a cheap
		// redundant flag flip.
		if coordinator.wake_fn != unsafe { nil } {
			coordinator.wake_fn()
		}
	} else {
		coordinator.coalesced++
	}
}

// set_wake_fn installs the loop wake used by manual refresh modes. Pass nil to
// detach it.
pub fn (mut coordinator FrameCoordinator) set_wake_fn(wake fn ()) {
	coordinator.mutex.lock()
	defer { coordinator.mutex.unlock() }
	coordinator.wake_fn = wake
}

// arriving while the caller works therefore belong to the following frame.
// now and deadlines use the same caller-supplied monotonic millisecond clock.
fn (mut coordinator FrameCoordinator) begin_frame(now i64) ?FrameWork {
	coordinator.mutex.lock()
	defer { coordinator.mutex.unlock() }
	coordinator.callbacks++
	if coordinator.closed || coordinator.suspended || coordinator.active_serial != 0 {
		return none
	}
	if coordinator.next_deadline >= 0 && now >= coordinator.next_deadline {
		coordinator.next_deadline = -1
		coordinator.invalidate_locked(.timer)
	}
	if coordinator.animation_active {
		coordinator.invalidate_locked(.animation)
	}
	if coordinator.pending_reasons.len == 0 {
		if !coordinator.presentation_required {
			return none
		}
		// This is a platform presentation requirement, not a new invalidation.
		// Keep request/generation counters about actual application work and
		// reuse the pre-allocated presentation slice without allocating.
		coordinator.next_serial++
		coordinator.active_serial = coordinator.next_serial
		return FrameWork{
			generation: coordinator.generation
			serial:     coordinator.active_serial
			build:      false
			draw:       true
			reasons:    coordinator.presentation_reasons
		}
	}
	reasons := coordinator.pending_reasons
	build := (coordinator.pending_mask & build_reason_mask) != 0
	coordinator.pending_reasons = []RenderReason{cap: 8}
	coordinator.pending_mask = 0
	coordinator.next_serial++
	coordinator.active_serial = coordinator.next_serial
	return FrameWork{
		generation: coordinator.generation
		serial:     coordinator.active_serial
		build:      build
		draw:       true
		reasons:    reasons
	}
}

// begin_frame_into is the zero-allocation warm-frame counterpart to begin_frame:
// it swaps the pending reasons buffer with `scratch` (which retains its capacity
// across frames) instead of allocating a fresh array each frame.
fn (mut coordinator FrameCoordinator) begin_frame_into(now i64, mut scratch []RenderReason) ?FrameWork {
	coordinator.mutex.lock()
	defer { coordinator.mutex.unlock() }
	coordinator.callbacks++
	if coordinator.closed || coordinator.suspended || coordinator.active_serial != 0 {
		return none
	}
	if coordinator.next_deadline >= 0 && now >= coordinator.next_deadline {
		coordinator.next_deadline = -1
		coordinator.invalidate_locked(.timer)
	}
	if coordinator.animation_active {
		coordinator.invalidate_locked(.animation)
	}
	if coordinator.pending_reasons.len == 0 {
		if !coordinator.presentation_required {
			return none
		}
		coordinator.next_serial++
		coordinator.active_serial = coordinator.next_serial
		return FrameWork{
			generation: coordinator.generation
			serial:     coordinator.active_serial
			build:      false
			draw:       true
			reasons:    coordinator.presentation_reasons
		}
	}
	build := (coordinator.pending_mask & build_reason_mask) != 0
	scratch.clear()
	unsafe {
		reasons := coordinator.pending_reasons
		coordinator.pending_reasons = scratch
		scratch = reasons
		coordinator.pending_mask = 0
		coordinator.next_serial++
		coordinator.active_serial = coordinator.next_serial
		return FrameWork{
			generation: coordinator.generation
			serial:     coordinator.active_serial
			build:      build
			draw:       true
			reasons:    reasons
		}
	}
}

fn (mut coordinator FrameCoordinator) next_deadline() i64 {
	coordinator.mutex.lock()
	defer { coordinator.mutex.unlock() }
	return coordinator.next_deadline
}

fn (mut coordinator FrameCoordinator) finish_frame(work FrameWork) {
	coordinator.mutex.lock()
	defer { coordinator.mutex.unlock() }
	if coordinator.closed || work.serial == 0 || coordinator.active_serial != work.serial {
		return
	}
	coordinator.active_serial = 0
	coordinator.finished_generation = work.generation
	coordinator.flushes++
}

fn (mut coordinator FrameCoordinator) record_build() {
	coordinator.mutex.lock()
	defer { coordinator.mutex.unlock() }
	coordinator.builds++
}

fn (mut coordinator FrameCoordinator) record_draw() {
	coordinator.mutex.lock()
	defer { coordinator.mutex.unlock() }
	coordinator.draws++
}

// A negative deadline cancels the pending visual timer. The renderer combines
// its tooltip, cursor and other visual timers into the earliest deadline.
fn (mut coordinator FrameCoordinator) set_deadline(at i64) {
	coordinator.mutex.lock()
	defer { coordinator.mutex.unlock() }
	if coordinator.closed || coordinator.suspended {
		return
	}
	coordinator.next_deadline = at
}

fn (mut coordinator FrameCoordinator) set_animation_active(active bool) {
	coordinator.mutex.lock()
	defer { coordinator.mutex.unlock() }
	if !coordinator.closed {
		coordinator.animation_active = active
		// A running animation expects its next frame: in fully manual refresh
		// modes the loop stays suppressed between asks, so continuation must
		// wake it.
		if active && coordinator.wake_fn != unsafe { nil } {
			coordinator.wake_fn()
		}
	}
}

fn (mut coordinator FrameCoordinator) suspend() {
	coordinator.mutex.lock()
	defer { coordinator.mutex.unlock() }
	if !coordinator.closed {
		coordinator.suspended = true
		coordinator.next_deadline = -1
	}
}

fn (mut coordinator FrameCoordinator) resume() {
	coordinator.mutex.lock()
	defer { coordinator.mutex.unlock() }
	if coordinator.closed || !coordinator.suspended {
		return
	}
	coordinator.suspended = false
	coordinator.invalidate_locked(.surface)
}

fn (mut coordinator FrameCoordinator) close() {
	coordinator.mutex.lock()
	defer { coordinator.mutex.unlock() }
	coordinator.closed = true
	coordinator.suspended = false
	coordinator.animation_active = false
	coordinator.next_deadline = -1
	coordinator.active_serial = 0
	coordinator.pending_mask = 0
	coordinator.pending_reasons.clear()
	coordinator.tasks.clear()
}

fn (mut coordinator FrameCoordinator) is_closed() bool {
	coordinator.mutex.lock()
	defer { coordinator.mutex.unlock() }
	return coordinator.closed
}

fn (mut coordinator FrameCoordinator) post(task FrameTask) bool {
	coordinator.mutex.lock()
	defer { coordinator.mutex.unlock() }
	if coordinator.closed {
		return false
	}
	coordinator.tasks << task
	coordinator.invalidate_locked(.worker)
	return true
}

// The UI thread drains business callbacks even while drawing is suspended.
// A callback can post another callback or invalidate without holding this lock.
// Close and callback execution belong to the UI thread; close cancels the queue.
fn (mut coordinator FrameCoordinator) take_tasks() []FrameTask {
	coordinator.mutex.lock()
	defer { coordinator.mutex.unlock() }
	if coordinator.closed || coordinator.active_serial != 0 || coordinator.tasks.len == 0 {
		return []FrameTask{}
	}
	tasks := coordinator.tasks
	coordinator.tasks = []FrameTask{cap: 8}
	// A callback in an earlier batch can post another task before begin_frame.
	// Its post may have been acknowledged by that frame while the task itself
	// waited for the next drain. Delivery must still invalidate its own frame.
	if (coordinator.pending_mask & render_reason_bit(.worker)) == 0 {
		coordinator.invalidate_locked(.worker)
	}
	return tasks
}

// drain_tasks_into swaps queued tasks into `out` while retaining both buffers'
// capacities across frames (zero allocations when empty or warm).
fn (mut coordinator FrameCoordinator) drain_tasks_into(mut out []FrameTask) {
	out.clear()
	coordinator.mutex.lock()
	defer { coordinator.mutex.unlock() }
	if coordinator.closed || coordinator.active_serial != 0 || coordinator.tasks.len == 0 {
		return
	}
	unsafe {
		tasks := coordinator.tasks
		coordinator.tasks = out
		out = tasks
	}
	if (coordinator.pending_mask & render_reason_bit(.worker)) == 0 {
		coordinator.invalidate_locked(.worker)
	}
}

fn (mut coordinator FrameCoordinator) stats() RenderStats {
	coordinator.mutex.lock()
	defer { coordinator.mutex.unlock() }
	return RenderStats{
		callbacks:             coordinator.callbacks
		builds:                coordinator.builds
		draws:                 coordinator.draws
		flushes:               coordinator.flushes
		coalesced:             coordinator.coalesced
		requests:              coordinator.requests
		generation:            coordinator.generation
		finished_generation:   coordinator.finished_generation
		pending:               coordinator.pending_reasons.len > 0
		in_flight:             coordinator.active_serial != 0
		pending_reasons:       if coordinator.pending_reasons.len > 0 {
			coordinator.pending_reasons.clone()
		} else {
			[]RenderReason{}
		}
		next_deadline:         coordinator.next_deadline
		animation_active:      coordinator.animation_active
		presentation_required: coordinator.presentation_required
		suspended:             coordinator.suspended
		closed:                coordinator.closed
	}
}

// UiDispatcher is a lifetime-safe handle for delivering worker results to the
// custom renderer's UI thread. Capture this handle before starting the worker;
// mutate the model only inside post's callback. A closed window rejects posts.
pub struct UiDispatcher {
	coordinator &FrameCoordinator = unsafe { nil }
}

pub fn (dispatcher UiDispatcher) post(task FrameTask) bool {
	if isnil(dispatcher.coordinator) {
		return false
	}
	mut coordinator := dispatcher.coordinator
	return coordinator.post(task)
}

// stats is a synchronized snapshot; reading it never requests a frame.
pub fn (dispatcher UiDispatcher) stats() RenderStats {
	if isnil(dispatcher.coordinator) {
		return RenderStats{
			closed: true
		}
	}
	mut coordinator := dispatcher.coordinator
	return coordinator.stats()
}
