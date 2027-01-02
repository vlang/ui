module ui

pub type BuildFn = fn () Element

pub type EventFn = fn (string)

// GlSurfaceFn renders into an `opengl` element's texture. It runs before every
// frame, for the elements drawn in the previous frame; gl_surface.v carries the
// full contract. frame is in logical units; multiply by scale for framebuffer
// pixels. height is the window height in logical units, for flipping to OpenGL's
// bottom-left origin.
pub type GlSurfaceFn = fn (id string, frame Rect, scale f64, height f64)

// KeyFn receives normalized key strings: 'up', 'forward_delete', 'tab',
// 'cmd+shift+r', 'f5', or text-view commands like 'text:editor:backspace'
// and 'text:editor:line_break'.
pub type KeyFn = fn (string)

// KeyEventFn receives a layout-independent physical key plus the active
// modifiers. It complements KeyFn, which remains available for callers that
// prefer normalized shortcut strings.
pub type KeyEventFn = fn (KeyEvent)

// KeyCode names the physical key positions shared by UI's desktop backends.
// Printable values follow the conventional US key labels; the active keyboard
// layout affects inserted text, but never changes this code.
pub enum KeyCode {
	invalid            = 0
	space              = 32
	apostrophe         = 39
	comma              = 44
	minus              = 45
	period             = 46
	slash              = 47
	_0                 = 48
	_1                 = 49
	_2                 = 50
	_3                 = 51
	_4                 = 52
	_5                 = 53
	_6                 = 54
	_7                 = 55
	_8                 = 56
	_9                 = 57
	semicolon          = 59
	equal              = 61
	a                  = 65
	b                  = 66
	c                  = 67
	d                  = 68
	e                  = 69
	f                  = 70
	g                  = 71
	h                  = 72
	i                  = 73
	j                  = 74
	k                  = 75
	l                  = 76
	m                  = 77
	n                  = 78
	o                  = 79
	p                  = 80
	q                  = 81
	r                  = 82
	s                  = 83
	t                  = 84
	u                  = 85
	v                  = 86
	w                  = 87
	x                  = 88
	y                  = 89
	z                  = 90
	left_bracket       = 91
	backslash          = 92
	right_bracket      = 93
	grave_accent       = 96
	world_1            = 161
	world_2            = 162
	escape             = 256
	enter              = 257
	tab                = 258
	backspace          = 259
	insert             = 260
	delete             = 261
	right              = 262
	left               = 263
	down               = 264
	up                 = 265
	page_up            = 266
	page_down          = 267
	home               = 268
	end                = 269
	caps_lock          = 280
	scroll_lock        = 281
	num_lock           = 282
	print_screen       = 283
	pause              = 284
	f1                 = 290
	f2                 = 291
	f3                 = 292
	f4                 = 293
	f5                 = 294
	f6                 = 295
	f7                 = 296
	f8                 = 297
	f9                 = 298
	f10                = 299
	f11                = 300
	f12                = 301
	f13                = 302
	f14                = 303
	f15                = 304
	f16                = 305
	f17                = 306
	f18                = 307
	f19                = 308
	f20                = 309
	f21                = 310
	f22                = 311
	f23                = 312
	f24                = 313
	f25                = 314
	kp_0               = 320
	kp_1               = 321
	kp_2               = 322
	kp_3               = 323
	kp_4               = 324
	kp_5               = 325
	kp_6               = 326
	kp_7               = 327
	kp_8               = 328
	kp_9               = 329
	kp_decimal         = 330
	kp_divide          = 331
	kp_multiply        = 332
	kp_subtract        = 333
	kp_add             = 334
	kp_enter           = 335
	kp_equal           = 336
	left_shift         = 340
	left_control       = 341
	left_alt           = 342
	left_super         = 343
	right_shift        = 344
	right_control      = 345
	right_alt          = 346
	right_super        = 347
	menu               = 348
	media_play_pause   = 349
	media_stop         = 350
	media_next         = 351
	media_previous     = 352
	media_rewind       = 353
	media_fast_forward = 354
}

