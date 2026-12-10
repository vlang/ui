// Package wordwrap is an opt-in, integer-only soft-wrap layout engine. Callers
// measure text, so results never depend on fonts or on the platform.
module wordwrap

pub const max_tokens_limit = 4_096
pub const max_width_limit = 1_000_000
pub const max_lines_limit = 4_096
// The total bounds every line sum, so sums plus indents fit a 32-bit int.
pub const max_total_width_limit = 2_000_000_000

const err_not_ready = 'wordwrap: wrapper is not initialized'
const err_layout = 'wordwrap: layout does not match the tokens'

// Mode picks the breaking strategy; greedy is first, so it is the default.
pub enum Mode {
	greedy
	balanced
}

// BreakKind says how a token behaves at a line boundary.
pub enum BreakKind {
	normal
	space
	hard_break
	no_break
}

// Token is one measured piece of text. A space may break and is dropped at a
// line's start or end; a no_break token never breaks; a hard_break ends a paragraph.
pub struct Token {
pub:
	width int
	kind  BreakKind
}

// Options configures a Wrapper. A max_lines of 0 means max_lines_limit.
pub struct Options {
pub:
	max_width      int
	first_indent   int
	hang_indent    int
	mode           Mode
	max_lines      int
	ellipsis_width int
}

// Line covers tokens [start_token, end_token) without trailing spaces. The
// width counts ink only, without the indent.
pub struct Line {
pub:
	start_token int
	end_token   int
	width       int
	indent      int
	truncated   bool
}

// Layout is the result of Wrapper.wrap.
pub struct Layout {
pub:
	lines          []Line
	truncated      bool
	max_line_width int
}

// CursorPos is a line index and a horizontal offset that includes the indent.
pub struct CursorPos {
pub:
	line int
	x    int
}

// Wrapper holds validated options. Decoders skip every field, so a zero or
// decoded value is never initialized and every method but is_initialized rejects it.
pub struct Wrapper {
mut:
	opts        Options @[skip]
	initialized bool    @[skip]
}

struct Run {
	first int
	last  int
	width i64
	gap   i64
}

fn reject(failed bool, msg string) ! { if failed { return error(msg) } }

fn check_options(o Options) ! {
	reject(o.mode != .greedy && o.mode != .balanced, 'wordwrap: mode is invalid')!
	reject(o.max_width < 1 || o.max_width > max_width_limit, 'wordwrap: max_width is out of range')!
	reject(o.first_indent < 0 || o.first_indent >= o.max_width,
		'wordwrap: first_indent is out of range')!
	reject(o.hang_indent < 0 || o.hang_indent >= o.max_width,
		'wordwrap: hang_indent is out of range')!
	reject(o.max_lines < 0 || o.max_lines > max_lines_limit, 'wordwrap: max_lines is out of range')!
	reject(o.ellipsis_width < 0 || o.ellipsis_width > o.max_width - o.hang_indent,
		'wordwrap: ellipsis_width is out of range')!
}

fn check_tokens(tokens []Token) ! {
	count := tokens.len
	reject(count > max_tokens_limit, 'wordwrap: too many tokens')!
	mut total := i64(0)
	for i in 0 .. count {
		t := tokens[i]
		reject(t.kind != .normal && t.kind != .space && t.kind != .hard_break
			&& t.kind != .no_break, 'wordwrap: token kind is invalid')!
		reject(t.width < 0 || t.width > max_width_limit, 'wordwrap: token width is out of range')!
		reject(t.kind == .hard_break && t.width != 0, 'wordwrap: hard_break width must be 0')!
		reject(t.kind == .normal && t.width < 1, 'wordwrap: normal token width must be at least 1')!
		total += t.width
	}
	reject(total > max_total_width_limit, 'wordwrap: total token width is too large')!
}

// new validates opts and returns a ready Wrapper, or an error.
pub fn new(opts Options) !Wrapper {
	check_options(opts)!
	return Wrapper{ opts: opts, initialized: true }
}

// is_initialized reports whether w came from new. A zero value is not.
pub fn (w Wrapper) is_initialized() bool { return w.initialized }

fn (w Wrapper) ready() ! { reject(!w.initialized, err_not_ready)! }

