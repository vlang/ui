module tui

import ui

// Bound escape tails and paste payloads so incomplete input cannot retain
// unbounded memory.
const max_escape = 128
const max_paste = 1 << 20
const paste_end = '\x1b[201~'.bytes()

// Modifier bits as terminals send them, minus 1: Kitty uses bit 8 for Super
// (KeyEvent.cmd); xterm assigns bit 8 to Meta on the same wire encoding, so
// both map to cmd here. Bit 64 (CapsLock) guides Kitty text synthesis. Kitty
// Hyper (16) and Meta (32) have no KeyEvent field, so a key holding them is
// dropped rather than reported as a different chord.
const mod_shift = 1
const mod_alt = 2
const mod_ctrl = 4
const mod_super = 8
const mod_caps_lock = 64
const mod_num_lock = 128
const mod_known = mod_shift | mod_alt | mod_ctrl | mod_super | mod_caps_lock | mod_num_lock

// Keypad maps for Kitty PUA keys and SS3 application keypad keys. Keypad
// separator (57416, ESC O l) and begin (57427 / CSI 1 E) have no ui.KeyCode
// and emit nothing.
const kitty_keypad_nav = [ui.KeyCode.left, .right, .up, .down, .page_up, .page_down, .home, .end,
	.insert, .delete]!
const kitty_keypad_text = ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9', '.', '/', '*', '-',
	'+', '', '=']!
const ss3_keypad_ops = [ui.KeyCode.kp_multiply, .kp_add, .invalid, .kp_subtract, .kp_decimal,
	.kp_divide]!
const us_shifted_chars = '!@#$%^&*()_+{}|:"<>?~'
const us_shifted_codes = [ui.KeyCode._1, ._2, ._3, ._4, ._5, ._6, ._7, ._8, ._9, ._0, .minus, .equal,
	.left_bracket, .right_bracket, .backslash, .semicolon, .apostrophe, .comma, .period, .slash,
	.grave_accent]!

pub enum InputKind {
	key   // a key that types nothing: Enter, arrows, F5, or any Ctrl/Alt/Cmd chord
	text  // printable text; key also names the physical key when it is known
	paste // the payload of one bracketed paste, verbatim
	reply // a terminal's answer to a capability probe
}

// InputEvent is one decoded unit of terminal input. Plain typing arrives as
// .text whether the terminal uses legacy bytes or the Kitty protocol.
pub struct InputEvent {
pub:
	kind  InputKind
	key   ui.KeyEvent
	text  string
	reply string
}

// KeyDecoder turns raw terminal input into InputEvents across arbitrary chunk splits.
// OSC, DCS, and APC control strings are out of scope because their prefixes
// also encode Alt+], Alt+Shift+P, and Alt+_. The urxvt Shift+tilde form with a
// $ suffix is out of scope because ECMA-48 uses $ as a CSI intermediate: the
// decoder reads such a key as an unfinished CSI and drops it together with the
// digits, spaces and punctuation typed after it, up to and including the next
// letter or other final byte. Legacy Alt+[ and Alt+Shift+O arrive as ESC [ and
// ESC O, which start a CSI or SS3 sequence, so the chord is never reported and
// the keys typed next become that sequence's parameters and final byte.
//
// ```v
// import ui.tui
//
// fn main() {
// 	mut decoder := tui.KeyDecoder{}
// 	decoder.feed('\x1b['.bytes())
// 	for event in decoder.feed('1;5A'.bytes()) {
// 		println(event.key_string()) // Prints ctrl+up.
// 	}
// }
// ```
pub struct KeyDecoder {
mut:
	pending     []u8 // incomplete tail from the previous feed, always < max_escape
	paste       []u8 // bracketed paste payload collected so far
	pasting     bool
	draining    bool // dropping the rest of an overlong CSI sequence
	x10_discard int  // remaining raw bytes to drop after CSI M (X10 mouse report)
}

