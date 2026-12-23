module tui

// show renders events compactly so each test reads as input -> expected output.
fn show(events []InputEvent) []string {
	return events.map(fn (e InputEvent) string {
		return match e.kind {
			.key { 'key:' + e.key_string() + if e.key.repeat { '*' } else { '' } }
			.text { 'text:' + e.text + '/' + e.key_string() + if e.key.repeat { '*' } else { '' } }
			.paste { 'paste:' + e.text }
			.reply { 'reply:' + e.reply }
		}
	})
}

// decode feeds input whole, then one byte at a time and split at every byte,
// and checks that all three give the same events.
fn decode(input string) []string {
	bytes := input.bytes()
	mut d := KeyDecoder{}
	whole := show(d.feed(bytes))
	assert decode_bytewise(bytes) == whole
	for cut in 0 .. bytes.len + 1 {
		mut split := KeyDecoder{}
		mut events := split.feed(bytes[..cut])
		events << split.feed(bytes[cut..])
		assert show(events) == whole, 'cut at ${cut}'
	}
	return whole
}

fn decode_bytewise(input []u8) []string {
	mut d := KeyDecoder{}
	mut events := []InputEvent{}
	for b in input {
		events << d.feed([b])
		assert d.pending.len < max_escape
	}
	return show(events)
}

fn test_legacy_control_bytes() {
	assert decode('\r\n\t\x7f\x08') == ['key:enter', 'key:enter', 'key:tab', 'key:backspace',
		'key:backspace']
	assert decode('\x01\x03\x1a') == ['key:ctrl+a', 'key:ctrl+c', 'key:ctrl+z']
	assert decode('\x00\x1c\x1d\x1f') == ['key:ctrl+space', 'key:ctrl+\\', 'key:ctrl+]', 'key:ctrl+/']
}

fn test_printable_ascii_is_text_with_its_physical_key() {
	assert decode('aZ1 ;!') == ['text:a/a', 'text:Z/shift+z', 'text:1/1', 'text: /space', 'text:;/;',
		'text:!/']
}

fn test_utf8_text_split_at_every_byte() {
	input := 'é€😀'
	assert decode(input) == ['text:é/', 'text:€/', 'text:😀/']
	assert decode_bytewise(input.bytes()) == ['text:é/', 'text:€/', 'text:😀/']
}

fn test_invalid_utf8_skips_only_bad_bytes() {
	// lone continuation, overlong 2- and 3-byte forms, a surrogate, a lead past
	// U+10FFFF, and a 3-byte lead cut short by ASCII
	input := [u8(0x80), `a`, 0xc0, 0x80, `b`, 0xe0, 0x80, 0x80, `c`, 0xed, 0xa0, 0x80, `d`, 0xf5,
		0x80, 0x80, 0x80, `e`, 0xe2, 0x82, `f`]
	want := ['text:a/a', 'text:b/b', 'text:c/c', 'text:d/d', 'text:e/e', 'text:f/f']
	mut d := KeyDecoder{}
	got := show(d.feed(input))
	assert got == want
	assert !d.has_pending()
	assert decode_bytewise(input) == want
}

fn test_lone_escape_waits_for_flush() {
	mut d := KeyDecoder{}
	ev0 := d.feed([u8(0x1b)])
	assert ev0.len == 0
	assert d.has_pending()
	flushed := d.flush_escape()
	assert show(flushed) == ['key:escape']
	assert !d.has_pending()
	again := d.flush_escape()
	assert again.len == 0
}

fn test_escape_completed_by_the_next_read() {
	mut d := KeyDecoder{}
	ev0 := d.feed([u8(0x1b)])
	assert ev0.len == 0
	ev1 := d.feed('[A'.bytes())
	assert show(ev1) == ['key:up']
	ev2 := d.feed('\x1b['.bytes())
	assert ev2.len == 0
	// flush only resolves a lone ESC, never a sequence already under way
	flushed := d.flush_escape()
	assert flushed.len == 0
	ev3 := d.feed('1;5C'.bytes())
	assert show(ev3) == ['key:ctrl+right']
}

