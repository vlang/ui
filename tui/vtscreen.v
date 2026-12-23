module tui

enum ParseState {
	text
	escape
	escape_intermediate
	control_string
	csi
	csi_extra
	discard_csi
}

pub struct VtScreen {
	width  int
	height int
mut:
	cells    []Cell
	x        int
	y        int
	style    Cell
	wrap     bool
	state    ParseState
	params   []int
	utf8     []u8
	utf8_len int
}

// new_vt_screen uses the same viewport bounds as the frame renderer.
pub fn new_vt_screen(w int, h int) !VtScreen {
	if !valid_size(w, h) {
		return error('terminal size must be within 1..512 by 1..256')
	}
	return VtScreen{
		width:  w
		height: h
		cells:  []Cell{len: w * h, init: Cell{}}
		utf8:   []u8{cap: 4}
		params: []int{cap: 24}
	}
}

// cursor_x uses zero-based columns so callers can pass it to cell_at.
pub fn (s &VtScreen) cursor_x() int {
	return s.x
}

// cursor_y uses zero-based rows so callers can pass it to line.
pub fn (s &VtScreen) cursor_y() int {
	return s.y
}

// cell_at returns a blank outside the screen just as Frame.cell_at does.
pub fn (s &VtScreen) cell_at(x int, y int) Cell {
	return Frame{ width: s.width, height: s.height, cells: s.cells }.cell_at(x, y)
}

// line keeps trailing spaces so it can be compared to the rendered frame.
pub fn (s &VtScreen) line(y int) string {
	return Frame{ width: s.width, height: s.height, cells: s.cells }.line_text(y)
}

// text joins every row with LF so tests can inspect the full viewport.
pub fn (s &VtScreen) text() string {
	return []string{len: s.height, init: s.line(index)}.join('\n')
}

// split blanks a wide rune that straddles the left edge of cell i, as terminals do
// when only half of it is overwritten.
fn (mut s VtScreen) split(i int) {
	if i % s.width != 0 && s.cells[i].ch == wide_tail {
		s.cells[i - 1] = Cell{ ...s.cells[i - 1], ch: ` ` }
		s.cells[i] = Cell{ ...s.cells[i], ch: ` ` }
	}
}

fn (mut s VtScreen) erase(start int, end int) {
	s.split(start)
	s.split(end)
	blank := Cell{ bg: s.style.bg }
	for i in start .. end {
		s.cells[i] = blank
	}
}

fn (mut s VtScreen) next_line() {
	s.wrap = false
	if s.y < s.height - 1 {
		s.y++
		return
	}
	for i in 0 .. s.cells.len - s.width {
		s.cells[i] = s.cells[i + s.width]
	}
	s.erase(s.cells.len - s.width, s.cells.len)
}

// A rune takes the columns a terminal gives it, and one of no width is ignored.
fn (mut s VtScreen) put(ch rune) {
	width := rune_width(ch)
	if width == 0 || width > s.width {
		return
	}
	if s.wrap || s.x + width > s.width {
		s.x = 0
		s.next_line()
	}
	i := s.y * s.width + s.x
	s.split(i)
	s.split(i + width)
	s.cells[i] = Cell{ ...s.style, ch: ch }
	if width == 2 {
		s.cells[i + 1] = Cell{ ...s.style, ch: wide_tail }
	}
	s.x += width
	if s.x == s.width {
		s.x--
		s.wrap = true
	}
}

