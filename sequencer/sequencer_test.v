module sequencer

import x.json2

const msg_not_ready = 'sequencer: use new_timeline'
const msg_bad_config = 'sequencer: a Config limit is out of range'
const msg_dup_track = 'sequencer: a track with that id exists'
const msg_too_many_tracks = 'sequencer: too many tracks'
const msg_no_track = 'sequencer: no track has that id'
const msg_locked = 'sequencer: the track is locked'
const msg_no_clip = 'sequencer: no clip has that id'
const msg_dup_clip = 'sequencer: a clip with that id exists'
const msg_too_many_clips = 'sequencer: too many clips'
const msg_clip_span = 'sequencer: a clip needs 0 <= start < end <= max_time_ms'
const msg_loop_span = 'sequencer: a loop needs 0 <= start < end <= max_time_ms'
const msg_overlap = 'sequencer: the clip would overlap another clip on the track'
const msg_move_range = 'sequencer: the clip must stay within 0 to max_time_ms'
const msg_cut = 'sequencer: the cut must fall strictly inside the clip'
const msg_playhead = 'sequencer: playhead must be 0 to max_time_ms'
const msg_time = 'sequencer: time must be 0 to max_time_ms'
const msg_tolerance = 'sequencer: tolerance must be 0 to max_time_ms'
const msg_space = 'sequencer: id must not contain white space'
const ctrl_rest = 'must not contain controls or line separators'
const bidi_rest = 'must not contain bidi controls'
const utf8_rest = 'must be valid UTF-8'
const all_spaces = [0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x20, 0x85, 0xa0, 0x1680, 0x2000, 0x2001, 0x2002,
	0x2003, 0x2004, 0x2005, 0x2006, 0x2007, 0x2008, 0x2009, 0x200a, 0x2028, 0x2029, 0x202f, 0x205f,
	0x3000]!
const all_bidi = [0x061c, 0x200e, 0x200f, 0x202a, 0x202b, 0x202c, 0x202d, 0x202e, 0x2066, 0x2067,
	0x2068, 0x2069]!
const neighbors = [0x21, 0x7e, 0xa1, 0x061b, 0x061d, 0x7ff, 0x800, 0x167f, 0x1681, 0x1fff, 0x200b,
	0x200d, 0x2010, 0x2027, 0x2030, 0x205e, 0x2060, 0x2065, 0x206a, 0x2fff, 0x3001, 0xd7ff, 0xe000,
	0xfffd, 0x10000, 0x10ffff]!
const ops = ['add_track', 'add_track', 'remove_track', 'flags', 'flags', 'add_clip', 'add_clip',
	'add_clip', 'add_clip', 'move', 'move', 'trim', 'trim', 'split', 'split', 'remove_clip',
	'remove_clip', 'playhead', 'loop', 'clear_loop', 'snap', 'snap', 'active', 'active']!

// Call names one call, so a test can run the same call on many timelines.
struct Call {
	op     string
	id     string
	id2    string
	text   string
	a      i64
	b      i64
	flag   bool
	solo   bool
	locked bool
	input  ClipInput
}

fn text_msg(what string, rest string) string {
	return 'sequencer: ${what} ${rest}'
}

fn mk(cfg Config) Timeline {
	return new_timeline(cfg) or { panic(err) }
}

fn state(tl Timeline) string {
	return '${tl.initialized}|${tl.cfg}|${tl.track_list}|${tl.clip_list}|${tl.head}|${tl.loop_in}|${tl.loop_out}'
}

fn ids(clips []Clip) []string {
	return clips.map(it.id)
}

fn spans(tl Timeline, track_id string) []string {
	return tl.clips_on_track(track_id).map('${it.id}:${it.start_ms}-${it.end_ms}')
}

fn clip(id string, track_id string, start i64, end i64) ClipInput {
	return ClipInput{
		id:       id
		track_id: track_id
		label:    'L ${id}'
		start_ms: start
		end_ms:   end
	}
}

// sample has v1 with a [0,1000), b [1000,3000) and c [5000,6000), a1 with d [500,2500), and a
// locked x1 with e [0,100). Three tracks and five clips leave spare capacity in both arrays.
fn sample() Timeline {
	mut tl := mk()
	for id in ['v1', 'a1', 'x1'] {
		tl.add_track(id, 'Track ${id}') or { panic(err) }
	}
	for c in [clip('a', 'v1', 0, 1000), clip('b', 'v1', 1000, 3000), clip('c', 'v1', 5000, 6000),
		clip('d', 'a1', 500, 2500), clip('e', 'x1', 0, 100)] {
		tl.add_clip(c) or { panic(err) }
	}
	tl.set_track_flags('x1', false, false, true) or { panic(err) }
	return tl
}

fn run(mut tl Timeline, c Call) !string {
	match c.op {
		'add_track' {
			tl.add_track(c.id, c.text)!
		}
		'remove_track' {
			removed := tl.remove_track(c.id)!
			return removed.str()
		}
		'flags' {
			tl.set_track_flags(c.id, c.flag, c.solo, c.locked)!
		}
		'add_clip' {
			tl.add_clip(c.input)!
		}
		'move' {
			tl.move_clip(c.id, c.id2, c.a)!
		}
		'trim' {
			tl.trim_clip(c.id, c.a, c.b)!
		}
		'split' {
			tl.split_clip(c.id, c.a, c.id2)!
		}
		'remove_clip' {
			removed := tl.remove_clip(c.id, c.flag)!
			return removed.str()
		}
		'playhead' {
			tl.set_playhead(c.a)!
		}
		'loop' {
			tl.set_loop(c.a, c.b)!
		}
		'clear_loop' {
			tl.clear_loop()!
		}
		'snap' {
			r := tl.snap_time(c.a, c.b, c.id)!
			return '${r.snapped} ${r.time_ms} ${r.source_clip_id}'
		}
		'active' {
			found := tl.active_clips_at(c.a)!
			return ids(found).join(',')
		}
		else {
			panic('unknown call ${c.op}')
		}
	}
	return 'ok'
}

fn fails_with(mut tl Timeline, c Call, want string) {
	before := state(tl)
	if got := run(mut tl, c) {
		assert false, '${c.op} should fail but returned ${got}'
	} else {
		assert err.msg() == want, c.op
	}
	assert state(tl) == before, c.op
}

fn works(mut tl Timeline, c Call) string {
	return run(mut tl, c) or { panic('${c.op}: ${err}') }
}

// gives makes the call outside the assert, because -prod removes asserts with the calls in them.
fn gives(mut tl Timeline, c Call, want string) {
	got := works(mut tl, c)
	assert got == want, c.op
}

fn snap_of(tl Timeline, raw i64, tol i64, ignore string) string {
	r := tl.snap_time(raw, tol, ignore) or { panic(err) }
	return '${r.snapped} ${r.time_ms} ${r.source_clip_id}'
}

// every_call lists one valid call of each kind for sample().
fn every_call() []Call {
	return [Call{
		op:   'add_track'
		id:   't9'
		text: 'T9'
	}, Call{
		op: 'remove_track'
		id: 'a1'
	}, Call{
		op:   'flags'
		id:   'v1'
		flag: true
	}, Call{
		op:    'add_clip'
		input: clip('z', 'v1', 7000, 8000)
	}, Call{
		op:  'move'
		id:  'a'
		id2: 'a1'
		a:   3000
	}, Call{
		op: 'trim'
		id: 'b'
		a:  1500
		b:  2000
	}, Call{
		op:  'split'
		id:  'b'
		a:   2000
		id2: 'b2'
	}, Call{
		op:   'remove_clip'
		id:   'b'
		flag: true
	}, Call{
		op: 'playhead'
		a:  10
	}, Call{
		op: 'loop'
		a:  0
		b:  10
	}, Call{
		op: 'clear_loop'
	}, Call{
		op: 'snap'
		a:  10
		b:  10
	}, Call{
		op: 'active'
		a:  10
	}]
}

