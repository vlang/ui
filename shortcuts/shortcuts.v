// Module shortcuts provides platform-aware semantic keyboard shortcut parsing,
// multi-key chord sequence matching, scoped keymap dispatch, conflict detection,
// and accelerator formatting compatible with ui menus and palettes.
module shortcuts

pub const max_chord_strokes = 4
pub const max_bindings = 4096
pub const max_chord_bytes = 256

const named_keys = ['enter', 'escape', 'tab', 'space', 'backspace', 'delete', 'insert', 'home',
	'end', 'page_up', 'page_down', 'up', 'down', 'left', 'right']!

const key_aliases = {
	'return':         'enter'
	'esc':            'escape'
	'spacebar':       'space'
	'del':            'delete'
	'forward_delete': 'delete' // ui's name for the Delete key
	'ins':            'insert'
	'pageup':         'page_up'
	'pagedown':       'page_down'
	'comma':          ','
	'period':         '.'
	'slash':          '/'
	'backslash':      '\\'
	'minus':          '-'
	'equal':          '='
	'plus':           '+'
}

const key_labels = {
	'left':      '←'
	'right':     '→'
	'up':        '↑'
	'down':      '↓'
	'space':     'Space'
	'tab':       'Tab'
	'enter':     'Enter'
	'escape':    'Esc'
	'backspace': 'Backspace'
	'delete':    'Del'
	'insert':    'Ins'
	'home':      'Home'
	'end':       'End'
	'page_up':   'PgUp'
	'page_down': 'PgDn'
}

// Platform controls how `primary` resolves and how accelerators format for display.
pub enum Platform {
	macos
	windows
	linux
	web
}

// Stroke is one normalized key press with its active modifiers.
pub struct Stroke {
pub:
	ctrl  bool
	alt   bool
	shift bool
	cmd   bool
	key   string
}

// Chord is a non-empty sequence of up to max_chord_strokes key strokes.
pub struct Chord {
pub:
	strokes []Stroke
}

// Binding declares one keyboard shortcut entry; an empty scope binds globally.
pub struct Binding {
pub:
	id      string
	command string
	scope   string
	chord   string
	enabled bool = true
}

// ResolvedBinding is a validated Binding with its parsed, canonical, and display chord.
pub struct ResolvedBinding {
pub:
	id        string
	command   string
	scope     string
	chord     Chord
	canonical string
	display   string
	enabled   bool
}

// ConflictKind distinguishes exact chord collisions from prefix collisions.
pub enum ConflictKind {
	exact
	prefix
}

// Conflict reports two enabled bindings in the same scope whose chords collide.
pub struct Conflict {
pub:
	kind         ConflictKind
	scope        string
	first_id     string
	second_id    string
	first_chord  string
	second_chord string
}

// MatchStatus reports whether a stroke sequence matched, is a pending prefix, or missed.
pub enum MatchStatus {
	none
	pending
	matched
}

// MatchResult is the outcome of Keymap.resolve.
pub struct MatchResult {
pub:
	status        MatchStatus
	binding       ResolvedBinding
	pending_count int
}

// Keymap maps multi-key chords to commands within named scopes for one Platform.
// The zero value is a valid empty keymap targeting Platform.macos.
pub struct Keymap {
pub:
	platform Platform
mut:
	entries []ResolvedBinding
}

// new_keymap returns an empty Keymap configured for platform.
pub fn new_keymap(platform Platform) Keymap {
	return Keymap{
		platform: platform
	}
}

// len returns the total number of registered bindings (enabled and disabled).
pub fn (k &Keymap) len() int {
	return k.entries.len
}

