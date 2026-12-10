// Module mentions finds inline triggers such as @name, #tag and /command in a text: the one being
// typed at the caret, so that an application can offer choices and put one in, or all of them in
// a finished message. Offsets are bytes. It draws nothing and has no imports and no global state.
module mentions

pub const max_rules = 16 // Trigger rules in one Matcher.
pub const max_query_len = 128 // Upper bound for TriggerRule.max_query_len, in bytes.
pub const max_text_len = 16384 // Bytes in a text, also after a replacement.
pub const max_tokens = 512 // Tokens in one result of extract_all.
pub const max_replacement_len = 256 // Bytes in a replacement.

// TriggerRule says which character starts a trigger, and where.
pub struct TriggerRule {
pub:
	sigil              u8   // ASCII punctuation such as `@`, `#`, `/` or `:`.
	start_of_line_only bool // Only at the start of the text or right after `\n`.
	allow_spaces       bool // The query may contain U+0020. extract_all ignores this.
	max_query_len      int = 64 // In bytes, without the sigil.
}

// ActiveTrigger is the trigger being typed. If active, replace_start is the offset of the sigil,
// replace_end is the caret and query is the text between them without the sigil, which is empty
// right after the sigil was typed. Otherwise every field is zero.
pub struct ActiveTrigger {
pub:
	active        bool
	sigil         u8
	query         string
	replace_start int
	replace_end   int
}

// AcceptResult is the text and caret after accept. Both are unchanged if applied is false.
pub struct AcceptResult {
pub:
	applied bool
	text    string
	caret   int
}

// Token is a trigger in a finished text. Its query is text[start + 1..end] and never empty.
pub struct Token {
pub:
	sigil u8
	query string
	start int // Offset of the sigil.
	end   int
}

// Matcher holds a checked set of rules and never changes. Construct it with new_matcher:
// Matcher{} fails closed, and so does one decoded from JSON, which skips every field.
pub struct Matcher {
	initialized bool          @[skip]
	rules       []TriggerRule @[skip]
}

// new_matcher checks the rules and keeps its own copy of them.
pub fn new_matcher(rules []TriggerRule) !Matcher {
	if rules.len == 0 || rules.len > max_rules {
		return error('mentions: 1 to ${max_rules} rules are required')
	}
	for i, rule in rules {
		if rule.sigil < 0x21 || rule.sigil > 0x7e || rule.sigil.is_alnum() {
			return error('mentions: sigil must be ASCII punctuation')
		}
		if rule.max_query_len < 1 || rule.max_query_len > max_query_len {
			return error('mentions: max_query_len must be from 1 to ${max_query_len}')
		}
		for other in rules[..i] {
			if other.sigil == rule.sigil {
				return error('mentions: each rule needs its own sigil')
			}
		}
	}
	return Matcher{
		initialized: true
		rules:       rules.clone()
	}
}

// rule_count returns the number of rules, which is 0 for Matcher{}.
pub fn (m &Matcher) rule_count() int {
	return m.rules.len
}

// detect returns the trigger that the caret is in: the nearest one to the left whose query, up to
// the caret, its rule allows. White space ends a query, except for U+0020 with allow_spaces.
pub fn (m &Matcher) detect(text string, caret int) !ActiveTrigger {
	m.check_initialized()!
	check_text(text)!
	if caret < 0 || caret > text.len {
		return error('mentions: caret must be inside the text')
	}
	if caret < text.len && (text[caret] & 0xc0) == 0x80 {
		return error('mentions: caret must not split a character')
	}
	mut spaced := false
	mut query_start := caret
	for query_start > 0 && caret - query_start <= max_query_len {
		code, pos := code_before(text, query_start)
		if rule := m.rule_at(text, pos) {
			if caret - query_start <= rule.max_query_len && (rule.allow_spaces || !spaced) {
				return ActiveTrigger{
					active:        true
					sigil:         rule.sigil
					query:         text[query_start..caret]
					replace_start: pos
					replace_end:   caret
				}
			}
		}
		if code == 0x20 {
			spaced = true
		} else if is_white_space(code) {
			break
		}
		query_start = pos
	}
	return ActiveTrigger{}
}

