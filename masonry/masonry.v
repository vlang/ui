module masonry

// Integer-only masonry layout: whole pixels give identical results everywhere.
// Inclusive upper limits: cards, columns, dimensions, gutters and padding, id bytes.
pub const max_items_limit = 4_096
pub const max_cols_limit = 64
pub const max_dim_limit = 1_000_000
pub const max_gutter_limit = 512
pub const max_id_bytes = 64

// Block bidirectional controls and whitespace so ids display unambiguously.
// blocked_point handles the contiguous ranges separately.
const blocked_points = [0x061C, 0x200E, 0x200F, 0x202A, 0x202B, 0x202C, 0x202D, 0x202E, 0x2066,
	0x2067, 0x2068, 0x2069, 0x1680, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000]!

// Options configures a Wall. Only max_cols has a default, so Options{} is invalid.
pub struct Options {
pub:
	container_width int
	min_col_width   int
	max_cols        int = max_cols_limit
	col_gutter      int
	row_gutter      int
	padding         int
}

// Card is one item; a col_span above the column count is narrowed.
pub struct Card {
pub:
	id       string
	height   int
	col_span int = 1
}

// Placement is exact pixel geometry; col_span is the effective span. y is i64
// because 4096 tall cards exceed a 32-bit int.
pub struct Placement {
pub:
	id       string
	col      int
	col_span int
	x        int
	y        i64
	width    int
	height   int
}

// Layout is the full result. col_width is the base width; the first
// (avail % col_count) columns are one pixel wider so there is no leftover gap.
pub struct Layout {
pub:
	col_count      int
	col_width      int
	content_height i64
	placements     []Placement
}

// Wall's fields are private and JSON-skipped: zero or forged values fail closed.
pub struct Wall {
mut:
	initialized bool    @[skip]
	opts        Options @[skip]
	cards       []Card  @[skip]
}

// new validates opts and returns an empty Wall.
pub fn new(opts Options) !Wall {
	opts.validate()!
	return Wall{
		initialized: true
		opts:        opts
		cards:       []Card{}
	}
}

fn in_range(v int, lo int, hi int, msg string) ! {
	if v < lo || v > hi {
		return error(msg)
	}
}

fn (o Options) validate() ! {
	in_range(o.container_width, 1, max_dim_limit, 'masonry: invalid container width')!
	in_range(o.min_col_width, 1, max_dim_limit, 'masonry: invalid min column width')!
	in_range(o.max_cols, 1, max_cols_limit, 'masonry: invalid max columns')!
	in_range(o.col_gutter, 0, max_gutter_limit, 'masonry: invalid column gutter')!
	in_range(o.row_gutter, 0, max_gutter_limit, 'masonry: invalid row gutter')!
	in_range(o.padding, 0, max_gutter_limit, 'masonry: invalid padding')!
	// No 32-bit overflow: both operands were range-checked above.
	in_range(o.container_width - 2 * o.padding, 1, max_dim_limit, 'masonry: inner width too small')!
}

fn (w &Wall) ready() ! {
	if !w.initialized {
		return error('masonry: wall not initialized')
	}
}

fn blocked_point(cp int) bool {
	// C0, space, DEL, C1, NBSP, then U+2000..U+200A.
	if cp <= 0x20 || (cp >= 0x7F && cp <= 0xA0) || (cp >= 0x2000 && cp <= 0x200A) {
		return true
	}
	for p in blocked_points {
		if cp == p {
			return true
		}
	}
	return false
}

// valid_id checks the original UTF-8 bytes so malformed input cannot be mistaken
// for a valid id containing the replacement character.
fn valid_id(id string) bool {
	n := id.len
	if n < 1 || n > max_id_bytes {
		return false
	}
	mut i := 0
	for i < n {
		lead := int(id[i])
		mut size := 1
		mut cp := lead
		if lead >= 0xF0 && lead <= 0xF7 {
			size = 4
			cp = lead & 0x07
		} else if lead >= 0xE0 && lead <= 0xEF {
			size = 3
			cp = lead & 0x0F
		} else if lead >= 0xC2 && lead <= 0xDF {
			size = 2
			cp = lead & 0x1F
		} else if lead >= 0x80 {
			return false
		}
		if i + size > n {
			return false
		}
		for k in 1 .. size {
			cont := int(id[i + k])
			if cont & 0xC0 != 0x80 {
				return false
			}
			cp = cp * 64 + (cont & 0x3F)
		}
		overlong := (size == 3 && cp < 0x800) || (size == 4 && cp < 0x10000)
		if overlong || cp > 0x10FFFF || (cp >= 0xD800 && cp <= 0xDFFF) || blocked_point(cp) {
			return false
		}
		i += size
	}
	return true
}

fn check_id(id string) ! {
	if !valid_id(id) {
		return error('masonry: invalid id')
	}
}

fn (w &Wall) index_of(id string) int {
	n := w.cards.len
	for i in 0 .. n {
		if w.cards[i].id == id {
			return i
		}
	}
	return -1
}

// len returns the card count (0 when uninitialized).
pub fn (w &Wall) len() int {
	return w.cards.len
}

