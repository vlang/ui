module kanban

import x.json2

const e_opts = 'kanban: max_lanes must be 1 to 64 and max_cards 1 to 2048'
const e_lane_dup = 'kanban: a lane with that id exists'
const e_lanes_full = 'kanban: the board has no room for a lane'
const e_card_dup = 'kanban: a card with that id exists'
const e_cards_full = 'kanban: the board has no room for a card'
const e_wip = 'kanban: wip_limit out of range'
const e_over = 'kanban: the lane holds more cards'
const e_lane_index = 'kanban: no such lane index'
const e_card_index = 'kanban: no such card index'
const e_own = 'kanban: a lane cannot take its own cards'
const e_has_cards = 'kanban: the lane holds cards, so name a lane to take them'
const e_no_lane = 'kanban: no lane has that id'
const e_no_card = 'kanban: no card has that id'
const e_many_tags = 'kanban: a card has at most 16 tags'
const e_dup_tag = 'kanban: tags must be unique'
const e_blank = 'kanban: title must not be only white space'
const secret = 'TOP-SECRET'
const all_spaces = [0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x20, 0x85, 0xa0, 0x1680, 0x2000, 0x2001, 0x2002,
	0x2003, 0x2004, 0x2005, 0x2006, 0x2007, 0x2008, 0x2009, 0x200a, 0x202f, 0x205f, 0x3000]!
const all_bidi = [0x061c, 0x200e, 0x200f, 0x202a, 0x202b, 0x202c, 0x202d, 0x202e, 0x2066, 0x2067,
	0x2068, 0x2069]!
const neighbors = [0x21, 0x7e, 0xa1, 0x061b, 0x061d, 0x7ff, 0x800, 0x167f, 0x1681, 0x1fff, 0x200b,
	0x200d, 0x2010, 0x2027, 0x2030, 0x205e, 0x2060, 0x2065, 0x206a, 0x2fff, 0x3001, 0xd7ff, 0xe000,
	0xfffd, 0x10000, 0x10ffff]!

// Call names one call that can fail, so a test can run the same call on many boards.
struct Call {
	op   string
	id   string
	id2  string
	at   int
	flag bool
	text string
	tags []string
	lane LaneSpec
	card CardSpec
	filt Filter
}

// Probe is a call with bad text in one position, and the name its error gives that position.
struct Probe {
	call Call
	what string
}

fn msg(what string, rest string) string {
	return 'kanban: ${what} ${rest}'
}

fn mk(opts Options) Board {
	return new(opts) or { panic(err) }
}

fn snap(b Board) string {
	return '${b.initialized}|${b.max_lanes}|${b.max_cards}|${b.columns}'
}

fn ids_in(b Board, lane_id string) []string {
	return b.lane_cards(lane_id).map(it.id)
}

fn lane_order(b Board) []string {
	return b.lanes().map(it.id)
}

fn get(b Board, id string) Card {
	return b.card(id) or { panic('no card ${id}') }
}

fn get_lane(b Board, id string) Lane {
	return b.lane(id) or { panic('no lane ${id}') }
}

// sample has lanes todo, doing (WIP limit 2) and done, with t1 and t2 in todo, d1 in doing and
// x1 in done.
fn sample() Board {
	mut b := mk(max_lanes: 5, max_cards: 10)
	b.add_lane(id: 'todo', title: 'To do') or { panic(err) }
	b.add_lane(id: 'doing', title: 'In progress', wip_limit: 2) or { panic(err) }
	b.add_lane(id: 'done', title: 'Done') or { panic(err) }
	b.add_card(id: 't1', lane_id: 'todo', title: 'Write spec', tags: ['docs'], priority: 2) or {
		panic(err)
	}
	b.add_card(
		id:       't2'
		lane_id:  'todo'
		title:    'Fix Login bug'
		tags:     ['bug', 'urgent']
		priority: 5
	) or { panic(err) }
	b.add_card(id: 'd1', lane_id: 'doing', title: 'Review PR', tags: ['review'], priority: 1) or {
		panic(err)
	}
	b.add_card(id: 'x1', lane_id: 'done', title: 'Ship v1') or { panic(err) }
	return b
}

// run performs one call and returns its result as text.
fn run(mut b Board, c Call) !string {
	match c.op {
		'add_lane' {
			b.add_lane(c.lane)!
		}
		'update_lane' {
			b.update_lane(c.id, c.text, c.at)!
		}
		'collapse' {
			return b.set_collapsed(c.id, c.flag)!.str()
		}
		'move_lane' {
			return b.move_lane(c.id, c.at)!.str()
		}
		'remove_lane' {
			return b.remove_lane(c.id, c.id2)!.str()
		}
		'add_card' {
			b.add_card(c.card)!
		}
		'update_card' {
			b.update_card(c.id, c.text, c.tags, c.at)!
		}
		'move_card' {
			r := b.move_card(c.id, c.id2, c.at)!
			return '${r.card_id}:${r.from_lane}:${r.from_index}>${r.to_lane}:${r.to_index}:${r.moved}'
		}
		'remove_card' {
			return b.remove_card(c.id)!.str()
		}
		'filter' {
			found := b.filter_cards(c.filt)!
			return found.map(it.id).join(',')
		}
		else {
			panic('unknown op')
		}
	}
	return 'ok'
}

// fails runs a call that must fail, checks that it changed nothing and did not repeat the
// secret marker, and returns the error.
fn fails(mut b Board, c Call) string {
	before := snap(b)
	if got := run(mut b, c) {
		assert false, '${c.op} should fail but returned ${got}'
		return ''
	} else {
		assert snap(b) == before, c.op
		assert !err.msg().contains(secret), c.op
		return err.msg()
	}
}

fn fails_with(mut b Board, c Call, want string) {
	got := fails(mut b, c)
	assert got == want, c.op
}

fn works(mut b Board, c Call) string {
	return run(mut b, c) or { panic('${c.op}: ${err}') }
}

// every_call lists each changing call once, and filter_cards.
fn every_call(id string) []Call {
	return [Call{
		op:   'add_lane'
		lane: LaneSpec{
			id:    id
			title: 'T'
		}
	}, Call{
		op:   'update_lane'
		id:   id
		text: 'T'
	}, Call{
		op:   'collapse'
		id:   id
		flag: true
	}, Call{
		op: 'move_lane'
		id: id
	}, Call{
		op: 'remove_lane'
		id: id
	}, Call{
		op:   'add_card'
		card: CardSpec{
			id:      'new'
			lane_id: id
			title:   'T'
		}
	}, Call{
		op:   'update_card'
		id:   't1'
		text: 'T'
	}, Call{
		op:  'move_card'
		id:  't1'
		id2: id
	}, Call{
		op: 'remove_card'
		id: 't1'
	}, Call{
		op: 'filter'
	}]
}

