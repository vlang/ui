module shortcuts

struct StrokeBuffer {
mut:
	strokes []Stroke
}

fn test_parse_stroke_and_platform_primary() {
	mac_save := parse_stroke('primary+s', .macos)!
	assert mac_save == Stroke{
		cmd: true
		key: 's'
	}
	assert mac_save.canonical() == 'cmd+s'
	assert mac_save.display(.macos) == '⌘S'
	assert mac_save.display(.windows) == 'Meta+S'

	for p in [Platform.windows, .linux, .web] {
		s := parse_stroke('PRIMARY+Shift+P', p)!
		assert s == Stroke{
			ctrl:  true
			shift: true
			key:   'p'
		}
		assert s.canonical() == 'ctrl+shift+p'
		assert s.display(p) == 'Ctrl+Shift+P'
		assert s.display(.macos) == '⌃⇧P'
	}

	// Modifier aliases, canonical modifier ordering, and key aliases.
	all_mods := parse_stroke('Super+Option+Control+Shift+Return', .linux)!
	assert all_mods == Stroke{
		ctrl:  true
		alt:   true
		shift: true
		cmd:   true
		key:   'enter'
	}
	assert all_mods.canonical() == 'ctrl+alt+shift+cmd+enter'
	assert all_mods.display(.macos) == '⌃⌥⇧⌘Enter'
	assert all_mods.display(.linux) == 'Ctrl+Alt+Shift+Meta+Enter'

	// Literal '+' key and named punctuation/function keys.
	plus_only := parse_stroke('+', .macos)!
	assert plus_only == Stroke{
		key: '+'
	}
	// ui.parse_menu_shortcut reads '++' as the '+' key without modifiers, and 'plus' as a key
	// named plus that no key press produces, so the canonical form is '++'.
	assert plus_only.canonical() == '++'
	assert parse_stroke(plus_only.canonical(), .macos)! == plus_only
	assert parse_stroke('++', .linux)! == plus_only && parse_stroke('plus', .web)! == plus_only
	assert plus_only.display(.macos) == '+' && plus_only.display(.windows) == '+'
	assert parse_chord('g +', .macos)!.canonical() == 'g ++'
	assert parse_chord('g plus', .macos)! == parse_chord('g +', .macos)!
	assert parse_chord('g ++', .macos)! == parse_chord('g +', .macos)!
	assert parse_chord('++ ++', .macos)!.canonical() == '++ ++'

	cmd_plus := parse_stroke('primary++', .macos)!
	assert cmd_plus == Stroke{
		cmd: true
		key: '+'
	}
	assert cmd_plus.canonical() == 'cmd++'
	assert cmd_plus.display(.macos) == '⌘+'
	assert parse_stroke(cmd_plus.canonical(), .macos)! == cmd_plus

	shift_plus := parse_stroke('ctrl+shift++', .windows)!
	assert shift_plus == Stroke{
		ctrl:  true
		shift: true
		key:   '+'
	}
	assert shift_plus.canonical() == 'ctrl+shift++'
	assert parse_stroke('ctrl+plus', .windows)! == Stroke{
		ctrl: true
		key:  '+'
	}

	assert parse_stroke('opt+comma', .macos)!.canonical() == 'alt+,'
	assert parse_stroke('alt+period', .linux)!.canonical() == 'alt+.'
	assert parse_stroke('cmd+slash', .macos)!.canonical() == 'cmd+/'
	assert parse_stroke('ctrl+backslash', .linux)!.canonical() == 'ctrl+\\'
	assert parse_stroke('cmd+minus', .macos)!.canonical() == 'cmd+-'
	assert parse_stroke('cmd+equal', .macos)!.canonical() == 'cmd+='
	assert parse_stroke('cmd+`', .macos)!.canonical() == 'cmd+`'
	assert parse_stroke('esc', .macos)!.display(.macos) == 'Esc'
	assert parse_stroke('spacebar', .macos)!.display(.linux) == 'Space'
	assert parse_stroke('del', .macos)!.display(.macos) == 'Del'
	assert parse_stroke('ins', .linux)!.display(.linux) == 'Ins'
	assert parse_stroke('page_up', .linux)!.display(.linux) == 'PgUp'
	assert parse_stroke('page_down', .linux)!.display(.linux) == 'PgDn'
	assert parse_stroke('left', .macos)!.display(.macos) == '←'
	assert parse_stroke('right', .macos)!.display(.macos) == '→'
	assert parse_stroke('up', .macos)!.display(.macos) == '↑'
	assert parse_stroke('down', .macos)!.display(.macos) == '↓'
	assert parse_stroke('f1', .macos)!.display(.macos) == 'F1'
	assert parse_stroke('f24', .windows)!.display(.windows) == 'F24'
	assert parse_stroke('0', .linux)!.canonical() == '0'
	assert parse_stroke('9', .linux)!.canonical() == '9'
}