// feed decodes bytes together with any tail left by the previous call. A lone
// trailing ESC stays pending until the next byte or flush_escape.
pub fn (mut d KeyDecoder) feed(bytes []u8) []InputEvent {
	mut data := []u8{cap: d.pending.len + bytes.len}
	data << d.pending
	data << bytes
	d.pending = []u8{}
	mut events := []InputEvent{}
	mut i := 0
	for i < data.len {
		n := if d.pasting { d.paste_step(data, i, mut events) } else { d.step(data, i, mut events) }
		if n == 0 {
			d.pending = data[i..].clone()
			break
		}
		i += n
	}
	return events
}

// flush_escape resolves a lone ESC as Escape after a read timeout. Partial
// CSI and SS3 stay pending so a timeout cannot turn their tails into keys.
pub fn (mut d KeyDecoder) flush_escape() []InputEvent {
	if d.pasting {
		return []InputEvent{}
	}
	if d.pending.len == 1 && d.pending[0] == 0x1b {
		d.pending = []u8{}
		return [key_input(.escape, 0, false)]
	}
	return []InputEvent{}
}

// in_paste lets readers defer normal key handling while a bracketed paste is incomplete.
pub fn (d &KeyDecoder) in_paste() bool {
	return d.pasting
}

// has_pending reports whether the decoder kept a partial escape or UTF-8 character for the next read.
pub fn (d &KeyDecoder) has_pending() bool {
	return d.pending.len > 0
}

// key_string formats a key or text event like ui desktop KeyFn strings ('cmd+shift+r').
// It takes &InputEvent so -ownership programs can still read the event afterwards.
pub fn (e &InputEvent) key_string() string {
	name := e.key.code.name()
	if e.kind !in [.key, .text] || name == '' {
		return ''
	}
	mut prefix := ''
	if e.key.cmd { prefix += 'cmd+' }
	if e.key.ctrl { prefix += 'ctrl+' }
	if e.key.alt { prefix += 'alt+' }
	if e.key.shift { prefix += 'shift+' }
	return prefix + name
}

fn (mut d KeyDecoder) step(data []u8, i int, mut events []InputEvent) int {
	b := data[i]
	if d.x10_discard > 0 {
		d.x10_discard--
		return 1
	}
	if d.draining {
		if b >= 0x20 && b <= 0x3f {
			return 1
		}
		d.draining = false
		if b >= 0x40 && b <= 0x7e {
			return 1
		}
	}
	if b == 0x1b {
		return d.escape(data, i, mut events)
	}
	if b >= 0x80 {
		return utf8_step(data, i, mut events)
	}
	code, mods := legacy_key(b)
	if b >= 0x20 && b < 0x7f {
		events << text_input(code, mods, false, b.ascii_str())
	} else {
		events << key_input(code, mods, false)
	}
	return 1
}

fn (mut d KeyDecoder) paste_step(data []u8, i int, mut events []InputEvent) int {
	rest := data.len - i
	if data[i] == 0x1b {
		if rest < paste_end.len && data[i..] == paste_end[..rest] {
			return 0
		}
		if rest >= paste_end.len && data[i..i + paste_end.len] == paste_end {
			mut text := d.paste.clone()
			if text.len >= max_paste {
				text = drop_cut_rune(text)
			}
			events << InputEvent{ kind: .paste, text: text.bytestr() }
			d.paste = []u8{}
			d.pasting = false
			return paste_end.len
		}
	}
	mut j := i + 1
	for j < data.len && data[j] != 0x1b {
		j++
	}
	room := max_paste - d.paste.len
	if room > 0 {
		d.paste << data[i..if j - i < room { j } else { i + room }]
	}
	return j - i
}

fn (mut d KeyDecoder) escape(data []u8, i int, mut events []InputEvent) int {
	if i + 1 >= data.len {
		return 0
	}
	next := data[i + 1]
	if next == `[` {
		return d.csi(data, i, mut events)
	}
	if next == `O` {
		return d.ss3(data, i, mut events)
	}
	if next == 0x1b || next >= 0x80 {
		events << key_input(.escape, 0, false)
		return 1
	}
	emit_alt(next, mut events)
	return 2
}

