// Module templatevars keeps the slots of a text template with {{name}} placeholders, for snippets,
// messages, queries and prompts. It draws nothing.
module templatevars

pub const max_source_bytes = 16384 // Bytes in a template source.
pub const max_slots = 128 // Distinct slot names in a template.
pub const max_occurrences = 512 // Placeholders in a template.
pub const max_name_bytes = 64 // Bytes in a slot name.
pub const default_max_value_bytes = 1024 // Default SlotSpec.max_len.
pub const max_value_bytes_limit = 4096 // Highest SlotSpec.max_len.
pub const max_choices_per_slot = 64 // Choices in one slot.
pub const default_max_rendered_bytes = 65536 // Default Config.max_rendered_bytes.
pub const max_rendered_bytes_limit = 262144 // Highest Config.max_rendered_bytes.

// SpanStatus tells where the text of a placeholder came from. The zero value is .missing.
pub enum SpanStatus {
	missing
	default_used
	bound
}

// Config sets the limits of a template.
@[params]
pub struct Config {
pub:
	max_rendered_bytes int = default_max_rendered_bytes // 1 to max_rendered_bytes_limit.
}

// SlotSpec describes the values a slot accepts.
@[params]
pub struct SlotSpec {
pub:
	name          string   // A slot that the source names.
	required      bool     // A required slot cannot be bound to the empty string.
	default_value string   // Used while the slot has no value; empty means none.
	choices       []string // When not empty, the only values the slot accepts.
	max_len       int = default_max_value_bytes // 1 to max_value_bytes_limit bytes per value.
}

// SlotInfo is a copy of the state of one slot.
pub struct SlotInfo {
pub:
	name          string
	occurrences   int
	required      bool
	has_default   bool
	default_value string
	choices       []string
	max_len       int
	has_value     bool
	value         string
	resolved      bool // It has a value or a default.
}

// RenderSpan locates the text of one placeholder in the output and in the source.
pub struct RenderSpan {
pub:
	name         string
	occurrence   int // Earlier placeholders with the same name.
	start_byte   int
	end_byte     int
	source_start int
	source_end   int
	status       SpanStatus
}

// RenderResult is a rendered text with its placeholder spans and the names left unresolved.
pub struct RenderResult {
pub:
	text    string
	spans   []RenderSpan
	missing []string
}

// Segment is literal text when slot is -1, otherwise one placeholder.
struct Segment {
	text         string
	slot         int = -1
	source_start int
	source_end   int
}

// Template is a parsed template. Construct it with parse: Template{} fails closed, and so does
// one decoded from JSON, which skips every field.
pub struct Template {
mut:
	initialized bool       @[skip]
	cfg         Config     @[skip]
	segments    []Segment  @[skip]
	defs        []SlotInfo @[skip]
}

// parse checks cfg and source and splits source into literal text and placeholders.
pub fn parse(source string, cfg Config) !Template {
	if cfg.max_rendered_bytes < 1 || cfg.max_rendered_bytes > max_rendered_bytes_limit {
		return fail('max_rendered_bytes must be 1 to ${max_rendered_bytes_limit}')
	}
	if source.len > max_source_bytes { return fail('source exceeds ${max_source_bytes} bytes') }
	check_text(source, 'source', true)!
	mut segments := []Segment{}
	mut defs := []SlotInfo{}
	mut lit := ''
	mut start := 0
	mut count := 0
	mut i := 0
	for i < source.len {
		c := source[i]
		if (c != `{` && c != `}`) || i + 1 >= source.len || source[i + 1] != c {
			i++
			continue
		}
		// Four braces of one kind stand for two literal braces, so templates can show {{ and }}.
		if i + 3 < source.len && source[i + 2] == c && source[i + 3] == c {
			lit += source[start..i + 2]
			i += 4
			start = i
			continue
		}
		if c == `}` { return fail('unmatched closing delimiter') }
		mut j := i + 2
		for j + 1 < source.len && !(source[j] == `}` && source[j + 1] == `}`) { j++ }
		if j + 1 >= source.len { return fail('unclosed placeholder') }
		name := source[i + 2..j]
		check_name(name)!
		count++
		if count > max_occurrences { return fail('more than ${max_occurrences} placeholders') }
		mut k := index_of(defs, name)
		if k < 0 && defs.len >= max_slots { return fail('more than ${max_slots} slots') }
		if k < 0 {
			defs << SlotInfo{ name: name, max_len: default_max_value_bytes }
			k = defs.len - 1
		}
		defs[k] = SlotInfo{ ...defs[k], occurrences: defs[k].occurrences + 1 }
		lit += source[start..i]
		if lit != '' { segments << Segment{ text: lit } }
		segments << Segment{ slot: k, source_start: i, source_end: j + 2 }
		lit = ''
		i = j + 2
		start = i
	}
	lit += source[start..]
	if lit != '' { segments << Segment{ text: lit } }
	return Template{
		initialized: true
		cfg:         cfg
		segments:    segments
		defs:        defs
	}
}

