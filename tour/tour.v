module tour

// Guided tour (coachmark walkthrough) state: which step is shown, whether its anchor is mounted,
// and which tour version the user has already finished or dismissed. No imports, no clock.

pub const max_steps_limit = 64 // Steps in one tour.
pub const max_id_len = 128 // Bytes in a step id or an anchor id.
pub const max_anchors_limit = 1_024 // Anchor ids in one set_anchors call.

// TourPhase starts with .idle, so a tour that was never started shows nothing.
pub enum TourPhase {
	idle
	active
	paused
	completed
	dismissed
}

// MissingAnchorPolicy decides what happens to a step whose anchor is not mounted.
pub enum MissingAnchorPolicy {
	skip  // Pass over the step if it is skippable, else pause on it.
	pause // Pause on the step until its anchor is mounted.
}

pub enum TourKey {
	next
	prev
	escape
}

// StepSpec is one step. An empty anchor_id is a centered card, which needs no anchor.
pub struct StepSpec {
pub:
	id        string
	anchor_id string
	skippable bool = true // Under .skip, false makes the tour pause on the step instead.
}

pub struct TourConfig {
pub:
	version         u32                 = 1 // Bump it when the content changes, so users see the new tour.
	missing_anchor  MissingAnchorPolicy = .skip
	allow_dismiss   bool                = true
	resume_on_start bool                = true // start() on a paused tour keeps its step instead of starting over.
}

pub struct TourState {
pub:
	phase             TourPhase
	version           u32
	seen_version      u32 // Persist this; completion or dismissal updates it to max(seen_version, version).
	should_auto_show  bool
	current_index     int // -1 unless the tour is active or paused.
	current_step_id   string
	current_anchor_id string
	total_steps       int
	available_steps   int
	visited_count     int // Distinct steps shown as active since the last start from the beginning.
	can_go_prev       bool
	can_go_next       bool // next() on the last available step completes the tour.
}

// Tour is the walkthrough state. Construct it with new_tour: Tour{} fails closed, and so does
// one decoded from JSON, which skips every field.
pub struct Tour {
	initialized bool           @[skip]
	config      TourConfig     @[skip]
	steps       []StepSpec     @[skip]
	step_index  map[string]int @[skip] // Built once and never changed, so value copies may share it.
mut:
	// Value copies share these slices, so every change assigns a new slice instead of writing into one.
	anchors       []string  @[skip]
	visited       []bool    @[skip]
	phase         TourPhase @[skip]
	current_index int       @[skip]
	seen_version  u32       @[skip]
}

// new_tour creates an idle tour. seen_version is the value saved from an earlier state().
pub fn new_tour(config TourConfig, steps []StepSpec, seen_version u32) !Tour {
	if config.version == 0 { return error('tour: version must be at least 1') }
	if config.missing_anchor !in [MissingAnchorPolicy.skip, .pause]! {
		return error('tour: unknown missing_anchor policy')
	}
	if steps.len == 0 || steps.len > max_steps_limit {
		return error('tour: a tour needs 1 to ${max_steps_limit} steps')
	}
	mut index := map[string]int{}
	for i, step in steps {
		check_id('step id', &step.id)!
		if step.anchor_id != '' { check_id('anchor_id', &step.anchor_id)! }
		if step.id in index { return error('tour: step ids must be unique') }
		index[step.id] = i
	}
	return Tour{
		initialized:   true
		config:        config
		steps:         steps.clone()
		step_index:    index
		visited:       []bool{len: steps.len}
		current_index: -1
		seen_version:  seen_version
	}
}

// set_anchors replaces the mounted anchor ids, keeping one of each duplicate, and moves a running
// tour off a step whose anchor went away, or back onto a paused step whose anchor came back.
pub fn (mut t Tour) set_anchors(anchors []string) !TourState {
	t.check_ready()!
	if anchors.len > max_anchors_limit { return error('tour: too many anchors') }
	mut seen := map[string]bool{}
	mut mounted := []string{cap: anchors.len}
	for anchor in anchors {
		check_id('anchor', &anchor)!
		if anchor !in seen {
			seen[anchor] = true
			mounted << anchor
		}
	}
	t.anchors = mounted
	if t.phase in [TourPhase.active, .paused]! { t.settle() }
	return t.state()
}

