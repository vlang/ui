module ui2

// Linux, Windows and the BSDs have no audio bridge in ui2 yet:
// audio_supported() is false and every call does nothing.
$if !macos && !ios && !android {
	fn native_audio_supported() bool {
		return false
	}

	fn native_audio_play(_ string) bool {
		return false
	}

	fn native_audio_pause() {}

	fn native_audio_resume() bool {
		return false
	}

	fn native_audio_stop() {}

	fn native_audio_seek(_ int) {}

	fn native_audio_position() int {
		return 0
	}

	fn native_audio_duration() int {
		return 0
	}

	fn native_audio_state() int {
		return 0
	}

	fn native_audio_set_now_playing(_ NowPlaying) {}

	fn native_audio_set_labels(_ AudioLabels) {}

	fn native_audio_metadata(_ string, _ string, _ int) string {
		return ''
	}
}
