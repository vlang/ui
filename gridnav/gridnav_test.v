module gridnav

import x.json2

const not_constructed = 'gridnav: construct the grid with new_grid'
const bad_size = 'gridnav: a grid has 1 to 1000000 rows and 1 to 100000 columns'
const bad_page = 'gridnav: page_rows must be between 1 and 10000'
const bad_direction = 'gridnav: unknown direction'
const bad_cell = 'gridnav: cell is outside the grid'
const bad_row = 'gridnav: row is outside the grid'
const bad_col = 'gridnav: column is outside the grid'
const bad_viewport = 'gridnav: the viewport has more than max_rows rows or max_cols columns'
const bad_frozen_rows = 'gridnav: frozen_rows must fit the grid and be below visible_rows'
const bad_frozen_cols = 'gridnav: frozen_cols must fit the grid and be below visible_cols'
const bad_scroll_row = 'gridnav: scroll_row must be at least frozen_rows'
const bad_scroll_col = 'gridnav: scroll_col must be at least frozen_cols'

const directions = [Direction.up, .down, .left, .right]!

enum Act {
	step
	page
	home
	end
	tab
	cell
	row
	col
	all
	resize
}

// Step is one call. What a and b mean depends on act: a direction, a flag, a cell or a size.
struct Step {
	act    Act
	a      int
	b      int
	extend bool
}

// run also checks what the call returns: the active cell after a move or tab, and the selection
// after a select call. It returns an error instead of asserting, because -prod removes asserts.
fn (s Step) run(mut n GridNav) ! {
	match s.act {
		.step, .page, .home, .end, .tab {
			cell := s.go(mut n)!
			if cell != n.active() {
				return error('${s} returned ${cell}, but the active cell is ${n.active()}')
			}
		}
		.cell, .row, .col, .all {
			range := s.choose(mut n)!
			if range != n.selection() {
				return error('${s} returned ${range}, but the selection is ${n.selection()}')
			}
		}
		.resize {
			n.resize(s.a, s.b)!
		}
	}
}

fn (s Step) go(mut n GridNav) !Cell {
	return match s.act {
		.step { n.move(directions[s.a], s.extend)! }
		.page { n.move_page(s.a == 1, s.extend)! }
		.home { n.move_home(s.a == 1, s.extend)! }
		.end { n.move_end(s.a == 1, s.extend)! }
		.tab { n.tab(s.a == 1)! }
		else { error('${s.act} does not return a cell') }
	}
}

fn (s Step) choose(mut n GridNav) !CellRange {
	return match s.act {
		.cell { n.select_cell(Cell{s.a, s.b}, s.extend)! }
		.row { n.select_row(s.a, s.extend)! }
		.col { n.select_col(s.a, s.extend)! }
		.all { n.select_all()! }
		else { error('${s.act} does not return a range') }
	}
}

fn failure(mut n GridNav, s Step) string {
	s.run(mut n) or { return err.msg() }
	return ''
}

fn config_error(cfg GridConfig) string {
	new_grid(cfg) or { return err.msg() }
	return ''
}

fn move_error(mut n GridNav, dir Direction) string {
	n.move(dir, false) or { return err.msg() }
	return ''
}

fn scroll_error(n GridNav, vp Viewport) string {
	n.scroll_into_view(vp) or { return err.msg() }
	return ''
}

fn say(n GridNav) string {
	s := n.selection()
	return '${n.active().row},${n.active().col} in ${s.top},${s.left}..${s.bottom},${s.right}'
}

fn grid_at(rows int, cols int, row int, col int) !GridNav {
	mut n := new_grid(GridConfig{ rows: rows, cols: cols, page_rows: 3 })!
	n.select_cell(Cell{row, col}, false)!
	return n
}

// Model is a second implementation that lists every selected cell in reading order. It compares
// and counts cells one at a time and never computes the edges of a range.
struct Model {
	cfg    GridConfig
	anchor Cell
	active Cell
	picked []Cell
}

