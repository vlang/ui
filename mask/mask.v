// Module mask formats text against a pattern such as `(###) ###-####` and works out where
// the caret goes after an edit. A Mask never changes: edits take the characters entered so
// far (raw) and return a new state. Display text is ASCII, so offsets count bytes and runes.
module mask

pub const max_pattern_len = 256 // Bytes in a pattern.
pub const max_slots = 128 // Editable slots in one Mask.
pub const max_input_len = 1024 // Bytes in text passed to format, unmask and edit_insert.

// MaskConfig sets how a mask shows empty slots and the case of letters.
@[params]
pub struct MaskConfig {
pub:
	// placeholder must be printable ASCII. With show_placeholder it must also not fit any
	// slot of the pattern, or an empty slot would read back as a filled one.
	placeholder      u8 = u8(`_`)
	show_placeholder bool // Always show the whole pattern, with placeholder in empty slots.
	uppercase        bool // Turn accepted a-z into A-Z.
	lowercase        bool // Turn accepted A-Z into a-z. Not together with uppercase.
}

// MaskState is the result of formatting or an edit.
pub struct MaskState {
pub:
	raw      string // The accepted characters in slot order, without literals.
	display  string
	caret    int  // Offset in display, from 0 to display.len.
	complete bool // Every slot is filled.
	filled   int
	total    int
}

enum TokenKind {
	literal
	digit
	letter
	alnum
	hex
}

struct Token {
	kind  TokenKind
	shown u8 // The literal, or the placeholder of a slot.
}

// Mask is a parsed pattern. Construct with new_mask: Mask{} fails closed, and so does one
// decoded from JSON, which skips every field.
pub struct Mask {
	initialized bool       @[skip]
	tokens      []Token    @[skip] // One per display offset.
	slots       []int      @[skip] // Display offset of each slot.
	cfg         MaskConfig @[skip]
}

// new_mask parses a pattern: `#` is a digit, `A` a letter, `*` a letter or digit and `h` a
// hex digit, all ASCII. `\` makes the next character literal, and any other printable ASCII
// character is a literal already.
pub fn new_mask(pattern string, cfg MaskConfig) !Mask {
	if pattern == '' || pattern.len > max_pattern_len {
		return error('mask: pattern must have 1 to ${max_pattern_len} bytes')
	}
	if cfg.uppercase && cfg.lowercase {
		return error('mask: uppercase and lowercase exclude each other')
	}
	if !is_printable(cfg.placeholder) {
		return error('mask: placeholder must be printable ASCII')
	}
	mut tokens := []Token{cap: pattern.len}
	mut slots := []int{}
	mut escaped := false
	for i in 0 .. pattern.len {
		b := pattern[i]
		if !is_printable(b) {
			return error('mask: pattern must be printable ASCII')
		}
		if b == `\\` && !escaped {
			escaped = true
			continue
		}
		kind := if escaped { TokenKind.literal } else { token_kind(b) }
		escaped = false
		if kind != .literal {
			if cfg.show_placeholder && kind.fits(cfg.placeholder) {
				return error('mask: placeholder must not fit a slot of the pattern')
			}
			slots << tokens.len
		}
		tokens << Token{ kind: kind, shown: if kind == .literal { b } else { cfg.placeholder } }
	}
	if escaped {
		return error('mask: pattern must not end in an unescaped backslash')
	}
	if slots.len == 0 || slots.len > max_slots {
		return error('mask: pattern must have 1 to ${max_slots} slots')
	}
	return Mask{ initialized: true, tokens: tokens, slots: slots, cfg: cfg }
}

// slot_count returns the number of editable slots, 0 for Mask{}.
pub fn (m &Mask) slot_count() int {
	return m.slots.len
}

// max_display_len returns the length of the whole pattern as shown, 0 for Mask{}.
pub fn (m &Mask) max_display_len() int {
	return m.tokens.len
}

// format fills the slots from typed, pasted or already formatted text and skips what does
// not fit. The caret goes right after the last filled slot; with none filled it goes to the
// first slot if that is shown, else to 0.
pub fn (m &Mask) format(input string) !MaskState {
	raw := m.unmask(input)!
	caret := if raw == '' { m.caret_at(0, 0) } else { m.slots[raw.len - 1] + 1 }
	return m.state(raw, caret)
}