pub struct KeyEvent {
pub:
	code   KeyCode
	shift  bool
	ctrl   bool
	alt    bool
	cmd    bool
	repeat bool // an autorepeat of a key that is still held
}

// name returns the normalized key name used by the legacy KeyFn callback.
pub fn (code KeyCode) name() string {
	return match code {
		.invalid { '' }
		.world_1, .world_2 { '' }
		.space { 'space' }
		.apostrophe { "'" }
		.comma { ',' }
		.minus { '-' }
		.period { '.' }
		.slash { '/' }
		._0, ._1, ._2, ._3, ._4, ._5, ._6, ._7, ._8, ._9 { code.str()[1..] }
		.semicolon { ';' }
		.equal { '=' }
		.left_bracket { '[' }
		.backslash { '\\' }
		.right_bracket { ']' }
		.grave_accent { '`' }
		.delete { 'forward_delete' }
		.kp_0, .kp_1, .kp_2, .kp_3, .kp_4, .kp_5, .kp_6, .kp_7, .kp_8, .kp_9 {
			code.str()[3..]
		}
		.kp_decimal { '.' }
		.kp_divide { '/' }
		.kp_multiply { '*' }
		.kp_subtract { '-' }
		.kp_add { '+' }
		.kp_enter { 'enter' }
		.kp_equal { '=' }
		else { code.str() }
	}
}

// ScrollFn receives the id of the Scroll element whose position changed.
pub type ScrollFn = fn (string)

// DropFn receives file URLs and/or plain text dropped on the application
// window, plus the pointer location in root-view coordinates.
pub type DropFn = fn (DropEvent)

// PointerMoveFn receives the pointer position, in logical units, on every move.
pub type PointerMoveFn = fn (x f64, y f64)

// MouseButtonFn reports raw mouse button transitions in window points:
// button 0 left, 1 right, 2 middle; down true on press, false on release.
pub type MouseButtonFn = fn (button int, down bool, x f64, y f64)

// WheelFn reports raw wheel deltas before any scroll element sees them.
pub type WheelFn = fn (dx f64, dy f64)

// ImeEventKind identifies the phase of an Input Method Editor (IME) composition update.
pub enum ImeEventKind {
	preedit
	commit
	clear
}

// ImeEvent carries IME composition updates from the platform backend.
pub struct ImeEvent {
pub:
	kind   ImeEventKind
	text   string
	cursor int
	length int
}

// ImeFn receives IME preedit, commit, or clear updates for the active window.
pub type ImeFn = fn (ImeEvent)

// WindowReadyFn receives the main window's native handle once the window has
// been created and shown, before the event loop starts. It lets an embedder
// (e.g. a webview child) attach to the window. Each backend has built its
// screen once by the time the hook fires, so an embedder whose state the
// screen builder reads must set it up before calling run_window. The hook
// receives nil where embedding is not supported: the custom renderer and
// Linux.
pub type WindowReadyFn = fn (handle voidptr)

// WindowResizeFn receives the main window's client size whenever it changes,
// so an embedder can resize its child (e.g. a webview) to match. ui never
// manages the child itself. The hook does not fire for the initial window
// size: create and size the child in the on_window_ready callback instead.
//
//   - Windows: client size in physical pixels. The hook also fires with 0x0
//     while the window is minimized, then with the real size again on
//     restore.
//   - macOS: content size in AppKit points, not pixels; the two differ on
//     Retina displays.
//   - Immediate renderer (Linux, Android, and the custom renderer on every
//     platform): never fires, because there is no native child to size.
pub type WindowResizeFn = fn (width int, height int)

pub struct DropEvent {
pub:
	paths []string
	text  string
	x     f64
	y     f64
}

pub enum Align {
	left
	center
	right
}

// Where a label's text sits in a frame taller than the text itself. Both backends
// draw from the top by default, which is what a label sized to its own text wants;
// a label given a box — a table cell, a caption panel — usually wants otherwise.
pub enum VAlign {
	top
	middle
	bottom
}