// define_slot sets the rules of a slot. A bound value that the new rules refuse is an error.
pub fn (mut t Template) define_slot(spec SlotSpec) ! {
	k := t.existing(spec.name)!
	if spec.max_len < 1 || spec.max_len > max_value_bytes_limit {
		return fail('max_len must be 1 to ${max_value_bytes_limit}')
	}
	if spec.choices.len > max_choices_per_slot { return fail('too many choices') }
	for n, choice in spec.choices {
		check_value(choice, spec.max_len)!
		if choice in spec.choices[..n] { return fail('duplicate choice') }
	}
	next := SlotInfo{
		...t.defs[k]
		required:      spec.required
		default_value: spec.default_value
		choices:       spec.choices.clone()
		max_len:       spec.max_len
	}
	if spec.default_value != '' { admits(next, spec.default_value)! }
	if next.has_value { admits(next, next.value)! }
	t.replace(k, next)
}

// set_value binds a slot to value.
pub fn (mut t Template) set_value(name string, value string) ! {
	k := t.existing(name)!
	admits(t.defs[k], value)!
	t.replace(k, SlotInfo{ ...t.defs[k], has_value: true, value: value })
}

// clear_value unbinds a slot and returns false when it had no value.
pub fn (mut t Template) clear_value(name string) !bool {
	k := t.existing(name)!
	if !t.defs[k].has_value { return false }
	t.replace(k, SlotInfo{ ...t.defs[k], has_value: false, value: '' })
	return true
}

// clear_all_values unbinds every slot and returns how many had a value.
pub fn (mut t Template) clear_all_values() !int {
	t.ready()!
	cleared := t.defs.filter(it.has_value).len
	t.defs = t.defs.map(derive(SlotInfo{ ...it, has_value: false, value: '' }))
	return cleared
}

// render fills in every placeholder. In strict mode an unresolved slot is an error; otherwise
// its placeholder stays as {{name}} and the name is listed in missing.
pub fn (t &Template) render(strict bool) !RenderResult {
	t.ready()!
	mut out := []u8{}
	mut spans := []RenderSpan{}
	mut missing := []string{}
	mut seen := []int{len: t.defs.len}
	for seg in t.segments {
		mut piece := seg.text
		mut status := SpanStatus.missing
		if seg.slot >= 0 {
			s := t.defs[seg.slot]
			if s.has_value {
				piece = s.value
				status = .bound
			} else if s.default_value != '' {
				piece = s.default_value
				status = .default_used
			} else if strict {
				return fail('missing slot value')
			} else {
				piece = '{{' + s.name + '}}'
				if s.name !in missing { missing << s.name }
			}
		}
		// Checking before appending keeps a repeated long value from building a huge output.
		if out.len + piece.len > t.cfg.max_rendered_bytes {
			return fail('rendered text exceeds limit')
		}
		if seg.slot >= 0 {
			spans << RenderSpan{
				name:         t.defs[seg.slot].name
				occurrence:   seen[seg.slot]
				start_byte:   out.len
				end_byte:     out.len + piece.len
				source_start: seg.source_start
				source_end:   seg.source_end
				status:       status
			}
			seen[seg.slot]++
		}
		out << piece.bytes()
	}
	return RenderResult{ text: out.bytestr(), spans: spans, missing: missing }
}

