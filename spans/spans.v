// Module spans keeps inline marks such as bold, a color, a link or a comment on ranges of a text
// and moves them along when the text is edited. Offsets are bytes. A key has at most one value
// at any byte, while different keys overlap freely. It never sees the text, draws nothing and
// has no imports and no global state.
module spans

pub const max_spans = 4096 // Stored spans in one SpanSet.
pub const max_key_len = 128 // Bytes in a mark key.
pub const max_value_len = 512 // Bytes in a mark value.

// Bias says whether text inserted exactly at an edge of a span becomes part of it.
pub enum Bias {
	exclusive    // At neither edge, as for a link or a comment.
	expand_left  // Only at the start.
	expand_right // Only at the end, as when typing after a bold word.
	expand_both
}

// Mark is what a span says about its text: bold, or color with the value red.
pub struct Mark {
pub:
	key   string
	value string // Empty for a mark that is only on or off.
	bias  Bias = .expand_right
}

// Span puts a mark on the bytes from start up to end. It is never empty.
pub struct Span {
pub:
	start int
	end   int
	mark  Mark
}

// Run is a stretch of text with the same marks throughout, sorted by key.
pub struct Run {
pub:
	start int
	end   int
	marks []Mark
}

// Edge is where the span at index item of SpanSet.items starts or ends.
struct Edge {
	at    int
	item  int
	opens bool
}

// SpanSet holds the spans of one document. Value copies are independent of each other.
// Construct it with new_set: SpanSet{} fails closed, and so does one decoded from JSON, which
// skips every field.
pub struct SpanSet {
	initialized bool @[skip]
mut:
	size int @[skip] // Document length in bytes.
	// Sorted by key and start, and replaced as a whole, since value copies share the array.
	// Spans with one key never overlap, so no two have the same key and start.
	items []Span @[skip]
}

// new_set creates a SpanSet without spans for a document of doc_len bytes.
pub fn new_set(doc_len int) !SpanSet {
	if doc_len < 0 {
		return error('spans: doc_len must not be negative')
	}
	return SpanSet{ initialized: true, size: doc_len }
}

// doc_len returns the document length in bytes that the offsets refer to.
pub fn (s &SpanSet) doc_len() int {
	return s.size
}

// len returns the number of stored spans.
pub fn (s &SpanSet) len() int {
	return s.items.len
}

// all returns a new array of the spans, sorted by the bytes of the key and then by start.
pub fn (s &SpanSet) all() []Span {
	return s.items.clone()
}

// apply puts mark on start..end in place of any other value or bias its key has there. Parts of
// older spans outside the range stay. Spans with equal marks that touch become one.
pub fn (mut s SpanSet) apply(start int, end int, mark Mark) ! {
	s.check_range(start, end)!
	check_mark(mark)!
	mut next := s.without(start, end, mark.key)
	mut at := 0
	for at < next.len && (next[at].mark.key < mark.key
		|| (next[at].mark.key == mark.key && next[at].start < start)) {
		at++
	}
	added := Span{start, end, mark}
	next.insert(at, added)
	next = joined(next)
	check_count(next)!
	s.items = next
}

// remove takes the mark with key off start..end, whatever its value. A span that reaches past
// both ends is split in two.
pub fn (mut s SpanSet) remove(start int, end int, key string) ! {
	s.check_range(start, end)!
	check_key(key)!
	next := s.without(start, end, key)
	check_count(next)!
	s.items = next
}

// toggle removes mark.key from start..end and returns false if all of the range already has the
// key with this value, whatever the bias. Otherwise it applies mark and returns true.
pub fn (mut s SpanSet) toggle(start int, end int, mark Mark) !bool {
	s.check_range(start, end)!
	check_mark(mark)!
	mut covered := start
	for span in s.items {
		if span.mark.key == mark.key && span.mark.value == mark.value && span.start <= covered
			&& span.end > covered {
			covered = span.end
		}
	}
	if covered >= end {
		s.remove(start, end, mark.key)!
		return false
	}
	s.apply(start, end, mark)!
	return true
}

