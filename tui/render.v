module tui

import encoding.utf8.east_asian
import ui

// default_color selects the terminal's own foreground or background. It lies outside 24-bit
// RGB, so an explicit black stays black.
pub const default_color = u32(0xffffffff)

// wide_tail marks the second column of the two-column rune in the cell before it.
pub const wide_tail = rune(0)

pub struct RenderOptions {
pub:
	width         int = 80
	height        int = 24
	cell_px_w     f64 = 8.0
	cell_px_h     f64 = 16.0
	no_color      bool
	ascii_borders bool
}

pub struct Cell {
pub:
	ch      rune = ` `
	fg      u32  = default_color // The encoders refuse any other value above 0xffffff.
	bg      u32  = default_color
	bold    bool
	reverse bool
}

pub struct Frame {
pub:
	width  int
	height int
	cells  []Cell
}

// cell_at treats missing cells as blank so callers can safely sample frame edges.
// It bounds the row by division, so a huge public width cannot overflow the index.
pub fn (f &Frame) cell_at(x int, y int) Cell {
	if x < 0 || y < 0 || x >= f.width || y >= f.height || x >= f.cells.len
		|| y > (f.cells.len - 1 - x) / f.width {
		return Cell{}
	}
	return f.cells[y * f.width + x]
}

// line_text keeps trailing spaces so a row retains its display width; a wide rune appears once.
pub fn (f &Frame) line_text(y int) string {
	if y < 0 || y >= f.height || f.width <= 0 || y >= f.cells.len / f.width {
		return ''
	}
	start := y * f.width
	return f.cells[start..start + f.width].filter(it.ch != wide_tail).map(it.ch).string()
}

// terminal_cell returns what the encoders show for cell i. Half of a wide rune, or a rune that
// does not fill whole columns on its own, becomes a space so the rest of the row stays aligned.
fn (f &Frame) terminal_cell(i int) Cell {
	cell := f.cells[i]
	x := i % f.width
	if cell.ch == wide_tail {
		if x > 0 && rune_width(f.cells[i - 1].ch) == 2 {
			return Cell{ ...f.cells[i - 1], ch: wide_tail }
		}
	} else {
		width := rune_width(cell.ch)
		if width == 1 || (width == 2 && x + 1 < f.width && f.cells[i + 1].ch == wide_tail) {
			return cell
		}
	}
	return Cell{ ...cell, ch: ` ` }
}

fn valid_size(w int, h int) bool {
	return w >= 1 && w <= 512 && h >= 1 && h <= 256
}

fn finite(n f64) bool {
	return n >= -1.7976931348623157e308 && n <= 1.7976931348623157e308
}

struct CellRect {
	x0 int
	y0 int
	x1 int
	y1 int
}

fn (r CellRect) intersect(b CellRect) CellRect {
	return CellRect{
		x0: if r.x0 > b.x0 { r.x0 } else { b.x0 }
		y0: if r.y0 > b.y0 { r.y0 } else { b.y0 }
		x1: if r.x1 < b.x1 { r.x1 } else { b.x1 }
		y1: if r.y1 < b.y1 { r.y1 } else { b.y1 }
	}
}

// whole_cells rounds a pixel edge outward to whole cells, down for a start and up for an end.
// A quotient that underflows to zero keeps the side of zero its pixel edge is on, and one that
// overflows counts as the largest f64, so no edge is infinite.
fn whole_cells(px f64, scale f64, end bool) f64 {
	n := px / scale
	if n == 0 {
		return f64(int(end && px > 0) - int(!end && px < 0))
	}
	if !finite(n) {
		return if px > 0 { 1.7976931348623157e308 } else { -1.7976931348623157e308 }
	}
	// From 2^52 on every f64 is already whole.
	if n <= -4503599627370496.0 || n >= 4503599627370496.0 {
		return n
	}
	i := f64(i64(n))
	if end && n > i {
		return i + 1
	}
	return if !end && n < i { i - 1 } else { i }
}

