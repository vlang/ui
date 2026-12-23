module ui

import math

// Text selection in a rich_text_view. The application keeps the selection
// (two byte offsets in the document's rendered text) and draws it as a
// highlight; this file turns a point into an offset, finds the word around
// an offset, and gives the text a selection copies.
//
// A view built with `selectable` reports `pointer:down`, `drag` and `up`
// under text_view_select_action(id), with the I-beam cursor. Links and code
// block buttons inside it keep their own clicks. Positions in those events
// are window points; subtract where the view's content starts in the window
// to get the document coordinates text_view_position_at takes.

// text_view_select_action is the action a selectable view's pointer events
// carry.
pub fn text_view_select_action(id string) string {
	return component_part_id(id, 'select')
}

// TextViewSelection is a selection made by dragging from anchor to focus,
// byte offsets in the rendered text; focus may come before anchor.
pub struct TextViewSelection {
pub:
	anchor int
	focus  int
}

// range is the selection in order, start before end.
pub fn (s TextViewSelection) range() (int, int) {
	return math.min(s.anchor, s.focus), math.max(s.anchor, s.focus)
}

pub fn (s TextViewSelection) is_empty() bool {
	return s.anchor == s.focus
}

// text_view_selected_text is the rendered text between two offsets, in
// either order, clamped to the document.
pub fn text_view_selected_text(doc TextViewDocument, a int, b int) string {
	start := math.max(0, math.min(math.min(a, b), doc.text.len))
	end := math.max(0, math.min(math.max(a, b), doc.text.len))
	return doc.text[start..end]
}

// text_view_selection_highlight is a selection drawn as a highlight, or
// none when it is empty.
pub fn text_view_selection_highlight(s TextViewSelection, color u32) ?TextViewHighlight {
	if s.is_empty() {
		return none
	}
	start, end := s.range()
	return TextViewHighlight{
		start: start
		end:   end
		color: color
	}
}

// text_view_position_at is the offset in the rendered text nearest to the
// point (x, y) in document coordinates: on the line at that height (the
// nearest one in a gap, the first above the text, the last below it), at
// the character boundary nearest to x. Text in a sideways-scrolling code
// block or table is measured as if it were not scrolled.
pub fn text_view_position_at(lay TextViewLayout, x f64, y f64) int {
	return tv_hit(lay, x, y, false)
}

// text_view_char_at is the offset where the character under (x, y) starts,
// for a double click: text_view_position_at rounds to the nearest boundary,
// this to the one before.
pub fn text_view_char_at(lay TextViewLayout, x f64, y f64) int {
	return tv_hit(lay, x, y, true)
}

fn tv_hit(lay TextViewLayout, x f64, y f64, floor bool) int {
	// Above the first line is the start, below the last the end, as a drag
	// past the text's edge selects to there.
	mut top := math.inf(1)
	mut bottom := math.inf(-1)
	for ln in lay.lines {
		if ln.rendered_start >= 0 {
			top = math.min(top, ln.frame.y)
			bottom = math.max(bottom, ln.frame.y + ln.frame.height)
		}
	}
	if y < top {
		return 0
	}
	if y > bottom {
		return lay.document.text.len
	}
	line := tv_line_at(lay, x, y) or { return 0 }
	ln := lay.lines[line]
	mut items := []TextViewItem{}
	for item in lay.items {
		if item.kind == .text && item.line == line && item.rendered_start >= 0 {
			items << item
		}
	}
	if items.len == 0 {
		return math.max(ln.rendered_start, 0)
	}
	items.sort(a.text_x < b.text_x)
	if x <= items[0].text_x {
		return items[0].rendered_start
	}
	for item in items {
		if x <= item.text_x + item.advance {
			return tv_offset_in_item(lay, item, x - item.text_x, floor)
		}
	}
	return items.last().rendered_end
}