fn test_double_escape() {
	mut d := KeyDecoder{}
	ev1 := d.feed('\x1b\x1b'.bytes())
	assert show(ev1) == ['key:escape']
	ev2 := d.flush_escape()
	assert show(ev2) == ['key:escape']
	ev3 := d.feed('\x1b\x1b[B'.bytes())
	assert show(ev3) == ['key:escape', 'key:down']
}

fn test_alt_keys() {
	assert decode('\x1ba\x1bb\x1bf\x1bA\x1b!') == ['key:alt+a', 'key:alt+b', 'key:alt+f',
		'key:alt+shift+a', 'key:alt+shift+1']
	assert decode('\x1b\x7f\x1b\r\x1b\x01') == ['key:alt+backspace', 'key:alt+enter', 'key:ctrl+alt+a']
	// Alt with non-ASCII text reports Escape, then the text
	assert decode('\x1bé') == ['key:escape', 'text:é/']
}

fn test_xterm_csi_ss3_linux_console_and_urxvt_keys() {
	assert decode('\x1b[A\x1b[B\x1b[C\x1b[D\x1b[H\x1b[F\x1b[Z') == ['key:up', 'key:down', 'key:right',
		'key:left', 'key:home', 'key:end', 'key:shift+tab']
	assert decode('\x1b[1;2A\x1b[1;3B\x1b[1;5C\x1b[1;8D\x1b[1;9H\x1b[1;6F') == [
		'key:shift+up',
		'key:alt+down',
		'key:ctrl+right',
		'key:ctrl+alt+shift+left',
		'key:cmd+home',
		'key:ctrl+shift+end',
	]
	assert decode('\x1bOA\x1bOD\x1bOH\x1bOF\x1bOP\x1bOQ\x1bOR\x1bOS') == ['key:up', 'key:left',
		'key:home', 'key:end', 'key:f1', 'key:f2', 'key:f3', 'key:f4']
	assert decode('\x1b[1;2P\x1b[1;5S') == ['key:shift+f1', 'key:ctrl+f4']
	// Linux console F1-F5
	assert decode('\x1b[[A\x1b[[E') == ['key:f1', 'key:f5']
	assert decode_bytewise('\x1b[[A\x1b[[E'.bytes()) == ['key:f1', 'key:f5']
	// urxvt Ctrl (^) and Ctrl+Shift (@) use final bytes that cannot extend a CSI.
	assert decode('\x1b[5^\x1b[6@') == ['key:ctrl+page_up', 'key:ctrl+shift+page_down']
}

fn test_ss3_modifiers_and_application_keypad() {
	// terminfo konsole, vte-2007, xterm-xfree86 and xterm+pcf0: kf13=\EO2P, kf25=\EO5P
	assert decode('\x1bO2P\x1bO5Q\x1bO3R\x1bO6Sx') == ['key:shift+f1', 'key:ctrl+f2', 'key:alt+f3',
		'key:ctrl+shift+f4', 'text:x/x']
	assert decode('\x1bO5A\x1bO9D') == ['key:ctrl+up', 'key:cmd+left']
	// smkx keypad: Enter, digits, operators and =; the separator (l) has no KeyCode
	assert decode('\x1bOM\x1bOp\x1bOy\x1bOj\x1bOk\x1bOl\x1bOm\x1bOn\x1bOo\x1bOX') == [
		'key:enter',
		'text:0/0',
		'text:9/9',
		'text:*/*',
		'text:+/+',
		'text:-/-',
		'text:./.',
		'text:///',
		'text:=/=',
	]
	assert decode('\x1bO5p\x1bO2M\x1bO2p') == ['key:ctrl+0', 'key:shift+enter', 'text:0/shift+0']
	// keypad Tab is ESC O I; keypad Space (ESC O SP) drops ESC O and types the space
	assert decode('\x1bOI\x1bO2I\x1bO x') == ['key:tab', 'key:shift+tab', 'text: /space', 'text:x/x']
	// legacy Alt+Shift+O is ESC O, so the keys typed next become its parameters and final byte
	assert decode('\x1bO2024\r') == ['key:enter']
	assert decode('\x1bOyes') == ['text:9/9', 'text:e/e', 'text:s/s']
	assert decode('\x1bO5x') == ['key:ctrl+8']
	// modifier 0, Hyper, a second parameter, an event field and an interrupted number drop
	// only themselves
	assert decode('\x1bO0P\x1bO17P\x1bO1;5P\x1bO5:2P\x1bO5\x1b[A\x1bO2\x01') == [
		'key:up',
		'key:ctrl+a',
	]
	mut long := '\x1bO'.bytes()
	long << []u8{len: 300, init: `5`}
	long << 'Px'.bytes()
	assert decode(long.bytestr()) == ['text:x/x']
}

