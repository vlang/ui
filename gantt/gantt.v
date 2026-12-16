module gantt

// Critical-path scheduling. Durations, lags, and floors are bounded by 1e9 and
// there are at most 512 tasks, so every start stays below about 1.1e12; the
// math is widened to i64 first so a 32-bit int never overflows.

pub const max_tasks_limit = 512
pub const default_max_tasks = 256
pub const max_links_limit = 2048
pub const default_max_links = 1024
pub const max_id_bytes = 64
pub const max_title_bytes = 256
pub const max_duration = 1_000_000_000
pub const max_lag = 1_000_000_000

pub enum LinkKind {
	finish_to_start
	start_to_start
	finish_to_finish
	start_to_finish
}

@[params]
pub struct Options {
pub:
	max_tasks int = default_max_tasks
	max_links int = default_max_links
}

pub struct TaskSpec {
pub:
	id        string
	title     string
	duration  int
	min_start i64
}

pub struct Link {
pub:
	from_id string
	to_id   string
	kind    LinkKind = .finish_to_start
	lag     i64
}

pub struct ScheduledTask {
pub:
	id           string
	title        string
	duration     int
	min_start    i64
	early_start  i64
	early_finish i64
	late_start   i64
	late_finish  i64
	total_float  i64
	free_float   i64
	critical     bool
}

pub struct Plan {
pub:
	makespan     i64
	tasks        []ScheduledTask
	critical_ids []string
}

// Skipped private fields keep zero and forged decoded values inert; the list
// names avoid clashing with the tasks() and links() accessors.
pub struct Schedule {
mut:
	initialized bool       @[skip]
	max_tasks   int        @[skip]
	max_links   int        @[skip]
	task_list   []TaskSpec @[skip]
	link_list   []Link     @[skip]
}

// Every link kind reduces to one constraint: start[to] >= start[from] + w.
struct Edge {
	to int
	w  i64
}

// new returns an empty Schedule; zero capacities are refused.
pub fn new(opts Options) !Schedule {
	if opts.max_tasks < 1 || opts.max_tasks > max_tasks_limit || opts.max_links < 1
		|| opts.max_links > max_links_limit {
		return error('capacity out of range')
	}
	return Schedule{true, opts.max_tasks, opts.max_links, []TaskSpec{}, []Link{}}
}

fn (s Schedule) ready() ! {
	if !s.initialized {
		return error('schedule is not initialized')
	}
}

// Strict RFC 3629: no overlongs, surrogates, > U+10FFFF, or truncated tails.
fn decode_at(s string, i int) !(int, int) {
	b := int(s[i])
	if b < 0x80 {
		return b, 1
	}
	// Lead bytes 0xe0..0xef start 3-byte and 0xf0..0xf4 start 4-byte forms.
	n := if b < 0xe0 { 2 } else { b / 16 - 11 }
	if b < 0xc2 || b > 0xf4 || n > s.len - i {
		return error('invalid utf-8')
	}
	mut cp := b & (0x7f >> n)
	for k in 1 .. n {
		c := int(s[i + k])
		if c & 0xc0 != 0x80 {
			return error('invalid utf-8')
		}
		cp = cp * 64 + (c & 0x3f)
	}
	if (n == 3 && cp < 0x800) || (n == 4 && cp < 0x10000) || cp > 0x10ffff
		|| (cp >= 0xd800 && cp <= 0xdfff) {
		return error('invalid utf-8')
	}
	return cp, n
}

// All 25 Unicode White_Space code points.
fn is_space(cp int) bool {
	return (cp >= 9 && cp <= 13) || cp == 0x20 || cp == 0x85 || cp == 0xa0 || cp == 0x1680
		|| (cp >= 0x2000 && cp <= 0x200a) || cp == 0x2028 || cp == 0x2029 || cp == 0x202f
		|| cp == 0x205f || cp == 0x3000
}

// Messages name only the field so rejected input is never echoed back.
fn check_text(text string, limit int, what string, ident bool) ! {
	if text.len > limit || (ident && text == '') {
		return error('${what} has an invalid length')
	}
	mut i := 0
	for i < text.len {
		cp, n := decode_at(text, i) or { return error('${what} is not valid utf-8') }
		// Bidi controls (Trojan Source) reorder displayed text invisibly.
		if cp < 0x20 || (cp >= 0x7f && cp <= 0x9f) || cp == 0x61c || cp == 0x200e || cp == 0x200f
			|| (cp >= 0x202a && cp <= 0x202e) || (cp >= 0x2066 && cp <= 0x2069) || cp == 0x2028
			|| cp == 0x2029 || (ident && is_space(cp)) {
			return error('${what} has a forbidden character')
		}
		i += n
	}
}

fn check_spec(spec TaskSpec) ! {
	check_text(spec.id, max_id_bytes, 'id', true)!
	check_text(spec.title, max_title_bytes, 'title', false)!
	if spec.duration < 0 || spec.duration > max_duration || spec.min_start < 0
		|| spec.min_start > max_duration {
		return error('duration or min_start out of range')
	}
}

fn check_link_key(from_id string, to_id string, kind LinkKind) ! {
	check_text(from_id, max_id_bytes, 'from_id', true)!
	check_text(to_id, max_id_bytes, 'to_id', true)!
	if int(kind) < 0 || int(kind) > int(LinkKind.start_to_finish) {
		return error('unknown link kind')
	}
}

fn (s Schedule) index_of(id string) int {
	for i, t in s.task_list {
		if t.id == id {
			return i
		}
	}
	return -1
}

