// A host owns one session per focus context. No platform calls happen here.
module ime

// max_target_id_len bounds IME focus target identifiers in UTF-8 bytes.
pub const max_target_id_len = 256
// max_preedit_bytes bounds active IME preedit and commit text in UTF-8 bytes.
pub const max_preedit_bytes = 65536
// max_clauses bounds the number of composition clauses accepted in one update.
pub const max_clauses = 256

// Rect describes an IME candidate window anchor in host coordinates.
pub struct Rect {
pub:
	x      int
	y      int
	width  int
	height int
}

// Clause identifies one half-open UTF-8 byte range inside the marked preedit.
pub struct Clause {
pub:
	start int
	end   int
}

// Snapshot holds an immutable-owner copy of an IME session's active composition state.
pub struct Snapshot {
pub mut:
	target_id    string
	text         string
	marked_start int
	marked_end   int
	clauses      []Clause
	cursor_byte  int
	anchor       ?Rect
}

// Session tracks one host focus context's active IME composition lifecycle.
pub struct Session {
mut:
	current Snapshot
}

// is_composing reports whether a target is active, even with empty preedit.
pub fn (s &Session) is_composing() bool {
	return s.current.target_id.len != 0
}

// snapshot returns a detached copy that the caller can keep across edits.
pub fn (s &Session) snapshot() Snapshot {
	return Snapshot{
		target_id:    s.current.target_id.clone()
		text:         s.current.text.clone()
		marked_start: s.current.marked_start
		marked_end:   s.current.marked_end
		clauses:      s.current.clauses.clone()
		cursor_byte:  s.current.cursor_byte
		anchor:       s.current.anchor
	}
}

// begin switches focus, preserving preedit on repeated focus notifications.
pub fn (mut s Session) begin(target_id &string) ! {
	if target_id.len == 0 || target_id.len > max_target_id_len || !valid_utf8(target_id) {
		return error('invalid IME target id')
	}
	if s.current.target_id != *target_id {
		s.current = Snapshot{
			target_id: target_id.clone()
		}
	}
}

fn (s &Session) require_target(target_id &string) ! {
	if !s.is_composing() || s.current.target_id != *target_id {
		return error('inactive or stale IME target')
	}
}

// update replaces the current preedit using half-open UTF-8 byte ranges.
pub fn (mut s Session) update(text &string, marked_start int, marked_end int, clauses &[]Clause, cursor_byte int) ! {
	s.update_for(s.current.target_id, text, marked_start, marked_end, clauses, cursor_byte)!
}

// update_for rejects a callback if its target has lost focus.
pub fn (mut s Session) update_for(target_id &string, text &string, marked_start int, marked_end int, clauses &[]Clause, cursor_byte int) ! {
	s.require_target(target_id)!
	if clauses.len > max_clauses {
		return error('too many IME clauses')
	}
	validate_text(text)!
	if marked_start > marked_end || !boundary(text, marked_start) || !boundary(text, marked_end) {
		return error('invalid IME marked range')
	}
	if !boundary(text, cursor_byte) {
		return error('invalid IME cursor')
	}
	mut previous_end := marked_start
	for clause in clauses {
		if clause.start < previous_end || clause.start >= clause.end || clause.end > marked_end
			|| !boundary(text, clause.start) || !boundary(text, clause.end) {
			return error('invalid IME clause')
		}
		previous_end = clause.end
	}
	// A rejected callback must leave even the last valid cursor and clauses intact.
	s.current.text = text.clone()
	s.current.marked_start = marked_start
	s.current.marked_end = marked_end
	s.current.clauses = clauses.clone()
	s.current.cursor_byte = cursor_byte
}

// set_anchor records the current candidate window anchor in host coordinates.
pub fn (mut s Session) set_anchor(rect Rect) ! {
	s.set_anchor_for(s.current.target_id, rect)!
}

// set_anchor_for applies an anchor only to the specified active target.
pub fn (mut s Session) set_anchor_for(target_id &string, rect Rect) ! {
	s.require_target(target_id)!
	if rect.width < 0 || rect.height < 0 {
		return error('negative IME anchor size')
	}
	s.current.anchor = rect
}

