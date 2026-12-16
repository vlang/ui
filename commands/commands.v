// Module commands is a command registry with context filtering, fuzzy search and recency
// in explicit logical time. It has no imports and no global state.
module commands

pub const max_commands = 2048 // Commands in one Registry.
pub const max_tags = 16 // Tags in when_all and in when_not, each on its own.
pub const max_keywords = 16 // Keywords of one command.
pub const max_context_tags = 256 // Tags in the active_context of one call.
pub const max_query_len = 256 // Bytes in a search query.
pub const max_text_len = 256 // Bytes in an id, title, category, shortcut, keyword or tag.

// Bonuses total at most 26 * max_query_len = 6656, so no loose match passes a word match.
const score_run = 14
const score_word_start = 12
const score_loose = 10_000
const score_word = 40_000
const score_prefix = 45_000
const score_exact = 50_000
const score_title = 20_000

// CommandSpec describes one command. It holds no callback: the caller maps id to an action.
pub struct CommandSpec {
pub:
	id       string
	title    string
	category string
	shortcut string // A display hint that search ignores.
	keywords []string
	when_all []string // Every one of these context tags must be active.
	when_not []string // None of these context tags may be active.
	disabled bool
}

// MatchSpan is a matched byte range of a title, end excluded, on code point boundaries.
pub struct MatchSpan {
pub:
	start int
	end   int
}

// SearchHit is one search result. last_used_ms is -1 for a command that was never used.
pub struct SearchHit {
pub:
	command      CommandSpec
	score        int
	title_spans  []MatchSpan
	last_used_ms i64 = -1
	use_count    i64
}

// Registry holds commands by id. Value copies are independent of each other. Construct it with
// new_registry: Registry{} fails closed, and so does one decoded from JSON, hence the skips.
pub struct Registry {
	initialized bool @[skip]
mut:
	clock_ms i64         @[skip]
	entries  []SearchHit @[skip] // Unscored and sorted by id, which find and sort_hits rely on.
}

struct Glyph {
	code       rune
	span       MatchSpan
	word_start bool
}

// new_registry creates an empty Registry.
pub fn new_registry() Registry {
	return Registry{ initialized: true }
}

// count returns the number of registered commands.
pub fn (r &Registry) count() int {
	return r.entries.len
}

// register adds a validated copy of spec. A rejected spec leaves the registry unchanged.
pub fn (mut r Registry) register(spec CommandSpec) ! {
	check_spec(spec)!
	index, found := r.find(spec.id)!
	if found {
		return error('commands: id is already registered')
	}
	if r.entries.len >= max_commands {
		return error('commands: registry is full')
	}
	r.splice(index, index, [SearchHit{ command: clone_spec(spec) }])
}

// unregister removes a command with its use history and reports whether it was registered.
pub fn (mut r Registry) unregister(id string) !bool {
	check_names('id', [id], 1, false)!
	index, found := r.find(id)!
	if found {
		r.splice(index, index + 1, [])
	}
	return found
}

// set_disabled disables or enables a registered command.
pub fn (mut r Registry) set_disabled(id string, disabled bool) ! {
	index := r.require(id)!
	entry := r.entries[index]
	r.splice(index, index + 1, [SearchHit{ ...entry, command: CommandSpec{ ...entry.command, disabled: disabled } }])
}

// get returns an independent copy of a registered command.
pub fn (r &Registry) get(id string) !CommandSpec {
	return clone_spec(r.entries[r.require(id)!].command)
}

// record_use notes that a command ran at logical time now_ms, whether or not it is
// available. One clock serves the whole registry: it starts at 0 and never moves backward.
pub fn (mut r Registry) record_use(id string, now_ms i64) ! {
	index := r.require(id)!
	if now_ms < r.clock_ms {
		return error('commands: now_ms must be non-negative and must not move backward')
	}
	entry := r.entries[index]
	r.splice(index, index + 1, [SearchHit{ ...entry, last_used_ms: now_ms, use_count: entry.use_count + 1 }])
	r.clock_ms = now_ms
}

// is_available reports whether a command is registered, enabled and allowed by the context.
pub fn (r &Registry) is_available(id string, active_context []string) !bool {
	check_names('id', [id], 1, false)!
	check_names('active context tag', active_context, max_context_tags, false)!
	index, found := r.find(id)!
	return found && is_allowed(r.entries[index].command, active_context, false)
}

