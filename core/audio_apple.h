// Audio playback for core/audio_apple.c.v on iOS and macOS: AVAudioPlayer for
// the track, MPRemoteCommandCenter for the lock screen, Control Center,
// headset and keyboard media keys, MPNowPlayingInfoCenter for what they show,
// and AVURLAsset with ImageIO for a file's tags and artwork.
//
// Like speech_darwin.h this is plain C with no Objective-C syntax and no
// block literals, so that tcc and ARC builds both take it: every object is a
// void* sent messages through objc_msgSend casts, with manual retain and
// release. The frameworks are opened with dlopen, so no link flags are
// needed. The one block, MPMediaItemArtwork's request handler, is a
// hand-built global block (the Block ABI's layout with _NSConcreteGlobalBlock
// as its isa). The player's delegate and the remote commands' target are
// classes built at run time.
//
// Threads: the ui2_audio_* functions run on the main thread, as V's UI does
// on these platforms. AVAudioPlayer's delegate and the remote commands call
// back on the main thread too; anything that arrives elsewhere is moved there
// before it reaches V through ui2_audio_native_event. ui2_audio_metadata may
// run on any thread.
#ifndef UI2_AUDIO_APPLE_H
#define UI2_AUDIO_APPLE_H

#include <TargetConditionals.h>
#include <dispatch/dispatch.h>
#include <dlfcn.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#if defined(__OBJC__) && defined(__has_feature)
#if __has_feature(objc_arc)
#define UI2_AU_BRIDGE __bridge
#endif
#endif
#ifndef UI2_AU_BRIDGE
#define UI2_AU_BRIDGE
#endif

// Event kinds, in the order of AudioEventKind in core/audio.v.
#define UI2_AU_RESUMED 1
#define UI2_AU_PAUSED 2
#define UI2_AU_SEEKED 3
#define UI2_AU_STOPPED 4
#define UI2_AU_NEXT 5
#define UI2_AU_PREVIOUS 6
#define UI2_AU_FINISHED 7
#define UI2_AU_FAILED 8

// MPRemoteCommandHandlerStatus.
#define UI2_AU_HANDLED 0L
#define UI2_AU_NO_ITEM 110L
#define UI2_AU_COMMAND_FAILED 200L

// MPNowPlayingPlaybackState, which only macOS reads.
#define UI2_AU_STATE_PLAYING 1L
#define UI2_AU_STATE_PAUSED 2L
#define UI2_AU_STATE_STOPPED 3L

extern void ui2_audio_native_event(int kind, int position_ms);
extern void* objc_autoreleasePoolPush(void);
extern void objc_autoreleasePoolPop(void* pool);

typedef struct ui2_au_size {
	double width;
	double height;
} ui2_au_size;

typedef struct ui2_au_block_descriptor {
	unsigned long reserved;
	unsigned long size;
	const char* signature;
} ui2_au_block_descriptor;

typedef struct ui2_au_block {
	void* isa;
	int flags;
	int reserved;
	void* invoke;
	ui2_au_block_descriptor* descriptor;
} ui2_au_block;

#define UI2_AU_BLOCK_IS_GLOBAL (1 << 28)
#define UI2_AU_BLOCK_HAS_SIGNATURE (1 << 30)

static int ui2_au_loaded;        // 1 when the frameworks opened, -1 when they did not.
static void* ui2_au_player;      // AVAudioPlayer, retained.
static void* ui2_au_delegate;    // UI2AudioDelegate, retained for the process.
static void* ui2_au_target;      // UI2AudioCommands, retained for the process.
static int ui2_au_commands_ready;
static char* ui2_au_title;
static char* ui2_au_artist;
static char* ui2_au_artwork_path;
static void* ui2_au_artwork_image; // UIImage or NSImage, retained.
static int ui2_au_has_next = 1;
static int ui2_au_has_previous = 1;
static ui2_au_block ui2_au_artwork_block;
static ui2_au_block_descriptor ui2_au_artwork_descriptor;

// --- Messages ---------------------------------------------------------------

static SEL ui2_au_sel(const char* name) {
	return sel_registerName(name);
}