fn (s Schedule) graph() [][]Edge {
	// One index per call: a scan for each link would cost links x tasks comparisons.
	mut at := map[string]int{}
	for i, t in s.task_list {
		at[t.id] = i
	}
	mut out := [][]Edge{len: s.task_list.len}
	for l in s.link_list {
		a := at[l.from_id]
		b := at[l.to_id]
		df := i64(s.task_list[a].duration)
		dt := i64(s.task_list[b].duration)
		w := match l.kind {
			.finish_to_start { df + l.lag }
			.start_to_start { l.lag }
			.finish_to_finish { df + l.lag - dt }
			.start_to_finish { l.lag - dt }
		}
		out[a] << Edge{b, w}
	}
	return out
}

// Kahn with a FIFO queue seeded in insertion order keeps the order stable.
fn topo(out [][]Edge) ![]int {
	n := out.len
	mut indeg := []int{len: n}
	for list in out {
		for e in list {
			indeg[e.to]++
		}
	}
	mut order := []int{cap: n}
	for i in 0 .. n {
		if indeg[i] == 0 {
			order << i
		}
	}
	for head := 0; head < order.len; head++ {
		for e in out[order[head]] {
			indeg[e.to]--
			if indeg[e.to] == 0 {
				order << e.to
			}
		}
	}
	if order.len != n {
		return error('schedule contains a cycle')
	}
	return order
}

// add_task appends a task; lists are replaced by fresh copies so copies never alias.
pub fn (mut s Schedule) add_task(spec TaskSpec) ! {
	s.ready()!
	check_spec(spec)!
	if s.index_of(spec.id) >= 0 || s.task_list.len >= s.max_tasks {
		return error('duplicate task id or capacity reached')
	}
	mut next := s.task_list.clone()
	next << spec
	s.task_list = next
}

// update_task replaces the task with the same id, keeping its position.
pub fn (mut s Schedule) update_task(spec TaskSpec) ! {
	s.ready()!
	check_spec(spec)!
	at := s.index_of(spec.id)
	if at < 0 {
		return error('unknown task id')
	}
	mut next := s.task_list.clone()
	next[at] = spec
	s.task_list = next
}

// remove_task drops a task and its links; false means the id was unknown.
pub fn (mut s Schedule) remove_task(id string) !bool {
	s.ready()!
	check_text(id, max_id_bytes, 'id', true)!
	at := s.index_of(id)
	if at < 0 {
		return false
	}
	mut tasks := s.task_list.clone()
	tasks.delete(at)
	s.link_list = s.link_list.filter(it.from_id != id && it.to_id != id)
	s.task_list = tasks
	return true
}

// add_link refuses duplicates and anything that would create a cycle.
pub fn (mut s Schedule) add_link(link Link) ! {
	s.ready()!
	check_link_key(link.from_id, link.to_id, link.kind)!
	if link.lag < -max_lag || link.lag > max_lag {
		return error('lag out of range')
	}
	if s.index_of(link.from_id) < 0 || s.index_of(link.to_id) < 0 {
		return error('unknown task id')
	}
	same := s.link_list.any(it.from_id == link.from_id && it.to_id == link.to_id && it.kind == link.kind)
	if same || s.link_list.len >= s.max_links {
		return error('duplicate link or capacity reached')
	}
	mut next := s.link_list.clone()
	next << link
	// A self link or any cycle leaves nodes unordered, so it is refused here.
	topo(Schedule{ ...s, link_list: next }.graph())!
	s.link_list = next
}

// remove_link drops one link; false means no such link existed.
pub fn (mut s Schedule) remove_link(from_id string, to_id string, kind LinkKind) !bool {
	s.ready()!
	check_link_key(from_id, to_id, kind)!
	next := s.link_list.filter(!(it.from_id == from_id && it.to_id == to_id && it.kind == kind))
	if next.len == s.link_list.len {
		return false
	}
	s.link_list = next
	return true
}

// tasks returns a detached copy in insertion order.
pub fn (s Schedule) tasks() []TaskSpec {
	return if s.initialized { s.task_list.clone() } else { []TaskSpec{} }
}

// links returns a detached copy in insertion order.
pub fn (s Schedule) links() []Link {
	return if s.initialized { s.link_list.clone() } else { []Link{} }
}

// solve runs the forward and backward critical-path passes.
pub fn (s Schedule) solve() !Plan {
	s.ready()!
	n := s.task_list.len
	out := s.graph()
	order := topo(out)!
	mut es := s.task_list.map(it.min_start)
	for u in order {
		for e in out[u] {
			es[e.to] = if es[u] + e.w > es[e.to] { es[u] + e.w } else { es[e.to] }
		}
	}
	mut makespan := i64(0)
	for i, t in s.task_list {
		makespan = if es[i] + t.duration > makespan { es[i] + t.duration } else { makespan }
	}
	// Latest starts are the greatest feasible solution, so they bound the
	// earliest ones and total float is never negative.
	mut ls := []i64{len: n}
	for k := n - 1; k >= 0; k-- {
		u := order[k]
		ls[u] = makespan - s.task_list[u].duration
		for e in out[u] {
			ls[u] = if ls[e.to] - e.w < ls[u] { ls[e.to] - e.w } else { ls[u] }
		}
	}
	mut tasks := []ScheduledTask{cap: n}
	mut critical := []string{}
	for i, t in s.task_list {
		tf := ls[i] - es[i]
		mut ff := tf
		for e in out[i] {
			slack := es[e.to] - es[i] - e.w
			ff = if slack < ff { slack } else { ff }
		}
		tasks << ScheduledTask{t.id, t.title, t.duration, t.min_start, es[i], es[i] + t.duration, ls[i], ls[i] +
			t.duration, tf, ff, tf == 0}
		if tf == 0 {
			critical << t.id
		}
	}
	return Plan{makespan, tasks, critical}
}