fn test_tilde_keys() {
	assert decode('\x1b[1~\x1b[2~\x1b[3~\x1b[4~\x1b[5~\x1b[6~\x1b[7~\x1b[8~') == [
		'key:home',
		'key:insert',
		'key:forward_delete',
		'key:end',
		'key:page_up',
		'key:page_down',
		'key:home',
		'key:end',
	]
	assert decode('\x1b[11~\x1b[13~\x1b[15~\x1b[17~\x1b[21~\x1b[23~\x1b[24~') == [
		'key:f1',
		'key:f3',
		'key:f5',
		'key:f6',
		'key:f10',
		'key:f11',
		'key:f12',
	]
	assert decode('\x1b[3;5~\x1b[5;2~\x1b[15;3~') == ['key:ctrl+forward_delete', 'key:shift+page_up',
		'key:alt+f5']
}

fn test_unknown_and_unsupported_terminal_reports_emit_nothing() {
	assert decode('\x1b[99~x') == ['text:x/x']
	assert decode('\x1b[2J\x1b[12;40R\x1b[<0;5;5Mx') == ['text:x/x']
	assert decode('\x1bOzy') == ['text:y/y']
	assert decode('\x1b[201~z') == ['text:z/z']
	// Private CSI params, DECRQM requests ($ p), unknown $ sequences, and parameterized paste start
	assert decode('\x1b[>1;5A\x1b[97;1;>65u\x1b[99$yx\x1b[3$px\x1b[200;5~a\x1b[201~') == [
		'text:x/x',
		'text:x/x',
		'text:a/a',
	]
	assert decode_bytewise('\x1b[99$yx\x1b[3$px'.bytes()) == ['text:x/x', 'text:x/x']
	// X10 mouse (CSI M + 3 payload bytes), including split across reads
	assert decode('\x1b[M !!\x1b[M`!!x') == ['text:x/x']
	assert decode_bytewise('\x1b[M !!x'.bytes()) == ['text:x/x']
}

fn test_legacy_alt_keys_emit_as_soon_as_the_second_byte_arrives() {
	// BEL and ST-like tails must remain ordinary input after these Alt chords.
	for pair, want in {
		'\x1b]': 'key:alt+]'
		'\x1bP': 'key:alt+shift+p'
		'\x1b_': 'key:alt+shift+-'
	} {
		mut d := KeyDecoder{}
		first := d.feed(pair[..1].bytes())
		assert first.len == 0
		second := show(d.feed(pair[1..].bytes()))
		assert second == [want]
		assert !d.has_pending()
		flushed := d.flush_escape()
		assert flushed.len == 0
		tail := show(d.feed('x\x07\x1b\\'.bytes()))
		assert tail == ['text:x/x', 'key:ctrl+g', 'key:alt+\\']

		input := (pair + 'x\x07\x1b\\').bytes()
		expected := [want, 'text:x/x', 'key:ctrl+g', 'key:alt+\\']
		assert decode_bytewise(input) == expected
		for cut in 0 .. input.len + 1 {
			mut split := KeyDecoder{}
			mut events := split.feed(input[..cut])
			events << split.feed(input[cut..])
			assert show(events) == expected, 'cut at ${cut}'
			assert !split.has_pending()
		}
	}
}