static void* ui2_au_class(const char* name) {
	return (UI2_AU_BRIDGE void*)objc_getClass(name);
}

static void* ui2_au_send(void* target, const char* sel) {
	if (target == NULL) return NULL;
	return ((void* (*)(void*, SEL))objc_msgSend)(target, ui2_au_sel(sel));
}

static void* ui2_au_send1(void* target, const char* sel, void* a) {
	if (target == NULL) return NULL;
	return ((void* (*)(void*, SEL, void*))objc_msgSend)(target, ui2_au_sel(sel), a);
}

static void* ui2_au_send2(void* target, const char* sel, void* a, void* b) {
	if (target == NULL) return NULL;
	return ((void* (*)(void*, SEL, void*, void*))objc_msgSend)(target, ui2_au_sel(sel), a, b);
}

static int ui2_au_bool(void* target, const char* sel) {
	if (target == NULL) return 0;
	return ((signed char (*)(void*, SEL))objc_msgSend)(target, ui2_au_sel(sel)) != 0;
}

static int ui2_au_bool1(void* target, const char* sel, void* a) {
	if (target == NULL) return 0;
	return ((signed char (*)(void*, SEL, void*))objc_msgSend)(target, ui2_au_sel(sel), a) != 0;
}

static void ui2_au_set_bool(void* target, const char* sel, int value) {
	if (target == NULL) return;
	((void (*)(void*, SEL, signed char))objc_msgSend)(target, ui2_au_sel(sel), (signed char)(value != 0));
}

static void ui2_au_set_long(void* target, const char* sel, long value) {
	if (target == NULL) return;
	((void (*)(void*, SEL, long))objc_msgSend)(target, ui2_au_sel(sel), value);
}

static double ui2_au_double(void* target, const char* sel) {
	if (target == NULL) return 0;
	return ((double (*)(void*, SEL))objc_msgSend)(target, ui2_au_sel(sel));
}

static void ui2_au_set_double(void* target, const char* sel, double value) {
	if (target == NULL) return;
	((void (*)(void*, SEL, double))objc_msgSend)(target, ui2_au_sel(sel), value);
}

static int ui2_au_responds(void* target, const char* sel) {
	return target != NULL && ((signed char (*)(void*, SEL, SEL))objc_msgSend)(target,
		ui2_au_sel("respondsToSelector:"), ui2_au_sel(sel)) != 0;
}

static void ui2_au_release(void* object) {
	if (object != NULL) ui2_au_send(object, "release");
}

static void* ui2_au_string(const char* utf8) {
	return ui2_au_send1(ui2_au_class("NSString"), "stringWithUTF8String:", (void*)(utf8 != NULL ? utf8 : ""));
}

static void* ui2_au_file_url(const char* path) {
	return ui2_au_send1(ui2_au_class("NSURL"), "fileURLWithPath:", ui2_au_string(path));
}

static void* ui2_au_number(double value) {
	return ((void* (*)(void*, SEL, double))objc_msgSend)(ui2_au_class("NSNumber"),
		ui2_au_sel("numberWithDouble:"), value);
}

// An exported NSString or CFString constant, such as MPMediaItemPropertyTitle.
static void* ui2_au_constant(const char* name) {
	void** value = (void**)dlsym(RTLD_DEFAULT, name);
	return value != NULL ? *value : NULL;
}

static char* ui2_au_copy(const char* text) {
	return strdup(text != NULL ? text : "");
}

static int ui2_au_ms(double seconds) {
	return seconds > 0 ? (int)(seconds * 1000.0 + 0.5) : 0;
}

static int ui2_au_load(void) {
	if (ui2_au_loaded != 0) return ui2_au_loaded == 1;
	void* av = dlopen("/System/Library/Frameworks/AVFoundation.framework/AVFoundation", RTLD_LAZY | RTLD_GLOBAL);
	dlopen("/System/Library/Frameworks/MediaPlayer.framework/MediaPlayer", RTLD_LAZY | RTLD_GLOBAL);
	dlopen("/System/Library/Frameworks/ImageIO.framework/ImageIO", RTLD_LAZY | RTLD_GLOBAL);
#if TARGET_OS_IPHONE
	dlopen("/System/Library/Frameworks/UIKit.framework/UIKit", RTLD_LAZY | RTLD_GLOBAL);
#else
	dlopen("/System/Library/Frameworks/AppKit.framework/AppKit", RTLD_LAZY | RTLD_GLOBAL);
#endif
	ui2_au_loaded = av != NULL && ui2_au_class("AVAudioPlayer") != NULL ? 1 : -1;
	return ui2_au_loaded == 1;
}

