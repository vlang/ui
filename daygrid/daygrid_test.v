module daygrid

import x.json2

const secret = 'TOP-SECRET'
const not_ready = 'daygrid: Grid must be created with new'
const bad_range = 'daygrid: time range is out of range'
const bad_len = 'daygrid: id length is out of range'
const bad_utf8 = 'daygrid: id must be valid UTF-8'
const has_control = 'daygrid: id must not contain control characters'
const has_bidi = 'daygrid: id must not contain bidi controls'
const has_space = 'daygrid: id must not contain white space'
const duplicate = 'daygrid: an event with that id already exists'
const full = 'daygrid: grid is full'
const unknown = 'daygrid: no event has that id'
const bad_pixels = 'daygrid: viewport pixels are out of range'
const bad_view = 'daygrid: viewport time range is out of range'
const bad_min_duration = 'daygrid: min_duration is out of range'
const all_spaces = [0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x20, 0x85, 0xa0, 0x1680, 0x2000, 0x2001, 0x2002,
	0x2003, 0x2004, 0x2005, 0x2006, 0x2007, 0x2008, 0x2009, 0x200a, 0x2028, 0x2029, 0x202f, 0x205f,
	0x3000]!
const all_bidi = [0x061c, 0x200e, 0x200f, 0x202a, 0x202b, 0x202c, 0x202d, 0x202e, 0x2066, 0x2067,
	0x2068, 0x2069]!
const neighbors = [0x21, 0x7e, 0xa1, 0x061b, 0x061d, 0x7ff, 0x800, 0x167f, 0x1681, 0x1fff, 0x200b,
	0x200d, 0x2010, 0x2027, 0x2030, 0x205e, 0x2060, 0x2065, 0x206a, 0x2fff, 0x3001, 0xd7ff, 0xe000,
	0xfffd, 0x10000, 0x10ffff]!
const horizons = [60, 240, 1440, 10080]!

// Call names one call, so a test can run the same call on many grids.
struct Call {
	op    string
	id    string
	start int
	stop  int
}

fn ev(id string, start int, stop int) Event {
	return Event{
		id:        id
		start_min: start
		end_min:   stop
	}
}

fn mk(opts Options) Grid {
	return new(opts) or { panic(err) }
}

fn grid_of(events []Event) Grid {
	mut g := mk(Options{})
	for e in events {
		g.add(e) or { panic(err) }
	}
	return g
}

fn snap(g Grid) string {
	return '${g.initialized}|${g.horizon}|${g.limit}|${g.items}'
}

fn ids(events []Event) []string {
	return events.map(it.id)
}

fn cols(ls []ColumnLayout) []string {
	return ls.map('${it.id}:${it.cluster}/${it.col}+${it.col_span}/${it.total_cols}')
}

fn box(p PlacedEvent) string {
	top := if p.clipped_top { '^' } else { '' }
	bottom := if p.clipped_bottom { 'v' } else { '' }
	return '${p.id}@${p.x},${p.y}+${p.width}x${p.height}${top}${bottom}'
}

fn boxes(g Grid, vp Viewport, expand bool) []string {
	return (g.place(vp, expand) or { panic(err) }).map(box(it))
}

fn slots(s []Slot) []string {
	return s.map('${it.start_min}-${it.end_min}')
}

fn view(start int, stop int) Viewport {
	return Viewport{
		width:      100
		height:     100
		view_start: start
		view_end:   stop
	}
}

fn hit(g Grid, x int, y int, vp Viewport) string {
	r := g.event_at(x, y, vp, true) or { panic(err) }
	return if r.found { r.event.id } else { '-' }
}

fn found(g Grid, id string) string {
	e := g.event(id) or { return '<none>' }
	return '${e.id}:${e.start_min}-${e.end_min}'
}

fn ch(code int) string {
	return rune(code).str()
}

fn imin(a int, b int) int {
	return if a < b { a } else { b }
}

fn imax(a int, b int) int {
	return if a > b { a } else { b }
}

// run performs one call and returns its result as text.
fn run(mut g Grid, c Call) !string {
	match c.op {
		'add' { g.add(ev(c.id, c.start, c.stop))! }
		'update' { g.update(c.id, c.start, c.stop)! }
		'remove' { return g.remove(c.id)!.str() }
		'clear' { return g.clear()!.str() }
		'place' { return g.place(view(c.start, c.stop), true)!.map(box(it)).str() }
		'event_at' { return g.event_at(1, 1, view(c.start, c.stop), true)!.found.str() }
		'conflicts' { return ids(g.conflicts(c.start, c.stop, c.id)!).str() }
		'free_slots' { return slots(g.free_slots(c.start, c.stop, 1)!).str() }
		else { panic('unknown op ${c.op}') }
	}
	return 'ok'
}

fn works(mut g Grid, c Call) string {
	return run(mut g, c) or { panic('${c.op}: ${err}') }
}

// fails runs a call that must fail and checks that it changed nothing and did not repeat the
// secret marker.
fn fails(mut g Grid, c Call, want string) {
	before := snap(g)
	if got := run(mut g, c) {
		assert false, '${c.op} should fail but returned ${got}'
	} else {
		assert err.msg() == want, c.op
		assert !err.msg().contains(secret), c.op
	}
	assert snap(g) == before, c.op
}

fn new_fails(opts Options, want string) {
	if _ := new(opts) {
		assert false, 'new should fail'
	} else {
		assert err.msg() == want
	}
}