// ScrollMode names the axes a Scroll element scrolls along, after vlang/gui's
// setting of the same name. Content past the edge of an axis the mode leaves
// out is clipped, which is why vertical_only, the behaviour Scroll always had,
// stays the default.
pub enum ScrollMode {
	vertical_only
	horizontal_only
	both
}

// scroll_mode reads a ScrollMode from its VML spelling.
pub fn scroll_mode(value string) !ScrollMode {
	return match value {
		'', 'vertical_only', 'vertical' { .vertical_only }
		'horizontal_only', 'horizontal' { .horizontal_only }
		'both' { .both }
		else {
			return error('unknown scroll mode `${value}`')
		}
	}
}

pub enum Kind {
	screen
	view
	label
	image
	button
	checkbox
	dropdown
	text_field
	text_area
	scroll
	slider
	switch_control
	toggle_button
	opengl
}

// MenuEntry is one right-click context menu item attached to an element.
pub struct MenuEntry {
pub:
	id    string
	title string
}

pub struct Rect {
pub:
	x      f64
	y      f64
	width  f64
	height f64
}

pub struct TextStyle {
pub:
	color              u32 = 0x111111
	background_color   u32
	size               f64 = 15.0
	font_family        string
	bold               bool
	italic             bool
	underline          bool
	strikethrough      bool
	shadow             bool
	outline            bool
	vertical_align     string
	link               string
	align              Align
	valign             VAlign = .middle
	head_indent        f64
	first_line_indent  f64
	hyphenation_factor f64
	lines              int = 1 // most lines to wrap onto; 0 wraps as many as the frame shows
}

pub struct TextRun {
pub:
	text  string
	style TextStyle
}

pub enum TextFormat {
	bold
	italic
	underline
	strikethrough
}

pub struct TextFormatState {
pub:
	bold          bool
	italic        bool
	underline     bool
	strikethrough bool
	shadow        bool
	outline       bool
	subscript     bool
	superscript   bool
}

pub struct BoxStyle {
pub:
	bg            u32 = 0xffffff
	radius        f64
	transparent   bool
	border_color  u32
	border_left   f64
	border_top    f64
	border_right  f64
	border_bottom f64
	opacity       f64 = 1.0 // fill opacity, 0 (clear) to 1; borders and children keep theirs
	gradient      Gradient  // with two or more stops, fills the box instead of bg
	shadow        BoxShadow // drop shadow beneath the box; none while its opacity is zero
}

// box_draws_fill is shared by native and custom renderers so every element
// backed by BoxStyle gives transparent the same meaning.
fn box_draws_fill(box BoxStyle) bool {
	return !box.transparent
}

fn box_draws_border(box BoxStyle) bool {
	return box.border_left > 0 || box.border_top > 0 || box.border_right > 0
		|| box.border_bottom > 0
}

// Placing a label's text means sizing the control it draws with to the text, and that
// control is then the wrong thing for anything measured against the label's declared
// frame: a tooltip, a context menu, a border drawn round its edge. Such a label is put
// inside a view covering the frame, which is what the backend holds and decorates,
// while the text moves within it. A label with none of those stays the control itself,
// because a view per label costs a third of a frame in a grid of them.
fn label_needs_container(el Element) bool {
	return el.kind == .label && (el.tooltip.len > 0 || el.menu.len > 0
		|| box_draws_border(el.box))
}

// box_border_width keeps a declared border inside its element. Border widths
// are logical units, just like Rect and corner radii; each backend is
// responsible for mapping those units to its native device scale.
fn box_border_width(width f64, extent f64) f64 {
	if width <= 0 || extent <= 0 {
		return 0
	}
	return if width < extent { width } else { extent }
}

