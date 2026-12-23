// Module cursors keeps several carets and selections over one document in order, adds the
// next or every occurrence of the selected text, and edits at all of them at once. Offsets
// are bytes into UTF-8 text. It draws nothing and has no imports and no global state.
module cursors

pub const max_cursors = 1024 // Selections in one Set, counted before merging.

// Selection runs from anchor, where it began, to head, where the caret is. It is a plain
// caret when the two are equal.
pub struct Selection {
pub:
	anchor int
	head   int
}

// start returns the lower offset.
pub fn (s Selection) start() int {
	return if s.anchor < s.head { s.anchor } else { s.head }
}

// end returns the higher offset, which is just past the selected text.
pub fn (s Selection) end() int {
	return if s.anchor < s.head { s.head } else { s.anchor }
}

// is_empty reports whether the selection is a plain caret.
pub fn (s Selection) is_empty() bool {
	return s.anchor == s.head
}

// is_backward reports whether the caret is before the anchor. A plain caret has no direction
// and is never backward.
pub fn (s Selection) is_backward() bool {
	return s.head < s.anchor
}

// Edit replaces the bytes from start up to end with text.
pub struct Edit {
pub:
	start int
	end   int
	text  string
}

// ApplyResult is the document after an edit and the carets in it.
pub struct ApplyResult {
pub:
	text string
	set  Set
}

// Set holds one or more selections in document order, one of them primary. Value copies are
// independent of each other. Construct with new_set or single: Set{} fails closed, and so
// does one decoded from JSON, which skips every field.
pub struct Set {
	initialized bool        @[skip]
	items       []Selection @[skip] // Never written in place, since copies share it.
	primary_idx int         @[skip]
	size        int         @[skip] // Document length in bytes.
}

// new_set creates a Set for a document of doc_len bytes. primary is an index into selections,
// which may be in any order. Selections that overlap are merged, and so is a caret with the
// selection or caret it touches. Selections that only touch each other stay separate. A merged
// selection points the way the primary one did if that is part of it and not a plain caret,
// and otherwise the way its first non-empty part did.
pub fn new_set(doc_len int, selections []Selection, primary int) !Set {
	if doc_len < 0 {
		return error('cursors: doc_len must not be negative')
	}
	if selections.len < 1 || selections.len > max_cursors {
		return error('cursors: from 1 to ${max_cursors} selections are allowed')
	}
	if primary < 0 || primary >= selections.len {
		return error('cursors: primary must be an index into selections')
	}
	for sel in selections {
		check_selection(sel, doc_len)!
	}
	return normalized(doc_len, selections, primary)
}

// single creates a Set with one selection.
pub fn single(doc_len int, sel Selection) !Set {
	return new_set(doc_len, [sel], 0)
}

// len returns the number of selections, which is 0 only for Set{}.
pub fn (s &Set) len() int {
	return s.items.len
}

// all returns a new array of the selections in document order.
pub fn (s &Set) all() []Selection {
	return s.items.clone()
}

// primary returns the primary selection.
pub fn (s &Set) primary() !Selection {
	s.check_initialized()!
	return s.items[s.primary_idx]
}

// primary_index returns where the primary selection is in all().
pub fn (s &Set) primary_index() int {
	return s.primary_idx
}

// doc_len returns the document length in bytes that the offsets refer to.
pub fn (s &Set) doc_len() int {
	return s.size
}

// add adds a selection and makes it, or what it merges into, the primary one. A full set
// refuses it even if it would merge.
pub fn (mut s Set) add(sel Selection) ! {
	s.check_initialized()!
	check_selection(sel, s.size)!
	if s.items.len >= max_cursors {
		return error('cursors: at most ${max_cursors} selections are allowed')
	}
	mut next := s.items.clone()
	next << sel
	s = normalized(s.size, next, next.len - 1)
}

// collapse_to_primary drops every selection but the primary one.
pub fn (mut s Set) collapse_to_primary() ! {
	kept := s.primary()!
	s = normalized(s.size, [kept], 0)
}

// collapse_to_heads turns every selection into a caret at its head. Carets that meet merge.
pub fn (mut s Set) collapse_to_heads() ! {
	s.check_initialized()!
	s = normalized(s.size, s.items.map(caret(it.head)), s.primary_idx)
}

