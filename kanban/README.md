# `ui.kanban`

Opt-in state for a Kanban board (`import ui.kanban`), such as an issue tracker, a sprint board, a review queue or a pipeline of tasks for AI agents. It keeps ordered lanes, each with an optional work-in-progress (WIP) limit and a collapsed flag, and ordered cards with tags and a priority. It has no imports, no global state and no floats, and it draws nothing: the application draws `lanes()` and `lane_cards()` and calls these functions from its drag and drop, keys and scripts.

```v
import ui.kanban

mut board := kanban.new(max_cards: 64)!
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
```

## Semantics
- **Limits**: `new` takes `max_lanes` 1 to 64 (32 by default) and `max_cards` 1 to 2048 across all lanes (512 by default). Lane and card ids have 1 to 128 bytes, titles and queries 1 to 256, and a card has at most 16 different tags of 1 to 64 bytes each.
- **Lanes**: lane ids are unique. `add_lane` appends a lane on the right and fails at `max_lanes`. `wip_limit` is 0, meaning no limit, to `max_cards`. `update_lane` replaces the title and the limit, and fails when the lane holds more cards than a limit above 0. `set_collapsed` and `move_lane` return false when nothing changed, and `move_lane` takes an index from 0 to the lane count minus 1. `remove_lane` with an empty fallback removes only an empty lane. It refuses the lane itself as the fallback. With another lane as the fallback, it moves every card in order to the end of that lane, fails instead if that would pass its WIP limit, and returns how many cards moved.
- **Cards**: card ids are unique across the board. `add_card` appends a card to the end of its lane and fails at the lane's WIP limit or at `max_cards`. `update_card` replaces the title, the tags and the priority. `move_card` within one lane takes an index from 0 to the lane's card count minus 1, ignores the WIP limit and returns `moved: false` for the card's own index. Into another lane the index is 0 to that lane's card count, and the lane must be under its WIP limit. `remove_card` returns false for a valid id that no card has. `can_accept` is true when a lane is under its WIP limit or already holds the named card.
- **Reading**: `lanes`, `lane`, `card`, `lane_cards` and `filter_cards` return copies, and a `Card` carries its `lane_id` and its 0-based `position`. `filter_cards` returns cards lane by lane from the left. An empty `Filter` field matches every card, `tag` needs an exact tag, `query` looks in the title and the id with A-Z matching a-z, and `include_collapsed: false` skips collapsed lanes. A valid but unknown `lane_id` gives no cards, while a malformed `lane_id` returns an error.
- **Safety**: text is UTF-8 (RFC 3629) without control characters, the line and paragraph separators U+2028 and U+2029, or the 12 bidi controls such as U+202E. Ids and tags have no white space, and a title needs a character that is not white space. Changing calls and `filter_cards` fail on malformed text. A changing call fails when the lane or card it names does not exist, except that `add_lane` and `add_card` take a new id and `remove_card` returns false. A failed call changes nothing, its error never repeats the input, and a change to one copy of a board never reaches another. `Board{}` and a value decoded from JSON fail in every changing call and in `filter_cards`, and the other reads return empty results, `none`, false or 0.