// start shows the first step that is not passed over. It leaves an active tour as it is, and also
// a paused one with resume_on_start, which waits for set_anchors.
pub fn (mut t Tour) start() !TourState {
	t.check_ready()!
	if t.phase == .active { return t.state() }
	if t.phase == .paused && t.config.resume_on_start { return t.state() }
	t.visited = []bool{len: t.steps.len}
	first := t.stop_from(0, 1)
	t.land(if first < 0 { 0 } else { first })
	return t.state()
}

// next shows the next step that is not passed over, or completes the tour after the last one.
pub fn (mut t Tour) next() !TourState {
	t.check_ready()!
	if t.phase != .active { return error('tour: next needs an active tour') }
	following := t.stop_from(t.current_index + 1, 1)
	if following < 0 { return t.finish(.completed) }
	t.land(following)
	return t.state()
}

// prev shows the nearest earlier step that is not passed over, and is an error when there is none.
pub fn (mut t Tour) prev() !TourState {
	t.check_running()!
	earlier := t.stop_from(t.current_index - 1, -1)
	if earlier < 0 { return error('tour: there is no earlier step') }
	t.land(earlier)
	return t.state()
}

// jump_to moves a running tour to a step, unless that step is passed over right now.
pub fn (mut t Tour) jump_to(step_id string) !TourState {
	t.check_running()!
	check_id('step_id', &step_id)!
	target := t.step_index[step_id] or { return error('tour: unknown step id') }
	if !t.stops_at(target) { return error('tour: that step is skipped right now') }
	t.land(target)
	return t.state()
}

// dismiss ends a running tour early. Like completing it, it marks the version as seen.
pub fn (mut t Tour) dismiss() !TourState {
	t.check_ready()!
	if !t.config.allow_dismiss { return error('tour: this tour cannot be dismissed') }
	if t.phase !in [TourPhase.active, .paused]! { return error('tour: the tour is not running') }
	return t.finish(.dismissed)
}

// handle_key maps .next, .prev and .escape to next, prev and dismiss.
pub fn (mut t Tour) handle_key(key TourKey) !TourState {
	t.check_ready()!
	if key !in [TourKey.next, .prev, .escape]! { return error('tour: unknown key') }
	if key == .next { return t.next()! }
	if key == .prev { return t.prev()! }
	return t.dismiss()!
}

// reset makes the tour idle and forgets visited steps. clear_seen also forgets the seen version.
pub fn (mut t Tour) reset(clear_seen bool) !TourState {
	t.check_ready()!
	t.phase = .idle
	t.current_index = -1
	t.visited = []bool{len: t.steps.len}
	if clear_seen { t.seen_version = 0 }
	return t.state()
}

// is_initialized reports whether new_tour created the tour.
pub fn (t &Tour) is_initialized() bool { return t.initialized }

// state returns TourState{ current_index: -1 } for a tour that new_tour did not create.
pub fn (t &Tour) state() TourState {
	if !t.initialized { return TourState{ current_index: -1 } }
	running := t.phase in [TourPhase.active, .paused]!
	cur := if running { t.current_index } else { -1 }
	mut ready := 0
	for i in 0 .. t.steps.len {
		if t.available(i) { ready++ }
	}
	mut shown := 0
	for was_shown in t.visited {
		if was_shown { shown++ }
	}
	return TourState{
		phase:             t.phase
		version:           t.config.version
		seen_version:      t.seen_version
		should_auto_show:  t.phase == .idle && t.seen_version < t.config.version
		current_index:     cur
		current_step_id:   if running { t.steps[cur].id } else { '' }
		current_anchor_id: if running { t.steps[cur].anchor_id } else { '' }
		total_steps:       t.steps.len
		available_steps:   ready
		visited_count:     shown
		can_go_prev:       running && t.stop_from(cur - 1, -1) >= 0
		can_go_next:       t.phase == .active
	}
}

// is_step_visited reports whether a step was shown as active since the last start from the beginning.
pub fn (t &Tour) is_step_visited(step_id string) !bool {
	t.check_ready()!
	check_id('step_id', &step_id)!
	target := t.step_index[step_id] or { return error('tour: unknown step id') }
	return t.visited[target]
}

