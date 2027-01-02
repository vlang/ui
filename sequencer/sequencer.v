// Module sequencer keeps multi-track clip timeline state for editors. It draws and plays nothing.
module sequencer

pub const default_max_tracks = 32 // Default Config.max_tracks.
pub const max_tracks_limit = 128 // Highest Config.max_tracks.
pub const default_max_clips = 1024 // Default Config.max_clips.
pub const max_clips_limit = 8192 // Highest Config.max_clips.
pub const max_id_bytes = 128 // Bytes in a track or clip id.
pub const max_label_bytes = 256 // Bytes in a label.
pub const max_time_ms = i64(86_400_000_000) // 1,000 days: far below max_i64, so no overflow.

// Config sets the limits of a timeline.
@[params]
pub struct Config {
pub:
	max_tracks int = default_max_tracks // 1 to max_tracks_limit.
	max_clips  int = default_max_clips  // 1 to max_clips_limit, on all tracks together.
	grid_ms    i64 = 1000               // 0 (no grid) to max_time_ms.
}

pub struct Track {
pub:
	id     string
	label  string
	muted  bool
	solo   bool
	locked bool // Clips on a locked track cannot be added, moved, trimmed, split or removed.
}

pub struct ClipInput {
pub:
	id       string // Unique across all tracks.
	track_id string
	label    string
	start_ms i64
	end_ms   i64 // Exclusive.
}

pub struct Clip {
pub:
	id       string
	track_id string
	label    string
	start_ms i64
	end_ms   i64 // Exclusive: a clip covers [start_ms, end_ms).
}

pub struct SnapResult {
pub:
	snapped        bool // false leaves time_ms at the raw time.
	time_ms        i64
	source_clip_id string // The clip whose edge won, or empty.
}

// Timeline is the state. Build it with new_timeline; Timeline{} and decoded JSON fail closed.
pub struct Timeline {
mut:
	initialized bool    @[skip]
	cfg         Config  @[skip]
	track_list  []Track @[skip]
	clip_list   []Clip  @[skip]
	head        i64     @[skip]
	loop_in     i64     @[skip]
	loop_out    i64     @[skip] // 0 when no loop is set; a set loop ends after its start >= 0.
}

// new_timeline checks cfg and returns an empty timeline with the playhead at 0 and no loop.
pub fn new_timeline(cfg Config) !Timeline {
	ok := cfg.max_tracks >= 1 && cfg.max_tracks <= max_tracks_limit && cfg.max_clips >= 1
		&& cfg.max_clips <= max_clips_limit && cfg.grid_ms >= 0 && cfg.grid_ms <= max_time_ms
	if !ok { return error('sequencer: a Config limit is out of range') }
	return Timeline{ initialized: true, cfg: cfg }
}

// add_track appends an unmuted, unsoloed, unlocked track.
pub fn (mut tl Timeline) add_track(id string, label string) ! {
	i := tl.track_at(id)!
	check_text(label, 'label', max_label_bytes)!
	if i >= 0 { return error('sequencer: a track with that id exists') }
	if tl.track_list.len >= tl.cfg.max_tracks { return error('sequencer: too many tracks') }
	tl.track_list = tl.track_list.clone()
	tl.track_list << Track{ id: id, label: label }
}

// remove_track deletes an unlocked track and its clips and returns true, or false if absent.
pub fn (mut tl Timeline) remove_track(id string) !bool {
	if tl.track_at(id)! < 0 { return false }
	tl.find_track(id, true)!
	tl.track_list = tl.track_list.filter(it.id != id)
	tl.clip_list = tl.clip_list.filter(it.track_id != id)
	return true
}

// set_track_flags replaces the flags of a track, and can unlock a locked one.
pub fn (mut tl Timeline) set_track_flags(id string, muted bool, solo bool, locked bool) ! {
	i := tl.find_track(id, false)!
	tl.track_list = tl.track_list.clone()
	tl.track_list[i] = Track{ ...tl.track_list[i], muted: muted, solo: solo, locked: locked }
}

// add_clip adds a clip to an unlocked track where it overlaps no other clip.
pub fn (mut tl Timeline) add_clip(input ClipInput) ! {
	tl.find_track(input.track_id, true)!
	tl.room_for(input.id)!
	check_text(input.label, 'label', max_label_bytes)!
	tl.check_span(input.start_ms, input.end_ms, 'clip')!
	tl.check_free(input.track_id, input.start_ms, input.end_ms, '')!
	i := input
	tl.clip_list = tl.clip_list.clone()
	tl.clip_list << Clip{ id: i.id, track_id: i.track_id, label: i.label, start_ms: i.start_ms, end_ms: i.end_ms }
}