fn emit_alt(b u8, mut events []InputEvent) {
	mut code, mut mods := legacy_key(b)
	if code == .invalid {
		idx := us_shifted_chars.index_u8(b)
		if idx < 0 {
			return
		}
		code, mods = us_shifted_codes[idx], mod_shift
	}
	events << key_input(code, mods | mod_alt, false)
}

// ss3 decodes ESC O [mods] final: cursor keys, F1-F4, the application keypad,
// and the modifier number Konsole and xterm with modifyFunctionKeys: 0 put
// before the final byte (ESC O 5 P is Ctrl+F1). Parameter bytes that are not
// one number drop the key, and an interrupted sequence drops what came so far.
fn (mut d KeyDecoder) ss3(data []u8, i int, mut events []InputEvent) int {
	mut k := i + 2
	for k < data.len && data[k] >= 0x30 && data[k] <= 0x3f {
		k++
		if k - i >= max_escape {
			d.draining = true
			return k - i
		}
	}
	if k >= data.len {
		return 0
	}
	f := data[k]
	if f < 0x40 || f > 0x7e {
		return k - i
	}
	body := data[i + 2..k].bytestr()
	mods, _, ok := modifiers(body)
	code := ss3_code(f)
	if ok && (body == '' || is_ascii_digits(body)) && code != .invalid {
		events << keypad_input(code, mods)
	}
	return k - i + 1
}

// ss3_code maps an SS3 final byte. R is F3 here, since a cursor position
// report never uses SS3.
fn ss3_code(f u8) ui.KeyCode {
	return match f {
		`R` { .f3 }
		`I` { .tab }
		`M` { .kp_enter }
		`X` { .kp_equal }
		`j`...`o` { ss3_keypad_ops[f - `j`] }
		`p`...`y` { key_code(int(ui.KeyCode.kp_0) + int(f - `p`)) }
		else { letter_code(f) }
	}
}

// keypad_input gives a printable keypad key without a chord as .text, like
// the Kitty keypad keys, and any other key as .key.
fn keypad_input(code ui.KeyCode, mods int) InputEvent {
	n := int(code) - int(ui.KeyCode.kp_0)
	if n >= 0 && n < kitty_keypad_text.len && kitty_keypad_text[n] != ''
		&& mods & (mod_alt | mod_ctrl | mod_super) == 0 {
		return text_input(code, mods, false, kitty_keypad_text[n])
	}
	return key_input(code, mods, false)
}

// csi scans ECMA-48 CSI sequences, Linux console F1-F5 (ESC [ [ A..E),
// and X10 mouse reports (ESC [ M <3 bytes>).
fn (mut d KeyDecoder) csi(data []u8, i int, mut events []InputEvent) int {
	mut j := i + 2
	if j < data.len && data[j] == `[` {
		if j + 1 >= data.len {
			return 0
		}
		f := data[j + 1]
		if f < 0x20 || f > 0x7e {
			return 3
		}
		if f >= `A` && f <= `E` {
			events << key_input(key_code(int(ui.KeyCode.f1) + int(f - `A`)), 0, false)
		}
		return 4
	}
	for j < data.len && data[j] >= 0x20 && data[j] <= 0x3f {
		j++
		if j - i >= max_escape {
			d.draining = true
			return j - i
		}
	}
	if j >= data.len {
		return 0
	}
	f := data[j]
	if f < 0x40 || f > 0x7e {
		return j - i
	}
	body := data[i + 2..j].bytestr()
	if body == '' && f == `M` {
		d.x10_discard = 3
		return j - i + 1
	}
	d.dispatch(body, f, mut events)
	return j - i + 1
}

