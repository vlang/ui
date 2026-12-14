module tv

import math
import ui

fn key_event(code ui.KeyCode) ui.KeyEvent {
	return ui.KeyEvent{ code: code }
}

fn intent(code ui.KeyCode) TvIntent {
	return intent_from_key(key_event(code)) or { panic('no TV intent for ${code}') }
}

fn test_intent_from_key() {
	assert intent(.up) == .up
	assert intent(.down) == .down
	assert intent(.left) == .left
	assert intent(.right) == .right
	assert intent(.enter) == .activate
	assert intent(.kp_enter) == .activate
	assert intent(.space) == .activate
	assert intent(.escape) == .back
	assert intent(.backspace) == .back
	assert intent(.menu) == .menu
	assert intent(.media_play_pause) == .play_pause
	assert intent(.media_stop) == .stop
	assert intent(.media_next) == .next
	assert intent(.media_previous) == .previous
	assert intent(.media_rewind) == .rewind
	assert intent(.media_fast_forward) == .fast_forward
	if _ := intent_from_key(key_event(.a)) {
		assert false
	}
}

fn test_overscan_padding() {
	pad := overscan_padding(ui.rect(0, 0, 1920, 1080), 0)
	assert math.abs(pad.left - 96) < 1e-9
	assert math.abs(pad.top - 54) < 1e-9
	assert pad.right == pad.left
	assert pad.bottom == pad.top
	minimum := overscan_padding(ui.rect(0, 0, 1920, 1080), 100)
	assert minimum.left == 100
	assert minimum.top == 100
	tiny := overscan_padding(ui.rect(0, 0, 320, 240), -5)
	assert math.abs(tiny.left - 16) < 1e-9
	assert math.abs(tiny.top - 12) < 1e-9
}

fn test_type_scale() {
	reference := type_scale(1080)
	assert reference.body == 24
	assert reference.title == 32
	assert reference.headline == 44
	small := type_scale(480)
	assert small.body == 18
	assert small.title == 24
	assert small.headline == 33
	large := type_scale(4320)
	assert large.body == 48
	assert large.title == 64
	assert large.headline == 88
	assert type_scale(-1) == reference
}

fn test_focus_target() {
	grown := focus_target(ui.rect(100, 100, 20, 10), 48)
	assert grown == ui.rect(86, 81, 48, 48)
	kept := focus_target(ui.rect(10, 20, 80, 60), 48)
	assert kept == ui.rect(10, 20, 80, 60)
	defaulted := focus_target(ui.rect(0, 0, 10, 10), 0)
	assert defaulted.width == min_focus_size
	assert defaulted.height == min_focus_size
}

fn test_platform_support() {
	assert support(.android_tv).runs_v
	assert support(.fire_tv).runs_v
	assert support(.linux_box).runs_v
	assert support(.webos).web_runtime
	assert support(.tizen).web_runtime
	assert support(.hbbtv).web_runtime
	assert support(.roku).runs_v == false
	assert support(.apple_tv).media_keys
}

fn test_intent_from_web_key() {
	assert (intent_from_web_key('ArrowUp') or { panic('') }) == .up
	assert (intent_from_web_key('ArrowDown') or { panic('') }) == .down
	assert (intent_from_web_key('ArrowLeft') or { panic('') }) == .left
	assert (intent_from_web_key('ArrowRight') or { panic('') }) == .right
	assert (intent_from_web_key('Enter') or { panic('') }) == .activate
	assert (intent_from_web_key(' ') or { panic('') }) == .activate
	assert (intent_from_web_key('Escape') or { panic('') }) == .back
	assert (intent_from_web_key('MediaPlayPause') or { panic('') }) == .play_pause
	assert (intent_from_web_key('MediaTrackNext') or { panic('') }) == .next
	assert (intent_from_web_key('MediaTrackPrevious') or { panic('') }) == .previous
	if _ := intent_from_web_key('Unidentified') {
		assert false
	}
}

fn test_intent_from_roku_key() {
	assert (intent_from_roku_key('Up') or { panic('') }) == .up
	assert (intent_from_roku_key('Down') or { panic('') }) == .down
	assert (intent_from_roku_key('Left') or { panic('') }) == .left
	assert (intent_from_roku_key('Right') or { panic('') }) == .right
	assert (intent_from_roku_key('OK') or { panic('') }) == .activate
	assert (intent_from_roku_key('Back') or { panic('') }) == .back
	assert (intent_from_roku_key('play') or { panic('') }) == .play_pause
	assert (intent_from_roku_key('rew') or { panic('') }) == .rewind
	assert (intent_from_roku_key('ff') or { panic('') }) == .fast_forward
	if _ := intent_from_roku_key('home') {
		assert false
	}
}

fn test_focus_ring() {
	ring := focus_ring(ui.rect(100, 100, 200, 50), 0x2563eb, 8, 2)
	assert ring.frame == ui.rect(96, 96, 208, 58)
	assert ring.box.transparent
	assert ring.box.border_color == 0x2563eb
	assert ring.box.border_left == 2
	assert ring.box.border_top == 2
	assert ring.box.border_right == 2
	assert ring.box.border_bottom == 2
	assert ring.box.radius == 12
	fallback := focus_ring(ui.rect(0, 0, 10, 10), 0, 0, 0)
	assert fallback.frame == ui.rect(-4, -4, 18, 18)
	assert fallback.box.border_left == 2
}