// marks_at returns the marks of the byte at offset, sorted by key. At the end of the document
// there is no byte and so no mark.
pub fn (s &SpanSet) marks_at(offset int) ![]Mark {
	s.check_initialized()!
	if offset < 0 || offset > s.size {
		return error('spans: offset must be inside the document')
	}
	return s.active(offset)
}

// runs splits the whole document where any mark starts or ends. The runs are in order and leave
// no gaps. Stretches without marks are runs too, and an empty document has none.
pub fn (s &SpanSet) runs() ![]Run {
	s.check_initialized()!
	mut edges := []Edge{cap: s.items.len * 2}
	for i, span in s.items {
		edges << Edge{span.start, i, true}
		edges << Edge{span.end, i, false}
	}
	edges.sort(a.at < b.at)
	mut out := []Run{}
	mut open := []int{} // Ascending items indexes, and so sorted by key.
	mut next := 0
	mut start := 0
	for start < s.size {
		for next < edges.len && edges[next].at == start {
			edge := edges[next]
			at := lower_bound(open, edge.item)
			if edge.opens {
				open.insert(at, edge.item)
			} else {
				open.delete(at)
			}
			next++
		}
		end := if next < edges.len { edges[next].at } else { s.size }
		out << Run{
			start: start
			end:   end
			marks: open.map(s.items[it].mark)
		}
		start = end
	}
	return out
}

// map_edit moves the spans along when the bytes from start up to end are replaced with new_len
// others. Inserted text (start == end) joins the spans around it, and the ones it touches as
// their bias says. If two spans with one key both claim it, the earlier one gets it. Text that
// replaces something joins only spans that reach past it on both sides. Spans left empty are
// dropped, and spans with equal marks that now touch become one.
pub fn (mut s SpanSet) map_edit(start int, end int, new_len int) ! {
	s.check_initialized()!
	if start < 0 || end < start || end > s.size {
		return error('spans: edit must be a range inside the document')
	}
	if new_len < 0 {
		return error('spans: new_len must not be negative')
	}
	size := grown(s.size - (end - start), new_len)!
	mut moved := []Span{cap: s.items.len}
	for span in s.items {
		next := if start == end {
			after_insert(span, start, new_len)
		} else {
			after_replace(span, start, end, new_len)
		}
		moved << next
	}
	s.items = joined(moved)
	s.size = size
}

fn (s &SpanSet) check_initialized() ! {
	if !s.initialized {
		return error('spans: construct the set with new_set')
	}
}

fn (s &SpanSet) check_range(start int, end int) ! {
	s.check_initialized()!
	if start < 0 || end <= start || end > s.size {
		return error('spans: range must be inside the document and not empty')
	}
}

fn (s &SpanSet) active(offset int) []Mark {
	mut marks := []Mark{}
	for span in s.items {
		if span.start <= offset && offset < span.end {
			marks << span.mark
		}
	}
	return marks
}

// lower_bound returns the index of the first value in sorted that is not below wanted.
fn lower_bound(sorted []int, wanted int) int {
	mut low := 0
	mut high := sorted.len
	for low < high {
		mid := (low + high) / 2
		if sorted[mid] < wanted {
			low = mid + 1
		} else {
			high = mid
		}
	}
	return low
}

// without returns a new array of the spans with key cut out of start..end.
fn (s &SpanSet) without(start int, end int, key string) []Span {
	mut kept := []Span{cap: s.items.len + 2}
	for span in s.items {
		if span.mark.key != key || span.end <= start || span.start >= end {
			kept << span
			continue
		}
		if span.start < start {
			kept << Span{span.start, start, span.mark}
		}
		if span.end > end {
			kept << Span{end, span.end, span.mark}
		}
	}
	return kept
}