// These are the names ui.KeyCode.name() and ui's key handlers report for named keys.
fn test_ui_key_names_resolve_bindings() {
	for name in ['enter', 'escape', 'tab', 'space', 'backspace', 'insert', 'home', 'end', 'page_up',
		'page_down', 'up', 'down', 'left', 'right'] {
		assert parse_stroke('cmd+${name}', .macos)!.canonical() == 'cmd+${name}'
	}
	for chord, pressed in {
		'primary+delete':   'forward_delete'
		'primary+pageup':   'page_up'
		'primary+pagedown': 'page_down'
	} {
		mut km := new_keymap(.macos)
		km.bind(Binding{ id: 'test', command: 'test', chord: chord })!
		assert km.resolve([Stroke{ cmd: true, key: pressed }], []).status == .matched
		assert km.resolve([parse_stroke('cmd+${pressed}', .macos)!], []).status == .matched
	}
	assert parse_stroke('cmd+pageup', .macos)!.canonical() == 'cmd+page_up'
	assert parse_stroke('cmd+pagedown', .macos)!.canonical() == 'cmd+page_down'
}

fn test_parse_stroke_and_chord_validation_rejects_bad_input() {
	bad_strokes := [
		'',
		' ',
		'cmd+s ',
		' cmd+s',
		'cmd+\t+s',
		'cmd+\n+s',
		'+++',
		'++++',
		'cmd+++',
		'cmd+a++',
		'cmd++a',
		'+a',
		'cmd+',
		'cmd+shift',
		'unknown+a',
		'cmd+unknownkey',
		'ctrl+ctrl+a',
		'alt+opt+a',
		'cmd+meta+a',
		'shift+shift+a',
		'primary+cmd+s', // duplicate cmd on macos
		'f0',
		'f01',
		'f25',
		'f1a',
		'cmd+\x00',
		'cmd+\x7f',
		'cmd+\xc2\x85',
		'cmd+\xff',
		'a'.repeat(max_chord_bytes + 1),
	]
	for bad in bad_strokes {
		if _ := parse_stroke(bad, .macos) {
			assert false, 'expected parse_stroke to reject ${bad.bytes()}'
		}
	}

	// primary+ctrl+s is valid on macOS (cmd+ctrl+s) but duplicate ctrl on Linux/Windows/Web.
	mac_pc := parse_stroke('primary+ctrl+s', .macos)!
	assert mac_pc.canonical() == 'ctrl+cmd+s'
	for p in [Platform.windows, .linux, .web] {
		if _ := parse_stroke('primary+ctrl+s', p) {
			assert false, 'expected duplicate ctrl rejection on ${p}'
		}
	}

	// Multi-key chord parsing and stroke cap (1..4).
	four := parse_chord('primary+k  primary+1 primary+2 primary+3', .macos)!
	assert four.strokes.len == 4
	assert four.canonical() == 'cmd+k cmd+1 cmd+2 cmd+3'
	assert four.display(.macos) == '⌘K ⌘1 ⌘2 ⌘3'
	assert four.display(.windows) == 'Meta+K Meta+1 Meta+2 Meta+3'

	for bad_chord in ['', '   ', 'cmd+k\tcmd+s', 'cmd+k\ncmd+s', 'a b c d e', 'a \xc2\x80', 'a \xff',
		'a'.repeat(max_chord_bytes + 1), ' '.repeat(max_chord_bytes) + 'a'] {
		if _ := parse_chord(bad_chord, .macos) {
			assert false, 'expected parse_chord to reject ${bad_chord.bytes()}'
		}
	}

	// Unicode White_Space (NBSP, Ogham, EM space, line/para sep, narrow NBSP, MMSP, ideographic) rejected.
	for ws in ['\xc2\xa0', '\xe1\x9a\x80', '\xe2\x80\x83', '\xe2\x80\xa8', '\xe2\x80\xaf', '\xe2\x81\x9f',
		'\xe3\x80\x80'] {
		if _ := parse_stroke('a${ws}', .macos) {
			assert false, 'expected parse_stroke to reject Unicode whitespace ${ws.bytes()}'
		}
		if _ := parse_chord('a${ws}b', .macos) {
			assert false, 'expected parse_chord to reject Unicode whitespace ${ws.bytes()}'
		}
		for bad_b in [Binding{
			id:      'a${ws}b'
			command: 'x'
			chord:   'a'
		}, Binding{
			id:      'x'
			command: 'a${ws}b'
			chord:   'a'
		}, Binding{
			id:      'x'
			command: 'x'
			scope:   'a${ws}b'
			chord:   'a'
		}] {
			mut ws_km := new_keymap(.macos)
			if _ := ws_km.bind(bad_b) {
				assert false, 'expected bind to reject Unicode whitespace in ${bad_b}'
			}
			if _ := ws_km.bind_all([Binding{
				id:      'ok'
				command: 'ok'
				chord:   'b'
			}, bad_b]) {
				assert false, 'expected bind_all to reject Unicode whitespace in ${bad_b}'
			}
			assert ws_km.len() == 0
		}
	}

	// Unicode case-folding lookalikes (Kelvin sign U+212A, dotted I U+0130) must be rejected.
	for bad in ['cmd+\u212a', 'sh\u0130ft+a', 'pr\u0130mary+s', '\u0130ns'] {
		if _ := parse_stroke(bad, .linux) {
			assert false, 'expected parse_stroke to reject Unicode lookalike ${bad.bytes()}'
		}
	}
	assert Stroke{
		cmd: true
		key: '\u212a'
	}.canonical() == ''
	mut lookalike_km := new_keymap(.macos)
	lookalike_km.bind(Binding{
		id:      'k'
		command: 'k'
		chord:   'primary+k'
	})!
	assert lookalike_km.resolve([Stroke{
		cmd: true
		key: '\u212a'
	}], []).status == .none

	// Oversized caller-constructed chords (> max_chord_strokes) format safely to empty strings.
	s_a := Stroke{
		key: 'a'
	}
	too_long := Chord{
		strokes: [s_a, s_a, s_a, s_a, s_a]
	}
	assert too_long.canonical() == ''
	assert too_long.display(.macos) == ''

	// Invalid caller-constructed strokes format safely to empty strings.
	assert Stroke{}.canonical() == ''
	assert Stroke{}.display(.macos) == ''
	assert Stroke{
		key: 'invalid'
	}.canonical() == ''
	assert Chord{}.canonical() == ''
	assert Chord{}.display(.linux) == ''
	assert Chord{
		strokes: [Stroke{
			key: 'a'
		}, Stroke{
			key: 'bad'
		}]
	}.canonical() == ''
	assert Chord{
		strokes: [Stroke{
			key: 'a'
		}, Stroke{
			key: 'bad'
		}]
	}.display(.macos) == ''
}