// unmask returns the raw characters that format finds in display.
pub fn (m &Mask) unmask(display string) !string {
	m.check_initialized()!
	check_text(display)!
	return m.pick(0, display)
}

// edit_insert puts typed or pasted text at a caret. Later characters move right; those that
// do not fit their new slot, or have none left, are dropped. The caret goes to the slot
// after the last inserted character (see slot_to_display). Inserting '' shows raw as it is.
pub fn (m &Mask) edit_insert(raw string, caret_display int, inserted string) !MaskState {
	slot := m.display_to_slot(raw, caret_display)!
	check_text(inserted)!
	head := raw[..slot] + m.pick(slot, inserted)
	next := head + m.refill(head.len, raw[slot..])
	return m.state(next, m.caret_at(head.len, next.len))
}

// edit_delete removes the slots shown in [start_display, end_display). With an empty range
// it removes the slot before the caret (backward) or the one at or after it, stepping over
// literals. Later characters move left, and those that do not fit their new slot are
// dropped. The caret goes to the first removed slot.
pub fn (m &Mask) edit_delete(raw string, start_display int, end_display int, backward bool) !MaskState {
	mut first := m.display_to_slot(raw, start_display)!
	mut last := m.display_to_slot(raw, end_display)!
	if start_display > end_display {
		return error('mask: start must not be after end')
	}
	if start_display == end_display && backward {
		first = if first > 0 { first - 1 } else { 0 }
	} else if start_display == end_display && last < raw.len {
		last++
	}
	next := raw[..first] + m.refill(first, raw[last..])
	return m.state(next, m.caret_at(first, next.len))
}

// display_to_slot returns how many filled slots are before a display offset, which is the
// index in raw where text typed there goes.
pub fn (m &Mask) display_to_slot(raw string, display_pos int) !int {
	m.check_raw(raw)!
	if display_pos < 0 || display_pos > m.display_len(raw.len) {
		return error('mask: display position is outside the display')
	}
	for slot in 0 .. raw.len {
		if m.slots[slot] >= display_pos { return slot }
	}
	return raw.len
}

// slot_to_display returns the caret offset for an index in raw, from 0 to raw.len: at that
// slot, past the literals before it, or right after the previous slot when the slot is not
// shown. display_to_slot maps the offset back to the same index.
pub fn (m &Mask) slot_to_display(raw string, slot_pos int) !int {
	m.check_raw(raw)!
	if slot_pos < 0 || slot_pos > raw.len {
		return error('mask: slot position is outside raw')
	}
	return m.caret_at(slot_pos, raw.len)
}

fn (m &Mask) check_initialized() ! {
	if !m.initialized {
		return error('mask: construct the mask with new_mask')
	}
}

// check_raw accepts only what a state of this mask can hold, so a raw value from another
// mask, or a formatted one, is an error instead of a silently shifted edit.
fn (m &Mask) check_raw(raw string) ! {
	m.check_initialized()!
	if raw.len > m.slots.len {
		return error('mask: raw has more characters than slots')
	}
	for slot in 0 .. raw.len {
		if !m.slot_fits(slot, raw[slot]) || m.fold(raw[slot]) != raw[slot] {
			return error('mask: raw does not fit the slots')
		}
	}
}

fn (m &Mask) display_len(filled int) int {
	if m.cfg.show_placeholder { return m.tokens.len }
	return if filled == 0 { 0 } else { m.slots[filled - 1] + 1 }
}

fn (m &Mask) caret_at(slot int, filled int) int {
	if slot < m.slots.len && m.slots[slot] < m.display_len(filled) {
		return m.slots[slot]
	}
	return if slot == 0 { 0 } else { m.slots[slot - 1] + 1 }
}

fn (m &Mask) state(raw string, caret int) MaskState {
	mut display := m.tokens[..m.display_len(raw.len)].map(it.shown)
	for slot in 0 .. raw.len {
		display[m.slots[slot]] = raw[slot]
	}
	return MaskState{
		raw:      raw
		display:  display.bytestr()
		caret:    caret
		complete: raw.len == m.slots.len
		filled:   raw.len
		total:    m.slots.len
	}
}

fn (m &Mask) slot_fits(slot int, b u8) bool {
	return m.tokens[m.slots[slot]].kind.fits(b)
}

fn (m &Mask) fold(b u8) u8 {
	if m.cfg.uppercase && b >= `a` && b <= `z` { return b - 32 }
	if m.cfg.lowercase && b >= `A` && b <= `Z` { return b + 32 }
	return b
}