// --- Session ----------------------------------------------------------------

static int ui2_au_activate(void) {
#if TARGET_OS_IPHONE
	void* session = ui2_au_send(ui2_au_class("AVAudioSession"), "sharedInstance");
	void* category = ui2_au_constant("AVAudioSessionCategoryPlayback");
	if (session == NULL || category == NULL) return 0;
	if (!((signed char (*)(void*, SEL, void*, void*))objc_msgSend)(session, ui2_au_sel("setCategory:error:"),
		category, NULL)) return 0;
	return ((signed char (*)(void*, SEL, signed char, void*))objc_msgSend)(session,
		ui2_au_sel("setActive:error:"), 1, NULL) != 0;
#else
	return 1;
#endif
}

static void ui2_au_deactivate(void) {
#if TARGET_OS_IPHONE
	void* session = ui2_au_send(ui2_au_class("AVAudioSession"), "sharedInstance");
	// AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation lets other apps resume.
	((signed char (*)(void*, SEL, signed char, unsigned long, void*))objc_msgSend)(session,
		ui2_au_sel("setActive:withOptions:error:"), 0, 1UL, NULL);
#endif
}

// --- Now Playing ------------------------------------------------------------

// ^UIImage *(CGSize size) for MPMediaItemArtwork, on any thread.
static void* ui2_au_artwork_invoke(ui2_au_block* block, ui2_au_size size) {
	(void)block;
	(void)size;
	return ui2_au_artwork_image;
}

static void* ui2_au_artwork(void) {
	if (ui2_au_artwork_image == NULL) return NULL;
	if (ui2_au_artwork_block.isa == NULL) {
		void* isa = dlsym(RTLD_DEFAULT, "_NSConcreteGlobalBlock");
		if (isa == NULL) return NULL;
		ui2_au_artwork_descriptor.reserved = 0;
		ui2_au_artwork_descriptor.size = sizeof(ui2_au_block);
		ui2_au_artwork_descriptor.signature = "@24@?0{CGSize=dd}8";
		ui2_au_artwork_block.flags = UI2_AU_BLOCK_IS_GLOBAL | UI2_AU_BLOCK_HAS_SIGNATURE;
		ui2_au_artwork_block.invoke = (void*)ui2_au_artwork_invoke;
		ui2_au_artwork_block.descriptor = &ui2_au_artwork_descriptor;
		ui2_au_artwork_block.isa = isa;
	}
	void* cls = ui2_au_class("MPMediaItemArtwork");
	if (cls == NULL) return NULL;
	ui2_au_size size = ((ui2_au_size (*)(void*, SEL))objc_msgSend)(ui2_au_artwork_image, ui2_au_sel("size"));
	void* artwork = ((void* (*)(void*, SEL, ui2_au_size, void*))objc_msgSend)(ui2_au_send(cls, "alloc"),
		ui2_au_sel("initWithBoundsSize:requestHandler:"), size, (void*)&ui2_au_artwork_block);
	return ui2_au_send(artwork, "autorelease");
}

static void ui2_au_set_artwork(const char* path) {
	if (ui2_au_artwork_path != NULL && strcmp(ui2_au_artwork_path, path != NULL ? path : "") == 0) return;
	free(ui2_au_artwork_path);
	ui2_au_artwork_path = ui2_au_copy(path);
	ui2_au_release(ui2_au_artwork_image);
	ui2_au_artwork_image = NULL;
	if (ui2_au_artwork_path[0] == 0) return;
#if TARGET_OS_IPHONE
	void* image = ui2_au_send1(ui2_au_class("UIImage"), "imageWithContentsOfFile:", ui2_au_string(path));
	if (image != NULL) ui2_au_artwork_image = ui2_au_send(image, "retain");
#else
	ui2_au_artwork_image = ui2_au_send1(ui2_au_send(ui2_au_class("NSImage"), "alloc"), "initWithContentsOfFile:",
		ui2_au_string(path));
#endif
}