fn (m Model) cells() []Cell {
	mut all := []Cell{cap: m.cfg.rows * m.cfg.cols}
	for row in 0 .. m.cfg.rows {
		for col in 0 .. m.cfg.cols {
			all << Cell{row, col}
		}
	}
	return all
}

// between is true for a, for b and for every number on the way from one to the other.
fn between(value int, a int, b int) bool {
	return (value - a) * (value - b) <= 0
}

fn place_of(cells []Cell, c Cell) int {
	for i, other in cells {
		if other == c {
			return i
		}
	}
	return -1
}

fn (m Model) pick(active Cell, extend bool) Model {
	start := if extend { m.anchor } else { active }
	mut picked := []Cell{}
	for c in m.cells() {
		if between(c.row, start.row, active.row) && between(c.col, start.col, active.col) {
			picked << c
		}
	}
	return Model{ ...m, anchor: start, active: active, picked: picked }
}

fn (m Model) walk(row_step int, col_step int, times int) Cell {
	cells := m.cells()
	mut at := m.active
	for _ in 0 .. times {
		next := Cell{at.row + row_step, at.col + col_step}
		if place_of(cells, next) >= 0 {
			at = next
		}
	}
	return at
}

fn (m Model) tabbed(backward bool) Model {
	if m.picked.len > 1 {
		turned := if backward { m.picked.reverse() } else { m.picked.clone() }
		next := (place_of(turned, m.active) + 1) % turned.len
		return Model{ ...m, active: turned[next] }
	}
	cells := m.cells()
	now := place_of(cells, m.active)
	place := if backward { now - 1 } else { now + 1 }
	if place < 0 || place == cells.len {
		return m
	}
	if !m.cfg.wrap_tab && cells[place].row != m.active.row {
		return m
	}
	return m.pick(cells[place], false)
}

fn (m Model) resized(rows int, cols int) Model {
	cfg := GridConfig{ ...m.cfg, rows: rows, cols: cols }
	next := Model{ ...m, cfg: cfg }
	mut picked := []Cell{}
	for c in m.picked {
		moved := next.pulled_in(c)
		if place_of(picked, moved) < 0 {
			picked << moved
		}
	}
	anchor := next.pulled_in(m.anchor)
	active := next.pulled_in(m.active)
	return Model{ ...next, anchor: anchor, active: active, picked: picked }
}

fn (m Model) pulled_in(c Cell) Cell {
	mut row := c.row
	mut col := c.col
	for row >= m.cfg.rows {
		row--
	}
	for col >= m.cfg.cols {
		col--
	}
	return Cell{row, col}
}

fn (m Model) after(s Step) Model {
	match s.act {
		.step {
			row_steps := [-1, 1, 0, 0]
			col_steps := [0, 0, -1, 1]
			return m.pick(m.walk(row_steps[s.a], col_steps[s.a], 1), s.extend)
		}
		.page {
			row_step := if s.a == 1 { 1 } else { -1 }
			return m.pick(m.walk(row_step, 0, m.cfg.page_rows), s.extend)
		}
		.home {
			target := if s.a == 1 { m.cells().first() } else { m.walk(0, -1, m.cfg.cols) }
			return m.pick(target, s.extend)
		}
		.end {
			target := if s.a == 1 { m.cells().last() } else { m.walk(0, 1, m.cfg.cols) }
			return m.pick(target, s.extend)
		}
		.tab {
			return m.tabbed(s.a == 1)
		}
		.cell {
			return m.pick(Cell{s.a, s.b}, s.extend)
		}
		.row {
			start := if s.extend { m.anchor.row } else { s.a }
			return Model{
				...m
				anchor: Cell{start, 0}
				active: Cell{s.a, m.active.col}
				picked: m.cells().filter(between(it.row, start, s.a))
			}
		}
		.col {
			start := if s.extend { m.anchor.col } else { s.a }
			return Model{
				...m
				anchor: Cell{0, start}
				active: Cell{m.active.row, s.a}
				picked: m.cells().filter(between(it.col, start, s.a))
			}
		}
		.all {
			return Model{ ...m, picked: m.cells() }
		}
		.resize {
			return m.resized(s.a, s.b)
		}
	}
}