// id_probes puts text in every lane id, card id and tag position.
fn id_probes(text string) []Probe {
	return [Probe{
		call: Call{
			op:   'add_lane'
			lane: LaneSpec{
				id:    text
				title: 'T'
			}
		}
		what: 'lane id'
	}, Probe{
		call: Call{
			op:   'update_lane'
			id:   text
			text: 'T'
		}
		what: 'lane id'
	}, Probe{
		call: Call{
			op: 'collapse'
			id: text
		}
		what: 'lane id'
	}, Probe{
		call: Call{
			op: 'move_lane'
			id: text
		}
		what: 'lane id'
	}, Probe{
		call: Call{
			op: 'remove_lane'
			id: text
		}
		what: 'lane id'
	}, Probe{
		call: Call{
			op:  'remove_lane'
			id:  'todo'
			id2: text
		}
		what: 'lane id'
	}, Probe{
		call: Call{
			op:   'add_card'
			card: CardSpec{
				id:      text
				lane_id: 'todo'
				title:   'T'
			}
		}
		what: 'card id'
	}, Probe{
		call: Call{
			op:   'add_card'
			card: CardSpec{
				id:      'new'
				lane_id: text
				title:   'T'
			}
		}
		what: 'lane id'
	}, Probe{
		call: Call{
			op:   'add_card'
			card: CardSpec{
				id:      'new'
				lane_id: 'todo'
				title:   'T'
				tags:    ['ok', text]
			}
		}
		what: 'tag'
	}, Probe{
		call: Call{
			op:   'update_card'
			id:   text
			text: 'T'
		}
		what: 'card id'
	}, Probe{
		call: Call{
			op:   'update_card'
			id:   't1'
			text: 'T'
			tags: [text]
		}
		what: 'tag'
	}, Probe{
		call: Call{
			op:  'move_card'
			id:  text
			id2: 'todo'
		}
		what: 'card id'
	}, Probe{
		call: Call{
			op:  'move_card'
			id:  't1'
			id2: text
		}
		what: 'lane id'
	}, Probe{
		call: Call{
			op: 'remove_card'
			id: text
		}
		what: 'card id'
	}, Probe{
		call: Call{
			op:   'filter'
			filt: Filter{
				lane_id: text
			}
		}
		what: 'lane id'
	}, Probe{
		call: Call{
			op:   'filter'
			filt: Filter{
				tag: text
			}
		}
		what: 'tag'
	}]
}

// text_probes puts text in every title position and in the query.
fn text_probes(text string) []Probe {
	return [Probe{
		call: Call{
			op:   'add_lane'
			lane: LaneSpec{
				id:    'new'
				title: text
			}
		}
		what: 'title'
	}, Probe{
		call: Call{
			op:   'update_lane'
			id:   'todo'
			text: text
		}
		what: 'title'
	}, Probe{
		call: Call{
			op:   'add_card'
			card: CardSpec{
				id:      'new'
				lane_id: 'todo'
				title:   text
			}
		}
		what: 'title'
	}, Probe{
		call: Call{
			op:   'update_card'
			id:   't1'
			text: text
		}
		what: 'title'
	}, Probe{
		call: Call{
			op:   'filter'
			filt: Filter{
				query: text
			}
		}
		what: 'query'
	}]
}

fn check_unusable(mut b Board) {
	assert !b.initialized
	for c in every_call('todo') {
		fails_with(mut b, c, not_ready)
	}
	assert b.lanes().len == 0 && b.lane_cards('todo').len == 0 && b.total_cards() == 0
	assert !b.can_accept('todo', '') && !b.can_accept('todo', 't1')
	if _ := b.lane('todo') {
		assert false
	}
	if _ := b.card('t1') {
		assert false
	}
}

fn test_readme_example() {
	mut board := new(max_cards: 64)!
	board.add_lane(id: 'todo', title: 'To do')!
	board.add_lane(id: 'doing', title: 'In progress', wip_limit: 1)!
	board.add_card(id: 'bug-7', lane_id: 'todo', title: 'Fix login', tags: ['bug'], priority: 2)!
	board.add_card(id: 'doc-3', lane_id: 'todo', title: 'Write docs')!
	res := board.move_card('bug-7', 'doing', 0)!
	assert res.moved && !board.can_accept('doing', '') && board.can_accept('doing', 'bug-7')
	if _ := board.move_card('doc-3', 'doing', 1) {
		panic('the doing lane holds at most 1 card')
	}
	hits := board.filter_cards(query: 'LOGIN', tag: 'bug')!
	moved := board.remove_lane('doing', 'todo')!
	assert hits.len == 1 && hits[0].lane_id == 'doing' && moved == 1 && board.lanes().len == 1
	assert ids_in(board, 'todo') == ['doc-3', 'bug-7']
}

fn test_new_checks_the_limits() {
	plain := new()!
	assert plain.initialized && plain.max_lanes == default_max_lanes
	assert plain.max_cards == default_max_cards && plain.lanes().len == 0
	assert default_max_lanes == 32 && max_lanes_limit == 64 && default_max_cards == 512
	assert max_cards_limit == 2048 && max_id_bytes == 128 && max_title_bytes == 256
	assert max_tags_per_card == 16 && max_tag_bytes == 64
	for lanes, cards in {
		1:  1
		64: 2048
		2:  2047
	} {
		b := new(max_lanes: lanes, max_cards: cards)!
		assert b.max_lanes == lanes && b.max_cards == cards
	}
	for opts in [Options{
		max_lanes: 0
	}, Options{
		max_lanes: 65
	}, Options{
		max_lanes: -1
	}, Options{
		max_cards: 0
	}, Options{
		max_cards: 2049
	}, Options{
		max_cards: -5
	}] {
		if _ := new(opts) {
			assert false, '${opts}'
		} else {
			assert err.msg() == e_opts
		}
	}
}

fn test_zero_value_fails_closed() {
	mut zero := Board{}
	check_unusable(mut zero)
}

fn test_json_decoding_cannot_fill_in_a_board() {
	lanes := '"columns":[{"lane":{"id":"todo","title":"T"},"cards":[{"id":"t1","title":"T"}]}]'
	mut decoded := json2.decode[Board]('{"initialized":true,"max_lanes":5,"max_cards":5,${lanes}}')!
	assert decoded.max_lanes == 0 && decoded.max_cards == 0 && decoded.columns.len == 0
	check_unusable(mut decoded)
}

fn bad_utf8() []string {
	raw := [[u8(0xc2)], [u8(0xe2), 0x82], [u8(0xf0), 0x9f, 0x98], [u8(0x80)], [u8(0xbf)],
		[u8(0xc0), 0xaf], [u8(0xc1), 0xbf], [u8(0xe0), 0x80, 0xaf], [u8(0xe0), 0x9f, 0xbf],
		[u8(0xf0), 0x80, 0x80, 0xaf], [u8(0xf0), 0x8f, 0xbf, 0xbf], [u8(0xed), 0xa0, 0x80],
		[u8(0xed), 0xbf, 0xbf], [u8(0xf4), 0x90, 0x80, 0x80], [u8(0xf5), 0x80, 0x80, 0x80], [u8(0xfe)],
		[u8(0xff)], [u8(0xc2), 0x41], [u8(0xe2), 0x28, 0xa1]]
	return raw.map(it.bytestr())
}