fn sample() Grid {
	return grid_of([ev('a', 0, 60), ev('b', 30, 90), ev('c', 120, 150)])
}

fn test_readme_example() {
	mut g := new()!
	g.add(Event{ id: 'review', start_min: 540, end_min: 660 })!
	g.add(Event{ id: 'standup', start_min: 540, end_min: 570 })!
	g.add(Event{ id: 'call', start_min: 560, end_min: 600 })!
	g.add(Event{ id: 'lunch', start_min: 600, end_min: 630 })!
	layout := g.layout(true).map('${it.id}:${it.col}+${it.col_span}/${it.total_cols}')
	assert layout == ['review:0+1/3', 'standup:1+1/3', 'call:2+1/3', 'lunch:1+2/3']
	vp := Viewport{
		width:      300
		height:     600
		view_start: 480
		view_end:   720
		col_gap:    6
	}
	lunch := g.place(vp, true)![3]
	assert lunch.x == 102 && lunch.y == 300 && lunch.width == 198 && lunch.height == 75
	assert g.event_at(150, 310, vp, true)!.event.id == 'lunch'
	assert g.conflicts(590, 610, 'lunch')!.map(it.id) == ['review', 'call']
	assert g.free_slots(480, 720, 30)!.map('${it.start_min}-${it.end_min}') == [
		'480-540',
		'660-720',
	]
	assert snap_move(600, 30, 22, 15, 1440)! == Slot{
		start_min: 615
		end_min:   645
	}
	assert boxes(g, vp, true) == ['review@0,150+96x300', 'standup@102,150+96x75', 'call@204,200+96x100',
		'lunch@102,300+198x75']
}

fn test_new_checks_options() {
	g := new()!
	assert g.horizon == default_horizon_min && g.limit == default_max_events && g.len() == 0
	assert default_horizon_min == 1440 && max_horizon_min == 10080 && max_pixel_coord == 1048576
	for h in [1, max_horizon_min] {
		assert new(horizon_min: h)!.horizon == h
	}
	for m in [1, max_events_limit] {
		assert new(max_events: m)!.limit == m
	}
	for h in [int(min_i32), -1, 0, max_horizon_min + 1, int(max_i32)] {
		new_fails(Options{ horizon_min: h }, 'daygrid: horizon_min is out of range')
	}
	for m in [int(min_i32), -1, 0, max_events_limit + 1, int(max_i32)] {
		new_fails(Options{ max_events: m }, 'daygrid: max_events is out of range')
	}
}

fn test_add_keeps_layout_order_and_checks_events() {
	mut g := mk(Options{})
	g.add(ev('c', 0, 30))!
	g.add(ev('b', 0, 60))!
	g.add(ev('a', 0, 30))!
	g.add(ev('d', 10, 20))!
	g.add(ev('e', 1439, 1440))!
	assert ids(g.events()) == ['b', 'a', 'c', 'd', 'e']
	assert g.len() == 5 && found(g, 'd') == 'd:10-20' && found(g, 'zz') == '<none>'
	assert found(g, '') == '<none>'
	for r in [[-1, 10], [0, 0], [10, 5], [0, 1441], [1440, 1441], [int(min_i32), int(max_i32)]] {
		fails(mut g, Call{ op: 'add', id: 'x', start: r[0], stop: r[1] }, bad_range)
	}
	fails(mut g, Call{ op: 'add', id: 'a', start: 100, stop: 200 }, duplicate)
	fails(mut g, Call{ op: 'add', id: '', start: 0, stop: 10 }, bad_len)
	// The id is checked first, then the times, then whether the id is new.
	fails(mut g, Call{ op: 'add', id: '', start: -1, stop: 0 }, bad_len)
	fails(mut g, Call{ op: 'add', id: 'a', start: -1, stop: 0 }, bad_range)
	g.add(ev('x'.repeat(max_id_bytes), 0, 1))!
	fails(mut g, Call{ op: 'add', id: 'y'.repeat(max_id_bytes + 1), start: 0, stop: 1 }, bad_len)
	assert g.len() == 6
	mut short := mk(horizon_min: 1)
	short.add(ev('only', 0, 1))!
	fails(mut short, Call{ op: 'add', id: 'next', start: 0, stop: 2 }, bad_range)
}

fn test_capacity_is_enforced_at_the_bound() {
	mut g := mk(max_events: 3)
	for i in 0 .. 3 {
		g.add(ev('e${i}', i, i + 1))!
	}
	fails(mut g, Call{ op: 'add', id: 'e9', start: 0, stop: 1 }, full)
	fails(mut g, Call{ op: 'add', id: 'e0', start: 0, stop: 1 }, duplicate)
	g.update('e2', 5, 6)!
	freed := g.remove('e1')!
	assert freed
	g.add(ev('e9', 0, 1))!
	assert ids(g.events()) == ['e0', 'e9', 'e2']
	mut big := mk(max_events: max_events_limit, horizon_min: max_horizon_min)
	for i in 0 .. max_events_limit {
		big.add(ev('e${i}', i, i + 9))!
	}
	assert big.len() == max_events_limit
	fails(mut big, Call{ op: 'add', id: 'extra', start: 0, stop: 1 }, full)
	ls := big.layout(true)
	assert ls.len == max_events_limit
	assert ls.all(it.cluster == 0 && it.total_cols == 9)
	assert ls.all(it.col_span == 1)
	assert ls[1023].col == 1023 % 9 && ls[500].col == 500 % 9
	// A 512-column cluster of 512 single-column events and 512 spans of 511 columns.
	mut wide := mk(max_events: max_events_limit, horizon_min: max_horizon_min)
	wide.add(ev('long', 0, max_horizon_min))!
	for i in 1 .. 512 {
		wide.add(ev('a${i}', 0, 1))!
	}
	for i in 1 .. 513 {
		wide.add(ev('b${i}', i, i + 1))!
	}
	spans := wide.layout(true)
	assert spans.len == max_events_limit
	assert spans.all(it.cluster == 0 && it.total_cols == 512)
	assert spans[..512].all(it.col_span == 1)
	assert spans[512..].all(it.col == 1 && it.col_span == 511)
}