// Saturation leaves room for edge differences while preserving offscreen origins.
fn saturate(n f64) int {
	limit := 0x3fffffff
	if n <= -limit {
		return -limit
	}
	return if n >= limit { limit } else { int(n) }
}

// render_element projects parent-relative UI geometry without opening a terminal.
// It borrows the tree so an -ownership caller can render the same tree again.
pub fn render_element(root &ui.Element, opts RenderOptions) !Frame {
	if !valid_size(opts.width, opts.height) {
		return error('terminal size must be within 1..512 by 1..256')
	}
	// Capping cells at 1e6 px puts any position that overflows f64 in pixels off the grid.
	if !(opts.cell_px_w > 0 && opts.cell_px_w <= 1e6 && opts.cell_px_h > 0 && opts.cell_px_h <= 1e6) {
		return error('cell dimensions must be positive and at most 1e6 px')
	}
	mut cells := []Cell{len: opts.width * opts.height, init: Cell{}}
	viewport := CellRect{ x1: opts.width, y1: opts.height }
	paint(*root, 0, 0, viewport, opts, mut cells)
	// Later siblings can cover half of a wide rune, so settle the halves once everything is drawn.
	raw := Frame{ width: opts.width, height: opts.height, cells: cells }
	return Frame{ ...raw, cells: []Cell{len: cells.len, init: raw.terminal_cell(index)} }
}

fn paint(el ui.Element, ox f64, oy f64, clip CellRect, opts RenderOptions, mut cells []Cell) {
	if el.hidden {
		return
	}
	mut x, mut y := ox, oy
	mut bounds := clip
	mut left, mut right := f64(clip.x0), f64(clip.x1)
	if el.kind != .screen {
		x += el.frame.x
		y += el.frame.y
		w, h := el.frame.width, el.frame.height
		if !finite(x) || !finite(y) || !finite(w) || !finite(h) || w <= 0 || h <= 0 {
			return
		}
		// A positive size keeps at least the cell its start falls in.
		left = whole_cells(x, opts.cell_px_w, false)
		right = whole_cells(x + w, opts.cell_px_w, true)
		right = if right > left { right } else { left + 1 }
		top := whole_cells(y, opts.cell_px_h, false)
		bottom := whole_cells(y + h, opts.cell_px_h, true)
		bounds = CellRect{
			x0: saturate(left)
			y0: saturate(top)
			x1: saturate(right)
			y1: saturate(if bottom > top { bottom } else { top + 1 })
		}
	}
	area := bounds.intersect(clip)
	if area.x0 >= area.x1 || area.y0 >= area.y1 {
		return
	}
	container := el.kind in [.screen, .view, .scroll]
	if !el.box.transparent && el.box.opacity > 0
		&& (container || el.kind in [.button, .toggle_button, .dropdown, .text_field, .text_area]) {
		fill := Cell{ bg: if opts.no_color { default_color } else { el.box.bg & 0xffffff } }
		for row in area.y0 .. area.y1 {
			for col in area.x0 .. area.x1 {
				cells[row * opts.width + col] = fill
			}
		}
	}
	content := if container { paint_border(el.box, bounds, area, opts, mut cells) } else { bounds }
	visible := content.intersect(area)
	if visible.x0 >= visible.x1 || visible.y0 >= visible.y1 {
		return
	}
	if el.kind == .slider || (el.kind == .view && el.accessibility_role == 'progressbar') {
		if fraction := meter_fraction(el) {
			paint_meter(el, fraction, left + f64(content.x0 - bounds.x0), right - f64(bounds.x1 - content.x1),
				content.y0, visible, opts, mut cells)
			return
		}
	}
	if !container {
		paint_widget(el, content, visible, opts, mut cells)
	}
	for child in el.children {
		paint(child, x, y, visible, opts, mut cells)
	}
}