// id_calls puts id in every place that takes an id, with valid values elsewhere.
fn id_calls(id string) []Call {
	mut calls := [Call{
		op:   'add_track'
		id:   id
		text: 'T'
	}, Call{
		op: 'remove_track'
		id: id
	}, Call{
		op: 'flags'
		id: id
	}, Call{
		op:    'add_clip'
		input: clip(id, 'v1', 7000, 8000)
	}, Call{
		op:    'add_clip'
		input: clip('z', id, 7000, 8000)
	}, Call{
		op:  'move'
		id:  id
		id2: 'v1'
	}, Call{
		op:  'move'
		id:  'a'
		id2: id
		a:   7000
	}, Call{
		op: 'trim'
		id: id
		a:  0
		b:  10
	}, Call{
		op:  'split'
		id:  id
		a:   5
		id2: 'n'
	}, Call{
		op:  'split'
		id:  'b'
		a:   2000
		id2: id
	}, Call{
		op: 'remove_clip'
		id: id
	}]
	// An empty ignore_clip_id means none, so only a non-empty id reaches snap_time's check.
	if id != '' {
		calls << Call{
			op: 'snap'
			a:  10
			b:  10
			id: id
		}
	}
	return calls
}

fn label_calls(label string) []Call {
	return [Call{
		op:   'add_track'
		id:   't'
		text: label
	}, Call{
		op:    'add_clip'
		input: ClipInput{
			id:       'z'
			track_id: 'v1'
			label:    label
			start_ms: 7000
			end_ms:   8000
		}
	}]
}

fn check_unusable(mut tl Timeline) {
	assert !tl.is_initialized()
	for c in every_call() {
		fails_with(mut tl, c, msg_not_ready)
	}
	// The order of checks puts readiness first, so malformed input gets the same answer.
	fails_with(mut tl, Call{ op: 'add_track', id: 'bad id', text: 'T' }, msg_not_ready)
	fails_with(mut tl, Call{ op: 'playhead', a: -1 }, msg_not_ready)
	assert tl.track_count() == 0 && tl.clip_count() == 0 && tl.tracks().len == 0
	assert tl.clips_on_track('v1').len == 0 && tl.playhead_ms() == 0 && tl.duration_ms() == 0
	assert !tl.is_track_audible('v1') && !tl.has_loop()
	assert tl.loop_in_ms() == 0 && tl.loop_out_ms() == 0
}

fn test_readme_example() {
	mut tl := new_timeline(grid_ms: 500)!
	tl.add_track('v1', 'Video')!
	tl.add_track('a1', 'Dialog')!
	tl.add_clip(id: 'intro', track_id: 'v1', label: 'Intro', start_ms: 0, end_ms: 4000)!
	tl.add_clip(id: 'talk', track_id: 'a1', label: 'Talk', start_ms: 1000, end_ms: 6000)!
	tl.split_clip('talk', 3000, 'talk-2')!
	removed := tl.remove_clip('talk', true)!
	s := tl.snap_time(3900, 200, '')!
	assert removed && s.time_ms == 4000 && s.source_clip_id == 'intro'
	assert tl.active_clips_at(2000)!.map(it.id) == ['intro', 'talk-2']
	assert spans(tl, 'a1') == ['talk-2:1000-4000']
	assert tl.clips_on_track('a1')[0].label == 'Talk'
}

fn test_new_timeline_checks_the_limits() {
	tl := new_timeline()!
	assert tl.is_initialized() && tl.cfg.max_tracks == 32 && tl.cfg.max_clips == 1024
	assert tl.cfg.grid_ms == 1000 && tl.playhead_ms() == 0 && !tl.has_loop()
	assert default_max_tracks == 32 && max_tracks_limit == 128 && default_max_clips == 1024
	assert max_clips_limit == 8192 && max_id_bytes == 128 && max_label_bytes == 256
	assert max_time_ms == i64(86_400_000_000)
	bad := [Config{
		max_tracks: 0
	}, Config{
		max_tracks: -1
	}, Config{
		max_tracks: max_tracks_limit + 1
	}, Config{
		max_clips: 0
	}, Config{
		max_clips: max_clips_limit + 1
	}, Config{
		grid_ms: -1
	}, Config{
		grid_ms: max_time_ms + 1
	}, Config{
		grid_ms: max_i64
	}]
	for cfg in bad {
		if _ := new_timeline(cfg) {
			assert false, '${cfg}'
		} else {
			assert err.msg() == msg_bad_config
		}
	}
	top := new_timeline(
		max_tracks: max_tracks_limit
		max_clips:  max_clips_limit
		grid_ms:    max_time_ms
	)!
	assert top.cfg.max_tracks == 128 && top.cfg.max_clips == 8192 && top.cfg.grid_ms == max_time_ms
	low := new_timeline(max_tracks: 1, max_clips: 1, grid_ms: 0)!
	assert low.cfg.max_tracks == 1 && low.cfg.max_clips == 1 && low.cfg.grid_ms == 0
}

fn test_zero_value_fails_closed() {
	mut zero := Timeline{}
	check_unusable(mut zero)
}

fn test_json_decoding_cannot_fill_in_a_timeline() {
	tracks := '"track_list":[{"id":"v1","label":"V","solo":true}]'
	clips := '"clip_list":[{"id":"a","track_id":"v1","label":"A","start_ms":0,"end_ms":5}]'
	rest := '"cfg":{"max_tracks":1,"max_clips":1,"grid_ms":0},"head":7,"loop_in":1,"loop_out":2'
	mut decoded := json2.decode[Timeline]('{"initialized":true,${tracks},${clips},${rest}}')!
	assert decoded.track_list.len == 0 && decoded.clip_list.len == 0
	assert decoded.head == 0 && decoded.loop_out == 0 && decoded.cfg.max_tracks != 1
	check_unusable(mut decoded)
}

fn bad_utf8() []string {
	raw := [[u8(0xc2)], [u8(0x69), 0x64, 0xc2], [u8(0x80)], [u8(0x61), 0xbf, 0x62], [u8(0xc0),
		0xaf], [u8(0xc1), 0xbf], [u8(0xe0), 0x80, 0xaf], [u8(0xe0), 0x9f, 0xbf],
		[u8(0xed), 0xa0, 0x80], [u8(0xed), 0xbf, 0xbf], [u8(0xf0), 0x8f, 0xbf, 0xbf],
		[u8(0xf4), 0x90, 0x80, 0x80], [u8(0xf5), 0x80, 0x80, 0x80], [u8(0xff)], [u8(0x61), 0xe2,
			0x82], [u8(0xf0), 0x9f, 0x98], [u8(0x61), 0xe2, 0x28, 0xa1], [u8(0xc2), 0x41]]
	return raw.map(it.bytestr())
}

fn controls() []string {
	mut out := []string{}
	for b in 0 .. 0x20 {
		out << 'a' + [u8(b)].bytestr()
	}
	out << 'a\x7f'
	for c in 0x80 .. 0xa0 {
		out << 'a' + rune(c).str()
	}
	out << 'a\u2028'
	out << 'a\u2029'
	return out
}

fn test_malformed_utf8_is_refused_everywhere() {
	mut tl := sample()
	for bad in bad_utf8() {
		for c in id_calls(bad) {
			fails_with(mut tl, c, text_msg('id', utf8_rest))
		}
		for c in label_calls(bad) {
			fails_with(mut tl, c, text_msg('label', utf8_rest))
		}
	}
}

fn test_controls_and_line_separators_are_refused() {
	mut tl := sample()
	all := controls()
	assert all.len == 32 + 1 + 32 + 2
	for bad in all {
		for c in id_calls(bad) {
			fails_with(mut tl, c, text_msg('id', ctrl_rest))
		}
		for c in label_calls(bad) {
			fails_with(mut tl, c, text_msg('label', ctrl_rest))
		}
	}
}

fn test_bidi_controls_are_refused() {
	mut tl := sample()
	assert all_bidi.len == 12
	for cp in all_bidi {
		bad := 'a' + rune(cp).str() + 'b'
		for c in id_calls(bad) {
			fails_with(mut tl, c, text_msg('id', bidi_rest))
		}
		for c in label_calls(bad) {
			fails_with(mut tl, c, text_msg('label', bidi_rest))
		}
	}
}

