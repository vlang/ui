module ui2

import ios
import macos

fn C.vui_app_did_finish_launching(self voidptr, cmd voidptr, application voidptr, launch_options voidptr) bool

fn C.vui_app_scene_configuration(self voidptr, cmd voidptr, application voidptr, session voidptr, options voidptr) voidptr

fn C.vui_scene_will_connect(self voidptr, cmd voidptr, scene voidptr, session voidptr, options voidptr)

fn C.vui_scene_window(self voidptr, cmd voidptr) voidptr

fn C.vui_button_tap(self voidptr, cmd voidptr, sender voidptr)

fn C.vui_view_tap(self voidptr, cmd voidptr, sender voidptr)

fn C.vui_view_tap_should_receive(self voidptr, cmd voidptr, sender voidptr, touch voidptr) bool

fn C.vui_button_behavior_accessibility_activate(self voidptr, cmd voidptr) bool

fn C.vui_text_field_changed(self voidptr, cmd voidptr, sender voidptr)

fn C.vui_text_field_submitted(self voidptr, cmd voidptr, sender voidptr)

fn C.vui_text_view_changed(self voidptr, cmd voidptr, sender voidptr)

fn C.vui_button_long_press(self voidptr, cmd voidptr, sender voidptr)

fn C.vui_swipe_left(self voidptr, cmd voidptr, sender voidptr)

fn C.vui_swipe_should_begin(self voidptr, cmd voidptr, sender voidptr) bool

fn C.vui_swipe_should_recognize_simultaneously(self voidptr, cmd voidptr, sender voidptr, other voidptr) bool

fn C.vui_dropdown_selected(self voidptr, cmd voidptr, sender voidptr)

fn C.vui_scanner_present(self voidptr, cmd voidptr, root voidptr)

const swipe_delete_threshold = f64(72)
const swipe_max_translation = f64(140)
const gesture_state_began = 1
const gesture_state_changed = 2
const gesture_state_ended = 3
const gesture_state_cancelled = 4
const gesture_state_failed = 5

type View = voidptr

struct ObjcPoint {
mut:
	x f64
	y f64
}

fn C.objc_msgSend()

fn C.vui_request_refresh(self voidptr, cmd voidptr, sender voidptr)

type ObjcPointMsg1 = fn (voidptr, voidptr, voidptr) ObjcPoint

type ObjcPointMsg0 = fn (voidptr, voidptr) ObjcPoint

type ObjcVoidPointBoolMsg = fn (voidptr, voidptr, ObjcPoint, bool)

type ObjcVoidBoolIdMsg = fn (voidptr, voidptr, bool, voidptr)

__global g_build_screen = BuildFn(unsafe { nil })
__global g_event_handler = EventFn(unsafe { nil })
__global g_window = View(unsafe { nil })
__global g_root_vc = View(unsafe { nil })
__global g_root_view = View(unsafe { nil })
// A refresh asked for while one renders waits for it, as on AppKit.
__global g_ios_rendering = false
__global g_ios_refresh_pending = false
__global g_button_handler = View(unsafe { nil })
__global g_long_press_handler = View(unsafe { nil })
__global g_swipe_handler = View(unsafe { nil })
__global g_views = map[string]View{}
__global g_view_kinds = map[string]Kind{}
// What a label's text was last laid out against, kept for the labels that can be
// written to by id so setting their text can place it the way the layout would have.
__global g_label_places = map[string]LabelPlacement{}
__global g_nodes = map[string]View{}
__global g_node_kinds = map[string]Kind{}
__global g_node_gestures = map[string]string{}
__global g_node_label_boxed = map[string]bool{}
__global g_node_declared_text = map[string]string{}
__global g_action_ids = map[u64]string{}
__global g_button_behavior_views = map[u64]bool{}
__global g_text_change_ids = map[u64]string{}
__global g_text_submit_ids = map[u64]string{}
__global g_text_area_ids = map[u64]string{}
__global g_slider_specs = map[u64]SliderSpec{}
__global g_toggle_controls = map[u64]bool{}
__global g_toggle_groups = map[u64]string{}
__global g_toggle_allow_no_selection = map[u64]bool{}
__global g_toggle_ids = map[u64]string{}
__global g_toggle_views = map[u64]View{}
__global g_scroll_ids = map[string]bool{}
__global g_scroll_offsets = map[string]f64{}
__global g_scroll_offsets_x = map[string]f64{}
__global g_view_translation_x = map[voidptr]f64{}
// Offsets asked for with scroll_to_offset, applied once the element's content
// size is known on its next render.
__global g_scroll_pending = map[string]f64{}

// ── Public API ─────────────────────────────────────────────────────

// bounds is the app's own area: the root view's bounds, which follow iPad
// Split View and Slide Over, falling back to the screen before the window
// exists (launch sizes the window from it).
pub fn bounds() Rect {
	if g_root_view != unsafe { nil } {
		view := macos.msg_rect(g_root_view, 'bounds')
		if view.width > 0 && view.height > 0 {
			return Rect{
				x:      view.x
				y:      view.y
				width:  view.width
				height: view.height
			}
		}
	}
	b := macos.msg_rect(macos.msg_id(macos.get_class('UIScreen'), 'mainScreen'), 'bounds')
	return Rect{
		x:      b.x
		y:      b.y
		width:  b.width
		height: b.height
	}
}

pub fn run(build_screen BuildFn, event_handler EventFn) {
	g_build_screen = build_screen
	g_event_handler = event_handler
	configure_animation_driver(request_refresh, true)
	configure_text_measurer(ios_measure_text_width)
	ensure_runtime_classes()
	pool := macos.autorelease_pool_new()
	defer {
		macos.release(pool)
	}
	code := ios.application_main(g_main_argc, &&char(g_main_argv), 'VuiAppDelegate')
	if code != 0 {
		exit(code)
	}
}

pub fn refresh() {
	if g_root_view == unsafe { nil } || voidptr(g_build_screen) == unsafe { nil } {
		return
	}
	if g_ios_rendering {
		g_ios_refresh_pending = true
		return
	}
	g_ios_rendering = true
	root := stylesheet_apply_frame(stylesheet_frame_build(g_build_screen), stylesheet_uikit_env())
	render_root(root)
	g_ios_rendering = false
	if g_ios_refresh_pending {
		g_ios_refresh_pending = false
		request_refresh()
	}
}

// request_refresh schedules a declarative rebuild on UIKit's main thread.
// Animation drivers and background work use this instead of touching views.
pub fn request_refresh() {
	if g_button_handler == unsafe { nil } {
		return
	}
	darwin_msg_void_sel_id_bool(g_button_handler, 'performSelectorOnMainThread:withObject:waitUntilDone:', macos.sel('vuiRefresh:'), objc_nil(), false)
}

// refresh_on_demand reports whether the window redraws only when asked. The
// UIKit backend rebuilds on its own run loop and has no on_demand mode yet.
pub fn refresh_on_demand() bool {
	return false
}

pub fn text(id string) string {
	view := g_views[id] or { return '' }
	kind := g_view_kinds[id] or { Kind.view }
	ns_text := if kind == .dropdown {
		macos.msg_id(view, 'currentTitle')
	} else if kind == .label {
		macos.msg_id(label_text_view(view), 'text')
	} else {
		macos.msg_id(view, 'text')
	}
	return macos.utf8_string(ns_text)
}

pub fn set_text(id string, t string) {
	if id in g_views {
		view := g_views[id] or { return }
		kind := g_view_kinds[id] or { Kind.view }
		if kind == .dropdown {
			macos.msg_void2(view, 'setTitle:forState:', macos.nsstring(t), macos.Id(usize(0)))
		} else if kind == .label {
			lbl := label_text_view(view)
			macos.msg_void1(lbl, 'setText:', macos.nsstring(t))
			if place := g_label_places[id] {
				place_label_text(lbl, place.frame, place.lines, place.valign, place.boxed)
			}
		} else {
			macos.msg_void1(view, 'setText:', macos.nsstring(t))
		}
	}
}

pub fn slider_value(id string) f64 {
	view := g_views[id] or { return 0 }
	if (g_view_kinds[id] or { Kind.view }) != .slider {
		return 0
	}
	spec := g_slider_specs[u64(view)] or { return 0 }
	return native_snap_slider_value(view, spec)
}

pub fn set_slider_value(id string, value f64) {
	view := g_views[id] or { return }
	if (g_view_kinds[id] or { Kind.view }) != .slider {
		return
	}
	spec := g_slider_specs[u64(view)] or { return }
	slider_set_number(view, 'value', slider_clamped_value(value, spec.min, spec.max))
}

pub fn switch_active(id string) bool {
	view := g_views[id] or { return false }
	if (g_view_kinds[id] or { Kind.view }) != .switch_control {
		return false
	}
	return macos.msg_bool(view, 'isOn')
}

pub fn set_switch_active(id string, active bool) {
	view := g_views[id] or { return }
	if (g_view_kinds[id] or { Kind.view }) != .switch_control {
		return
	}
	macos.msg_void_bool(view, 'setOn:', active)
}

pub fn toggle_button_pressed(id string) bool {
	view := g_views[id] or { return false }
	if (g_view_kinds[id] or { Kind.view }) != .toggle_button {
		return false
	}
	return macos.msg_bool(view, 'isSelected')
}

pub fn set_toggle_button_pressed(id string, pressed bool) {
	view := g_views[id] or { return }
	if (g_view_kinds[id] or { Kind.view }) != .toggle_button {
		return
	}
	if pressed {
		release_ios_toggle_group(u64(view))
	}
	macos.msg_void_bool(view, 'setSelected:', pressed)
}

pub fn toggle_button_group_members(id string) []string {
	view := g_views[id] or { return [] }
	pointer := u64(view)
	group := g_toggle_groups[pointer] or { return [id] }
	if group.len == 0 {
		return [id]
	}
	mut members := []string{}
	for member_pointer, member_group in g_toggle_groups {
		if member_group == group {
			member_id := g_toggle_ids[member_pointer] or { continue }
			if member_id.len > 0 {
				members << member_id
			}
		}
	}
	return members
}

fn release_ios_toggle_group(pointer u64) {
	group := g_toggle_groups[pointer] or { return }
	if group.len == 0 {
		return
	}
	for member_pointer, member_group in g_toggle_groups {
		if member_pointer == pointer || member_group != group {
			continue
		}
		native := g_toggle_views[member_pointer] or { continue }
		macos.msg_void_bool(native, 'setSelected:', false)
	}
}

fn commit_ios_toggle_button(pointer u64, control View) {
	current := macos.msg_bool(control, 'isSelected')
	group := g_toggle_groups[pointer] or { '' }
	pressed := if group.len > 0 && current
		&& !(g_toggle_allow_no_selection[pointer] or { true }) {
		true
	} else {
		!current
	}
	macos.msg_void_bool(control, 'setSelected:', pressed)
	if pressed {
		release_ios_toggle_group(pointer)
	}
}