// parse_chord parses a space-separated multi-key chord (such as 'primary+k primary+s')
// for platform, resolving `primary` to `cmd` on macOS and `ctrl` elsewhere.
pub fn parse_chord(raw string, platform Platform) !Chord {
	if raw == '' || raw.len > max_chord_bytes || !utf8_no_ctrl(raw, true) {
		return error('shortcuts: chord must be 1..${max_chord_bytes} valid UTF-8 bytes without controls')
	}
	mut strokes := []Stroke{}
	for tok in raw.split(' ') {
		if tok == '' {
			continue
		}
		if strokes.len >= max_chord_strokes {
			return error('shortcuts: chord exceeds ${max_chord_strokes} strokes')
		}
		strokes << parse_stroke(tok, platform)!
	}
	if strokes.len == 0 {
		return error('shortcuts: chord must contain at least one stroke')
	}
	return Chord{
		strokes: strokes
	}
}

// parse_stroke parses one '+'-separated accelerator (such as 'primary+shift+p' or 'cmd++').
pub fn parse_stroke(raw string, platform Platform) !Stroke {
	if raw == '' || raw.len > max_chord_bytes || !utf8_no_ctrl(raw, false) {
		return error('shortcuts: stroke must be 1..${max_chord_bytes} valid UTF-8 bytes without whitespace or controls')
	}
	lower := raw.to_lower_ascii()
	mut mod_parts := []string{}
	mut raw_key := '+'
	if lower.len > 2 && lower.ends_with('++') {
		mod_parts = lower[..lower.len - 2].split('+')
	} else if lower !in ['+', '++'] {
		parts := lower.split('+')
		mod_parts = parts[..parts.len - 1]
		raw_key = parts[parts.len - 1]
	}
	mut mods := u8(0) // bit 0: ctrl, 1: alt, 2: shift, 3: cmd
	for part in mod_parts {
		bit := modifier_bit(part, platform) or {
			return error('shortcuts: invalid modifier "${part}" in "${raw}"')
		}
		if mods & bit != 0 {
			return error('shortcuts: duplicate modifier "${part}" in "${raw}"')
		}
		mods |= bit
	}
	key := normalize_key(raw_key) or {
		return error('shortcuts: invalid key "${raw_key}" in "${raw}"')
	}
	return Stroke{
		ctrl:  mods & 1 != 0
		alt:   mods & 2 != 0
		shift: mods & 4 != 0
		cmd:   mods & 8 != 0
		key:   key
	}
}

// canonical returns the lowercase accelerator form (such as 'ctrl+shift+p', or '++' for
// an unmodified '+' key), or '' if key is invalid. Single strokes match ui.parse_menu_shortcut
// on macOS, and off macOS when `cmd` is not used. The Delete key is the exception: it
// stays 'delete' here, while ui reports its presses as 'forward_delete'.
pub fn (s Stroke) canonical() string {
	return format_stroke(s, ['ctrl', 'alt', 'shift', 'cmd']!, '+', false)
}

// display formats the stroke for platform: unseparated modifier glyphs on macOS (U+21E7
// U+2318 then 'P' for shift+cmd+p, matching ui.menu_shortcut_label), 'Ctrl+Shift+P' elsewhere.
pub fn (s Stroke) display(platform Platform) string {
	if platform == .macos {
		return format_stroke(s, ['⌃', '⌥', '⇧', '⌘']!, '', true)
	}
	return format_stroke(s, ['Ctrl', 'Alt', 'Shift', 'Meta']!, '+', true)
}

// canonical returns the space-separated canonical string for all strokes in the chord.
pub fn (c Chord) canonical() string {
	return format_chord(c, false, .macos)
}

// display formats the chord for platform, separating strokes with a space.
pub fn (c Chord) display(platform Platform) string {
	return format_chord(c, true, platform)
}

// bind validates and registers b, replacing any existing binding with the same id in place.
pub fn (mut k Keymap) bind(b Binding) ! {
	resolved := compile_binding(b, k.platform)!
	mut out := k.entries.clone()
	for i, entry in out {
		if entry.id == resolved.id {
			out[i] = resolved
			k.entries = out
			return
		}
	}
	if k.entries.len >= max_bindings {
		return error('shortcuts: keymap exceeds ${max_bindings} bindings')
	}
	out << resolved
	k.entries = out
}