fn controls() []string {
	mut out := []string{}
	for b in 0 .. 0x20 {
		out << [u8(b)].bytestr()
	}
	out << '\x7f'
	for code in 0x80 .. 0xa0 {
		out << rune(code).str()
	}
	return out
}

// refused checks that every probe fails with the same reason on an unchanged sample.
fn refused(probes []Probe, rest string) {
	mut b := sample()
	for p in probes {
		fails_with(mut b, p.call, msg(p.what, rest))
	}
	assert snap(b) == snap(sample())
}

fn test_probes_cover_every_position() {
	assert id_probes('x').len == 16 && text_probes('x').len == 5 && every_call('x').len == 10
	// The probe calls work with good text, so a failure in the other tests comes from the text.
	mut b := sample()
	works(mut b, id_probes('new')[0].call)
	works(mut b, text_probes('Fine title')[1].call)
	works(mut b, id_probes('gx')[8].call)
	assert get(b, 'new').tags == ['ok', 'gx'] && get_lane(b, 'todo').title == 'Fine title'
}

fn test_malformed_utf8_is_refused_everywhere() {
	bad := bad_utf8()
	assert bad.len == 19
	for b in bad {
		for text in [secret + b, b + secret, 'id' + b] {
			refused(id_probes(text), 'must be valid UTF-8')
			refused(text_probes(text), 'must be valid UTF-8')
		}
	}
}

fn test_controls_are_refused_everywhere() {
	list := controls()
	assert list.len == 32 + 1 + 32
	for c in list {
		text := secret + c + 'z'
		refused(id_probes(text), 'must not contain control characters')
		refused(text_probes(text), 'must not contain control characters')
	}
}

fn test_bidi_controls_are_refused_everywhere() {
	assert all_bidi.len == 12
	for code in all_bidi {
		text := secret + rune(code).str() + 'z'
		refused(id_probes(text), 'must not contain bidi controls')
		refused(text_probes(text), 'must not contain bidi controls')
	}
}

fn test_line_separators_are_refused_everywhere() {
	for code in [0x2028, 0x2029] {
		sep := rune(code).str()
		assert sep.len == 3 && sep[0] == 0xe2 && sep[1] == 0x80 && sep[2] == u8(code - 0x2000 + 0x80)
		for text in [secret + sep + 'z', sep + secret, 'a' + sep, sep + sep + 'ok'] {
			refused(id_probes(text), 'must not contain control characters')
			refused(text_probes(text), 'must not contain control characters')
		}
	}
	// U+2027 sits just below them and stays valid in ids, titles and tags.
	ok := rune(0x2027).str()
	mut b := sample()
	b.add_lane(id: 'a' + ok, title: 'x' + ok)!
	b.add_card(id: 'c' + ok, lane_id: 'a' + ok, title: ok + 'y', tags: ['t' + ok])!
	assert get(b, 'c' + ok).title == ok + 'y'
}

fn test_white_space() {
	assert all_spaces.len == 23
	for code in all_spaces {
		sp := rune(code).str()
		is_control := code < 0x20 || code == 0x85
		if is_control {
			refused(id_probes(secret + sp + 'z'), 'must not contain control characters')
			refused(text_probes(secret + sp + 'z'), 'must not contain control characters')
			continue
		}
		refused(id_probes(secret + sp + 'z'), 'must not contain white space')
		// Titles and queries take white space inside, but a title must not be only white space.
		mut b := sample()
		b.add_lane(id: 'w', title: sp + 'In' + sp + 'Progress' + sp)!
		b.add_card(id: 'cw', lane_id: 'w', title: 'two' + sp + 'words')!
		b.update_card('t1', sp + 'x', [], 0)!
		found := b.filter_cards(query: sp)!
		found_ids := found.map(it.id)
		assert 't1' in found_ids && 'cw' in found_ids && get_lane(b, 'w').title.len > 10
		for p in text_probes(sp + sp) {
			if p.what == 'title' {
				fails_with(mut b, p.call, e_blank)
			} else {
				works(mut b, p.call)
			}
		}
	}
}

fn test_neighbors_of_refused_characters_are_accepted() {
	for code in neighbors {
		ch := rune(code).str()
		mut b := sample()
		b.add_lane(id: 'n' + ch, title: 'L' + ch, wip_limit: 1)!
		b.add_card(id: 'c' + ch, lane_id: 'n' + ch, title: 'T' + ch, tags: ['g' + ch])!
		b.update_card('c' + ch, ch, ['h' + ch], 3)!
		found := b.filter_cards(lane_id: 'n' + ch, tag: 'h' + ch, query: ch)!
		assert found.len == 1 && found[0].id == 'c' + ch && found[0].title == ch
		r := b.move_card('c' + ch, 'todo', 0)!
		assert r.moved && ids_in(b, 'todo') == ['c' + ch, 't1', 't2']
		collapsed := b.set_collapsed('n' + ch, true)!
		moved := b.move_lane('n' + ch, 0)!
		b.update_lane('n' + ch, ch, 0)!
		left := b.remove_lane('n' + ch, '')!
		removed := b.remove_card('c' + ch)!
		assert collapsed && moved && left == 0 && removed
		assert lane_order(b) == ['todo', 'doing', 'done']
	}
}

fn test_length_limits() {
	mut b := mk(max_lanes: 5, max_cards: 10)
	long_lane := 'l'.repeat(max_id_bytes)
	wide := 'é'.repeat(64)
	assert wide.len == 128
	b.add_lane(id: long_lane, title: 't'.repeat(max_title_bytes))!
	b.add_lane(id: wide, title: 'W')!
	tags := ['g'.repeat(max_tag_bytes), 'ü'.repeat(32)]
	b.add_card(id: 'c'.repeat(max_id_bytes), lane_id: long_lane, title: 'q'.repeat(256), tags: tags)!
	found := b.filter_cards(lane_id: long_lane, tag: 'ü'.repeat(32), query: 'Q'.repeat(256))!
	assert found.len == 1 && found[0].tags == tags && b.total_cards() == 1
	mut s := sample()
	for p in id_probes('x'.repeat(129)) {
		limit := if p.what == 'tag' { 64 } else { 128 }
		fails_with(mut s, p.call, msg(p.what, 'must not exceed ${limit} bytes'))
	}
	for p in id_probes('x'.repeat(65)) {
		if p.what == 'tag' {
			fails_with(mut s, p.call, 'kanban: tag must not exceed 64 bytes')
		}
	}
	for p in text_probes('x'.repeat(257)) {
		fails_with(mut s, p.call, msg(p.what, 'must not exceed 256 bytes'))
	}
	// An empty fallback and empty filter fields are allowed; every other empty text is refused.
	for k, p in id_probes('') {
		if k !in [5, 14, 15] {
			fails_with(mut s, p.call, msg(p.what, 'must not be empty'))
		}
	}
	titles := text_probes('')[..4]
	for p in titles {
		fails_with(mut s, p.call, msg(p.what, 'must not be empty'))
	}
	assert snap(s) == snap(sample())
}