fn paint_border(box ui.BoxStyle, bounds CellRect, area CellRect, opts RenderOptions, mut cells []Cell) CellRect {
	left, top := box.border_left > 0, box.border_top > 0
	right, bottom := box.border_right > 0, box.border_bottom > 0
	if !(left || top || right || bottom) {
		return bounds
	}
	fg := if opts.no_color { default_color } else { box.border_color & 0xffffff }
	for y in area.y0 .. area.y1 {
		t, b := top && y == bounds.y0, bottom && y == bounds.y1 - 1
		for x in area.x0 .. area.x1 {
			l, r := left && x == bounds.x0, right && x == bounds.x1 - 1
			horizontal, vertical := t || b, l || r
			if !(horizontal || vertical) {
				continue
			}
			ch := if opts.ascii_borders {
				[` `, `|`, `-`, `+`][2 * int(horizontal) + int(vertical)]
			} else if t && l {
				`┌`
			} else if t && r {
				`┐`
			} else if b && l {
				`└`
			} else if b && r {
				`┘`
			} else if horizontal {
				`─`
			} else {
				`│`
			}
			i := y * opts.width + x
			cells[i] = Cell{ ch: ch, fg: fg, bg: cells[i].bg }
		}
	}
	return CellRect{
		x0: bounds.x0 + int(left)
		y0: bounds.y0 + int(top)
		x1: bounds.x1 - int(right)
		y1: bounds.y1 - int(bottom)
	}
}

fn printable(ch rune) bool {
	return ch >= ` ` && (ch < 0x7f || ch >= 0xa0) && ch <= 0x10ffff
		&& (ch < 0xd800 || ch > 0xdfff) && ch !in [rune(0x2028), 0x2029]
}

fn is_regional_indicator(ch rune) bool {
	return ch >= 0x1f1e6 && ch <= 0x1f1ff
}

// rune_width returns the columns ch takes on its own, or 0 when it takes none or when terminals
// disagree because it joins its neighbors: marks, joiners, bidi controls, Hangul vowels and
// finals, emoji modifiers and regional indicators.
fn rune_width(ch rune) int {
	if !printable(ch) || ch == 0xad {
		return 0
	}
	if ch < 0x300 {
		return 1
	}
	if (ch >= 0x1160 && ch <= 0x11ff) || (ch >= 0xd7b0 && ch <= 0xd7ff)
		|| ch in [rune(0x061c), 0x180e, 0xfeff] || (ch >= 0x200b && ch <= 0x200f)
		|| (ch >= 0x202a && ch <= 0x202e) || (ch >= 0x2060 && ch <= 0x206f)
		|| (ch >= 0xfff9 && ch <= 0xfffb) || (ch >= 0x13430 && ch <= 0x1343f)
		|| (ch >= 0x1bca0 && ch <= 0x1bca3) || (ch >= 0x1d173 && ch <= 0x1d17a)
		|| (ch >= 0xe0000 && ch <= 0xe0fff) || is_regional_indicator(ch) {
		return 0
	}
	// Emoji added after the Unicode 13 data in vlib.
	if (ch >= 0x1f6dc && ch <= 0x1f6df) || ch == 0x1f7f0 || (ch >= 0x1fa70 && ch <= 0x1faff) {
		return 2
	}
	s := ch.str()
	if utf8_str_visible_length(s) == 0 {
		return 0
	}
	return east_asian.display_width(s, 1)
}

fn widget_cell(el ui.Element, ch rune, bg u32, no_color bool) Cell {
	if no_color {
		return Cell{ ch: ch }
	}
	text_bg := el.text_style.background_color & 0xffffff
	return Cell{
		ch:      ch
		fg:      el.text_style.color & 0xffffff
		bg:      if text_bg != 0 { text_bg } else { bg }
		bold:    el.enabled && el.text_style.bold
		reverse: el.focused || (el.kind == .toggle_button && el.checked)
	}
}