// add_next_occurrence looks for the text of the primary selection after it, then from the
// start of the document, and adds the first match that overlaps no selected text as the new
// primary selection, in the same direction. It returns false and changes nothing when there
// is none. Only ASCII letters match in either case when case_sensitive is false.
pub fn (mut s Set) add_next_occurrence(text string, case_sensitive bool) !bool {
	source, needle := s.search_terms(text, case_sensitive)!
	from := s.items[s.primary_idx]
	mut start := s.free_match(source, needle, from.end(), source.len)
	if start < 0 {
		start = s.free_match(source, needle, 0, from.start())
	}
	if start < 0 { return false }
	s.add(directed(start, start + needle.len, from.is_backward()))!
	return true
}

// select_all_occurrences replaces the set with the primary selection and every other match of
// its text, all in its direction, and returns how many there are. Matches do not overlap: they
// are taken from left to right, except that the primary selection always stays. More than
// max_cursors is an error. Case works as in add_next_occurrence.
pub fn (mut s Set) select_all_occurrences(text string, case_sensitive bool) !int {
	source, needle := s.search_terms(text, case_sensitive)!
	from := s.items[s.primary_idx]
	mut found := []Selection{}
	mut primary := 0
	mut at := 0
	for {
		mut start := source.index_after(needle, at) or { break }
		// The primary selection is a match too, so the search cannot get past it unseen.
		if start < from.end() && start + needle.len > from.start() {
			start = from.start()
			primary = found.len
		}
		if found.len >= max_cursors {
			return error('cursors: more than ${max_cursors} occurrences')
		}
		at = start + needle.len
		found << directed(start, at, from.is_backward())
	}
	s = normalized(s.size, found, primary)
	return s.items.len
}

// replace_all replaces the text of selection i with replacements[i], or of every selection
// with the only replacement given, and leaves a caret after each. Carets that meet merge, as
// after deleting two selections that touch. The set itself does not change.
pub fn (s &Set) replace_all(text string, replacements []string) !ApplyResult {
	s.check_text(text)!
	if replacements.len != 1 && replacements.len != s.items.len {
		return error('cursors: pass one replacement, or one for each selection')
	}
	mut length := s.size
	for item in s.items {
		check_boundaries(text, item)!
		length -= item.end() - item.start()
	}
	for i in 0 .. s.items.len { length = grown(length, replacements[i % replacements.len].len)! }
	grown(length, 1)! // join also stores a final zero byte
	if !replacements.all(is_utf8(it)) {
		return error('cursors: replacements must be valid UTF-8')
	}
	mut parts := []string{cap: 2 * s.items.len + 1}
	mut carets := []Selection{cap: s.items.len}
	mut copied := 0 // Bytes of text dealt with so far.
	mut written := 0
	for i, item in s.items {
		insert := if replacements.len == 1 { replacements[0] } else { replacements[i] }
		parts << text[copied..item.start()]
		parts << insert
		written += item.start() - copied + insert.len
		carets << caret(written)
		copied = item.end()
	}
	parts << text[copied..]
	return ApplyResult{
		text: parts.join('')
		set:  normalized(length, carets, s.primary_idx)
	}
}

// map_external_edit moves the selections along with an edit made elsewhere, of which it needs
// the range and the length of the text. A caret where text is inserted stays before it. Text
// inserted at the edge of a selection does not extend it, and an edge inside replaced text
// moves out of it. A selection replaced as a whole, or a caret inside replaced text, becomes a
// caret after the new text.
pub fn (mut s Set) map_external_edit(edit Edit) ! {
	s.check_initialized()!
	if edit.start < 0 || edit.end < edit.start || edit.end > s.size {
		return error('cursors: edit must be a range inside the document')
	}
	length := grown(s.size - (edit.end - edit.start), edit.text.len)!
	s = normalized(length, s.items.map(carried(it, edit)), s.primary_idx)
}

fn (s &Set) check_initialized() ! {
	if !s.initialized {
		return error('cursors: construct the set with new_set or single')
	}
}

fn (s &Set) check_text(text string) ! {
	s.check_initialized()!
	if text.len != s.size { return error('cursors: text must be doc_len bytes long') }
	if !is_utf8(text) { return error('cursors: text must be valid UTF-8') }
}

// search_terms returns the text to search and what to search it for. Lowering ASCII letters
// keeps every offset.
fn (s &Set) search_terms(text string, case_sensitive bool) !(string, string) {
	s.check_text(text)!
	sel := s.items[s.primary_idx]
	if sel.is_empty() { return error('cursors: the primary selection is empty') }
	for item in s.items { check_boundaries(text, item)! }
	source := if case_sensitive { text } else { text.to_lower_ascii() }
	return source, source[sel.start()..sel.end()]
}

