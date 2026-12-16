module foldmap

// Nested fold regions plus an exact document-line <-> visual-row mapper. Sorted
// records are the source of truth; after every change the outermost hidden
// ranges (with prefix counts) are rebuilt so each read is a binary search.

pub const max_lines = 1_000_000
pub const max_regions_limit = 16_384
pub const default_max_regions = 4_096
pub const max_depth_limit = 64
// visible_slice limit cap: far beyond any screen, and it bounds the allocation.
pub const max_slice_rows = 4096

pub struct Options {
pub:
	max_regions int = default_max_regions
}

// Region is a 0-based inclusive document line range. When folded, start_line
// stays visible as the header and start_line + 1 .. end_line are hidden.
pub struct Region {
pub:
	start_line int
	end_line   int
}

pub struct RegionState {
pub:
	start_line int
	end_line   int
	depth      int
	folded     bool
}

pub struct VisualPos {
pub:
	visual_row int
	doc_line   int
	hidden     bool
	folded_by  int
}

struct Rec {
mut:
	start  int
	end    int
	depth  int
	folded bool
}

// Every field is skipped so a zero value and a json2-decoded value both stay
// uninitialized and every fallible method rejects them.
pub struct FoldMap {
mut:
	initialized bool  @[skip]
	lines       int   @[skip]
	max_regions int   @[skip]
	recs        []Rec @[skip]
	// Outermost folded ranges: first and last hidden line, hidden lines before
	// each range (plus a trailing total), and the visual row of each header.
	hs   []int @[skip]
	he   []int @[skip]
	cum  []int @[skip]
	hrow []int @[skip]
}

// new returns an empty map over line_count lines.
pub fn new(line_count int, opts Options) !FoldMap {
	if line_count < 0 || line_count > max_lines { return error('foldmap: line_count out of range') }
	limit := opts.max_regions
	if limit < 1 || limit > max_regions_limit { return error('foldmap: max_regions out of range') }
	return FoldMap{ initialized: true, lines: line_count, max_regions: limit, recs: []Rec{}, cum: [0] }
}

fn (m &FoldMap) ready() ! { if !m.initialized { return error('foldmap: not initialized') } }

fn (m &FoldMap) check_line(doc_line int) ! {
	m.ready()!
	if doc_line < 0 || doc_line >= m.lines { return error('foldmap: line out of range') }
}

// Starts lie in 0..max_lines, so the difference cannot overflow any int width.
fn by_start(a &Rec, b &Rec) int { return a.start - b.start }