static void ui2_au_command(void* center, const char* name, const char* action, int enabled) {
	void* command = ui2_au_send(center, name);
	if (command == NULL) return;
	if (!ui2_au_commands_ready) {
		((void (*)(void*, SEL, void*, SEL))objc_msgSend)(command, ui2_au_sel("addTarget:action:"), ui2_au_target,
			ui2_au_sel(action));
	}
	ui2_au_set_bool(command, "setEnabled:", enabled);
}

static void ui2_au_commands(void) {
	void* center = ui2_au_send(ui2_au_class("MPRemoteCommandCenter"), "sharedCommandCenter");
	if (center == NULL || ui2_au_target == NULL) return;
	int on = ui2_au_player != NULL;
	ui2_au_command(center, "playCommand", "ui2Play:", on);
	ui2_au_command(center, "pauseCommand", "ui2Pause:", on);
	ui2_au_command(center, "togglePlayPauseCommand", "ui2Toggle:", on);
	ui2_au_command(center, "stopCommand", "ui2Stop:", on);
	ui2_au_command(center, "nextTrackCommand", "ui2Next:", on && ui2_au_has_next);
	ui2_au_command(center, "previousTrackCommand", "ui2Previous:", on && ui2_au_has_previous);
	ui2_au_command(center, "changePlaybackPositionCommand", "ui2Seek:", on);
	ui2_au_commands_ready = 1;
}

static void ui2_au_publish(void) {
	void* pool = objc_autoreleasePoolPush();
	void* center = ui2_au_send(ui2_au_class("MPNowPlayingInfoCenter"), "defaultCenter");
	if (center != NULL) {
		ui2_au_commands();
		int has_state = ui2_au_responds(center, "setPlaybackState:");
		if (ui2_au_player == NULL) {
			ui2_au_send1(center, "setNowPlayingInfo:", NULL);
			if (has_state) ui2_au_set_long(center, "setPlaybackState:", UI2_AU_STATE_STOPPED);
		} else {
			int playing = ui2_au_bool(ui2_au_player, "isPlaying");
			void* info = ui2_au_send(ui2_au_class("NSMutableDictionary"), "dictionary");
			void* key = ui2_au_constant("MPMediaItemPropertyTitle");
			if (key != NULL) ui2_au_send2(info, "setObject:forKey:", ui2_au_string(ui2_au_title), key);
			key = ui2_au_constant("MPMediaItemPropertyArtist");
			if (key != NULL && ui2_au_artist != NULL && ui2_au_artist[0] != 0) {
				ui2_au_send2(info, "setObject:forKey:", ui2_au_string(ui2_au_artist), key);
			}
			key = ui2_au_constant("MPMediaItemPropertyPlaybackDuration");
			if (key != NULL) {
				ui2_au_send2(info, "setObject:forKey:", ui2_au_number(ui2_au_double(ui2_au_player, "duration")), key);
			}
			key = ui2_au_constant("MPNowPlayingInfoPropertyElapsedPlaybackTime");
			if (key != NULL) {
				ui2_au_send2(info, "setObject:forKey:", ui2_au_number(ui2_au_double(ui2_au_player, "currentTime")),
					key);
			}
			key = ui2_au_constant("MPNowPlayingInfoPropertyPlaybackRate");
			if (key != NULL) ui2_au_send2(info, "setObject:forKey:", ui2_au_number(playing ? 1.0 : 0.0), key);
			key = ui2_au_constant("MPMediaItemPropertyArtwork");
			void* artwork = ui2_au_artwork();
			if (key != NULL && artwork != NULL) ui2_au_send2(info, "setObject:forKey:", artwork, key);
			ui2_au_send1(center, "setNowPlayingInfo:", info);
			if (has_state) {
				ui2_au_set_long(center, "setPlaybackState:", playing ? UI2_AU_STATE_PLAYING : UI2_AU_STATE_PAUSED);
			}
		}
	}
	objc_autoreleasePoolPop(pool);
}