fn test_keymap_bind_replace_unbind_enable_and_value_copy_isolation() {
	// Zero-value Keymap targets macOS safely.
	mut zero := Keymap{}
	assert zero.platform == .macos
	assert zero.len() == 0
	assert zero.conflicts().len == 0
	assert zero.resolve([Stroke{
		cmd: true
		key: 's'
	}], []).status == .none

	zero.bind(Binding{
		id:      'save'
		command: 'file.save'
		chord:   'primary+s'
	})!
	assert zero.len() == 1
	got := zero.get('save') or {
		assert false
		return
	}
	assert got.canonical == 'cmd+s'
	assert got.display == '⌘S'
	assert got.enabled

	// Value-copy isolation across set_enabled alone (without prior bind reallocation).
	mut copy_toggle := zero
	assert copy_toggle.set_enabled('save', false)
	assert (zero.get('save') or {
		assert false
		return
	}).enabled

	// Value-copy isolation across bind, replace, set_enabled, and unbind.
	mut copy := zero
	copy.bind(Binding{
		id:      'save'
		command: 'file.save_all'
		chord:   'primary+alt+s'
	})!
	copy.bind(Binding{
		id:      'open'
		command: 'file.open'
		chord:   'primary+o'
	})!
	assert copy.set_enabled('save', false)
	assert !copy.set_enabled('missing', true)

	orig_save := zero.get('save') or {
		assert false
		return
	}
	assert zero.len() == 1
	assert orig_save.command == 'file.save'
	assert orig_save.canonical == 'cmd+s'
	assert orig_save.enabled
	assert zero.get('open') == none

	// Disabling a binding stops resolution and conflict participation.
	assert copy.resolve([parse_stroke('cmd+alt+s', .macos)!], []).status == .none
	assert copy.set_enabled('save', true)
	assert copy.resolve([parse_stroke('cmd+alt+s', .macos)!], []).status == .matched

	// Public reads (get, resolve, bindings_for_scope) must not expose mutable keymap stroke storage.
	s_orig := parse_stroke('cmd+s', .macos)!
	s_tamper := Stroke{
		key: 'b'
	}
	got_read := zero.get('save') or {
		assert false
		return
	}
	mut buf1 := StrokeBuffer{
		strokes: got_read.chord.strokes
	}
	buf1.strokes[0] = s_tamper
	assert zero.resolve([s_orig], []).status == .matched
	assert zero.resolve([s_tamper], []).status == .none

	res_read := zero.resolve([s_orig], [])
	mut buf2 := StrokeBuffer{
		strokes: res_read.binding.chord.strokes
	}
	buf2.strokes[0] = s_tamper
	assert zero.resolve([s_orig], []).status == .matched
	assert zero.resolve([s_tamper], []).status == .none

	list_read := zero.bindings_for_scope([])
	mut buf3 := StrokeBuffer{
		strokes: list_read[0].chord.strokes
	}
	buf3.strokes[0] = s_tamper
	assert zero.resolve([s_orig], []).status == .matched
	assert zero.resolve([s_tamper], []).status == .none

	// Unbinding releases the entry and empties backing storage on final removal.
	assert !zero.unbind('missing')
	prev_buf := uint(zero.entries.data)
	assert zero.unbind('save')
	assert zero.len() == 0
	assert zero.entries.cap == 0 && uint(zero.entries.data) != prev_buf
	assert zero.get('save') == none
}