fn test_add_lane() {
	mut b := mk(max_lanes: 3, max_cards: 4)
	b.add_lane(id: 'a', title: 'A', wip_limit: 4, collapsed: true)!
	b.add_lane(id: 'b', title: 'B')!
	a := get_lane(b, 'a')
	assert a.title == 'A' && a.wip_limit == 4 && a.collapsed && a.card_ids.len == 0
	assert !get_lane(b, 'b').collapsed && lane_order(b) == ['a', 'b']
	fails_with(mut b, Call{ op: 'add_lane', lane: LaneSpec{ id: 'a', title: 'Again' } }, e_lane_dup)
	for wip in [-1, 5, 1000] {
		fails_with(mut b, Call{ op: 'add_lane', lane: LaneSpec{ id: 'c', title: 'C', wip_limit: wip } },
			e_wip)
	}
	b.add_lane(id: 'c', title: 'C', wip_limit: 0)!
	fails_with(mut b, Call{ op: 'add_lane', lane: LaneSpec{ id: 'd', title: 'D' } }, e_lanes_full)
	// Lane ids are compared byte for byte, and card ids live apart from them.
	mut c := mk(max_lanes: 4, max_cards: 4)
	c.add_lane(id: 'x', title: 'x')!
	c.add_lane(id: 'X', title: 'X')!
	c.add_card(id: 'x', lane_id: 'X', title: 'card x')!
	assert lane_order(c) == ['x', 'X'] && get(c, 'x').lane_id == 'X'
	if _ := b.lane('zz') {
		assert false
	}
}

fn test_update_lane() {
	mut b := sample()
	b.update_lane('doing', 'Doing now', 3)!
	l := get_lane(b, 'doing')
	assert l.title == 'Doing now' && l.wip_limit == 3 && l.card_ids == ['d1'] && !l.collapsed
	b.update_lane('todo', 'Backlog', 2)!
	assert get_lane(b, 'todo').wip_limit == 2
	fails_with(mut b, Call{ op: 'update_lane', id: 'todo', text: 'T', at: 1 }, e_over)
	b.update_lane('todo', 'Backlog', 0)!
	fails_with(mut b, Call{ op: 'update_lane', id: 'todo', text: 'T', at: -1 }, e_wip)
	fails_with(mut b, Call{ op: 'update_lane', id: 'todo', text: 'T', at: 11 }, e_wip)
	b.update_lane('todo', 'Backlog', 10)!
	fails_with(mut b, Call{ op: 'update_lane', id: 'nope', text: 'T' }, e_no_lane)
	// The title and the limit are both checked before anything changes.
	fails_with(mut b, Call{ op: 'update_lane', id: 'todo', text: ' ', at: 0 }, e_blank)
	assert get_lane(b, 'todo').wip_limit == 10 && get_lane(b, 'todo').title == 'Backlog'
}

fn test_set_collapsed() {
	mut b := sample()
	first := b.set_collapsed('done', true)!
	again := b.set_collapsed('done', true)!
	assert first && !again && get_lane(b, 'done').collapsed && !get_lane(b, 'todo').collapsed
	back := b.set_collapsed('done', false)!
	still := b.set_collapsed('todo', false)!
	assert back && !still && snap(b) == snap(sample())
	fails_with(mut b, Call{ op: 'collapse', id: 'nope', flag: true }, e_no_lane)
}

fn test_move_lane() {
	mut b := sample()
	to_end := b.move_lane('todo', 2)!
	assert to_end && lane_order(b) == ['doing', 'done', 'todo']
	in_place := b.move_lane('done', 1)!
	to_front := b.move_lane('done', 0)!
	assert !in_place && to_front && lane_order(b) == ['done', 'doing', 'todo']
	to_middle := b.move_lane('todo', 1)!
	assert to_middle && lane_order(b) == ['done', 'todo', 'doing']
	assert ids_in(b, 'todo') == ['t1', 't2']
	for at in [-1, 3, 100] {
		fails_with(mut b, Call{ op: 'move_lane', id: 'todo', at: at }, e_lane_index)
	}
	fails_with(mut b, Call{ op: 'move_lane', id: 'nope', at: 0 }, e_no_lane)
}

fn test_remove_lane() {
	mut b := sample()
	fails_with(mut b, Call{ op: 'remove_lane', id: 'todo' }, e_has_cards)
	fails_with(mut b, Call{ op: 'remove_lane', id: 'todo', id2: 'todo' }, e_own)
	fails_with(mut b, Call{ op: 'remove_lane', id: 'todo', id2: 'nope' }, e_no_lane)
	fails_with(mut b, Call{ op: 'remove_lane', id: 'nope', id2: 'todo' }, e_no_lane)
	// doing holds d1 under a limit of 2, so the two cards of todo do not fit.
	fails_with(mut b, Call{ op: 'remove_lane', id: 'todo', id2: 'doing' }, no_room)
	moved := b.remove_lane('todo', 'done')!
	assert moved == 2 && lane_order(b) == ['doing', 'done']
	assert ids_in(b, 'done') == ['x1', 't1', 't2']
	t2 := get(b, 't2')
	assert t2.lane_id == 'done' && t2.position == 2 && t2.tags == ['bug', 'urgent']
	// An exact fit passes the limit check.
	b.add_lane(id: 'q', title: 'QA')!
	b.add_card(id: 'q1', lane_id: 'q', title: 'Check')!
	fit := b.remove_lane('q', 'doing')!
	assert fit == 1 && ids_in(b, 'doing') == ['d1', 'q1'] && get(b, 'q1').position == 1
	// An empty lane goes with or without a fallback, which must still be a known lane.
	b.add_lane(id: 'e1', title: 'Empty')!
	b.add_lane(id: 'e2', title: 'Empty')!
	fails_with(mut b, Call{ op: 'remove_lane', id: 'e1', id2: 'nope' }, e_no_lane)
	fails_with(mut b, Call{ op: 'remove_lane', id: 'e1', id2: 'e1' }, e_own)
	with_fallback := b.remove_lane('e1', 'done')!
	without := b.remove_lane('e2', '')!
	assert with_fallback == 0 && without == 0 && b.total_cards() == 5
	assert lane_order(b) == ['doing', 'done']
	if _ := b.lane('todo') {
		assert false
	}
}