fn paint_widget(el ui.Element, bounds CellRect, area CellRect, opts RenderOptions, mut cells []Cell) {
	// Images and OpenGL views have no text of their own, so at most their label shows.
	own := if el.kind in [.image, .opengl] { '' } else { el.text }
	// Mask during iteration so even newlines and control bytes in a password become stars.
	masked := el.secure && own.len > 0
	text := if own.len > 0 {
		own
	} else if el.kind in [.text_field, .text_area] && el.placeholder.len > 0 {
		el.placeholder
	} else {
		el.accessibility_label
	}
	decoration := match el.kind {
		.button, .toggle_button { ['[ ', ' ]'] }
		.checkbox, .switch_control {
			prefix := if el.checked { '[x]' } else { '[ ]' }
			[if text.len > 0 { prefix + ' ' } else { prefix }, '']
		}
		.dropdown { ['', ' v'] }
		else { ['', ''] }
	}
	multiline := el.kind in [.label, .text_area] && !masked
	mut y := bounds.y0
	mut x := bounds.x0
	for part_idx, part in [decoration[0], text, decoration[1]] {
		for ch in part.runes_iterator() {
			if ch == `\n` && multiline {
				y++
				x = bounds.x0
				if y >= area.y1 {
					return
				}
				continue
			}
			if x >= area.x1 {
				if !multiline {
					return
				}
				continue
			}
			glyph := if masked && part_idx == 1 {
				`*`
			} else if is_regional_indicator(ch) {
				// Flags show as their country code, since terminals size their halves differently.
				`A` + (ch - 0x1f1e6)
			} else if printable(ch) {
				ch
			} else {
				` `
			}
			width := rune_width(glyph)
			if y >= area.y0 {
				clipped := x < area.x0 || x + width > area.x1
				for col in x .. x + width {
					if col < area.x0 || col >= area.x1 {
						continue
					}
					shown := if clipped {
						` `
					} else if col == x {
						glyph
					} else {
						wide_tail
					}
					i := y * opts.width + col
					cells[i] = widget_cell(el, shown, cells[i].bg, opts.no_color)
				}
			}
			x += width
		}
	}
}

fn meter_fraction(el ui.Element) ?f64 {
	if el.kind == .view {
		// Progress components expose their value as either a percentage or "value of max";
		// any other value, such as a step number or none while loading, leaves a container.
		value := el.accessibility_value
		if value.ends_with('%') {
			percent := meter_number(value[..value.len - 1]) or { return none }
			return ui.progress_bar_value_normalized(percent, 100)
		}
		if split := value.index(' of ') {
			done := meter_number(value[..split]) or { return none }
			total := meter_number(value[split + 4..]) or { return none }
			return ui.progress_bar_value_normalized(done, total)
		}
		return none
	}
	min, max := el.min_value, el.max_value
	if finite(el.value) && finite(min) && finite(max) {
		// Halve extreme ranges to keep subtraction finite.
		if !finite(max - min) {
			return ui.slider_value_normalized(el.value * 0.5, min * 0.5, max * 0.5)
		}
		return ui.slider_value_normalized(el.value, min, max)
	}
	return 0
}

// meter_number accepts only the decimal forms V prints, such as 15, 14.75 or 1.0e-07,
// so a value such as "Step 2 of 3" or "n/a%" leaves a container.
fn meter_number(s string) ?f64 {
	parts := s.split('e')
	if parts.len > 2 || !decimal(parts[0], true) || (parts.len == 2 && !decimal(parts[1], false)) {
		return none
	}
	return s.f64()
}

// decimal reports whether s is signed or unsigned digits, with at most one point when point is set.
fn decimal(s string, point bool) bool {
	body := if s != '' && s[0] in [`+`, `-`] { s[1..] } else { s }
	plain := if point { body.replace_once('.', '') } else { body }
	return plain.len > 0 && plain.bytes().all(it.is_digit())
}