// scroll_offset returns the current vertical scroll position of a Scroll element.
pub fn scroll_offset(id string) f64 {
	view := g_views[id] or { return g_scroll_offsets[id] or { 0.0 } }
	return scroll_content_offset(view).y
}

// scroll_to_offset puts a Scroll element at the given vertical offset, clamped to
// its range. Asked for during a build, the content that build adds is not laid
// out yet, so the request waits for the element's render, which clamps it to the
// new content size. Before the element exists it is where the element opens.
pub fn scroll_to_offset(id string, offset f64) {
	if id.len == 0 {
		return
	}
	wanted := if offset < 0 { 0.0 } else { offset }
	g_scroll_offsets[id] = wanted
	g_scroll_pending[id] = wanted
	view := g_views[id] or { return }
	if g_ios_rendering {
		return
	}
	g_scroll_pending.delete(id)
	// CGSize comes back in the first two slots: x is the width, y the height.
	size := macos.msg_rect(view, 'contentSize')
	bounds := macos.msg_rect(view, 'bounds')
	current := scroll_content_offset(view)
	set_scroll_content_offset(view, current.x, clamp_scroll_offset(wanted, size.y, bounds.height))
}

fn clamp_scroll_offset(offset f64, content_height f64, viewport_height f64) f64 {
	max := content_height - viewport_height
	if max <= 0 || offset <= 0 {
		return 0
	}
	return if offset > max { max } else { offset }
}

pub fn focus(id string) {
	view := g_views[id] or { return }
	macos.msg_bool(view, 'becomeFirstResponder')
}

pub fn focused_id() string {
	for id, native in g_views {
		if macos.msg_bool(native, 'isFirstResponder') {
			return id
		}
	}
	return ''
}

// stylesheet_uikit_env reads this frame's interaction state for the
// stylesheet cascade. UIKit tracks focus; hover and press targets are not
// tracked, so :hover and :pressed stay unmatched here.
fn stylesheet_uikit_env() StyleMatchEnv {
	env := stylesheet_frame_env('', '', focused_id())
	return StyleMatchEnv{
		...env
		dpi: native_device_scale()
	}
}

// native_device_scale reports the main screen's scale.
fn native_device_scale() f64 {
	screen := macos.msg_id(macos.get_class('UIScreen'), 'mainScreen')
	scale := macos.msg_f64(screen, 'scale')
	if scale <= 0 {
		return 1.0
	}
	return scale
}

// native_safe_insets reports the main screen's safe area. safeAreaInsets
// arrives as (top, left, bottom, right), the same order safe_area_top
// already reads its first field from.
// native_safe_insets reads the root view's safe area, the same rectangle
// bounds() reports (UIScreen has no safeAreaInsets). UIEdgeInsets comes
// back in Rect's slots as top, left, bottom, right, as in safe_area_top.
fn native_safe_insets() ?SafeInsets {
	if g_root_view == unsafe { nil } {
		return none
	}
	insets := macos.msg_rect(g_root_view, 'safeAreaInsets')
	return SafeInsets{
		top:    insets.x
		right:  insets.height
		bottom: insets.width
		left:   insets.y
	}
}

pub fn focused_text_area_id() string {
	for id, native in g_views {
		if (g_view_kinds[id] or { Kind.view }) == .text_area && macos.msg_bool(native, 'isFirstResponder') {
			return id
		}
	}
	return ''
}

pub fn dismiss_keyboard() {
	if g_root_view != unsafe { nil } {
		macos.msg_void_bool(g_root_view, 'endEditing:', true)
	}
}



pub fn start_barcode_scan() {
	if g_root_vc == unsafe { nil } {
		return
	}
	native_present_barcode_scanner(g_root_vc)
}

// ── Native bridge helpers ──────────────────────────────────────────

fn native_rect(r Rect) macos.Rect {
	return macos.rect(r.x, r.y, r.width, r.height)
}

fn font(size f64, bold bool) macos.Id {
	if bold {
		return macos.msg_id_f64(macos.get_class('UIFont'), 'boldSystemFontOfSize:', size)
	}
	return macos.msg_id_f64(macos.get_class('UIFont'), 'systemFontOfSize:', size)
}

// ios_measure_text_width measures text in the font labels are given; a UILabel
// draws its text with no inset.
fn ios_measure_text_width(text string, style TextStyle) f64 {
	attrs := macos.msg_id2(macos.get_class('NSDictionary'), 'dictionaryWithObject:forKey:',
		font(style.size, style.bold), macos.nsstring('NSFont'))
	attributed := macos.msg_id2(macos.alloc('NSAttributedString'), 'initWithString:attributes:',
		macos.nsstring(text), attrs)
	width := darwin_msg_point(attributed, 'size').x
	macos.release(attributed)
	return width
}

// set_box_background paints what a BoxStyle puts beneath its borders: the solid
// fill at its opacity or a CAGradientLayer, and the drop shadow.
fn set_box_background(view View, box BoxStyle) {
	opacity := box_fill_opacity(box)
	layer := macos.msg_id(view, 'layer')
	transaction := macos.Id(macos.get_class('CATransaction'))
	macos.msg_void(transaction, 'begin')
	macos.msg_void_bool(transaction, 'setDisableActions:', true)
	color := if opacity <= 0 || box_has_gradient(box) {
		macos.msg_id(macos.get_class('UIColor'), 'clearColor')
	} else if opacity < 1 {
		ios.color_alpha(box.bg, opacity)
	} else {
		ios.color(box.bg)
	}
	macos.msg_void1(view, 'setBackgroundColor:', color)
	if box_has_gradient(box) {
		set_gradient_layer(view, layer, box, opacity)
	} else {
		gradient := macos.get_associated_object(view, gradient_key())
		if !objc_is_nil(gradient) {
			macos.msg_void_bool(gradient, 'setHidden:', true)
		}
	}
	set_layer_shadow(layer, box)
	macos.msg_void(transaction, 'commit')
}

fn gradient_key() voidptr {
	return voidptr(macos.sel('ui2_gradient_assoc'))
}

// The gradient is a sublayer kept behind the subviews' layers and the borders by
// its z position, sized to the view and rounded like it.
fn set_gradient_layer(view View, layer macos.Id, box BoxStyle, opacity f64) {
	mut gradient := macos.get_associated_object(view, gradient_key())
	if objc_is_nil(gradient) {
		gradient = macos.msg_id(macos.alloc('CAGradientLayer'), 'init')
		macos.msg_void_f64(gradient, 'setZPosition:', -1000)
		macos.set_associated_object(view, gradient_key(), gradient, macos.assoc_retain_nonatomic)
		macos.release(gradient)
	}
	if macos.msg_id(gradient, 'superlayer') != layer {
		macos.msg_void1(layer, 'addSublayer:', gradient)
	}
	bounds := macos.msg_rect(view, 'bounds')
	macos.msg_void_rect(gradient, 'setFrame:', bounds)
	macos.msg_void_f64(gradient, 'setCornerRadius:', box.radius)
	colors := macos.msg_id(macos.alloc('NSMutableArray'), 'init')
	locations := macos.msg_id(macos.alloc('NSMutableArray'), 'init')
	for stop in gradient_sorted_stops(box.gradient) {
		macos.msg_void1(colors, 'addObject:', macos.msg_id(ios.color_alpha(stop.color, stop.opacity * opacity),
			'CGColor'))
		macos.msg_void1(locations, 'addObject:', macos.msg_id_f64(macos.get_class('NSNumber'),
			'numberWithDouble:', stop.position))
	}
	macos.msg_void1(gradient, 'setColors:', colors)
	macos.msg_void1(gradient, 'setLocations:', locations)
	macos.release(colors)
	macos.release(locations)
	// UIKit layers already measure from the top left, as the gradient line does.
	line := gradient_line(box.gradient.angle, bounds.width, bounds.height)
	w := if bounds.width > 0 { bounds.width } else { 1.0 }
	h := if bounds.height > 0 { bounds.height } else { 1.0 }
	sx, sy, ex, ey := gradient_unit_points(line, w, h)
	darwin_msg_void_point(gradient, 'setStartPoint:', darwin_point(sx, sy))
	darwin_msg_void_point(gradient, 'setEndPoint:', darwin_point(ex, ey))
	macos.msg_void_bool(gradient, 'setHidden:', false)
}

// shadowOpacity is a float, set through key-value coding so the bridge's double
// setters are not handed a float slot.
fn set_layer_shadow(layer macos.Id, box BoxStyle) {
	opacity := if box_has_shadow(box) { unit_clamp(box.shadow.opacity) } else { 0.0 }
	macos.msg_void2(layer, 'setValue:forKey:', macos.msg_id_f64(macos.get_class('NSNumber'),
		'numberWithDouble:', opacity), macos.nsstring('shadowOpacity'))
	if opacity <= 0 {
		return
	}
	shadow := box.shadow
	macos.msg_void1(layer, 'setShadowColor:', macos.msg_id(ios.color(shadow.color), 'CGColor'))
	// CoreAnimation's radius is the blur's standard deviation, about half the
	// CSS-style blur the box declares.
	macos.msg_void_f64(layer, 'setShadowRadius:', if shadow.blur > 0 {
		shadow.blur / 2
	} else {
		0.0
	})
	darwin_msg_void_point(layer, 'setShadowOffset:', darwin_point(shadow.x, shadow.y))
}

// A rounded box clips its subviews to its corners, except when it casts a shadow:
// a layer that masks to its bounds masks its own shadow away too.
type IosPathCreateFn = fn () voidptr

type IosPathPointFn = fn (path voidptr, transform voidptr, x f64, y f64)

type IosPathQuadFn = fn (path voidptr, transform voidptr, cx f64, cy f64, x f64, y f64)

type IosPathCubicFn = fn (path voidptr, transform voidptr, c1x f64, c1y f64, c2x f64, c2y f64, x f64, y f64)

type IosPathOneFn = fn (path voidptr)