fn test_add_card() {
	mut b := sample()
	c := get(b, 't2')
	assert c.id == 't2'
	assert c.lane_id == 'todo' && c.title == 'Fix Login bug' && c.tags == ['bug', 'urgent']
	assert c.priority == 5 && c.position == 1 && get(b, 't1').position == 0
	assert b.total_cards() == 4
	add := fn (id string, lane_id string) Call {
		return Call{
			op:   'add_card'
			card: CardSpec{
				id:      id
				lane_id: lane_id
				title:   'T'
			}
		}
	}
	fails_with(mut b, add('d1', 'todo'), e_card_dup)
	fails_with(mut b, add('n1', 'nope'), e_no_lane)
	b.add_card(id: 'd2', lane_id: 'doing', title: 'Second', priority: -7)!
	assert get(b, 'd2').priority == -7 && ids_in(b, 'doing') == ['d1', 'd2']
	fails_with(mut b, add('d3', 'doing'), no_room)
	mut tags := []string{len: max_tags_per_card, init: 'tag${index}'}
	b.add_card(id: 'many', lane_id: 'done', title: 'Many', tags: tags)!
	// The board copies the tags, so the caller can reuse its array.
	tags[0] = 'changed'
	assert get(b, 'many').tags.len == 16 && get(b, 'many').tags[0] == 'tag0'
	tags << 'one-more'
	fails_with(mut b, Call{
		op:   'add_card'
		card: CardSpec{
			id:      'more'
			lane_id: 'done'
			title:   'T'
			tags:    tags
		}
	}, e_many_tags)
	fails_with(mut b, Call{
		op:   'add_card'
		card: CardSpec{
			id:      'dup'
			lane_id: 'done'
			title:   'T'
			tags:    ['a', 'b', 'a']
		}
	}, e_dup_tag)
	// Tags are compared byte for byte, so case variants are different tags.
	b.add_card(id: 'case', lane_id: 'done', title: 'T', tags: ['Bug', 'bug'])!
	assert b.total_cards() == 7
	b.add_card(id: 'n8', lane_id: 'todo', title: 'Eight')!
	b.add_card(id: 'n9', lane_id: 'todo', title: 'Nine')!
	assert b.total_cards() == 9
	b.add_card(id: 'n10', lane_id: 'todo', title: 'Ten')!
	fails_with(mut b, add('n11', 'todo'), e_cards_full)
	assert b.total_cards() == 10 && ids_in(b, 'todo') == ['t1', 't2', 'n8', 'n9', 'n10']
}

fn test_update_card() {
	mut b := sample()
	b.update_card('d1', 'Review the PR', ['review', 'p1'], 9)!
	c := get(b, 'd1')
	assert c.title == 'Review the PR' && c.tags == ['review', 'p1'] && c.priority == 9
	assert c.lane_id == 'doing' && c.position == 0
	b.update_card('d1', 'No tags', [], 0)!
	assert get(b, 'd1').tags.len == 0
	fails_with(mut b, Call{ op: 'update_card', id: 'nope', text: 'T' }, e_no_card)
	fails_with(mut b, Call{ op: 'update_card', id: 'd1', text: 'T', tags: ['x', 'x'] }, e_dup_tag)
	many := []string{len: 17, init: 'tag${index}'}
	fails_with(mut b, Call{ op: 'update_card', id: 'd1', text: 'T', tags: many }, e_many_tags)
	mut tags := ['keep']
	b.update_card('t1', 'Kept', tags, 1)!
	tags[0] = 'changed'
	assert get(b, 't1').tags == ['keep']
}

fn move_text(b Board, card_id string, lane_id string, at int) string {
	mut copy_b := b
	return works(mut copy_b, Call{ op: 'move_card', id: card_id, id2: lane_id, at: at })
}

fn test_move_card_within_a_lane() {
	mut b := sample()
	b.add_card(id: 'd2', lane_id: 'doing', title: 'Second')!
	// doing is at its limit of 2, and reordering inside it still works.
	assert !b.can_accept('doing', '') && b.can_accept('doing', 'd1')
	r := b.move_card('d1', 'doing', 1)!
	assert r.moved && r.from_index == 0 && r.to_index == 1 && r.from_lane == 'doing'
	assert r.to_lane == 'doing' && r.card_id == 'd1' && ids_in(b, 'doing') == ['d2', 'd1']
	before := snap(b)
	same := b.move_card('d1', 'doing', 1)!
	assert !same.moved && same.from_index == 1 && same.to_index == 1 && snap(b) == before
	for at in [-1, 2, 5] {
		fails_with(mut b, Call{ op: 'move_card', id: 'd1', id2: 'doing', at: at }, e_card_index)
	}
	b.add_card(id: 't3', lane_id: 'todo', title: 'Three')!
	front := b.move_card('t3', 'todo', 0)!
	assert front.moved && front.from_index == 2 && get(b, 't1').position == 1
	assert ids_in(b, 'todo') == ['t3', 't1', 't2']
	assert move_text(b, 't1', 'todo', 2) == 't1:todo:1>todo:2:true'
	assert ids_in(b, 'todo') == ['t3', 't1', 't2']
}

fn test_move_card_across_lanes() {
	mut b := sample()
	r := b.move_card('t2', 'done', 0)!
	assert r.moved && r.from_lane == 'todo' && r.from_index == 1 && r.to_lane == 'done'
	assert ids_in(b, 'done') == ['t2', 'x1'] && ids_in(b, 'todo') == ['t1']
	t2 := get(b, 't2')
	assert t2.lane_id == 'done' && t2.position == 0 && get(b, 'x1').position == 1
	last := b.move_card('t1', 'done', 2)!
	assert last.moved && last.to_index == 2 && ids_in(b, 'todo').len == 0
	assert ids_in(b, 'done') == ['t2', 'x1', 't1']
	for at in [-1, 4] {
		fails_with(mut b, Call{ op: 'move_card', id: 'd1', id2: 'done', at: at }, e_card_index)
	}
	b.move_card('t1', 'doing', 1)!
	assert ids_in(b, 'doing') == ['d1', 't1']
	// doing is full now, so no card can come in, at any index.
	for at in [0, 1, 2] {
		fails_with(mut b, Call{ op: 'move_card', id: 'x1', id2: 'doing', at: at }, no_room)
	}
	fails_with(mut b, Call{ op: 'move_card', id: 'x1', id2: 'doing', at: 3 }, e_card_index)
	fails_with(mut b, Call{ op: 'move_card', id: 'nope', id2: 'doing' }, e_no_card)
	fails_with(mut b, Call{ op: 'move_card', id: 'x1', id2: 'nope' }, e_no_lane)
	assert move_text(b, 'd1', 'todo', 0) == 'd1:doing:0>todo:0:true'
}

fn test_remove_card() {
	mut b := sample()
	first := b.remove_card('t1')!
	assert first && ids_in(b, 'todo') == ['t2'] && get(b, 't2').position == 0
	again := b.remove_card('t1')!
	never := b.remove_card('nope')!
	last := b.remove_card('d1')!
	assert !again && !never && last && b.total_cards() == 2
	assert b.can_accept('doing', '') && get_lane(b, 'doing').card_ids.len == 0
	if _ := b.card('t1') {
		assert false
	}
	// A removed id can be used again.
	b.add_card(id: 't1', lane_id: 'done', title: 'Again')!
	assert get(b, 't1').lane_id == 'done'
}

