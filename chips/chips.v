// Module chips is the state of a free-form chip field, such as email recipients: typed or
// pasted text turns into chips at a delimiter, and keys focus and delete them. It draws nothing.
module chips

pub const max_chips_limit = 256 // Highest ChipConfig.max_chips.
pub const max_chip_len_limit = 256 // Highest ChipConfig.max_chip_len, in bytes.
pub const max_draft_len = 1_024 // Bytes of text in one call, and of the draft plus a paste.
pub const max_delimiters = 16 // Bytes in ChipConfig.delimiters.

// ChipKey is a key the field handles itself. Every other key belongs to the text box.
pub enum ChipKey {
	enter
	backspace
	delete
	left
	right
	home
	end
	escape
}

// DuplicatePolicy says what committing an existing chip again does.
pub enum DuplicatePolicy {
	reject // Return an error and change nothing.
	ignore // Skip it, count it in skipped_duplicates and clear its text.
	allow  // Add it again.
}

@[params]
pub struct ChipConfig {
pub:
	max_chips                  int = 64  // 1 to max_chips_limit.
	max_chip_len               int = 128 // Bytes after trimming, 1 to max_chip_len_limit.
	delimiters                 []u8 // Up to max_delimiters distinct printable ASCII bytes; empty is `,` and `;`.
	duplicates                 DuplicatePolicy = .ignore
	ascii_case_insensitive     bool // Compare A-Z as a-z for duplicates; chips keep their case.
	backspace_highlights_first bool = true // In an empty draft, focus the last chip before deleting it.
	trim_ascii_spaces          bool = true // Trim ASCII spaces (0x20) around a chip.
}

// CommitReport tells what a call committed.
pub struct CommitReport {
pub mut:
	added              []string // New chips, in order.
	skipped_duplicates int      // Duplicates skipped under DuplicatePolicy.ignore.
	skipped_empty      int      // Parts empty after trimming, except nothing after the last separator.
}

// ChipState is a copy of the field.
pub struct ChipState {
pub:
	chips         []string
	draft         string
	focused_index int // -1 when the draft has focus, else the focused chip.
}

// ChipInput is the field. Construct it with new_input: ChipInput{} fails closed, and so does
// one decoded from JSON, which skips every field.
pub struct ChipInput {
mut:
	initialized   bool       @[skip]
	config        ChipConfig @[skip]
	chips         []string   @[skip]
	draft         string     @[skip]
	focused_index int        @[skip]
}

// new_input checks config and returns an empty field with the draft focused.
pub fn new_input(config ChipConfig) !ChipInput {
	if config.max_chips < 1 || config.max_chips > max_chips_limit {
		return error('chips: max_chips must be 1 to ${max_chips_limit}')
	}
	if config.max_chip_len < 1 || config.max_chip_len > max_chip_len_limit {
		return error('chips: max_chip_len must be 1 to ${max_chip_len_limit}')
	}
	if config.duplicates !in [DuplicatePolicy.reject, .ignore, .allow]! {
		return error('chips: unknown duplicate policy')
	}
	if config.delimiters.len > max_delimiters {
		return error('chips: at most ${max_delimiters} delimiters')
	}
	mut delimiters := config.delimiters.clone()
	if delimiters.len == 0 {
		delimiters = [u8(`,`), `;`]
	}
	for i, b in delimiters {
		if b < 0x20 || b > 0x7e {
			return error('chips: delimiters must be printable ASCII')
		}
		if b in delimiters[..i] {
			return error('chips: delimiters must be distinct')
		}
	}
	return ChipInput{
		initialized:   true
		config:        ChipConfig{
			...config
			delimiters: delimiters
		}
		focused_index: -1
	}
}

// set_draft replaces the draft with the text of the text box. Each part that ends in a
// delimiter becomes a chip, and the text after the last delimiter stays as the draft.
pub fn (mut c ChipInput) set_draft(text string) !CommitReport {
	c.check_ready()!
	check_text(text, false)!
	return c.commit(text, false)!
}