// feed retains partial UTF-8 and CSI sequences so input can arrive in chunks.
pub fn (mut s VtScreen) feed(bytes string) {
	if s.width == 0 {
		return
	}
	for i in 0 .. bytes.len {
		b := bytes[i]
		if s.utf8.len > 0 {
			if b & 0xc0 == 0x80 {
				s.utf8 << b
				if s.utf8.len == s.utf8_len {
					s.put(s.utf8.utf8_to_utf32() or { rune(0xfffd) })
					s.utf8.clear()
				}
				continue
			}
			s.utf8.clear()
			s.put(rune(0xfffd))
		}
		if b == 27 {
			s.state = .escape
			continue
		}
		match s.state {
			.escape {
				s.state = .text
				if b == `[` {
					s.state = .csi
					s.params.clear()
					s.params << 0
				} else if b >= 0x20 && b <= 0x2f {
					// Sequences such as ESC ( B end at the first byte that is not an intermediate.
					s.state = .escape_intermediate
				} else if b in [`]`, `P`, `X`, `^`, `_`] {
					// OSC, DCS, SOS, PM and APC strings end at BEL or ESC \.
					s.state = .control_string
				}
			}
			.escape_intermediate {
				if b < 0x20 || b > 0x2f {
					s.state = .text
				}
			}
			.control_string {
				if b == 7 {
					s.state = .text
				}
			}
			.csi, .csi_extra, .discard_csi {
				s.read_csi(b)
			}
			.text {
				match b {
					`\r` {
						s.x = 0
						s.wrap = false
					}
					`\n` { s.next_line() }
					else {
						if b < 0x80 {
							s.put(rune(b))
						} else if b >= 0xc2 && b <= 0xf4 {
							s.utf8_len = utf8_char_len(b)
							s.utf8 << b
						} else {
							s.put(rune(0xfffd))
						}
					}
				}
			}
		}
	}
}

fn (mut s VtScreen) read_csi(b u8) {
	// Bound parameters so an incomplete or hostile sequence cannot grow the parser.
	if b >= 0x40 && b <= 0x7e {
		if s.state != .discard_csi {
			s.apply_csi(b)
		}
		s.state = .text
	} else if s.state != .discard_csi {
		if b >= `0` && b <= `9` {
			if s.state == .csi {
				i := s.params.len - 1
				n := s.params[i] * 10 + int(b - `0`)
				s.params[i] = if n > 65535 { 65535 } else { n }
			}
		} else if b == `;` {
			// Parameters past the 24th are ignored, as values past 65535 are capped.
			if s.params.len < 24 {
				s.params << 0
			} else {
				s.state = .csi_extra
			}
		} else {
			s.state = .discard_csi
		}
	}
}

fn cursor_offset(n int, extent int) int {
	if n > extent {
		return extent - 1
	}
	return if n > 0 { n - 1 } else { 0 }
}

fn (mut s VtScreen) apply_csi(command u8) {
	n := s.params[0]
	row := s.y * s.width
	match command {
		`H`, `f` {
			s.y = cursor_offset(n, s.height)
			s.x = cursor_offset(s.params[1] or { 0 }, s.width)
			s.wrap = false
		}
		`J` {
			if n == 2 {
				s.erase(0, s.cells.len)
				s.wrap = false
			}
		}
		`K` {
			match n {
				0 { s.erase(row + s.x, row + s.width) }
				1 { s.erase(row, row + s.x + 1) }
				2 { s.erase(row, row + s.width) }
				else { return }
			}
			s.wrap = false
		}
		`m` { s.apply_sgr() }
		else {}
	}
}

fn (mut s VtScreen) apply_sgr() {
	mut i := 0
	for i < s.params.len {
		code := s.params[i]
		match code {
			0 { s.style = Cell{} }
			1, 22 { s.style = Cell{ ...s.style, bold: code == 1 } }
			7, 27 { s.style = Cell{ ...s.style, reverse: code == 7 } }
			39 { s.style = Cell{ ...s.style, fg: default_color } }
			49 { s.style = Cell{ ...s.style, bg: default_color } }
			38, 48 {
				mode := s.params[i + 1] or { break }
				if mode == 5 {
					i += 2
				} else if mode == 2 {
					if i + 4 >= s.params.len {
						break
					}
					r, g, b := s.params[i + 2], s.params[i + 3], s.params[i + 4]
					if r <= 255 && g <= 255 && b <= 255 {
						rgb := u32(r << 16 | g << 8 | b)
						s.style = if code == 38 {
							Cell{ ...s.style, fg: rgb }
						} else {
							Cell{ ...s.style, bg: rgb }
						}
					}
					i += 4
				} else {
					break
				}
			}
			else {}
		}
		i++
	}
}
