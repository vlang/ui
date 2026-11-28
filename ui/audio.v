@[has_globals]
module ui2

// Audio playback with the system's media controls: one track at a time,
// shown on the lock screen, in Control Center and the macOS Now Playing menu,
// and in Android's media notification, where it can be paused, resumed,
// skipped and stopped.
//
// The platform files only play the file, publish what is playing and report
// what happened. Deciding what comes next (a queue, repeat modes, shuffle) is
// the application's: it reacts to `.finished`, `.next` and `.previous` events
// by calling audio_play again. Those events are delivered synchronously on the
// platform's main thread, while the system still treats the app as playing,
// so the next track starts even when the app is in the background. When the
// handler starts nothing after `.finished` or `.failed`, playback stops and
// the media controls go away.
//
// Platforms: iOS and macOS (AVAudioPlayer, MPRemoteCommandCenter and
// MPNowPlayingInfoCenter, audio_apple.h) and Android (MediaPlayer and a
// MediaSession behind a media playback foreground service, android/java). On
// Android the application also has to ship ui2's Java classes and call
// `io.v.ui2.AudioPlayer.init(context)` from its activity; see
// android/README.md. Other platforms report audio_supported() false.

pub enum AudioState {
	stopped
	paused
	playing
}

// What happened to playback. The native values are fixed: the platform
// bridges send them as integers.
pub enum AudioEventKind {
	none
	resumed  // Playback started again from the system controls.
	paused   // Paused from the system controls, or by the system (a call, unplugged headphones).
	seeked   // Moved within the track from the system controls.
	stopped  // Closed from the system controls; the media controls are gone.
	next     // The user asked for the next track.
	previous // The user asked for the previous track.
	finished // The track played to its end.
	failed   // The track could not be decoded further.
}

pub struct AudioEvent {
pub:
	kind        AudioEventKind
	position_ms int
}

pub type AudioEventFn = fn (AudioEvent)

// The words on Android's media notification and its channel; the other
// platforms label their controls themselves.
pub struct AudioLabels {
pub:
	channel  string = 'Media playback'
	play     string = 'Play'
	pause    string = 'Pause'
	next     string = 'Next'
	previous string = 'Previous'
	close    string = 'Close'
}

// What the system's media controls show for the current track.
pub struct NowPlaying {
pub:
	title   string
	artist  string
	artwork string // Path to a JPEG or PNG; empty for none.
	// Whether the next and previous buttons are offered.
	has_next     bool = true
	has_previous bool = true
}

// Tags read from an audio file by audio_metadata.
pub struct AudioMetadata {
pub:
	title       string
	artist      string
	duration_ms int
	// Whether the file's embedded picture was written to the artwork path.
	has_artwork bool
}

__global g_audio_handler = AudioEventFn(unsafe { nil })

// audio_supported reports whether this platform can play audio through ui2.
pub fn audio_supported() bool {
	return native_audio_supported()
}

// audio_on_event sets the function that hears about playback events. It runs
// on the platform's main thread: the UI thread on iOS, macOS and in Android
// apps that drive their own views, but not the frame thread of a
// NativeActivity app.
pub fn audio_on_event(handler AudioEventFn) {
	g_audio_handler = handler
}

// audio_play replaces whatever is playing with the file at path and starts
// it. It returns false when the file cannot be played.
pub fn audio_play(path string) bool {
	return native_audio_play(path)
}

pub fn audio_pause() {
	native_audio_pause()
}

// audio_resume continues a paused track; it is false when nothing is loaded
// or the system did not let playback start.
pub fn audio_resume() bool {
	return native_audio_resume()
}

// audio_stop unloads the track and removes the system's media controls.
pub fn audio_stop() {
	native_audio_stop()
}

pub fn audio_seek(position_ms int) {
	native_audio_seek(if position_ms < 0 { 0 } else { position_ms })
}

pub fn audio_position() int {
	return native_audio_position()
}

pub fn audio_duration() int {
	return native_audio_duration()
}

pub fn audio_state() AudioState {
	return match native_audio_state() {
		2 { .playing }
		1 { .paused }
		else { .stopped }
	}
}

// audio_set_now_playing updates the system's media controls for the loaded
// track. Call it after audio_play.
pub fn audio_set_now_playing(info NowPlaying) {
	native_audio_set_now_playing(info)
}

pub fn audio_set_labels(labels AudioLabels) {
	native_audio_set_labels(labels)
}

// audio_metadata reads the title, artist and length of an audio file. When
// artwork_path is not empty and the file embeds a picture, a JPEG of it no
// larger than artwork_size pixels on its longer side is written there.
pub fn audio_metadata(path string, artwork_path string, artwork_size int) ?AudioMetadata {
	return parse_audio_metadata(native_audio_metadata(path, artwork_path, artwork_size))
}

// The bridges describe a file as `duration\thas_artwork\ttitle\tartist`.
fn parse_audio_metadata(line string) ?AudioMetadata {
	fields := line.split('\t')
	if fields.len != 4 || fields[0].int() <= 0 {
		return none
	}
	return AudioMetadata{
		duration_ms: fields[0].int()
		has_artwork: fields[1] == '1'
		title:       fields[2].trim_space()
		artist:      fields[3].trim_space()
	}
}

fn audio_event_kind(kind int) AudioEventKind {
	return match kind {
		1 { .resumed }
		2 { .paused }
		3 { .seeked }
		4 { .stopped }
		5 { .next }
		6 { .previous }
		7 { .finished }
		8 { .failed }
		else { .none }
	}
}

// The bridges call this on the platform's main thread.
@[export: 'ui2_audio_native_event']
fn audio_native_event(kind int, position_ms int) {
	event := AudioEvent{
		kind:        audio_event_kind(kind)
		position_ms: position_ms
	}
	if event.kind == .none || isnil(g_audio_handler) {
		return
	}
	g_audio_handler(event)
}

// Tabs and line breaks separate the fields the bridges exchange.
fn audio_field(text string) string {
	return text.replace_each(['\t', ' ', '\n', ' ', '\r', ' '])
}