fn test_update_remove_clear_and_event() {
	mut g := sample()
	g.update('c', 0, 200)!
	assert ids(g.events()) == ['c', 'a', 'b'] && found(g, 'c') == 'c:0-200'
	g.update('c', 0, 200)!
	assert ids(g.events()) == ['c', 'a', 'b']
	fails(mut g, Call{ op: 'update', id: 'zz', start: 0, stop: 10 }, unknown)
	fails(mut g, Call{ op: 'update', id: 'a', start: -5, stop: 10 }, bad_range)
	fails(mut g, Call{ op: 'update', id: 'a', start: 0, stop: 1441 }, bad_range)
	fails(mut g, Call{ op: 'update', id: '', start: 0, stop: 10 }, bad_len)
	fails(mut g, Call{ op: 'update', id: 'zz', start: 5, stop: 5 }, bad_range)
	// Calls that change the grid stay outside assert, which V removes under -prod.
	absent := g.remove('zz')!
	assert !absent && g.len() == 3
	removed := g.remove('a')!
	assert removed && ids(g.events()) == ['c', 'b'] && found(g, 'a') == '<none>'
	again := g.remove('a')!
	assert !again && g.len() == 2
	fails(mut g, Call{ op: 'remove', id: '' }, bad_len)
	cleared := g.clear()!
	assert cleared == 2
	assert g.len() == 0 && g.events() == []Event{} && g.layout(true) == []ColumnLayout{}
	none_left := g.clear()!
	assert none_left == 0
	g.add(ev('a', 0, 10))!
	assert ids(g.events()) == ['a']
}

fn test_layout_clusters_columns_and_spans() {
	g := grid_of([ev('x1', 0, 60), ev('x2', 30, 90), ev('x3', 60, 120), ev('y1', 120, 180),
		ev('z1', 200, 300), ev('z2', 200, 240), ev('z3', 210, 230), ev('z4', 240, 300),
		ev('w1', 400, 500), ev('w2', 400, 450), ev('w3', 400, 420), ev('w4', 420, 450),
		ev('w5', 450, 500)])
	assert cols(g.layout(true)) == ['x1:0/0+1/2', 'x2:0/1+1/2', 'x3:0/0+1/2', 'y1:1/0+1/1', 'z1:2/0+1/3',
		'z2:2/1+1/3', 'z3:2/2+1/3', 'z4:2/1+2/3', 'w1:3/0+1/3', 'w2:3/1+1/3', 'w3:3/2+1/3', 'w4:3/2+1/3',
		'w5:3/1+2/3']
	assert cols(g.layout(false)) == ['x1:0/0+1/2', 'x2:0/1+1/2', 'x3:0/0+1/2', 'y1:1/0+1/1',
		'z1:2/0+1/3', 'z2:2/1+1/3', 'z3:2/2+1/3', 'z4:2/1+1/3', 'w1:3/0+1/3', 'w2:3/1+1/3', 'w3:3/2+1/3',
		'w4:3/2+1/3', 'w5:3/1+1/3']
	// The longer event at the same start takes the left column, and a column frees at the end.
	f := grid_of([ev('p', 0, 10), ev('q', 0, 5), ev('r', 5, 10), ev('s', 2, 8)])
	assert cols(f.layout(true)) == ['p:0/0+1/3', 'q:0/1+1/3', 's:0/2+1/3', 'r:0/1+1/3']
	// An event spans to the last column when every column to its right is free.
	h := grid_of([ev('long', 0, 100), ev('mid', 0, 50), ev('tiny', 0, 10), ev('late', 60, 100)])
	assert cols(h.layout(true)) == ['long:0/0+1/3', 'mid:0/1+1/3', 'tiny:0/2+1/3', 'late:0/1+2/3']
}

fn test_place_projects_minutes_and_columns() {
	g := grid_of([ev('a', 60, 180), ev('b', 120, 150), ev('c', 150, 240), ev('d', 235, 240),
		ev('e', 300, 360)])
	mut vp := Viewport{
		x:          10
		y:          20
		width:      90
		height:     120
		view_start: 120
		view_end:   240
		col_gap:    3
	}
	want := ['a@10,20+43x60^', 'b@56,20+44x30', 'c@56,50+44x90', 'd@10,135+43x5']
	assert boxes(g, vp, true) == want && boxes(g, vp, false) == want
	// A box raised to min_height moves up so it stays inside the viewport.
	vp = Viewport{
		...vp
		min_height: 20
	}
	assert boxes(g, vp, true) == ['a@10,20+43x60^', 'b@56,20+44x30', 'c@56,50+44x90', 'd@10,120+43x20']
	// Clipped at the bottom too, and floors that do not divide evenly.
	assert boxes(g, view(130, 140), true) == ['a@0,0+50x100^v', 'b@50,0+50x100^v']
	odd := grid_of([ev('a', 1, 4), ev('b', 2, 7)])
	assert boxes(odd, view(0, 7), true) == ['a@0,14+50x43', 'b@50,28+50x72']
	// Only b is visible, but it keeps the column of its cluster.
	assert boxes(odd, view(4, 5), true) == ['b@50,0+50x100^v']
	assert boxes(odd, view(7, 9), true) == []string{} && boxes(grid_of([]Event{}), view(0, 9), true) == []string{}
}

