// Module filterquery parses the text of a search bar, such as
// from:alex "dark mode" -draft priority:1..3 OR status:open, into terms that an application can
// match against its own data, and writes them back as text. Every term has its place in the text
// in bytes, for drawing chips or colors. It searches nothing and has no imports and no global
// state.
module filterquery

pub const max_query_len = 4096 // Bytes in a query.
pub const max_terms = 64 // Terms in a query, in all its branches together.
pub const max_branches = 16 // Branches in a query.
pub const max_field_len = 64 // Bytes in a field name.
pub const max_value_len = 256 // Bytes in a value or range bound, after its escapes are read.

// TermKind says which fields of a Term count.
pub enum TermKind {
	text   // draft
	phrase // "dark mode"
	field  // status:open or title:"dark mode"
	range  // priority:1..3, priority:1.. or priority:..3
}

// Term is one condition. A text, phrase or field term has a value, which is never empty, and a
// range has a bound on at least one side. field is the name before the colon, as typed, and empty
// for text and phrase. quoted tells title:"a" from title:a. Values and bounds are text: whether 10
// comes after 9, and whether a range includes its bounds, is up to the application.
//
// The term is input[start..end], with its - and its quotes.
pub struct Term {
pub:
	kind            TermKind
	negated         bool
	quoted          bool
	field           string
	value           string
	range_start     string
	range_end       string
	has_range_start bool
	has_range_end   bool
	start           int
	end             int
}

// Branch holds when all its terms do. One from parse has at least one term.
pub struct Branch {
pub:
	terms []Term
}

// Query holds when one of its branches does. One without branches asks for nothing, so an
// application would normally show everything.
pub struct Query {
pub:
	branches   []Branch
	term_count int
}

// parse reads a query. White space separates terms, and the word OR in capitals separates
// branches. An empty or blank input is a query without branches. Errors name the offset of the
// problem and never repeat the input.
pub fn parse(input string) !Query {
	check_input(input)!
	mut branches := []Branch{}
	mut terms := []Term{}
	mut term_count := 0
	mut last_or := 0
	mut pos := run_end(input, 0, true)
	for pos < input.len {
		if input[pos..run_end(input, pos, false)] == 'OR' {
			if terms.len == 0 {
				return error(fault('OR needs a term before it', pos))
			}
			if branches.len == max_branches - 1 {
				return error(fault('more than ${max_branches} branches', pos))
			}
			branches << Branch{ terms: terms }
			terms = []Term{}
			last_or = pos
			pos = run_end(input, pos + 2, true)
			continue
		}
		if term_count == max_terms {
			return error(fault('more than ${max_terms} terms', pos))
		}
		term := parse_term(input, pos)!
		terms << term
		term_count++
		pos = run_end(input, term.end, true)
	}
	if terms.len > 0 {
		branches << Branch{ terms: terms }
	} else if branches.len > 0 {
		return error(fault('OR needs a term after it', last_or))
	}
	return Query{
		branches:   branches
		term_count: term_count
	}
}

// is_empty reports whether the query has no branches, as after parsing a blank input.
pub fn (q &Query) is_empty() bool {
	return q.branches.len == 0
}

// format writes the query as text, with one space between terms. For a query from parse, parsing
// the result gives the same terms again, apart from their offsets.
//
// A query may also be put together by hand, for example to leave out a term. format then quotes
// the values that need it, which makes a text term a phrase. For a term that cannot be written,
// such as a range with a space in a bound, it writes "", which parse refuses.
pub fn (q &Query) format() string {
	mut branches := []string{cap: q.branches.len}
	for branch in q.branches {
		mut terms := []string{cap: branch.terms.len}
		for term in branch.terms {
			terms << format_term(term)
		}
		branches << terms.join(' ')
	}
	return branches.join(' OR ')
}

fn format_term(term Term) string {
	sign := if term.negated { '-' } else { '' }
	name := if term.field == '' { '' } else { term.field + ':' }
	if !term.quoted {
		bounds := term.range_start + '..' + term.range_end
		body := if term.kind == .range { bounds } else { term.value }
		plain := sign + name + body
		if reads_as(plain, term) {
			return plain
		}
	}
	escaped := term.value.replace('\\', '\\\\').replace('"', '\\"')
	quoted := sign + name + '"' + escaped + '"'
	return if reads_as(quoted, term) { quoted } else { '""' }
}

// reads_as asks the parser itself whether text means term, so that format cannot have its own idea
// of what needs quotes. Without it, a bound such as 1 OR x would change the rest of the query.
fn reads_as(text string, term Term) bool {
	query := parse(text) or { return false }
	if query.term_count != 1 {
		return false
	}
	got := query.branches[0].terms[0]
	same_kind := got.kind == term.kind || (got.kind == .phrase && term.kind == .text)
	want := Term{
		...term
		kind:   got.kind
		quoted: got.quoted
		start:  got.start
		end:    got.end
	}
	return same_kind && got == want
}