// --- Playback ---------------------------------------------------------------

static void ui2_audio_stop(void) {
	if (ui2_au_player == NULL) return;
	ui2_au_send(ui2_au_player, "stop");
	ui2_au_release(ui2_au_player);
	ui2_au_player = NULL;
	ui2_au_publish();
	ui2_au_deactivate();
}

static int ui2_audio_position(void) {
	return ui2_au_ms(ui2_au_double(ui2_au_player, "currentTime"));
}

static int ui2_audio_duration(void) {
	return ui2_au_ms(ui2_au_double(ui2_au_player, "duration"));
}

static int ui2_audio_state(void) {
	if (ui2_au_player == NULL) return 0;
	return ui2_au_bool(ui2_au_player, "isPlaying") ? 2 : 1;
}

static void ui2_audio_pause(void) {
	if (ui2_au_player == NULL) return;
	ui2_au_send(ui2_au_player, "pause");
	ui2_au_publish();
	ui2_au_deactivate();
}

static int ui2_audio_resume(void) {
	if (ui2_au_player == NULL || !ui2_au_activate() || !ui2_au_bool(ui2_au_player, "play")) return 0;
	ui2_au_publish();
	return 1;
}

static void ui2_audio_seek(int position) {
	if (ui2_au_player == NULL) return;
	ui2_au_set_double(ui2_au_player, "setCurrentTime:", position / 1000.0);
	ui2_au_publish();
}

// The player stopped by itself: V may load the next track or restart this
// one; otherwise playback ends.
static void ui2_au_ended(void* player, int kind) {
	if (player != ui2_au_player) return;
	ui2_au_send(player, "retain");
	int position = ui2_au_ms(ui2_au_double(player, "duration"));
	ui2_audio_native_event(kind, position);
	if (player == ui2_au_player && (kind == UI2_AU_FAILED || !ui2_au_bool(player, "isPlaying"))) ui2_audio_stop();
	ui2_au_release(player);
}

typedef struct ui2_au_pending {
	void* player;
	int kind;
} ui2_au_pending;

static void ui2_au_ended_main(void* context) {
	ui2_au_pending* pending = (ui2_au_pending*)context;
	ui2_au_ended(pending->player, pending->kind);
	ui2_au_release(pending->player);
	free(pending);
}

static void ui2_au_ended_anywhere(void* player, int kind) {
	if (pthread_main_np()) {
		ui2_au_ended(player, kind);
		return;
	}
	ui2_au_pending* pending = (ui2_au_pending*)malloc(sizeof(ui2_au_pending));
	if (pending == NULL) return;
	pending->player = ui2_au_send(player, "retain");
	pending->kind = kind;
	dispatch_async_f(dispatch_get_main_queue(), pending, ui2_au_ended_main);
}

// -audioPlayerDidFinishPlaying:successfully:
static void ui2_au_did_finish(void* self, SEL cmd, void* player, signed char ok) {
	(void)self;
	(void)cmd;
	ui2_au_ended_anywhere(player, ok ? UI2_AU_FINISHED : UI2_AU_FAILED);
}

// -audioPlayerDecodeErrorDidOccur:error:
static void ui2_au_decode_error(void* self, SEL cmd, void* player, void* error) {
	(void)self;
	(void)cmd;
	(void)error;
	ui2_au_ended_anywhere(player, UI2_AU_FAILED);
}

// The remote commands' actions, on the main thread.
static long ui2_au_on_play(void* self, SEL cmd, void* event) {
	(void)self;
	(void)cmd;
	(void)event;
	if (ui2_au_player == NULL) return UI2_AU_NO_ITEM;
	if (!ui2_au_bool(ui2_au_player, "isPlaying")) {
		if (!ui2_audio_resume()) return UI2_AU_COMMAND_FAILED;
		ui2_audio_native_event(UI2_AU_RESUMED, ui2_audio_position());
	}
	return UI2_AU_HANDLED;
}

