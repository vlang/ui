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