// cg_path builds a CGPath from ui2 path commands; the caller releases it.
// CoreGraphics is reached through its exported symbols, as the constants are.
fn cg_path(commands []PathCommand) voidptr {
	create := unsafe { IosPathCreateFn(extern_symbol('CGPathCreateMutable')) }
	move := unsafe { IosPathPointFn(extern_symbol('CGPathMoveToPoint')) }
	line := unsafe { IosPathPointFn(extern_symbol('CGPathAddLineToPoint')) }
	quad := unsafe { IosPathQuadFn(extern_symbol('CGPathAddQuadCurveToPoint')) }
	cubic := unsafe { IosPathCubicFn(extern_symbol('CGPathAddCurveToPoint')) }
	close_subpath := unsafe { IosPathOneFn(extern_symbol('CGPathCloseSubpath')) }
	if voidptr(create) == unsafe { nil } || voidptr(move) == unsafe { nil }
		|| voidptr(line) == unsafe { nil } || voidptr(quad) == unsafe { nil }
		|| voidptr(cubic) == unsafe { nil } || voidptr(close_subpath) == unsafe { nil } {
		return unsafe { nil }
	}
	path := create()
	mut started := false
	for cmd in commands {
		if cmd.verb != .move_to && cmd.verb != .close && !started {
			// CoreGraphics needs a current point before a line or curve.
			move(path, unsafe { nil }, cmd.x, cmd.y)
			started = true
			if cmd.verb == .line_to {
				continue
			}
		}
		match cmd.verb {
			.move_to {
				move(path, unsafe { nil }, cmd.x, cmd.y)
				started = true
			}
			.line_to {
				line(path, unsafe { nil }, cmd.x, cmd.y)
			}
			.quad_to {
				quad(path, unsafe { nil }, cmd.cx1, cmd.cy1, cmd.x, cmd.y)
			}
			.cubic_to {
				cubic(path, unsafe { nil }, cmd.cx1, cmd.cy1, cmd.cx2, cmd.cy2, cmd.x, cmd.y)
			}
			.close {
				if started {
					close_subpath(path)
				}
			}
		}
	}
	return path
}

// set_view_shape draws a view's path (see `shape`) with a CAShapeLayer beneath
// its children, and takes the layer away when the view stops drawing one.
fn set_view_shape(view View, el Element) {
	key := voidptr(macos.sel('ui2_shape_assoc'))
	mut layer := macos.get_associated_object(view, key)
	if !element_has_shape(el) {
		if layer != unsafe { nil } {
			macos.msg_void(layer, 'removeFromSuperlayer')
			macos.set_associated_object(view, key, unsafe { nil }, macos.assoc_retain_nonatomic)
		}
		return
	}
	parent := macos.msg_id(view, 'layer')
	if layer == unsafe { nil } {
		layer = macos.msg_id(macos.alloc('CAShapeLayer'), 'init')
		macos.set_associated_object(view, key, layer, macos.assoc_retain_nonatomic)
		macos.release(layer)
		macos.msg_void_f64(layer, 'setZPosition:', -999)
		// What falls outside the frame is clipped, as in the custom renderer.
		macos.msg_void_bool(layer, 'setMasksToBounds:', true)
	}
	if macos.msg_id(layer, 'superlayer') != parent {
		macos.msg_void1(parent, 'addSublayer:', layer)
	}
	macos.msg_void_rect(layer, 'setFrame:', macos.msg_rect(view, 'bounds'))
	path := cg_path(el.path)
	macos.msg_void1(layer, 'setPath:', path)
	if path != unsafe { nil } {
		release := unsafe { IosPathOneFn(extern_symbol('CGPathRelease')) }
		if voidptr(release) != unsafe { nil } {
			release(path)
		}
	}
	style := el.shape_style
	fill := if hex := style.fill {
		macos.msg_id(ios.color_alpha(hex, style.fill_opacity), 'CGColor')
	} else {
		unsafe { nil }
	}
	macos.msg_void1(layer, 'setFillColor:', fill)
	stroke := if hex := style.stroke {
		macos.msg_id(ios.color_alpha(hex, if style.stroke_width > 0 {
			style.stroke_opacity
		} else {
			0.0
		}), 'CGColor')
	} else {
		unsafe { nil }
	}
	macos.msg_void1(layer, 'setStrokeColor:', stroke)
	macos.msg_void_f64(layer, 'setLineWidth:', style.stroke_width)
	macos.msg_void1(layer, 'setLineJoin:', macos.nsstring(match style.line_join {
		.round { 'round' }
		.miter { 'miter' }
		.bevel { 'bevel' }
	}))
	macos.msg_void1(layer, 'setLineCap:', macos.nsstring(match style.line_cap {
		.round { 'round' }
		.butt { 'butt' }
		.square { 'square' }
	}))
	macos.msg_void1(layer, 'setFillRule:', macos.nsstring(if style.fill_rule == .even_odd {
		'even-odd'
	} else {
		'non-zero'
	}))
}

fn set_box_corners(view View, box BoxStyle) {
	layer := macos.msg_id(view, 'layer')
	macos.msg_void_f64(layer, 'setCornerRadius:', box.radius)
	macos.msg_void_bool(layer, 'setMasksToBounds:', !box_has_shadow(box))
}

fn set_corner_radius(view View, radius f64) {
	layer := macos.msg_id(view, 'layer')
	macos.msg_void_f64(layer, 'setCornerRadius:', radius)
	macos.msg_void_bool(layer, 'setMasksToBounds:', true)
}

fn border_key(side string) voidptr {
	return voidptr(macos.sel('ui2_border_${side}_assoc'))
}

fn set_border_layer(view View, side string, frame Rect, color u32, visible bool) {
	key := border_key(side)
	mut border := View(macos.get_associated_object(view, key))
	if !visible {
		if border != unsafe { nil } {
			macos.msg_void_bool(border, 'setHidden:', true)
		}
		return
	}
	parent_layer := macos.msg_id(view, 'layer')
	if border == unsafe { nil } {
		border = macos.msg_id(macos.alloc('CALayer'), 'init')
		macos.set_associated_object(view, key, border, macos.assoc_retain_nonatomic)
		macos.release(border)
	}
	if macos.msg_id(border, 'superlayer') != parent_layer {
		macos.msg_void1(parent_layer, 'addSublayer:', border)
	}
	macos.msg_void_rect(border, 'setFrame:', native_rect(frame))
	macos.msg_void1(border, 'setBackgroundColor:', macos.msg_id(ios.color(color), 'CGColor'))
	macos.msg_void_bool(border, 'setHidden:', false)
}

fn set_box_borders(view View, box BoxStyle) {
	view_bounds := macos.msg_rect(view, 'bounds')
	left := box_border_width(box.border_left, view_bounds.width)
	top := box_border_width(box.border_top, view_bounds.height)
	right := box_border_width(box.border_right, view_bounds.width)
	bottom := box_border_width(box.border_bottom, view_bounds.height)
	rounded := box_rounded_border(box)
	layer := macos.msg_id(view, 'layer')
	if (left <= 0 && top <= 0 && right <= 0 && bottom <= 0) || rounded > 0 {
		for side in ['left', 'top', 'right', 'bottom'] {
			set_border_layer(view, side, Rect{}, box.border_color, false)
		}
	}
	if left <= 0 && top <= 0 && right <= 0 && bottom <= 0 {
		macos.msg_void_f64(layer, 'setBorderWidth:', 0)
		return
	}
	if box.radius > 0 {
		set_box_corners(view, box)
	}
	// An even border on a rounded box is the layer's own, which follows the
	// corners; straight side layers would leave them bare.
	if rounded > 0 {
		macos.msg_void_f64(layer, 'setBorderWidth:', rounded)
		macos.msg_void1(layer, 'setBorderColor:', macos.msg_id(ios.color(box.border_color), 'CGColor'))
		return
	}
	macos.msg_void_f64(layer, 'setBorderWidth:', 0)
	transaction := macos.Id(macos.get_class('CATransaction'))
	macos.msg_void(transaction, 'begin')
	macos.msg_void_bool(transaction, 'setDisableActions:', true)
	set_border_layer(view, 'left', rect(0, 0, left, view_bounds.height), box.border_color, left > 0)
	set_border_layer(view, 'top', rect(0, 0, view_bounds.width, top), box.border_color, top > 0)
	set_border_layer(view, 'right', rect(view_bounds.width - right, 0, right, view_bounds.height), box.border_color, right > 0)
	set_border_layer(view, 'bottom', rect(0, view_bounds.height - bottom, view_bounds.width, bottom), box.border_color, bottom > 0)
	macos.msg_void(transaction, 'commit')
}

fn add_button_target(btn View, target View) {
	macos.msg_void3(btn, 'addTarget:action:forControlEvents:', target, macos.sel('handleTap:'), macos.Id(usize(64)))
}

fn add_view_tap_target(view View, target View) {
	recognizer := macos.msg_id2(macos.alloc('UITapGestureRecognizer'), 'initWithTarget:action:',
		target, macos.sel('handleViewTap:'))
	macos.msg_void_bool(recognizer, 'setCancelsTouchesInView:', false)
	macos.msg_void1(recognizer, 'setDelegate:', target)
	macos.msg_void1(view, 'addGestureRecognizer:', recognizer)
	macos.release(recognizer)
}

fn add_control_target_action(control View, target View, action string, event_mask u64) {
	macos.msg_void3(control, 'addTarget:action:forControlEvents:', target, macos.sel(action), macos.Id(usize(event_mask)))
}

fn remove_control_target_action(control View, target View, action string, event_mask u64) {
	macos.msg_void3(control, 'removeTarget:action:forControlEvents:', target, macos.sel(action), macos.Id(usize(event_mask)))
}

fn add_long_press_target(view View, target View) {
	recognizer := macos.msg_id2(macos.alloc('UILongPressGestureRecognizer'), 'initWithTarget:action:', target, macos.sel('handleLongPress:'))
	macos.msg_void_f64(recognizer, 'setMinimumPressDuration:', 0.45)
	macos.msg_void1(view, 'addGestureRecognizer:', recognizer)
	macos.release(recognizer)
}

fn add_swipe_left_target(view View, target View) {
	recognizer := macos.msg_id2(macos.alloc('UIPanGestureRecognizer'), 'initWithTarget:action:', target, macos.sel('handleSwipe:'))
	macos.msg_void_bool(recognizer, 'setCancelsTouchesInView:', false)
	macos.msg_void1(recognizer, 'setDelegate:', target)
	macos.msg_void1(view, 'addGestureRecognizer:', recognizer)
	macos.release(recognizer)
}

fn gesture_state(gesture View) int {
	return int(macos.msg_i64(gesture, 'state'))
}

fn gesture_view(gesture View) View {
	return macos.msg_id(gesture, 'view')
}

fn gesture_location(gesture View, view View) ObjcPoint {
	if gesture == unsafe { nil } || view == unsafe { nil } {
		return ObjcPoint{}
	}
	sender := unsafe { ObjcPointMsg1(C.objc_msgSend) }
	return sender(voidptr(gesture), voidptr(macos.sel('locationInView:')), voidptr(view))
}

fn pan_base_view(view View) View {
	superview := macos.msg_id(view, 'superview')
	if superview == unsafe { nil } {
		return view
	}
	return superview
}