// search returns the commands that the context allows and the query matches, best first, at
// most limit of them (0 for all). Disabled commands appear only with include_disabled. A
// blank query matches everything, ordered by last use, then title, then id; otherwise the
// order is score, then last use, then id. Titles and ids compare by byte.
pub fn (r &Registry) search(query string, active_context []string, include_disabled bool, limit int) ![]SearchHit {
	r.check_init()!
	needle := scan('query', query, max_query_len, true)!.map(it.code)
	check_names('active context tag', active_context, max_context_tags, false)!
	if limit < 0 {
		return error('commands: limit must not be negative')
	}
	mut hits := []SearchHit{}
	for entry in r.entries.filter(is_allowed(it.command, active_context, include_disabled)) {
		score, spans := match_command(needle, entry.command)
		if score > 0 || needle.len == 0 {
			hits << SearchHit{ ...entry, command: clone_spec(entry.command), score: score, title_spans: spans }
		}
	}
	order := sort_hits(hits)
	total := if limit == 0 { order.len } else { int_min(limit, order.len) }
	return order[..total].map(hits[it])
}

fn (r &Registry) check_init() ! {
	if !r.initialized {
		return error('commands: registry must be created with new_registry')
	}
}

// find returns the position of id, or the position where it would be inserted.
fn (r &Registry) find(id string) !(int, bool) {
	r.check_init()!
	for i in 0 .. r.entries.len {
		if r.entries[i].command.id >= id {
			return i, r.entries[i].command.id == id
		}
	}
	return r.entries.len, false
}

fn (r &Registry) require(id string) !int {
	index, found := r.find(id)!
	return if found { index } else { error('commands: id is not registered') }
}

// splice builds new storage rather than write into an array that a value copy may share.
fn (mut r Registry) splice(from int, to int, items []SearchHit) {
	mut next := r.entries[..from].clone()
	next << items
	next << r.entries[to..]
	r.entries = next
}

fn clone_spec(spec CommandSpec) CommandSpec {
	return CommandSpec{
		...spec
		keywords: spec.keywords.clone()
		when_all: spec.when_all.clone()
		when_not: spec.when_not.clone()
	}
}

fn is_allowed(spec CommandSpec, active []string, include_disabled bool) bool {
	return (include_disabled || !spec.disabled) && spec.when_all.all(it in active)
		&& !spec.when_not.any(it in active)
}

fn check_spec(spec CommandSpec) ! {
	check_names('id', [spec.id], 1, false)!
	check_names('title', [spec.title], 1, true)!
	_ = scan('category', spec.category, max_text_len, true)!
	_ = scan('shortcut', spec.shortcut, max_text_len, true)!
	check_names('keyword', spec.keywords, max_keywords, true)!
	check_names('when_all tag', spec.when_all, max_tags, false)!
	check_names('when_not tag', spec.when_not, max_tags, false)!
	if spec.when_not.any(it in spec.when_all) {
		return error('commands: a context tag is both required and excluded')
	}
}

fn check_names(label string, names []string, max_count int, allow_space bool) ! {
	if names.len > max_count {
		return error('commands: more than ${max_count} values for ${label}')
	}
	for name in names {
		if scan(label, name, max_text_len, allow_space)!.len == 0 {
			return error('commands: ${label} must not be blank')
		}
	}
}

// scan validates one line of text and splits it into code points with ASCII case folded.
// White space is dropped, so `savefile` and `save file` both run through "Save File".
// Errors name the field through label and never repeat the rejected text.
fn scan(label string, text string, max_len int, allow_space bool) ![]Glyph {
	if text.len > max_len {
		return error('commands: ${label} is longer than ${max_len} bytes')
	}
	mut glyphs := []Glyph{cap: text.len}
	mut word_start := true
	mut i := 0
	for i < text.len {
		code, width := decode_at(text, i)
		if width == 0 {
			return error('commands: ${label} must be valid UTF-8')
		}
		if code < 0x20 || (code >= 0x7f && code <= 0x9f) || code == 0x2028 || code == 0x2029 {
			return error('commands: ${label} must be one line without control characters')
		}
		// With the code points rejected above, these make up all 25 of White_Space.
		space := code == 0x20 || code == 0xa0 || code == 0x1680 || (code >= 0x2000 && code <= 0x200a)
			|| code == 0x202f || code == 0x205f || code == 0x3000
		if space && !allow_space {
			return error('commands: ${label} must not contain white space')
		}
		if !space {
			folded := if code >= `A` && code <= `Z` { code + 32 } else { code }
			glyphs << Glyph{folded, MatchSpan{i, i + width}, word_start}
		}
		word_start = space || code in [`-`, `_`, `/`, `:`, `.`]
		i += width
	}
	return glyphs
}