// paint_meter fills up to one column worked out from the unclipped f64 edges, so a meter far wider
// than the grid keeps its proportion and an empty or a full one is exact however far its edges are.
fn paint_meter(el ui.Element, fraction f64, left f64, right f64, row int, area CellRect, opts RenderOptions, mut cells []Cell) {
	if row < area.y0 {
		return
	}
	inner := right - left - 2
	mut stop := left + 1
	if fraction >= 0 && fraction <= 1 && inner > 0 {
		// Halving the edges first keeps a span wider than f64's range from overflowing.
		n := (right * 0.5 - left * 0.5 - 1) * fraction * 2
		mut filled := if n < 4503599627370496.0 { f64(i64(n)) } else { n }
		// A value a rounding error short of a cell boundary fills that cell, so 15 of 22 fills 15.
		if filled < inner && n >= filled + 1 - 1e-9 {
			filled += 1
		}
		stop = if filled >= inner { right - 1 } else { left + 1 + filled }
	}
	for x in area.x0 .. area.x1 {
		col := f64(x)
		ch := if col == left {
			`[`
		} else if col == right - 1 {
			`]`
		} else if col < stop {
			`=`
		} else {
			`-`
		}
		i := row * opts.width + x
		cells[i] = widget_cell(el, ch, cells[i].bg, opts.no_color)
	}
}

fn valid_color(color u32) bool {
	return color <= 0xffffff || color == default_color
}

// Other colors above 24 bits have no SGR form, so a frame holding one is refused.
fn (f &Frame) valid() bool {
	return valid_size(f.width, f.height) && f.cells.len == f.width * f.height
		&& f.cells.all(valid_color(it.fg) && valid_color(it.bg))
}

// diff_ansi addresses only changed runs so localized updates can leave other cells alone.
// It borrows both frames so an -ownership caller keeps the frame it diffs against.
pub fn diff_ansi(prev &Frame, next &Frame, no_color bool) !string {
	if !prev.valid() || !next.valid() || prev.width != next.width || prev.height != next.height {
		return error('invalid or mismatched terminal frames')
	}
	return encode_ansi(prev, next, false, no_color)
}

// render_full_ansi clears any prior screen content before drawing the frame.
pub fn render_full_ansi(frame &Frame, no_color bool) !string {
	if !frame.valid() {
		return error('invalid terminal frame')
	}
	return encode_ansi(&Frame{}, frame, true, no_color)
}

fn rgb_sgr(base int, rgb u32) string {
	if rgb == default_color {
		return (base + 1).str()
	}
	return '${base};2;${(rgb >> 16) & 255};${(rgb >> 8) & 255};${rgb & 255}'
}

fn style_sgr(from Cell, to Cell) string {
	if from == to {
		return ''
	}
	if to == Cell{} {
		return '\x1b[0m'
	}
	mut params := []string{cap: 4}
	if from.fg != to.fg {
		params << rgb_sgr(38, to.fg)
	}
	if from.bg != to.bg {
		params << rgb_sgr(48, to.bg)
	}
	if from.bold != to.bold {
		params << if to.bold { '1' } else { '22' }
	}
	if from.reverse != to.reverse {
		params << if to.reverse { '7' } else { '27' }
	}
	return '\x1b[${params.join(';')}m'
}

fn encode_ansi(prev &Frame, next &Frame, full bool, no_color bool) string {
	mut out := []u8{cap: next.cells.len}
	mut style := Cell{}
	if full {
		out << if no_color { '\x1b[2J'.bytes() } else { '\x1b[0m\x1b[2J'.bytes() }
	}
	for y in 0 .. next.height {
		mut adjacent := false
		for x in 0 .. next.width {
			i := y * next.width + x
			cell := next.terminal_cell(i)
			if cell.ch == wide_tail {
				// The rune before it already covers this column.
				continue
			}
			if !full {
				old := prev.terminal_cell(i)
				if old == cell || (no_color && old.ch == cell.ch) {
					adjacent = false
					continue
				}
			}
			if !adjacent {
				out << '\x1b[${y + 1};${x + 1}H'.bytes()
			}
			adjacent = true
			if !no_color {
				next_style := Cell{ ...cell, ch: ` ` }
				out << style_sgr(style, next_style).bytes()
				style = next_style
			}
			if cell.ch < 128 {
				out << u8(cell.ch)
			} else {
				out << cell.ch.str().bytes()
			}
		}
	}
	if style != Cell{} {
		out << '\x1b[0m'.bytes()
	}
	return out.bytestr()
}
