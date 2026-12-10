module main

import ui

fn find_resizable_rectangles_element(element ui.Element, id string) ?ui.Element {
	if element.id == id {
		return element
	}
	for child in element.children {
		if found := find_resizable_rectangles_element(child, id) {
			return found
		}
	}
	return none
}

fn test_resizable_rectangles_has_original_color_order() {
	app := initial_resizable_rectangles()
	assert app.colors.len == 4
	assert app.colors.map(it.name) == ['Red', 'Green', 'Blue', 'Pink']
}

fn test_resizable_rectangles_share_extra_width() {
	app := initial_resizable_rectangles()
	initial_root := ui.element_from_vml_model(resizable_rectangles_vml_source, app, ui.rect(0, 0, resizable_rectangles_width, resizable_rectangles_height)) or {
		panic(err)
	}
	wide_root := ui.element_from_vml_model(resizable_rectangles_vml_source, app, ui.rect(0, 0, 760, resizable_rectangles_height)) or { panic(err) }
	initial_card := find_resizable_rectangles_element(initial_root, 'card') or {
		panic('missing initial card')
	}
	wide_card := find_resizable_rectangles_element(wide_root, 'card') or {
		panic('missing wide card')
	}
	assert initial_card.children.len == 6
	assert wide_card.children.len == 6
	assert wide_card.children[2].frame.width > initial_card.children[2].frame.width
	assert wide_card.children[2].box.radius == 10
	assert wide_card.children[2].children[0].frame.y > 0
	assert wide_card.children[2].children[0].frame.height == 20
	assert wide_card.children[5].key == '4'
}