// paste appends text to the draft and commits all of it, the last part too. Tabs and line
// breaks separate chips as well as the delimiters, and \r\n is one line break.
pub fn (mut c ChipInput) paste(text string) !CommitReport {
	c.check_ready()!
	check_text(text, true)!
	if c.draft.len + text.len > max_draft_len {
		return error('chips: draft and pasted text must not exceed ${max_draft_len} bytes')
	}
	return c.commit(c.draft + text.replace('\r\n', '\n'), true)!
}

// commit_draft turns the draft into a chip, as Enter does, and clears it.
pub fn (mut c ChipInput) commit_draft() !CommitReport {
	c.check_ready()!
	return c.commit(c.draft, true)!
}

// add_chip adds one chip from the application and leaves the draft alone. It returns false
// when DuplicatePolicy.ignore skips it.
pub fn (mut c ChipInput) add_chip(value string) !bool {
	c.check_ready()!
	check_text(value, false)!
	if value == '' || (c.config.trim_ascii_spaces && value.trim(' ') == '') {
		return error('chips: a chip must not be empty')
	}
	for b in value {
		if b in c.config.delimiters {
			return error('chips: a chip must not contain a delimiter')
		}
	}
	draft := c.draft
	report := c.commit(value, true)!
	c.draft = draft
	return report.added.len == 1
}

// remove_at removes a chip and returns it. A focused chip that is removed passes focus to
// the next one, or to the draft when it was the last.
pub fn (mut c ChipInput) remove_at(index int) !string {
	c.check_ready()!
	if index < 0 || index >= c.chips.len {
		return error('chips: index out of range')
	}
	removed := c.chips[index]
	c.chips = c.chips.clone()
	c.chips.delete(index)
	if c.focused_index > index {
		c.focused_index--
	} else if c.focused_index == index && index == c.chips.len {
		c.focused_index = -1
	}
	return removed
}

// move_chip moves the chip at from to index to. A focused chip keeps its focus.
pub fn (mut c ChipInput) move_chip(from int, to int) ! {
	c.check_ready()!
	if from < 0 || from >= c.chips.len || to < 0 || to >= c.chips.len {
		return error('chips: index out of range')
	}
	moved := c.chips[from]
	c.chips = c.chips.clone()
	c.chips.delete(from)
	c.chips.insert(to, moved)
	f := c.focused_index
	if f == from {
		c.focused_index = to
	} else if from < f && f <= to {
		c.focused_index--
	} else if to <= f && f < from {
		c.focused_index++
	}
}

// handle_key applies a key. Enter commits the draft unless a chip has focus. Backspace in an
// empty draft focuses or deletes the last chip; with text in the draft it is the text box's.
pub fn (mut c ChipInput) handle_key(key ChipKey) !CommitReport {
	c.check_ready()!
	if key !in [ChipKey.enter, .backspace, .delete, .left, .right, .home, .end, .escape]! {
		return error('chips: unknown key')
	}
	f := c.focused_index
	if key == .enter && f < 0 {
		return c.commit_draft()!
	}
	match key {
		.backspace {
			if f >= 0 {
				c.remove_at(f)!
				if f > 0 {
					c.focused_index = f - 1
				}
			} else if c.draft == '' && c.config.backspace_highlights_first {
				c.focused_index = c.chips.len - 1
			} else if c.draft == '' && c.chips.len > 0 {
				c.remove_at(c.chips.len - 1)!
			}
		}
		.delete {
			if f >= 0 {
				c.remove_at(f)!
			}
		}
		.left {
			if f > 0 {
				c.focused_index = f - 1
			} else if f < 0 && c.draft == '' {
				c.focused_index = c.chips.len - 1
			}
		}
		.right {
			c.focused_index = if f >= 0 && f + 1 < c.chips.len { f + 1 } else { -1 }
		}
		.home {
			if c.draft == '' && c.chips.len > 0 {
				c.focused_index = 0
			}
		}
		.enter, .end, .escape {
			c.focused_index = -1
		}
	}
	return CommitReport{}
}