fn (mut d KeyDecoder) dispatch(body string, f u8, mut events []InputEvent) {
	if body.starts_with('?') || (f == `y` && body.ends_with('$')) {
		reply := match f {
			`u` {
				if is_ascii_digits(body[1..]) { 'kitty:' + body[1..] } else { '' }
			}
			`c` {
				if body.len > 1 && body[1..].split(';').all(is_ascii_digits(it)) {
					'da1:' + body[1..]
				} else {
					''
				}
			}
			`y` { mode_reply(body) }
			else { '' }
		}
		if reply != '' {
			events << InputEvent{ kind: .reply, reply: reply }
		}
		return
	}
	if f == `~` && body == '200' {
		d.pasting = true
		return
	}
	if f in [`^`, `@`] && is_ascii_digits(body) {
		code := tilde_code(body)
		if code != .invalid {
			events << key_input(code, if f == `^` { mod_ctrl } else { mod_ctrl | mod_shift }, false)
		}
		return
	}
	fields := body.split(';')
	if f == `u` {
		if fields.len > 3 {
			return
		}
		mods, event, ok := modifiers(if fields.len >= 2 { fields[1] } else { '' })
		if !ok || event == 3 {
			return
		}
		kitty_key(fields[0], mods, event == 2, if fields.len >= 3 { fields[2] } else { '' }, mut events)
		return
	}
	if fields.len > 2 {
		return
	}
	mods, event, ok := modifiers(if fields.len == 2 { fields[1] } else { '' })
	if !ok || event == 3 {
		return
	}
	if f == `~` {
		code := tilde_code(fields[0])
		if code != .invalid {
			events << key_input(code, mods, event == 2)
		}
		return
	}
	if fields[0] !in ['', '1'] {
		return
	}
	code := letter_code(f)
	if code != .invalid {
		events << key_input(code, if f == `Z` { mods | mod_shift } else { mods }, event == 2)
	}
}

// mode_reply formats a DECRQM answer (CSI [?] mode ; state $ y), preserving '?'
// for DEC private modes and requiring state in 0..4.
fn mode_reply(body string) string {
	if !body.ends_with('$') {
		return ''
	}
	priv := body.starts_with('?')
	parts := body[if priv { 1 } else { 0 }..body.len - 1].split(';')
	if parts.len != 2 || !is_ascii_digits(parts[0]) || parts[1].len != 1 || parts[1][0] < `0`
		|| parts[1][0] > `4` {
		return ''
	}
	return 'mode:' + if priv { '?' } else { '' } + '${parts[0]}:${parts[1]}'
}

fn is_ascii_digits(s string) bool {
	return s != '' && s.bytes().all(it >= `0` && it <= `9`)
}

// modifiers parses 'mods[:event]' (1 + bits; event 1 press, 2 repeat, 3 release)
// and rejects bits outside mod_known.
fn modifiers(field string) (int, int, bool) {
	if field == '' {
		return 0, 1, true
	}
	parts := field.split(':')
	if parts.len > 2 {
		return 0, 0, false
	}
	mut bits := 0
	if parts[0] != '' {
		if !is_ascii_digits(parts[0]) || parts[0].int() < 1 {
			return 0, 0, false
		}
		bits = parts[0].int() - 1
		if bits & ~mod_known != 0 {
			return 0, 0, false
		}
	}
	mut event := 1
	if parts.len == 2 {
		if !is_ascii_digits(parts[1]) || parts[1].int() !in [1, 2, 3] {
			return 0, 0, false
		}
		event = parts[1].int()
	}
	return bits, event, true
}