// bind_all atomically registers all bindings in O(N); on any error the keymap is unchanged.
pub fn (mut k Keymap) bind_all(bindings []Binding) ! {
	want := k.entries.len + bindings.len
	mut next := []ResolvedBinding{cap: if want > max_bindings { max_bindings } else { want }}
	mut idx_by_id := map[string]int{}
	for i, entry in k.entries {
		next << entry
		idx_by_id[entry.id] = i
	}
	for b in bindings {
		resolved := compile_binding(b, k.platform)!
		if idx := idx_by_id[resolved.id] {
			next[idx] = resolved
		} else {
			if next.len >= max_bindings {
				return error('shortcuts: keymap exceeds ${max_bindings} bindings')
			}
			idx_by_id[resolved.id] = next.len
			next << resolved
		}
	}
	k.entries = next
}

// unbind removes the binding with id and reports whether one was removed.
pub fn (mut k Keymap) unbind(id string) bool {
	out := k.entries.filter(it.id != id)
	if out.len == k.entries.len {
		return false
	}
	k.entries = if out.len == 0 { []ResolvedBinding{} } else { out }
	return true
}

// set_enabled updates the enabled state of id and reports whether id existed.
pub fn (mut k Keymap) set_enabled(id string, enabled bool) bool {
	mut out := k.entries.clone()
	for i, entry in out {
		if entry.id == id {
			out[i] = ResolvedBinding{
				...entry
				enabled: enabled
			}
			k.entries = out
			return true
		}
	}
	return false
}

// get returns an isolated copy of the registered binding for id, if present.
pub fn (k &Keymap) get(id string) ?ResolvedBinding {
	for entry in k.entries {
		if entry.id == id {
			return clone_binding(entry)
		}
	}
	return none
}

// conflicts returns all exact and prefix chord collisions among enabled bindings
// within the same scope, sorted deterministically by scope, first_id, and second_id.
pub fn (k &Keymap) conflicts() []Conflict {
	mut out := []Conflict{}
	for i := 0; i < k.entries.len; i++ {
		a := k.entries[i]
		if !a.enabled {
			continue
		}
		for j := i + 1; j < k.entries.len; j++ {
			b := k.entries[j]
			if !b.enabled || a.scope != b.scope {
				continue
			}
			kind := chord_conflict_kind(a.chord.strokes, b.chord.strokes) or { continue }
			first, second := if a.id <= b.id { a, b } else { b, a }
			out << Conflict{
				kind:         kind
				scope:        a.scope
				first_id:     first.id
				second_id:    second.id
				first_chord:  first.canonical
				second_chord: second.canonical
			}
		}
	}
	out.sort_with_compare(fn (a &Conflict, b &Conflict) int {
		for d in [cmp_str(a.scope, b.scope), cmp_str(a.first_id, b.first_id),
			cmp_str(a.second_id, b.second_id)] {
			if d != 0 {
				return d
			}
		}
		return 0
	})
	return out
}

// resolve matches strokes against enabled bindings in active_scopes (highest priority
// first, appending global scope '' as fallback if omitted). An exact match wins unless
// a higher-priority scope holds a pending chord prefix; within one scope, exact beats
// pending and later bindings shadow earlier ones. pending_count counts distinct canonical
// multi-key chords across the active scopes that have strokes as a strict prefix.
pub fn (k &Keymap) resolve(strokes []Stroke, active_scopes []string) MatchResult {
	if strokes.len == 0 || strokes.len > max_chord_strokes {
		return MatchResult{}
	}
	mut norm := []Stroke{cap: strokes.len}
	for s in strokes {
		key := normalize_key(s.key) or { return MatchResult{} }
		norm << Stroke{
			...s
			key: key
		}
	}
	mut seen_pending := map[string]bool{}
	for scope in effective_scopes(active_scopes) {
		higher_pending := seen_pending.len > 0
		mut matched := false
		mut winner := ResolvedBinding{}
		for entry in k.entries {
			if !entry.enabled || entry.scope != scope {
				continue
			}
			if entry.chord.strokes == norm {
				matched = true
				winner = entry
			} else if norm.len < entry.chord.strokes.len && entry.chord.strokes[..norm.len] == norm {
				seen_pending[entry.canonical] = true
			}
		}
		if matched && !higher_pending {
			return MatchResult{
				status:  .matched
				binding: clone_binding(winner)
			}
		}
	}
	if seen_pending.len > 0 {
		return MatchResult{
			status:        .pending
			pending_count: seen_pending.len
		}
	}
	return MatchResult{}
}