fn test_place_drops_a_gap_that_does_not_fit_and_keeps_inside() {
	g := grid_of([ev('m', 0, 30), ev('n', 0, 30), ev('o', 0, 30)])
	mut vp := Viewport{
		width:      10
		height:     60
		view_start: 0
		view_end:   60
		col_gap:    5
	}
	assert boxes(g, vp, true) == ['m@0,0+3x30', 'n@3,0+3x30', 'o@6,0+4x30']
	vp = Viewport{
		...vp
		col_gap: 4
	}
	assert boxes(g, vp, true) == ['m@0,0+0x30', 'n@4,0+1x30', 'o@9,0+1x30']
	vp = Viewport{
		...vp
		col_gap: 3
	}
	assert boxes(g, vp, true) == ['m@0,0+1x30', 'n@4,0+1x30', 'o@8,0+2x30']
	vp = Viewport{
		...vp
		width:   2
		col_gap: 0
	}
	assert boxes(g, vp, true) == ['m@0,0+0x30', 'n@0,0+1x30', 'o@1,0+1x30']
	vp = Viewport{
		x:          -7
		y:          -9
		width:      1
		height:     7
		view_start: 0
		view_end:   60
	}
	assert boxes(g, vp, true) == ['m@-7,-9+0x3', 'n@-7,-9+0x3', 'o@-7,-9+1x3']
	two := grid_of([ev('a', 0, 1440), ev('b', 0, 720)])
	m := max_pixel_coord
	vp = Viewport{
		x:          m
		y:          m
		width:      m
		height:     m
		view_start: 0
		view_end:   1440
		col_gap:    m
		min_height: m
	}
	assert boxes(two, vp, true) == ['a@1048576,1048576+524288x1048576',
		'b@1572864,1048576+524288x1048576']
	vp = Viewport{
		x:          -m
		y:          -m
		width:      m
		height:     1
		view_start: 0
		view_end:   1440
	}
	assert boxes(two, vp, true) == ['a@-1048576,-1048576+524288x1', 'b@-524288,-1048576+524288x1']
}

fn test_place_checks_the_viewport() {
	mut g := sample()
	ok := Viewport{
		width:      100
		height:     50
		view_start: 0
		view_end:   1440
	}
	m := max_pixel_coord
	good := [Viewport{
		...ok
		x: -m
	}, Viewport{
		...ok
		y: m
	}, Viewport{
		...ok
		width: m
	}, Viewport{
		...ok
		height: m
	}, Viewport{
		...ok
		col_gap: m
	}, Viewport{
		...ok
		min_height: 50
	}]
	for vp in good {
		assert g.place(vp, true)!.len == 3
	}
	assert g.place(Viewport{ ...ok, view_start: 149 }, true)!.map(it.id) == ['c']
	assert g.place(Viewport{ ...ok, view_start: 150 }, true)!.len == 0
	bad := [Viewport{
		...ok
		x: -m - 1
	}, Viewport{
		...ok
		x: m + 1
	}, Viewport{
		...ok
		y: -m - 1
	}, Viewport{
		...ok
		y: m + 1
	}, Viewport{
		...ok
		width: 0
	}, Viewport{
		...ok
		width: m + 1
	}, Viewport{
		...ok
		height: 0
	}, Viewport{
		...ok
		height: m + 1
	}, Viewport{
		...ok
		col_gap: -1
	}, Viewport{
		...ok
		col_gap: m + 1
	}, Viewport{
		...ok
		min_height: 0
	}, Viewport{
		...ok
		min_height: 51
	}]
	for vp in bad {
		before := snap(g)
		if _ := g.place(vp, true) {
			assert false, 'place should fail'
		} else {
			assert err.msg() == bad_pixels
		}
		if _ := g.event_at(0, 0, vp, true) {
			assert false, 'event_at should fail'
		} else {
			assert err.msg() == bad_pixels
		}
		assert snap(g) == before
	}
	for r in [[-1, 10], [10, 10], [10, 9], [0, 1441]] {
		fails(mut g, Call{ op: 'place', start: r[0], stop: r[1] }, bad_view)
		fails(mut g, Call{ op: 'event_at', start: r[0], stop: r[1] }, bad_view)
	}
	assert Viewport{}.min_height == 1
}