// parse_term reads the term at start, which is neither white space nor OR.
fn parse_term(input string, start int) !Term {
	negated := input[start] == `-`
	body := if negated { start + 1 } else { start }
	if run_end(input, body, false) == body {
		return error(fault('- needs a term right after it', start))
	}
	name_len := field_len(input, body)
	if name_len > max_field_len {
		return error(fault('field name longer than ${max_field_len} bytes', body))
	}
	field := input[body..body + name_len]
	value_start := if name_len > 0 { body + name_len + 1 } else { body }
	if value_start < input.len && input[value_start] == `"` {
		unescaped, after := read_quoted(input, value_start)!
		return Term{
			kind:    if name_len > 0 { TermKind.field } else { TermKind.phrase }
			negated: negated
			quoted:  true
			field:   field
			value:   unescaped
			start:   start
			end:     after
		}
	}
	end := run_end(input, value_start, false)
	value := input[value_start..end]
	if value == '' {
		return error(fault('no value right after the colon', body))
	}
	quote := value.index_u8(`"`)
	if quote >= 0 {
		return error(fault('quote inside an unquoted term', value_start + quote))
	}
	if name_len > 0 {
		if split := value.index('..') {
			lower := value[..split]
			upper := value[split + 2..]
			// Three dots count as two pairs, so 1...5 is refused instead of read as 1 to .5.
			if value == '..' || upper.starts_with('.') || upper.contains('..') {
				return error(fault('range needs one .. and a bound', value_start))
			}
			check_value_len(lower.len, value_start)!
			check_value_len(upper.len, value_start + split + 2)!
			return Term{
				kind:            .range
				negated:         negated
				field:           field
				range_start:     lower
				range_end:       upper
				has_range_start: lower != ''
				has_range_end:   upper != ''
				start:           start
				end:             end
			}
		}
	}
	check_value_len(value.len, value_start)!
	return Term{
		kind:    if name_len > 0 { TermKind.field } else { TermKind.text }
		negated: negated
		field:   field
		value:   value
		start:   start
		end:     end
	}
}

// field_len returns the length of the field name at from, or 0 when no colon follows a valid name.
// 12:30 and :x are plain text that way, while https://x is the field https.
fn field_len(input string, from int) int {
	mut end := from
	for end < input.len && is_field_byte(input[end], end == from) {
		end++
	}
	return if end < input.len && input[end] == `:` { end - from } else { 0 }
}

fn is_field_byte(c u8, first bool) bool {
	return c.is_letter() || (!first && (c.is_digit() || c == `_` || c == `.` || c == `-`))
}

// read_quoted returns the text between the quote at open and the next one without a backslash
// before it, and the offset after that quote.
fn read_quoted(input string, open int) !(string, int) {
	mut value := []u8{}
	mut i := open + 1
	for i < input.len && input[i] != `"` {
		if input[i] == `\\` {
			i++
			if i == input.len {
				break
			}
			if input[i] != `"` && input[i] != `\\` {
				return error(fault('unknown escape in quotes', i - 1))
			}
		}
		value << input[i]
		i++
	}
	if i == input.len {
		return error(fault('missing closing quote for the quote', open))
	}
	if value.len == 0 {
		return error(fault('nothing between the quotes', open))
	}
	check_value_len(value.len, open)!
	end := i + 1
	if run_end(input, end, false) != end {
		return error(fault('no space after the closing quote', end))
	}
	return value.bytestr(), end
}

fn check_value_len(len int, offset int) ! {
	if len > max_value_len {
		return error(fault('value longer than ${max_value_len} bytes', offset))
	}
}

fn fault(problem string, offset int) string {
	return 'filterquery: ${problem} at byte ${offset}'
}

// check_input runs first, so that the rest can rely on valid UTF-8 in one line.
fn check_input(input string) ! {
	if input.len > max_query_len {
		return error('filterquery: query longer than ${max_query_len} bytes')
	}
	mut i := 0
	for i < input.len {
		code, width := decode_at(input, i)
		if width == 0 {
			return error(fault('invalid UTF-8', i))
		}
		control := (code < 0x20 && code != 0x09) || (code >= 0x7f && code <= 0x9f)
		if control || code == 0x2028 || code == 0x2029 {
			return error(fault('line break or control character', i))
		}
		i += width
	}
}

// run_end returns where the run of white space (spaces) or of other characters that starts at from
// ends. It is from itself if there is no such run.
fn run_end(input string, from int, spaces bool) int {
	mut i := from
	for i < input.len {
		code, width := decode_at(input, i)
		if is_space(code) != spaces {
			break
		}
		i += width
	}
	return i
}

// is_space covers 18 of the 25 code points with the Unicode property White_Space. The other seven
// break a line, and check_input refuses them.
fn is_space(code u32) bool {
	return code == 0x09 || code == 0x20 || code == 0xa0 || code == 0x1680
		|| (code >= 0x2000 && code <= 0x200a) || code == 0x202f || code == 0x205f || code == 0x3000
}

// decode_at returns the code point at byte i and its width, or width 0 when it is not valid UTF-8
// (RFC 3629).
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