// clear removes every chip and the draft and returns how many chips there were.
pub fn (mut c ChipInput) clear() !int {
	c.check_ready()!
	count := c.chips.len
	c.chips, c.draft, c.focused_index = []string{}, '', -1
	return count
}

// is_initialized reports whether new_input made c.
pub fn (c &ChipInput) is_initialized() bool {
	return c.initialized
}

// state returns a copy of the field; ChipInput{} gives no chips and focus on the draft.
pub fn (c &ChipInput) state() ChipState {
	return ChipState{
		chips:         c.chips.clone()
		draft:         c.draft
		focused_index: if c.initialized { c.focused_index } else { -1 }
	}
}

// len returns the number of chips, 0 for ChipInput{}.
pub fn (c &ChipInput) len() int {
	return c.chips.len
}

fn (c &ChipInput) check_ready() ! {
	if !c.initialized {
		return error('chips: ChipInput must be created with new_input')
	}
}

// commit adds the parts of text as chips; without all the last part becomes the draft. Only
// a paste holds line breaks or tabs. An error leaves the field as it was.
fn (mut c ChipInput) commit(text string, all bool) !CommitReport {
	mut next := c.chips.clone()
	mut report := CommitReport{}
	mut start := 0
	for i, b in text {
		if b in c.config.delimiters || b in [u8(`\n`), `\r`, `\t`]! {
			c.take(mut next, mut report, text[start..i], false)!
			start = i + 1
		}
	}
	if all {
		c.take(mut next, mut report, text[start..], true)!
	}
	c.chips = next
	c.draft = if all { '' } else { text[start..] }
	c.focused_index = -1
	return report
}

// take commits one part. An empty final part is the end after a separator and is not counted.
fn (c &ChipInput) take(mut next []string, mut report CommitReport, raw string, final bool) ! {
	value := if c.config.trim_ascii_spaces { raw.trim(' ') } else { raw }
	if value == '' {
		if raw != '' || !final {
			report.skipped_empty++
		}
		return
	}
	if value.len > c.config.max_chip_len {
		return error('chips: a chip must not exceed ${c.config.max_chip_len} bytes')
	}
	key := c.key(value)
	if c.config.duplicates != .allow && next.any(c.key(it) == key) {
		if c.config.duplicates == .reject {
			return error('chips: duplicate chip')
		}
		report.skipped_duplicates++
		return
	}
	if next.len >= c.config.max_chips {
		return error('chips: at most ${c.config.max_chips} chips')
	}
	next << value
	report.added << value
}

// key folds only the bytes A-Z, so UTF-8 sequences stay intact.
fn (c &ChipInput) key(s string) string {
	return if c.config.ascii_case_insensitive { s.to_lower_ascii() } else { s }
}

// check_text accepts at most max_draft_len bytes of one-line UTF-8 (RFC 3629) without
// control characters, U+2028, U+2029 or the bidi controls used to hide code (Trojan
// Source). A paste may also hold line breaks and tabs. Errors never repeat the text.
fn check_text(text string, paste bool) ! {
	if text.len > max_draft_len {
		return error('chips: text must not exceed ${max_draft_len} bytes')
	}
	mut i := 0
	for i < text.len {
		code, width := decode_at(text, i)
		if width == 0 {
			return error('chips: text must be valid UTF-8')
		}
		if (code < 0x20 && !(paste && code in [u32(0x0a), 0x0d, 0x09]!))
			|| (code >= 0x7f && code <= 0x9f) || code == 0x2028 || code == 0x2029 {
			return error('chips: text must not contain control characters or line separators')
		}
		if code in [u32(0x061c), 0x200e, 0x200f]! || (code >= 0x202a && code <= 0x202e)
			|| (code >= 0x2066 && code <= 0x2069) {
			return error('chips: text must not contain bidi controls')
		}
		i += width
	}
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
