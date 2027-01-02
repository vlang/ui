// Module kanban keeps a Kanban board: ordered lanes of ordered cards. It draws nothing.
module kanban

pub const default_max_lanes = 32 // Default Options.max_lanes.
pub const max_lanes_limit = 64 // Highest Options.max_lanes.
pub const default_max_cards = 512 // Default Options.max_cards.
pub const max_cards_limit = 2048 // Highest Options.max_cards.
pub const max_id_bytes = 128 // Bytes in a lane id or a card id.
pub const max_title_bytes = 256 // Bytes in a title or a filter query.
pub const max_tags_per_card = 16 // Tags on one card.
pub const max_tag_bytes = 64 // Bytes in a tag.

const no_room = 'kanban: the lane has no room under its WIP limit'
const not_ready = 'kanban: Board must be created with new'

@[params]
pub struct Options {
pub:
	max_lanes int = default_max_lanes // 1 to max_lanes_limit.
	max_cards int = default_max_cards // 1 to max_cards_limit, across all lanes.
}

pub struct LaneSpec {
pub:
	id        string
	title     string
	wip_limit int // Most cards the lane holds, 0 to max_cards; 0 means no limit.
	collapsed bool
}

pub struct Lane {
pub:
	id        string
	title     string
	wip_limit int
	collapsed bool
	card_ids  []string
}

pub struct CardSpec {
pub:
	id       string // Unique across the board.
	lane_id  string
	title    string
	tags     []string
	priority int // Kept for the application, which decides what it means.
}

pub struct Card {
pub:
	id       string
	lane_id  string
	title    string
	tags     []string
	priority int
	position int // 0-based index in its lane.
}

pub struct Filter {
pub:
	lane_id           string // Empty for every lane, and likewise for tag and query.
	tag               string // A tag the card must have.
	query             string // Text the title or id must contain, with A-Z matching a-z.
	include_collapsed bool = true
}

pub struct MoveResult {
pub:
	card_id    string
	from_lane  string
	to_lane    string
	from_index int
	to_index   int
	moved      bool // False when the card stayed where it was.
}

// Board is the state. Board{} and a Board decoded from JSON, which skips every field, fail closed.
pub struct Board {
mut:
	initialized bool     @[skip]
	max_lanes   int      @[skip]
	max_cards   int      @[skip]
	columns     []Column @[skip]
}

// Column is a lane with empty card_ids and its cards, which get lane_id and new tags when read.
struct Column {
	lane  Lane
	cards []Card
}

// new checks opts and returns an empty board.
pub fn new(opts Options) !Board {
	lanes_ok := opts.max_lanes >= 1 && opts.max_lanes <= max_lanes_limit
	if !lanes_ok || opts.max_cards < 1 || opts.max_cards > max_cards_limit {
		return error('kanban: max_lanes must be 1 to 64 and max_cards 1 to 2048')
	}
	return Board{ initialized: true, max_lanes: opts.max_lanes, max_cards: opts.max_cards }
}

// add_lane appends an empty lane to the right of the others.
pub fn (mut b Board) add_lane(spec LaneSpec) ! {
	if !b.initialized { return error(not_ready) }
	check_text(spec.id, 'lane id', max_id_bytes, true)!
	b.check_lane(spec.title, spec.wip_limit, 0)!
	if spec.id in b.columns.map(it.lane.id) { return error('kanban: a lane with that id exists') }
	if b.columns.len >= b.max_lanes { return error('kanban: the board has no room for a lane') }
	b.put(Column{ lane: Lane{ id: spec.id, title: spec.title, wip_limit: spec.wip_limit, collapsed: spec.collapsed } })
}

// update_lane replaces the title and the WIP limit of a lane. A limit below its card count fails.
pub fn (mut b Board) update_lane(lane_id string, title string, wip_limit int) ! {
	i, _ := b.find(lane_id, 'lane')!
	b.check_lane(title, wip_limit, b.columns[i].cards.len)!
	b.put(Column{ ...b.columns[i], lane: Lane{ ...b.columns[i].lane, title: title, wip_limit: wip_limit } })
}

// set_collapsed collapses or expands a lane and returns whether that changed it.
pub fn (mut b Board) set_collapsed(lane_id string, collapsed bool) !bool {
	i, _ := b.find(lane_id, 'lane')!
	if b.columns[i].lane.collapsed == collapsed { return false }
	b.put(Column{ ...b.columns[i], lane: Lane{ ...b.columns[i].lane, collapsed: collapsed } })
	return true
}

// move_lane moves a lane to to_index, counted after it is taken out, and returns whether it moved.
pub fn (mut b Board) move_lane(lane_id string, to_index int) !bool {
	i, _ := b.find(lane_id, 'lane')!
	if to_index < 0 || to_index >= b.columns.len { return error('kanban: no such lane index') }
	if i == to_index { return false }
	mut next := b.columns.filter(it.lane.id != lane_id)
	next.insert(to_index, b.columns[i])
	b.columns = next
	return true
}