pub struct Element {
pub:
	vector            VectorPath
	button_image_size f64
	// kind is readable from outside the module so a renderer can live in
	// another package: dispatching on it is the first thing any backend does.
	kind         Kind
	id           string // lookup/state identity
	action_id    string // event identity (falls back to id)
	submit_id    string // text_field: optional event id emitted when Return submits
	key          string // stable identity for reconciliation (falls back to child index)
	text         string
	checked      bool // checkbox: declared on/off state
	image_path   string
	tooltip      string
	placeholder  string
	frame        Rect // relative to the parent's top-left; not portable on a root element
	box          BoxStyle
	text_style   TextStyle
	native_style bool // button: let the platform own bezel and interaction styling
	// Transient state supplied by split-process backends so their renderer can
	// paint the caret and selection owned by the input backend.
	focused                   bool
	text_selection            TextSelection
	text_runs                 []TextRun     // text_area: optional rich text style runs
	path                      []PathCommand // view: a vector path drawn in the frame (see `shape`)
	shape_style               ShapeStyle    // view: how `path` is filled and stroked
	keyboard                  int
	emit_change               bool
	long_press                bool
	swipe_left                bool
	readonly                  bool       // text_area: selectable but not editable
	disable_scroll            bool       // text_area, scroll: hide the scrollers (a scroll still scrolls)
	persistent_scrollbars     bool       // scroll: keep a legacy always-visible scroller instead of the auto-fading overlay one
	scroll_mode               ScrollMode // scroll: the axes the content scrolls along
	secure                    bool       // text_field: native password entry
	clickable                 bool       // view/image: emit pointer down/up events
	button_behavior           bool       // view: emit its ordinary action when released like a button
	draggable                 bool       // view/image: emit pointer drag events
	hoverable                 bool       // any element: emit pointer enter/leave events as the pointer moves over it
	rotation                  f64        // image: clockwise degrees
	cursor                    string     // view/image: hover cursor hint
	menu                      []MenuEntry
	children                  []Element
	hidden                    bool
	enabled                   bool = true
	accessibility_role        string
	accessibility_label       string
	accessibility_value       string
	autocorrect               bool = true // native text inputs
	padding_left              f64  = 12.0 // text input content inset
	value                     f64 // slider: current value
	min_value                 f64 // slider: lower range boundary
	max_value                 f64 = 100.0 // slider: upper range boundary
	step                      f64         // slider: zero is continuous
	orientation               Orientation // slider: horizontal or vertical
	padding                   f64 = 16.0 // slider: inset from each end of its track
	value_track               bool // slider: color the track between min and value
	slider_style              SliderStyle
	switch_style              SwitchStyle
	toggle_down_box           BoxStyle
	toggle_down_text_style    TextStyle
	toggle_group              string
	toggle_allow_no_selection bool = true
pub mut:
	// stylesheet hooks (vss): classes participate in `.class` selectors,
	// ignore_stylesheet opts out of the cascade for this element, and
	// stylesheet scopes a parsed sheet to this element's subtree.
	classes           []string
	ignore_stylesheet bool
	stylesheet        Stylesheet
	// vss animation specs (declarations collected by the cascade):
	style_transitions []StyleTransition
	style_animations  []StyleAnimation
mut:
	style_transition_values map[string]string
	style_animation_values  map[string]string
	style_custom_properties map[string]string
}

pub enum BackendSupport {
	unsupported
	partial
	supported
}

// control_support makes backend differences explicit. Partial means the
// control works but lacks some native behavior (for example Android rich text).
pub fn control_support(kind Kind) BackendSupport {
	$if (macos || windows) && ui_custom_rendering ? {
		return match kind {
			.text_area, .dropdown { .partial }
			else { .supported }
		}
	} $else $if macos {
		return .supported
	} $else $if ios {
		return match kind {
			.text_area, .checkbox { .partial }
			else { .supported }
		}
	} $else $if android || linux || freebsd || openbsd || netbsd || dragonfly || solaris {
		return match kind {
			.text_area, .dropdown { .partial }
			else { .supported }
		}
	} $else $if windows {
		return match kind {
			.image, .text_area { .partial }
			else { .supported }
		}
	} $else {
		return .unsupported
	}
}

