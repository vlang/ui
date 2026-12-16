module mcp

import encoding.utf8

// JsonLimits bounds each message before x.json2 can allocate its tree.
@[params]
pub struct JsonLimits {
pub:
	max_bytes  int = 1024 * 1024
	max_depth  int = 64
	max_values int = 100_000
}

struct Span {
	start int
	end   int
}

struct Level {
	object bool
mut:
	keys map[string]bool
}

// The scanner keeps an explicit stack instead of recursing, so a caller that
// raises max_depth cannot turn deep nesting into a native stack overflow.
struct Scanner {
	src    string
	limits JsonLimits
mut:
	pos     int
	values  int
	levels  []Level
	member  string
	start   int
	spans   map[string]Span
	decoder []u8
}

// validate_json_object accepts exactly one RFC 8259 object within limits.
pub fn validate_json_object(src string, limits JsonLimits) ! {
	scan_json_object(src, limits)!
}

// Keep spans in the original message so even large request ids round-trip exactly.
fn scan_json_object(src string, limits JsonLimits) !(map[string]Span, string) {
	mut s := Scanner{
		src:    src
		limits: limits
	}
	s.need(limits.max_bytes >= 0 && src.len <= limits.max_bytes, 'message is too large')!
	s.need(utf8.validate_str(src), 'message is not valid UTF-8')!
	s.skip_ws()
	root := s.peek()
	// value reports an opened container and next a comma; either way another
	// value follows, and the loop ends once the root value has closed.
	for s.value()! || s.next()! {
	}
	s.skip_ws()
	s.need(s.pos == src.len, 'unexpected content after the root object')!
	s.need(root == `{`, root_error)!
	return s.spans, if s.decoder.len == 0 { src } else { s.decoder.bytestr() }
}

fn (mut s Scanner) value() !bool {
	s.skip_ws()
	s.values++
	s.need(s.values <= s.limits.max_values, 'message has too many values')!
	s.start = if s.levels.len == 1 { s.pos } else { s.start }
	c := s.peek()
	if c == `{` || c == `[` {
		s.need(s.levels.len < s.limits.max_depth, 'message nests too deeply')!
		s.pos++
		s.levels << Level{
			object: c == `{`
		}
		s.skip_ws()
		if !s.eat(closer(c == `{`)) {
			if c == `{` {
				s.key()!
			}
			return true
		}
		s.levels.pop()
	} else if c == `"` {
		s.string()!
	} else if c == `-` || c.is_digit() {
		s.number()!
	} else {
		s.need(s.word('true') || s.word('false') || s.word('null'), 'unexpected character')!
	}
	s.done()
	return false
}

fn (mut s Scanner) next() !bool {
	for s.levels.len > 0 {
		s.skip_ws()
		object := s.levels.last().object
		if s.eat(`,`) {
			if object {
				s.key()!
			}
			return true
		}
		s.need(s.eat(closer(object)), 'expected a comma or a closing bracket')!
		s.levels.pop()
		s.done()
	}
	return false
}

// done records the span of a value that has just ended as a root member.
fn (mut s Scanner) done() {
	if s.levels.len == 1 {
		s.spans[s.member] = Span{s.start, s.pos}
	}
}

fn (mut s Scanner) key() ! {
	s.skip_ws()
	s.need(s.peek() == `"`, 'expected an object key')!
	key := s.string()!
	top := s.levels.len - 1
	s.need(key !in s.levels[top].keys, 'duplicate object key')!
	s.levels[top].keys[key] = true
	s.member = if top == 0 { key } else { s.member }
	s.skip_ws()
	s.need(s.eat(`:`), 'expected a colon')!
}

// string returns the decoded text, so that escaped and literal spellings of
// one key are caught as duplicates.
fn (mut s Scanner) string() !string {
	s.pos++
	mut out := []u8{}
	for s.pos < s.src.len {
		c := s.src[s.pos]
		s.pos++
		if c == `"` {
			return out.bytestr()
		}
		s.need(c >= 0x20, 'raw control character in string')!
		if c != `\\` {
			out << c
			continue
		}
		i := '"\\/bfnrtu'.index_u8(s.peek())
		s.need(i >= 0, 'invalid escape')!
		s.pos++
		if i < 8 {
			out << '"\\/\b\f\n\r\t'[i]
			continue
		}
		mut cp := s.hex4()!
		s.need(cp < 0xdc00 || cp > 0xdfff, 'unpaired low surrogate')!
		if cp >= 0xd800 && cp <= 0xdbff {
			s.need(s.eat(`\\`) && s.eat(`u`), 'unpaired high surrogate')!
			low := s.hex4()!
			s.need(low >= 0xdc00 && low <= 0xdfff, 'unpaired high surrogate')!
			cp = 0x10000 + ((cp - 0xd800) << 10) + (low - 0xdc00)
		}
		out << utf32_to_str(cp).bytes()
	}
	return error('unterminated string')
}

fn (mut s Scanner) hex4() !u32 {
	mut cp := u32(0)
	for _ in 0 .. 4 {
		i := '0123456789abcdefABCDEF'.index_u8(s.peek())
		s.need(i >= 0, 'invalid unicode escape')!
		cp = cp * 16 + u32(if i < 16 { i } else { i - 6 })
		s.pos++
	}
	return cp
}

fn (mut s Scanner) number() ! {
	s.eat(`-`)
	if s.eat(`0`) {
		s.need(!s.peek().is_digit(), 'leading zero in number')!
	} else {
		s.need(s.digits(), 'missing integer digits')!
	}
	if s.eat(`.`) {
		s.need(s.digits(), 'missing fraction digits')!
	}
	if s.eat(`e`) || s.eat(`E`) {
		_ = s.eat(`+`) || s.eat(`-`)
		start := s.pos
		s.need(s.digits(), 'missing exponent digits')!
		// Eight significant exponent digits already dwarf a 1 MiB mantissa.
		// Hide further digits from strconv so its 32-bit exponent cannot wrap.
		count := s.src[start..s.pos].trim_left('0').len
		if count > 8 {
			if s.decoder.len == 0 { s.decoder = s.src.bytes() }
			for i in s.pos - count + 8 .. s.pos { s.decoder[i] = ` ` }
		}
	}
}

fn (mut s Scanner) digits() bool {
	start := s.pos
	for s.peek().is_digit() {
		s.pos++
	}
	return s.pos > start
}

fn (mut s Scanner) word(w string) bool {
	ok := s.pos + w.len <= s.src.len && s.src[s.pos..s.pos + w.len] == w
	s.pos += if ok { w.len } else { 0 }
	return ok
}

fn (mut s Scanner) eat(c u8) bool {
	ok := s.pos < s.src.len && s.src[s.pos] == c
	s.pos += if ok { 1 } else { 0 }
	return ok
}

fn (mut s Scanner) skip_ws() {
	for s.pos < s.src.len && s.src[s.pos] in [` `, `\t`, `\n`, `\r`] {
		s.pos++
	}
}

// peek returns 0 at the end of input; a literal NUL is rejected wherever it
// appears, so the sentinel cannot be mistaken for content.
fn (s &Scanner) peek() u8 {
	return if s.pos < s.src.len { s.src[s.pos] } else { 0 }
}

// need takes a fixed message so the hot path builds no strings.
fn (s &Scanner) need(ok bool, msg string) ! {
	if !ok {
		return error('${msg} at byte ${s.pos}')
	}
}

fn closer(object bool) u8 {
	return if object { `}` } else { `]` }
}