fn pan_point(gesture View, selector string, view View) ObjcPoint {
	if gesture == unsafe { nil } || view == unsafe { nil } {
		return ObjcPoint{}
	}
	sender := unsafe { ObjcPointMsg1(C.objc_msgSend) }
	base := pan_base_view(view)
	return sender(voidptr(gesture), voidptr(macos.sel(selector)), voidptr(base))
}

fn pan_translation_x(gesture View, view View) f64 {
	return pan_point(gesture, 'translationInView:', view).x
}

fn pan_translation_y(gesture View, view View) f64 {
	return pan_point(gesture, 'translationInView:', view).y
}

fn pan_velocity_x(gesture View, view View) f64 {
	return pan_point(gesture, 'velocityInView:', view).x
}

fn pan_velocity_y(gesture View, view View) f64 {
	return pan_point(gesture, 'velocityInView:', view).y
}

fn set_view_translation_x(view View, x f64) {
	if view == unsafe { nil } {
		return
	}
	key := voidptr(view)
	current := g_view_translation_x[key] or { f64(0) }
	delta := x - current
	if delta == 0 {
		return
	}
	mut frame := macos.msg_rect(view, 'frame')
	frame.x += delta
	macos.msg_void_rect(view, 'setFrame:', frame)
	if x == 0 {
		g_view_translation_x.delete(key)
	} else {
		g_view_translation_x[key] = x
	}
}

fn point_message0(view View, selector string) ObjcPoint {
	if view == unsafe { nil } {
		return ObjcPoint{}
	}
	sender := unsafe { ObjcPointMsg0(C.objc_msgSend) }
	return sender(voidptr(view), voidptr(macos.sel(selector)))
}

fn scroll_content_offset(scroll View) ObjcPoint {
	return point_message0(scroll, 'contentOffset')
}

fn set_scroll_content_offset(scroll View, x f64, y f64) {
	if scroll == unsafe { nil } {
		return
	}
	mut offset := point_message0(scroll, 'contentOffset')
	offset.x = x
	offset.y = y
	sender := unsafe { ObjcVoidPointBoolMsg(C.objc_msgSend) }
	sender(voidptr(scroll), voidptr(macos.sel('setContentOffset:animated:')), offset, false)
}

fn new_native_view(frame Rect, box BoxStyle, button_behavior bool) View {
	class_name := if button_behavior { 'VuiButtonBehaviorView' } else { 'UIView' }
	view := macos.msg_id_rect(macos.alloc(class_name), 'initWithFrame:', native_rect(frame))
	set_box_background(view, box)
	set_box_corners(view, box)
	return view
}

fn new_scroll_view(frame Rect, box BoxStyle) View {
	scroll := macos.msg_id_rect(macos.alloc('UIScrollView'), 'initWithFrame:', native_rect(frame))
	set_box_background(scroll, box)
	set_corner_radius(scroll, box.radius)
	macos.msg_void_bool(scroll, 'setAlwaysBounceVertical:', true)
	macos.msg_void_i64(scroll, 'setKeyboardDismissMode:', 1)
	macos.msg_void_i64(scroll, 'setContentInsetAdjustmentBehavior:', 2)
	return scroll
}

fn new_label_view(frame Rect, t string, text_hex u32, size f64, bold bool, align int, lines int, valign VAlign, boxed bool) View {
	inner := if boxed {
		Rect{
			width:  frame.width
			height: frame.height
		}
	} else {
		frame
	}
	lbl := macos.msg_id_rect(macos.alloc('UILabel'), 'initWithFrame:', native_rect(inner))
	if !boxed {
		update_label_view(lbl, frame, t, text_hex, size, bold, align, lines, valign, boxed)
		return lbl
	}
	container := macos.msg_id_rect(macos.alloc('UIView'), 'initWithFrame:', native_rect(frame))
	macos.msg_void1(container, 'addSubview:', lbl)
	macos.release(lbl)
	update_label_view(container, frame, t, text_hex, size, bold, align, lines, valign,
		boxed)
	return container
}

struct LabelPlacement {
	frame  Rect
	lines  int
	valign VAlign
	boxed  bool
}

// The label a view draws its text with: itself, or the one it holds.
fn label_text_view(view View) View {
	subviews := macos.msg_id(view, 'subviews')
	if subviews == macos.Id(unsafe { nil }) || macos.msg_u64(subviews, 'count') == 0 {
		return view
	}
	return View(macos.msg_id_u64(subviews, 'objectAtIndex:', 0))
}

fn update_label_view(view View, frame Rect, t string, text_hex u32, size f64, bold bool, align int, lines int, valign VAlign, boxed bool) {
	macos.msg_void_rect(view, 'setFrame:', native_rect(frame))
	lbl := if boxed { label_text_view(view) } else { view }
	macos.msg_void1(lbl, 'setText:', macos.nsstring(t))
	macos.msg_void1(lbl, 'setTextColor:', ios.color(text_hex))
	macos.msg_void1(lbl, 'setFont:', font(size, bold))
	macos.msg_void_i64(lbl, 'setTextAlignment:', i64(align))
	budget := label_line_budget(lines)
	macos.msg_void_i64(lbl, 'setNumberOfLines:', i64(budget))
	// A label allowed more than one line has to be allowed to wrap onto them; left
	// truncating, asking for more lines only clips one line instead of filling them.
	macos.msg_void_i64(lbl, 'setLineBreakMode:', if budget == 1 {
		ns_line_break_by_truncating_tail
	} else {
		ns_line_break_by_word_wrapping
	})
	place_label_text(lbl, frame, budget, valign, boxed)
}

// What a label is really allowed to draw. UIKit reads a budget of no lines at all as
// no limit, so a label asked for none would fill its frame with lines nobody asked
// for, and be measured for its placement from all of them. Every backend makes a
// budget of one line or less a single truncated line; this is where UIKit does.
fn label_line_budget(lines int) int {
	return if lines > 1 { lines } else { 1 }
}

// Put the label back over the whole area it was laid out with, then move it to where
// this text wants to sit. Going back first is what lets changed text be measured
// against the label's real width and given all the room the label has, rather than
// the strip the text before it happened to need.
fn place_label_text(lbl View, frame Rect, lines int, valign VAlign, boxed bool) {
	macos.msg_void_rect(lbl, 'setFrame:', native_rect(if boxed {
		Rect{
			width:  frame.width
			height: frame.height
		}
	} else {
		frame
	}))
	apply_label_valign(lbl, frame, label_line_budget(lines), valign, boxed)
}

// NSLineBreakMode values, shared with UILabel.
const ns_line_break_by_word_wrapping = 0
const ns_line_break_by_truncating_tail = 4

// A UILabel centres its text in its frame, so middle is already what it does. Top and
// bottom shrink the label to the height its text actually wants and put that where it
// was asked for; a wrapping label is measured against the width it has to break on.
fn apply_label_valign(lbl View, frame Rect, lines int, valign VAlign, boxed bool) {
	if valign == .middle || frame.height <= 0 {
		return
	}
	if lines > 1 {
		macos.msg_void_f64(lbl, 'setPreferredMaxLayoutWidth:', frame.width)
	}
	// Point carries a Cocoa size as well as a point; y is the height.
	content := darwin_msg_point(lbl, 'intrinsicContentSize').y
	if content <= 0 || content >= frame.height {
		return
	}
	offset := if valign == .top { 0.0 } else { frame.height - content }
	// Inside the holding view when there is one, so that view keeps the declared frame
	// and the border drawn round it stays round the label rather than round the text.
	macos.msg_void_rect(lbl, 'setFrame:', native_rect(if boxed {
		Rect{
			y:      offset
			width:  frame.width
			height: content
		}
	} else {
		Rect{
			x:      frame.x
			y:      frame.y + offset
			width:  frame.width
			height: content
		}
	}))
}

fn new_image_view(frame Rect, path string, rotation f64, tint u32) View {
	image_view := macos.msg_id_rect(macos.alloc('UIImageView'), 'initWithFrame:', native_rect(frame))
	update_image_view(image_view, frame, path, rotation, tint)
	return image_view
}

// A `symbol:` path draws that SF Symbol tinted with the element's text color, as
// every backend tints its symbol glyph; a file image keeps its own colors.
fn update_image_view(image_view View, frame Rect, path string, rotation f64, tint u32) {
	native_set_view_rotation(image_view, 0)
	macos.msg_void_rect(image_view, 'setFrame:', native_rect(frame))
	macos.msg_void_i64(image_view, 'setContentMode:', 1)
	native_set_view_rotation(image_view, rotation)
	symbol := path.starts_with('symbol:')
	image := if path.trim_space().len == 0 {
		View(unsafe { nil })
	} else if symbol {
		macos.msg_id1(macos.get_class('UIImage'), 'systemImageNamed:', macos.nsstring(path['symbol:'.len..]))
	} else {
		macos.msg_id1(macos.get_class('UIImage'), 'imageWithContentsOfFile:', macos.nsstring(path))
	}
	macos.msg_void1(image_view, 'setImage:', image)
	macos.msg_void1(image_view, 'setTintColor:', if symbol {
		ios.color(tint)
	} else {
		View(unsafe { nil })
	})
}

fn new_text_area_view(el Element) View {
	view := macos.msg_id_rect(macos.alloc('UITextView'), 'initWithFrame:', native_rect(el.frame))
	update_text_area_view(view, el, true)
	return view
}

fn update_text_area_view(view View, el Element, declared_text_changed bool) {
	macos.msg_void_rect(view, 'setFrame:', native_rect(el.frame))
	set_box_background(view, el.box)
	macos.msg_void1(view, 'setTextColor:', ios.color(el.text_style.color))
	macos.msg_void1(view, 'setFont:', font(el.text_style.size, el.text_style.bold))
	macos.msg_void_bool(view, 'setEditable:', !el.readonly && el.enabled)
	macos.msg_void_bool(view, 'setSelectable:', true)
	macos.msg_void_bool(view, 'setScrollEnabled:', !el.disable_scroll)
	if declared_text_changed && macos.utf8_string(macos.msg_id(view, 'text')) != el.text {
		macos.msg_void1(view, 'setText:', macos.nsstring(el.text))
	}
	set_corner_radius(view, el.box.radius)
}

fn new_dropdown_view(el Element) View {
	view := new_button_view(el.frame, el.text, el.box, el.text_style.color, el.text_style.size, el.text_style.bold, el.text_style.lines)
	update_dropdown_view(view, el, true)
	return view
}