fn test_dollar_intermediate_stays_pending_across_timeouts() {
	// A timeout after the intermediate must preserve the CSI for its final byte.
	for sequence, want in {
		'\x1b[3$p':    ['text:x/x']
		'\x1b[99$y':   ['text:x/x']
		'\x1b[12;1$y': ['reply:mode:12:1', 'text:x/x']
	} {
		input := (sequence + 'x').bytes()
		for cut in 0 .. input.len + 1 {
			mut d := KeyDecoder{}
			mut events := d.feed(input[..cut])
			if cut != 1 {
				flushed := d.flush_escape()
				assert flushed.len == 0
				assert d.has_pending() == (cut >= 2 && cut < sequence.len)
			}
			events << d.feed(input[cut..])
			assert show(events) == want, 'cut at ${cut}'
			assert !d.has_pending()
		}
	}
}

fn test_interrupted_csi_is_dropped() {
	assert decode('\x1b[1;\x1b[B') == ['key:down']
	assert decode('\x1b[12\x01') == ['key:ctrl+a']
	assert decode('\x1bO\x1b[A') == ['key:up']
	assert decode('\x1b[[\x1b[A') == ['key:up']
	assert decode_bytewise('\x1b[[\x1b[A'.bytes()) == ['key:up']
}

fn test_overlong_csi_is_drained_and_bounded() {
	mut long := '\x1b['.bytes()
	for _ in 0 .. 1000 {
		long << `9`
	}
	long << 'Ax'.bytes()
	assert decode(long.bytestr()) == ['text:x/x']
	assert decode_bytewise(long) == ['text:x/x']
	// an ESC ends the drain and starts a fresh sequence
	mut cut := long[..500].clone()
	cut << '\x1b[Cy'.bytes()
	assert decode(cut.bytestr()) == ['key:right', 'text:y/y']
}

fn test_kitty_keys() {
	assert decode('\x1b[27u\x1b[13u\x1b[9u\x1b[127u') == ['key:escape', 'key:enter', 'key:tab',
		'key:backspace']
	assert decode('\x1b[13;2u\x1b[97;5u\x1b[97;6u\x1b[97;3u\x1b[97;9u') == [
		'key:shift+enter',
		'key:ctrl+a',
		'key:ctrl+shift+a',
		'key:alt+a',
		'key:cmd+a',
	]
	// caps lock and num lock bits do not leak into the modifiers on chords
	assert decode('\x1b[97;69u\x1b[97;133u') == ['key:ctrl+a', 'key:ctrl+a']
}

fn test_kitty_event_types() {
	assert decode('\x1b[97;5:1u\x1b[97;5:2u\x1b[97;5:3u\x1b[97;5:4u') == ['key:ctrl+a', 'key:ctrl+a*']
	assert decode('\x1b[1;1:2A\x1b[1;1:3A\x1b[3;5:2~') == ['key:up*', 'key:ctrl+forward_delete*']
}

fn test_kitty_printable_caps_assoc_and_base_layout() {
	assert decode('\x1b[97u\x1b[97;2u\x1b[32u') == ['text:a/a', 'text:A/shift+a', 'text: /space']
	// CapsLock on (bit 64 -> 65), CapsLock + Shift (66), and associated text (flag 16)
	// Associated text applies even on chords and accepts PUA Unicode scalars; invalid surrogates emit nothing.
	assert decode('\x1b[97;65u\x1b[97;66u\x1b[97;65;65u\x1b[0;;229u\x1b[97;7;229u\x1b[0;;63743u\x1b[97;1;55296u') == [
		'text:A/a',
		'text:a/shift+a',
		'text:A/a',
		'text:å/',
		'text:å/ctrl+alt+a',
		'text:\uf8ff/',
	]
	// reported shifted key emits text; Shift+Space emits space; Shift on other non-letters stays .key
	assert decode('\x1b[49:33;2u\x1b[97:65;2u\x1b[32;2u\x1b[49;2u') == [
		'text:!/shift+1',
		'text:A/shift+a',
		'text: /shift+space',
		'key:shift+1',
	]
	assert decode('\x1b[97;1:2u') == ['text:a/a*']
	// a non-US layout: the text follows the layout, the code the physical key
	assert decode('\x1b[1092::97u\x1b[1092::97;5u\x1b[1092u') == ['text:ф/a', 'key:ctrl+a', 'text:ф/']
	// Shift on a non-ASCII letter types nothing: only a reported base-layout key gives a key event
	assert decode('\x1b[1092;2u\x1b[1092::97;2u') == ['key:shift+a']
}