fn test_can_accept() {
	mut b := sample()
	assert b.can_accept('todo', '') && b.can_accept('doing', '') && b.can_accept('doing', 'x1')
	assert !b.can_accept('nope', '') && !b.can_accept('', '') && !b.can_accept('bad id', 'd1')
	b.add_card(id: 'd2', lane_id: 'doing', title: 'Second')!
	assert !b.can_accept('doing', '') && !b.can_accept('doing', 'x1')
	assert b.can_accept('doing', 'd1') && b.can_accept('doing', 'd2')
	b.update_lane('todo', 'To do', 2)!
	assert !b.can_accept('todo', 'd1') && b.can_accept('todo', 't2')
}

fn filtered(b Board, f Filter) []string {
	found := b.filter_cards(f) or { panic(err) }
	return found.map(it.id)
}

fn test_filter_cards() {
	mut b := sample()
	assert filtered(b, Filter{}) == ['t1', 't2', 'd1', 'x1']
	assert filtered(b, Filter{ lane_id: 'todo' }) == ['t1', 't2']
	assert filtered(b, Filter{ lane_id: 'nope' }).len == 0
	assert filtered(b, Filter{ tag: 'bug' }) == ['t2']
	assert filtered(b, Filter{ tag: 'BUG' }).len == 0
	assert filtered(b, Filter{ query: 'LOGIN' }) == ['t2']
	assert filtered(b, Filter{ query: 'r' }) == ['t1', 'd1']
	assert filtered(b, Filter{ query: 'X1' }) == ['x1']
	assert filtered(b, Filter{ query: 'v1' }) == ['x1']
	assert filtered(b, Filter{ lane_id: 'todo', query: 'spec' }) == ['t1']
	assert filtered(b, Filter{ lane_id: 'doing', tag: 'bug' }).len == 0
	b.move_lane('done', 0)!
	assert filtered(b, Filter{}) == ['x1', 't1', 't2', 'd1']
	b.set_collapsed('todo', true)!
	assert filtered(b, Filter{ include_collapsed: false }) == ['x1', 'd1']
	assert filtered(b, Filter{ lane_id: 'todo', include_collapsed: false }).len == 0
	assert filtered(b, Filter{ lane_id: 'todo' }) == ['t1', 't2']
	found := b.filter_cards(tag: 'urgent')!
	assert found.len == 1 && found[0].lane_id == 'todo' && found[0].position == 1
	// Only A-Z are folded, so other letters match their own case only.
	b.add_card(id: 'u1', lane_id: 'doing', title: 'Ébauche')!
	assert filtered(b, Filter{ query: 'ébauche' }).len == 0
	assert filtered(b, Filter{ query: 'ÉBAUCHE' }) == ['u1']
}

fn test_reads_return_copies() {
	b := sample()
	want := snap(b)
	mut all := b.lanes().clone()
	all[0] = Lane{
		id: 'changed'
	}
	mut ids := unsafe { all[1].card_ids }
	ids[0] = 'changed'
	one := get_lane(b, 'todo')
	mut one_ids := unsafe { one.card_ids }
	one_ids[1] = 'changed'
	c := get(b, 't2')
	mut tags := unsafe { c.tags }
	tags[0] = 'changed'
	mut cards := b.lane_cards('todo').clone()
	mut card_tags := unsafe { cards[0].tags }
	card_tags[0] = 'changed'
	cards[1] = Card{
		id: 'changed'
	}
	found := b.filter_cards(tag: 'bug')!
	mut found_tags := unsafe { found[0].tags }
	found_tags[1] = 'changed'
	assert snap(b) == want && all[0].id == 'changed' && ids[0] == 'changed'
	assert one_ids[1] == 'changed' && tags[0] == 'changed' && card_tags[0] == 'changed'
	assert found_tags[1] == 'changed' && cards[1].id == 'changed'
	assert lane_order(b) == ['todo', 'doing', 'done'] && get(b, 't2').tags == ['bug', 'urgent']
	assert ids_in(b, 'todo') == ['t1', 't2'] && get(b, 't1').tags == ['docs']
}

// changing_calls lists one successful call of each of the 9 changing functions on sample.
fn changing_calls() []Call {
	return [Call{
		op:   'add_lane'
		lane: LaneSpec{
			id:    'new'
			title: 'New'
		}
	}, Call{
		op:   'update_lane'
		id:   'todo'
		text: 'Renamed'
		at:   5
	}, Call{
		op:   'collapse'
		id:   'todo'
		flag: true
	}, Call{
		op: 'move_lane'
		id: 'done'
		at: 0
	}, Call{
		op:  'remove_lane'
		id:  'todo'
		id2: 'done'
	}, Call{
		op:   'add_card'
		card: CardSpec{
			id:      'new'
			lane_id: 'todo'
			title:   'New'
			tags:    ['n']
		}
	}, Call{
		op:   'update_card'
		id:   't2'
		text: 'Renamed'
		tags: ['z']
		at:   1
	}, Call{
		op:  'move_card'
		id:  't1'
		id2: 'todo'
		at:  1
	}, Call{
		op: 'remove_card'
		id: 't2'
	}]
}

fn test_every_change_leaves_a_copy_alone() {
	base := sample()
	want := snap(base)
	calls := changing_calls()
	assert calls.len == 9
	for c in calls {
		mut fresh := base
		works(mut fresh, c)
		assert snap(fresh) != want, c.op
		assert snap(base) == want, c.op
		// The copy keeps its own state when another copy makes the same change next.
		changed := snap(fresh)
		mut again := base
		works(mut again, c)
		assert snap(fresh) == changed && snap(again) == changed, c.op
		// And when the copy changes again, the original still keeps its own.
		for d in calls {
			mut twice := fresh
			_ = run(mut twice, d) or { '' }
			assert snap(fresh) == changed && snap(base) == want, '${c.op} ${d.op}'
		}
	}
}

fn test_two_copies_that_change_stay_apart() {
	base := sample()
	mut left := base
	mut right := base
	left.move_card('t1', 'done', 0)!
	right.move_card('t2', 'doing', 1)!
	right.update_card('t1', 'Right', ['r'], 0)!
	left.remove_lane('todo', 'done')!
	assert ids_in(left, 'done') == ['t1', 'x1', 't2'] && lane_order(left) == ['doing', 'done']
	assert ids_in(right, 'todo') == ['t1'] && ids_in(right, 'doing') == ['d1', 't2']
	assert get(right, 't1').title == 'Right' && get(left, 't1').title == 'Write spec'
	assert snap(base) == snap(sample())
}