fn test_event_at_returns_the_last_box_holding_the_pixel() {
	g := grid_of([ev('a', 0, 60), ev('b', 60, 62), ev('c', 30, 90)])
	vp := Viewport{
		width:      100
		height:     100
		view_start: 0
		view_end:   100
		min_height: 10
	}
	assert boxes(g, vp, true) == ['a@0,0+50x60', 'c@50,30+50x60', 'b@0,60+50x10']
	pixels := [[0, 0], [49, 0], [50, 0], [10, 59], [10, 60], [10, 69], [10, 70], [99, 89], [100,
		50], [50, 90], [-1, 0], [0, -1], [60, 30]]
	assert pixels.map(hit(g, it[0], it[1], vp)) == ['a', 'a', '-', 'a', 'b', 'b', '-', 'c', '-',
		'-', '-', '-', 'c']
	// min_height makes t1 overlap t2, and the later box in place order wins.
	t := grid_of([ev('t1', 0, 1), ev('t2', 1, 50)])
	assert boxes(t, vp, true) == ['t1@0,0+100x10', 't2@0,1+100x49']
	assert hit(t, 5, 0, vp) == 't1' && hit(t, 5, 5, vp) == 't2' && hit(t, 5, 50, vp) == '-'
	r := g.event_at(-1, -1, vp, true)!
	assert !r.found && r.event == PlacedEvent{}
	h := g.event_at(60, 30, vp, false)!
	assert h.found && h.event.id == 'c' && h.event.col == 1 && h.event.total_cols == 2
	assert h.event.start_min == 30 && h.event.end_min == 90 && h.event.cluster == 0
}

fn test_conflicts() {
	mut g := grid_of([ev('a', 0, 60), ev('b', 30, 90), ev('c', 90, 120), ev('d', 0, 1440)])
	assert works(mut g, Call{ op: 'conflicts', start: 60, stop: 90 }) == "['d', 'b']"
	assert works(mut g, Call{ op: 'conflicts', id: 'd', start: 60, stop: 90 }) == "['b']"
	assert works(mut g, Call{ op: 'conflicts', start: 89, stop: 90 }) == "['d', 'b']"
	assert works(mut g, Call{ op: 'conflicts', id: 'b', start: 90, stop: 91 }) == "['d', 'c']"
	assert works(mut g, Call{ op: 'conflicts', id: 'd', start: 120, stop: 121 }) == '[]'
	assert works(mut g, Call{ op: 'conflicts', id: 'zz', start: 0, stop: 1440 }) == "['d', 'a', 'b', 'c']"
	for r in [[-1, 10], [10, 10], [0, 1441]] {
		fails(mut g, Call{ op: 'conflicts', start: r[0], stop: r[1] }, bad_range)
	}
	fails(mut g, Call{ op: 'conflicts', id: ' ', start: 0, stop: 10 }, has_space)
	fails(mut g, Call{ op: 'conflicts', id: 'x'.repeat(max_id_bytes + 1), start: 0, stop: 10 }, bad_len)
}

fn test_free_slots() {
	mut g := grid_of([ev('a', 60, 120), ev('b', 90, 150), ev('c', 150, 180), ev('d', 240, 250),
		ev('e', 300, 330), ev('f', 320, 400)])
	assert slots(g.free_slots(0, 480, 1)!) == ['0-60', '180-240', '250-300', '400-480']
	assert slots(g.free_slots(0, 480, 60)!) == ['0-60', '180-240', '400-480']
	assert slots(g.free_slots(100, 260, 1)!) == ['180-240', '250-260']
	assert slots(g.free_slots(100, 260, 60)!) == ['180-240']
	assert slots(g.free_slots(0, 60, 60)!) == ['0-60']
	assert slots(g.free_slots(60, 180, 1)!) == []string{}
	assert slots(g.free_slots(0, 1440, 1040)!) == ['400-1440']
	assert slots(g.free_slots(170, 245, 5)!) == ['180-240']
	empty := grid_of([]Event{})
	assert slots(empty.free_slots(0, 1440, 1440)!) == ['0-1440']
	assert slots(empty.free_slots(10, 20, 1)!) == ['10-20']
	for r in [[-1, 10], [10, 10], [0, 1441]] {
		fails(mut g, Call{ op: 'free_slots', start: r[0], stop: r[1] }, bad_range)
	}
	assert slots(g.free_slots(0, 1440, 1041)!) == []string{}
	for d in [0, 481, int(min_i32), int(max_i32)] {
		if _ := g.free_slots(0, 480, d) {
			assert false, 'free_slots should fail'
		} else {
			assert err.msg() == bad_min_duration
		}
	}
	assert slots(g.free_slots(0, 480, 480)!) == []string{}
}