fn test_kitty_associated_text_rejects_control_characters() {
	for cp in 0x7f .. 0xa0 {
		// One control scalar invalidates the entire associated-text field.
		input := '\x1b[97;1;65:${cp}:66ux'
		assert decode(input) == ['text:x/x'], 'accepted control scalar ${cp}'
		assert decode_bytewise(input.bytes()) == ['text:x/x']
	}
	assert decode('\x1b[97;1;31u\x1b[97;1;1114112u') == []string{}
	assert decode('\x1b[97;1;32:126:160u') == ['text: ~${rune(0xa0).str()}/a']
}

fn test_kitty_functional_keys() {
	// Keypad digits and operators emit .text with their physical key; kp_enter is .key
	assert decode('\x1b[57399;129u\x1b[57408u\x1b[57409u\x1b[57414u\x1b[57415u') == [
		'text:0/0',
		'text:9/9',
		'text:./.',
		'key:enter',
		'text:=/=',
	]
	assert decode('\x1b[57417u\x1b[57421u\x1b[57426u') == ['key:left', 'key:page_up',
		'key:forward_delete']
	assert decode('\x1b[57376u\x1b[57388u\x1b[57358u\x1b[57362u\x1b[57363u') == [
		'key:f13',
		'key:f25',
		'key:caps_lock',
		'key:pause',
		'key:menu',
	]
	assert decode('\x1b[57441u\x1b[57444u\x1b[57447u\x1b[57450;9u') == [
		'key:left_shift',
		'key:left_super',
		'key:right_shift',
		'key:cmd+right_super',
	]
}

fn test_kitty_rejects_invalid_code_points() {
	assert decode('\x1b[55296u\x1b[55296::97;5u\x1b[57343;5u\x1b[1114112u\x1b[-5u\x1b[0u\x1b[57345u\x1b[57416u') == []string{}
	// a shifted or base-layout key that is a surrogate or past U+10FFFF drops the key
	assert decode('\x1b[97:55296;2u\x1b[97::1114112;5u\x1b[97:1114112;2u\x1b[97::57343u\x1b[4294967393u') == []string{}
}

fn test_unsupported_modifier_bits_drop_the_key() {
	// Hyper (17), Meta (33), Ctrl+Meta (37) and bits past NumLock have no KeyEvent field.
	assert decode('\x1b[97;17u\x1b[97;33u\x1b[97;37u\x1b[97;257u\x1b[1;17A\x1b[1;33A\x1b[3;17~\x1b[97;99999999999u') == []string{}
	// CapsLock with NumLock still gives text, and event type 1 is a press
	assert decode('\x1b[97;193u\x1b[97;1:1u') == ['text:A/a', 'text:a/a']
}

fn test_probe_replies() {
	assert decode('\x1b[?1u\x1b[?62;22c\x1b[?2026;2$y\x1b[?2004;0$y\x1b[12;1$y') == [
		'reply:kitty:1',
		'reply:da1:62;22',
		'reply:mode:?2026:2',
		'reply:mode:?2004:0',
		'reply:mode:12:1',
	]
	// Malformed capability replies (missing $, multi-param kitty, invalid DA1, state > 4)
	assert decode('\x1b[?2026$y\x1b[?2026;2y\x1b[?2026;20y\x1b[?2004;9$y\x1b[?1;2u\x1b[?62$c\x1b[?u\x1b[?c\x1b[?1Ax') == [
		'text:x/x',
	]
}