fn (m Model) matches(n GridNav) bool {
	if n.config() != m.cfg || n.rows() != m.cfg.rows || n.cols() != m.cfg.cols {
		return false
	}
	if n.active() != m.active || n.anchor() != m.anchor {
		return false
	}
	// This reads the four edges, so a mistake in contains or cell_count cannot hide one in them.
	sel := n.selection()
	if (sel.bottom - sel.top + 1) * (sel.right - sel.left + 1) != m.picked.len {
		return false
	}
	for c in m.picked {
		if c.row < sel.top || c.row > sel.bottom || c.col < sel.left || c.col > sel.right {
			return false
		}
	}
	return true
}

// every_step lists each call that is valid in a grid of this size. resize goes to every size up to
// most_rows x most_cols.
fn every_step(rows int, cols int, most_rows int, most_cols int) []Step {
	mut steps := [Step{ act: .tab }, Step{ act: .tab, a: 1 }, Step{ act: .all }]
	for extend in [false, true] {
		for a in 0 .. 4 {
			steps << Step{ act: .step, a: a, extend: extend }
		}
		for a in 0 .. 2 {
			steps << Step{ act: .page, a: a, extend: extend }
			steps << Step{ act: .home, a: a, extend: extend }
			steps << Step{ act: .end, a: a, extend: extend }
		}
		for row in 0 .. rows {
			steps << Step{ act: .row, a: row, extend: extend }
			for col in 0 .. cols {
				steps << Step{ act: .cell, a: row, b: col, extend: extend }
			}
		}
		for col in 0 .. cols {
			steps << Step{ act: .col, a: col, extend: extend }
		}
	}
	for row in 1 .. most_rows + 1 {
		for col in 1 .. most_cols + 1 {
			steps << Step{ act: .resize, a: row, b: col }
		}
	}
	return steps
}

struct Pair {
	n GridNav
	m Model
}

// Every number in these grids is below 8, so each state gets a key of its own.
fn state_key(n GridNav) int {
	s := n.selection()
	size := Cell{n.rows(), n.cols()}
	mut key := 0
	for c in [size, n.anchor(), n.active(), Cell{s.top, s.left}, Cell{s.bottom, s.right}] {
		key = key * 64 + c.row * 8 + c.col
	}
	return key
}

// Starting from the first cell, this follows every call from every state that calls can lead to,
// so it covers sequences of any length in all grids from 1 x 1 to most_rows x most_cols.
fn explore(wrap bool, most_rows int, most_cols int) !int {
	cfg := GridConfig{ rows: 1, cols: 1, page_rows: 2, wrap_tab: wrap }
	first := new_grid(cfg)!
	model := Model{ cfg: cfg, picked: [Cell{0, 0}] }
	mut states := [Pair{ n: first, m: model }]
	mut seen := map[int]bool{}
	seen[state_key(first)] = true
	mut head := 0
	for head < states.len {
		from := states[head]
		head++
		for step in every_step(from.n.rows(), from.n.cols(), most_rows, most_cols) {
			mut n := from.n
			step.run(mut n)!
			m := from.m.after(step)
			if !m.matches(n) {
				return error('${step} from ${from}: got ${n}, want ${m}')
			}
			key := state_key(n)
			if key !in seen {
				seen[key] = true
				states << Pair{ n: n, m: m }
			}
		}
	}
	return states.len
}

fn test_every_call_from_every_state_of_small_grids() {
	wrapping := explore(true, 4, 3)!
	staying := explore(false, 3, 4)!
	// The number of states shows that the search did not end early.
	assert wrapping == 1828
	assert staying == 1828
}

// scroll_cases lists every viewport over every grid of up to five rows, with scroll positions
// up to two rows past the end.
fn scroll_cases() [][]int {
	mut cases := [][]int{}
	for count in 1 .. 6 {
		for frozen in 0 .. count + 1 {
			for visible in frozen + 1 .. 8 {
				for scroll in frozen .. count + 3 {
					for active in 0 .. count {
						cases << [count, frozen, visible, scroll, active]
					}
				}
			}
		}
	}
	return cases
}