fn test_snap_move() {
	cases := [[600, 30, 22, 15, 1440, 615], [600, 30, 23, 15, 1440, 630], [600, 30, -8, 15, 1440,
		585], [600, 30, -7, 15, 1440, 600], [600, 30, min_int, 15, 1440, 0],
		[0, 30, max_int, 15, 1440, 1410], [600, 30, max_int, 15, 1440, 1410],
		[1, 1, min_int, 1, 10, 0], [1, 1, max_int, 1, 10, 9], [0, 1, 10079, 1, 10080, 10079],
		[10079, 1, -10079, 1, 10080, 0], [1400, 30, 0, 15, 1440, 1395], [1410, 30, 5, 15, 1440,
			1410], [5, 10, 0, 10, 1440, 10], [0, 1440, 100, 1, 1440, 0], [4, 3, 0, 1, 7, 4],
		[0, 1, -1, 1, 1, 0], [7, 10, 0, 7, 100, 7], [3, 10, 0, 7, 100, 0], [4, 10, -1, 7, 100,
			0]]
	for c in cases {
		s := snap_move(c[0], c[1], c[2], c[3], c[4])!
		assert s.start_min == c[5] && s.end_min == c[5] + c[1], c.str()
	}
	bad := [[0, 30, 0, 15, 0, 1], [0, 30, 0, 15, max_horizon_min + 1, 1], [0, 30, 0, 0, 1440, 2],
		[0, 30, 0, 1441, 1440, 2], [0, 0, 0, 15, 1440, 3], [0, 1441, 0, 15, 1440, 3],
		[-1, 30, 0, 15, 1440, 4], [1411, 30, 0, 15, 1440, 4]]
	msgs := ['', 'horizon_min', 'slot_min', 'duration', 'start_min']
	for c in bad {
		if _ := snap_move(c[0], c[1], c[2], c[3], c[4]) {
			assert false, c.str()
		} else {
			assert err.msg() == 'daygrid: ${msgs[c[5]]} is out of range', c.str()
		}
	}
	assert snap_move(1410, 30, 0, 1440, 1440)!.start_min == 1410
	assert snap_move(0, 30, 0, 15, max_horizon_min)!.end_min == 30
}

fn test_snap_resize() {
	cases := [[540, 570, -40, 15, 30, 1440, 570], [540, 570, -1000, 15, 30, 1440, 570],
		[540, 570, 1000000, 15, 30, 1440, 1440], [540, 570, 7, 15, 30, 1440, 570],
		[540, 570, 8, 15, 30, 1440, 585], [1400, 1430, max_int, 15, 20, 1440, 1440],
		[540, 570, max_int, 15, 30, 1440, 1440], [540, 600, min_int, 15, 30, 1440, 570],
		[0, 2, min_int, 1, 1, 10, 1], [0, 2, max_int, 1, 1, 10, 10], [0, 10, min_int, 5, 1, 1440,
			1], [0, 1, 0, 1, 1, 1, 1], [100, 110, 3, 7, 1, 1440, 112],
		[1430, 1440, 0, 60, 10, 1440, 1440]]
	for c in cases {
		s := snap_resize(c[0], c[1], c[2], c[3], c[4], c[5])!
		assert s.start_min == c[0] && s.end_min == c[6], c.str()
	}
	bad := [[0, 10, 0, 5, 1, 0, 1], [0, 10, 0, 0, 1, 1440, 2], [0, 10, 0, 1441, 1, 1440, 2],
		[-1, 10, 0, 5, 1, 1440, 3], [10, 10, 0, 5, 1, 1440, 3], [0, 1441, 0, 5, 1, 1440, 3],
		[0, 10, 0, 5, 0, 1440, 4], [1430, 1440, 0, 5, 11, 1440, 4]]
	msgs := ['', 'horizon_min', 'slot_min', 'time range', 'min_duration']
	for c in bad {
		if _ := snap_resize(c[0], c[1], c[2], c[3], c[4], c[5]) {
			assert false, c.str()
		} else {
			assert err.msg() == 'daygrid: ${msgs[c[6]]} is out of range', c.str()
		}
	}
	assert snap_resize(1430, 1440, 0, 5, 10, 1440)!.end_min == 1440
}

fn bad_utf8_ids() []string {
	raw := [[u8(0xc2)], [u8(0xe2), 0x82], [u8(0xf0), 0x9f, 0x98], [u8(0x80)], [u8(0xbf)],
		[u8(0xc0), 0xaf], [u8(0xc1), 0xbf], [u8(0xe0), 0x80, 0xaf], [u8(0xe0), 0x9f, 0xbf],
		[u8(0xf0), 0x80, 0x80, 0xaf], [u8(0xf0), 0x8f, 0xbf, 0xbf], [u8(0xed), 0xa0, 0x80],
		[u8(0xed), 0xbf, 0xbf], [u8(0xf4), 0x90, 0x80, 0x80], [u8(0xf5), 0x80, 0x80, 0x80], [u8(0xfe)],
		[u8(0xff)], [u8(0xc2), 0x41], [u8(0xe2), 0x28, 0xa1]]
	return raw.map(it.bytestr())
}

// refused checks that every call taking an id refuses it with the same error.
fn refused(id string, want string) {
	mut g := sample()
	fails(mut g, Call{ op: 'add', id: id, start: 0, stop: 10 }, want)
	fails(mut g, Call{ op: 'update', id: id, start: 0, stop: 10 }, want)
	fails(mut g, Call{ op: 'remove', id: id }, want)
	fails(mut g, Call{ op: 'conflicts', id: id, start: 0, stop: 10 }, want)
	assert found(g, id) == '<none>'
}

fn test_ids_must_be_valid_utf8() {
	for b in bad_utf8_ids() {
		refused(secret + b, bad_utf8)
		refused(b + secret, bad_utf8)
	}
	refused('id' + [u8(0xc2)].bytestr(), bad_utf8)
	refused(secret + [u8(0xf0), 0x9f, 0x98].bytestr(), bad_utf8)
}

fn test_ids_refuse_controls_bidi_and_white_space() {
	for b in 0 .. 0x20 {
		refused(secret + [u8(b)].bytestr(), has_control)
	}
	refused(secret + [u8(0x7f)].bytestr(), has_control)
	for code in 0x80 .. 0xa0 {
		refused(secret + ch(code), has_control)
	}
	assert all_bidi.len == 12 && all_spaces.len == 25
	for code in all_bidi {
		refused(secret + ch(code) + 'z', has_bidi)
	}
	for code in all_spaces {
		want := if code < 0x20 || code == 0x85 { has_control } else { has_space }
		refused(secret + ch(code) + 'z', want)
	}
}