fn test_the_largest_board() {
	mut b := mk(max_lanes: max_lanes_limit, max_cards: max_cards_limit)
	for i in 0 .. max_lanes_limit {
		b.add_lane(
			id:        'l${i}'
			title:     'Lane ${i}'
			wip_limit: if i == 0 { max_cards_limit } else { 0 }
		)!
	}
	fails_with(mut b, Call{ op: 'add_lane', lane: LaneSpec{ id: 'more', title: 'M' } }, e_lanes_full)
	for i in 0 .. max_cards_limit {
		b.add_card(id: 'c${i}', lane_id: 'l${i % 2}', title: 'Card ${i}')!
	}
	assert b.total_cards() == max_cards_limit
	fails_with(mut b, Call{ op: 'add_card', card: CardSpec{ id: 'more', lane_id: 'l5', title: 'M' } },
		e_cards_full)
	moved := b.remove_lane('l1', 'l0')!
	assert moved == max_cards_limit / 2 && b.lane_cards('l0').len == max_cards_limit
	assert get(b, 'c2047').position == 2047
	assert b.lanes().len == max_lanes_limit - 1
}

// The rest checks Board against a model written from the README, step by step.

struct MLane {
mut:
	id        string
	title     string
	wip       int
	collapsed bool
	cards     []string
}

struct MCard {
mut:
	title    string
	tags     []string
	priority int
}

struct Model {
mut:
	lanes     []MLane
	cards     map[string]MCard
	max_lanes int
	max_cards int
}

struct Rng {
mut:
	state u64
}

fn (mut r Rng) below(n int) int {
	r.state = r.state * 6364136223846793005 + 1442695040888963407
	return int((r.state >> 33) % u64(n))
}

fn lower(s string) string {
	mut out := []u8{}
	for ch in s {
		out << if ch >= `A` && ch <= `Z` { ch + 32 } else { ch }
	}
	return out.bytestr()
}

// The pools hold only good text except 'bad id', which has a space, and the title ' '.
fn good_id(id string) bool {
	return id != '' && !id.contains(' ')
}

fn (m Model) lane_at(id string) int {
	for i, l in m.lanes {
		if l.id == id {
			return i
		}
	}
	return -1
}

fn (m Model) home(card_id string) int {
	for i, l in m.lanes {
		if card_id in l.cards {
			return i
		}
	}
	return -1
}

fn (m Model) total() int {
	mut n := 0
	for l in m.lanes {
		n += l.cards.len
	}
	return n
}

fn (m Model) room(i int) int {
	return if m.lanes[i].wip == 0 { 1000000 } else { m.lanes[i].wip - m.lanes[i].cards.len }
}

fn tags_ok(tags []string) bool {
	for k, t in tags {
		if tags.index(t) < k {
			return false
		}
	}
	return true
}

// apply does what the README says a call does, or returns an error when the call must fail.
fn (mut m Model) apply(c Call) !string {
	match c.op {
		'add_lane' {
			s := c.lane
			if !good_id(s.id) || s.title.trim_space() == '' || s.wip_limit < 0
				|| s.wip_limit > m.max_cards || m.lane_at(s.id) >= 0 || m.lanes.len >= m.max_lanes {
				return error('refused')
			}
			m.lanes << MLane{
				id:        s.id
				title:     s.title
				wip:       s.wip_limit
				collapsed: s.collapsed
			}
		}
		'update_lane' {
			i := m.lane_at(c.id)
			if !good_id(c.id) || i < 0 || c.text.trim_space() == '' || c.at < 0
				|| c.at > m.max_cards || (c.at > 0 && m.lanes[i].cards.len > c.at) {
				return error('refused')
			}
			m.lanes[i].title = c.text
			m.lanes[i].wip = c.at
		}
		'collapse' {
			i := m.lane_at(c.id)
			if !good_id(c.id) || i < 0 {
				return error('refused')
			}
			changed := m.lanes[i].collapsed != c.flag
			m.lanes[i].collapsed = c.flag
			return changed.str()
		}
		'move_lane' {
			i := m.lane_at(c.id)
			if !good_id(c.id) || i < 0 || c.at < 0 || c.at >= m.lanes.len {
				return error('refused')
			}
			l := m.lanes[i]
			m.lanes.delete(i)
			m.lanes.insert(c.at, l)
			return (i != c.at).str()
		}
		'remove_lane' {
			i := m.lane_at(c.id)
			if !good_id(c.id) || i < 0 {
				return error('refused')
			}
			n := m.lanes[i].cards.len
			if c.id2 == '' {
				if n > 0 {
					return error('refused')
				}
			} else {
				j := m.lane_at(c.id2)
				if !good_id(c.id2) || j < 0 || j == i || n > m.room(j) {
					return error('refused')
				}
				m.lanes[j].cards << m.lanes[i].cards
			}
			m.lanes.delete(i)
			return n.str()
		}
		'add_card' {
			s := c.card
			i := m.lane_at(s.lane_id)
			if !good_id(s.id) || s.title.trim_space() == '' || !tags_ok(s.tags)
				|| !good_id(s.lane_id) || i < 0 || s.id in m.cards || m.total() >= m.max_cards
				|| m.room(i) < 1 {
				return error('refused')
			}
			m.lanes[i].cards << s.id
			m.cards[s.id] = MCard{
				title:    s.title
				tags:     s.tags.clone()
				priority: s.priority
			}
		}
		'update_card' {
			if !good_id(c.id) || c.id !in m.cards || c.text.trim_space() == '' || !tags_ok(c.tags) {
				return error('refused')
			}
			m.cards[c.id] = MCard{
				title:    c.text
				tags:     c.tags.clone()
				priority: c.at
			}
		}
		'move_card' {
			i := m.home(c.id)
			j := m.lane_at(c.id2)
			if !good_id(c.id) || i < 0 || !good_id(c.id2) || j < 0 {
				return error('refused')
			}
			from := m.lanes[i].cards.index(c.id)
			last := if i == j { m.lanes[j].cards.len - 1 } else { m.lanes[j].cards.len }
			if c.at < 0 || c.at > last || (i != j && m.room(j) < 1) {
				return error('refused')
			}
			m.lanes[i].cards.delete(from)
			m.lanes[j].cards.insert(c.at, c.id)
			moved := i != j || c.at != from
			return '${c.id}:${m.lanes[i].id}:${from}>${c.id2}:${c.at}:${moved}'
		}
		'remove_card' {
			if !good_id(c.id) {
				return error('refused')
			}
			i := m.home(c.id)
			if i < 0 {
				return 'false'
			}
			m.lanes[i].cards.delete(m.lanes[i].cards.index(c.id))
			m.cards.delete(c.id)
			return 'true'
		}
		'filter' {
			f := c.filt
			if (f.lane_id != '' && !good_id(f.lane_id)) || (f.tag != '' && !good_id(f.tag)) {
				return error('refused')
			}
			mut out := []string{}
			for l in m.lanes {
				if (f.lane_id != '' && l.id != f.lane_id) || (l.collapsed && !f.include_collapsed) {
					continue
				}
				for id in l.cards {
					card := m.cards[id]
					q := lower(f.query)
					hit := lower(card.title).contains(q) || lower(id).contains(q)
					if hit && (f.tag == '' || f.tag in card.tags) {
						out << id
					}
				}
			}
			return out.join(',')
		}
		else {
			panic('unknown op')
		}
	}
	return 'ok'
}

