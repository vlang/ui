module tui

// Style models the drawing state set by Select Graphic Rendition (CSI ... m):
// attributes 1 through 9 as bits (underline styles 4:1..4:5 and 21 collapse
// onto the underline bit; 4:0 clears it) and canonical foreground/background
// color parameters ('' for default). Supported semicolon and colon color forms
// canonicalize to one spelling so equivalent supported states compare equal.
// Read-only methods take &Style so -ownership callers keep the value.
pub struct Style {
pub mut:
	flags u16
	fg    string
	bg    string
}

// is_default reports whether st represents the default state after a reset.
pub fn (st &Style) is_default() bool {
	return st.flags == 0 && st.fg == '' && st.bg == ''
}

// label names the state, such as '1,7 fg31 bg44', or '' for the default.
pub fn (st &Style) label() string {
	mut parts := []string{}
	on := st.attributes()
	if on.len > 0 {
		parts << on.join(',')
	}
	if st.fg != '' {
		parts << 'fg' + st.fg
	}
	if st.bg != '' {
		parts << 'bg' + st.bg
	}
	return parts.join(' ')
}

// sequence returns the canonical reset-prefixed SGR sequence that sets this
// state from any previous state.
pub fn (st &Style) sequence() string {
	if st.is_default() {
		return '\x1b[0m'
	}
	mut params := ['0']
	params << st.attributes()
	if st.fg != '' {
		params << st.fg
	}
	if st.bg != '' {
		params << st.bg
	}
	return '\x1b[${params.join(';')}m'
}

fn (st &Style) attributes() []string {
	mut on := []string{}
	for n in 1 .. 10 {
		if st.flags & (u16(1) << n) != 0 {
			on << n.str()
		}
	}
	return on
}

fn sgr_u8(s string) ?int {
	if s == '' || !s.bytes().all(it >= `0` && it <= `9`) {
		return none
	}
	v := s.int()
	if v < 0 || v > 255 {
		return none
	}
	return v
}

fn sgr_parse_colon_color(prefix string, subs []string) ?string {
	if subs.len < 2 {
		return none
	}
	kind := sgr_u8(subs[1]) or { return none }
	if kind == 5 {
		if subs.len == 3 {
			idx := sgr_u8(subs[2]) or { return none }
			return '${prefix};5;${idx}'
		}
		return none
	}
	if kind == 2 {
		// ITU T.416 allows 38:2:cs:r:g:b (6 parts) or 38:2:r:g:b (5 parts).
		base := if subs.len == 6 {
			if subs[2].len > 0 && !subs[2].bytes().all(it >= `0` && it <= `9`) {
				return none
			}
			3
		} else if subs.len == 5 {
			2
		} else {
			return none
		}
		r := sgr_u8(subs[base]) or { return none }
		g := sgr_u8(subs[base + 1]) or { return none }
		b := sgr_u8(subs[base + 2]) or { return none }
		return '${prefix};2;${r};${g};${b}'
	}
	return none
}

fn sgr_consume_extended(n int, parts []string, start int) (string, int) {
	if start >= parts.len {
		return '', start
	}
	kind := sgr_u8(parts[start]) or { return '', start + 1 }
	if kind == 5 {
		if start + 1 >= parts.len {
			return '', parts.len
		}
		idx := sgr_u8(parts[start + 1]) or { return '', start + 2 }
		return '${n};5;${idx}', start + 2
	}
	if kind == 2 {
		if start + 3 >= parts.len {
			return '', parts.len
		}
		r := sgr_u8(parts[start + 1]) or { return '', start + 4 }
		g := sgr_u8(parts[start + 2]) or { return '', start + 4 }
		b := sgr_u8(parts[start + 3]) or { return '', start + 4 }
		return '${n};2;${r};${g};${b}', start + 4
	}
	if kind == 3 {
		next := start + 4
		return '', if next < parts.len { next } else { parts.len }
	}
	if kind == 4 {
		next := start + 5
		return '', if next < parts.len { next } else { parts.len }
	}
	// Other unsupported color selectors (such as 38;1): consume selector only.
	return '', start + 1
}

// apply interprets one SGR sequence's semicolon-separated parameters in order.
// Malformed or unsupported color forms are ignored without corrupting state.
pub fn (mut st Style) apply(params string) {
	parts := params.split(';')
	mut i := 0
	for i < parts.len {
		p := parts[i]
		i++
		if p.contains(':') {
			subs := p.split(':')
			head := sgr_u8(subs[0]) or { continue }
			if head == 4 && subs.len == 2 {
				sub := sgr_u8(subs[1]) or { continue }
				if sub == 0 {
					st.flags &= ~(u16(1) << 4)
				} else if sub <= 5 {
					st.flags |= u16(1) << 4
				}
			} else if head == 38 || head == 48 {
				if color := sgr_parse_colon_color(head.str(), subs) {
					if head == 38 {
						st.fg = color
					} else {
						st.bg = color
					}
				}
			}
			// Colon forms for 58 (underline color) or unknown heads are consumed here.
			continue
		}
		if p.len > 0 && !p.bytes().all(it >= `0` && it <= `9`) {
			continue
		}
		n := p.int()
		match n {
			0 {
				st = Style{}
			}
			1...9 {
				st.flags |= u16(1) << n
			}
			21 {
				st.flags |= u16(1) << 4
			}
			22 {
				st.flags &= ~((u16(1) << 1) | (u16(1) << 2))
			}
			23, 24, 27, 28, 29 {
				st.flags &= ~(u16(1) << (n - 20))
			}
			25 {
				st.flags &= ~((u16(1) << 5) | (u16(1) << 6))
			}
			30...37, 90...97 {
				st.fg = n.str()
			}
			39 {
				st.fg = ''
			}
			40...47, 100...107 {
				st.bg = n.str()
			}
			49 {
				st.bg = ''
			}
			38, 48, 58 {
				color, next := sgr_consume_extended(n, parts, i)
				i = next
				if color != '' {
					if n == 38 {
						st.fg = color
					} else if n == 48 {
						st.bg = color
					}
				}
			}
			else {}
		}
	}
}