fn test_neighbors_of_refused_characters_are_accepted() {
	mut g := mk(Options{})
	for i, code in neighbors {
		id := 'n' + ch(code)
		g.add(ev(id, i, i + 1))!
		g.update(id, i, i + 2)!
		assert found(g, id) == '${id}:${i}-${i + 2}'
		assert g.conflicts(i, i + 1, id)!.len == imin(i, 1)
	}
	assert g.len() == neighbors.len
	for code in neighbors {
		removed := g.remove('n' + ch(code))!
		assert removed
	}
	assert g.len() == 0
	g.add(ev(ch(0xe9).repeat(max_id_bytes / 2), 0, 1))!
	fails(mut g, Call{ op: 'add', id: 'a' + ch(0xe9).repeat(max_id_bytes / 2), start: 0, stop: 1 },
		bad_len)
}

fn check_unusable(mut g Grid) {
	for c in [Call{
		op:    'add'
		id:    'a'
		start: 0
		stop:  1
	}, Call{
		op:    'update'
		id:    'a'
		start: 0
		stop:  1
	}, Call{
		op: 'remove'
		id: 'a'
	}, Call{
		op: 'clear'
	}, Call{
		op:    'place'
		start: 0
		stop:  1
	}, Call{
		op:    'event_at'
		start: 0
		stop:  1
	}, Call{
		op:    'conflicts'
		start: 0
		stop:  1
	}, Call{
		op:    'free_slots'
		start: 0
		stop:  1
	}] {
		fails(mut g, c, not_ready)
	}
	assert found(g, 'a') == '<none>' && g.len() == 0 && g.events() == []Event{}
	assert g.layout(true) == []ColumnLayout{} && g.layout(false) == []ColumnLayout{}
}

fn test_zero_value_fails_closed() {
	mut zero := Grid{}
	check_unusable(mut zero)
}

fn test_json_decoding_cannot_make_a_usable_grid() {
	items := '"items":[{"id":"a","start_min":0,"end_min":10}]'
	mut decoded := json2.decode[Grid]('{"initialized":true,"horizon":1440,"limit":9,${items}}')!
	assert !decoded.initialized && decoded.horizon == 0 && decoded.limit == 0
	assert decoded.items.len == 0
	check_unusable(mut decoded)
}

fn test_every_change_leaves_a_copy_alone() {
	base := sample()
	want := snap(base)
	calls := [Call{
		op:    'add'
		id:    'n'
		start: 5
		stop:  6
	}, Call{
		op:    'update'
		id:    'b'
		start: 0
		stop:  1440
	}, Call{
		op: 'remove'
		id: 'a'
	}, Call{
		op: 'clear'
	}]
	for c in calls {
		mut fresh := base
		works(mut fresh, c)
		assert snap(fresh) != want, c.op
		assert snap(base) == want, c.op
		// The copy keeps its own events when another copy changes next.
		changed := snap(fresh)
		mut again := base
		works(mut again, c)
		works(mut again, Call{ op: 'add', id: 'later', start: 0, stop: 1 })
		assert snap(fresh) == changed && snap(base) == want, c.op
	}
	mut left := base
	mut right := base
	left.update('a', 200, 300)!
	right.add(ev('r', 0, 1))!
	assert ids(left.events()) == ['b', 'c', 'a'] && ids(right.events()) == ['a', 'r', 'b', 'c']
	assert ids(base.events()) == ['a', 'b', 'c']
}

fn test_events_returns_a_copy() {
	// The grid is mut so that V allows writing to the list at all; the copy is what is tested.
	mut g := sample()
	mut list := g.events()
	list[0] = ev('zz', 0, 1)
	list << ev('yy', 0, 1)
	assert ids(g.events()) == ['a', 'b', 'c'] && found(g, 'zz') == '<none>'
	g.add(ev('d', 0, 1))!
	assert ids(list) == ['zz', 'b', 'c', 'yy']
}

// The rest checks random schedules against what the README promises, by brute force.

struct Rng {
mut:
	state u64
}

fn (mut r Rng) below(n int) int {
	r.state = r.state * 6364136223846793005 + 1442695040888963407
	return int((r.state >> 33) % u64(n))
}

fn overlap(a ColumnLayout, b ColumnLayout) bool {
	return a.start_min < b.end_min && b.start_min < a.end_min
}