fn test_bind_all_atomicity_validation_and_max_bindings_cap() {
	mut km := new_keymap(.linux)
	km.bind(Binding{
		id:      'existing'
		command: 'app.existing'
		chord:   'primary+e'
	})!

	// Invalid second item must leave km untouched.
	if _ := km.bind_all([
		Binding{
			id:      'ok'
			command: 'app.ok'
			chord:   'primary+k'
		},
		Binding{
			id:      'bad'
			command: 'app.bad'
			chord:   'primary+ctrl+k' // duplicate ctrl on linux
		},
	]) {
		assert false, 'expected bind_all to fail atomically'
	}
	assert km.len() == 1
	assert km.get('ok') == none

	// Bad id/command/scope validation (empty, spaces, ASCII controls, C1 controls, invalid UTF-8).
	bad_bindings := [
		Binding{
			id:      ''
			command: 'a'
			chord:   'a'
		},
		Binding{
			id:      'a b'
			command: 'a'
			chord:   'a'
		},
		Binding{
			id:      'a\x00'
			command: 'a'
			chord:   'a'
		},
		Binding{
			id:      'a\xc2\x85'
			command: 'a'
			chord:   'a'
		},
		Binding{
			id:      'a\xff'
			command: 'a'
			chord:   'a'
		},
		Binding{
			id:      'id1'
			command: ''
			chord:   'a'
		},
		Binding{
			id:      'id2'
			command: 'cmd name'
			chord:   'a'
		},
		Binding{
			id:      'id3'
			command: 'cmd'
			scope:   'bad scope'
			chord:   'a'
		},
		Binding{
			id:      'id4'
			command: 'cmd'
			scope:   'bad\xc2\x9f'
			chord:   'a'
		},
		Binding{
			id:      'id5'
			command: 'cmd'
			scope:   'bad\xed\xa0\x80' // UTF-16 surrogate
			chord:   'a'
		},
		Binding{
			id:      'id6'
			command: 'cmd'
			scope:   'bad\xc0\xaf' // 2-byte overlong UTF-8
			chord:   'a'
		},
		Binding{
			id:      'id7'
			command: 'cmd'
			scope:   'bad\xe0\x80\xaf' // 3-byte overlong UTF-8
			chord:   'a'
		},
		Binding{
			id:      'id8'
			command: 'cmd'
			scope:   'bad\xf0\x80\x80\xaf' // 4-byte overlong UTF-8
			chord:   'a'
		},
		Binding{
			id:      'id9'
			command: 'cmd'
			scope:   'bad\xf4\x90\x80\x80' // > U+10FFFF
			chord:   'a'
		},
		Binding{
			id:      'id10'
			command: 'cmd'
			scope:   'bad\xe2\x82' // truncated UTF-8
			chord:   'a'
		},
	]
	for b in bad_bindings {
		if _ := km.bind(b) {
			assert false, 'expected bind to reject ${b}'
		}
	}
	assert km.len() == 1

	// Valid non-ASCII UTF-8 (including U+00A1, the first code point above NBSP) is accepted.
	km.bind(Binding{
		id:      'scope_é'
		command: 'cmd_日本'
		scope:   'ctx_\xc2\xa1'
		chord:   'primary+u'
	})!
	assert km.len() == 2
	assert km.unbind('scope_é')
	assert km.len() == 1

	// max_bindings cap: replacing an existing id succeeds at cap, adding a new one fails.
	mut full := new_keymap(.linux)
	mut batch := []Binding{cap: max_bindings}
	for i in 0 .. max_bindings {
		batch << Binding{
			id:      'b${i}'
			command: 'cmd.${i}'
			scope:   's${i}'
			chord:   'primary+a'
		}
	}
	full.bind_all(batch)!
	assert full.len() == max_bindings
	full.bind(Binding{
		id:      'b0'
		command: 'cmd.updated'
		scope:   's0'
		chord:   'primary+b'
	})!
	assert full.len() == max_bindings
	if _ := full.bind(Binding{
		id:      'overflow'
		command: 'cmd.overflow'
		chord:   'primary+c'
	}) {
		assert false, 'expected max_bindings cap error in bind'
	}
	if _ := full.bind_all([
		Binding{
			id:      'overflow_batch'
			command: 'cmd.overflow_batch'
			chord:   'primary+d'
		},
	]) {
		assert false, 'expected max_bindings cap error in bind_all'
	}
	assert full.len() == max_bindings
}