// nearest_position tries every position that leaves no row of the screen empty, or the first one
// when the grid is smaller than the screen, and returns the closest that shows the active row.
fn nearest_position(c []int) int {
	count, frozen, visible, scroll, active := c[0], c[1], c[2], c[3], c[4]
	mut best := -1
	for position in frozen .. count + 1 {
		last := position + visible - frozen
		full := position == frozen || last <= count
		shows := active < frozen || (active >= position && active < last)
		if full && shows && (best < 0 || distance(position, scroll) < distance(best, scroll)) {
			best = position
		}
	}
	return best
}

fn distance(a int, b int) int {
	return if a > b { a - b } else { b - a }
}

fn test_scroll_into_view_takes_the_nearest_position() {
	cases := scroll_cases()
	assert cases.len == 1876
	for i, r in cases {
		// The columns go through all cases too, in another order, so a mix-up of the two shows.
		c := cases[(i * 5 + 3) % cases.len]
		n := grid_at(r[0], c[0], r[4], c[4])!
		before := Viewport{
			scroll_row:   r[3]
			scroll_col:   c[3]
			visible_rows: r[2]
			visible_cols: c[2]
			frozen_rows:  r[1]
			frozen_cols:  c[1]
		}
		after := n.scroll_into_view(before)!
		again := n.scroll_into_view(after)!
		assert after.scroll_row == nearest_position(r)
		assert after.scroll_col == nearest_position(c)
		assert again == after
		assert after.visible_rows == r[2] && after.visible_cols == c[2]
		assert after.frozen_rows == r[1] && after.frozen_cols == c[1]
	}
}

fn test_scroll_with_frozen_header() {
	mut n := new_grid(GridConfig{ rows: 100, cols: 20 })!
	home := Viewport{
		scroll_row:   2
		scroll_col:   1
		visible_rows: 10
		visible_cols: 5
		frozen_rows:  2
		frozen_cols:  1
	}
	n.select_cell(Cell{9, 4}, false)!
	last_shown := n.scroll_into_view(home)!
	assert last_shown == home
	n.select_cell(Cell{10, 5}, false)!
	one_on := n.scroll_into_view(home)!
	assert one_on.scroll_row == 3 && one_on.scroll_col == 2
	// The header row shows wherever the body is, so only the column has to move.
	n.select_cell(Cell{1, 19}, false)!
	header := n.scroll_into_view(Viewport{ ...home, scroll_row: 50 })!
	assert header.scroll_row == 50 && header.scroll_col == 16
	n.select_cell(Cell{2, 0}, false)!
	first := n.scroll_into_view(Viewport{ ...home, scroll_row: 50, scroll_col: 9 })!
	assert first.scroll_row == 2 && first.scroll_col == 9
}

fn test_scroll_position_moves_back_after_resize() {
	mut n := grid_at(100, 100, 99, 99)!
	vp := Viewport{ scroll_row: 90, scroll_col: 95, visible_rows: 10, visible_cols: 5 }
	n.resize(50, 3)!
	after := n.scroll_into_view(vp)!
	assert after.scroll_row == 40 && after.scroll_col == 0
}

fn test_readme_example() {
	mut sheet := new_grid(GridConfig{ rows: 100, cols: 8 })!
	sheet.select_cell(Cell{ row: 2, col: 1 }, false)!
	sheet.move(.down, true)!
	sheet.move(.right, true)!
	assert sheet.selection().cell_count() == 4
	next := sheet.tab(false)!
	assert next == Cell{2, 1}
}

fn test_defaults_and_first_state() {
	n := new_grid(GridConfig{ rows: 30, cols: 4 })!
	assert n.config() == GridConfig{ rows: 30, cols: 4, page_rows: 10, wrap_tab: true }
	assert n.rows() == 30 && n.cols() == 4
	assert n.anchor() == Cell{0, 0}
	assert say(n) == '0,0 in 0,0..0,0'
}