fn check_layout(g Grid, expand bool) {
	es := g.events()
	ls := g.layout(expand)
	assert ls.len == es.len
	for i, l in ls {
		assert l.id == es[i].id && l.start_min == es[i].start_min && l.end_min == es[i].end_min
		if i == 0 {
			assert l.cluster == 0
		} else {
			assert before(es[i - 1], es[i])
			mut reach := 0
			for o in ls[..i] {
				if o.cluster == ls[i - 1].cluster {
					reach = imax(reach, o.end_min)
				}
			}
			step := if l.start_min < reach { 0 } else { 1 }
			assert l.cluster == ls[i - 1].cluster + step
		}
		// The column is the leftmost one that no earlier overlapping event uses.
		mut want := 0
		for ls[..i].any(overlap(it, l) && it.col == want) {
			want++
		}
		assert l.col == want
		// total_cols is the most events of the cluster that cover one minute.
		mut most := 0
		for o in ls {
			if o.cluster == l.cluster {
				most = imax(most, ls.filter(it.start_min <= o.start_min && o.start_min < it.end_min).len)
			}
		}
		assert l.total_cols == most
		assert l.col_span >= 1 && l.col + l.col_span <= l.total_cols
		if !expand {
			assert l.col_span == 1
		}
		for c in l.col + 1 .. l.col + l.col_span {
			assert !ls.any(overlap(it, l) && it.col == c)
		}
		if expand && l.col + l.col_span < l.total_cols {
			assert ls.any(overlap(it, l) && it.col == l.col + l.col_span)
		}
		for o in ls[..i] {
			if overlap(o, l) {
				assert o.cluster == l.cluster
				assert o.col + o.col_span <= l.col || l.col + l.col_span <= o.col
			}
		}
	}
}

fn check_free_slots(g Grid, start int, stop int, least int) {
	mut busy := []bool{len: stop - start}
	for e in g.events() {
		for t in imax(e.start_min, start) .. imin(e.end_min, stop) {
			busy[t - start] = true
		}
	}
	mut want := []string{}
	mut t := 0
	for t < busy.len {
		mut u := t
		for u < busy.len && !busy[u] {
			u++
		}
		if u - t >= least {
			want << '${t + start}-${u + start}'
		}
		t = u + 1
	}
	assert slots(g.free_slots(start, stop, least) or { panic(err) }) == want
}

fn check_place(g Grid, vp Viewport, expand bool) {
	ps := g.place(vp, expand) or { panic(err) }
	ls := g.layout(expand).filter(it.end_min > vp.view_start && it.start_min < vp.view_end)
	assert ps.len == ls.len
	for i, p in ps {
		assert p.ColumnLayout == ls[i]
		assert p.x >= vp.x && p.width >= 0 && p.x + p.width <= vp.x + vp.width
		assert p.y >= vp.y && p.height >= vp.min_height && p.y + p.height <= vp.y + vp.height
		assert p.clipped_top == (p.start_min < vp.view_start)
		assert p.clipped_bottom == (p.end_min > vp.view_end)
		if p.col + p.col_span == p.total_cols {
			assert p.x + p.width == vp.x + vp.width
		}
		for o in ps[..i] {
			if overlap(o.ColumnLayout, p.ColumnLayout) {
				assert o.x + o.width <= p.x || p.x + p.width <= o.x
			}
		}
	}
}

fn test_random_schedules_match_the_readme() {
	mut r := Rng{
		state: 20261208
	}
	mut events := 0
	mut widest := 0
	mut spans := 0
	mut gaps := 0
	for round in 0 .. 240 {
		horizon := horizons[r.below(horizons.len)]
		mut g := mk(horizon_min: horizon)
		count := r.below(28)
		longest := 1 + r.below(horizon / 3 + 1)
		for k in 0 .. count {
			start := r.below(horizon)
			stop := imin(horizon, start + 1 + r.below(longest))
			g.add(ev('e${k}', start, stop))!
		}
		changes := r.below(5)
		for _ in 0 .. changes {
			if g.len() == 0 {
				break
			}
			pick := r.below(g.len())
			id := g.events()[pick].id
			if r.below(3) == 0 {
				removed := g.remove(id)!
				assert removed
			} else {
				start := r.below(horizon)
				g.update(id, start, imin(horizon, start + 1 + r.below(longest)))!
			}
		}
		check_layout(g, true)
		check_layout(g, false)
		events += g.len()
		for l in g.layout(true) {
			widest = imax(widest, l.total_cols)
			if l.col_span > 1 {
				spans++
			}
		}
		a := r.below(horizon)
		b := a + 1 + r.below(horizon - a)
		check_free_slots(g, a, b, 1 + r.below(b - a))
		check_free_slots(g, 0, horizon, 1)
		gaps += g.free_slots(0, horizon, 1)!.len
		want := g.events().filter(it.start_min < b && a < it.end_min).map(it.id)
		assert ids(g.conflicts(a, b, '')!) == want, 'round ${round}'
		// Each draw gets its own statement, because C leaves the order of initializers unspecified.
		vx := r.below(101) - 50
		vy := r.below(101) - 50
		vw := 1 + r.below(400)
		vh := 30 + r.below(800)
		gap := r.below(21)
		shortest := 1 + r.below(30)
		vp := Viewport{
			x:          vx
			y:          vy
			width:      vw
			height:     vh
			view_start: a
			view_end:   b
			col_gap:    gap
			min_height: shortest
		}
		check_place(g, vp, true)
		check_place(g, vp, false)
		px := vp.x + r.below(vp.width)
		py := vp.y + r.below(vp.height)
		boxes_now := g.place(vp, true)!.filter(px >= it.x && px < it.x + it.width && py >= it.y
			&& py < it.y + it.height)
		top := if boxes_now.len == 0 { '-' } else { boxes_now.last().id }
		assert hit(g, px, py, vp) == top
	}
	// The bounds catch a generator that stopped making overlaps, spans or gaps. This seed gives
	// 3151 events, at most 10 columns, 215 spans and 1205 gaps.
	assert events > 2000 && widest >= 5 && spans > 100 && gaps > 1000
}
