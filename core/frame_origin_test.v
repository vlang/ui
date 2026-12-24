module ui

fn test_child_origin_screen_preserves_offsets() {
	x, y := child_origin_screen(12.0, 34.0)
	assert x == 12.0
	assert y == 34.0
}

fn test_child_origin_view_adds_frame_origin() {
	view := Element{
		kind:  .view
		frame: Rect{
			x:      100
			y:      50
			width:  200
			height: 100
		}
	}
	x, y := child_origin_view(view, 10.0, 20.0)
	assert x == 110.0
	assert y == 70.0
}

fn test_child_origin_nested_views_accumulate() {
	root := Element{
		kind:  .view
		frame: Rect{ x: 10, y: 20 }
	}
	child := Element{
		kind:  .view
		frame: Rect{ x: 5, y: 7 }
	}
	x1, y1 := child_origin_view(root, 0, 0)
	x2, y2 := child_origin_view(child, x1, y1)
	assert x2 == 15.0
	assert y2 == 27.0
}
