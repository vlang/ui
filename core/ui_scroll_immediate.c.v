// vfmt off
// Keep gg imports out of the native AppKit/Win32 and headless builds.
@[has_globals]
module ui

$if (android || linux || freebsd || openbsd || netbsd || dragonfly || solaris || ((macos || windows) && ui_custom_rendering ?)) && !ui_headless ? {
	import gg
	import math

	const text_area_vertical_padding = 8.0
	const anonymous_text_area_scroll_prefix = '@text-area-key:'

	struct TextAreaLineRange {
		start int
		end   int
	}

	// TextAreaRunSpan is a text run resolved to the runes of the shown text it
	// styles, end exclusive.
	struct TextAreaRunSpan {
		start int
		end   int
		style TextStyle
	}

	fn reset_scroll_frame() {
		g_scroll_areas = map[string]Rect{}
		g_scroll_viewports = map[string]Rect{}
		g_scroll_order = []string{}
		g_scroll_parents = map[string]string{}
		g_scrollbar_geometries = map[string]ScrollbarGeometry{}
		g_scrollbar_geometries_x = map[string]ScrollbarGeometry{}
	}

	fn scroll_maximum(id string) f64 {
		frame := g_scroll_viewports[id] or { return 0.0 }
		if frame.width <= 0 || frame.height <= 0 {
			return 0.0
		}
		content_height := g_scroll_content_h[id] or { 0.0 }
		return if content_height > frame.height { content_height - frame.height } else { 0.0 }
	}

	fn scroll_maximum_x(id string) f64 {
		frame := g_scroll_viewports[id] or { return 0.0 }
		if frame.width <= 0 || frame.height <= 0 {
			return 0.0
		}
		content_width := g_scroll_content_w[id] or { 0.0 }
		return if content_width > frame.width { content_width - frame.width } else { 0.0 }
	}

	@[markused]
	fn register_scroll_view(id string, frame Rect, clip Rect, content_height f64, enabled bool, show_scrollbar bool, persistent bool) f64 {
		return register_scroll_view_in_parent(id, '', frame, clip, content_height, enabled,
			show_scrollbar, persistent)
	}

	fn register_scroll_view_in_parent(id string, parent_id string, frame Rect, clip Rect, content_height f64, enabled bool, show_scrollbar bool, persistent bool) f64 {
		if id.len == 0 {
			return 0.0
		}
		g_active_scrolls[id] = true
		g_scroll_viewports[id] = frame
		g_scroll_content_h[id] = content_height
		if parent_id.len > 0 {
			g_scroll_parents[id] = parent_id
		}
		// Preserve the position across rebuilds and resizes, only clamping when
		// the content or viewport changes the available range. A position asked for
		// before this view existed takes precedence, now that there is a range to
		// clamp it to.
		mut requested := scroll_offset(id)
		if pending := g_pending_scroll[id] {
			requested = pending
			g_pending_scroll.delete(id)
		}
		set_scroll_offset(id, requested, scroll_maximum(id))
		offset := scroll_offset(id)
		area := intersect_rect(frame, clip)
		if enabled && area.width > 0 && area.height > 0 {
			g_scroll_areas[id] = area
			g_scroll_order << id
			if show_scrollbar {
				g_scrollbar_geometries[id] = scrollbar_geometry(frame, content_height, offset,
					persistent)
			}
		}
		return offset
	}

	// register_scroll_view_width gives a registered pane its sideways range. It
	// follows register_scroll_view_in_parent, which is what makes the viewport known,
	// and a pane that does not scroll sideways passes no width, so a mode changed
	// between rebuilds leaves no offset behind.
	fn register_scroll_view_width(id string, content_width f64, show_scrollbar bool, persistent bool, beside_vertical bool) f64 {
		if id.len == 0 {
			return 0.0
		}
		frame := g_scroll_viewports[id] or { return 0.0 }
		g_scroll_content_w[id] = content_width
		mut requested := scroll_horizontal_offset(id)
		if pending := g_pending_scroll_x[id] {
			requested = pending
			g_pending_scroll_x.delete(id)
		}
		set_scroll_offset_x(id, requested, scroll_maximum_x(id))
		offset := scroll_horizontal_offset(id)
		if show_scrollbar && id in g_scroll_areas {
			g_scrollbar_geometries_x[id] = scrollbar_geometry_x(frame, content_width, offset,
				persistent, beside_vertical)
		}
		return offset
	}

	// Rendering skips subtrees outside a scroll viewport, but those elements are
	// still mounted. Keep their scroll-backed state active so unmount cleanup
	// does not discard positions that must be restored when they re-enter view.
	fn retain_culled_scroll_state(el Element) {
		if el.hidden {
			return
		}
		if el.kind == .scroll {
			if el.id.len > 0 {
				g_active_scrolls[el.id] = true
			}
		} else if el.kind == .text_area {
			id := text_area_scroll_id(el)
			if id.len > 0 {
				g_active_scrolls[id] = true
			}
		}
		for child in el.children {
			retain_culled_scroll_state(child)
		}
	}

	fn scroll_rect_contains(r Rect, x f64, y f64) bool {
		return r.width > 0 && r.height > 0 && x >= r.x && x < r.x + r.width
			&& y >= r.y && y < r.y + r.height
	}

	fn scroll_hit_test(x f64, y f64) string {
		// Children and later-painted panes get the event before their parents.
		for index := g_scroll_order.len - 1; index >= 0; index-- {
			id := g_scroll_order[index]
			area := g_scroll_areas[id] or { continue }
			// A fitted child has nowhere to scroll. Let its scrollable parent
			// receive the wheel or drag instead of trapping the gesture here.
			if (scroll_maximum(id) > 0 || scroll_maximum_x(id) > 0)
				&& scroll_rect_contains(area, x, y) {
				return id
			}
		}
		return ''
	}

	fn scroll_ancestor_chain(id string) []string {
		mut chain := []string{}
		mut current_id := id
		for _ in 0 .. g_scroll_viewports.len {
			if current_id.len == 0 {
				break
			}
			chain << current_id
			current_id = g_scroll_parents[current_id] or { '' }
		}
		return chain
	}

	// Apply a scroll delta to the innermost available pane first, then pass any
	// distance left at its boundary to each available ancestor. Touch input
	// captures this chain on pointer-down so frame culling cannot sever it.
	// Each axis walks the chain on its own, so a sideways strip inside a vertical
	// list hands the list every vertical distance it cannot use itself.
	fn apply_scroll_chain(chain []string, delta f64, horizontal bool) {
		mut remaining := delta
		for id in chain {
			if math.abs(remaining) < 0.000001 {
				return
			}
			if id !in g_scroll_areas {
				continue
			}
			if horizontal {
				before := scroll_horizontal_offset(id)
				set_scroll_offset_x(id, before + remaining, scroll_maximum_x(id))
				remaining -= scroll_horizontal_offset(id) - before
			} else {
				before := scroll_offset(id)
				set_scroll_offset(id, before + remaining, scroll_maximum(id))
				remaining -= scroll_offset(id) - before
			}
		}
	}

	// scrollbar_geometry_x is the scroller along the bottom edge. Beside a vertical
	// scroller it stops short of the corner the two would otherwise share.
	fn scrollbar_geometry_x(frame Rect, content_width f64, offset f64, persistent bool, beside_vertical bool) ScrollbarGeometry {
		if frame.width < 16 || frame.height < 12 {
			return ScrollbarGeometry{}
		}
		maximum := if content_width > frame.width { content_width - frame.width } else { 0.0 }
		if !persistent && maximum <= 0 {
			return ScrollbarGeometry{}
		}
		corner := if beside_vertical { 9.0 } else { 0.0 }
		track := rect(frame.x + 4, frame.y + frame.height - 9, frame.width - 8 - corner, 5)
		if track.width <= 0 {
			return ScrollbarGeometry{}
		}
		content := if content_width > frame.width { content_width } else { frame.width }
		thumb_width := math.min(track.width, math.max(28.0, track.width * frame.width / content))
		progress := if maximum > 0 { math.max(0.0, math.min(offset, maximum)) / maximum } else { 0.0 }
		return ScrollbarGeometry{
			track: track
			thumb: rect(track.x + (track.width - thumb_width) * progress, track.y, thumb_width,
				track.height)
		}
	}

	fn scrollbar_geometry(frame Rect, content_height f64, offset f64, persistent bool) ScrollbarGeometry {
		if frame.width < 12 || frame.height < 16 {
			return ScrollbarGeometry{}
		}
		maximum := if content_height > frame.height { content_height - frame.height } else { 0.0 }
		if !persistent && maximum <= 0 {
			return ScrollbarGeometry{}
		}
		track := rect(frame.x + frame.width - 9, frame.y + 4, 5, frame.height - 8)
		content := if content_height > frame.height { content_height } else { frame.height }
		thumb_height := math.min(track.height, math.max(28.0, track.height * frame.height / content))
		progress := if maximum > 0 { math.max(0.0, math.min(offset, maximum)) / maximum } else { 0.0 }
		return ScrollbarGeometry{
			track: track
			thumb: rect(track.x, track.y + (track.height - thumb_height) * progress,
				track.width, thumb_height)
		}
	}

	fn begin_scrollbar_drag(x f64, y f64) bool {
		// A pane's scrollers are drawn over its children, so where a column reaches
		// under the scroller of the strip it sits in, the strip's is the one the
		// pointer is on. Try the panes from the outside in.
		for index := g_touch.scroll_chain.len - 1; index >= 0; index-- {
			id := g_touch.scroll_chain[index]
			if begin_horizontal_scrollbar_drag(id, x, y) || begin_vertical_scrollbar_drag(id, x, y) {
				return true
			}
		}
		return false
	}

	fn begin_vertical_scrollbar_drag(id string, x f64, y f64) bool {
		bar := g_scrollbar_geometries[id] or { return false }
		// Give the narrow drawn track a slightly wider pointer target.
		target := rect(bar.track.x - 3, bar.track.y, 12, bar.track.height)
		if !scroll_rect_contains(target, x, y) || scroll_maximum(id) <= 0
			|| bar.track.height <= bar.thumb.height {
			return false
		}
		g_touch.scroll_id = id
		g_touch.scrollbar_drag = true
		if y >= bar.thumb.y && y < bar.thumb.y + bar.thumb.height {
			g_touch.scrollbar_grab_y = y - bar.thumb.y
		} else {
			g_touch.scrollbar_grab_y = bar.thumb.height / 2
			drag_scrollbar(x, y)
		}
		return true
	}

	fn begin_horizontal_scrollbar_drag(id string, x f64, y f64) bool {
		bar := g_scrollbar_geometries_x[id] or { return false }
		target := rect(bar.track.x, bar.track.y - 3, bar.track.width, 12)
		if !scroll_rect_contains(target, x, y) || scroll_maximum_x(id) <= 0
			|| bar.track.width <= bar.thumb.width {
			return false
		}
		g_touch.scroll_id = id
		g_touch.scrollbar_drag = true
		g_touch.scrollbar_horizontal = true
		if x >= bar.thumb.x && x < bar.thumb.x + bar.thumb.width {
			g_touch.scrollbar_grab_x = x - bar.thumb.x
		} else {
			g_touch.scrollbar_grab_x = bar.thumb.width / 2
			drag_scrollbar(x, y)
		}
		return true
	}

	fn drag_scrollbar(x f64, y f64) {
		id := g_touch.scroll_id
		if g_touch.scrollbar_horizontal {
			bar := g_scrollbar_geometries_x[id] or { return }
			travel := bar.track.width - bar.thumb.width
			if travel <= 0 {
				return
			}
			maximum := scroll_maximum_x(id)
			set_scroll_offset_x(id, (x - bar.track.x - g_touch.scrollbar_grab_x) / travel * maximum,
				maximum)
			return
		}
		bar := g_scrollbar_geometries[id] or { return }
		travel := bar.track.height - bar.thumb.height
		if travel <= 0 {
			return
		}
		maximum := scroll_maximum(id)
		set_scroll_offset(id, (y - bar.track.y - g_touch.scrollbar_grab_y) / travel * maximum,
			maximum)
	}

	fn text_area_content_rect(frame Rect, padding_left f64, show_scrollbar bool) Rect {
		left := math.max(2.0, padding_left)
		// Reserve the gutter even when the text currently fits, avoiding a
		// wrap/scrollbar feedback loop as the window is resized.
		right := if show_scrollbar { 12.0 } else { 8.0 }
		return rect(frame.x + left, frame.y + text_area_vertical_padding,
			math.max(0.0, frame.width - left - right),
			math.max(0.0, frame.height - text_area_vertical_padding * 2))
	}

	fn text_area_scroll_id(el Element) string {
		if el.id.len > 0 {
			return el.id
		}
		// Keyed repeater children do not need public ids for reconciliation, but
		// the immediate backend still needs stable private state to scroll them.
		// Prefix the key so it cannot alias a normal VML id in the scroll maps.
		if el.key.len > 0 {
			return anonymous_text_area_scroll_prefix + el.key
		}
		return ''
	}

	fn text_area_lines(id string, value string, width f64, style TextStyle, rendered_size int, measure fn (string) f64) []string {
		if id.len > 0 {
			if cached := g_text_area_layouts[id] {
				if cached.text == value && cached.width == width && cached.style == style
					&& cached.rendered_size == rendered_size {
					return cached.lines
				}
			}
		}
		lines := wrap_text_area_lines(value, width, measure)
		if id.len > 0 {
			g_text_area_layouts[id] = TextAreaLayout{
				text: value
				width: width
				style: style
				rendered_size: rendered_size
				lines: lines
			}
		}
		return lines
	}

	// normalized_text_area_runes returns the renderer's newline-normalized runes
	// and the corresponding original source offset for every rune boundary.
	// Keeping this map makes selection offsets correct for CRLF input.
	fn normalized_text_area_runes(value string) ([]rune, []int) {
		source := value.runes()
		mut normalized := []rune{cap: source.len}
		mut source_offsets := []int{cap: source.len + 1}
		mut source_index := 0
		for source_index < source.len {
			source_offsets << source_index
			if source[source_index] == `\r` {
				normalized << `\n`
				if source_index + 1 < source.len && source[source_index + 1] == `\n` {
					source_index += 2
				} else {
					source_index++
				}
			} else {
				normalized << source[source_index]
				source_index++
			}
		}
		source_offsets << source.len
		return normalized, source_offsets
	}

	// text_area_line_rune_ranges maps rendered wrapped lines back to their
	// original source rune offsets. Whitespace discarded at wrap points is
	// intentionally outside every line range.
	fn text_area_line_rune_ranges(value string, lines []string) []TextAreaLineRange {
		runes, source_offsets := normalized_text_area_runes(value)
		mut ranges := []TextAreaLineRange{cap: lines.len}
		mut cursor := 0
		for line in lines {
			line_runes := line.runes()
			if line_runes.len == 0 {
				ranges << TextAreaLineRange{
					start: source_offsets[cursor]
					end: source_offsets[cursor]
				}
				continue
			}
			mut start := cursor
			for candidate := cursor; candidate + line_runes.len <= runes.len; candidate++ {
				mut matches := true
				for index in 0 .. line_runes.len {
					if runes[candidate + index] != line_runes[index] {
						matches = false
						break
					}
				}
				if matches {
					start = candidate
					break
				}
			}
			end := start + line_runes.len
			ranges << TextAreaLineRange{
				start: source_offsets[start]
				end: source_offsets[end]
			}
			cursor = end
		}
		return ranges
	}

	// Resolve a pointer through the same wrapped lines and source ranges used
	// by painting, including the current scroll offset and CRLF source offsets.
	fn text_area_pointer_offset(layout TextAreaLayout, offset f64, x f64, y f64, measure fn (string) f64) int {
		if layout.lines.len == 0 { return 0 }
		height := math.max(1.0, font_line_height(layout.style.size))
		row := clamp_int(int(math.floor((y - layout.content.y + offset) / height)), 0, layout.lines.len - 1)
		line := layout.lines[row]
		origin := text_field_aligned_text_origin(layout.content.x, layout.content.width, measure(line), layout.style.align)
		column := text_column_at_x(line, x - origin, measure)
		ranges := text_area_line_rune_ranges(layout.text, layout.lines)
		return clamp_int(ranges[row].start + column, ranges[row].start, ranges[row].end)
	}

	fn text_area_pointer_caret(id string, x f64, y f64) int {
		layout := g_text_area_layouts[id] or { return 0 }
		ctx := g_gg_app.ctx
		if ctx == unsafe { nil } {
			return text_area_pointer_offset(layout, scroll_offset(id), x, y, fn [layout] (prefix string) f64 { return measure_text_width(prefix, layout.style) })
		}
		family := text_font_file(layout.style.font_family, layout.style.bold, layout.style.italic)
		ctx.set_text_cfg(gg.TextCfg{ size: layout.rendered_size, bold: layout.style.bold, italic: layout.style.italic, family: family })
		return text_area_pointer_offset(layout, scroll_offset(id), x, y, fn [ctx] (prefix string) f64 { return text_area_advance(ctx, prefix, 0) })
	}

	fn begin_text_area_selection(x f64, y f64) {
		if !g_touch.down || g_touch.scrollbar_drag || g_open_dropdown.len > 0 { return }
		target := hit_test(x, y)
		if !target.text_area || target.id == '' || target.id !in g_text_area_layouts { return }
		id := target.id
		extend := g_key_modifiers.shift && g_focused_field == id
		transition_focused_field(id)
		if g_focused_field != id {
			// The commit handler moved focus, so the release must not take it back.
			cancel_touch()
			return
		}
		mut editor := g_text_editors[id] or { text_editor((g_text_values[id] or { '' }).clone()) }
		caret := text_area_pointer_caret(id, x, y)
		editor.move_caret_to(caret, extend)
		g_touch.text_selection_id = id
		g_touch.text_selection_anchor = editor.selection.anchor
		replace_text_editor(id, editor)
		invalidate_custom_paint()
	}

	fn extend_text_area_selection(x f64, y f64) {
		id := g_touch.text_selection_id
		if id == '' || id !in g_text_area_layouts { return }
		mut editor := g_text_editors[id] or { text_editor((g_text_values[id] or { '' }).clone()) }
		editor.set_selection(g_touch.text_selection_anchor, text_area_pointer_caret(id, x, y))
		replace_text_editor(id, editor)
		invalidate_custom_paint()
	}

	fn focused_text_area_line_index(ranges []TextAreaLineRange, caret int) int {
		for index, line in ranges {
			if caret <= line.end {
				return index
			}
		}
		return ranges.len - 1
	}

	fn move_focused_text_area_caret(mut editor TextEditor, direction int, extend bool) bool {
		layout := g_text_area_layouts[g_focused_field] or { return false }
		if layout.text != editor.text || layout.lines.len == 0 {
			return false
		}
		if !extend && !editor.selection.collapsed() {
			start, end := editor.selection.ordered()
			editor.set_caret(if direction < 0 { start } else { end })
			return true
		}
		ranges := text_area_line_rune_ranges(editor.text, layout.lines)
		if ranges.len == 0 {
			return false
		}
		current := focused_text_area_line_index(ranges, editor.selection.caret)
		next := clamp_int(current + direction, 0, ranges.len - 1)
		column := clamp_int(editor.selection.caret - ranges[current].start, 0,
			ranges[current].end - ranges[current].start)
		editor.move_caret_to(ranges[next].start + clamp_int(column, 0,
			ranges[next].end - ranges[next].start), extend)
		return true
	}

	fn move_focused_text_area_line_boundary(mut editor TextEditor, end bool, extend bool) bool {
		layout := g_text_area_layouts[g_focused_field] or { return false }
		if layout.text != editor.text || layout.lines.len == 0 {
			return false
		}
		ranges := text_area_line_rune_ranges(editor.text, layout.lines)
		if ranges.len == 0 {
			return false
		}
		line := ranges[focused_text_area_line_index(ranges, editor.selection.caret)]
		editor.move_caret_to(if end { line.end } else { line.start }, extend)
		return true
	}

	fn visible_text_area_rows(count int, top f64, line_height f64, offset f64, clip Rect) (int, int) {
		if count <= 0 || line_height <= 0 || clip.width <= 0 || clip.height <= 0 {
			return 0, 0
		}
		first := int(math.max(0.0, math.min(f64(count), math.floor((clip.y - top + offset) / line_height))))
		last := int(math.max(f64(first), math.min(f64(count), math.ceil((clip.y + clip.height - top + offset) / line_height))))
		return first, last
	}

	// text_area_run_spans resolves a rich text area's runs against the text being
	// shown. Runs style consecutive stretches from the start, as AppKit applies
	// them. Text edited since the runs were declared no longer matches them, and
	// is drawn plain until the application declares runs for it.
	fn text_area_run_spans(runs []TextRun, value string) []TextAreaRunSpan {
		mut spans := []TextAreaRunSpan{cap: runs.len}
		mut byte_pos := 0
		mut rune_pos := 0
		for run in runs {
			if run.text.len == 0 {
				continue
			}
			end := byte_pos + run.text.len
			if end > value.len || value[byte_pos..end] != run.text {
				return []TextAreaRunSpan{}
			}
			count := run.text.len_utf8()
			spans << TextAreaRunSpan{
				start: rune_pos
				end: rune_pos + count
				style: run.style
			}
			byte_pos = end
			rune_pos += count
		}
		return spans
	}

	// Tab stops every 28 points from the start of a line, as AppKit's text views
	// set them; a tab drawn as a glyph came out about one space wide.
	const text_area_tab_stop = 28.0

	// text_area_advance is where text ends when drawn from `start` (relative to
	// its line's start) in the current text config, tabs moving on to the next
	// stop.
	fn text_area_advance(ctx &gg.Context, s string, start f64) f64 {
		if !s.contains('\t') {
			return start + f64(ctx.text_width_f(s))
		}
		mut x := start
		parts := s.split('\t')
		for i, part in parts {
			if part.len > 0 {
				x += f64(ctx.text_width_f(part))
			}
			if i < parts.len - 1 {
				x = (math.floor(x / text_area_tab_stop + 1e-9) + 1) * text_area_tab_stop
			}
		}
		return x
	}

	// draw_text_area_tabbed draws text left-aligned from `left`, `start` points
	// into its line, honoring tab stops, and returns where it ends in the line.
	fn draw_text_area_tabbed(ctx &gg.Context, s string, left f64, start f64, y f64, cfg gg.TextCfg) f64 {
		if !s.contains('\t') {
			ctx.draw_text(int(left + start), int(y), s, cfg)
			return start + f64(ctx.text_width_f(s))
		}
		mut x := start
		parts := s.split('\t')
		for i, part in parts {
			if part.len > 0 {
				ctx.draw_text(int(left + x), int(y), part, cfg)
				x += f64(ctx.text_width_f(part))
			}
			if i < parts.len - 1 {
				x = (math.floor(x / text_area_tab_stop + 1e-9) + 1) * text_area_tab_stop
			}
		}
		return x
	}

	// text_area_selection_color highlights a selection over a text area's fill:
	// a light blue over light fills, a deep one over dark fills.
	fn text_area_selection_color(bg u32) u32 {
		r := f64((bg >> 16) & 0xff)
		g := f64((bg >> 8) & 0xff)
		b := f64(bg & 0xff)
		return if 0.2126 * r + 0.7152 * g + 0.0722 * b >= 128 { u32(0xb8d7ff) } else { u32(0x264f78) }
	}

	fn text_area_run_cfg(style TextStyle) gg.TextCfg {
		family := text_font_file(style.font_family, style.bold, style.italic)
		return gg.TextCfg{
			color: gg.hex(style.color)
			size: int(font_render_size(style.size, text_font_metrics(family)) + 0.5)
			bold: style.bold
			italic: style.italic
			family: family
			align: .left
			vertical_align: .middle
		}
	}

	// draw_text_area_run_line draws one wrapped line of a rich text area run by
	// run, starting at `left`. Stretches no run covers keep the base style.
	fn draw_text_area_run_line(ctx &gg.Context, line string, line_start int, spans []TextAreaRunSpan, base TextStyle, left f64, y f64, line_height f64) {
		runes := line.runes()
		// The first span that ends after the line starts.
		mut k := 0
		mut lo, mut hi := 0, spans.len
		for lo < hi {
			mid := (lo + hi) / 2
			if spans[mid].end <= line_start {
				lo = mid + 1
			} else {
				hi = mid
			}
		}
		k = lo
		mut x := left
		mut i := 0
		for i < runes.len {
			pos := line_start + i
			mut style := base
			mut j := runes.len
			if k < spans.len && spans[k].start <= pos {
				style = spans[k].style
				j = math.min(runes.len, spans[k].end - line_start)
			} else if k < spans.len {
				j = math.min(runes.len, spans[k].start - line_start)
			}
			if j <= i {
				j = i + 1
			}
			segment := runes[i..j].string()
			cfg := text_area_run_cfg(style)
			ensure_family_fallbacks(ctx, cfg.family)
			ctx.set_text_cfg(cfg)
			end := text_area_advance(ctx, segment, x - left)
			width := end - (x - left)
			if style.background_color != 0 {
				draw_rect(ctx, x, y - line_height / 2, width, line_height, style.background_color, 0)
			}
			draw_text_area_tabbed(ctx, segment, left, x - left, y, cfg)
			if style.underline || style.strikethrough {
				draw_text_decorations(ctx, segment, x, y, cfg, TextStyle{
					...style
					align: .left
				})
			}
			x = left + end
			i = j
			if k < spans.len && line_start + i >= spans[k].end {
				k++
			}
		}
	}

	fn draw_text_area_content(ctx &gg.Context, el Element, value string, x f64, y f64, clip Rect, scroll_parent_id string) {
		frame := rect(x, y, el.frame.width, el.frame.height)
		content := text_area_content_rect(frame, el.padding_left, !el.disable_scroll)
		style := el.text_style
		family := text_font_file(style.font_family, style.bold, style.italic)
		ensure_family_fallbacks(ctx, family)
		cfg := gg.TextCfg{
			color: gg.hex(style.color)
			size: int(font_render_size(style.size, text_font_metrics(family)) + 0.5)
			bold: style.bold
			italic: style.italic
			family: family
			align: text_align(style.align)
			vertical_align: .middle
		}
		ctx.set_text_cfg(cfg)
		lines := text_area_lines(el.id, value, content.width, style, cfg.size, fn [ctx] (line string) f64 {
			return f64(ctx.text_width_f(line))
		})
		if el.id != '' {
			if layout := g_text_area_layouts[el.id] { g_text_area_layouts[el.id] = TextAreaLayout{ ...layout, content: content } }
		}
		line_ranges := text_area_line_rune_ranges(value, lines)
		spans := text_area_run_spans(el.text_runs, value)
		editor := g_text_editors[el.id] or { text_editor(value.clone()) }
		selection_start, selection_end := editor.selection.ordered()
		show_selection := g_focused_field == el.id && selection_start != selection_end
		line_height := math.max(1.0, font_line_height(style.size))
		content_height := f64(lines.len) * line_height + text_area_vertical_padding * 2
		// Read-only means not editable, not unscrollable. disable_scroll only
		// hides the scroller, matching Element's documented/native behavior.
		scroll_id := text_area_scroll_id(el)
		offset := register_scroll_view_in_parent(scroll_id, scroll_parent_id, frame, clip, content_height, el.enabled,
			!el.disable_scroll, el.persistent_scrollbars)
		text_clip := intersect_rect(content, clip)
		if text_clip.width > 0 && text_clip.height > 0 {
			apply_clip(ctx, text_clip)
			base_x := content.x
			base_w := content.width
			text_x := match style.align {
				.left { base_x }
				.center { base_x + base_w / 2 }
				.right { base_x + base_w }
			}
			first, last := visible_text_area_rows(lines.len, content.y, line_height, offset, text_clip)
			for index in first .. last {
				text_y := content.y + (f64(index) + 0.5) * line_height - offset
				if show_selection && index < line_ranges.len {
					line_range := line_ranges[index]
					from := if selection_start > line_range.start { selection_start } else { line_range.start }
					to := if selection_end < line_range.end { selection_end } else { line_range.end }
					if to > from {
						line_runes := lines[index].runes()
						prefix := line_runes[..from - line_range.start].string()
						selected := line_runes[from - line_range.start..to - line_range.start].string()
						line_width := text_area_advance(ctx, lines[index], 0)
						line_origin := text_field_aligned_text_origin(content.x, content.width, line_width,
							style.align)
						from_x := text_area_advance(ctx, prefix, 0)
						to_x := text_area_advance(ctx, prefix + selected, 0)
						draw_rect(ctx, line_origin + from_x, text_y - line_height / 2, to_x - from_x,
							line_height, text_area_selection_color(el.box.bg), 0)
					}
				}
				if spans.len > 0 && index < line_ranges.len {
					ctx.set_text_cfg(cfg)
					line_origin := text_field_aligned_text_origin(content.x, content.width,
						text_area_advance(ctx, lines[index], 0), style.align)
					draw_text_area_run_line(ctx, lines[index], line_ranges[index].start, spans,
						style, line_origin, text_y, line_height)
					ctx.set_text_cfg(cfg)
				} else if lines[index].contains('\t') {
					line_origin := text_field_aligned_text_origin(content.x, content.width,
						text_area_advance(ctx, lines[index], 0), style.align)
					draw_text_area_tabbed(ctx, lines[index], line_origin, 0, text_y, gg.TextCfg{
						...cfg
						align: .left
					})
				} else {
					ctx.draw_text(int(text_x), int(text_y), lines[index], cfg)
				}
			}
		}
		pane_clip := intersect_rect(frame, clip)
		if !el.disable_scroll && pane_clip.width > 0 && pane_clip.height > 0 {
			apply_clip(ctx, pane_clip)
			draw_scrollbar(ctx, x, y, frame.width, frame.height, content_height, offset,
				el.persistent_scrollbars, el.box.bg)
		}
		// Neither the next sibling nor the pane's scrollbar inherits the text clip.
		apply_clip(ctx, clip)
	}
}