static long ui2_au_on_pause(void* self, SEL cmd, void* event) {
	(void)self;
	(void)cmd;
	(void)event;
	if (ui2_au_player == NULL) return UI2_AU_NO_ITEM;
	if (ui2_au_bool(ui2_au_player, "isPlaying")) {
		ui2_audio_pause();
		ui2_audio_native_event(UI2_AU_PAUSED, ui2_audio_position());
	}
	return UI2_AU_HANDLED;
}

static long ui2_au_on_toggle(void* self, SEL cmd, void* event) {
	if (ui2_au_player != NULL && ui2_au_bool(ui2_au_player, "isPlaying")) return ui2_au_on_pause(self, cmd, event);
	return ui2_au_on_play(self, cmd, event);
}

static long ui2_au_on_stop(void* self, SEL cmd, void* event) {
	(void)self;
	(void)cmd;
	(void)event;
	if (ui2_au_player == NULL) return UI2_AU_NO_ITEM;
	int position = ui2_audio_position();
	ui2_audio_stop();
	ui2_audio_native_event(UI2_AU_STOPPED, position);
	return UI2_AU_HANDLED;
}

static long ui2_au_on_next(void* self, SEL cmd, void* event) {
	(void)self;
	(void)cmd;
	(void)event;
	if (ui2_au_player == NULL) return UI2_AU_NO_ITEM;
	ui2_audio_native_event(UI2_AU_NEXT, ui2_audio_position());
	return UI2_AU_HANDLED;
}

static long ui2_au_on_previous(void* self, SEL cmd, void* event) {
	(void)self;
	(void)cmd;
	(void)event;
	if (ui2_au_player == NULL) return UI2_AU_NO_ITEM;
	ui2_audio_native_event(UI2_AU_PREVIOUS, ui2_audio_position());
	return UI2_AU_HANDLED;
}

static long ui2_au_on_seek(void* self, SEL cmd, void* event) {
	(void)self;
	(void)cmd;
	if (ui2_au_player == NULL) return UI2_AU_NO_ITEM;
	int position = ui2_au_ms(ui2_au_double(event, "positionTime"));
	ui2_audio_seek(position);
	ui2_audio_native_event(UI2_AU_SEEKED, position);
	return UI2_AU_HANDLED;
}

static void* ui2_au_make_object(const char* name, void (*add)(Class cls)) {
	Class cls = objc_getClass(name);
	if (cls == Nil) {
		cls = objc_allocateClassPair(objc_getClass("NSObject"), name, 0);
		if (cls == Nil) return NULL;
		add(cls);
		objc_registerClassPair(cls);
	}
	return ui2_au_send(ui2_au_send((UI2_AU_BRIDGE void*)cls, "alloc"), "init");
}

static void ui2_au_add_delegate(Class cls) {
	class_addMethod(cls, ui2_au_sel("audioPlayerDidFinishPlaying:successfully:"), (IMP)ui2_au_did_finish, "v@:@c");
	class_addMethod(cls, ui2_au_sel("audioPlayerDecodeErrorDidOccur:error:"), (IMP)ui2_au_decode_error, "v@:@@");
}

static void ui2_au_add_commands(Class cls) {
	class_addMethod(cls, ui2_au_sel("ui2Play:"), (IMP)ui2_au_on_play, "q@:@");
	class_addMethod(cls, ui2_au_sel("ui2Pause:"), (IMP)ui2_au_on_pause, "q@:@");
	class_addMethod(cls, ui2_au_sel("ui2Toggle:"), (IMP)ui2_au_on_toggle, "q@:@");
	class_addMethod(cls, ui2_au_sel("ui2Stop:"), (IMP)ui2_au_on_stop, "q@:@");
	class_addMethod(cls, ui2_au_sel("ui2Next:"), (IMP)ui2_au_on_next, "q@:@");
	class_addMethod(cls, ui2_au_sel("ui2Previous:"), (IMP)ui2_au_on_previous, "q@:@");
	class_addMethod(cls, ui2_au_sel("ui2Seek:"), (IMP)ui2_au_on_seek, "q@:@");
}

static int ui2_audio_available(void) {
	return ui2_au_load();
}