fn test_ids_refuse_all_white_space_and_labels_take_spaces() {
	mut tl := sample()
	assert all_spaces.len == 25
	for cp in all_spaces {
		text := 'a' + rune(cp).str() + 'b'
		control := cp < 0x20 || (cp >= 0x7f && cp <= 0x9f) || cp == 0x2028 || cp == 0x2029
		want := if control { text_msg('id', ctrl_rest) } else { msg_space }
		for c in id_calls(text) {
			fails_with(mut tl, c, want)
		}
		if control {
			for c in label_calls(text) {
				fails_with(mut tl, c, text_msg('label', ctrl_rest))
			}
		} else {
			works(mut tl, Call{ op: 'add_track', id: 'w${cp}', text: text })
		}
	}
	assert tl.track_count() == 3 + 17
	assert tl.tracks()[3].id == 'w32' && tl.tracks()[3].label == 'a b'
	assert tl.tracks()[4].id == 'w160' && tl.tracks()[4].label == 'a\u00a0b'
}

fn test_neighbors_of_refused_characters_are_accepted() {
	mut tl := mk(max_tracks: 128, max_clips: 128)
	tl.add_track('v', 'V')!
	for k, cp in neighbors {
		text := 'n' + rune(cp).str()
		tl.add_track(text, text)!
		tl.add_clip(id: text, track_id: 'v', label: text, start_ms: k * 10, end_ms: k * 10 + 10)!
		r := tl.snap_time(0, 0, text)!
		assert r.snapped
	}
	assert tl.track_count() == neighbors.len + 1 && tl.clip_count() == neighbors.len
}

fn test_length_limits() {
	mut tl := sample()
	id_max := 'x'.repeat(max_id_bytes)
	label_max := 'y'.repeat(max_label_bytes)
	wide := 'é'.repeat(64)
	assert wide.len == 128
	works(mut tl, Call{ op: 'add_track', id: id_max, text: label_max })
	works(mut tl, Call{ op: 'add_clip', input: clip(wide, 'v1', 7000, 8000) })
	works(mut tl, Call{
		op:    'add_clip'
		input: ClipInput{
			id:       id_max
			track_id: id_max
			label:    label_max
			start_ms: 0
			end_ms:   1
		}
	})
	for long_id in [id_max + 'x', wide + 'x'] {
		for c in id_calls(long_id) {
			fails_with(mut tl, c, text_msg('id', 'must not exceed 128 bytes'))
		}
	}
	for c in label_calls(label_max + 'y') {
		fails_with(mut tl, c, text_msg('label', 'must not exceed 256 bytes'))
	}
	for c in id_calls('') {
		fails_with(mut tl, c, text_msg('id', 'must not be empty'))
	}
	for c in label_calls('') {
		fails_with(mut tl, c, text_msg('label', 'must not be empty'))
	}
}

fn test_track_limits() {
	mut tl := mk(max_tracks: 3)
	for id in ['t1', 't2', 't3'] {
		works(mut tl, Call{ op: 'add_track', id: id, text: id })
	}
	fails_with(mut tl, Call{ op: 'add_track', id: 't4', text: 'T' }, msg_too_many_tracks)
	fails_with(mut tl, Call{ op: 'add_track', id: 't1', text: 'T' }, msg_dup_track)
	gives(mut tl, Call{ op: 'remove_track', id: 't3' }, 'true')
	works(mut tl, Call{ op: 'add_track', id: 'T1', text: 'T' })
	assert tl.tracks().map(it.id) == ['t1', 't2', 'T1']
	mut top := mk(max_tracks: max_tracks_limit)
	for i in 0 .. max_tracks_limit {
		top.add_track('t${i}', 'T')!
	}
	assert top.track_count() == 128
	fails_with(mut top, Call{ op: 'add_track', id: 'one more', text: 'T' }, msg_space)
	fails_with(mut top, Call{ op: 'add_track', id: 'more', text: 'T' }, msg_too_many_tracks)
}

fn test_clip_limits() {
	mut tl := mk(max_clips: 3)
	tl.add_track('v', 'V')!
	for i in 0 .. 3 {
		works(mut tl, Call{ op: 'add_clip', input: clip('c${i}', 'v', i * 100, i * 100 + 50) })
	}
	fails_with(mut tl, Call{ op: 'add_clip', input: clip('c3', 'v', 900, 950) }, msg_too_many_clips)
	fails_with(mut tl, Call{ op: 'split', id: 'c0', a: 10, id2: 'c3' }, msg_too_many_clips)
	gives(mut tl, Call{ op: 'remove_clip', id: 'c2' }, 'true')
	works(mut tl, Call{ op: 'split', id: 'c0', a: 10, id2: 'c3' })
	assert spans(tl, 'v') == ['c0:0-10', 'c3:10-50', 'c1:100-150']
	mut top := mk(max_clips: max_clips_limit)
	top.add_track('v', 'V')!
	for i in 0 .. max_clips_limit {
		top.add_clip(id: 'c${i}', track_id: 'v', label: 'C', start_ms: i * 2, end_ms: i * 2 + 1)!
	}
	assert top.clip_count() == 8192 && top.duration_ms() == 8192 * 2 - 1
	fails_with(mut top, Call{ op: 'add_clip', input: clip('more', 'v', 20000, 20001) },
		msg_too_many_clips)
	fails_with(mut top, Call{ op: 'split', id: 'c0', a: 0, id2: 'more' }, msg_too_many_clips)
}

fn test_add_clip_keeps_tracks_free_of_overlaps() {
	mut tl := sample()
	works(mut tl, Call{ op: 'add_clip', input: clip('f', 'v1', 3000, 5000) })
	assert spans(tl, 'v1') == ['a:0-1000', 'b:1000-3000', 'f:3000-5000', 'c:5000-6000']
	for input in [clip('g', 'v1', 2999, 3001), clip('g', 'v1', 0, 1), clip('g', 'v1', 5999, 7000),
		clip('g', 'v1', 4000, 5500), clip('g', 'v1', 0, 6000), clip('g', 'v1', 100, 200)] {
		fails_with(mut tl, Call{ op: 'add_clip', input: input }, msg_overlap)
	}
	works(mut tl, Call{ op: 'add_clip', input: clip('g', 'a1', 3000, 5000) })
	works(mut tl, Call{ op: 'add_clip', input: clip('h', 'v1', 6000, 6001) })
	fails_with(mut tl, Call{ op: 'add_clip', input: clip('a', 'a1', 7000, 8000) }, msg_dup_clip)
	works(mut tl, Call{ op: 'add_clip', input: clip('A', 'a1', 7000, 8000) })
	works(mut tl, Call{ op: 'add_clip', input: clip('v1', 'a1', 8000, 9000) })
	fails_with(mut tl, Call{ op: 'add_clip', input: clip('i', 'zz', 0, 1) }, msg_no_track)
	fails_with(mut tl, Call{ op: 'add_clip', input: clip('i', 'x1', 200, 300) }, msg_locked)
	for se in [[i64(-1), 5], [i64(5), 5], [i64(6), 5], [i64(0), max_time_ms + 1], [min_i64, 0],
		[i64(0), max_i64], [max_i64, max_i64], [max_time_ms, max_time_ms]] {
		fails_with(mut tl, Call{ op: 'add_clip', input: clip('i', 'a1', se[0], se[1]) },
			msg_clip_span)
	}
	works(mut tl, Call{ op: 'add_clip', input: clip('end', 'a1', max_time_ms - 1, max_time_ms) })
	works(mut tl, Call{ op: 'add_clip', input: clip('zero', 'a1', 0, 1) })
	assert tl.duration_ms() == max_time_ms
	assert spans(tl, 'a1') == ['zero:0-1', 'd:500-2500', 'g:3000-5000', 'A:7000-8000', 'v1:8000-9000',
		'end:86399999999-86400000000']
}