fn update_dropdown_view(view View, el Element, declared_text_changed bool) {
	macos.msg_void_rect(view, 'setFrame:', native_rect(el.frame))
	if declared_text_changed && macos.utf8_string(macos.msg_id(view, 'currentTitle')) != el.text {
		macos.msg_void2(view, 'setTitle:forState:', macos.nsstring(el.text), macos.Id(usize(0)))
	}
	set_box_background(view, el.box)
	set_corner_radius(view, el.box.radius)
	native_configure_dropdown(view, el.menu)
}

fn new_button_view(frame Rect, title string, box BoxStyle, text_hex u32, size f64, bold bool, lines int) View {
	btn := macos.msg_id_u64(macos.get_class('UIButton'), 'buttonWithType:', u64(0))
	// buttonWithType: is autoreleased. Retain so all native_create_element
	// results follow the same +1 ownership contract.
	macos.msg_id(btn, 'retain')
	update_button_view(btn, frame, title, box, text_hex, size, bold, lines)
	return btn
}

fn update_button_view(btn View, frame Rect, title string, box BoxStyle, text_hex u32, size f64, bold bool, lines int) {
	macos.msg_void_rect(btn, 'setFrame:', native_rect(frame))
	macos.msg_void2(btn, 'setTitle:forState:', macos.nsstring(title), macos.Id(usize(0)))
	macos.msg_void2(btn, 'setTitleColor:forState:', ios.color(text_hex), macos.Id(usize(0)))
	set_box_background(btn, box)
	title_label := macos.msg_id(btn, 'titleLabel')
	macos.msg_void1(title_label, 'setFont:', font(size, bold))
	set_corner_radius(btn, box.radius)
	macos.msg_void_i64(title_label, 'setNumberOfLines:', i64(lines))
	macos.msg_void_i64(title_label, 'setTextAlignment:', 1)
	macos.msg_void_i64(title_label, 'setLineBreakMode:', 4)
	macos.msg_void_rect(btn, 'setContentEdgeInsets:', macos.rect(6, 8, 6, 8))
}

fn checkbox_title(el Element) string {
	return '${if el.checked { '☑' } else { '☐' }}  ${el.text}'
}

fn new_checkbox_view(el Element) View {
	view := new_button_view(el.frame, checkbox_title(el), el.box, el.text_style.color, el.text_style.size, el.text_style.bold, el.text_style.lines)
	update_checkbox_view(view, el)
	return view
}

fn update_checkbox_view(view View, el Element) {
	update_button_view(view, el.frame, checkbox_title(el), el.box, el.text_style.color, el.text_style.size, el.text_style.bold, el.text_style.lines)
	macos.msg_void_i64(view, 'setContentHorizontalAlignment:', 1)
}

fn new_switch_control_view(el Element) View {
	view := macos.msg_id_rect(macos.alloc('UISwitch'), 'initWithFrame:', native_rect(el.frame))
	update_switch_control_view(view, el)
	return view
}

fn update_switch_control_view(view View, el Element) {
	macos.msg_void_rect(view, 'setFrame:', native_rect(el.frame))
	macos.msg_void_bool(view, 'setOn:', el.checked)
	macos.msg_void1(view, 'setOnTintColor:', ios.color(el.switch_style.active_track_color))
	macos.msg_void1(view, 'setTintColor:', ios.color(el.switch_style.inactive_track_color))
	macos.msg_void1(view, 'setThumbTintColor:', ios.color(el.switch_style.thumb_color))
}

fn new_toggle_button_view(el Element) View {
	view := new_button_view(el.frame, el.text, el.box, el.text_style.color, el.text_style.size, el.text_style.bold, el.text_style.lines)
	update_toggle_button_view(view, el)
	return view
}

fn update_toggle_button_view(view View, el Element) {
	box := if el.checked { el.toggle_down_box } else { el.box }
	style := if el.checked { el.toggle_down_text_style } else { el.text_style }
	update_button_view(view, el.frame, el.text, box, style.color, style.size, style.bold, style.lines)
	macos.msg_void_bool(view, 'setSelected:', el.checked)
}

fn slider_number_value(view View, key string) f64 {
	number := macos.msg_id1(view, 'valueForKey:', macos.nsstring(key))
	if number == unsafe { nil } {
		return 0
	}
	return macos.msg_f64(number, 'doubleValue')
}

fn slider_set_number(view View, key string, value f64) {
	number := macos.msg_id_f64(macos.get_class('NSNumber'), 'numberWithDouble:', value)
	macos.msg_void2(view, 'setValue:forKey:', number, macos.nsstring(key))
}

fn new_slider_view(el Element) View {
	view := macos.msg_id_rect(macos.alloc('UISlider'), 'initWithFrame:', native_rect(el.frame))
	update_slider_view(view, el)
	return view
}

fn update_slider_view(view View, el Element) {
	native_set_view_rotation(view, 0)
	if el.orientation == .vertical {
		macos.msg_void_rect(view, 'setFrame:', native_rect(rect(
			el.frame.x + (el.frame.width - el.frame.height) / 2,
			el.frame.y + (el.frame.height - el.frame.width) / 2,
			el.frame.height,
			el.frame.width,
		)))
		native_set_view_rotation(view, -90)
	} else {
		macos.msg_void_rect(view, 'setFrame:', native_rect(el.frame))
	}
	maximum := if el.max_value > el.min_value { el.max_value } else { el.min_value }
	slider_set_number(view, 'minimumValue', el.min_value)
	slider_set_number(view, 'maximumValue', maximum)
	slider_set_number(view, 'value', slider_clamped_value(el.value, el.min_value, el.max_value))
	macos.msg_void_bool(view, 'setContinuous:', true)
	minimum_track_color := if el.value_track {
		el.slider_style.value_track_color
	} else {
		el.slider_style.track_color
	}
	macos.msg_void1(view, 'setMinimumTrackTintColor:', ios.color(minimum_track_color))
	macos.msg_void1(view, 'setMaximumTrackTintColor:', ios.color(el.slider_style.track_color))
	macos.msg_void1(view, 'setThumbTintColor:', ios.color(el.slider_style.thumb_color))
}

fn native_snap_slider_value(view View, spec SliderSpec) f64 {
	raw := slider_number_value(view, 'value')
	normalized := slider_value_normalized(raw, spec.min, spec.max)
	value := slider_value_from_normalized(normalized, spec.min, spec.max, spec.step)
	if value != raw {
		slider_set_number(view, 'value', value)
	}
	return value
}

fn new_text_field_view(frame Rect, placeholder string, t string, box BoxStyle, text_hex u32, size f64, keyboard int, secure bool) View {
	field := macos.msg_id_rect(macos.alloc('UITextField'), 'initWithFrame:', native_rect(frame))
	update_text_field_view(field, frame, placeholder, t, box, text_hex, size, keyboard, secure, true, true, 12, false, true)
	return field
}

fn update_text_field_view(field View, frame Rect, placeholder string, t string, box BoxStyle, text_hex u32, size f64, keyboard int, secure bool, autocorrect bool, declared_text_changed bool, padding_left f64, readonly bool, enabled bool) {
	macos.msg_void_rect(field, 'setFrame:', native_rect(frame))
	set_box_background(field, box)
	macos.msg_void1(field, 'setTextColor:', ios.color(text_hex))
	macos.msg_void1(field, 'setFont:', font(size, false))
	macos.msg_void1(field, 'setPlaceholder:', macos.nsstring(placeholder))
	if declared_text_changed && macos.utf8_string(macos.msg_id(field, 'text')) != t {
		macos.msg_void1(field, 'setText:', macos.nsstring(t))
	}
	macos.msg_void_i64(field, 'setKeyboardType:', i64(keyboard))
	if macos.msg_bool(field, 'isSecureTextEntry') != secure {
		macos.msg_void_bool(field, 'setSecureTextEntry:', secure)
	}
	macos.msg_void_i64(field, 'setAutocorrectionType:', if autocorrect { i64(0) } else { i64(1) })
	macos.msg_void_bool(field, 'setEnabled:', enabled && !readonly)
	macos.msg_void_i64(field, 'setClearButtonMode:', 1)
	set_corner_radius(field, box.radius)
	mut pad := macos.msg_id(field, 'leftView')
	if pad == unsafe { nil } {
		pad = macos.msg_id_rect(macos.alloc('UIView'), 'initWithFrame:', macos.rect(0, 0, padding_left, frame.height))
		macos.msg_void1(field, 'setLeftView:', pad)
		macos.release(pad)
	} else {
		macos.msg_void_rect(pad, 'setFrame:', macos.rect(0, 0, padding_left, frame.height))
	}
	macos.msg_void_i64(field, 'setLeftViewMode:', 3)
}

// ── Runtime class registration ─────────────────────────────────────

