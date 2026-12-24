module ui

// child_origin_screen returns the origin passed to children of a `.screen`
// element. Screen children carry absolute window coordinates, so the incoming
// offsets are passed through unchanged.
pub fn child_origin_screen(off_x f64, off_y f64) (f64, f64) {
	return off_x, off_y
}

// child_origin_view returns the origin passed to children of a `.view`
// element. View children carry frames relative to the view's own frame, so the
// view's origin is added to the incoming offsets.
pub fn child_origin_view(view Element, off_x f64, off_y f64) (f64, f64) {
	x := view.frame.x + off_x
	y := view.frame.y + off_y
	return x, y
}