// accept puts replacement in place of the active trigger, sigil included, and the caret after it.
// With append_space the caret goes after the space that follows, which is inserted unless the
// text already has U+0020 there. Without an active trigger nothing changes.
pub fn (m &Matcher) accept(text string, caret int, replacement string, append_space bool) !AcceptResult {
	trigger := m.detect(text, caret)!
	check_replacement(replacement)!
	if !trigger.active {
		return AcceptResult{
			text:  text
			caret: caret
		}
	}
	has_space := caret < text.len && text[caret] == 0x20
	inserted := if append_space && !has_space { replacement + ' ' } else { replacement }
	result := text[..trigger.replace_start] + inserted + text[caret..]
	if result.len > max_text_len {
		return error('mentions: the text would be longer than ${max_text_len} bytes')
	}
	passed := if append_space && has_space { 1 } else { 0 }
	return AcceptResult{
		applied: true
		text:    result
		caret:   trigger.replace_start + inserted.len + passed
	}
}

// extract_all returns the triggers of a finished text from left to right. Each ends at the next
// white space, whatever allow_spaces says, since nothing else marks the end of a name there. A
// lone sigil and a query longer than its rule allows are left out.
pub fn (m &Matcher) extract_all(text string) ![]Token {
	m.check_initialized()!
	check_text(text)!
	mut tokens := []Token{}
	mut start := 0
	for start < text.len {
		end, next := word_end(text, start)
		if rule := m.rule_at(text, start) {
			query := text[start + 1..end]
			if query != '' && query.len <= rule.max_query_len {
				if tokens.len == max_tokens {
					return error('mentions: the text has more than ${max_tokens} tokens')
				}
				tokens << Token{
					sigil: rule.sigil
					query: query
					start: start
					end:   end
				}
			}
		}
		start = next
	}
	return tokens
}

fn (m &Matcher) check_initialized() ! {
	if !m.initialized {
		return error('mentions: construct the matcher with new_matcher')
	}
}

// rule_at returns the rule whose trigger starts at pos.
fn (m &Matcher) rule_at(text string, pos int) ?TriggerRule {
	for rule in m.rules {
		if rule.sigil == text[pos] && can_start(rule, text, pos) {
			return rule
		}
	}
	return none
}

// can_start requires white space before a sigil inside the text, so that user@example.com, a/b
// and (@x) have no triggers. A list of allowed punctuation would differ for every application.
fn can_start(rule TriggerRule, text string, pos int) bool {
	if pos == 0 {
		return true
	}
	if rule.start_of_line_only {
		return text[pos - 1] == `\n`
	}
	code, _ := code_before(text, pos)
	return is_white_space(code)
}

// word_end returns the offset of the first white space from start on and the offset after it, or
// the end of the text for both.
fn word_end(text string, start int) (int, int) {
	mut i := start
	for i < text.len {
		code, width := decode_at(text, i)
		if is_white_space(code) {
			return i, i + width
		}
		i += width
	}
	return i, i
}

// code_before returns the code point that ends at end and its offset. The text must be valid.
fn code_before(text string, end int) (u32, int) {
	mut start := end - 1
	for (text[start] & 0xc0) == 0x80 {
		start--
	}
	code, _ := decode_at(text, start)
	return code, start
}

// is_white_space covers the 25 code points with the Unicode property White_Space.
fn is_white_space(code u32) bool {
	return (code >= 0x09 && code <= 0x0d) || code == 0x20 || code == 0x85 || code == 0xa0
		|| code == 0x1680 || (code >= 0x2000 && code <= 0x200a) || code == 0x2028 || code == 0x2029
		|| code == 0x202f || code == 0x205f || code == 0x3000
}

fn is_control(code u32) bool {
	return code < 0x20 || (code >= 0x7f && code <= 0x9f)
}

// check_text accepts several lines, so tabs and line breaks pass. Errors never repeat the text.
fn check_text(text string) ! {
	if text.len > max_text_len {
		return error('mentions: text must not be longer than ${max_text_len} bytes')
	}
	mut i := 0
	for i < text.len {
		code, width := decode_at(text, i)
		if width == 0 {
			return error('mentions: text must be valid UTF-8')
		}
		if is_control(code) && code != 0x09 && code != 0x0a && code != 0x0d {
			return error('mentions: text must not contain control characters')
		}
		i += width
	}
}

fn check_replacement(replacement string) ! {
	if replacement == '' || replacement.len > max_replacement_len {
		return error('mentions: replacement must have 1 to ${max_replacement_len} bytes')
	}
	mut i := 0
	for i < replacement.len {
		code, width := decode_at(replacement, i)
		if width == 0 {
			return error('mentions: replacement must be valid UTF-8')
		}
		if is_control(code) || code == 0x2028 || code == 0x2029 {
			return error('mentions: replacement must be one line without control characters')
		}
		i += width
	}
}

// decode_at returns the code point at byte i and its width, or width 0 when it is not valid
// UTF-8 (RFC 3629).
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
