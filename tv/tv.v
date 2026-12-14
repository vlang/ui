module tv

import math
import ui

// overscan_ratio is the margin Android TV recommends keeping clear on each
// side of a screen: 5% of the viewport.
pub const overscan_ratio = 0.05

// min_focus_size is the smallest focusable target a 10-foot UI should offer,
// in logical units (48dp on a TV).
pub const min_focus_size = 48.0

// TvIntent is what a remote-control button means to a TV application.
pub enum TvIntent {
	up
	down
	left
	right
	activate
	back
	menu
	play_pause
	stop
	next
	previous
	rewind
	fast_forward
}

// intent_from_key maps a portable key event to a TV intent. A D-pad and a
// keyboard share the arrow codes; OK is Enter, Space or keypad Enter, Back
// arrives as Escape or Backspace, and Menu as the Menu key.
pub fn intent_from_key(event ui.KeyEvent) ?TvIntent {
	match event.code {
		.up { return .up }
		.down { return .down }
		.left { return .left }
		.right { return .right }
		.enter, .kp_enter, .space { return .activate }
		.escape, .backspace { return .back }
		.menu { return .menu }
		.media_play_pause { return .play_pause }
		.media_stop { return .stop }
		.media_next { return .next }
		.media_previous { return .previous }
		.media_rewind { return .rewind }
		.media_fast_forward { return .fast_forward }
		else { return none }
	}
}

// TvPlatform names a TV runtime an ui application can be deployed to.
pub enum TvPlatform {
	android_tv // Android TV and Google TV
	fire_tv    // Amazon Fire TV, Android based
	webos      // LG webOS web applications
	tizen      // Samsung Tizen web applications
	hbbtv      // HbbTV and other browser-based TV platforms
	roku       // Roku, written in BrightScript
	apple_tv   // Apple tvOS
	linux_box  // Linux set-top boxes and desktop-composited TV shells
}

// PlatformSupport says how an application runs on a TV platform.
pub struct PlatformSupport {
pub:
	runs_v      bool // V code executes on the device
	web_runtime bool // the application is an HTML/JS web application
	media_keys  bool // the remote has dedicated transport keys
}

// support returns what platform offers an application. A platform with
// runs_v == false needs a different runtime for the application shell, even
// when the rest of the application is written in V.
pub fn support(platform TvPlatform) PlatformSupport {
	return match platform {
		.android_tv, .fire_tv { PlatformSupport{ runs_v: true, media_keys: true } }
		.linux_box { PlatformSupport{ runs_v: true, media_keys: true } }
		.webos, .tizen, .hbbtv { PlatformSupport{ web_runtime: true } }
		.roku, .apple_tv { PlatformSupport{ media_keys: true } }
	}
}

// intent_from_web_key maps an HTML `KeyboardEvent.key` value from webOS,
// Tizen, HbbTV or another browser-based TV runtime to a TV intent.
pub fn intent_from_web_key(key string) ?TvIntent {
	match key.to_lower() {
		'arrowup', 'up' { return .up }
		'arrowdown', 'down' { return .down }
		'arrowleft', 'left' { return .left }
		'arrowright', 'right' { return .right }
		'enter', ' ', 'spacebar' { return .activate }
		'escape', 'backspace', 'goback' { return .back }
		'mediaplaypause', 'play', 'pause' { return .play_pause }
		'mediastop' { return .stop }
		'mediatracknext' { return .next }
		'mediatrackprevious' { return .previous }
		'mediarewind' { return .rewind }
		'mediafastforward' { return .fast_forward }
		else { return none }
	}
}

// intent_from_roku_key maps a BrightScript `onKeyEvent` key from a Roku
// application to a TV intent.
pub fn intent_from_roku_key(key string) ?TvIntent {
	match key.to_lower() {
		'up' { return .up }
		'down' { return .down }
		'left' { return .left }
		'right' { return .right }
		'ok', 'select' { return .activate }
		'back' { return .back }
		'play', 'pause' { return .play_pause }
		'stop' { return .stop }
		'next' { return .next }
		'prev' { return .previous }
		'rew' { return .rewind }
		'ff' { return .fast_forward }
		else { return none }
	}
}

// overscan_padding returns the padding a 10-foot layout keeps clear inside
// frame, after Android TV's 5% overscan guidance. Each side is at least
// minimum; a negative or non-finite minimum behaves as zero.
pub fn overscan_padding(frame ui.Rect, minimum f64) ui.LayoutPadding {
	min := if math.is_finite(minimum) && minimum > 0 { minimum } else { 0.0 }
	horizontal := math.max(frame.width * overscan_ratio, min)
	vertical := math.max(frame.height * overscan_ratio, min)
	return ui.LayoutPadding{
		left:   horizontal
		top:    vertical
		right:  horizontal
		bottom: vertical
	}
}

// TvTypeScale is the minimum text size for a 10-foot interface, in points.
pub struct TvTypeScale {
pub:
	body     int
	title    int
	headline int
}

// type_scale returns a type scale for the viewing distance of a TV. The sizes
// are scaled from the 1080p reference (24/32/44) and clamped so a small or huge
// viewport still gets readable text.
pub fn type_scale(viewport_height f64) TvTypeScale {
	height := if math.is_finite(viewport_height) && viewport_height > 0 {
		viewport_height
	} else {
		1080.0
	}
	scale := math.max(0.75, math.min(height / 1080.0, 2.0))
	return TvTypeScale{
		body:     int(math.round(24.0 * scale))
		title:    int(math.round(32.0 * scale))
		headline: int(math.round(44.0 * scale))
	}
}

// focus_target grows frame around its centre until it is at least minimum wide
// and tall, so a small label or icon still offers a comfortable remote-control
// target. A non-positive or non-finite minimum uses min_focus_size.
pub fn focus_target(frame ui.Rect, minimum f64) ui.Rect {
	min := if math.is_finite(minimum) && minimum > 0 { minimum } else { min_focus_size }
	width := math.max(frame.width, min)
	height := math.max(frame.height, min)
	return ui.rect(frame.x - (width - frame.width) / 2, frame.y - (height - frame.height) / 2,
		width, height)
}

// focus_ring draws the highlight that tells a viewer which control a remote
// will activate. Place it immediately before the focused element in the same
// parent: it paints a ring around frame and passes no pointer input.
pub fn focus_ring(frame ui.Rect, color u32, radius f64, thickness f64) ui.Element {
	border := if math.is_finite(thickness) && thickness > 0 { thickness } else { 2.0 }
	ring := ui.rect(frame.x - border * 2, frame.y - border * 2, frame.width + border * 4,
		frame.height + border * 4)
	return ui.view('', ring, ui.BoxStyle{
		transparent:   true
		radius:        radius + border * 2
		border_color:  color
		border_left:   border
		border_top:    border
		border_right:  border
		border_bottom: border
	}, [])
}