fn test_moves_return_the_active_cell() {
	mut n := grid_at(10, 5, 4, 2)!
	up := n.move(.up, false)!
	left := n.move(.left, false)!
	down := n.move(.down, false)!
	right := n.move(.right, false)!
	assert [up, left, down, right] == [Cell{3, 2}, Cell{3, 1}, Cell{4, 1}, Cell{4, 2}]
	page_down := n.move_page(true, false)!
	page_end := n.move_page(true, false)!
	page_up := n.move_page(false, false)!
	assert [page_down, page_end, page_up] == [Cell{7, 2}, Cell{9, 2}, Cell{6, 2}]
	home := n.move_home(false, false)!
	end := n.move_end(false, false)!
	last := n.move_end(true, false)!
	first := n.move_home(true, false)!
	assert [home, end, last, first] == [Cell{6, 0}, Cell{6, 4}, Cell{9, 4}, Cell{0, 0}]
}

fn test_extending_turns_around_at_the_anchor() {
	mut n := grid_at(10, 10, 5, 5)!
	n.move(.down, true)!
	n.move(.right, true)!
	assert say(n) == '6,6 in 5,5..6,6'
	n.select_cell(Cell{3, 4}, true)!
	assert say(n) == '3,4 in 3,4..5,5'
	assert n.anchor() == Cell{5, 5}
	n.move(.left, false)!
	assert say(n) == '3,3 in 3,3..3,3'
	assert n.anchor() == Cell{3, 3}
}

fn test_tab_goes_around_inside_the_selection() {
	mut n := grid_at(10, 10, 2, 3)!
	n.select_cell(Cell{3, 5}, true)!
	mut forward := []Cell{}
	for _ in 0 .. 6 {
		forward << n.tab(false)!
	}
	assert forward == [Cell{2, 3}, Cell{2, 4}, Cell{2, 5}, Cell{3, 3}, Cell{3, 4}, Cell{3, 5}]
	mut backward := []Cell{}
	for _ in 0 .. 6 {
		backward << n.tab(true)!
	}
	assert backward == [Cell{3, 4}, Cell{3, 3}, Cell{2, 5}, Cell{2, 4}, Cell{2, 3}, Cell{3, 5}]
	assert say(n) == '3,5 in 2,3..3,5'
	assert n.anchor() == Cell{2, 3}
	n.tab(true)!
	n.move(.down, true)!
	assert say(n) == '4,4 in 2,3..4,4'
}

fn test_tab_through_rows() {
	mut n := grid_at(2, 2, 0, 0)!
	mut forward := []Cell{}
	for _ in 0 .. 4 {
		forward << n.tab(false)!
	}
	assert forward == [Cell{0, 1}, Cell{1, 0}, Cell{1, 1}, Cell{1, 1}]
	mut backward := []Cell{}
	for _ in 0 .. 4 {
		backward << n.tab(true)!
	}
	assert backward == [Cell{1, 0}, Cell{0, 1}, Cell{0, 0}, Cell{0, 0}]
	mut row_only := new_grid(GridConfig{ rows: 2, cols: 2, wrap_tab: false })!
	row_only.tab(false)!
	end := row_only.tab(false)!
	assert end == Cell{0, 1}
	row_only.select_cell(Cell{1, 0}, false)!
	start := row_only.tab(true)!
	assert start == Cell{1, 0}
}

fn test_rows_columns_and_all() {
	mut n := grid_at(10, 6, 4, 2)!
	one := n.select_row(7, false)!
	assert one == CellRange{7, 7, 0, 5}
	assert n.active() == Cell{7, 2} && n.anchor() == Cell{7, 0}
	more := n.select_row(5, true)!
	assert more == CellRange{5, 7, 0, 5}
	assert n.active() == Cell{5, 2} && n.anchor() == Cell{7, 0}
	n.move(.up, true)!
	assert say(n) == '4,2 in 4,0..7,2'
	col := n.select_col(3, false)!
	assert col == CellRange{0, 9, 3, 3}
	assert n.active() == Cell{4, 3} && n.anchor() == Cell{0, 3}
	cols := n.select_col(1, true)!
	assert cols == CellRange{0, 9, 1, 3}
	assert n.active() == Cell{4, 1} && n.anchor() == Cell{0, 3}
	all := n.select_all()!
	assert all == CellRange{0, 9, 0, 5}
	assert n.active() == Cell{4, 1} && n.anchor() == Cell{0, 3}
}

