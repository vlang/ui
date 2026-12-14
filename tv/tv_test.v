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
