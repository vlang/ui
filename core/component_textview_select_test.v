module ui

fn tvs_layout(source string, width f64) TextViewLayout {
	return text_view_layout(text_view_parse_markdown(source, TextViewMarkdownOptions{}),
		width: width
	)
}

// tvs_first_item is the first text item whose text contains `word`.
fn tvs_first_item(lay TextViewLayout, word string) TextViewItem {
	for item in lay.items {
		if item.kind == .text && item.text.contains(word) {
			return item
		}
	}
	panic('no item with ${word}')
}

fn test_text_view_position_at_points_in_the_text() {
	lay := tvs_layout('Hello **bold** world\n\nSecond paragraph here', 600)
	doc := lay.document
	assert doc.text == 'Hello bold world\nSecond paragraph here'
	first := lay.lines[0]
	mid_y := first.frame.y + first.frame.height / 2
	// Left of the text: the line's start; far right: its end.
	assert text_view_position_at(lay, -20, mid_y) == 0
	assert text_view_position_at(lay, 5000, mid_y) == 'Hello bold world'.len
	// Above everything and below everything.
	assert text_view_position_at(lay, 10, -50) == 0
	// The character under the point, for a double click: "b" of "bold".
	assert text_view_char_at(lay, bold_x(lay) + 1, mid_y) == 'Hello '.len
	assert text_view_position_at(lay, 10, lay.height + 100) == doc.text.len
	// The boundary nearest a point inside a word: just after "bo" in "bold".
	bold := tvs_first_item(lay, 'bold')
	style := tv_text_style(bold.size, bold.bold, bold.italic, bold.mono, lay.style)
	x := bold.text_x + tv_advance('bo', style) + 0.5
	assert text_view_position_at(lay, x, mid_y) == 'Hello bo'.len
	// The second paragraph's line.
	second := tvs_first_item(lay, 'Second')
	p := text_view_position_at(lay, second.text_x - 1, second.frame.y + second.frame.height / 2)
	assert p == 'Hello bold world\n'.len
}

fn test_text_view_position_at_stops_before_a_clamp_ellipsis() {
	for source in ['Hello wörld this is ééééééé ééééééé',
		'Hello world this is plain text'] {
		doc := text_view_parse_markdown(source, TextViewMarkdownOptions{})
		for width in [88.0, 165.0] {
			lay := text_view_layout(doc, width: width, max_lines: 1)
			item := lay.items.filter(it.ellipsis)[0]
			y := item.frame.y + item.frame.height / 2
			for back in [0.0, 0.5, 1.0, 2.0] {
				x := item.text_x + item.advance - back
				for pos in [text_view_position_at(lay, x, y), text_view_char_at(lay, x, y)] {
					assert pos == item.rendered_end
					text_view_check_highlights(lay.document, [
						TextViewHighlight{
							start: 0
							end:   pos
						},
					]) or { panic(err) }
				}
			}
		}
	}
}

fn test_text_view_selected_text_and_highlight() {
	lay := tvs_layout('one `two` three', 400)
	doc := lay.document
	assert text_view_selected_text(doc, 8, 4) == 'two '
	assert text_view_selected_text(doc, -5, 3) == 'one'
	assert text_view_selected_text(doc, 4, 999) == 'two three'
	sel := TextViewSelection{
		anchor: 7
		focus:  4
	}
	start, end := sel.range()
	assert start == 4 && end == 7
	h := text_view_selection_highlight(sel, 0x336699) or { panic('no highlight') }
	assert h.start == 4 && h.end == 7 && h.color == 0x336699
	assert text_view_selection_highlight(TextViewSelection{ anchor: 3, focus: 3 }, 0) == none
	text_view_check_highlights(doc, [h]) or { panic(err) }
}

fn test_text_view_word_at() {
	lay := tvs_layout('call bubble_sort(xs) now — café', 600)
	doc := lay.document
	s, e := text_view_word_at(doc, 7)
	assert doc.text[s..e] == 'bubble_sort'
	s2, e2 := text_view_word_at(doc, doc.text.index('(') or { 0 })
	assert doc.text[s2..e2] == '('
	s3, e3 := text_view_word_at(doc, doc.text.len - 1)
	assert doc.text[s3..e3] == 'café'
	s4, e4 := text_view_word_at(doc, doc.text.len)
	assert doc.text[s4..e4] == 'café'
}

fn test_selectable_text_view_reports_drags_with_the_ibeam() {
	el := rich_text_view(
		id:         'reply'
		frame:      rect(0, 0, 300, 40)
		markdown:   'hello'
		selectable: true
	) or {
		panic(err)
	}
	assert el.draggable
	assert el.action_id == text_view_select_action('reply')
	assert el.cursor == cursor_text
	plain := rich_text_view(id: 'reply', frame: rect(0, 0, 300, 40), markdown: 'hello') or {
		panic(err)
	}
	assert !plain.draggable && plain.cursor == cursor_default
}

fn bold_x(lay TextViewLayout) f64 {
	return tvs_first_item(lay, 'bold').text_x
}

// text_view_piece_keys is how the renderer matches the text pieces of a view
// (by their text) from one build to the next.
fn text_view_piece_keys(el Element, parent string, mut out map[string]string) {
	for i, child in el.children {
		key := reconciliation_child_key(parent, i, child)
		if child.text.len > 0 {
			out[child.text + '@${child.frame.x}:${child.frame.y}'] = key
		}
		text_view_piece_keys(child, key, mut out)
	}
}

fn test_highlights_leave_the_text_pieces_the_same_views() {
	source := 'One `two` three\n\nfour\n\n```v\nfive()\nsix()\n```\n\n- seven'
	plain := rich_text_view(TextViewConfig{
		id:         'reply'
		markdown:   source
		frame:      rect(0, 0, 300, 0)
		selectable: true
	})!
	doc := tvs_layout(source, 300).document
	selected := rich_text_view(TextViewConfig{
		id:         'reply'
		markdown:   source
		frame:      rect(0, 0, 300, 0)
		selectable: true
		highlights: [
			TextViewHighlight{
				start: 1
				end:   doc.text.len - 1
			},
		]
	})!
	mut before := map[string]string{}
	mut after := map[string]string{}
	text_view_piece_keys(plain, '', mut before)
	text_view_piece_keys(selected, '', mut after)
	assert before.len > 4
	// A drag starts on one of these: as a new view it would lose the drag.
	assert after == before
}