const pool_ops = ['add_lane', 'update_lane', 'collapse', 'move_lane', 'remove_lane', 'add_card',
	'add_card', 'add_card', 'update_card', 'move_card', 'move_card', 'move_card', 'remove_card',
	'filter', 'filter']!
const pool_lanes = ['todo', 'doing', 'done', 'qa', 'B7', 'x']!
const pool_cards = ['c1', 'c2', 'C3', 'd4', 'e5', 'f6', 'g7', 'h8', 'i9', 'j10', 'k', 'L']!
const pool_titles = ['Fix bug', 'write DOCS', 'Review', 'Ship it', 'e1', ' ']!
const pool_tags = ['bug', 'docs', 'ui', 'p1', 'Urgent']!
const pool_queries = ['', '', 'fix', 'DOC', 'e', 'zz', 'c', ' ']!
const pool_wips = [0, 0, 0, 1, 2, 3, 4, -1]!

// lane_id mostly takes a lane of m, so calls reach existing lanes, and sometimes a malformed id.
fn (mut r Rng) lane_id(m Model) string {
	if r.below(20) == 0 {
		return 'bad id'
	}
	if m.lanes.len > 0 && r.below(4) != 0 {
		return m.lanes[r.below(m.lanes.len)].id
	}
	return pool_lanes[r.below(pool_lanes.len)]
}

fn (mut r Rng) card_id(m Model) string {
	if r.below(20) == 0 {
		return 'bad id'
	}
	mut known := []string{}
	for l in m.lanes {
		known << l.cards
	}
	if known.len > 0 && r.below(4) != 0 {
		return known[r.below(known.len)]
	}
	return pool_cards[r.below(pool_cards.len)]
}

fn (mut r Rng) call(m Model) Call {
	op := pool_ops[r.below(pool_ops.len)]
	lane := r.lane_id(m)
	lane2 := r.lane_id(m)
	card := r.card_id(m)
	fresh_lane := pool_lanes[r.below(pool_lanes.len)]
	fresh_card := if r.below(20) == 0 { 'bad id' } else { pool_cards[r.below(pool_cards.len)] }
	at := r.below(6) - 1
	wip := pool_wips[r.below(pool_wips.len)]
	flag := r.below(2) == 0
	title := pool_titles[r.below(pool_titles.len)]
	count := r.below(4)
	mut tags := []string{}
	for _ in 0 .. count {
		tags << pool_tags[r.below(pool_tags.len)]
	}
	priority := r.below(10) - 3
	fallback := if r.below(3) == 0 { '' } else { lane2 }
	tag := if r.below(3) == 0 { pool_tags[r.below(pool_tags.len)] } else { '' }
	filter_lane := if r.below(3) == 0 { lane } else { '' }
	query := pool_queries[r.below(pool_queries.len)]
	include := r.below(4) != 0
	return Call{
		op:   op
		id:   if op in ['update_card', 'move_card', 'remove_card'] { card } else { lane }
		id2:  if op == 'remove_lane' { fallback } else { lane2 }
		at:   if op == 'update_lane' {
			wip
		} else if op == 'update_card' {
			priority
		} else {
			at
		}
		flag: flag
		text: title
		tags: tags
		lane: LaneSpec{
			id:        fresh_lane
			title:     title
			wip_limit: wip
			collapsed: flag
		}
		card: CardSpec{
			id:       fresh_card
			lane_id:  lane
			title:    title
			tags:     tags
			priority: priority
		}
		filt: Filter{
			lane_id:           filter_lane
			tag:               tag
			query:             query
			include_collapsed: include
		}
	}
}

fn same_state(b Board, m Model) bool {
	got := b.lanes()
	if got.len != m.lanes.len || b.total_cards() != m.total() || m.total() != m.cards.len {
		return false
	}
	for i, l in got {
		w := m.lanes[i]
		if l.id != w.id || l.title != w.title || l.wip_limit != w.wip || l.collapsed != w.collapsed
			|| l.card_ids != w.cards || ids_in(b, w.id) != w.cards {
			return false
		}
		if b.can_accept(w.id, '') != (m.room(i) > 0) {
			return false
		}
		for k, id in w.cards {
			c := b.card(id) or { return false }
			mc := m.cards[id]
			if c.id != id || c.lane_id != w.id || c.position != k || c.title != mc.title
				|| c.tags != mc.tags || c.priority != mc.priority || !b.can_accept(w.id, id) {
				return false
			}
		}
	}
	return true
}

fn test_random_steps_match_a_model() {
	configs := [Options{
		max_lanes: 3
		max_cards: 5
	}, Options{
		max_lanes: 4
		max_cards: 8
	}, Options{
		max_lanes: 6
		max_cards: 12
	}, Options{
		max_lanes: 2
		max_cards: 3
	}, Options{
		max_lanes: 5
		max_cards: 20
	}]
	mut r := Rng{
		state: 20261208
	}
	mut steps := 0
	mut failures := 0
	mut done := map[string]int{}
	mut why := map[string]int{}
	for opts in configs {
		mut b := mk(opts)
		mut m := Model{
			max_lanes: opts.max_lanes
			max_cards: opts.max_cards
		}
		for _ in 0 .. 2000 {
			c := r.call(m)
			if want := m.apply(c) {
				got := run(mut b, c) or { panic('step ${steps} ${c.op} failed: ${err}') }
				assert got == want, 'step ${steps} ${c.op}'
				done[c.op]++
			} else {
				before := snap(b)
				if got := run(mut b, c) {
					assert false, 'step ${steps} ${c.op} should fail but returned ${got}'
				} else {
					assert err.msg().starts_with('kanban: ')
					why[err.msg()]++
				}
				assert snap(b) == before, 'step ${steps} ${c.op}'
				failures++
			}
			assert same_state(b, m), 'step ${steps} ${c.op}'
			steps++
		}
	}
	assert steps == 10000
	// About 5300 of the steps fail with this seed. The bounds catch a generator that stopped
	// reaching full lanes and boards, lanes that still hold cards and indexes out of range.
	assert failures > 3500 && failures < 7000
	assert why[no_room] > 60 && why[e_cards_full] > 40 && why[e_lanes_full] > 25
	assert why[e_over] > 10 && why[e_has_cards] > 50 && why[e_own] > 50
	assert why[e_card_index] > 400 && why[e_lane_index] > 150
	assert done['move_card'] > 200 && done['remove_lane'] > 80 && done['add_card'] > 250
	assert done['filter'] > 700 && done['update_lane'] > 150 && done['collapse'] > 250
}