// free_match returns the start of the first match inside from..limit that overlaps no
// selected text, or -1. A caret does not count as selected text.
fn (s &Set) free_match(source string, needle string, from int, limit int) int {
	mut at := from
	for limit - at >= needle.len {
		start := source.index_after(needle, at) or { return -1 }
		end := start + needle.len
		if end > limit { return -1 }
		at = start
		for item in s.items {
			if !item.is_empty() && item.start() < end && start < item.end() { at = item.end() }
		}
		if at == start { return start }
	}
	return -1
}

// normalized sorts and merges valid selections by the rules given at new_set.
fn normalized(size int, selections []Selection, primary int) Set {
	// Inserting in place is stable, and quick for input that is already nearly in order.
	mut order := []int{cap: selections.len}
	for i, sel in selections {
		mut at := order.len
		for at > 0 && precedes(sel, selections[order[at - 1]]) { at-- }
		order.insert(at, i)
	}
	mut items := []Selection{cap: selections.len}
	mut primary_idx := 0
	for i in order {
		next := selections[i]
		if items.len > 0 && joins(items[items.len - 1], next) {
			last := items[items.len - 1]
			leads := last.is_empty() || (i == primary && !next.is_empty())
			backward := if leads { next.is_backward() } else { last.is_backward() }
			end := if next.end() > last.end() { next.end() } else { last.end() }
			items[items.len - 1] = directed(last.start(), end, backward)
		} else {
			items << next
		}
		if i == primary { primary_idx = items.len - 1 }
	}
	return Set{
		initialized: true
		items:       items
		primary_idx: primary_idx
		size:        size
	}
}

fn precedes(a Selection, b Selection) bool {
	return a.start() < b.start() || (a.start() == b.start() && a.end() < b.end())
}

// joins reports whether next, which does not precede last, merges into it.
fn joins(last Selection, next Selection) bool {
	return next.start() < last.end()
		|| (next.start() == last.end() && (last.is_empty() || next.is_empty()))
}

// carried expects a range and a new length that map_external_edit has checked.
fn carried(sel Selection, edit Edit) Selection {
	shift := edit.start + edit.text.len - edit.end
	start, end := sel.start(), sel.end()
	if end <= edit.start { return sel }
	if start >= edit.end { return Selection{sel.anchor + shift, sel.head + shift} }
	if start >= edit.start && end <= edit.end { return caret(edit.end + shift) }
	new_start := if start <= edit.start { start } else { edit.end + shift }
	new_end := if end < edit.end { edit.start } else { end + shift }
	return directed(new_start, new_end, sel.is_backward())
}

fn caret(offset int) Selection {
	return Selection{offset, offset}
}

fn directed(start int, end int, backward bool) Selection {
	return if backward { Selection{end, start} } else { Selection{start, end} }
}

fn grown(length int, extra int) !int {
	if extra > max_int - length {
		return error('cursors: the document would be too long')
	}
	return length + extra
}

fn check_selection(sel Selection, doc_len int) ! {
	if sel.start() < 0 || sel.end() > doc_len {
		return error('cursors: selection must be inside the document')
	}
}

// check_boundaries expects valid UTF-8, where only continuation bytes are inside a character.
fn check_boundaries(text string, sel Selection) ! {
	for offset in [sel.start(), sel.end()] {
		if offset < text.len && (text[offset] & 0xc0) == 0x80 {
			return error('cursors: selection must not split a UTF-8 character')
		}
	}
}

// is_utf8 accepts exactly RFC 3629. The range of the second byte is what rules out overlong
// forms, surrogates and code points above U+10FFFF.
fn is_utf8(text string) bool {
	mut i := 0
	for i < text.len {
		lead := text[i]
		width := utf8_char_len(lead)
		if width > text.len - i { return false }
		i += width
		if lead < 0x80 { continue }
		if lead < 0xc2 || lead > 0xf4 { return false }
		second := text[i - width + 1]
		if (second & 0xc0) != 0x80 || (lead == 0xe0 && second < 0xa0)
			|| (lead == 0xed && second > 0x9f) || (lead == 0xf0 && second < 0x90)
			|| (lead == 0xf4 && second > 0x8f) {
			return false
		}
		for k in i - width + 2 .. i {
			if (text[k] & 0xc0) != 0x80 { return false }
		}
	}
	return true
}