// move_clip moves a clip, keeping its duration, to new_start_ms on an unlocked track.
pub fn (mut tl Timeline) move_clip(clip_id string, to_track_id string, new_start_ms i64) ! {
	c := tl.editable_clip(clip_id)!
	tl.find_track(to_track_id, true)!
	dur := c.end_ms - c.start_ms
	fits := new_start_ms >= 0 && new_start_ms <= max_time_ms - dur // Adding could overflow.
	if !fits { return error('sequencer: the clip must stay within 0 to max_time_ms') }
	tl.check_free(to_track_id, new_start_ms, new_start_ms + dur, clip_id)!
	tl.put(Clip{ ...c, track_id: to_track_id, start_ms: new_start_ms, end_ms: new_start_ms + dur })!
}

// trim_clip sets both ends of a clip.
pub fn (mut tl Timeline) trim_clip(clip_id string, new_start_ms i64, new_end_ms i64) ! {
	c := tl.editable_clip(clip_id)!
	tl.check_span(new_start_ms, new_end_ms, 'clip')!
	tl.check_free(c.track_id, new_start_ms, new_end_ms, clip_id)!
	tl.put(Clip{ ...c, start_ms: new_start_ms, end_ms: new_end_ms })!
}

// split_clip keeps [start_ms, at_ms) in the clip and adds right_clip_id for [at_ms, end_ms).
pub fn (mut tl Timeline) split_clip(clip_id string, at_ms i64, right_clip_id string) ! {
	c := tl.editable_clip(clip_id)!
	tl.room_for(right_clip_id)!
	inside := c.start_ms < at_ms && at_ms < c.end_ms
	if !inside { return error('sequencer: the cut must fall strictly inside the clip') }
	tl.put(Clip{ ...c, end_ms: at_ms })!
	tl.clip_list << Clip{ ...c, id: right_clip_id, start_ms: at_ms }
}

// remove_clip deletes a clip and returns true, or false if absent. ripple moves the clips at or
// after its end on its track back by its duration, which cannot make them overlap.
pub fn (mut tl Timeline) remove_clip(clip_id string, ripple bool) !bool {
	if tl.clip_at(clip_id)! < 0 { return false }
	c := tl.editable_clip(clip_id)!
	mut next := []Clip{cap: tl.clip_list.len}
	for x in tl.clip_list.filter(it.id != clip_id) {
		later := ripple && x.track_id == c.track_id && x.start_ms >= c.end_ms
		d := if later { c.end_ms - c.start_ms } else { 0 }
		next << Clip{ ...x, start_ms: x.start_ms - d, end_ms: x.end_ms - d }
	}
	tl.clip_list = next
	return true
}

// set_playhead moves the playhead to ms; a loop range does not limit it.
pub fn (mut tl Timeline) set_playhead(ms i64) ! {
	tl.check_time(ms, 'playhead')!
	tl.head = ms
}

// set_loop sets the loop range [in_ms, out_ms).
pub fn (mut tl Timeline) set_loop(in_ms i64, out_ms i64) ! {
	tl.check_span(in_ms, out_ms, 'loop')!
	tl.loop_in, tl.loop_out = in_ms, out_ms
}

// clear_loop removes the loop range.
pub fn (mut tl Timeline) clear_loop() ! {
	tl.ready()!
	tl.loop_in, tl.loop_out = 0, 0
}

// snap_time returns the clip edge, playhead, loop end or grid line nearest raw_ms in tolerance.
pub fn (tl &Timeline) snap_time(raw_ms i64, tolerance_ms i64, ignore_clip_id string) !SnapResult {
	tl.check_time(raw_ms, 'time')!
	tl.check_time(tolerance_ms, 'tolerance')!
	if ignore_clip_id != '' { check_text(ignore_clip_id, 'id', max_id_bytes)! }
	mut b := Best{ raw: raw_ms, tol: tolerance_ms, time: raw_ms }
	edges := tl.clip_list.filter(it.id != ignore_clip_id)
	for c in edges { b.offer([c.start_ms, c.end_ms], 0, c.id) }
	b.offer(if tl.has_loop() { [tl.head, tl.loop_in, tl.loop_out] } else { [tl.head] }, 1, '')
	g := tl.cfg.grid_ms
	if g > 0 { b.offer([raw_ms / g * g, raw_ms / g * g + g].filter(it <= max_time_ms), 2, '') }
	return SnapResult{ snapped: b.key >= 0, time_ms: b.time, source_clip_id: b.id }
}