// remove_lane removes a lane, moving its cards to the end of the fallback, and returns their count.
pub fn (mut b Board) remove_lane(lane_id string, fallback_lane_id string) !int {
	i, _ := b.find(lane_id, 'lane')!
	moving := b.columns[i].cards
	if fallback_lane_id != '' {
		j, _ := b.find(fallback_lane_id, 'lane')!
		if j == i { return error('kanban: a lane cannot take its own cards') }
		if moving.len > b.columns[j].room() { return error(no_room) }
		mut cards := b.columns[j].cards.clone()
		cards << moving
		b.put(Column{ ...b.columns[j], cards: cards })
	} else if moving.len > 0 {
		return error('kanban: the lane holds cards, so name a lane to take them')
	}
	b.columns = b.columns.filter(it.lane.id != lane_id)
	return moving.len
}

// add_card appends a card to the end of its lane.
pub fn (mut b Board) add_card(spec CardSpec) ! {
	if !b.initialized { return error(not_ready) }
	check_text(spec.id, 'card id', max_id_bytes, true)!
	check_text(spec.title, 'title', max_title_bytes, false)!
	tags := check_tags(spec.tags)!
	i, _ := b.find(spec.lane_id, 'lane')!
	if _ := b.card(spec.id) { return error('kanban: a card with that id exists') }
	if b.total_cards() >= b.max_cards { return error('kanban: the board has no room for a card') }
	if b.columns[i].room() < 1 { return error(no_room) }
	mut cards := b.columns[i].cards.clone()
	cards << Card{ id: spec.id, title: spec.title, tags: tags, priority: spec.priority }
	b.put(Column{ ...b.columns[i], cards: cards })
}

// update_card replaces the title, the tags and the priority of a card.
pub fn (mut b Board) update_card(card_id string, title string, tags []string, priority int) ! {
	i, k := b.find(card_id, 'card')!
	check_text(title, 'title', max_title_bytes, false)!
	clean := check_tags(tags)!
	mut cards := b.columns[i].cards.clone()
	cards[k] = Card{ ...cards[k], title: title, tags: clean, priority: priority }
	b.put(Column{ ...b.columns[i], cards: cards })
}

// move_card moves a card to to_index of a lane; in its own lane the index counts without the card.
pub fn (mut b Board) move_card(card_id string, to_lane_id string, to_index int) !MoveResult {
	i, k := b.find(card_id, 'card')!
	j, _ := b.find(to_lane_id, 'lane')!
	src, to := b.columns[i], b.columns[j]
	rest := src.cards.filter(it.id != card_id)
	dest := if i == j { rest } else { to.cards }
	if to_index < 0 || to_index > dest.len { return error('kanban: no such card index') }
	if i != j && to.room() < 1 { return error(no_room) }
	mut cards := dest.clone()
	cards.insert(to_index, src.cards[k])
	b.put(Column{ ...src, cards: rest })
	b.put(Column{ ...to, cards: cards })
	res := MoveResult{ card_id: card_id, from_lane: src.lane.id, to_lane: to_lane_id, from_index: k }
	return MoveResult{ ...res, to_index: to_index, moved: i != j || to_index != k }
}

// remove_card removes a card and returns true, or returns false when no card has the id.
pub fn (mut b Board) remove_card(card_id string) !bool {
	if !b.initialized { return error(not_ready) }
	check_text(card_id, 'card id', max_id_bytes, true)!
	found := b.card(card_id) or { return false }
	i := b.columns.map(it.lane.id).index(found.lane_id)
	rest := b.columns[i].cards.filter(it.id != card_id)
	b.put(Column{ ...b.columns[i], cards: rest })
	return true
}

// lanes returns copies of the lanes, left to right.
pub fn (b &Board) lanes() []Lane {
	return b.columns.map(it.view())
}

// lane returns a copy of the lane with lane_id, or none.
pub fn (b &Board) lane(lane_id string) ?Lane {
	for c in b.columns { if c.lane.id == lane_id { return c.view() } }
	return none
}

// card returns a copy of the card with card_id, or none.
pub fn (b &Board) card(card_id string) ?Card {
	for c in b.columns {
		for card in c.copies() { if card.id == card_id { return card } }
	}
	return none
}

// lane_cards returns copies of the cards of a lane in order, or an empty array for an unknown lane.
pub fn (b &Board) lane_cards(lane_id string) []Card {
	for c in b.columns { if c.lane.id == lane_id { return c.copies() } }
	return []Card{}
}

// filter_cards returns the matching cards, lane by lane from the left and in lane order.
pub fn (b &Board) filter_cards(f Filter) ![]Card {
	if !b.initialized { return error(not_ready) }
	if f.lane_id != '' { check_text(f.lane_id, 'lane id', max_id_bytes, true)! }
	if f.tag != '' { check_text(f.tag, 'tag', max_tag_bytes, true)! }
	if f.query != '' { check_text(f.query, 'query', max_title_bytes, false)! }
	q := f.query.to_lower_ascii()
	mut out := []Card{}
	for c in b.columns {
		shown := (f.lane_id == '' || c.lane.id == f.lane_id) && (f.include_collapsed || !c.lane.collapsed)
		for card in c.copies() {
			hit := card.title.to_lower_ascii().contains(q) || card.id.to_lower_ascii().contains(q)
			if shown && hit && (f.tag == '' || f.tag in card.tags) { out << card }
		}
	}
	return out
}