// joined returns a new array in the form SpanSet.items has, from spans already in that order.
fn joined(sorted []Span) []Span {
	mut out := []Span{cap: sorted.len}
	for span in sorted {
		if span.start >= span.end {
			continue
		}
		if out.len == 0 || out.last().mark.key != span.mark.key {
			out << span
			continue
		}
		last := out.last()
		// Two spans with one key overlap only where both grew over the same insertion.
		start := if span.start < last.end { last.end } else { span.start }
		if start == last.end && span.mark == last.mark {
			out[out.len - 1] = Span{last.start, span.end, last.mark}
		} else {
			out << Span{start, span.end, span.mark}
		}
	}
	return out
}

fn after_insert(span Span, at int, new_len int) Span {
	grows_left := span.mark.bias in [.expand_left, .expand_both]
	grows_right := span.mark.bias in [.expand_right, .expand_both]
	start_moves := span.start > at || (span.start == at && !grows_left)
	end_moves := span.end > at || (span.end == at && grows_right)
	start := if start_moves { span.start + new_len } else { span.start }
	end := if end_moves { span.end + new_len } else { span.end }
	return Span{start, end, span.mark}
}

// after_replace returns an empty or reversed span when nothing of it is left.
fn after_replace(span Span, start int, end int, new_len int) Span {
	shift := new_len - (end - start)
	if span.end <= start {
		return span
	}
	if span.start >= end {
		return Span{span.start + shift, span.end + shift, span.mark}
	}
	new_start := if span.start < start { span.start } else { start + new_len }
	new_end := if span.end > end { span.end + shift } else { start }
	return Span{new_start, new_end, span.mark}
}

fn grown(length int, extra int) !int {
	if extra > max_int - length {
		return error('spans: the document would be too long')
	}
	return length + extra
}

fn check_count(items []Span) ! {
	if items.len > max_spans {
		return error('spans: at most ${max_spans} spans can be stored')
	}
}

fn check_mark(mark Mark) ! {
	check_key(mark.key)!
	check_text('value', mark.value, max_value_len)!
}

fn check_key(key string) ! {
	if key == '' {
		return error('spans: key must not be empty')
	}
	has_space := check_text('key', key, max_key_len)!
	if has_space {
		return error('spans: key must not contain white space')
	}
}

// check_text accepts one line of UTF-8 (RFC 3629) without control characters and reports
// whether it has white space. Errors never repeat the rejected text.
fn check_text(label string, text string, limit int) !bool {
	if text.len > limit {
		return error('spans: ${label} must not be longer than ${limit} bytes')
	}
	mut has_space := false
	mut i := 0
	for i < text.len {
		code, width := decode_at(text, i)
		if width == 0 {
			return error('spans: ${label} must be valid UTF-8')
		}
		if code < 0x20 || (code >= 0x7f && code <= 0x9f) {
			return error('spans: ${label} must not contain control characters')
		}
		if code == 0x2028 || code == 0x2029 {
			return error('spans: ${label} must not contain line or paragraph separators')
		}
		// With the six controls and two separators rejected above, these are all 25 of White_Space.
		if code == 0x20 || code == 0xa0 || code == 0x1680 || (code >= 0x2000 && code <= 0x200a)
			|| code == 0x202f || code == 0x205f || code == 0x3000 {
			has_space = true
		}
		i += width
	}
	return has_space
}

// decode_at returns the code point at byte i and its width, or width 0 when malformed.
fn decode_at(text string, i int) (u32, int) {
	lead := u32(text[i])
	if lead < 0x80 {
		return lead, 1
	}
	width := utf8_char_len(text[i])
	if lead < 0xc2 || lead > 0xf4 || width > text.len - i {
		return 0, 0
	}
	mut code := lead & (u32(0x7f) >> u32(width))
	for k in i + 1 .. i + width {
		if (text[k] & 0xc0) != 0x80 {
			return 0, 0
		}
		code = (code << 6) | u32(text[k] & 0x3f)
	}
	if (width == 3 && code < 0x800) || (width == 4 && code < 0x10000) || code > 0x10ffff
		|| (code >= 0xd800 && code <= 0xdfff) {
		return 0, 0
	}
	return code, width
}