// commit returns the host's final text and ends the current composition.
pub fn (mut s Session) commit(text &string) !string {
	return s.commit_for(s.current.target_id, text)
}

// commit_for accepts final text only for the specified active target.
pub fn (mut s Session) commit_for(target_id &string, text &string) !string {
	s.require_target(target_id)!
	validate_text(text)!
	// The host may be committing a view of the current preedit.
	result := text.clone()
	s.cancel()
	return result
}

// cancel discards the composition and is harmless while idle.
pub fn (mut s Session) cancel() {
	s.current = Snapshot{}
}

// cancel_for discards only the specified active target's composition.
pub fn (mut s Session) cancel_for(target_id &string) ! {
	s.require_target(target_id)!
	s.cancel()
}

fn validate_text(text &string) ! {
	if text.len > max_preedit_bytes || !valid_utf8(text) {
		return error('invalid or oversized IME text')
	}
}

// Only continuation bytes can be inside a rune once the text is validated.
fn boundary(text &string, offset int) bool {
	return offset >= 0 && offset <= text.len && (offset == text.len || (*text)[offset] & 0xc0 != 0x80)
}

// Decoding with replacement would silently change the host's byte offsets.
fn valid_utf8(text &string) bool {
	mut i := 0
	for i < text.len {
		first := (*text)[i]
		if first < 0x80 {
			i++
			continue
		}
		if first < 0xc2 || first > 0xf4 {
			return false
		}
		width := utf8_char_len(first)
		if width > text.len - i {
			return false
		}
		// Exclude overlong encodings, surrogate halves and values above U+10FFFF.
		second := (*text)[i + 1]
		if (first == 0xe0 && second < 0xa0) || (first == 0xed && second >= 0xa0)
			|| (first == 0xf0 && second < 0x90) || (first == 0xf4 && second >= 0x90) {
			return false
		}
		for j in 1 .. width {
			if (*text)[i + j] & 0xc0 != 0x80 {
				return false
			}
		}
		i += width
	}
	return true
}

// TextBridgeMode selects how text rendering and IME composition are bridged.
pub enum TextBridgeMode {
	native_host
	hybrid
	custom
	readonly
}

// TextIntent describes whether a control accepts native, custom-drawn, or read-only text.
pub enum TextIntent {
	editable
	custom_drawn
	readonly
}

// Platform identifies a host backend family for static text capability policy.
pub enum Platform {
	unknown
	macos
	ios
	windows
	linux_gtk
	linux_kde
	linux_x11
	web
	wasm
	android
	tui
}

// ImeCapabilities lists the IME composition features exposed by a host platform.
pub struct ImeCapabilities {
pub:
	preedit          bool
	clauses          bool
	candidate_anchor bool
}

// TextCapabilities summarizes a platform's text input and IME integration support.
pub struct TextCapabilities {
pub:
	native_host   bool
	soft_keyboard bool
	ime           ImeCapabilities
}

// text_capabilities_for describes host integration policy without probing the OS.
pub fn text_capabilities_for(platform Platform) TextCapabilities {
	return match platform {
		.macos, .windows, .linux_gtk, .linux_kde, .ios, .android {
			TextCapabilities{
				native_host:   true
				soft_keyboard: platform in [.ios, .android]
				ime:           ImeCapabilities{
					preedit:          true
					clauses:          true
					candidate_anchor: true
				}
			}
		}
		.web, .wasm {
			// Browser composition events rely on a DOM input for placement.
			TextCapabilities{
				native_host: true
				ime:         ImeCapabilities{
					preedit: true
				}
			}
		}
		.linux_x11 {
			TextCapabilities{
				ime: ImeCapabilities{
					preedit:          true
					candidate_anchor: true
				}
			}
		}
		.tui, .unknown {
			TextCapabilities{}
		}
	}
}

// text_bridge_for chooses who draws the text and who handles composition.
pub fn text_bridge_for(backend Platform, intent TextIntent) TextBridgeMode {
	if intent == .readonly {
		return .readonly
	}
	caps := text_capabilities_for(backend)
	if intent == .editable && caps.native_host {
		return .native_host
	}
	return if caps.ime.preedit { .hybrid } else { .custom }
}