// options returns a copy of the options, or an error for an uninitialized w.
pub fn (w Wrapper) options() !Options {
	w.ready()!
	return w.opts
}

// update stores next only if valid, so a failure leaves w unchanged.
fn (mut w Wrapper) update(next Options) ! {
	w.ready()!
	check_options(next)!
	w.opts = next
}

// set_width changes max_width. It fails, leaving w unchanged, if the indents
// or the ellipsis no longer fit the new width.
pub fn (mut w Wrapper) set_width(max_width int) ! {
	w.update(Options{ ...w.opts, max_width: max_width })!
}

// set_mode changes the mode. It fails, leaving w unchanged, on an unknown mode.
pub fn (mut w Wrapper) set_mode(mode Mode) ! {
	w.update(Options{ ...w.opts, mode: mode })!
}

// collect_runs groups tokens [from, to), which hold no hard_break, into runs.
// Only spaces separate runs; their widths become the gap before the next run.
fn collect_runs(tokens []Token, from int, to int) []Run {
	mut runs := []Run{}
	mut i := from
	mut gap := i64(0)
	for i < to {
		if tokens[i].kind == .space {
			gap += tokens[i].width
			i++
			continue
		}
		first := i
		mut width := i64(0)
		for i < to && tokens[i].kind != .space {
			width += tokens[i].width
			i++
		}
		runs << Run{ first: first, last: i, width: width, gap: gap }
		gap = 0
	}
	return runs
}

// greedy_ends returns, per line, the index one past its last run. A line takes
// every run that fits; a run that never fits is placed alone.
fn greedy_ends(runs []Run, first_avail i64, hang_avail i64) []int {
	count := runs.len
	mut ends := []int{}
	mut a := 0
	for a < count {
		avail := if ends.len == 0 { first_avail } else { hang_avail }
		mut width := runs[a].width
		mut b := a + 1
		for b < count && width + runs[b].gap + runs[b].width <= avail {
			width += runs[b].gap + runs[b].width
			b++
		}
		ends << b
		a = b
	}
	return ends
}

// balanced_ends minimizes the sum of squared slack, where the last line costs
// nothing and an overfull lone run counts as zero slack. It solves suffixes
// from the back, so best[a] is the cost of laying out runs a.. with a at the
// start of a line. Only a == 0 is the first line. Ties pick the longer line.
fn balanced_ends(runs []Run, first_avail i64, hang_avail i64) []int {
	count := runs.len
	mut best := []i64{len: count + 1}
	mut next := []int{len: count + 1}
	for a := count - 1; a >= 0; a-- {
		avail := if a == 0 { first_avail } else { hang_avail }
		mut low := i64(-1)
		mut pick := a + 1
		mut b := a + 1
		mut width := runs[a].width
		for {
			// Slack is clamped to 0..avail, so slack * slack stays below 2^40.
			slack := if avail > width { avail - width } else { i64(0) }
			total := best[b] + if b < count { slack * slack } else { i64(0) }
			if low < 0 || total <= low {
				low = total
				pick = b
			}
			if b >= count || width + runs[b].gap + runs[b].width > avail { break }
			width += runs[b].gap + runs[b].width
			b++
		}
		best[a] = low
		next[a] = pick
	}
	mut ends := []int{}
	mut a := 0
	for a < count {
		a = next[a]
		ends << a
	}
	return ends
}

// paragraph lays out tokens [start, stop), which hold no hard_break. An empty
// paragraph still yields one empty line, as an editor shows it.
fn (o Options) paragraph(tokens []Token, start int, stop int) []Line {
	runs := collect_runs(tokens, start, stop)
	if runs.len == 0 {
		return [Line{ start_token: stop, end_token: stop, indent: o.first_indent }]
	}
	first_avail := i64(o.max_width - o.first_indent)
	hang_avail := i64(o.max_width - o.hang_indent)
	ends := if o.mode == .balanced {
		balanced_ends(runs, first_avail, hang_avail)
	} else {
		greedy_ends(runs, first_avail, hang_avail)
	}
	count := ends.len
	mut lines := []Line{}
	mut a := 0
	for k in 0 .. count {
		mut width := runs[a].width
		for r in a + 1 .. ends[k] { width += runs[r].gap + runs[r].width }
		indent := if k == 0 { o.first_indent } else { o.hang_indent }
		lines << Line{ start_token: runs[a].first, end_token: runs[ends[k] - 1].last, width: int(width), indent: indent }
		a = ends[k]
	}
	return lines
}