// bindings_for_scope returns isolated copies of every enabled binding whose scope is
// active or global (''), sorted deterministically by command then id.
pub fn (k &Keymap) bindings_for_scope(active_scopes []string) []ResolvedBinding {
	scopes := effective_scopes(active_scopes)
	mut out := k.entries.filter(it.enabled && it.scope in scopes).map(clone_binding(it))
	out.sort_with_compare(fn (a &ResolvedBinding, b &ResolvedBinding) int {
		d := cmp_str(a.command, b.command)
		return if d != 0 { d } else { cmp_str(a.id, b.id) }
	})
	return out
}

// default_bindings returns conventional application shortcut bindings for platform.
// Redo uses Ctrl+Y on Windows and primary+shift+z elsewhere.
pub fn default_bindings(platform Platform) []Binding {
	redo := if platform == .windows { 'ctrl+y' } else { 'primary+shift+z' }
	pairs := [
		['file.new', 'primary+n']!,
		['file.open', 'primary+o']!,
		['file.save', 'primary+s']!,
		['file.save_as', 'primary+shift+s']!,
		['file.close', 'primary+w']!,
		['file.print', 'primary+p']!,
		['edit.undo', 'primary+z']!,
		['edit.redo', redo]!,
		['edit.cut', 'primary+x']!,
		['edit.copy', 'primary+c']!,
		['edit.paste', 'primary+v']!,
		['edit.find', 'primary+f']!,
		['command_palette.open', 'primary+shift+p']!,
		['app.preferences', 'primary+,']!,
		['app.quit', 'primary+q']!,
	]
	return pairs.map(Binding{ id: it[0], command: it[0], chord: it[1] })
}

fn compile_binding(b Binding, platform Platform) !ResolvedBinding {
	if b.id == '' || !utf8_no_ctrl(b.id, false) || b.command == ''
		|| !utf8_no_ctrl(b.command, false) || !utf8_no_ctrl(b.scope, false) {
		return error('shortcuts: id, command, and scope must be valid UTF-8 without whitespace or controls (id and command non-empty)')
	}
	chord := parse_chord(b.chord, platform)!
	return ResolvedBinding{
		id:        b.id
		command:   b.command
		scope:     b.scope
		chord:     chord
		canonical: chord.canonical()
		display:   chord.display(platform)
		enabled:   b.enabled
	}
}

fn clone_binding(b ResolvedBinding) ResolvedBinding {
	return ResolvedBinding{
		...b
		chord: Chord{
			strokes: b.chord.strokes.clone()
		}
	}
}

fn format_stroke(s Stroke, names [4]string, sep string, label_mode bool) string {
	key := normalize_key(s.key) or { return '' }
	flags := [s.ctrl, s.alt, s.shift, s.cmd]!
	mut parts := []string{cap: 5}
	for i, on in flags {
		if on {
			parts << names[i]
		}
	}
	parts << if label_mode {
		key_labels[key] or { key.to_upper() }
	} else if parts.len == 0 && key == '+' {
		'++' // ui menus read a trailing '++' as the '+' key, and 'plus' as a key named plus.
	} else {
		key
	}
	return parts.join(sep)
}

fn cmp_str(a string, b string) int {
	return if a < b {
		-1
	} else if a > b {
		1
	} else {
		0
	}
}

