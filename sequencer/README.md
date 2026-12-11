# `ui.sequencer`

Opt-in state for a multi-track clip timeline (`import ui.sequencer`), as in video and audio editors, animation and cue timelines, or span waterfalls of agent traces. It has no imports and no global state, counts time in integer milliseconds, and draws and plays nothing: the application renders `tracks()` and `clips_on_track` and calls these functions from its pointer, key and script handlers.

```v
import ui.sequencer

mut tl := sequencer.new_timeline(grid_ms: 500)!
tl.add_track('v1', 'Video')!
tl.add_track('a1', 'Dialog')!
tl.add_clip(id: 'intro', track_id: 'v1', label: 'Intro', start_ms: 0, end_ms: 4000)!
tl.add_clip(id: 'talk', track_id: 'a1', label: 'Talk', start_ms: 1000, end_ms: 6000)!
tl.split_clip('talk', 3000, 'talk-2')!
removed := tl.remove_clip('talk', true)!
s := tl.snap_time(3900, 200, '')!
assert removed && s.time_ms == 4000 && s.source_clip_id == 'intro'
assert tl.active_clips_at(2000)!.map(it.id) == ['intro', 'talk-2']
```

## Semantics

- **Tracks**: `add_track(id, label)` appends an unmuted, unsoloed, unlocked track with a new id, up to `max_tracks` (32 by default, 1 to 128). `set_track_flags(id, muted, solo, locked)` replaces all three flags, also on a locked track. `remove_track` deletes a track and its clips, returns false when no track has the id, and fails on a locked track.
- **Clips**: a clip covers `[start_ms, end_ms)` with `0 <= start_ms < end_ms <= max_time_ms`, which is 86,400,000,000 (1,000 days). Clip ids are unique across all tracks, a timeline holds up to `max_clips` clips (1024 by default, 1 to 8192), and clips on one track never overlap, though one may end where the next starts. `clips_on_track` returns them by `start_ms`, and `duration_ms` is the largest `end_ms`, or 0 without clips.
- **Editing**: `add_clip`, `move_clip` (to any track at a new start, keeping the duration) and `trim_clip` (both ends) fail when the clip would overlap another. They and `split_clip`, which cuts strictly inside a clip and gives the right part the new id and the same label, fail on a locked track, a locked destination included. `remove_clip` returns false when no clip has the id and fails on a locked track. With `ripple`, the clips of its track that start at or after its end move earlier by its duration.
- **Playback**: `set_playhead` takes 0 to `max_time_ms` and ignores the loop. `set_loop(in_ms, out_ms)` needs `0 <= in_ms < out_ms <= max_time_ms`, and `clear_loop` removes the loop. A track is audible when it is unmuted and, if any track is soloed, soloed. `active_clips_at(ms)` returns the clips covering `ms` on audible tracks in track order.
- **Snapping**: `snap_time(raw_ms, tolerance_ms, ignore_clip_id)` returns the target within `tolerance_ms` nearest `raw_ms`: a clip edge (not those of `ignore_clip_id`), the playhead, a loop end while a loop is set, or a multiple of `grid_ms` up to `max_time_ms` (`grid_ms` is 1000 by default, and 0 turns the grid off). Equal distances go to a clip edge, then the playhead or a loop end, then the grid, then the earlier time, then the smaller clip id. Without a target it returns `snapped: false` and `raw_ms`.
- **Safety**: ids have 1 to 128 bytes and labels 1 to 256, in UTF-8 (RFC 3629) without control characters, U+2028, U+2029 or the 12 bidi controls such as U+202E; ids have no white space either. A time argument outside 0 to `max_time_ms` makes the call fail. A failed call changes nothing, its error never repeats the input, and a change to one copy of a timeline never shows in another.
- **Zero values**: `Timeline{}` and a value decoded from JSON fail every changing call, `snap_time` and `active_clips_at`. `is_initialized`, `track_count`, `clip_count`, `tracks`, `clips_on_track`, `playhead_ms`, `duration_ms`, `is_track_audible`, `has_loop`, `loop_in_ms` and `loop_out_ms` never fail, and return zero or empty results for those values, for an unknown track and for a malformed id.