fn test_move_clip() {
	mut tl := sample()
	works(mut tl, Call{ op: 'move', id: 'c', id2: 'v1', a: 3000 })
	assert spans(tl, 'v1') == ['a:0-1000', 'b:1000-3000', 'c:3000-4000']
	// A clip may move over its own old place.
	works(mut tl, Call{ op: 'move', id: 'c', id2: 'v1', a: 3500 })
	works(mut tl, Call{ op: 'move', id: 'c', id2: 'v1', a: 3500 })
	fails_with(mut tl, Call{ op: 'move', id: 'c', id2: 'v1', a: 2999 }, msg_overlap)
	works(mut tl, Call{ op: 'move', id: 'b', id2: 'a1', a: 2500 })
	assert spans(tl, 'a1') == ['d:500-2500', 'b:2500-4500']
	assert spans(tl, 'v1') == ['a:0-1000', 'c:3500-4500']
	assert tl.clips_on_track('a1')[1].label == 'L b'
	fails_with(mut tl, Call{ op: 'move', id: 'b', id2: 'a1', a: 2400 }, msg_overlap)
	fails_with(mut tl, Call{ op: 'move', id: 'a', id2: 'x1', a: 5000 }, msg_locked)
	fails_with(mut tl, Call{ op: 'move', id: 'e', id2: 'v1', a: 7000 }, msg_locked)
	fails_with(mut tl, Call{ op: 'move', id: 'zz', id2: 'v1', a: 0 }, msg_no_clip)
	fails_with(mut tl, Call{ op: 'move', id: 'a', id2: 'zz', a: 0 }, msg_no_track)
	for start in [i64(-1), max_time_ms - 999, max_time_ms, max_i64, min_i64] {
		fails_with(mut tl, Call{ op: 'move', id: 'a', id2: 'v1', a: start }, msg_move_range)
	}
	works(mut tl, Call{ op: 'move', id: 'a', id2: 'v1', a: max_time_ms - 1000 })
	assert tl.duration_ms() == max_time_ms
	works(mut tl, Call{ op: 'move', id: 'a', id2: 'v1', a: 0 })
	assert spans(tl, 'v1') == ['a:0-1000', 'c:3500-4500']
}

fn test_trim_clip() {
	mut tl := sample()
	works(mut tl, Call{ op: 'trim', id: 'b', a: 1000, b: 5000 })
	assert spans(tl, 'v1') == ['a:0-1000', 'b:1000-5000', 'c:5000-6000']
	fails_with(mut tl, Call{ op: 'trim', id: 'b', a: 999, b: 2000 }, msg_overlap)
	fails_with(mut tl, Call{ op: 'trim', id: 'b', a: 1000, b: 5001 }, msg_overlap)
	works(mut tl, Call{ op: 'trim', id: 'b', a: 1500, b: 2000 })
	works(mut tl, Call{ op: 'trim', id: 'c', a: 2000, b: max_time_ms })
	assert spans(tl, 'v1') == ['a:0-1000', 'b:1500-2000', 'c:2000-86400000000']
	for se in [[i64(5), 5], [i64(6), 5], [i64(-1), 5], [i64(0), max_time_ms + 1], [min_i64, max_i64]] {
		fails_with(mut tl, Call{ op: 'trim', id: 'a', a: se[0], b: se[1] }, msg_clip_span)
	}
	fails_with(mut tl, Call{ op: 'trim', id: 'e', a: 0, b: 50 }, msg_locked)
	fails_with(mut tl, Call{ op: 'trim', id: 'zz', a: 0, b: 50 }, msg_no_clip)
}

fn test_split_clip() {
	mut tl := sample()
	works(mut tl, Call{ op: 'split', id: 'b', a: 2000, id2: 'b2' })
	assert spans(tl, 'v1') == ['a:0-1000', 'b:1000-2000', 'b2:2000-3000', 'c:5000-6000']
	parts := tl.clips_on_track('v1')
	assert parts[2].label == 'L b' && parts[2].track_id == 'v1' && parts[1].label == 'L b'
	for at in [i64(1000), 2000, 999, 3000, max_i64, min_i64] {
		fails_with(mut tl, Call{ op: 'split', id: 'b', a: at, id2: 'b3' }, msg_cut)
	}
	works(mut tl, Call{ op: 'split', id: 'b', a: 1001, id2: 'b3' })
	fails_with(mut tl, Call{ op: 'split', id: 'b', a: 1001, id2: 'b4' }, msg_cut)
	fails_with(mut tl, Call{ op: 'split', id: 'b2', a: 2500, id2: 'a' }, msg_dup_clip)
	fails_with(mut tl, Call{ op: 'split', id: 'b2', a: 2500, id2: 'b2' }, msg_dup_clip)
	fails_with(mut tl, Call{ op: 'split', id: 'e', a: 50, id2: 'e2' }, msg_locked)
	fails_with(mut tl, Call{ op: 'split', id: 'zz', a: 50, id2: 'e2' }, msg_no_clip)
	assert spans(tl, 'v1') == ['a:0-1000', 'b:1000-1001', 'b3:1001-2000', 'b2:2000-3000', 'c:5000-6000']
}

fn test_remove_clip_and_ripple() {
	mut tl := sample()
	works(mut tl, Call{ op: 'add_clip', input: clip('f', 'a1', 4000, 4500) })
	gives(mut tl, Call{ op: 'remove_clip', id: 'b', flag: true }, 'true')
	// c started at b's end or later, so it moves back by b's 2000 ms; a1 keeps its clips.
	assert spans(tl, 'v1') == ['a:0-1000', 'c:3000-4000']
	assert spans(tl, 'a1') == ['d:500-2500', 'f:4000-4500']
	gives(mut tl, Call{ op: 'remove_clip', id: 'a', flag: true }, 'true')
	assert spans(tl, 'v1') == ['c:2000-3000']
	gives(mut tl, Call{ op: 'remove_clip', id: 'd' }, 'true')
	assert spans(tl, 'a1') == ['f:4000-4500']
	gives(mut tl, Call{ op: 'remove_clip', id: 'd', flag: true }, 'false')
	gives(mut tl, Call{ op: 'remove_clip', id: 'zz' }, 'false')
	fails_with(mut tl, Call{ op: 'remove_clip', id: 'e', flag: true }, msg_locked)
	fails_with(mut tl, Call{ op: 'remove_clip', id: 'bad id' }, msg_space)
	assert tl.clip_count() == 3 && tl.duration_ms() == 4500
	// q starts exactly at p's end and o ends at p's start, so q moves back to touch o.
	mut adj := mk()
	adj.add_track('t', 'T')!
	adj.add_clip(clip('p', 't', 100, 200))!
	adj.add_clip(clip('q', 't', 200, 300))!
	adj.add_clip(clip('r', 't', 350, 400))!
	adj.add_clip(clip('o', 't', 50, 100))!
	removed_p := adj.remove_clip('p', true)!
	assert removed_p && spans(adj, 't') == ['o:50-100', 'q:100-200', 'r:250-300']
	removed_o := adj.remove_clip('o', true)!
	assert removed_o && spans(adj, 't') == ['q:50-150', 'r:200-250']
	// Only the removed span closes: the 50 ms gaps before p and before r stay.
	mut gap := mk()
	gap.add_track('t', 'T')!
	gap.add_clip(clip('o', 't', 0, 50))!
	gap.add_clip(clip('p', 't', 100, 200))!
	gap.add_clip(clip('q', 't', 200, 300))!
	gap.add_clip(clip('r', 't', 350, 400))!
	removed_gap := gap.remove_clip('p', true)!
	assert removed_gap && spans(gap, 't') == ['o:0-50', 'q:100-200', 'r:250-300']
}

fn test_remove_track() {
	mut tl := sample()
	gives(mut tl, Call{ op: 'remove_track', id: 'v1' }, 'true')
	assert tl.tracks().map(it.id) == ['a1', 'x1'] && tl.clip_count() == 2
	assert tl.clips_on_track('v1').len == 0 && tl.duration_ms() == 2500
	gives(mut tl, Call{ op: 'remove_track', id: 'v1' }, 'false')
	fails_with(mut tl, Call{ op: 'remove_track', id: 'x1' }, msg_locked)
	fails_with(mut tl, Call{ op: 'remove_track', id: 'bad id' }, msg_space)
	works(mut tl, Call{ op: 'add_track', id: 'v1', text: 'Again' })
	assert tl.clips_on_track('v1').len == 0 && tl.tracks()[2].label == 'Again'
}