fn (t &Tour) check_ready() ! {
	if !t.initialized { return error('tour: create the tour with new_tour') }
}

fn (t &Tour) check_running() ! {
	t.check_ready()!
	if t.phase !in [TourPhase.active, .paused]! { return error('tour: the tour is not running') }
}

fn (t &Tour) available(i int) bool {
	anchor := t.steps[i].anchor_id
	return anchor == '' || anchor in t.anchors
}

// stops_at is false only for a step that .skip passes over: skippable and without its anchor.
fn (t &Tour) stops_at(i int) bool {
	return t.config.missing_anchor == .pause || t.available(i) || !t.steps[i].skippable
}

// stop_from returns the first step from index from, going by delta (1 or -1), where the tour stops.
fn (t &Tour) stop_from(from int, delta int) int {
	for i := from; i >= 0 && i < t.steps.len; i += delta {
		if t.stops_at(i) { return i }
	}
	return -1
}

// land shows step i, or pauses on it while its anchor is missing.
fn (mut t Tour) land(i int) {
	t.current_index = i
	t.phase = if t.available(i) { TourPhase.active } else { TourPhase.paused }
	if t.phase == .active && !t.visited[i] {
		mut shown := t.visited.clone()
		shown[i] = true
		t.visited = shown
	}
}

// settle keeps a running tour on its step while the anchor is there. Otherwise .skip moves off a
// skippable step to the nearest stop ahead, or else behind. Any other tour pauses in place.
// A stop can be an unskippable step without its anchor, where land pauses.
fn (mut t Tour) settle() {
	cur := t.current_index
	if t.available(cur) {
		t.land(cur)
		return
	}
	if t.config.missing_anchor == .skip && t.steps[cur].skippable {
		mut target := t.stop_from(cur + 1, 1)
		if target < 0 { target = t.stop_from(cur - 1, -1) }
		if target >= 0 {
			t.land(target)
			return
		}
	}
	t.phase = .paused
}

fn (mut t Tour) finish(phase TourPhase) TourState {
	t.phase = phase
	t.current_index = -1
	if t.seen_version < t.config.version { t.seen_version = t.config.version }
	return t.state()
}

// check_id borrows the id so callers can still use it, and keeps rejected input out of errors.
fn check_id(label string, text &string) ! {
	if text.len == 0 || text.len > max_id_len || !valid_id(text) {
		return error('tour: ${label} must be 1 to ${max_id_len} bytes of UTF-8 without white space or controls')
	}
}

// valid_id accepts UTF-8 (RFC 3629) without C0, DEL, C1, the 25 White_Space characters or the
// 12 bidirectional controls, which can make an id look like another one.
fn valid_id(text &string) bool {
	mut i := 0
	for i < text.len {
		code, width := decode_at(text, i)
		is_control := code < 0x20 || (code >= 0x7f && code <= 0x9f)
		is_space := (code >= 0x2000 && code <= 0x200a)
			|| code in [u32(0x20), 0xa0, 0x1680, 0x2028, 0x2029, 0x202f, 0x205f, 0x3000]!
		is_bidi := code in [u32(0x061c), 0x200e, 0x200f]! || (code >= 0x202a && code <= 0x202e)
			|| (code >= 0x2066 && code <= 0x2069)
		if width == 0 || is_control || is_space || is_bidi { return false }
		i += width
	}
	return true
}

// decode_at returns the code point at byte i and its width, or width 0 when malformed.
fn decode_at(text &string, i int) (u32, int) {
	lead := u32((*text)[i])
	if lead < 0x80 { return lead, 1 }
	width := utf8_char_len(u8(lead))
	if lead < 0xc2 || lead > 0xf4 || width > text.len - i { return 0, 0 }
	mut code := lead & (u32(0x7f) >> u32(width))
	for k in i + 1 .. i + width {
		byte_value := (*text)[k]
		if (byte_value & 0xc0) != 0x80 { return 0, 0 }
		code = (code << 6) | u32(byte_value & 0x3f)
	}
	if (width == 3 && code < 0x800) || (width == 4 && code < 0x10000) { return 0, 0 }
	if code > 0x10ffff || (code >= 0xd800 && code <= 0xdfff) { return 0, 0 }
	return code, width
}