fn test_resize_keeps_what_fits() {
	mut n := grid_at(10, 10, 2, 3)!
	n.select_cell(Cell{8, 7}, true)!
	n.resize(20, 20)!
	assert say(n) == '8,7 in 2,3..8,7'
	n.resize(5, 6)!
	assert say(n) == '4,5 in 2,3..4,5'
	assert n.anchor() == Cell{2, 3}
	n.resize(1, 2)!
	assert say(n) == '0,1 in 0,1..0,1'
	assert n.anchor() == Cell{0, 1}
	assert n.config() == GridConfig{ rows: 1, cols: 2, page_rows: 3 }
}

fn test_ranges() {
	r := CellRange{ top: 2, bottom: 4, left: 1, right: 2 }
	assert r.row_count() == 3 && r.col_count() == 2 && r.cell_count() == 6
	for c in [Cell{2, 1}, Cell{2, 2}, Cell{4, 1}, Cell{4, 2}, Cell{3, 1}] {
		assert r.contains(c)
	}
	for c in [Cell{1, 1}, Cell{5, 1}, Cell{3, 0}, Cell{3, 3}] {
		assert !r.contains(c)
	}
	// A range with swapped edges is empty. Without that rule two negative counts would multiply
	// to a positive one.
	swapped := CellRange{ top: 4, bottom: 2, left: 2, right: 0 }
	assert swapped.row_count() == 0 && swapped.col_count() == 0 && swapped.cell_count() == 0
}

fn test_largest_grid() {
	largest := GridConfig{ rows: max_rows, cols: max_cols, page_rows: max_page_rows }
	mut n := new_grid(largest)!
	all := n.select_all()!
	assert all.cell_count() == i64(100_000_000_000)
	before_first := n.tab(true)!
	assert before_first == Cell{999_999, 99_999}
	paged := n.move_page(false, false)!
	assert paged == Cell{989_999, 99_999}
	past := Viewport{ scroll_row: 2_147_483_647, visible_rows: max_rows, visible_cols: max_cols }
	whole := n.scroll_into_view(past)!
	assert whole.scroll_row == 0 && whole.scroll_col == 0
	part := n.scroll_into_view(Viewport{ visible_rows: 10, visible_cols: 10 })!
	assert part.scroll_row == 989_990 && part.scroll_col == 99_990
}

fn test_config_limits() {
	for size in [[0, 1], [-1, 1], [1_000_001, 1], [1, 0], [1, -1], [1, 100_001]] {
		assert config_error(GridConfig{ rows: size[0], cols: size[1] }) == bad_size
	}
	for page in [0, -1, 10_001] {
		assert config_error(GridConfig{ rows: 1, cols: 1, page_rows: page }) == bad_page
	}
	assert config_error(GridConfig{}) == bad_size
	assert config_error(GridConfig{ rows: 1, cols: 1, page_rows: 1 }) == ''
}

fn test_failed_calls_change_nothing() {
	mut n := grid_at(5, 4, 1, 1)!
	n.select_cell(Cell{3, 2}, true)!
	before := n
	for extend in [false, true] {
		for c in [[-1, 0], [5, 0], [0, -1], [0, 4]] {
			message := failure(mut n, Step{ act: .cell, a: c[0], b: c[1], extend: extend })
			assert message == bad_cell
		}
		for row in [-1, 5] {
			message := failure(mut n, Step{ act: .row, a: row, extend: extend })
			assert message == bad_row
		}
		for col in [-1, 4] {
			message := failure(mut n, Step{ act: .col, a: col, extend: extend })
			assert message == bad_col
		}
	}
	for size in [[0, 4], [1_000_001, 4], [5, 0], [5, 100_001]] {
		message := failure(mut n, Step{ act: .resize, a: size[0], b: size[1] })
		assert message == bad_size
	}
	// An unsafe cast can give an enum a number without a name.
	for number in [4, 99, -1] {
		dir := unsafe { Direction(number) }
		message := move_error(mut n, dir)
		assert message == bad_direction
	}
	assert n == before
}