// kitty_key decodes CSI code[:shifted[:base]] ; mods[:event] [; text] u.
fn kitty_key(field string, mods int, repeat bool, assoc string, mut events []InputEvent) {
	parts := field.split(':')
	if parts.len > 3 || !is_ascii_digits(parts[0]) {
		return
	}
	cp := parts[0].int()
	shifted_str := if parts.len >= 2 { parts[1] } else { '' }
	base_str := if parts.len >= 3 { parts[2] } else { '' }
	// A shifted or base-layout key that is not a Unicode scalar value drops
	// the key instead of falling back to the primary one.
	if (shifted_str != '' && !is_scalar(shifted_str)) || (base_str != '' && !is_scalar(base_str)) {
		return
	}
	// Reject invalid primary code points even when a valid base-layout key is supplied.
	primary_code := kitty_code(cp)
	if cp != 0 && primary_code == .invalid && !is_text(cp) {
		return
	}
	mut code := if base_str != '' { kitty_code(base_str.int()) } else { ui.KeyCode.invalid }
	if code == .invalid {
		code = primary_code
	}
	if assoc != '' {
		text := decode_assoc_text(assoc)
		if text != '' {
			events << text_input(code, mods, repeat, text)
		}
		return
	}
	no_chord := mods & (mod_alt | mod_ctrl | mod_super) == 0
	if no_chord && cp >= 57399 && cp <= 57415 && cp != 57414 {
		events << text_input(code, mods, repeat, kitty_keypad_text[cp - 57399])
		return
	}
	if no_chord && is_text(cp) {
		shifted := if shifted_str != '' { shifted_str.int() } else { 0 }
		caps := mods & mod_caps_lock != 0
		if mods & mod_shift != 0 {
			if is_text(shifted) {
				events << text_input(code, mods, repeat, rune(shifted).str())
			} else if cp >= `a` && cp <= `z` {
				events << text_input(code, mods, repeat, rune(if caps { cp } else { cp - 32 }).str())
			} else if cp == ` ` {
				events << text_input(code, mods, repeat, ' ')
			} else if code != .invalid {
				// Shift on a non-letter without a reported alternate stays .key.
				events << key_input(code, mods, repeat)
			}
			return
		}
		ch := if caps && cp >= `a` && cp <= `z` { cp - 32 } else { cp }
		events << text_input(code, mods, repeat, rune(ch).str())
		return
	}
	if code != .invalid {
		events << key_input(code, mods, repeat)
	}
}

// Kitty associated text permits private-use code points and excludes controls.
fn decode_assoc_text(assoc string) string {
	mut out := []string{}
	for part in assoc.split(':') {
		if !is_ascii_digits(part) {
			return ''
		}
		cp := part.int()
		if cp < 0x20 || (cp >= 0x7f && cp <= 0x9f) || cp > 0x10ffff || (cp >= 0xd800 && cp <= 0xdfff) {
			return ''
		}
		out << rune(cp).str()
	}
	return out.join('')
}

// kitty_code maps a Kitty key number onto a KeyCode (including F13-F25, keypad,
// lock, and modifier PUA code points).
fn kitty_code(cp int) ui.KeyCode {
	return match cp {
		27 { .escape }
		13 { .enter }
		9 { .tab }
		8, 127 { .backspace }
		57358...57362 { key_code(int(ui.KeyCode.caps_lock) + cp - 57358) }
		57363 { .menu }
		57364...57388 { key_code(int(ui.KeyCode.f1) + cp - 57364) }
		57399...57415 { key_code(int(ui.KeyCode.kp_0) + cp - 57399) }
		57417...57426 { kitty_keypad_nav[cp - 57417] }
		57441...57444 { key_code(int(ui.KeyCode.left_shift) + cp - 57441) }
		57447...57450 { key_code(int(ui.KeyCode.right_shift) + cp - 57447) }
		else {
			if cp >= 0x20 && cp < 0x7f { ascii_code(u8(cp)) } else { .invalid }
		}
	}
}

// is_scalar reports whether s is a decimal Unicode scalar value: at most
// U+10FFFF and not a surrogate. V's int() clamps overlong numbers, so they fail.
fn is_scalar(s string) bool {
	if !is_ascii_digits(s) {
		return false
	}
	n := s.int()
	return n <= 0x10ffff && (n < 0xd800 || n > 0xdfff)
}

fn is_text(cp int) bool {
	return (cp >= 0x20 && cp < 0x7f) || (cp >= 0xa0 && cp < 0xd800)
		|| (cp > 0xf8ff && cp <= 0x10ffff)
}

fn tilde_code(param string) ui.KeyCode {
	if param == '' || param.len > 2 || param[0] == `0` || !is_ascii_digits(param) {
		return .invalid
	}
	n := param.int()
	return match n {
		1, 7 { .home }
		2 { .insert }
		3 { .delete }
		4, 8 { .end }
		5 { .page_up }
		6 { .page_down }
		11...15 { key_code(int(ui.KeyCode.f1) + n - 11) }
		17...21 { key_code(int(ui.KeyCode.f6) + n - 17) }
		23...24 { key_code(int(ui.KeyCode.f11) + n - 23) }
		else { .invalid }
	}
}

