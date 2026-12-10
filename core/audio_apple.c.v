module ui2

// iOS and macOS: audio_apple.h drives AVAudioPlayer and the MediaPlayer
// framework's remote commands and Now Playing info through the Objective-C
// runtime, so it needs no link flags.
$if macos || ios {
	#flag -I @VMODROOT/core
	#include "audio_apple.h"

	fn C.ui2_audio_play(path &char) int
	fn C.ui2_audio_pause()
	fn C.ui2_audio_resume() int
	fn C.ui2_audio_stop()
	fn C.ui2_audio_seek(position int)
	fn C.ui2_audio_position() int
	fn C.ui2_audio_duration() int
	fn C.ui2_audio_state() int
	fn C.ui2_audio_now_playing(title &char, artist &char, artwork &char, has_next int, has_previous int)
	fn C.ui2_audio_metadata(path &char, artwork &char, size int) &char
	fn C.ui2_audio_available() int

	fn native_audio_supported() bool {
		return C.ui2_audio_available() == 1
	}

	fn native_audio_play(path string) bool {
		return C.ui2_audio_play(&char(path.str)) == 1
	}

	fn native_audio_pause() {
		C.ui2_audio_pause()
	}

	fn native_audio_resume() bool {
		return C.ui2_audio_resume() == 1
	}

	fn native_audio_stop() {
		C.ui2_audio_stop()
	}

	fn native_audio_seek(position int) {
		C.ui2_audio_seek(position)
	}

	fn native_audio_position() int {
		return C.ui2_audio_position()
	}

	fn native_audio_duration() int {
		return C.ui2_audio_duration()
	}

	fn native_audio_state() int {
		return C.ui2_audio_state()
	}

	fn native_audio_set_now_playing(info NowPlaying) {
		C.ui2_audio_now_playing(&char(info.title.str), &char(info.artist.str), &char(info.artwork.str),
			if info.has_next { 1 } else { 0 }, if info.has_previous { 1 } else { 0 })
	}

	fn native_audio_set_labels(_ AudioLabels) {}

	fn native_audio_metadata(path string, artwork string, size int) string {
		line := C.ui2_audio_metadata(&char(path.str), &char(artwork.str), size)
		if isnil(line) {
			return ''
		}
		result := unsafe { cstring_to_vstring(line) }
		unsafe { C.free(line) }
		return result
	}
}