// tv_line_at is the index of the text line at y: one whose band holds y,
// the one nearest x among several (table cells side by side), or the line
// nearest y when none does.
fn tv_line_at(lay TextViewLayout, x f64, y f64) ?int {
	mut best := -1
	mut best_d := math.inf(1)
	mut best_dx := math.inf(1)
	for i, ln in lay.lines {
		if ln.rendered_start < 0 {
			continue
		}
		top := ln.frame.y
		bottom := ln.frame.y + ln.frame.height
		dy := if y < top {
			top - y
		} else if y > bottom {
			y - bottom
		} else {
			0.0
		}
		left := ln.frame.x
		right := ln.frame.x + ln.frame.width
		dx := if x < left {
			left - x
		} else if x > right {
			x - right
		} else {
			0.0
		}
		if dy < best_d || (dy == best_d && dx < best_dx) {
			best, best_d, best_dx = i, dy, dx
		}
	}
	return if best < 0 { none } else { best }
}

// tv_offset_in_item is the offset of the character boundary in a text item
// nearest to `dx` points from where its glyphs start. The ellipsis a clamped
// item ends with is not in the rendered text, so it counts as the item's end.
fn tv_offset_in_item(lay TextViewLayout, item TextViewItem, dx f64, floor bool) int {
	style := tv_text_style(item.size, item.bold, item.italic, item.mono, lay.style)
	// ends[i] is the byte after the i-th character. The width of a prefix
	// only grows, so a binary search finds the first character whose end
	// lies past dx, measuring about log n prefixes rather than all n.
	mut ends := []int{cap: item.text.len}
	mut bytes := 0
	for r in item.text.runes() {
		bytes += r.length_in_bytes()
		ends << bytes
	}
	mut lo, mut hi := 0, ends.len
	for lo < hi {
		mid := (lo + hi) / 2
		if dx < tv_advance(item.text[..ends[mid]], style) {
			hi = mid
		} else {
			lo = mid + 1
		}
	}
	if lo == ends.len {
		return item.rendered_end
	}
	prev_end := if lo > 0 { ends[lo - 1] } else { 0 }
	if floor {
		return math.min(item.rendered_start + prev_end, item.rendered_end)
	}
	// Nearer to this character's start or its end.
	prev_w := tv_advance(item.text[..prev_end], style)
	w := tv_advance(item.text[..ends[lo]], style)
	nearest := if dx - prev_w < w - dx { prev_end } else { ends[lo] }
	return math.min(item.rendered_start + nearest, item.rendered_end)
}

// text_view_word_at is the word holding the character that starts at `pos`
// (from text_view_char_at), for a double click: a run of letters, digits and
// underscores, or else that character alone. At the end of the text it is
// the word before.
pub fn text_view_word_at(doc TextViewDocument, pos int) (int, int) {
	text := doc.text
	if text.len == 0 {
		return 0, 0
	}
	mut p := math.max(0, math.min(pos, text.len))
	if p == text.len {
		p = tv_rune_start(text, p)
	}
	if !tv_word_rune(text[p..tv_rune_end(text, p)].runes()[0]) {
		return p, tv_rune_end(text, p)
	}
	mut start := p
	for start > 0 {
		prev := tv_rune_start(text, start)
		if !tv_word_rune(text[prev..start].runes()[0]) {
			break
		}
		start = prev
	}
	mut end := p
	for end < text.len {
		next := tv_rune_end(text, end)
		if !tv_word_rune(text[end..next].runes()[0]) {
			break
		}
		end = next
	}
	if start == end && end < text.len {
		end = tv_rune_end(text, end) // a space or a sign on its own
	}
	return start, end
}

fn tv_word_rune(r rune) bool {
	return r == `_` || (r >= `0` && r <= `9`) || (r >= `a` && r <= `z`) || (r >= `A` && r <= `Z`)
		|| r > 127
}

// tv_rune_start is where the character that ends at `i` starts.
fn tv_rune_start(s string, i int) int {
	mut j := i - 1
	for j > 0 && (s[j] & 0xc0) == 0x80 {
		j--
	}
	return j
}

// tv_rune_end is where the character that starts at `i` ends.
fn tv_rune_end(s string, i int) int {
	mut j := i + 1
	for j < s.len && (s[j] & 0xc0) == 0x80 {
		j++
	}
	return j
}
