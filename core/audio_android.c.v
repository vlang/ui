module ui2

// Android: the C bridge in audio_android.h calls the static methods of
// io.v.ui2.AudioPlayer (android/java), which the application ships and
// initializes from its activity.
#flag -I @VMODROOT/core
#include "audio_android.h"

fn C.ui2_audio_android_command(action &char, path &char, value int) int
fn C.ui2_audio_android_now_playing(title &char, artist &char, artwork &char, has_next int, has_previous int)
fn C.ui2_audio_android_labels(labels &char)
fn C.ui2_audio_android_metadata(path &char, artwork &char, size int) &char

fn audio_android(action string, path string, value int) int {
	return C.ui2_audio_android_command(&char(action.str), &char(path.str), value)
}

fn native_audio_supported() bool {
	return audio_android('available', '', 0) == 1
}

fn native_audio_play(path string) bool {
	return audio_android('play', path, 0) == 1
}

fn native_audio_pause() {
	audio_android('pause', '', 0)
}

fn native_audio_resume() bool {
	return audio_android('resume', '', 0) == 1
}

fn native_audio_stop() {
	audio_android('stop', '', 0)
}

fn native_audio_seek(position int) {
	audio_android('seek', '', position)
}

fn native_audio_position() int {
	return audio_android('position', '', 0)
}

fn native_audio_duration() int {
	return audio_android('duration', '', 0)
}

fn native_audio_state() int {
	return audio_android('state', '', 0)
}

fn native_audio_set_now_playing(info NowPlaying) {
	C.ui2_audio_android_now_playing(&char(info.title.str), &char(info.artist.str), &char(info.artwork.str),
		if info.has_next { 1 } else { 0 }, if info.has_previous { 1 } else { 0 })
}

fn native_audio_set_labels(labels AudioLabels) {
	line := [labels.channel, labels.play, labels.pause, labels.next, labels.previous, labels.close].map(audio_field(it)).join('\t')
	C.ui2_audio_android_labels(&char(line.str))
}

fn native_audio_metadata(path string, artwork string, size int) string {
	line := C.ui2_audio_android_metadata(&char(path.str), &char(artwork.str), size)
	if isnil(line) {
		return ''
	}
	result := unsafe { cstring_to_vstring(line) }
	unsafe { C.free(line) }
	return result
}