fn test_scoped_dispatch_chords_pending_precedence_and_conflicts() {
	mut km := new_keymap(.macos)
	km.bind_all([
		Binding{
			id:      'global.chord_s'
			command: 'shortcuts.open'
			chord:   'primary+k primary+s'
		},
		Binding{
			id:      'global.chord_f'
			command: 'global.format'
			chord:   'primary+k primary+f'
		},
		Binding{
			id:      'global.k_exact'
			command: 'global.kill'
			chord:   'primary+k'
		},
		Binding{
			id:      'editor.chord_f'
			command: 'editor.format'
			scope:   'editor'
			chord:   'primary+k primary+f'
		},
		Binding{
			id:      'modal.k_exact'
			command: 'modal.close'
			scope:   'modal'
			chord:   'primary+k'
		},
		Binding{
			id:      'editor.disabled'
			command: 'editor.nope'
			scope:   'editor'
			chord:   'primary+s'
			enabled: false
		},
		Binding{
			id:      'editor.save_first'
			command: 'editor.save_v1'
			scope:   'editor'
			chord:   'primary+s'
		},
		Binding{
			id:      'editor.save_second'
			command: 'editor.save_v2'
			scope:   'editor'
			chord:   'primary+s'
		},
	])!

	k := parse_stroke('cmd+k', .macos)!
	f := parse_stroke('cmd+f', .macos)!
	s := parse_stroke('cmd+s', .macos)!

	// 1. Within global scope alone, exact beats pending (global.k_exact wins over global.chord_s/f).
	g_hit := km.resolve([k], [])
	assert g_hit.status == .matched && g_hit.binding.id == 'global.k_exact'

	// 2. In ['editor'], editor's pending prefix (cmd+k cmd+f) shadows global exact (cmd+k).
	// Reachable distinct continuations across editor + global: cmd+k cmd+f (deduped) + cmd+k cmd+s = 2!
	ed_pending := km.resolve([k], ['editor'])
	assert ed_pending.status == .pending && ed_pending.pending_count == 2

	// Completing cmd+k cmd+f hits editor; completing cmd+k cmd+s falls through to global!
	ed_f := km.resolve([k, f], ['editor'])
	assert ed_f.status == .matched && ed_f.binding.id == 'editor.chord_f'
	ed_s := km.resolve([k, s], ['editor'])
	assert ed_s.status == .matched && ed_s.binding.id == 'global.chord_s'

	// 3. In ['modal', 'editor'], modal's exact cmd+k beats editor's pending prefix.
	modal_hit := km.resolve([k], ['modal', 'editor'])
	assert modal_hit.status == .matched && modal_hit.binding.id == 'modal.k_exact'

	// 4. Within the same scope, later-registered binding shadows earlier one; disabled ignored.
	save_hit := km.resolve([s], ['editor'])
	assert save_hit.status == .matched && save_hit.binding.id == 'editor.save_second'

	// Replacing an existing id updates it in place (does not reorder past save_second).
	km.bind(Binding{
		id:      'editor.save_first'
		command: 'editor.save_v1_updated'
		scope:   'editor'
		chord:   'primary+s'
	})!
	assert km.resolve([s], ['editor']).binding.id == 'editor.save_second'

	// Unnormalized caller Stroke ('S' uppercase / 'RETURN' alias) still resolves.
	assert km.resolve([Stroke{
		cmd: true
		key: 'S'
	}], ['editor']).binding.id == 'editor.save_second'
	assert km.resolve([], ['editor']).status == .none
	assert km.resolve([Stroke{
		key: 'bogus'
	}], ['editor']).status == .none
	assert km.resolve([k, k, k, k, k], ['editor']).status == .none

	// Conflict detection: same-scope exact & prefix only, sorted by (scope, first_id, second_id),
	// disabled bindings excluded, cross-scope bindings NOT conflicts.
	conflicts := km.conflicts()
	assert conflicts.len == 3
	assert conflicts[0] == Conflict{
		kind:         .prefix
		scope:        ''
		first_id:     'global.chord_f'
		second_id:    'global.k_exact'
		first_chord:  'cmd+k cmd+f'
		second_chord: 'cmd+k'
	}
	assert conflicts[1] == Conflict{
		kind:         .prefix
		scope:        ''
		first_id:     'global.chord_s'
		second_id:    'global.k_exact'
		first_chord:  'cmd+k cmd+s'
		second_chord: 'cmd+k'
	}
	assert conflicts[2] == Conflict{
		kind:         .exact
		scope:        'editor'
		first_id:     'editor.save_first'
		second_id:    'editor.save_second'
		first_chord:  'cmd+s'
		second_chord: 'cmd+s'
	}

	// Conflict ordering swaps first/second deterministically even when z is bound before a.
	mut rev := new_keymap(.macos)
	rev.bind_all([
		Binding{
			id:      'z_id'
			command: 'c.z'
			chord:   'primary+k'
		},
		Binding{
			id:      'a_id'
			command: 'c.a'
			chord:   'primary+k primary+s'
		},
	])!
	rc := rev.conflicts()
	assert rc.len == 1
	assert rc[0] == Conflict{
		kind:         .prefix
		scope:        ''
		first_id:     'a_id'
		second_id:    'z_id'
		first_chord:  'cmd+k cmd+s'
		second_chord: 'cmd+k'
	}

	// Explicit global '' before 'editor' in active_scopes honors caller priority order.
	assert km.resolve([k], ['', 'editor']).binding.id == 'global.k_exact'
}