fn element_action_id(el Element) string {
	return if el.action_id.len > 0 { el.action_id } else { el.id }
}

// reconciliation_child_key encodes user keys so separators inside a key
// cannot alias a nested key path.
fn reconciliation_child_key(parent string, index int, el Element) string {
	suffix := if el.key.len > 0 { 'k:' + el.key.bytes().hex() } else { 'i:' + index.str() }
	return if parent.len == 0 { suffix } else { parent + '/' + suffix }
}

// validate_element_tree rejects ambiguous declarative identity before a
// renderer mutates native state.
pub fn validate_element_tree(root Element) ! {
	mut ids := map[string]bool{}
	mut trail := []int{}
	validate_element_node(root, mut trail, mut ids)!
}

// validate_element_node checks el and its subtree. trail holds the child indices that
// lead to el, so a path is only formatted when an error needs one.
fn validate_element_node(el Element, mut trail []int, mut ids map[string]bool) ! {
	if el.id.len > 0 {
		if el.id in ids {
			return error('duplicate element id `${el.id}` at ${validate_element_path(trail)}')
		}
		ids[el.id] = true
	}
	if el.children.len == 0 {
		return
	}
	mut keys := map[string]bool{}
	for index, child in el.children {
		if child.key.len > 0 {
			if child.key in keys {
				return error('duplicate sibling key `${child.key}` at ${validate_element_path(trail)}')
			}
			keys[child.key] = true
		}
		trail << index
		validate_element_node(child, mut trail, mut ids)!
		trail.delete_last()
	}
}

// validate_element_path formats the path of the element that trail leads to.
fn validate_element_path(trail []int) string {
	mut path := 'root'
	for index in trail {
		path += '/${index}'
	}
	return path
}

pub const keyboard_default = 0
pub const keyboard_decimal = 8
pub const cursor_default = ''
pub const cursor_pointing_hand = 'pointing_hand'
pub const cursor_text = 'text' // the I-beam, over text that can be selected
pub const cursor_resize_nwse = 'resize_nwse'
pub const cursor_resize_nesw = 'resize_nesw'
pub const cursor_resize_ew = 'resize_ew'
pub const cursor_resize_ns = 'resize_ns'
pub const cursor_crosshair = 'crosshair'
pub const cursor_rotate = 'rotate'

pub fn rect(x f64, y f64, width f64, height f64) Rect {
	return Rect{
		x:      x
		y:      y
		width:  width
		height: height
	}
}

fn intersect_rect(a Rect, b Rect) Rect {
	left := if a.x > b.x { a.x } else { b.x }
	top := if a.y > b.y { a.y } else { b.y }
	right_a := a.x + a.width
	right_b := b.x + b.width
	bottom_a := a.y + a.height
	bottom_b := b.y + b.height
	right := if right_a < right_b { right_a } else { right_b }
	bottom := if bottom_a < bottom_b { bottom_a } else { bottom_b }
	return Rect{
		x:      left
		y:      top
		width:  if right > left { right - left } else { 0 }
		height: if bottom > top { bottom - top } else { 0 }
	}
}

// screen fills the window and is meant as the root of a tree. A root screen has
// no origin of its own: its children's frames start at the top-left of the
// content area, which is below the menu bar when that is drawn in the window.
pub fn screen(bg u32, children []Element) Element {
	return Element{
		kind:     .screen
		box:      BoxStyle{
			bg: bg
		}
		children: children
	}
}

// view is a container placed at frame in its parent. Its children's frames are
// relative to the view's own top-left, not to the window.
pub fn view(id string, frame Rect, box_ BoxStyle, children []Element) Element {
	return Element{
		kind:     .view
		id:       id
		frame:    frame
		box:      box_
		children: children
	}
}

// clickable_view is a container that reports pointer down and up on itself,
// for a surface that is not a control but still has to answer a click — the
// body of a window that should come to the front when it is touched, say.
pub fn clickable_view(id string, frame Rect, box_ BoxStyle, children []Element) Element {
	return Element{
		kind:      .view
		id:        id
		frame:     frame
		box:       box_
		clickable: true
		children:  children
	}
}

