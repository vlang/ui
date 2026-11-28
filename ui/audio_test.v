module ui2

fn test_parse_audio_metadata_reads_the_bridge_line() {
	meta := parse_audio_metadata('184000\t1\tSong \tArtist') or { panic('no metadata') }
	assert meta.duration_ms == 184000
	assert meta.has_artwork
	assert meta.title == 'Song'
	assert meta.artist == 'Artist'
}

fn test_parse_audio_metadata_rejects_unplayable_files() {
	assert parse_audio_metadata('') == none
	assert parse_audio_metadata('0\t0\t\t') == none
	assert parse_audio_metadata('12\t0\tonly three') == none
}

fn test_audio_event_kinds_match_the_bridges() {
	assert audio_event_kind(1) == .resumed
	assert audio_event_kind(4) == .stopped
	assert audio_event_kind(7) == .finished
	assert audio_event_kind(8) == .failed
	assert audio_event_kind(42) == .none
}

struct AudioEventLog {
mut:
	kinds []AudioEventKind
}

fn test_audio_events_reach_the_handler() {
	mut log := &AudioEventLog{}
	audio_on_event(fn [mut log] (event AudioEvent) {
		log.kinds << event.kind
	})
	audio_native_event(5, 1000)
	audio_native_event(0, 0)
	audio_on_event(unsafe { nil })
	assert log.kinds == [AudioEventKind.next]
}

fn test_audio_field_keeps_one_line() {
	assert audio_field('a\tb\nc\rd') == 'a b c d'
}