fn test_bindings_for_scope_and_default_bindings() {
	for p in [Platform.macos, .windows, .linux, .web] {
		mut km := new_keymap(p)
		km.bind_all(default_bindings(p))!
		assert km.len() == 15
		assert km.conflicts().len == 0

		redo := km.get('edit.redo') or {
			assert false
			return
		}
		if p == .windows {
			assert redo.canonical == 'ctrl+y' && redo.display == 'Ctrl+Y'
		} else if p == .macos {
			assert redo.canonical == 'shift+cmd+z' && redo.display == '⇧⌘Z'
		} else {
			assert redo.canonical == 'ctrl+shift+z' && redo.display == 'Ctrl+Shift+Z'
		}
	}

	mut km := new_keymap(.macos)
	km.bind_all([
		Binding{
			id:      'z.global'
			command: 'z.cmd'
			chord:   'primary+z'
		},
		Binding{
			id:      'a.editor'
			command: 'a.cmd'
			scope:   'editor'
			chord:   'primary+a'
		},
		Binding{
			id:      'a.editor_alt'
			command: 'a.cmd'
			scope:   'editor'
			chord:   'primary+shift+a'
		},
		Binding{
			id:      'b.modal'
			command: 'b.cmd'
			scope:   'modal'
			chord:   'primary+b'
		},
		Binding{
			id:      'a.disabled'
			command: 'a.cmd'
			scope:   'editor'
			chord:   'primary+d'
			enabled: false
		},
	])!
	list := km.bindings_for_scope(['editor', 'editor'])
	assert list.len == 3
	assert list[0].id == 'a.editor'
	assert list[1].id == 'a.editor_alt'
	assert list[2].id == 'z.global'
}