// button_view is a container with ordinary button activation semantics. Unlike
// clickable_view, which reports raw pointer phases, it emits its action once
// when a press is released inside the view.
pub fn button_view(id string, frame Rect, box_ BoxStyle, children []Element) Element {
	return with_button_behavior(view(id, frame, box_, children))
}

// with_button_behavior turns a composed view into one semantic button without
// discarding its children. Its id is the action unless with_action is applied
// as well. Other element kinds are returned unchanged.
pub fn with_button_behavior(el Element) Element {
	if el.kind != .view {
		return el
	}
	return Element{
		...el
		button_behavior:     true
		accessibility_role:  if el.accessibility_role.len > 0 {
			el.accessibility_role
		} else {
			'button'
		}
		accessibility_label: if el.accessibility_label.len > 0 {
			el.accessibility_label
		} else {
			button_behavior_label(el)
		}
	}
}

fn button_behavior_label(el Element) string {
	if el.text.trim_space().len > 0 {
		return el.text
	}
	for child in el.children {
		if !button_behavior_label_source(child) {
			continue
		}
		if child.accessibility_label.trim_space().len > 0 {
			return child.accessibility_label
		}
		child_label := button_behavior_label(child)
		if child_label.len > 0 {
			return child_label
		}
	}
	return ''
}

fn button_behavior_label_source(el Element) bool {
	if el.hidden {
		return false
	}
	return match el.kind {
		.label { true }
		.view, .image {
			!el.button_behavior && !el.clickable && !el.draggable && !el.long_press
				&& !el.swipe_left && el.menu.len == 0
		}
		else { false }
	}
}

pub fn draggable_view(id string, frame Rect, box_ BoxStyle, children []Element) Element {
	return Element{
		kind:      .view
		id:        id
		frame:     frame
		box:       box_
		draggable: true
		children:  children
	}
}

pub fn draggable_view_with_cursor(id string, frame Rect, box_ BoxStyle, cursor string, children []Element) Element {
	return Element{
		kind:      .view
		id:        id
		frame:     frame
		box:       box_
		draggable: true
		cursor:    cursor
		children:  children
	}
}

pub fn view_with_long_press(id string, frame Rect, box_ BoxStyle, children []Element) Element {
	return Element{
		kind:       .view
		id:         id
		frame:      frame
		box:        box_
		long_press: true
		children:   children
	}
}

pub fn view_with_long_press_and_swipe_left(id string, frame Rect, box_ BoxStyle, children []Element) Element {
	return Element{
		kind:       .view
		id:         id
		frame:      frame
		box:        box_
		long_press: true
		swipe_left: true
		children:   children
	}
}

// scroll is a view whose content scrolls. Its children's frames are relative to
// its top-left at scroll offset zero, and move with the scroll position.
pub fn scroll(id string, frame Rect, bg u32, children []Element) Element {
	return Element{
		kind:     .scroll
		id:       id
		frame:    frame
		box:      BoxStyle{
			bg: bg
		}
		children: children
	}
}

// scroll_persistent behaves like scroll but keeps a legacy, always-visible
// scroller (when the content overflows) rather than the system overlay scroller
// that fades out once scrolling stops. Suited to spreadsheet-style grids where a
// draggable scrollbar should stay on screen.
pub fn scroll_persistent(id string, frame Rect, bg u32, children []Element) Element {
	return Element{
		kind:                  .scroll
		id:                    id
		frame:                 frame
		box:                   BoxStyle{
			bg: bg
		}
		children:              children
		persistent_scrollbars: true
	}
}

// scroll_with_mode is scroll along the axes mode names: sideways for a strip of
// columns wider than its pane, or both ways for a canvas larger than its viewport.
// The content is as wide as its rightmost child reaches.
pub fn scroll_with_mode(id string, frame Rect, bg u32, mode ScrollMode, children []Element) Element {
	return Element{
		kind:        .scroll
		id:          id
		frame:       frame
		box:         BoxStyle{
			bg: bg
		}
		children:    children
		scroll_mode: mode
	}
}