fn ensure_runtime_classes() {
	if macos.get_class('VuiAppDelegate') == unsafe { nil } {
		cls := macos.allocate_class_pair(macos.get_class('UIResponder'), 'VuiAppDelegate')
		macos.add_protocol(cls, macos.get_protocol('UIApplicationDelegate'))
		macos.add_method(cls, 'application:didFinishLaunchingWithOptions:', voidptr(C.vui_app_did_finish_launching), 'B@:@@')
		macos.add_method(cls, 'application:configurationForConnectingSceneSession:options:',
			voidptr(C.vui_app_scene_configuration), '@@:@@@')
		// A dropdown's UICommand sends its selector up the responder chain,
		// which ends at the application delegate.
		macos.add_method(cls, 'vuiDropdownSelected:', voidptr(C.vui_dropdown_selected), 'v@:@')
		macos.register_class_pair(cls)
	}
	// Apps built with current SDKs must adopt the scene life cycle: the window
	// belongs to a UIWindowScene, which this delegate is told about. Name it in
	// Info.plist's UIApplicationSceneManifest as UISceneDelegateClassName.
	if macos.get_class('VuiSceneDelegate') == unsafe { nil } {
		cls := macos.allocate_class_pair(macos.get_class('UIResponder'), 'VuiSceneDelegate')
		scene_protocol := macos.get_protocol('UIWindowSceneDelegate')
		if voidptr(scene_protocol) != unsafe { nil } {
			macos.add_protocol(cls, scene_protocol)
		}
		macos.add_method(cls, 'scene:willConnectToSession:options:', voidptr(C.vui_scene_will_connect),
			'v@:@@@')
		macos.add_method(cls, 'window', voidptr(C.vui_scene_window), '@@:')
		macos.register_class_pair(cls)
	}
	if macos.get_class('VuiButtonHandler') == unsafe { nil } {
		cls := macos.allocate_class_pair(macos.get_class('NSObject'), 'VuiButtonHandler')
		macos.add_protocol(cls, macos.get_protocol('UIGestureRecognizerDelegate'))
		macos.add_method(cls, 'handleTap:', voidptr(C.vui_button_tap), 'v@:@')
		macos.add_method(cls, 'handleViewTap:', voidptr(C.vui_view_tap), 'v@:@')
		macos.add_method(cls, 'gestureRecognizer:shouldReceiveTouch:',
			voidptr(C.vui_view_tap_should_receive), 'B@:@@')
		macos.add_method(cls, 'handleTextChange:', voidptr(C.vui_text_field_changed), 'v@:@')
		macos.add_method(cls, 'handleTextSubmit:', voidptr(C.vui_text_field_submitted), 'v@:@')
		macos.add_method(cls, 'textViewDidChange:', voidptr(C.vui_text_view_changed), 'v@:@')
		macos.add_method(cls, 'vuiPresentScanner:', voidptr(C.vui_scanner_present), 'v@:@')
		macos.add_method(cls, 'vuiRefresh:', voidptr(C.vui_request_refresh), 'v@:@')
		macos.register_class_pair(cls)
	}
	if macos.get_class('VuiButtonBehaviorView') == unsafe { nil } {
		cls := macos.allocate_class_pair(macos.get_class('UIView'), 'VuiButtonBehaviorView')
		macos.add_method(cls, 'accessibilityActivate',
			voidptr(C.vui_button_behavior_accessibility_activate), 'B@:')
		macos.register_class_pair(cls)
	}
	if macos.get_class('VuiLongPressHandler') == unsafe { nil } {
		cls := macos.allocate_class_pair(macos.get_class('NSObject'), 'VuiLongPressHandler')
		macos.add_method(cls, 'handleLongPress:', voidptr(C.vui_button_long_press), 'v@:@')
		macos.register_class_pair(cls)
	}
	if macos.get_class('VuiSwipeHandler') == unsafe { nil } {
		cls := macos.allocate_class_pair(macos.get_class('NSObject'), 'VuiSwipeHandler')
		macos.add_protocol(cls, macos.get_protocol('UIGestureRecognizerDelegate'))
		macos.add_method(cls, 'handleSwipe:', voidptr(C.vui_swipe_left), 'v@:@')
		macos.add_method(cls, 'gestureRecognizerShouldBegin:', voidptr(C.vui_swipe_should_begin), 'B@:@')
		macos.add_method(cls, 'gestureRecognizer:shouldRecognizeSimultaneouslyWithGestureRecognizer:', voidptr(C.vui_swipe_should_recognize_simultaneously), 'B@:@@')
		macos.register_class_pair(cls)
	}
}

// ── Association keys ───────────────────────────────────────────────

fn assoc_window_key() voidptr {
	return voidptr(C.vui_app_did_finish_launching)
}

fn assoc_handler_key() voidptr {
	return voidptr(C.vui_button_tap)
}

fn assoc_view_tap_action_key() voidptr {
	return voidptr(C.vui_view_tap_should_receive)
}

fn assoc_long_handler_key() voidptr {
	return voidptr(C.vui_button_long_press)
}

fn assoc_swipe_handler_key() voidptr {
	return voidptr(C.vui_swipe_left)
}

// ── Rendering ──────────────────────────────────────────────────────

fn align_value(a Align) int {
	return match a {
		.left { 0 }
		.center { 1 }
		.right { 2 }
	}
}

fn remember(id string, native View) {
	if id.len > 0 {
		g_views[id] = native
	}
}

fn remember_scroll_offsets() {
	for id, _ in g_scroll_ids {
		view := g_views[id] or { continue }
		offset := scroll_content_offset(view)
		g_scroll_offsets[id] = offset.y
		g_scroll_offsets_x[id] = offset.x
	}
}

fn render_root(declared Element) {
	root := apply_widget_animations(declared)
	validate_element_tree(root) or {
		eprintln('ui2: ${err}')
		return
	}
	remember_scroll_offsets()
	g_views = map[string]View{}
	g_view_kinds = map[string]Kind{}
	g_label_places = map[string]LabelPlacement{}
	g_action_ids = map[u64]string{}
	g_button_behavior_views = map[u64]bool{}
	g_text_change_ids = map[u64]string{}
	g_text_submit_ids = map[u64]string{}
	g_text_area_ids = map[u64]string{}
	g_slider_specs = map[u64]SliderSpec{}
	g_toggle_controls = map[u64]bool{}
	g_toggle_groups = map[u64]string{}
	g_toggle_allow_no_selection = map[u64]bool{}
	g_toggle_ids = map[u64]string{}
	g_toggle_views = map[u64]View{}
	g_scroll_ids = map[string]bool{}
	set_box_background(g_root_view, root.box)
	mut active := map[string]bool{}
	render_children(g_root_view, root.children, '', mut active)
	remove_stale_nodes(active)
	mut removed_scrolls := []string{}
	for id, _ in g_scroll_offsets {
		if id !in g_scroll_ids {
			removed_scrolls << id
		}
	}
	for id in removed_scrolls {
		g_scroll_offsets.delete(id)
		g_scroll_offsets_x.delete(id)
	}
}

fn gesture_signature(el Element) string {
	button_behavior := el.kind == .view && el.button_behavior
	has_gesture := button_behavior || el.long_press || el.swipe_left
	return '${has_gesture && element_action_id(el).len > 0}:${button_behavior}:${el.long_press}:${el.swipe_left}'
}

fn attach_view_gestures(native View, id string, button_behavior bool, long_press bool, swipe_left bool) {
	if id.len == 0 {
		return
	}
	g_action_ids[u64(native)] = id
	if button_behavior {
		g_button_behavior_views[u64(native)] = true
		add_view_tap_target(native, g_button_handler)
		macos.set_associated_object(native, assoc_handler_key(), g_button_handler,
			macos.assoc_retain_nonatomic)
	}
	if long_press {
		add_long_press_target(native, g_long_press_handler)
		macos.set_associated_object(native, assoc_long_handler_key(), g_long_press_handler, macos.assoc_retain_nonatomic)
	}
	if swipe_left {
		add_swipe_left_target(native, g_swipe_handler)
		macos.set_associated_object(native, assoc_swipe_handler_key(), g_swipe_handler, macos.assoc_retain_nonatomic)
	}
}

fn render_children(parent View, children []Element, parent_key string, mut active map[string]bool) {
	for index, child in children {
		native := render_element(parent, child, reconciliation_child_key(parent_key, index, child), mut active)
		if child.kind == .screen {
			continue
		}
		// UIKit moves an existing child to the end, reconciling visual and hit-test order.
		macos.msg_void1(parent, 'addSubview:', native)
	}
}

fn native_create_element(el Element) View {
	return match el.kind {
		.screen { View(unsafe { nil }) }
		.view, .opengl { new_native_view(el.frame, el.box, el.button_behavior) }
		.scroll { new_scroll_view(el.frame, el.box) }
		.label {
			new_label_view(el.frame, el.text, el.text_style.color, el.text_style.size, el.text_style.bold, align_value(el.text_style.align), el.text_style.lines, el.text_style.valign, label_needs_container(el))
		}
		.image { new_image_view(el.frame, el.image_path, el.rotation, el.text_style.color) }
		.button {
			new_button_view(el.frame, el.text, el.box, el.text_style.color, el.text_style.size, el.text_style.bold, el.text_style.lines)
		}
		.checkbox { new_checkbox_view(el) }
		.switch_control { new_switch_control_view(el) }
		.toggle_button { new_toggle_button_view(el) }
		.dropdown { new_dropdown_view(el) }
		.text_field {
			field := new_text_field_view(el.frame, el.placeholder, el.text, el.box, el.text_style.color, el.text_style.size, el.keyboard, el.secure)
			update_text_field_view(field, el.frame, el.placeholder, el.text, el.box, el.text_style.color, el.text_style.size, el.keyboard, el.secure, el.autocorrect, true, el.padding_left, el.readonly, el.enabled)
			field
		}
		.text_area { new_text_area_view(el) }
		.slider { new_slider_view(el) }
	}
}

fn native_update_element(native View, el Element, declared_text_changed bool) {
	match el.kind {
		.screen {}
		.view, .opengl {
			macos.msg_void_rect(native, 'setFrame:', native_rect(el.frame))
			set_box_background(native, el.box)
			set_box_corners(native, el.box)
		}
		.scroll {
			macos.msg_void_rect(native, 'setFrame:', native_rect(el.frame))
			set_box_background(native, el.box)
			set_corner_radius(native, el.box.radius)
		}
		.label {
			update_label_view(native, el.frame, el.text, el.text_style.color, el.text_style.size, el.text_style.bold, align_value(el.text_style.align), el.text_style.lines, el.text_style.valign, label_needs_container(el))
		}
		.image {
			update_image_view(native, el.frame, el.image_path, el.rotation, el.text_style.color)
		}
		.button {
			update_button_view(native, el.frame, el.text, el.box, el.text_style.color, el.text_style.size, el.text_style.bold, el.text_style.lines)
		}
		.checkbox { update_checkbox_view(native, el) }
		.switch_control { update_switch_control_view(native, el) }
		.toggle_button { update_toggle_button_view(native, el) }
		.dropdown { update_dropdown_view(native, el, declared_text_changed) }
		.text_field {
			update_text_field_view(native, el.frame, el.placeholder, el.text, el.box, el.text_style.color, el.text_style.size, el.keyboard, el.secure, el.autocorrect, declared_text_changed, el.padding_left, el.readonly, el.enabled)
		}
		.text_area { update_text_area_view(native, el, declared_text_changed) }
		.slider { update_slider_view(native, el) }
	}
}

fn reparent_direct_children(key string, new_parent View) {
	prefix := key + '/'
	for child_key_, child in g_nodes {
		if child_key_.starts_with(prefix) && !child_key_[prefix.len..].contains('/') {
			macos.msg_void1(new_parent, 'addSubview:', child)
		}
	}
}

fn forget_descendant_nodes(key string) {
	prefix := key + '/'
	mut descendants := []string{}
	for child_key_, _ in g_nodes {
		if child_key_.starts_with(prefix) {
			descendants << child_key_
		}
	}
	for child_key_ in descendants {
		child := g_nodes[child_key_] or { continue }
		g_action_ids.delete(u64(child))
		g_text_change_ids.delete(u64(child))
		g_text_submit_ids.delete(u64(child))
		g_text_area_ids.delete(u64(child))
		g_slider_specs.delete(u64(child))
		g_toggle_controls.delete(u64(child))
		g_toggle_groups.delete(u64(child))
		g_toggle_allow_no_selection.delete(u64(child))
		g_toggle_ids.delete(u64(child))
		g_toggle_views.delete(u64(child))
		g_view_translation_x.delete(voidptr(child))
		g_nodes.delete(child_key_)
		g_node_kinds.delete(child_key_)
		g_node_gestures.delete(child_key_)
		g_node_label_boxed.delete(child_key_)
		g_node_declared_text.delete(child_key_)
	}
}