fn test_bracketed_paste_is_verbatim() {
	input := 'a\x1b[200~line 1\r\nline 2\x01\x1b[A\x1bé\x1b[201~b'
	want := ['text:a/a', 'paste:line 1\r\nline 2\x01\x1b[A\x1bé', 'text:b/b']
	assert decode(input) == want
	assert decode_bytewise(input.bytes()) == want
	assert decode('\x1b[200~\x1b[201~') == ['paste:']
}

fn test_paste_state() {
	mut d := KeyDecoder{}
	ev0 := d.feed('\x1b[200~abc\x1b[20'.bytes())
	assert ev0.len == 0
	assert d.in_paste()
	assert d.has_pending()
	mid_marker := d.flush_escape()
	assert mid_marker.len == 0
	// not the end marker after all: the bytes belong to the paste
	ev1 := d.feed('0~def\x1b'.bytes())
	assert ev1.len == 0
	// a read timeout inside a paste keeps the ESC that may start the end marker
	lone_esc := d.flush_escape()
	assert lone_esc.len == 0
	ev2 := d.feed('[201~'.bytes())
	assert show(ev2) == ['paste:abc\x1b[200~def']
	assert !d.in_paste()
	assert !d.has_pending()
	// the next paste starts empty
	ev3 := d.feed('\x1b[200~g\x1b[201~'.bytes())
	assert show(ev3) == ['paste:g']
}

fn test_paste_end_marker_split_at_every_point() {
	input := '\x1b[200~xy\x1b[201~z'.bytes()
	for cut in 0 .. input.len + 1 {
		mut d := KeyDecoder{}
		mut events := d.feed(input[..cut])
		events << d.feed(input[cut..])
		assert show(events) == ['paste:xy', 'text:z/z'], 'cut at ${cut}'
	}
}

fn test_oversized_paste_is_clamped() {
	mut d := KeyDecoder{}
	d.feed('\x1b[200~'.bytes())
	chunk := []u8{len: 4096, init: `a`}
	for _ in 0 .. (max_paste / chunk.len) + 4 {
		ev := d.feed(chunk)
		assert ev.len == 0
		assert d.paste.len <= max_paste
	}
	events := d.feed('\x1b[201~q'.bytes())
	assert events.len == 2
	assert events[0].kind == .paste
	assert events[0].text.len == max_paste
	assert show([events[1]]) == ['text:q/q']
}

fn test_clamped_paste_never_ends_mid_character() {
	mut d := KeyDecoder{}
	mut input := '\x1b[200~'.bytes()
	input << []u8{len: max_paste - 1, init: `a`}
	input << 'é\x1b[201~'.bytes()
	events := d.feed(input)
	assert events.len == 1
	assert events[0].text.len == max_paste - 1
	assert events[0].text.ends_with('a')
}

fn test_split_points_do_not_change_events() {
	input := 'h\x1b[1;5A\x1bOPé\x1b[57399u\x1bx\x1b[200~p\x1b[201~\x1b[?1u😀\x1b[3~\x1b[97;5:2u\r'.bytes()
	whole := decode(input.bytestr())
	assert whole.len == 12
	assert decode_bytewise(input) == whole
	for cut in 0 .. input.len + 1 {
		mut d := KeyDecoder{}
		mut events := d.feed(input[..cut])
		events << d.feed(input[cut..])
		assert show(events) == whole, 'cut at ${cut}'
	}
}

fn test_key_string_is_empty_for_non_keys() {
	assert InputEvent{
		kind: .paste
		text: 'a'
	}.key_string() == ''
	assert InputEvent{
		kind:  .reply
		reply: 'kitty:1'
	}.key_string() == ''
}

fn test_interrupted_linux_csi_preserves_del_and_utf8() {
	input := '\x1b[[A\x1b[[\x7f\x1b[[éx'
	want := ['key:f1', 'key:backspace', 'text:é/', 'text:x/x']
	assert decode(input) == want
	assert decode_bytewise(input.bytes()) == want
	bytes := input.bytes()
	for cut in 0 .. bytes.len + 1 {
		mut d := KeyDecoder{}
		mut events := d.feed(bytes[..cut])
		events << d.feed(bytes[cut..])
		assert show(events) == want, 'cut at ${cut}'
		assert !d.has_pending()
	}
}