// active_clips_at returns the clips covering ms on audible tracks, in track order.
pub fn (tl &Timeline) active_clips_at(ms i64) ![]Clip {
	tl.check_time(ms, 'time')!
	// Clips on a track never overlap, so at most one clip per track covers ms.
	covering := tl.clip_list.filter(it.start_ms <= ms && ms < it.end_ms)
	soloing := tl.soloing()
	mut out := []Clip{cap: covering.len}
	for t in tl.track_list.filter(audible(it, soloing)) {
		out << covering.filter(it.track_id == t.id)
	}
	return out
}

// is_initialized reports whether new_timeline made tl; it and the public calls below never fail.
pub fn (tl &Timeline) is_initialized() bool { return tl.initialized }

// track_count returns the number of tracks.
pub fn (tl &Timeline) track_count() int { return tl.track_list.len }

// clip_count returns the number of clips on all tracks.
pub fn (tl &Timeline) clip_count() int { return tl.clip_list.len }

// tracks returns a copy of the tracks in order.
pub fn (tl &Timeline) tracks() []Track { return tl.track_list.clone() }

// clips_on_track returns a copy of the clips of a track by start_ms, which never repeats on a track.
pub fn (tl &Timeline) clips_on_track(track_id string) []Clip {
	return tl.clip_list.filter(it.track_id == track_id).sorted(a.start_ms < b.start_ms)
}

// playhead_ms returns the playhead position.
pub fn (tl &Timeline) playhead_ms() i64 { return tl.head }

// duration_ms returns the largest end_ms of any clip, or 0 without clips.
pub fn (tl &Timeline) duration_ms() i64 {
	mut end := i64(0)
	for c in tl.clip_list { end = if c.end_ms > end { c.end_ms } else { end } }
	return end
}

// is_track_audible reports whether a track is unmuted and, when any track is soloed, soloed.
pub fn (tl &Timeline) is_track_audible(track_id string) bool {
	soloing := tl.soloing()
	return tl.track_list.any(it.id == track_id && audible(it, soloing))
}

// has_loop reports whether a loop range is set.
pub fn (tl &Timeline) has_loop() bool { return tl.loop_out > 0 }

// loop_in_ms returns the start of the loop range, or 0 without one.
pub fn (tl &Timeline) loop_in_ms() i64 { return tl.loop_in }

// loop_out_ms returns the exclusive end of the loop range, or 0 without one.
pub fn (tl &Timeline) loop_out_ms() i64 { return tl.loop_out }

fn (tl &Timeline) ready() ! { if !tl.initialized { return error('sequencer: use new_timeline') } }

// soloing reports whether any track is soloed.
fn (tl &Timeline) soloing() bool { return tl.track_list.any(it.solo) }

fn audible(t Track, soloing bool) bool { return !t.muted && (t.solo || !soloing) }

fn (tl &Timeline) track_at(id string) !int { return tl.index_in(tl.track_list.map(it.id), id) }

fn (tl &Timeline) clip_at(id string) !int { return tl.index_in(tl.clip_list.map(it.id), id) }

// index_in checks tl and id, then returns the index of id in ids, or -1.
fn (tl &Timeline) index_in(ids []string, id string) !int {
	tl.ready()!
	check_text(id, 'id', max_id_bytes)!
	return ids.index(id)
}

// find_track refuses a malformed or absent track id and, if asked, a locked track.
fn (tl &Timeline) find_track(id string, unlocked bool) !int {
	i := tl.track_at(id)!
	if i < 0 { return error('sequencer: no track has that id') }
	if unlocked && tl.track_list[i].locked { return error('sequencer: the track is locked') }
	return i
}

// editable_clip refuses a malformed or absent clip id and a clip on a locked track.
fn (tl &Timeline) editable_clip(id string) !Clip {
	i := tl.clip_at(id)!
	if i < 0 { return error('sequencer: no clip has that id') }
	tl.find_track(tl.clip_list[i].track_id, true)!
	return tl.clip_list[i]
}