// refill puts characters without literals into the slots from start on.
fn (m &Mask) refill(start int, text string) string {
	mut kept := []u8{cap: text.len}
	for i in 0 .. text.len {
		slot := start + kept.len
		if slot < m.slots.len && m.slot_fits(slot, text[i]) {
			kept << m.fold(text[i])
		}
	}
	return kept.bytestr()
}

// pick returns the characters of input that fill the slots from start on.
fn (m &Mask) pick(start int, input string) string {
	if start == 0 {
		if raw := m.read_whole_display(input) { return raw }
	}
	mut kept := []u8{}
	mut literals_read := false
	mut i := 0
	for i < input.len && start + kept.len < m.slots.len {
		slot := start + kept.len
		width := if literals_read { 0 } else { m.literals_width(slot, input, i) }
		if width > 0 {
			literals_read = true
		} else if m.slot_fits(slot, input[i]) {
			kept << m.fold(input[i])
			literals_read = false
		}
		i += if width > 0 { width } else { 1 }
	}
	return kept.bytestr()
}

// literals_width returns how many bytes at input[i] repeat the literals before slot (`+1` in
// `+1555`). They must include a byte that fits the slot, or `++1` would hide its `+1`, and one
// that does not, or a typed `1` would be lost. All the literals with text after them also count.
fn (m &Mask) literals_width(slot int, input string, i int) int {
	from := if slot == 0 { 0 } else { m.slots[slot - 1] + 1 }
	literals := m.tokens[from..m.slots[slot]]
	mut width, mut fitting := 0, 0
	for width < literals.len && width < input.len - i && input[i + width] == literals[width].shown {
		fitting += if m.slot_fits(slot, input[i + width]) { 1 } else { 0 }
		width++
	}
	mixed := fitting > 0 && fitting < width
	return if mixed || (width == literals.len && width < input.len - i) { width } else { 0 }
}

// read_whole_display reads text shown with placeholders by offset. Scanning it would take a
// literal digit after an empty slot for data.
fn (m &Mask) read_whole_display(input string) ?string {
	if !m.cfg.show_placeholder || input.len != m.tokens.len { return none }
	mut kept := []u8{}
	for i, token in m.tokens {
		if token.kind.fits(input[i]) {
			kept << input[i]
		} else if input[i] != token.shown {
			return none
		}
	}
	return m.refill(0, kept.bytestr())
}

fn (kind TokenKind) fits(b u8) bool {
	return match kind {
		.literal { false }
		.digit { b.is_digit() }
		.letter { b.is_letter() }
		.alnum { b.is_alnum() }
		.hex { b.is_hex_digit() }
	}
}

fn token_kind(b u8) TokenKind {
	return match b {
		`#` { .digit }
		`A` { .letter }
		`*` { .alnum }
		`h` { .hex }
		else { .literal }
	}
}

fn is_printable(b u8) bool {
	return b >= 0x20 && b <= 0x7e
}

// check_text accepts one line of UTF-8 (RFC 3629). Errors never repeat the rejected text.
fn check_text(text string) ! {
	if text.len > max_input_len {
		return error('mask: text must have at most ${max_input_len} bytes')
	}
	mut i := 0
	for i < text.len {
		code, width := decode_at(text, i)
		if width == 0 {
			return error('mask: text must be valid UTF-8')
		}
		if code < 0x20 || (code >= 0x7f && code <= 0x9f) || code == 0x2028 || code == 0x2029 {
			return error('mask: text must not contain control characters or line breaks')
		}
		i += width
	}
}

// decode_at returns the code point at byte i and its width, or width 0 when malformed.
fn decode_at(text string, i int) (u32, int) {
	lead := u32(text[i])
	if lead < 0x80 { return lead, 1 }
	width := utf8_char_len(text[i])
	if lead < 0xc2 || lead > 0xf4 || width > text.len - i {
		return 0, 0
	}
	mut code := lead & (u32(0x7f) >> u32(width))
	for k in i + 1 .. i + width {
		if (text[k] & 0xc0) != 0x80 { return 0, 0 }
		code = (code << 6) | u32(text[k] & 0x3f)
	}
	if (width == 3 && code < 0x800) || (width == 4 && code < 0x10000) || code > 0x10ffff
		|| (code >= 0xd800 && code <= 0xdfff) {
		return 0, 0
	}
	return code, width
}