static int ui2_audio_play(const char* path) {
	if (!ui2_au_load()) return 0;
	void* pool = objc_autoreleasePoolPush();
	if (ui2_au_delegate == NULL) ui2_au_delegate = ui2_au_make_object("UI2AudioDelegate", ui2_au_add_delegate);
	if (ui2_au_target == NULL) ui2_au_target = ui2_au_make_object("UI2AudioCommands", ui2_au_add_commands);
	if (ui2_au_player != NULL) {
		ui2_au_send(ui2_au_player, "stop");
		ui2_au_release(ui2_au_player);
		ui2_au_player = NULL;
	}
	void* player = ui2_au_send2(ui2_au_send(ui2_au_class("AVAudioPlayer"), "alloc"), "initWithContentsOfURL:error:",
		ui2_au_file_url(path), NULL);
	int started = 0;
	if (player != NULL) {
		ui2_au_send1(player, "setDelegate:", ui2_au_delegate);
		started = ui2_au_activate() && ui2_au_bool(player, "play");
		if (started) {
			ui2_au_player = player;
		} else {
			ui2_au_release(player);
		}
	}
	ui2_au_publish();
	if (!started) ui2_au_deactivate();
	objc_autoreleasePoolPop(pool);
	return started;
}

static void ui2_audio_now_playing(const char* title, const char* artist, const char* artwork, int has_next,
	int has_previous) {
	if (!ui2_au_load()) return;
	void* pool = objc_autoreleasePoolPush();
	free(ui2_au_title);
	free(ui2_au_artist);
	ui2_au_title = ui2_au_copy(title);
	ui2_au_artist = ui2_au_copy(artist);
	ui2_au_has_next = has_next;
	ui2_au_has_previous = has_previous;
	ui2_au_set_artwork(artwork);
	ui2_au_publish();
	objc_autoreleasePoolPop(pool);
}

// --- Metadata ---------------------------------------------------------------

static void ui2_au_field(char* text) {
	for (char* c = text; *c != 0; c++) {
		if (*c == '\t' || *c == '\n' || *c == '\r') *c = ' ';
	}
}

// Writes a JPEG of the picture in data, no larger than size on its longer
// side, to path.
static int ui2_au_save_artwork(void* data, const char* path, int size) {
	typedef void* (*source_fn)(void*, void*);
	typedef void* (*thumbnail_fn)(void*, size_t, void*);
	typedef void* (*destination_fn)(void*, void*, size_t, void*);
	typedef void (*add_fn)(void*, void*, void*);
	typedef signed char (*finalize_fn)(void*);
	typedef void (*release_fn)(void*);
	source_fn create_source = (source_fn)dlsym(RTLD_DEFAULT, "CGImageSourceCreateWithData");
	thumbnail_fn thumbnail = (thumbnail_fn)dlsym(RTLD_DEFAULT, "CGImageSourceCreateThumbnailAtIndex");
	destination_fn create_destination = (destination_fn)dlsym(RTLD_DEFAULT, "CGImageDestinationCreateWithURL");
	add_fn add = (add_fn)dlsym(RTLD_DEFAULT, "CGImageDestinationAddImage");
	finalize_fn finalize = (finalize_fn)dlsym(RTLD_DEFAULT, "CGImageDestinationFinalize");
	release_fn release = (release_fn)dlsym(RTLD_DEFAULT, "CFRelease");
	void* always = ui2_au_constant("kCGImageSourceCreateThumbnailFromImageAlways");
	void* transform = ui2_au_constant("kCGImageSourceCreateThumbnailWithTransform");
	void* max_size = ui2_au_constant("kCGImageSourceThumbnailMaxPixelSize");
	void* quality = ui2_au_constant("kCGImageDestinationLossyCompressionQuality");
	if (create_source == NULL || thumbnail == NULL || create_destination == NULL || add == NULL || finalize == NULL
		|| release == NULL || always == NULL || transform == NULL || max_size == NULL) return 0;
	void* source = create_source(data, NULL);
	if (source == NULL) return 0;
	void* options = ui2_au_send(ui2_au_class("NSMutableDictionary"), "dictionary");
	void* yes = ui2_au_send1(ui2_au_class("NSNumber"), "numberWithBool:", (void*)1);
	ui2_au_send2(options, "setObject:forKey:", yes, always);
	ui2_au_send2(options, "setObject:forKey:", yes, transform);
	ui2_au_send2(options, "setObject:forKey:", ui2_au_number(size > 0 ? size : 512), max_size);
	void* image = thumbnail(source, 0, options);
	release(source);
	if (image == NULL) return 0;
	int saved = 0;
	void* destination = create_destination(ui2_au_file_url(path), ui2_au_string("public.jpeg"), 1, NULL);
	if (destination != NULL) {
		void* properties = NULL;
		if (quality != NULL) {
			properties = ui2_au_send(ui2_au_class("NSMutableDictionary"), "dictionary");
			ui2_au_send2(properties, "setObject:forKey:", ui2_au_number(0.8), quality);
		}
		add(destination, image, properties);
		saved = finalize(destination) != 0;
		release(destination);
	}
	release(image);
	if (!saved) remove(path);
	return saved;
}