fn test_viewport_limits() {
	n := grid_at(5, 4, 1, 1)!
	ok := Viewport{ visible_rows: 3, visible_cols: 3 }
	assert scroll_error(n, ok) == ''
	assert scroll_error(n, Viewport{ ...ok, visible_rows: 1_000_000 }) == ''
	assert scroll_error(n, Viewport{ ...ok, visible_cols: 100_000 }) == ''
	assert scroll_error(n, Viewport{ ...ok, visible_rows: 1_000_001 }) == bad_viewport
	assert scroll_error(n, Viewport{ ...ok, visible_cols: 100_001 }) == bad_viewport
	assert scroll_error(n, Viewport{ ...ok, scroll_row: -1 }) == bad_scroll_row
	assert scroll_error(n, Viewport{ ...ok, scroll_col: -1 }) == bad_scroll_col
	assert scroll_error(n, Viewport{ ...ok, frozen_rows: 1 }) == bad_scroll_row
	assert scroll_error(n, Viewport{ ...ok, frozen_cols: 1 }) == bad_scroll_col
	for frozen in [-1, 3, 4] {
		rows := Viewport{ ...ok, frozen_rows: frozen, scroll_row: 4 }
		cols := Viewport{ ...ok, frozen_cols: frozen, scroll_col: 4 }
		assert scroll_error(n, rows) == bad_frozen_rows
		assert scroll_error(n, cols) == bad_frozen_cols
	}
	// The grid has 5 rows and 4 columns. All of them can be frozen, but no more.
	large := Viewport{ scroll_row: 6, scroll_col: 6, visible_rows: 9, visible_cols: 9 }
	assert scroll_error(n, Viewport{ ...large, frozen_rows: 5, frozen_cols: 4 }) == ''
	assert scroll_error(n, Viewport{ ...large, frozen_rows: 6 }) == bad_frozen_rows
	assert scroll_error(n, Viewport{ ...large, frozen_cols: 5 }) == bad_frozen_cols
	assert scroll_error(n, Viewport{}) == bad_frozen_rows
}

fn check_fails_closed(grid GridNav) {
	mut n := grid
	for act in [Act.step, .page, .home, .end, .tab, .cell, .row, .col, .all] {
		message := failure(mut n, Step{ act: act })
		assert message == not_constructed
	}
	resizing := failure(mut n, Step{ act: .resize, a: 3, b: 3 })
	assert resizing == not_constructed
	assert scroll_error(n, Viewport{ visible_rows: 3, visible_cols: 3 }) == not_constructed
	assert n.active() == Cell{} && n.anchor() == Cell{}
	assert n.selection() == CellRange{}
	assert n.rows() == 0 && n.cols() == 0
	assert n.config() == GridConfig{}
	assert n == GridNav{}
}

fn test_zero_value_fails_closed() {
	check_fails_closed(GridNav{})
}

fn test_decoded_grid_fails_closed() {
	config := '"cfg":{"rows":9,"cols":9,"page_rows":4,"wrap_tab":false}'
	cells := '"anchor_cell":{"row":1,"col":2},"active_cell":{"row":3,"col":4}'
	range := '"sel":{"top":1,"bottom":3,"left":2,"right":4}'
	decoded := json2.decode[GridNav]('{"initialized":true,${config},${cells},${range}}')!
	check_fails_closed(decoded)
}

fn test_copies_are_independent() {
	mut n := grid_at(6, 6, 1, 1)!
	n.select_cell(Cell{3, 3}, true)!
	before := say(n)
	for act in [Act.step, .page, .home, .end, .tab, .cell, .row, .col, .all] {
		mut twin := n
		step := Step{ act: act, a: 1 }
		step.run(mut twin)!
		assert say(twin) != before
		assert say(n) == before
	}
	mut twin := n
	twin.resize(2, 2)!
	assert twin.rows() == 2 && n.rows() == 6
	assert say(n) == before
}