// scroll_mode_offset holds a scroll position to the axes a mode scrolls. Along an axis
// the mode leaves out the position is the start: anything else would keep the content
// shifted with no way to scroll it back.
@[markused]
fn scroll_mode_offset(mode ScrollMode, x f64, y f64) (f64, f64) {
	return if mode == .vertical_only { 0.0 } else { x }, if mode == .horizontal_only {
		0.0
	} else {
		y
	}
}

// scroll_content_width is how far the children of a Scroll element reach to the
// right, which is the width a sideways scroll has to cover. Hidden children take
// no room.
fn scroll_content_width(children []Element) f64 {
	mut width := 0.0
	for child in children {
		if !child.hidden && child.frame.x + child.frame.width > width {
			width = child.frame.x + child.frame.width
		}
	}
	return width
}

pub fn label(id string, text string, frame Rect, style TextStyle) Element {
	return Element{
		kind:       .label
		id:         id
		text:       text
		frame:      frame
		text_style: style
	}
}

pub fn image(id string, path string, frame Rect) Element {
	return Element{
		kind:       .image
		id:         id
		image_path: path
		frame:      frame
	}
}

// opengl reserves a surface for application-rendered GL content. The gg renderer
// draws it from set_gl_surface_texture; native backends draw it as an empty, transparent
// view.
pub fn opengl(id string, frame Rect) Element {
	return Element{
		kind:  .opengl
		id:    id
		frame: frame
		box:   BoxStyle{
			transparent: true
		}
	}
}

pub fn transformed_image(id string, path string, frame Rect, rotation f64, clickable bool) Element {
	return Element{
		kind:       .image
		id:         id
		image_path: path
		frame:      frame
		rotation:   rotation
		clickable:  clickable
	}
}

pub fn transformed_image_with_cursor(id string, path string, frame Rect, rotation f64, clickable bool, cursor string) Element {
	return Element{
		kind:       .image
		id:         id
		image_path: path
		frame:      frame
		rotation:   rotation
		clickable:  clickable
		cursor:     cursor
	}
}

pub fn button(id string, title string, frame Rect, box_ BoxStyle, style TextStyle) Element {
	return Element{
		kind:       .button
		id:         id
		text:       title
		frame:      frame
		box:        box_
		text_style: style
	}
}

// with_native_style lets the platform render a button's standard bezel and
// interaction states. Declared styles remain available to custom renderers.
pub fn with_native_style(el Element) Element {
	return Element{
		...el
		native_style: true
	}
}

// checkbox creates the platform checkbox control. Its id is emitted when the
// user toggles it; rebuild with the updated checked value to retain that state.
pub fn checkbox(id string, title string, checked bool, frame Rect, style TextStyle) Element {
	return Element{
		kind:                .checkbox
		id:                  id
		text:                title
		checked:             checked
		frame:               frame
		box:                 BoxStyle{
			transparent: true
		}
		text_style:          style
		accessibility_role:  'checkbox'
		accessibility_label: title
		accessibility_value: if checked { 'checked' } else { 'unchecked' }
	}
}

pub fn button_with_image(id string, title string, image_name string, frame Rect, box_ BoxStyle, style TextStyle) Element {
	return Element{
		kind:       .button
		id:         id
		text:       title
		image_path: image_name
		frame:      frame
		box:        box_
		text_style: style
	}
}

// with_tooltip adds hover help without changing an element's visible text.
pub fn with_tooltip(el Element, tooltip string) Element {
	return Element{
		...el
		tooltip: tooltip
	}
}

// with_action separates an emitted event name from the element's lookup id.
pub fn with_action(el Element, action_id string) Element {
	return Element{
		...el
		action_id: action_id
	}
}