// is_initialized reports whether t came from parse.
pub fn (t &Template) is_initialized() bool { return t.initialized }

// slot_count returns the number of distinct slot names, or 0 for a template not made by parse.
pub fn (t &Template) slot_count() int { return if t.initialized { t.defs.len } else { 0 } }

// slots returns copies of the slots in the order the source first names them.
pub fn (t &Template) slots() []SlotInfo {
	if !t.initialized { return []SlotInfo{} }
	return t.defs.map(SlotInfo{ ...it, choices: it.choices.clone() })
}

// missing_slots returns the names of the slots with neither a value nor a default.
pub fn (t &Template) missing_slots() []string {
	if !t.initialized { return []string{} }
	return t.defs.filter(!it.resolved).map(it.name)
}

// value_of returns the bound value of a slot, or none when it has none or name is not a slot.
pub fn (t &Template) value_of(name string) ?string {
	k := if t.initialized { index_of(t.defs, name) } else { -1 }
	if k < 0 || !t.defs[k].has_value { return none }
	return t.defs[k].value
}

fn fail(msg string) IError { return error('templatevars: ${msg}') }

fn (t &Template) ready() ! {
	if !t.initialized { return fail('Template must be created with parse') }
}

// existing validates name before the lookup, so a malformed name is an error, not a miss.
fn (t &Template) existing(name string) !int {
	t.ready()!
	check_name(name)!
	k := index_of(t.defs, name)
	if k < 0 { return fail('no slot has that name') }
	return k
}

// replace writes a new array, so a copy made by `mut b := a` never sees the change.
fn (mut t Template) replace(k int, s SlotInfo) {
	mut next := t.defs.clone()
	next[k] = derive(s)
	t.defs = next
}

// derive recomputes the fields that follow from the value and the default.
fn derive(s SlotInfo) SlotInfo {
	has_default := s.default_value != ''
	return SlotInfo{ ...s, has_default: has_default, resolved: s.has_value || has_default }
}

fn index_of(defs []SlotInfo, name string) int { return defs.map(it.name).index(name) }

// admits checks a value against the rules of a slot.
fn admits(s SlotInfo, value string) ! {
	check_value(value, s.max_len)!
	if s.required && value == '' { return fail('a required slot cannot be empty') }
	if s.choices.len > 0 && value !in s.choices { return fail('value is not one of the choices') }
}

fn check_value(value string, limit int) ! {
	if value.len > limit { return fail('value must not exceed ${limit} bytes') }
	check_text(value, 'value', true)!
}

// check_name accepts 1 to max_name_bytes of text without braces, controls or white space.
fn check_name(name string) ! {
	if name == '' || name.len > max_name_bytes { return fail('slot name length is out of range') }
	check_text(name, 'slot name', false)!
	mut i := 0
	for i < name.len {
		c, width := decode_at(name, i)
		if c == 0x7b || c == 0x7d { return fail('slot name must not contain braces') }
		if c in [u32(0x20), 0xa0, 0x1680, 0x2028, 0x2029, 0x202f, 0x205f, 0x3000]!
			|| (c >= 0x2000 && c <= 0x200a) {
			return fail('slot name must not contain white space')
		}
		i += width
	}
}

// check_text accepts RFC 3629 UTF-8 without controls or the 12 Trojan Source bidi controls, but
// multiline text may hold tab, LF and CR. Errors never repeat text from an untrusted caller.
fn check_text(text string, what string, multiline bool) ! {
	mut i := 0
	for i < text.len {
		c, width := decode_at(text, i)
		if width == 0 { return fail('${what} must be valid UTF-8') }
		if (c < 0x20 && !(multiline && c in [u32(0x09), 0x0a, 0x0d]!)) || (c >= 0x7f && c <= 0x9f) {
			return fail('${what} must not contain control characters')
		}
		if c in [u32(0x061c), 0x200e, 0x200f]! || (c >= 0x202a && c <= 0x202e)
			|| (c >= 0x2066 && c <= 0x2069) {
			return fail('${what} must not contain bidi controls')
		}
		i += width
	}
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