// add errors: uninitialized, invalid id, height or span, duplicate id, full.
// It edits a clone of the card array, so earlier copies of the Wall keep theirs.
pub fn (mut w Wall) add(card Card) ! {
	w.ready()!
	check_id(card.id)!
	in_range(card.height, 1, max_dim_limit, 'masonry: invalid height')!
	in_range(card.col_span, 1, max_cols_limit, 'masonry: invalid column span')!
	if w.index_of(card.id) >= 0 {
		return error('masonry: duplicate id')
	}
	if w.cards.len >= max_items_limit {
		return error('masonry: too many items')
	}
	mut next := w.cards.clone()
	next << card
	w.cards = next
}

// update_height errors: uninitialized, invalid id or height, unknown id.
pub fn (mut w Wall) update_height(id string, height int) ! {
	w.ready()!
	check_id(id)!
	in_range(height, 1, max_dim_limit, 'masonry: invalid height')!
	i := w.index_of(id)
	if i < 0 {
		return error('masonry: unknown id')
	}
	mut next := w.cards.clone()
	next[i] = Card{
		...next[i]
		height: height
	}
	w.cards = next
}

// remove reports whether the card existed. Errors: uninitialized, invalid id.
pub fn (mut w Wall) remove(id string) !bool {
	w.ready()!
	check_id(id)!
	i := w.index_of(id)
	if i < 0 {
		return false
	}
	mut next := w.cards.clone()
	next.delete(i)
	w.cards = next
	return true
}

// set_width resizes the container. On error the Wall is unchanged.
pub fn (mut w Wall) set_width(container_width int) ! {
	w.ready()!
	o := Options{
		...w.opts
		container_width: container_width
	}
	o.validate()!
	w.opts = o
}

// clear replaces the array with an empty one. Errors if uninitialized.
pub fn (mut w Wall) clear() ! {
	w.ready()!
	w.cards = []Card{}
}

// compute places cards in insertion order. All y math is i64.
fn (w &Wall) compute() Layout {
	o := w.opts
	inner := o.container_width - 2 * o.padding
	// Largest k with k*min + (k-1)*gutter <= inner; at least one column.
	fit := (inner + o.col_gutter) / (o.min_col_width + o.col_gutter)
	k := if fit < 1 {
		1
	} else if fit > o.max_cols {
		o.max_cols
	} else {
		fit
	}
	// k >= 2 only if k*min fits, so avail >= k and every column is >= 1 wide.
	avail := inner - (k - 1) * o.col_gutter
	base := avail / k
	rem := avail % k
	mut col_x := []int{len: k}
	mut col_w := []int{len: k}
	mut x := o.padding
	for j in 0 .. k {
		col_w[j] = if j < rem { base + 1 } else { base }
		col_x[j] = x
		x += col_w[j] + o.col_gutter
	}
	mut col_y := []i64{len: k, init: i64(o.padding)}
	n := w.cards.len
	mut out := []Placement{cap: n}
	mut bottom := i64(o.padding)
	for i in 0 .. n {
		card := w.cards[i]
		span := if card.col_span < k { card.col_span } else { k }
		starts := k - span + 1
		mut best_c := 0
		mut best_y := max_i64
		for c in 0 .. starts {
			end := c + span
			mut top := col_y[c]
			for j in c + 1 .. end {
				if col_y[j] > top {
					top = col_y[j]
				}
			}
			// Strict < keeps the leftmost column on ties.
			if top < best_y {
				best_y = top
				best_c = c
			}
		}
		last := best_c + span - 1
		out << Placement{
			id:       card.id
			col:      best_c
			col_span: span
			x:        col_x[best_c]
			y:        best_y
			width:    col_x[last] + col_w[last] - col_x[best_c]
			height:   card.height
		}
		card_bottom := best_y + i64(card.height)
		if card_bottom > bottom {
			bottom = card_bottom
		}
		end := best_c + span
		for j in best_c .. end {
			col_y[j] = card_bottom + i64(o.row_gutter)
		}
	}
	return Layout{
		col_count:      k
		col_width:      base
		content_height: bottom + i64(o.padding)
		placements:     out
	}
}

// layout computes the full layout. Errors only when uninitialized.
pub fn (w &Wall) layout() !Layout {
	w.ready()!
	return w.compute()
}

// visible_in_y returns placements whose [y, y+height) overlaps [top_y, bottom_y)
// in layout order; equal bounds give none. Errors: uninitialized, top_y > bottom_y.
pub fn (w &Wall) visible_in_y(top_y i64, bottom_y i64) ![]Placement {
	w.ready()!
	if top_y > bottom_y {
		return error('masonry: invalid y range')
	}
	mut out := []Placement{}
	for p in w.compute().placements {
		if top_y < bottom_y && p.y < bottom_y && p.y + i64(p.height) > top_y {
			out << p
		}
	}
	return out
}

// hit_test returns the id of the card containing (x, y). Errors: uninitialized
// or no card there. Unsigned wraparound offsets compare any x, y without overflow.
pub fn (w &Wall) hit_test(x int, y i64) !string {
	w.ready()!
	ux := u64(i64(x))
	uy := u64(y)
	for p in w.compute().placements {
		if ux - u64(i64(p.x)) < u64(p.width) && uy - u64(p.y) < u64(p.height) {
			return p.id
		}
	}
	return error('masonry: no card at point')
}