fn test_set_track_flags() {
	mut tl := sample()
	works(mut tl, Call{ op: 'flags', id: 'a1', flag: true, solo: true, locked: true })
	t := tl.tracks()[1]
	assert t.id == 'a1' && t.label == 'Track a1' && t.muted && t.solo && t.locked
	works(mut tl, Call{ op: 'flags', id: 'x1' })
	x := tl.tracks()[2]
	assert !x.muted && !x.solo && !x.locked
	fails_with(mut tl, Call{ op: 'flags', id: 'zz' }, msg_no_track)
	fails_with(mut tl, Call{ op: 'flags', id: 'bad id' }, msg_space)
}

fn test_locked_tracks_refuse_clip_edits() {
	mut tl := sample()
	works(mut tl, Call{ op: 'flags', id: 'v1', locked: true })
	for c in [Call{
		op:    'add_clip'
		input: clip('z', 'v1', 7000, 8000)
	}, Call{
		op:  'move'
		id:  'a'
		id2: 'v1'
		a:   7000
	}, Call{
		op:  'move'
		id:  'a'
		id2: 'a1'
		a:   7000
	}, Call{
		op:  'move'
		id:  'd'
		id2: 'v1'
		a:   7000
	}, Call{
		op: 'trim'
		id: 'a'
		a:  0
		b:  500
	}, Call{
		op:  'split'
		id:  'b'
		a:   2000
		id2: 'b2'
	}, Call{
		op: 'remove_clip'
		id: 'a'
	}, Call{
		op:   'remove_clip'
		id:   'a'
		flag: true
	}, Call{
		op: 'remove_track'
		id: 'v1'
	}] {
		fails_with(mut tl, c, msg_locked)
	}
	// Reading and the playhead do not care about locks.
	assert ids(tl.active_clips_at(500)!) == ['a', 'd']
	assert snap_of(tl, 990, 20, '') == 'true 1000 a'
	works(mut tl, Call{ op: 'playhead', a: 700 })
	works(mut tl, Call{ op: 'flags', id: 'v1' })
	works(mut tl, Call{ op: 'trim', id: 'a', a: 0, b: 500 })
	assert spans(tl, 'v1')[0] == 'a:0-500'
}

fn test_mute_and_solo_decide_audibility() {
	mut tl := sample()
	works(mut tl, Call{ op: 'flags', id: 'x1' })
	for id in ['v1', 'a1', 'x1'] {
		assert tl.is_track_audible(id)
	}
	assert !tl.is_track_audible('zz') && !tl.is_track_audible('bad id') && !tl.is_track_audible('')
	works(mut tl, Call{ op: 'flags', id: 'a1', flag: true })
	assert tl.is_track_audible('v1') && !tl.is_track_audible('a1') && tl.is_track_audible('x1')
	assert ids(tl.active_clips_at(600)!) == ['a']
	works(mut tl, Call{ op: 'flags', id: 'x1', solo: true })
	assert !tl.is_track_audible('v1') && !tl.is_track_audible('a1') && tl.is_track_audible('x1')
	assert ids(tl.active_clips_at(50)!) == ['e']
	// Muting beats soloing on the same track.
	works(mut tl, Call{ op: 'flags', id: 'a1', flag: true, solo: true })
	assert !tl.is_track_audible('a1') && tl.is_track_audible('x1') && !tl.is_track_audible('v1')
	works(mut tl, Call{ op: 'flags', id: 'v1', solo: true })
	assert ids(tl.active_clips_at(50)!) == ['a', 'e']
	for id in ['x1', 'v1', 'a1'] {
		works(mut tl, Call{ op: 'flags', id: id })
	}
	assert ids(tl.active_clips_at(600)!) == ['a', 'd']
}

fn test_active_clips_at_follows_track_order_and_bounds() {
	mut tl := mk()
	for id in ['t1', 't2', 't3'] {
		tl.add_track(id, id)!
	}
	tl.add_clip(clip('z3', 't3', 100, 200))!
	tl.add_clip(clip('z2', 't2', 150, 151))!
	tl.add_clip(clip('z1b', 't1', 100, 300))!
	tl.add_clip(clip('z1', 't1', 0, 100))!
	assert ids(tl.active_clips_at(0)!) == ['z1']
	assert ids(tl.active_clips_at(100)!) == ['z1b', 'z3']
	assert ids(tl.active_clips_at(150)!) == ['z1b', 'z2', 'z3']
	assert ids(tl.active_clips_at(151)!) == ['z1b', 'z3']
	assert ids(tl.active_clips_at(300)!).len == 0
	assert ids(tl.active_clips_at(max_time_ms)!).len == 0
	for ms in [i64(-1), max_time_ms + 1, min_i64, max_i64] {
		fails_with(mut tl, Call{ op: 'active', a: ms }, msg_time)
	}
}

// per_track finds the active clips one track at a time, straight from the documented rules.
fn per_track(tl Timeline, ms i64) []Clip {
	mut out := []Clip{}
	for t in tl.tracks() {
		if tl.is_track_audible(t.id) {
			out << tl.clips_on_track(t.id).filter(it.start_ms <= ms && ms < it.end_ms)
		}
	}
	return out
}

fn test_active_clips_at_on_a_full_timeline() {
	mut tl := mk(Config{ max_tracks: max_tracks_limit, max_clips: max_clips_limit })
	for k in 0 .. max_tracks_limit {
		tl.add_track('t${k}', 'T')!
	}
	// Adding this many clips one by one is slow, so the test writes the list. 4099 is odd, so k
	// takes every value once, in an order that follows neither the tracks nor the time.
	mut clips := []Clip{cap: max_clips_limit}
	for n in 0 .. max_clips_limit {
		k := n * 4099 % max_clips_limit
		track := k % max_tracks_limit
		start := i64(k / max_tracks_limit) * 100 + track % 7
		clips << Clip{
			id:       'c${k}'
			track_id: 't${track}'
			label:    'C'
			start_ms: start
			end_ms:   start + 90 + track % 5
		}
	}
	tl.clip_list = clips
	assert tl.clip_count() == max_clips_limit
	times := [i64(0), 3, 50, 92, 96, 3150, 6350, 6395, 6400]!
	assert tl.active_clips_at(50)!.len == max_tracks_limit
	for ms in times {
		assert tl.active_clips_at(ms)! == per_track(tl, ms), 'all audible at ${ms}'
	}
	for k in 0 .. max_tracks_limit {
		tl.set_track_flags('t${k}', k % 3 == 0, false, false)!
	}
	assert tl.active_clips_at(50)!.len == 85
	for ms in times {
		assert tl.active_clips_at(ms)! == per_track(tl, ms), 'some muted at ${ms}'
	}
	for k in 0 .. max_tracks_limit {
		// Separate statements: V 0.5.3 miscompiles two % comparisons in one argument list.
		muted := k % 3 == 0
		solo := k % 4 == 0
		tl.set_track_flags('t${k}', muted, solo, false)!
	}
	assert tl.active_clips_at(50)!.len == 21
	for ms in times {
		assert tl.active_clips_at(ms)! == per_track(tl, ms), 'some soloed at ${ms}'
	}
}

fn test_playhead_and_loop_bounds() {
	mut tl := sample()
	works(mut tl, Call{ op: 'playhead', a: max_time_ms })
	assert tl.playhead_ms() == max_time_ms
	works(mut tl, Call{ op: 'playhead', a: 0 })
	for ms in [i64(-1), max_time_ms + 1, min_i64, max_i64] {
		fails_with(mut tl, Call{ op: 'playhead', a: ms }, msg_playhead)
	}
	works(mut tl, Call{ op: 'loop', a: 1000, b: 2000 })
	assert tl.has_loop() && tl.loop_in_ms() == 1000 && tl.loop_out_ms() == 2000
	// The loop does not hold the playhead inside it.
	works(mut tl, Call{ op: 'playhead', a: 5000 })
	assert tl.playhead_ms() == 5000
	for io in [[i64(5), 5], [i64(6), 5], [i64(-1), 5], [i64(0), max_time_ms + 1], [min_i64, max_i64],
		[max_time_ms, max_time_ms]] {
		fails_with(mut tl, Call{ op: 'loop', a: io[0], b: io[1] }, msg_loop_span)
	}
	works(mut tl, Call{ op: 'loop', a: 0, b: 1 })
	assert tl.has_loop() && tl.loop_in_ms() == 0 && tl.loop_out_ms() == 1
	works(mut tl, Call{ op: 'loop', a: 0, b: max_time_ms })
	assert tl.loop_out_ms() == max_time_ms
	works(mut tl, Call{ op: 'clear_loop' })
	assert !tl.has_loop() && tl.loop_in_ms() == 0 && tl.loop_out_ms() == 0
	works(mut tl, Call{ op: 'clear_loop' })
	assert !tl.has_loop() && tl.playhead_ms() == 5000
}