fn register_native_handlers(native View, el Element) {
	pointer := u64(native)
	action_id := element_action_id(el)
	if action_id.len > 0 && el.kind in [.view, .button]
		&& (el.button_behavior || el.long_press || el.swipe_left) {
		g_action_ids[pointer] = action_id
		if el.kind == .view && el.button_behavior {
			g_button_behavior_views[pointer] = true
		}
	}
	if el.kind == .slider {
		remove_control_target_action(native, g_button_handler, 'handleTap:', 131072)
		g_slider_specs[pointer] = slider_spec(el)
		if action_id.len > 0 {
			g_action_ids[pointer] = action_id
			add_control_target_action(native, g_button_handler, 'handleTap:', 131072)
			macos.set_associated_object(native, assoc_handler_key(), g_button_handler, macos.assoc_retain_nonatomic)
		} else {
			macos.set_associated_object(native, assoc_handler_key(), View(unsafe { nil }), macos.assoc_retain_nonatomic)
		}
	} else if el.kind == .switch_control {
		remove_control_target_action(native, g_button_handler, 'handleTap:', 131072)
		if action_id.len > 0 {
			g_action_ids[pointer] = action_id
			add_control_target_action(native, g_button_handler, 'handleTap:', 131072)
			macos.set_associated_object(native, assoc_handler_key(), g_button_handler, macos.assoc_retain_nonatomic)
		} else {
			macos.set_associated_object(native, assoc_handler_key(), View(unsafe { nil }), macos.assoc_retain_nonatomic)
		}
	} else if el.kind in [.button, .checkbox, .toggle_button] {
		remove_control_target_action(native, g_button_handler, 'handleTap:', 64)
		if el.kind == .toggle_button {
			g_toggle_controls[pointer] = true
			g_toggle_groups[pointer] = el.toggle_group
			g_toggle_allow_no_selection[pointer] = el.toggle_allow_no_selection
			g_toggle_ids[pointer] = el.id
			g_toggle_views[pointer] = native
			if macos.msg_bool(native, 'isSelected') {
				release_ios_toggle_group(pointer)
			}
		}
		if action_id.len > 0 || el.kind == .toggle_button {
			if action_id.len > 0 {
				g_action_ids[pointer] = action_id
			}
			add_button_target(native, g_button_handler)
			macos.set_associated_object(native, assoc_handler_key(), g_button_handler, macos.assoc_retain_nonatomic)
		} else {
			macos.set_associated_object(native, assoc_handler_key(), View(unsafe { nil }), macos.assoc_retain_nonatomic)
		}
	} else if el.kind == .dropdown {
		remove_control_target_action(native, g_button_handler, 'handleTap:', 64)
		if action_id.len > 0 {
			g_action_ids[pointer] = action_id
			add_button_target(native, g_button_handler)
			macos.set_associated_object(native, assoc_handler_key(), g_button_handler, macos.assoc_retain_nonatomic)
		} else {
			macos.set_associated_object(native, assoc_handler_key(), View(unsafe { nil }), macos.assoc_retain_nonatomic)
		}
	} else if el.kind == .text_field {
		remove_control_target_action(native, g_button_handler, 'handleTextChange:', 131072)
		remove_control_target_action(native, g_button_handler, 'handleTextSubmit:', 524288)
		if el.emit_change && action_id.len > 0 {
			g_text_change_ids[pointer] = action_id
			add_control_target_action(native, g_button_handler, 'handleTextChange:', 131072)
		}
		if el.submit_id.len > 0 {
			g_text_submit_ids[pointer] = el.submit_id
			add_control_target_action(native, g_button_handler, 'handleTextSubmit:', 524288)
		}
		if (el.emit_change && action_id.len > 0) || el.submit_id.len > 0 {
			macos.set_associated_object(native, assoc_handler_key(), g_button_handler, macos.assoc_retain_nonatomic)
		} else {
			macos.set_associated_object(native, assoc_handler_key(), View(unsafe { nil }), macos.assoc_retain_nonatomic)
		}
	} else if el.kind == .text_area {
		if action_id.len > 0 {
			g_text_area_ids[pointer] = action_id
			macos.msg_void1(native, 'setDelegate:', g_button_handler)
		} else {
			macos.msg_void1(native, 'setDelegate:', View(unsafe { nil }))
		}
	}
}

fn render_element(parent View, el Element, key string, mut active map[string]bool) View {
	active[key] = true
	if el.kind == .screen {
		set_box_background(parent, el.box)
		render_children(parent, el.children, key, mut active)
		return parent
	}
	mut native := g_nodes[key] or { View(unsafe { nil }) }
	existing_kind := g_node_kinds[key] or { Kind.screen }
	old_gestures := g_node_gestures[key] or { '' }
	new_gestures := gesture_signature(el)
	gesture_changed := existing_kind == el.kind && el.kind in [.view, .button]
		&& old_gestures != new_gestures
	// Whether a label is held in a view is decided when it is made, so gaining or
	// losing a border, a tooltip or a menu has to make it again. Reusing it would
	// leave the backend sending setText: to a plain view, which it cannot answer.
	label_boxed_changed := el.kind == .label && existing_kind == .label
		&& (g_node_label_boxed[key] or { false }) != label_needs_container(el)
	created := native == unsafe { nil } || existing_kind != el.kind || gesture_changed
		|| label_boxed_changed
	declared_text_changed := key !in g_node_declared_text || (g_node_declared_text[key] or { '' }) != el.text
	if created {
		old_native := native
		can_reparent := old_native != unsafe { nil } && existing_kind in [.view, .scroll]
			&& el.kind in [.view, .scroll]
		native = native_create_element(el)
		g_nodes[key] = native
		g_node_kinds[key] = el.kind
		g_node_gestures[key] = new_gestures
		g_node_label_boxed[key] = label_needs_container(el)
		macos.msg_void1(parent, 'addSubview:', native)
		if can_reparent {
			reparent_direct_children(key, native)
		} else if old_native != unsafe { nil } {
			forget_descendant_nodes(key)
		}
		macos.release(native)
		if old_native != unsafe { nil } {
			g_view_translation_x.delete(voidptr(old_native))
			macos.msg_void(old_native, 'removeFromSuperview')
		}
		if (el.kind == .view && el.button_behavior) || el.long_press || el.swipe_left {
			attach_view_gestures(native, element_action_id(el), el.kind == .view
				&& el.button_behavior, el.long_press, el.swipe_left)
		}
	} else {
		native_update_element(native, el, declared_text_changed)
	}
	border_box := if el.kind == .toggle_button && el.checked {
		el.toggle_down_box
	} else {
		el.box
	}
	set_box_borders(native, border_box)
	if el.kind == .view {
		set_view_shape(native, el)
	}

	match el.kind {
		.screen {}
		.view { render_children(native, el.children, key, mut active) }
		.scroll {
			render_children(native, el.children, key, mut active)
			mut content_h := f64(0)
			for child in el.children {
				bottom := child.frame.y + child.frame.height
				if bottom > content_h {
					content_h = bottom
				}
			}
			// An axis the mode leaves out is held to the frame, so nothing along it scrolls.
			content_w := scroll_content_width(el.children)
			width := if el.scroll_mode != .vertical_only && content_w > el.frame.width {
				content_w
			} else {
				el.frame.width
			}
			height := if el.scroll_mode != .horizontal_only {
				content_h + 16
			} else {
				el.frame.height
			}
			macos.msg_void_rect(native, 'setContentSize:', macos.rect(width, height, 0, 0))
			macos.msg_void_bool(native, 'setAlwaysBounceVertical:', el.scroll_mode != .horizontal_only)
			// Where the view should be: where it is, or where it was before it was
			// rebuilt. A view that is kept keeps its offset through a change of mode, and
			// shrinking its content does not bring it back, so the part of either along an
			// axis the mode no longer scrolls is dropped here.
			current := scroll_content_offset(native)
			mut wanted_x := current.x
			mut wanted_y := current.y
			if el.id.len > 0 {
				if created && el.id in g_scroll_offsets {
					wanted_x = g_scroll_offsets_x[el.id] or { 0.0 }
					wanted_y = g_scroll_offsets[el.id]
				}
				g_scroll_ids[el.id] = true
				if pending := g_scroll_pending[el.id] {
					g_scroll_pending.delete(el.id)
					wanted_y = clamp_scroll_offset(pending, height, el.frame.height)
				}
			}
			offset_x, offset_y := scroll_mode_offset(el.scroll_mode, wanted_x, wanted_y)
			if offset_x != current.x || offset_y != current.y {
				set_scroll_content_offset(native, offset_x, offset_y)
			}
		}
		else {}
	}

	register_native_handlers(native, el)
	native_apply_common_view_state(native, el.hidden, el.enabled, el.accessibility_role, el.accessibility_label, el.accessibility_value)
	if el.id.len > 0 {
		remember(el.id, native)
		g_view_kinds[el.id] = el.kind
		if el.kind == .label {
			g_label_places[el.id] = LabelPlacement{
				frame:  el.frame
				lines:  el.text_style.lines
				valign: el.text_style.valign
				boxed:  label_needs_container(el)
			}
		}
	}
	g_node_declared_text[key] = el.text
	return native
}

fn remove_stale_nodes(active map[string]bool) {
	mut stale := []string{}
	mut stale_set := map[string]bool{}
	for key, _ in g_nodes {
		if key !in active {
			stale << key
			stale_set[key] = true
		}
	}
	for key in stale {
		native := g_nodes[key] or { continue }
		if !node_has_ancestor_in_set(key, stale_set) {
			macos.msg_void(native, 'removeFromSuperview')
		}
		g_action_ids.delete(u64(native))
		g_text_change_ids.delete(u64(native))
		g_text_submit_ids.delete(u64(native))
		g_text_area_ids.delete(u64(native))
		g_slider_specs.delete(u64(native))
		g_toggle_controls.delete(u64(native))
		g_toggle_groups.delete(u64(native))
		g_toggle_allow_no_selection.delete(u64(native))
		g_toggle_ids.delete(u64(native))
		g_toggle_views.delete(u64(native))
		g_view_translation_x.delete(voidptr(native))
		g_nodes.delete(key)
		g_node_kinds.delete(key)
		g_node_gestures.delete(key)
		g_node_label_boxed.delete(key)
		g_node_declared_text.delete(key)
	}
}

fn node_has_ancestor_in_set(key string, keys map[string]bool) bool {
	mut ancestor := key
	for {
		separator := ancestor.last_index('/') or { return false }
		ancestor = ancestor[..separator]
		if ancestor in keys {
			return true
		}
	}
	return false
}

// ── App lifecycle ──────────────────────────────────────────────────