// room_for refuses a new clip id that is malformed or taken, or a clip past max_clips.
fn (tl &Timeline) room_for(id string) ! {
	if tl.clip_at(id)! >= 0 { return error('sequencer: a clip with that id exists') }
	if tl.clip_list.len >= tl.cfg.max_clips { return error('sequencer: too many clips') }
}

// check_free refuses [start, end) if it overlaps a clip of the track other than skip; touching is fine.
fn (tl &Timeline) check_free(track_id string, start i64, end i64, skip string) ! {
	overlap := tl.clip_list.any(it.track_id == track_id && it.id != skip && it.start_ms < end
		&& start < it.end_ms)
	if overlap { return error('sequencer: the clip would overlap another clip on the track') }
}

// put stores c over the clip with its id in a new array, so a copy of the timeline keeps the old one.
fn (mut tl Timeline) put(c Clip) ! {
	i := tl.clip_at(c.id)!
	tl.clip_list = tl.clip_list.clone()
	tl.clip_list[i] = c
}

// Best keeps the nearest target (key -1: none). key orders distance, rank, earlier time; then id.
struct Best {
	raw i64
	tol i64
mut:
	key  i64 = -1
	time i64
	id   string
}

fn (mut b Best) offer(times []i64, rank i64, id string) {
	for time in times {
		d := if time > b.raw { time - b.raw } else { b.raw - time }
		key := d * 8 + rank * 2 + (if time > b.raw { 1 } else { 0 })
		if d <= b.tol && (b.key < 0 || key < b.key || (key == b.key && id < b.id)) {
			b.key, b.time, b.id = key, time, id
		}
	}
}

fn (tl &Timeline) check_time(ms i64, what string) ! {
	tl.ready()!
	if ms < 0 || ms > max_time_ms { return error('sequencer: ${what} must be 0 to max_time_ms') }
}

fn (tl &Timeline) check_span(start i64, end i64, what string) ! {
	tl.ready()!
	ok := start >= 0 && start < end && end <= max_time_ms
	if !ok { return error('sequencer: a ${what} needs 0 <= start < end <= max_time_ms') }
}

// check_text accepts 1 to limit bytes of RFC 3629 UTF-8 without controls, U+2028, U+2029, Trojan
// Source bidi controls or, in ids, white space. Errors never repeat untrusted text.
fn check_text(text string, what string, limit int) ! {
	if text == '' { return error('sequencer: ${what} must not be empty') }
	if text.len > limit { return error('sequencer: ${what} must not exceed ${limit} bytes') }
	mut i := 0
	for i < text.len {
		code, width := decode_at(text, i)
		if width == 0 { return error('sequencer: ${what} must be valid UTF-8') }
		ctrl := code < 0x20 || (code >= 0x7f && code <= 0x9f) || code == 0x2028 || code == 0x2029
		if ctrl { return error('sequencer: ${what} must not contain controls or line separators') }
		bidi := code in [u32(0x061c), 0x200e, 0x200f]! || (code >= 0x202a && code <= 0x202e)
			|| (code >= 0x2066 && code <= 0x2069)
		if bidi { return error('sequencer: ${what} must not contain bidi controls') }
		space := code in [u32(0x20), 0xa0, 0x1680, 0x202f, 0x205f, 0x3000]!
			|| (code >= 0x2000 && code <= 0x200a)
		if what == 'id' && space { return error('sequencer: id must not contain white space') }
		i += width
	}
}

// decode_at returns the code point at byte i and its width, or width 0 when malformed.
fn decode_at(text string, i int) (u32, int) {
	lead := u32(text[i])
	if lead < 0x80 { return lead, 1 }
	width := utf8_char_len(text[i])
	// width > text.len - i, unlike i + width > text.len, cannot overflow.
	if lead < 0xc2 || lead > 0xf4 || width > text.len - i { return 0, 0 }
	mut code := lead & (u32(0x7f) >> u32(width))
	for k in i + 1 .. i + width {
		if (text[k] & 0xc0) != 0x80 { return 0, 0 }
		code = (code << 6) | u32(text[k] & 0x3f)
	}
	if (width == 3 && code < 0x800) || (width == 4 && code < 0x10000) { return 0, 0 }
	if code > 0x10ffff || (code >= 0xd800 && code <= 0xdfff) { return 0, 0 }
	return code, width
}