// with_secure_entry makes a text field use the platform's native password
// control while retaining the field's change and submit bindings.
pub fn with_secure_entry(el Element) Element {
	return Element{
		...el
		secure: true
	}
}

pub fn button_with_long_press(id string, title string, frame Rect, box_ BoxStyle, style TextStyle) Element {
	return Element{
		kind:       .button
		id:         id
		text:       title
		frame:      frame
		box:        box_
		text_style: style
		long_press: true
	}
}

pub fn dropdown(id string, selected string, options []string, frame Rect, box_ BoxStyle, style TextStyle) Element {
	mut entries := []MenuEntry{}
	for option in options {
		entries << MenuEntry{
			id:    option
			title: option
		}
	}
	return Element{
		kind:       .dropdown
		id:         id
		text:       selected
		frame:      frame
		box:        box_
		text_style: style
		menu:       entries
	}
}

pub fn text_field(id string, placeholder string, text string, frame Rect, box_ BoxStyle, style TextStyle, keyboard int) Element {
	return Element{
		kind:        .text_field
		id:          id
		text:        text
		placeholder: placeholder
		frame:       frame
		box:         box_
		text_style:  style
		keyboard:    keyboard
	}
}

// text_area is a multi-line editor (NSTextView on macOS) with native
// wrapping, scrolling, selection, clipboard and undo.
pub fn text_area(id string, text string, frame Rect, box_ BoxStyle, style TextStyle) Element {
	return Element{
		kind:       .text_area
		id:         id
		text:       text
		frame:      frame
		box:        box_
		text_style: style
	}
}

pub fn text_area_without_scroll(id string, text string, frame Rect, box_ BoxStyle, style TextStyle) Element {
	return Element{
		kind:           .text_area
		id:             id
		text:           text
		frame:          frame
		box:            box_
		text_style:     style
		disable_scroll: true
	}
}

pub fn rich_text_area(id string, text string, runs []TextRun, frame Rect, box_ BoxStyle, style TextStyle) Element {
	return Element{
		kind:       .text_area
		id:         id
		text:       text
		frame:      frame
		box:        box_
		text_style: style
		text_runs:  runs
	}
}

pub fn rich_text_area_without_scroll(id string, text string, runs []TextRun, frame Rect, box_ BoxStyle, style TextStyle) Element {
	return Element{
		kind:           .text_area
		id:             id
		text:           text
		frame:          frame
		box:            box_
		text_style:     style
		text_runs:      runs
		disable_scroll: true
	}
}

pub fn text_field_with_change(id string, placeholder string, text string, frame Rect, box_ BoxStyle, style TextStyle, keyboard int) Element {
	return text_field_with_change_and_submit(id, '', placeholder, text, frame, box_, style, keyboard)
}

// text_field_with_submit emits submit_id when Return/Enter is pressed without
// also emitting a live change event for every edit.
pub fn text_field_with_submit(id string, submit_id string, placeholder string, text string, frame Rect, box_ BoxStyle, style TextStyle, keyboard int) Element {
	return Element{
		kind:        .text_field
		id:          id
		submit_id:   submit_id
		text:        text
		placeholder: placeholder
		frame:       frame
		box:         box_
		text_style:  style
		keyboard:    keyboard
	}
}

pub fn text_field_with_change_and_submit(id string, submit_id string, placeholder string, text string, frame Rect, box_ BoxStyle, style TextStyle, keyboard int) Element {
	return Element{
		kind:        .text_field
		id:          id
		submit_id:   submit_id
		text:        text
		placeholder: placeholder
		frame:       frame
		box:         box_
		text_style:  style
		keyboard:    keyboard
		emit_change: true
	}
}

// text_field_display_text preserves the number of Unicode code points while
// keeping secure field contents out of the portable renderer.
fn text_field_display_text(text string, secure bool) string {
	if !secure || text.len == 0 {
		return text
	}
	mut masked := []rune{cap: rune_len(text)}
	for _ in text.runes() {
		masked << `•`
	}
	return masked.string()
}