// lower_bound counts keys below x in an ascending list.
fn lower_bound(keys []int, x int) int {
	mut lo := 0
	mut hi := keys.len
	for lo < hi {
		mid := lo + (hi - lo) / 2
		if keys[mid] < x {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	return lo
}

// assign_depths writes nesting depths of start-sorted recs and returns the
// deepest one, -1 on a partial overlap, or -2 on a duplicate start.
fn assign_depths(mut recs []Rec) int {
	mut ends := []int{}
	mut deepest := 0
	n := recs.len
	for i in 0 .. n {
		for ends.len > 0 && ends.last() < recs[i].start {
			ends.delete_last()
		}
		if i > 0 && recs[i].start == recs[i - 1].start { return -2 }
		if ends.len > 0 && recs[i].end > ends.last() { return -1 }
		recs[i].depth = ends.len
		if ends.len > deepest {
			deepest = ends.len
		}
		ends << recs[i].end
	}
	return deepest
}

// install takes a freshly built array that no FoldMap copy can see, so no
// mutator ever writes into storage shared with a copy.
fn (mut m FoldMap) install(recs []Rec) {
	mut hs := []int{}
	mut he := []int{}
	mut cum := []int{}
	mut hrow := []int{}
	mut hidden := 0
	mut covered := -1
	for r in recs {
		// A folded region inside an already hidden range adds nothing.
		if r.folded && r.start > covered {
			hs << r.start + 1
			he << r.end
			cum << hidden
			hrow << r.start - hidden
			hidden += r.end - r.start
			covered = r.end
		}
	}
	cum << hidden
	m.recs = recs
	m.hs = hs
	m.he = he
	m.cum = cum
	m.hrow = hrow
}

// set_regions atomically replaces all regions, keeping fold flags of exact matches.
pub fn (mut m FoldMap) set_regions(regions []Region) ! {
	m.ready()!
	if regions.len > m.max_regions { return error('foldmap: too many regions') }
	mut recs := []Rec{cap: regions.len}
	for r in regions {
		if r.start_line < 0 || r.start_line >= r.end_line || r.end_line >= m.lines {
			return error('foldmap: region out of range')
		}
		recs << Rec{ start: r.start_line, end: r.end_line }
	}
	recs.sort_with_compare(by_start)
	deepest := assign_depths(mut recs)
	if deepest == -2 { return error('foldmap: duplicate region start') }
	if deepest < 0 { return error('foldmap: regions partially overlap') }
	if deepest > max_depth_limit { return error('foldmap: nesting too deep') }
	// Both lists are sorted by start, so one forward walk finds exact matches.
	n := recs.len
	old_n := m.recs.len
	mut j := 0
	for i in 0 .. n {
		for j < old_n && m.recs[j].start < recs[i].start {
			j++
		}
		if j < old_n && m.recs[j].start == recs[i].start && m.recs[j].end == recs[i].end {
			recs[i].folded = m.recs[j].folded
		}
	}
	m.install(recs)
}

// find is a linear scan: every fold change costs O(regions) anyway.
fn (m &FoldMap) find(start_line int) !int {
	m.ready()!
	for i, r in m.recs {
		if r.start == start_line { return i }
	}
	return error('foldmap: no region at line')
}

// put flips one fold flag on a clone, never in storage a copy may share.
fn (mut m FoldMap) put(idx int, state bool) bool {
	if m.recs[idx].folded == state { return false }
	mut next := m.recs.clone()
	next[idx].folded = state
	m.install(next)
	return true
}

// fold reports whether the region at start_line changed state.
pub fn (mut m FoldMap) fold(start_line int) !bool { return m.put(m.find(start_line)!, true) }

// unfold reports whether the region at start_line changed state.
pub fn (mut m FoldMap) unfold(start_line int) !bool { return m.put(m.find(start_line)!, false) }

// toggle flips one region and returns its new folded state.
pub fn (mut m FoldMap) toggle(start_line int) !bool {
	idx := m.find(start_line)!
	state := !m.recs[idx].folded
	m.put(idx, state)
	return state
}

// refold folds every region with depth >= threshold and unfolds the rest.
fn (mut m FoldMap) refold(threshold int) !int {
	m.ready()!
	mut next := m.recs.clone()
	mut changed := 0
	n := next.len
	for i in 0 .. n {
		want := next[i].depth >= threshold
		if next[i].folded != want {
			next[i].folded = want
			changed++
		}
	}
	if changed > 0 {
		m.install(next)
	}
	return changed
}

// fold_all folds every region and returns how many changed.
pub fn (mut m FoldMap) fold_all() !int { return m.refold(0) }

// unfold_all unfolds every region (no depth reaches the threshold used).
pub fn (mut m FoldMap) unfold_all() !int { return m.refold(max_depth_limit + 1) }

// fold_to_level folds regions at depth >= depth and unfolds shallower ones.
pub fn (mut m FoldMap) fold_to_level(depth int) !int {
	m.ready()!
	if depth < 0 || depth > max_depth_limit { return error('foldmap: level out of range') }
	return m.refold(depth)
}

// reveal_line unfolds every folded region that hides doc_line.
pub fn (mut m FoldMap) reveal_line(doc_line int) !int {
	m.check_line(doc_line)!
	mut next := m.recs.clone()
	mut changed := 0
	n := next.len
	for i in 0 .. n {
		if next[i].folded && next[i].start < doc_line && doc_line <= next[i].end {
			next[i].folded = false
			changed++
		}
	}
	if changed > 0 {
		m.install(next)
	}
	return changed
}

// apply_edit replaces deleted_lines lines at at_line with inserted_lines new
// ones. A region survives only if neither endpoint line is deleted; surviving
// endpoints are renumbered, so regions enclosing the edit grow or shrink.
pub fn (mut m FoldMap) apply_edit(at_line int, deleted_lines int, inserted_lines int) ! {
	m.ready()!
	if at_line < 0 || at_line > m.lines { return error('foldmap: edit position out of range') }
	if deleted_lines < 0 || inserted_lines < 0 { return error('foldmap: negative edit count') }
	// Subtract instead of add so extreme ints cannot overflow on any width.
	if deleted_lines > m.lines - at_line { return error('foldmap: edit exceeds document') }
	kept := m.lines - deleted_lines
	if inserted_lines > max_lines - kept { return error('foldmap: document too large') }
	cut_end := at_line + deleted_lines
	delta := inserted_lines - deleted_lines
	mut next := []Rec{cap: m.recs.len}
	for r in m.recs {
		if (r.start >= at_line && r.start < cut_end) || (r.end >= at_line && r.end < cut_end) {
			continue
		}
		start := if r.start < at_line { r.start } else { r.start + delta }
		end := if r.end < at_line { r.end } else { r.end + delta }
		next << Rec{ start: start, end: end, folded: r.folded }
	}
	// Dropping regions can only lower depths, never break nesting.
	assign_depths(mut next)
	m.lines = kept + inserted_lines
	m.install(next)
}

// line_count returns the document length in lines.
pub fn (m &FoldMap) line_count() int { return m.lines }

// visible_line_count returns the number of rows left after folding.
pub fn (m &FoldMap) visible_line_count() int {
	if !m.initialized { return 0 }
	return m.lines - m.cum.last()
}

// region_count returns how many regions are set.
pub fn (m &FoldMap) region_count() int { return m.recs.len }

// regions returns a copy; callers cannot reach the internal storage.
pub fn (m &FoldMap) regions() []RegionState {
	return m.recs.map(RegionState{ start_line: it.start, end_line: it.end, depth: it.depth, folded: it.folded })
}

// is_line_hidden reports whether a fold hides doc_line.
pub fn (m &FoldMap) is_line_hidden(doc_line int) !bool {
	pos := m.doc_to_visual(doc_line)!
	return pos.hidden
}

// doc_to_visual maps a line to its row; hidden lines map to their fold header.
pub fn (m &FoldMap) doc_to_visual(doc_line int) !VisualPos {
	m.check_line(doc_line)!
	j := lower_bound(m.hs, doc_line + 1)
	if j > 0 && doc_line <= m.he[j - 1] {
		head := m.hs[j - 1] - 1
		return VisualPos{ visual_row: head - m.cum[j - 1], doc_line: head, hidden: true, folded_by: head }
	}
	return VisualPos{ visual_row: doc_line - m.cum[j], doc_line: doc_line, folded_by: -1 }
}

// visual_to_doc maps a visual row to the document line shown there.
pub fn (m &FoldMap) visual_to_doc(visual_row int) !int {
	m.ready()!
	if visual_row < 0 || visual_row >= m.visible_line_count() {
		return error('foldmap: visual row out of range')
	}
	return visual_row + m.cum[lower_bound(m.hrow, visual_row)]
}

// visible_slice returns up to limit visible doc lines from first_visual on.
// A start at or past the end yields an empty slice, which suits paging.
pub fn (m &FoldMap) visible_slice(first_visual int, limit int) ![]int {
	m.ready()!
	if first_visual < 0 { return error('foldmap: negative first row') }
	if limit < 0 || limit > max_slice_rows { return error('foldmap: slice limit out of range') }
	visible := m.visible_line_count()
	if first_visual >= visible { return []int{} }
	count := if limit < visible - first_visual { limit } else { visible - first_visual }
	mut out := []int{cap: count}
	mut k := lower_bound(m.hrow, first_visual)
	mut doc := first_visual + m.cum[k]
	for _ in 0 .. count {
		out << doc
		doc++
		// Step over a hidden range as soon as its header has been emitted.
		if k < m.hs.len && doc == m.hs[k] {
			doc = m.he[k] + 1
			k++
		}
	}
	return out
}