@[export: 'vui_app_did_finish_launching']
fn vui_app_did_finish_launching(self voidptr, _cmd voidptr, _application voidptr, _launch_options voidptr) bool {
	// With a scene manifest the window waits for its scene (vui_scene_will_connect).
	manifest := macos.msg_id1(macos.msg_id(macos.get_class('NSBundle'), 'mainBundle'), 'objectForInfoDictionaryKey:',
		macos.nsstring('UIApplicationSceneManifest'))
	if manifest != unsafe { nil } {
		return true
	}
	b := bounds()
	window := macos.msg_id_rect(macos.alloc('UIWindow'), 'initWithFrame:', macos.rect(b.x,
		b.y, b.width, b.height))
	show_root_window(window)
	macos.set_associated_object(View(self), assoc_window_key(), g_window, macos.assoc_retain_nonatomic)
	return true
}

// vui_app_scene_configuration hands every new scene to VuiSceneDelegate, so
// an Info.plist scene manifest needs no delegate class of its own.
@[export: 'vui_app_scene_configuration']
fn vui_app_scene_configuration(_self voidptr, _cmd voidptr, _application voidptr, session voidptr, _options voidptr) voidptr {
	config := macos.msg_id2(macos.alloc('UISceneConfiguration'), 'initWithName:sessionRole:',
		macos.nsstring('Default'), macos.msg_id(View(session), 'role'))
	macos.msg_void1(config, 'setDelegateClass:', View(macos.get_class('VuiSceneDelegate')))
	return macos.msg_id(config, 'autorelease')
}

@[export: 'vui_scene_will_connect']
fn vui_scene_will_connect(self voidptr, _cmd voidptr, scene voidptr, _session voidptr, _options voidptr) {
	if g_window != unsafe { nil } {
		return
	}
	window := macos.msg_id1(macos.alloc('UIWindow'), 'initWithWindowScene:', View(scene))
	show_root_window(window)
	macos.set_associated_object(View(self), assoc_window_key(), g_window, macos.assoc_retain_nonatomic)
}

@[export: 'vui_scene_window']
fn vui_scene_window(_self voidptr, _cmd voidptr) voidptr {
	return g_window
}

fn show_root_window(window View) {
	g_window = window
	g_root_vc = macos.msg_id(macos.alloc('UIViewController'), 'init')
	g_root_view = macos.msg_id(g_root_vc, 'view')
	if g_button_handler == unsafe { nil } {
		g_button_handler = macos.msg_id(macos.alloc('VuiButtonHandler'), 'init')
	}
	if g_long_press_handler == unsafe { nil } {
		g_long_press_handler = macos.msg_id(macos.alloc('VuiLongPressHandler'), 'init')
	}
	if g_swipe_handler == unsafe { nil } {
		g_swipe_handler = macos.msg_id(macos.alloc('VuiSwipeHandler'), 'init')
	}
	macos.msg_void1(g_window, 'setRootViewController:', g_root_vc)
	macos.msg_void(g_window, 'makeKeyAndVisible')
	refresh()
}

// ── Event handlers ─────────────────────────────────────────────────

@[export: 'vui_button_tap']
fn vui_button_tap(_self voidptr, _cmd voidptr, sender voidptr) {
	pointer := u64(sender)
	if g_toggle_controls[pointer] or { false } {
		commit_ios_toggle_button(pointer, View(sender))
	}
	if spec := g_slider_specs[pointer] {
		native_snap_slider_value(View(sender), spec)
	}
	if voidptr(g_event_handler) == unsafe { nil } {
		return
	}
	id := g_action_ids[pointer] or { return }
	g_event_handler(id)
}

@[export: 'vui_view_tap']
fn vui_view_tap(_self voidptr, _cmd voidptr, sender voidptr) {
	gesture := View(sender)
	captured := macos.get_associated_object(gesture, assoc_view_tap_action_key())
	captured_id := if objc_is_nil(captured) { '' } else { macos.utf8_string(captured) }
	macos.set_associated_object(gesture, assoc_view_tap_action_key(), objc_nil(),
		macos.assoc_retain_nonatomic)
	if gesture_state(gesture) != gesture_state_ended || captured_id.len == 0
		|| voidptr(g_event_handler) == unsafe { nil } {
		return
	}
	view := gesture_view(gesture)
	pointer := u64(view)
	current_id := g_action_ids[pointer] or { '' }
	view_bounds := macos.msg_rect(view, 'bounds')
	location := gesture_location(gesture, view)
	inside := location.x >= view_bounds.x && location.x <= view_bounds.x + view_bounds.width
		&& location.y >= view_bounds.y && location.y <= view_bounds.y + view_bounds.height
	action := ios_button_behavior_release_action(captured_id, current_id,
		g_button_behavior_views[pointer] or { false },
		macos.msg_bool(view, 'isUserInteractionEnabled'), macos.msg_bool(view, 'isHidden'),
		inside)
	if action.len == 0 {
		return
	}
	g_event_handler(action)
}

fn ios_button_behavior_release_action(captured string, current string, registered bool, enabled bool, hidden bool, inside bool) string {
	if captured.len > 0 && current.len > 0 && registered && enabled && !hidden && inside {
		return captured
	}
	return ''
}

fn ios_button_behavior_capture_action(captured string, current string, active_touches u64, accepted bool) string {
	if active_touches > 0 {
		return captured
	}
	return if accepted { current } else { '' }
}

@[export: 'vui_view_tap_should_receive']
fn vui_view_tap_should_receive(_self voidptr, _cmd voidptr, sender voidptr, touch voidptr) bool {
	gesture := View(sender)
	active_touches := macos.msg_u64(gesture, 'numberOfTouches')
	owner := gesture_view(gesture)
	mut accepted := true
	mut target := macos.msg_id(View(touch), 'view')
	for target != unsafe { nil } && target != owner {
		if darwin_msg_bool_id(target, 'isKindOfClass:', macos.get_class('UIControl'))
			|| darwin_msg_bool_id(target, 'isKindOfClass:', macos.get_class('UIScrollView'))
			|| (g_button_behavior_views[u64(target)] or { false }) {
			accepted = false
			break
		}
		target = macos.msg_id(target, 'superview')
	}
	pointer := u64(owner)
	id := g_action_ids[pointer] or { '' }
	if id.len == 0 || !(g_button_behavior_views[pointer] or { false }) {
		accepted = false
	}
	stored := macos.get_associated_object(gesture, assoc_view_tap_action_key())
	captured := if objc_is_nil(stored) { '' } else { macos.utf8_string(stored) }
	next := ios_button_behavior_capture_action(captured, id, active_touches, accepted)
	value := if next.len == 0 { objc_nil() } else { macos.nsstring(next) }
	macos.set_associated_object(gesture, assoc_view_tap_action_key(), value,
		macos.assoc_retain_nonatomic)
	return accepted
}

@[export: 'vui_button_behavior_accessibility_activate']
fn vui_button_behavior_accessibility_activate(self voidptr, _cmd voidptr) bool {
	if voidptr(g_event_handler) == unsafe { nil }
		|| !macos.msg_bool(View(self), 'isUserInteractionEnabled')
		|| macos.msg_bool(View(self), 'isHidden') {
		return false
	}
	id := g_action_ids[u64(self)] or { return false }
	g_event_handler(id)
	return true
}

@[export: 'vui_request_refresh']
fn vui_request_refresh(_self voidptr, _cmd voidptr, _sender voidptr) {
	refresh()
}

@[export: 'vui_text_field_changed']
fn vui_text_field_changed(_self voidptr, _cmd voidptr, sender voidptr) {
	if voidptr(g_event_handler) == unsafe { nil } {
		return
	}
	id := g_text_change_ids[u64(sender)] or { return }
	g_event_handler(id)
}

@[export: 'vui_text_field_submitted']
fn vui_text_field_submitted(_self voidptr, _cmd voidptr, sender voidptr) {
	if voidptr(g_event_handler) == unsafe { nil } {
		return
	}
	id := g_text_submit_ids[u64(sender)] or { return }
	g_event_handler(id)
}

@[export: 'vui_text_view_changed']
fn vui_text_view_changed(_self voidptr, _cmd voidptr, sender voidptr) {
	if voidptr(g_event_handler) == unsafe { nil } {
		return
	}
	id := g_text_area_ids[u64(sender)] or { return }
	g_event_handler(id)
}

@[export: 'vui_button_long_press']
fn vui_button_long_press(_self voidptr, _cmd voidptr, sender voidptr) {
	if voidptr(g_event_handler) == unsafe { nil } {
		return
	}
	if gesture_state(View(sender)) != gesture_state_began {
		return
	}
	view := gesture_view(View(sender))
	id := g_action_ids[u64(view)] or { return }
	g_event_handler('long:' + id)
}

@[export: 'vui_swipe_left']
fn vui_swipe_left(_self voidptr, _cmd voidptr, sender voidptr) {
	if voidptr(g_event_handler) == unsafe { nil } {
		return
	}
	gesture := View(sender)
	view := gesture_view(gesture)
	id := g_action_ids[u64(view)] or { return }
	state := gesture_state(gesture)
	x := pan_translation_x(gesture, view)
	if state == gesture_state_began || state == gesture_state_changed {
		mut shift := x
		if shift > 0 {
			shift = 0
		}
		if shift < -swipe_max_translation {
			shift = -swipe_max_translation
		}
		set_view_translation_x(view, shift)
		return
	}
	if state == gesture_state_ended {
		if x < -swipe_delete_threshold {
			set_view_translation_x(view, -swipe_max_translation)
			g_event_handler('swipe_left:' + id)
		} else {
			set_view_translation_x(view, 0)
		}
		return
	}
	if state == gesture_state_cancelled || state == gesture_state_failed {
		set_view_translation_x(view, 0)
		return
	}
	set_view_translation_x(view, 0)
}

@[export: 'vui_swipe_should_begin']
fn vui_swipe_should_begin(_self voidptr, _cmd voidptr, sender voidptr) bool {
	gesture := View(sender)
	view := gesture_view(gesture)
	tx := pan_translation_x(gesture, view)
	ty := pan_translation_y(gesture, view)
	vx := pan_velocity_x(gesture, view)
	vy := pan_velocity_y(gesture, view)
	abs_tx := if tx < 0 { -tx } else { tx }
	abs_ty := if ty < 0 { -ty } else { ty }
	abs_vx := if vx < 0 { -vx } else { vx }
	abs_vy := if vy < 0 { -vy } else { vy }
	return (tx < 0 && abs_tx > abs_ty) || (vx < 0 && abs_vx > abs_vy)
}

@[export: 'vui_swipe_should_recognize_simultaneously']
fn vui_swipe_should_recognize_simultaneously(_self voidptr, _cmd voidptr, _sender voidptr, _other voidptr) bool {
	return true
}