// decode_at returns the code point at byte i and its width, or width 0 when malformed.
fn decode_at(text string, i int) (rune, int) {
	lead := u32(text[i])
	if lead < 0x80 {
		return rune(lead), 1
	}
	width := utf8_char_len(text[i])
	if lead < 0xc0 || lead > 0xf7 || width > text.len - i {
		return 0, 0
	}
	mut code := lead & (u32(0x7f) >> width)
	for next in text[i + 1..i + width] {
		if next < 0x80 || next > 0xbf {
			return 0, 0
		}
		code = (code << 6) | u32(next & 0x3f)
	}
	lowest := [u32(0x80), 0x800, 0x10000]!
	if code < lowest[width - 2] || code > 0x10ffff || (code >= 0xd800 && code <= 0xdfff) {
		return 0, 0
	}
	return rune(code), width
}

// match_command scores the best field, and keeps title spans even when another one wins.
fn match_command(needle []rune, spec CommandSpec) (int, []MatchSpan) {
	if needle.len == 0 {
		return 0, []MatchSpan{}
	}
	title, spans := match_field(needle, spec.title, true)
	mut score := if title > 0 { title + score_title } else { 0 }
	for text in [...spec.keywords, spec.category, spec.id] {
		other, _ := match_field(needle, text, false)
		score = int_max(score, other)
	}
	return score, spans
}

fn match_field(needle []rune, text string, want_spans bool) (int, []MatchSpan) {
	hay := scan('field', text, max_text_len, true) or { return 0, []MatchSpan{} }
	codes := hay.map(it.code)
	for at in 0 .. hay.len - needle.len + 1 {
		if hay[at].word_start && codes[at..at + needle.len] == needle {
			partial := if at == 0 { score_prefix } else { score_word }
			score := if needle.len == hay.len { score_exact } else { partial }
			matched := if want_spans { hay[at..at + needle.len] } else { []Glyph{} }
			return score, join_spans(matched)
		}
	}
	return align(needle, hay, want_spans)
}

// align tries every subsequence, since first occurrences can miss runs and word starts.
// Equal scores prefer a run, then the earliest character.
fn align(needle []rune, hay []Glyph, want_spans bool) (int, []MatchSpan) {
	mut scores := []int{len: hay.len} // The best score that ends at each glyph of hay.
	mut from := []int{len: if want_spans { needle.len * hay.len } else { 0 }}
	mut best, mut end := 0, 0
	for i, code in needle {
		mut before, mut lead, mut lead_at := if i == 0 { score_loose } else { 0 }, 0, -1
		best = 0
		for j, glyph in hay {
			lead_at = if before > lead { j - 1 } else { lead_at }
			lead = int_max(lead, before)
			above := scores[j]
			scores[j] = 0
			if glyph.code == code && lead > 0 {
				run := i > 0 && before + score_run >= lead
				bonus := if glyph.word_start { score_word_start } else { 0 }
				scores[j] = bonus + if run { before + score_run } else { lead }
				if want_spans {
					from[i * hay.len + j] = if run { j - 1 } else { lead_at }
				}
				end = if scores[j] > best { j } else { end }
				best = int_max(best, scores[j])
			}
			before = above
		}
		if best == 0 {
			return 0, []MatchSpan{}
		}
	}
	mut matched := []Glyph{len: if want_spans { needle.len } else { 0 }}
	for i := matched.len - 1; i >= 0; i-- {
		matched[i] = hay[end]
		end = from[i * hay.len + end]
	}
	return best, join_spans(matched)
}

// join_spans returns the spans of matched glyphs, joining those that touch.
fn join_spans(matched []Glyph) []MatchSpan {
	mut out := []MatchSpan{}
	for glyph in matched {
		touches := out.len > 0 && out.last().end == glyph.span.start
		start := if touches { out.pop().start } else { glyph.span.start }
		out << MatchSpan{start, glyph.span.end}
	}
	return out
}

// sort_hits returns positions in hits, best first. Equal hits keep their order, by id.
fn sort_hits(hits []SearchHit) []int {
	mut order := []int{cap: hits.len}
	for i, hit in hits {
		mut lo, mut hi := 0, order.len
		for lo < hi {
			mid := (lo + hi) / 2
			lo, hi = if precedes(hit, hits[order[mid]]) { lo, mid } else { mid + 1, hi }
		}
		order.insert(lo, i)
	}
	return order
}

// precedes orders by title only at score 0, which means that the query was blank.
fn precedes(a SearchHit, b SearchHit) bool {
	if a.score != b.score {
		return a.score > b.score
	}
	if a.last_used_ms != b.last_used_ms {
		return a.last_used_ms > b.last_used_ms
	}
	return a.score == 0 && a.command.title < b.command.title
}