fn test_snap_time_precedence() {
	// A clip edge beats the playhead at the same distance.
	mut a := mk(grid_ms: 0)
	a.add_track('t1', 'T')!
	a.add_track('t2', 'T')!
	a.add_clip(clip('c1', 't1', 1000, 1500))!
	a.set_playhead(1700)!
	assert snap_of(a, 1600, 100, '') == 'true 1500 c1'
	assert snap_of(a, 1600, 99, '') == 'false 1600 '
	assert snap_of(a, 1690, 100, '') == 'true 1700 '
	// The same rank at the same distance goes to the earlier time, whatever the ids.
	a.add_clip(clip('z', 't2', 1000, 1100))!
	a.add_clip(clip('a', 't2', 1300, 1400))!
	assert snap_of(a, 1200, 100, '') == 'true 1100 z'
	// Clip edges at the same time go to the smaller id.
	a.add_clip(clip('m', 't1', 2000, 2100))!
	a.add_clip(clip('k', 't2', 2000, 2050))!
	assert snap_of(a, 2010, 20, '') == 'true 2000 k'
	assert snap_of(a, 2010, 20, 'k') == 'true 2000 m'
	// Markers at the same distance go to the earlier time.
	a.set_playhead(2900)!
	a.set_loop(3100, 5000)!
	assert snap_of(a, 3000, 100, '') == 'true 2900 '
	// The playhead beats the grid, and a nearer grid line beats both.
	mut b := mk(grid_ms: 1000)
	b.add_track('t1', 'T')!
	b.set_playhead(1900)!
	assert snap_of(b, 1950, 50, '') == 'true 1900 '
	assert snap_of(b, 1990, 50, '') == 'true 2000 '
	b.add_clip(clip('k', 't1', 2040, 3000))!
	assert snap_of(b, 2010, 50, '') == 'true 2000 '
	assert snap_of(b, 2030, 50, '') == 'true 2040 k'
	// Two grid lines at the same distance go to the earlier one.
	b.set_playhead(max_time_ms)!
	assert snap_of(b, 1500, 500, '') == 'true 1000 '
	assert snap_of(b, 1500, 499, '') == 'false 1500 '
}

fn test_snap_time_targets_and_limits() {
	mut tl := mk(grid_ms: 0)
	tl.add_track('t1', 'T')!
	tl.add_clip(clip('c', 't1', 1000, 2000))!
	// The tolerance is inclusive.
	assert snap_of(tl, 1010, 10, '') == 'true 1000 c'
	assert snap_of(tl, 1011, 10, '') == 'false 1011 '
	assert snap_of(tl, 1000, 0, '') == 'true 1000 c'
	assert snap_of(tl, 1001, 0, '') == 'false 1001 '
	assert snap_of(tl, 0, 0, '') == 'true 0 '
	// Ignoring a clip hides both of its edges; an absent id hides nothing.
	assert snap_of(tl, 1990, 20, 'c') == 'false 1990 '
	assert snap_of(tl, 1005, 20, 'c') == 'false 1005 '
	assert snap_of(tl, 1990, 20, 'zz') == 'true 2000 c'
	fails_with(mut tl, Call{ op: 'snap', a: 1990, b: 20, id: 'bad id' }, msg_space)
	// Loop ends count only while a loop is set.
	tl.set_loop(3000, 4000)!
	assert snap_of(tl, 3050, 60, '') == 'true 3000 '
	assert snap_of(tl, 3990, 20, '') == 'true 4000 '
	tl.clear_loop()!
	assert snap_of(tl, 3050, 60, '') == 'false 3050 '
	for ms in [i64(-1), max_time_ms + 1, min_i64, max_i64] {
		fails_with(mut tl, Call{ op: 'snap', a: ms, b: 0 }, msg_time)
		fails_with(mut tl, Call{ op: 'snap', a: 0, b: ms }, msg_tolerance)
	}
	// Grid lines past max_time_ms do not exist.
	odd := mk(grid_ms: 7)
	assert snap_of(odd, max_time_ms, 10, '') == 'true 86399999994 '
	assert snap_of(odd, max_time_ms, 5, '') == 'false 86400000000 '
	assert snap_of(odd, 10, 3, '') == 'true 7 '
	assert snap_of(odd, 11, 3, '') == 'true 14 '
	// The widest values work without overflow.
	mut wide := mk(grid_ms: max_time_ms)
	wide.add_track('t1', 'T')!
	wide.set_playhead(max_time_ms)!
	assert snap_of(wide, max_time_ms / 2, max_time_ms, '') == 'true 86400000000 '
	wide.add_clip(clip('all', 't1', 0, max_time_ms))!
	assert snap_of(wide, max_time_ms / 2, max_time_ms, '') == 'true 0 all'
	assert snap_of(wide, max_time_ms, max_time_ms, 'all') == 'true 86400000000 '
	assert snap_of(wide, 0, max_time_ms, 'all') == 'true 0 '
}

// changing_calls makes each of the 11 changing calls on copy_base(), and unlocks x1 as a 12th.
fn changing_calls() []Call {
	mut calls := every_call().filter(it.op !in ['snap', 'active'])
	calls << Call{
		op: 'flags'
		id: 'x1'
	}
	return calls
}

fn copy_base() Timeline {
	mut tl := sample()
	tl.set_playhead(50) or { panic(err) }
	tl.set_loop(100, 200) or { panic(err) }
	return tl
}

fn test_every_change_leaves_a_copy_alone() {
	base := copy_base()
	want := state(base)
	calls := changing_calls()
	assert calls.len == 12
	for c in calls {
		mut fresh := base
		works(mut fresh, c)
		assert state(fresh) != want, c.op
		assert state(base) == want, c.op
		changed := state(fresh)
		mut again := base
		works(mut again, c)
		assert state(fresh) == changed && state(again) == changed, c.op
	}
	assert state(base) == want
}

fn test_two_copies_that_append_stay_apart() {
	base := sample()
	want := state(base)
	mut left := base
	mut right := base
	left.add_track('l', 'L')!
	right.add_track('r', 'R')!
	left.add_clip(clip('lc', 'v1', 7000, 8000))!
	right.add_clip(clip('rc', 'v1', 7000, 8000))!
	left.split_clip('c', 5500, 'ls')!
	right.split_clip('c', 5200, 'rs')!
	left.set_track_flags('a1', true, false, false)!
	right.set_track_flags('v1', false, true, false)!
	left.trim_clip('d', 600, 700)!
	right.trim_clip('d', 800, 900)!
	assert left.tracks().map(it.id) == ['v1', 'a1', 'x1', 'l']
	assert right.tracks().map(it.id) == ['v1', 'a1', 'x1', 'r']
	assert spans(left, 'v1') == ['a:0-1000', 'b:1000-3000', 'c:5000-5500', 'ls:5500-6000',
		'lc:7000-8000']
	assert spans(right, 'v1') == ['a:0-1000', 'b:1000-3000', 'c:5000-5200', 'rs:5200-6000',
		'rc:7000-8000']
	assert spans(left, 'a1') == ['d:600-700'] && spans(right, 'a1') == ['d:800-900']
	assert !left.is_track_audible('a1') && left.is_track_audible('v1')
	assert !right.is_track_audible('a1') && right.is_track_audible('v1')
	assert state(base) == want
}