fn format_chord(c Chord, display bool, platform Platform) string {
	if c.strokes.len == 0 || c.strokes.len > max_chord_strokes {
		return ''
	}
	mut parts := []string{cap: c.strokes.len}
	for s in c.strokes {
		text := if display { s.display(platform) } else { s.canonical() }
		if text == '' {
			return ''
		}
		parts << text
	}
	return parts.join(' ')
}

fn modifier_bit(part string, platform Platform) ?u8 {
	return match part {
		'primary' {
			if platform == .macos { u8(8) } else { u8(1) }
		}
		'ctrl', 'control' { u8(1) }
		'alt', 'option', 'opt' { u8(2) }
		'shift' { u8(4) }
		'cmd', 'command', 'meta', 'super' { u8(8) }
		else { none }
	}
}

fn effective_scopes(active_scopes []string) []string {
	mut out := []string{cap: active_scopes.len + 1}
	for s in active_scopes {
		if s !in out {
			out << s
		}
	}
	if '' !in out {
		out << ''
	}
	return out
}

fn chord_conflict_kind(a []Stroke, b []Stroke) ?ConflictKind {
	if a == b {
		return .exact
	}
	if (a.len < b.len && b[..a.len] == a) || (b.len < a.len && a[..b.len] == b) {
		return .prefix
	}
	return none
}

fn normalize_key(raw string) ?string {
	k := raw.to_lower_ascii()
	if k.len == 1 {
		c := k[0]
		if (c >= `a` && c <= `z`) || (c >= `0` && c <= `9`)
			|| c in [u8(`,`), `.`, `/`, `;`, `'`, `[`, `]`, `\\`, `-`, `=`, 0x60, `+`] {
			return k
		}
		return none
	}
	if k.len >= 2 && k.len <= 3 && k[0] == `f` && k[1] != `0` {
		mut n := 0
		for b in k[1..] {
			if b < `0` || b > `9` {
				return none
			}
			n = n * 10 + int(b - `0`)
		}
		return if n >= 1 && n <= 24 { k } else { none }
	}
	return if k in named_keys { k } else { key_aliases[k] or { return none } }
}

// utf8_no_ctrl verifies well-formed UTF-8 without NUL, ASCII controls, DEL, C1 controls,
// or (when allow_space is false) any Unicode White_Space code point.
fn utf8_no_ctrl(s string, allow_space bool) bool {
	mut i := 0
	for i < s.len {
		c := s[i]
		if c < 0x20 || c == 0x7f || (!allow_space && c == ` `) {
			return false
		}
		if c == 0xc2 && i + 1 < s.len && s[i + 1] >= 0x80 && s[i + 1] <= 0x9f {
			return false
		}
		n := if c < 0x80 { 0 } else { utf8_char_len(c) - 1 }
		b := if n > 0 && i + 1 < s.len { s[i + 1] } else { u8(0x80) }
		if (c >= 0x80 && c < 0xc2) || c > 0xf4 || i + n >= s.len || (c == 0xe0 && b < 0xa0)
			|| (c == 0xed && b > 0x9f) || (c == 0xf0 && b < 0x90) || (c == 0xf4 && b > 0x8f)
			|| (n > 0 && s[i + 1..i + n + 1].bytes().any(it & 0xc0 != 0x80)) {
			return false
		}
		if !allow_space && ((n == 1 && c == 0xc2 && b == 0xa0)
			|| (n == 2 && is_unicode_ws3(c, b, s[i + 2]))) {
			return false
		}
		i += n + 1
	}
	return true
}

fn is_unicode_ws3(c u8, b u8, b2 u8) bool {
	return (c == 0xe1 && b == 0x9a && b2 == 0x80) || (c == 0xe2 && b == 0x81 && b2 == 0x9f)
		|| (c == 0xe3 && b == 0x80 && b2 == 0x80)
		|| (c == 0xe2 && b == 0x80 && ((b2 >= 0x80 && b2 <= 0x8a) || b2 in [u8(0xa8), 0xa9, 0xaf]))
}