// Returns a malloc'd `duration\thas_artwork\ttitle\tartist`, or NULL when the
// file is not playable audio.
static char* ui2_audio_metadata(const char* path, const char* artwork_path, int size) {
	if (!ui2_au_load()) return NULL;
	void* pool = objc_autoreleasePoolPush();
	void* url = ui2_au_file_url(path);
	void* reader = ui2_au_send2(ui2_au_send(ui2_au_class("AVAudioPlayer"), "alloc"), "initWithContentsOfURL:error:",
		url, NULL);
	int duration = ui2_au_ms(ui2_au_double(reader, "duration"));
	ui2_au_release(reader);
	char* result = NULL;
	if (duration > 0) {
		char* title = ui2_au_copy("");
		char* artist = ui2_au_copy("");
		int has_artwork = 0;
		void* title_key = ui2_au_constant("AVMetadataCommonKeyTitle");
		void* artist_key = ui2_au_constant("AVMetadataCommonKeyArtist");
		void* artwork_key = ui2_au_constant("AVMetadataCommonKeyArtwork");
		void* asset = ui2_au_send2(ui2_au_class("AVURLAsset"), "URLAssetWithURL:options:", url, NULL);
		void* items = ui2_au_send(asset, "commonMetadata");
		unsigned long count = items != NULL ? ((unsigned long (*)(void*, SEL))objc_msgSend)(items, ui2_au_sel("count")) : 0;
		for (unsigned long i = 0; i < count; i++) {
			void* item = ((void* (*)(void*, SEL, unsigned long))objc_msgSend)(items, ui2_au_sel("objectAtIndex:"), i);
			void* key = ui2_au_send(item, "commonKey");
			if (key == NULL) continue;
			if (title_key != NULL && ui2_au_bool1(key, "isEqualToString:", title_key)) {
				const char* text = (const char*)ui2_au_send(ui2_au_send(item, "stringValue"), "UTF8String");
				if (text != NULL) {
					free(title);
					title = ui2_au_copy(text);
				}
			} else if (artist_key != NULL && ui2_au_bool1(key, "isEqualToString:", artist_key)) {
				const char* text = (const char*)ui2_au_send(ui2_au_send(item, "stringValue"), "UTF8String");
				if (text != NULL) {
					free(artist);
					artist = ui2_au_copy(text);
				}
			} else if (!has_artwork && artwork_key != NULL && artwork_path != NULL && artwork_path[0] != 0
				&& ui2_au_bool1(key, "isEqualToString:", artwork_key)) {
				void* data = ui2_au_send(item, "dataValue");
				if (data != NULL) has_artwork = ui2_au_save_artwork(data, artwork_path, size);
			}
		}
		ui2_au_field(title);
		ui2_au_field(artist);
		size_t length = strlen(title) + strlen(artist) + 32;
		result = (char*)malloc(length);
		if (result != NULL) snprintf(result, length, "%d\t%d\t%s\t%s", duration, has_artwork, title, artist);
		free(title);
		free(artist);
	}
	objc_autoreleasePoolPop(pool);
	return result;
}

#endif