fn test_returned_slices_are_copies() {
	tl := sample()
	want := state(tl)
	mut ts := tl.tracks()
	ts[0] = Track{
		id: 'zz'
	}
	mut cs := tl.clips_on_track('v1')
	cs[0] = Clip{
		id: 'zz'
	}
	mut act := tl.active_clips_at(500)!
	act[0] = Clip{
		id: 'zz'
	}
	assert state(tl) == want
	assert tl.tracks()[0].id == 'v1' && tl.clips_on_track('v1')[0].id == 'a'
	assert ids(tl.active_clips_at(500)!) == ['a', 'd']
}

// The rest checks Timeline against a model written from the README, step by step.

struct MTrack {
	id     string
	muted  bool
	solo   bool
	locked bool
}

struct MClip {
	id    string
	track string
	label string
	start i64
	end   i64
}

struct Cand {
	time i64
	rank int
	id   string
}

struct Model {
mut:
	tracks     []MTrack
	clips      []MClip
	head       i64
	looping    bool
	loop_in    i64
	loop_out   i64
	max_tracks int
	max_clips  int
	grid       i64
}

struct Rng {
mut:
	state u64
}

fn (mut r Rng) below(n int) int {
	r.state = r.state * 6364136223846793005 + 1442695040888963407
	return int((r.state >> 33) % u64(n))
}

fn (mut r Rng) time() i64 {
	n := r.below(24)
	if n == 0 {
		return -1
	}
	if n == 1 {
		return max_time_ms
	}
	if n == 2 {
		return max_time_ms + 1
	}
	if n == 3 {
		return max_time_ms - 30
	}
	return i64(r.below(50)) * 10
}

fn (mut r Rng) track_id() string {
	return if r.below(15) == 0 { 'bad id' } else { 't${r.below(4)}' }
}

fn (mut r Rng) clip_id(m Model) string {
	if r.below(15) == 0 {
		return 'bad id'
	}
	if m.clips.len > 0 && r.below(3) > 0 {
		return m.clips[r.below(m.clips.len)].id
	}
	return 'c${r.below(12)}'
}

fn good(id string) bool {
	return id != '' && !id.contains(' ')
}

fn dist(a i64, b i64) i64 {
	return if a > b { a - b } else { b - a }
}

fn (m Model) ti(id string) int {
	for i, t in m.tracks {
		if t.id == id {
			return i
		}
	}
	return -1
}

fn (m Model) ci(id string) int {
	for i, c in m.clips {
		if c.id == id {
			return i
		}
	}
	return -1
}

fn (m Model) open(track string) bool {
	i := m.ti(track)
	return good(track) && i >= 0 && !m.tracks[i].locked
}

// editable returns the index of a clip that may change, or -1.
fn (m Model) editable(id string) int {
	i := m.ci(id)
	if !good(id) || i < 0 || !m.open(m.clips[i].track) {
		return -1
	}
	return i
}

fn (m Model) busy(track string, start i64, end i64, skip string) bool {
	for c in m.clips {
		if c.track == track && c.id != skip && c.start < end && start < c.end {
			return true
		}
	}
	return false
}

fn (m Model) hears(t MTrack) bool {
	mut solo := false
	for x in m.tracks {
		solo = solo || x.solo
	}
	return !t.muted && (t.solo || !solo)
}

fn better(x Cand, y Cand, raw i64) bool {
	if dist(x.time, raw) != dist(y.time, raw) {
		return dist(x.time, raw) < dist(y.time, raw)
	}
	if x.rank != y.rank {
		return x.rank < y.rank
	}
	if x.time != y.time {
		return x.time < y.time
	}
	return x.id < y.id
}

fn (m Model) snap(raw i64, tol i64, ignore string) ?string {
	if raw < 0 || raw > max_time_ms || tol < 0 || tol > max_time_ms {
		return none
	}
	if ignore != '' && !good(ignore) {
		return none
	}
	mut cands := []Cand{}
	for c in m.clips {
		if c.id != ignore {
			cands << Cand{ time: c.start, rank: 0, id: c.id }
			cands << Cand{ time: c.end, rank: 0, id: c.id }
		}
	}
	cands << Cand{ time: m.head, rank: 1, id: '' }
	if m.looping {
		cands << Cand{ time: m.loop_in, rank: 1, id: '' }
		cands << Cand{ time: m.loop_out, rank: 1, id: '' }
	}
	if m.grid > 0 {
		k := raw / m.grid
		for j in [k - 1, k, k + 1, k + 2] {
			if j >= 0 && j * m.grid <= max_time_ms {
				cands << Cand{ time: j * m.grid, rank: 2, id: '' }
			}
		}
	}
	mut found := false
	mut best := Cand{}
	for x in cands {
		if dist(x.time, raw) <= tol && (!found || better(x, best, raw)) {
			best = x
			found = true
		}
	}
	if !found {
		return 'false ${raw} '
	}
	return 'true ${best.time} ${best.id}'
}

// apply returns what Timeline should answer, or none when the call should fail.
fn (mut m Model) apply(c Call) ?string {
	match c.op {
		'add_track' {
			if !good(c.id) || m.ti(c.id) >= 0 || m.tracks.len >= m.max_tracks {
				return none
			}
			m.tracks << MTrack{
				id: c.id
			}
		}
		'remove_track' {
			if !good(c.id) {
				return none
			}
			i := m.ti(c.id)
			if i < 0 {
				return 'false'
			}
			if m.tracks[i].locked {
				return none
			}
			m.tracks.delete(i)
			m.clips = m.clips.filter(it.track != c.id)
			return 'true'
		}
		'flags' {
			i := m.ti(c.id)
			if !good(c.id) || i < 0 {
				return none
			}
			m.tracks[i] = MTrack{
				id:     c.id
				muted:  c.flag
				solo:   c.solo
				locked: c.locked
			}
		}
		'add_clip' {
			n := c.input
			if !m.open(n.track_id) || !good(n.id) || m.ci(n.id) >= 0 || m.clips.len >= m.max_clips {
				return none
			}
			if n.start_ms < 0 || n.start_ms >= n.end_ms || n.end_ms > max_time_ms
				|| m.busy(n.track_id, n.start_ms, n.end_ms, '') {
				return none
			}
			m.clips << MClip{ id: n.id, track: n.track_id, label: n.label, start: n.start_ms, end: n.end_ms }
		}
		'move' {
			i := m.editable(c.id)
			if i < 0 || !m.open(c.id2) {
				return none
			}
			x := m.clips[i]
			dur := x.end - x.start
			if c.a < 0 || c.a > max_time_ms - dur || m.busy(c.id2, c.a, c.a + dur, x.id) {
				return none
			}
			m.clips[i] = MClip{ id: x.id, track: c.id2, label: x.label, start: c.a, end: c.a + dur }
		}
		'trim' {
			i := m.editable(c.id)
			if i < 0 || c.a < 0 || c.a >= c.b || c.b > max_time_ms {
				return none
			}
			x := m.clips[i]
			if m.busy(x.track, c.a, c.b, x.id) {
				return none
			}
			m.clips[i] = MClip{ id: x.id, track: x.track, label: x.label, start: c.a, end: c.b }
		}
		'split' {
			i := m.editable(c.id)
			if i < 0 || !good(c.id2) || m.ci(c.id2) >= 0 || m.clips.len >= m.max_clips {
				return none
			}
			x := m.clips[i]
			if c.a <= x.start || c.a >= x.end {
				return none
			}
			m.clips[i] = MClip{ id: x.id, track: x.track, label: x.label, start: x.start, end: c.a }
			m.clips << MClip{ id: c.id2, track: x.track, label: x.label, start: c.a, end: x.end }
		}
		'remove_clip' {
			if !good(c.id) {
				return none
			}
			if m.ci(c.id) < 0 {
				return 'false'
			}
			i := m.editable(c.id)
			if i < 0 {
				return none
			}
			x := m.clips[i]
			m.clips.delete(i)
			for k in 0 .. m.clips.len {
				y := m.clips[k]
				if c.flag && y.track == x.track && y.start >= x.end {
					d := x.end - x.start
					m.clips[k] = MClip{ id: y.id, track: y.track, label: y.label, start: y.start - d, end: y.end - d }
				}
			}
			return 'true'
		}
		'playhead' {
			if c.a < 0 || c.a > max_time_ms {
				return none
			}
			m.head = c.a
		}
		'loop' {
			if c.a < 0 || c.a >= c.b || c.b > max_time_ms {
				return none
			}
			m.looping = true
			m.loop_in = c.a
			m.loop_out = c.b
		}
		'clear_loop' {
			m.looping = false
			m.loop_in = 0
			m.loop_out = 0
		}
		'snap' {
			return m.snap(c.a, c.b, c.id)
		}
		'active' {
			if c.a < 0 || c.a > max_time_ms {
				return none
			}
			mut out := []string{}
			for t in m.tracks {
				for x in m.clips {
					if m.hears(t) && x.track == t.id && x.start <= c.a && c.a < x.end {
						out << x.id
					}
				}
			}
			return out.join(',')
		}
		else {
			panic('unknown call ${c.op}')
		}
	}
	return 'ok'
}