// cut_line drops trailing tokens until the ellipsis fits. A line never ends in
// a space, even when that space would fit.
fn (o Options) cut_line(line Line, tokens []Token) Line {
	budget := i64(o.max_width) - i64(line.indent) - i64(o.ellipsis_width)
	mut end := line.end_token
	mut width := i64(line.width)
	for end > line.start_token && (tokens[end - 1].kind == .space || width > budget) {
		width -= tokens[end - 1].width
		end--
	}
	return Line{ ...line, end_token: end, width: int(width), truncated: true }
}

// wrap breaks tokens into lines. Each paragraph, split at hard_break tokens,
// starts with first_indent; later lines use hang_indent. Leading and wrap-point
// spaces are dropped. Every call returns new storage with no spare capacity.
pub fn (w Wrapper) wrap(tokens []Token) !Layout {
	w.ready()!
	check_tokens(tokens)!
	o := w.opts
	count := tokens.len
	mut lines := []Line{}
	mut start := 0
	for start <= count {
		mut stop := start
		for stop < count && tokens[stop].kind != .hard_break { stop++ }
		lines << o.paragraph(tokens, start, stop)
		start = stop + 1
	}
	limit := if o.max_lines == 0 { max_lines_limit } else { o.max_lines }
	truncated := lines.len > limit
	if truncated {
		lines.trim(limit)
		lines[limit - 1] = o.cut_line(lines[limit - 1], tokens)
	}
	mut widest := i64(0)
	for line in lines {
		mut extent := i64(line.indent) + i64(line.width)
		if line.truncated { extent += o.ellipsis_width }
		widest = if extent > widest { extent } else { widest }
	}
	return Layout{ lines: lines.map(it), truncated: truncated, max_line_width: int(widest) }
}

// check_layout verifies ranges, order and recomputed widths for locate.
fn check_layout(layout Layout, tokens []Token) ! {
	total := layout.lines.len
	count := tokens.len
	reject(total < 1 || total > max_lines_limit, err_layout)!
	mut floor := 0
	for k in 0 .. total {
		line := layout.lines[k]
		stop := line.end_token
		reject(line.start_token < floor || stop < line.start_token || stop > count, err_layout)!
		reject(line.indent < 0 || line.indent >= max_width_limit, err_layout)!
		mut width := i64(0)
		for t in line.start_token .. stop { width += tokens[t].width }
		reject(width != line.width, err_layout)!
		floor = stop
	}
}

// is_leading_space reports a space that wrap dropped at a paragraph start.
fn is_leading_space(tokens []Token, index int) bool {
	if index >= tokens.len || tokens[index].kind != .space { return false }
	mut j := index
	for j > 0 && tokens[j - 1].kind == .space { j-- }
	return j == 0 || tokens[j - 1].kind == .hard_break
}

// locate returns the line and x offset of a token's leading edge; the index may
// equal tokens.len. Dropped spaces, hard breaks and tokens hidden by truncation
// sit at the end of the line they follow; leading spaces sit at the next start.
pub fn (w Wrapper) locate(layout Layout, tokens []Token, token_index int) !CursorPos {
	w.ready()!
	check_tokens(tokens)!
	reject(token_index < 0 || token_index > tokens.len, 'wordwrap: token index is out of range')!
	check_layout(layout, tokens)!
	total := layout.lines.len
	mut k := -1
	for j in 0 .. total {
		if layout.lines[j].start_token <= token_index { k = j }
	}
	if k < 0 {
		return CursorPos{ x: layout.lines[0].indent }
	}
	line := layout.lines[k]
	if token_index < line.end_token {
		mut x := i64(line.indent)
		for t in line.start_token .. token_index { x += tokens[t].width }
		return CursorPos{ line: k, x: int(x) }
	}
	if is_leading_space(tokens, token_index) && k + 1 < total {
		return CursorPos{ line: k + 1, x: layout.lines[k + 1].indent }
	}
	return CursorPos{ line: k, x: int(i64(line.indent) + i64(line.width)) }
}