// can_accept reports whether a lane has room for one more card, or already holds card_id.
pub fn (b &Board) can_accept(lane_id string, card_id string) bool {
	return b.columns.any(it.lane.id == lane_id && (it.room() > 0 || card_id in it.view().card_ids))
}

// total_cards returns the number of cards in all lanes.
pub fn (b &Board) total_cards() int {
	mut n := 0
	for c in b.columns { n += c.cards.len }
	return n
}

fn (b &Board) check_lane(title string, wip_limit int, cards int) ! {
	check_text(title, 'title', max_title_bytes, false)!
	if wip_limit < 0 || wip_limit > b.max_cards { return error('kanban: wip_limit out of range') }
	if wip_limit > 0 && wip_limit < cards { return error('kanban: the lane holds more cards') }
}

// find refuses an unready board, a malformed id and then an unknown one, so bad ids are errors.
fn (b &Board) find(id string, what string) !(int, int) {
	if !b.initialized { return error(not_ready) }
	check_text(id, '${what} id', max_id_bytes, true)!
	for i, c in b.columns {
		k := c.cards.map(it.id).index(id)
		if (what == 'card' && k >= 0) || (what == 'lane' && c.lane.id == id) { return i, k }
	}
	return error('kanban: no ${what} has that id')
}

// put stores c in a new array, so a change never reaches another copy of b. A new lane goes last.
fn (mut b Board) put(c Column) {
	mut next := b.columns.clone()
	i := b.columns.map(it.lane.id).index(c.lane.id)
	if i < 0 { next << c } else { next[i] = c }
	b.columns = next
}

fn (c Column) room() int {
	return if c.lane.wip_limit == 0 { max_cards_limit } else { c.lane.wip_limit - c.cards.len }
}

fn (c Column) view() Lane {
	return Lane{ ...c.lane, card_ids: c.cards.map(it.id) }
}

fn (c Column) copies() []Card {
	mut out := []Card{cap: c.cards.len}
	for k, card in c.cards {
		tags := card.tags.clone()
		out << Card{ ...card, lane_id: c.lane.id, tags: tags, position: k }
	}
	return out
}

// check_tags returns a copy, so a caller that changes its array later cannot reach the board.
fn check_tags(tags []string) ![]string {
	if tags.len > max_tags_per_card { return error('kanban: a card has at most 16 tags') }
	for k, tag in tags {
		check_text(tag, 'tag', max_tag_bytes, true)!
		if tags.index(tag) < k { return error('kanban: tags must be unique') }
	}
	return tags.clone()
}

// check_text accepts RFC 3629 UTF-8 without C0, DEL, C1, U+2028, U+2029 or the 12 bidi controls.
// Its errors never repeat the text, which may come from an untrusted caller.
fn check_text(text string, what string, limit int, key bool) ! {
	if text == '' { return error('kanban: ${what} must not be empty') }
	if text.len > limit { return error('kanban: ${what} must not exceed ${limit} bytes') }
	mut blank := true
	mut i := 0
	for i < text.len {
		code, width := decode_at(text, i)
		if width == 0 { return error('kanban: ${what} must be valid UTF-8') }
		control := code < 0x20 || (code >= 0x7f && code <= 0x9f) || code == 0x2028 || code == 0x2029
		if control { return error('kanban: ${what} must not contain control characters') }
		bidi := code in [u32(0x061c), 0x200e, 0x200f]! || (code >= 0x202a && code <= 0x202e)
			|| (code >= 0x2066 && code <= 0x2069)
		if bidi { return error('kanban: ${what} must not contain bidi controls') }
		// The other White_Space code points, 0x09 to 0x0d, 0x85, 0x2028 and 0x2029, are refused above.
		space := code in [u32(0x20), 0xa0, 0x1680, 0x202f, 0x205f, 0x3000]!
			|| (code >= 0x2000 && code <= 0x200a)
		if space && key { return error('kanban: ${what} must not contain white space') }
		blank = blank && space
		i += width
	}
	if blank && what == 'title' { return error('kanban: title must not be only white space') }
}

// decode_at returns the code point at byte i and its width, or width 0 when malformed.
fn decode_at(text string, i int) (u32, int) {
	lead := u32(text[i])
	if lead < 0x80 { return lead, 1 }
	width := utf8_char_len(text[i])
	if lead < 0xc2 || lead > 0xf4 || width > text.len - i { return 0, 0 }
	mut code := lead & (u32(0x7f) >> u32(width))
	for k in i + 1 .. i + width {
		if (text[k] & 0xc0) != 0x80 { return 0, 0 }
		code = (code << 6) | u32(text[k] & 0x3f)
	}
	if (width == 3 && code < 0x800) || (width == 4 && code < 0x10000) { return 0, 0 }
	if code > 0x10ffff || (code >= 0xd800 && code <= 0xdfff) { return 0, 0 }
	return code, width
}