fn (mut r Rng) call(m Model) Call {
	op := ops[r.below(ops.len)]
	match op {
		'add_track', 'remove_track' {
			return Call{
				op:   op
				id:   r.track_id()
				text: 'T'
			}
		}
		'flags' {
			id := r.track_id()
			muted := r.below(4) == 0
			solo := r.below(4) == 0
			locked := r.below(6) == 0
			return Call{
				op:     op
				id:     id
				flag:   muted
				solo:   solo
				locked: locked
			}
		}
		'add_clip' {
			id := if r.below(15) == 0 { 'bad id' } else { 'c${r.below(12)}' }
			track := r.track_id()
			start := r.time()
			end := start + i64(r.below(9)) * 10
			return Call{
				op:    op
				input: ClipInput{
					id:       id
					track_id: track
					label:    'L ${id}'
					start_ms: start
					end_ms:   end
				}
			}
		}
		'move' {
			id := r.clip_id(m)
			track := r.track_id()
			return Call{
				op:  op
				id:  id
				id2: track
				a:   r.time()
			}
		}
		'trim' {
			id := r.clip_id(m)
			start := r.time()
			end := start + i64(r.below(12) - 2) * 10
			return Call{
				op: op
				id: id
				a:  start
				b:  end
			}
		}
		'split' {
			id := r.clip_id(m)
			i := m.ci(id)
			mut at := r.time()
			if i >= 0 && r.below(4) > 0 {
				span := m.clips[i].end - m.clips[i].start
				off := if span < 1000 { i64(r.below(int(span) + 1)) } else { span / 2 }
				at = m.clips[i].start + off
			}
			right := 'c${r.below(12)}'
			return Call{
				op:  op
				id:  id
				a:   at
				id2: right
			}
		}
		'remove_clip' {
			id := r.clip_id(m)
			return Call{
				op:   op
				id:   id
				flag: r.below(2) == 0
			}
		}
		'playhead', 'active' {
			return Call{
				op: op
				a:  r.time()
			}
		}
		'loop' {
			start := r.time()
			end := start + i64(r.below(10) - 1) * 10
			return Call{
				op: op
				a:  start
				b:  end
			}
		}
		'snap' {
			raw := r.time()
			tol := [i64(0), 5, 10, 30, 100, 1000, max_time_ms, -1][r.below(8)]
			ignore := if r.below(2) == 0 { '' } else { r.clip_id(m) }
			return Call{
				op: op
				a:  raw
				b:  tol
				id: ignore
			}
		}
		else {
			return Call{
				op: op
			}
		}
	}
}

// sound checks the invariants every timeline keeps: sorted, bounded, non-overlapping clips.
fn sound(tl Timeline) bool {
	for t in tl.tracks() {
		clips := tl.clips_on_track(t.id)
		for k, c in clips {
			if c.start_ms < 0 || c.start_ms >= c.end_ms || c.end_ms > max_time_ms {
				return false
			}
			if k > 0 && clips[k - 1].end_ms > c.start_ms {
				return false
			}
		}
	}
	return true
}

fn same_state(tl Timeline, m Model) bool {
	got := tl.tracks()
	if got.len != m.tracks.len || tl.track_count() != m.tracks.len
		|| tl.clip_count() != m.clips.len {
		return false
	}
	mut end := i64(0)
	for c in m.clips {
		if c.end > end {
			end = c.end
		}
	}
	if tl.duration_ms() != end || tl.playhead_ms() != m.head || tl.has_loop() != m.looping
		|| tl.loop_in_ms() != m.loop_in || tl.loop_out_ms() != m.loop_out {
		return false
	}
	for i, t in m.tracks {
		g := got[i]
		if g.id != t.id || g.muted != t.muted || g.solo != t.solo || g.locked != t.locked
			|| tl.is_track_audible(t.id) != m.hears(t) {
			return false
		}
		mut want := m.clips.filter(it.track == t.id)
		want.sort(a.start < b.start)
		have := tl.clips_on_track(t.id)
		if have.len != want.len {
			return false
		}
		for k, w in want {
			h := have[k]
			if h.id != w.id || h.track_id != t.id || h.label != w.label || h.start_ms != w.start
				|| h.end_ms != w.end {
				return false
			}
		}
	}
	return true
}

fn test_random_steps_match_a_model() {
	configs := [Config{
		max_tracks: 3
		max_clips:  6
		grid_ms:    100
	}, Config{
		max_tracks: 5
		max_clips:  10
		grid_ms:    0
	}, Config{
		max_tracks: 1
		max_clips:  2
		grid_ms:    7
	}, Config{
		max_tracks: 4
		max_clips:  8
		grid_ms:    250
	}]
	mut r := Rng{
		state: 20261208
	}
	mut steps := 0
	mut failures := 0
	mut done := map[string]int{}
	mut refused := map[string]int{}
	for cfg in configs {
		mut tl := mk(cfg)
		mut m := Model{
			max_tracks: cfg.max_tracks
			max_clips:  cfg.max_clips
			grid:       cfg.grid_ms
		}
		for _ in 0 .. 2500 {
			c := r.call(m)
			if want := m.apply(c) {
				got := run(mut tl, c) or { panic('step ${steps} ${c.op} failed: ${err}') }
				assert got == want, 'step ${steps} ${c.op}'
				done[c.op]++
				if c.op == 'snap' && want.starts_with('true') {
					done['snapped']++
				}
				if c.op == 'remove_clip' && c.flag && want == 'true' {
					done['ripple']++
				}
			} else {
				before := state(tl)
				if got := run(mut tl, c) {
					assert false, 'step ${steps} ${c.op} should fail but returned ${got}'
				} else {
					assert err.msg().starts_with('sequencer: ')
					refused[err.msg()]++
				}
				assert state(tl) == before, 'step ${steps} ${c.op}'
				failures++
			}
			assert same_state(tl, m), 'step ${steps} ${c.op}'
			assert sound(tl), 'step ${steps} ${c.op}'
			steps++
		}
	}
	assert steps == 10000
	// Floors sit near 65% of the counts this fixed seed measures, so a generator that stops
	// reaching full timelines, locks, overlaps or any refusal reason fails here.
	assert failures >= 3300 && failures <= 6700, 'failures ${failures}'
	floors := {
		'add_track':    125
		'remove_track': 230
		'flags':        290
		'add_clip':     230
		'move':         95
		'trim':         110
		'split':        95
		'remove_clip':  430
		'ripple':       100
		'playhead':     250
		'loop':         175
		'clear_loop':   255
		'snap':         400
		'snapped':      260
		'active':       480
	}
	for name, floor in floors {
		assert done[name] >= floor, '${name} ${done[name]}'
	}
	refusals := {
		msg_no_clip:         680
		msg_no_track:        740
		msg_space:           360
		msg_loop_span:       90
		msg_tolerance:       60
		msg_time:            95
		msg_dup_track:       285
		msg_cut:             50
		msg_clip_span:       175
		msg_dup_clip:        145
		msg_too_many_tracks: 100
		msg_too_many_clips:  29
		msg_overlap:         50
		msg_locked:          360
		msg_move_range:      11
		msg_playhead:        12
	}
	for msg, floor in refusals {
		assert refused[msg] >= floor, '${msg} ${refused[msg]}'
	}
}