// letter_code omits R (F3) because CSI row ; col R is also a cursor position report.
fn letter_code(f u8) ui.KeyCode {
	return match f {
		`A` { .up }
		`B` { .down }
		`C` { .right }
		`D` { .left }
		`H` { .home }
		`F` { .end }
		`P` { .f1 }
		`Q` { .f2 }
		`S` { .f4 }
		`Z` { .tab }
		else { .invalid }
	}
}

fn legacy_key(b u8) (ui.KeyCode, int) {
	if b >= 0x20 && b < 0x7f {
		return ascii_code(b), if b >= `A` && b <= `Z` { mod_shift } else { 0 }
	}
	code := match b {
		0x0d, 0x0a { ui.KeyCode.enter }
		0x09 { ui.KeyCode.tab }
		0x08, 0x7f { ui.KeyCode.backspace }
		0x00 { ui.KeyCode.space }
		0x1c { ui.KeyCode.backslash }
		0x1d { ui.KeyCode.right_bracket }
		0x1e { ui.KeyCode._6 }
		0x1f { ui.KeyCode.slash }
		else { key_code(int(b) + 0x40) }
	}
	return code, if b < 0x20 && code !in [.enter, .tab, .backspace] { mod_ctrl } else { 0 }
}

fn ascii_code(c u8) ui.KeyCode {
	return match c {
		`a`...`z` { key_code(int(c) - 32) }
		`A`...`Z`, `0`...`9`, ` `, `'`, `,`, `-`, `.`, `/`, `;`, `=`, `[`, `\\`, `]`, `\`` {
			key_code(int(c))
		}
		else { .invalid }
	}
}

fn key_code(n int) ui.KeyCode {
	return unsafe { ui.KeyCode(n) }
}

fn key_event(code ui.KeyCode, mods int, repeat bool) ui.KeyEvent {
	return ui.KeyEvent{
		code:   code
		shift:  mods & mod_shift != 0
		alt:    mods & mod_alt != 0
		ctrl:   mods & mod_ctrl != 0
		cmd:    mods & mod_super != 0
		repeat: repeat
	}
}

fn key_input(code ui.KeyCode, mods int, repeat bool) InputEvent {
	return InputEvent{ kind: .key, key: key_event(code, mods, repeat) }
}

fn text_input(code ui.KeyCode, mods int, repeat bool, text string) InputEvent {
	return InputEvent{ kind: .text, key: key_event(code, mods, repeat), text: text }
}

fn utf8_step(data []u8, i int, mut events []InputEvent) int {
	n := utf8_len(data[i])
	if n < 2 {
		return 1
	}
	for k in 1 .. n {
		if i + k >= data.len {
			return 0
		}
		mut lo, mut hi := u8(0x80), u8(0xbf)
		if k == 1 {
			match data[i] {
				0xe0 { lo = 0xa0 }
				0xed { hi = 0x9f }
				0xf0 { lo = 0x90 }
				0xf4 { hi = 0x8f }
				else {}
			}
		}
		if data[i + k] < lo || data[i + k] > hi {
			return 1
		}
	}
	events << InputEvent{ kind: .text, text: data[i..i + n].bytestr() }
	return n
}

fn utf8_len(b u8) int {
	return match b {
		0x00...0x7f { 1 }
		0xc2...0xdf { 2 }
		0xe0...0xef { 3 }
		0xf0...0xf4 { 4 }
		else { 0 }
	}
}

fn drop_cut_rune(b []u8) []u8 {
	for back := 1; back <= 3 && back <= b.len; back++ {
		c := b[b.len - back]
		if c & 0xc0 != 0x80 {
			return if utf8_len(c) > back { b[..b.len - back] } else { b }
		}
	}
	return b
}
