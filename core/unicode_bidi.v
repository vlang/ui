module ui

// BidiDirection sets the paragraph base direction for UAX #9 resolution.
// auto applies rules P2 and P3 (first strong character, defaulting to LTR).
pub enum BidiDirection {
	ltr
	rtl
	auto
}

enum BidiClass {
	l
	r
	al
	en
	es
	et
	an
	cs
	nsm
	bn
	b
	s
	ws
	on
	lre
	lro
	rle
	rlo
	pdf
	lri
	rli
	fsi
	pdi
}

struct BidiStatus {
	level    int
	override BidiClass = .on
	isolate  bool
}

// BidiParagraph holds resolved UAX #9 embedding levels and visual display order
// indexed in logical Unicode scalar (rune) positions. X9-removed explicit format
// and BN characters have level -1 and are omitted from visual_order.
pub struct BidiParagraph {
pub:
	base_level   int
	levels       []int
	visual_order []int
}

// BidiParagraphRange locates one UAX #9 P1 paragraph in logical scalar indices.
pub struct BidiParagraphRange {
pub:
	scalar_start int
	scalar_end   int
	paragraph    BidiParagraph
}

fn bidi_class(cp rune) BidiClass {
	v := int(cp)
	mut lo, mut hi := 0, bidi_class_ranges.len
	for lo < hi {
		mid := (lo + hi) / 2
		e := bidi_class_ranges[mid]
		r_lo := int((e >> 5) & 0x1fffff)
		if v < r_lo {
			hi = mid
		} else if v > r_lo + int(e >> 26) {
			lo = mid + 1
		} else {
			return unsafe { BidiClass(int(e & 0x1f)) }
		}
	}
	return .l
}

// bidi_find looks up cp in bidi_brackets (key at bit 1) or bidi_mirrors (key at
// bit 0). It indexes the fixed tables directly, because passing one as a []u64
// slice would copy the whole table on every call.
fn bidi_find(brackets bool, cp int) u64 {
	shift := if brackets { 1 } else { 0 }
	mut lo, mut hi := 0, if brackets { bidi_brackets.len } else { bidi_mirrors.len }
	for lo < hi {
		mid := (lo + hi) / 2
		e := if brackets { bidi_brackets[mid] } else { bidi_mirrors[mid] }
		key := int((e >> shift) & 0x1fffff)
		if cp < key {
			hi = mid
		} else if cp > key {
			lo = mid + 1
		} else {
			return e
		}
	}
	return 0
}

// bidi_mirror returns the Unicode 18.0.0 Bidi_Mirroring_Glyph code point for r,
// or r itself when Unicode defines no substitute code point (UAX #9 L4).
pub fn bidi_mirror(r rune) rune {
	cp := int(r)
	e := bidi_find(false, cp)
	return if e != 0 { rune(cp ^ int(e >> 21)) } else { r }
}

fn bidi_isolate(t BidiClass) bool {
	return t in [.lri, .rli, .fsi]
}

fn bidi_removed(t BidiClass) bool {
	return t in [.lre, .rle, .lro, .rlo, .pdf, .bn]
}

fn bidi_neutral(t BidiClass) bool {
	return t in [.b, .s, .ws, .on, .lri, .rli, .fsi, .pdi]
}

fn bidi_strong(t BidiClass) BidiClass {
	return if t in [.en, .an, .al] { .r } else { t }
}

fn bidi_edge(a int, b int) BidiClass {
	m := if a > b { a } else { b }
	return if m % 2 == 0 { .l } else { .r }
}

fn bidi_neighbor(active []bool, explicit []int, base int, start int, step int, limit int) int {
	for j := start; j != limit; j += step {
		if active[j] {
			return explicit[j]
		}
	}
	return base
}

// bidi_first_strong applies P2/P3 to [start..end), jumping over nested isolates.
fn bidi_first_strong(types []BidiClass, matching []int, start int, end int) int {
	for i := start; i < end; i++ {
		t := types[i]
		if bidi_isolate(t) {
			i = if matching[i] < 0 { end } else { matching[i] }
		} else if t in [.l, .r, .al] {
			return if t == .l { 0 } else { 1 }
		}
	}
	return 0
}

// bidi_paragraph resolves a single paragraph according to Unicode 18.0.0 UAX #9 (P2-L2).
// It returns an error for a paragraph separator before the end of the text (a
// final CRLF is one separator); use bidi_paragraphs for multi-paragraph text.
pub fn bidi_paragraph(text string, dir BidiDirection) !BidiParagraph {
	runes := text.runes()
	if bidi_paragraph_end(runes, 0) != runes.len {
		return error('bidi_paragraph: paragraph separator before the end of the text')
	}
	return bidi_paragraph_runes(runes, dir)
}

// bidi_paragraph_end returns the index after the first P1 paragraph separator at
// or after start (CRLF counts as one), or runes.len when there is none.
fn bidi_paragraph_end(runes []rune, start int) int {
	for i in start .. runes.len {
		if bidi_class(runes[i]) == .b {
			crlf := runes[i] == `\r` && i + 1 < runes.len && runes[i + 1] == `\n`
			return if crlf { i + 2 } else { i + 1 }
		}
	}
	return runes.len
}

fn bidi_paragraph_runes(runes []rune, dir BidiDirection) BidiParagraph {
	original := runes.map(bidi_class(it))
	n := runes.len
	mut matching := []int{len: n, init: -1}
	mut iso_stack := []int{}
	for i, t in original {
		if bidi_isolate(t) {
			iso_stack << i
		} else if t == .pdi && iso_stack.len > 0 {
			open := iso_stack.pop()
			matching[open], matching[i] = i, open
		}
	}
	base := match dir {
		.ltr { 0 }
		.rtl { 1 }
		else { bidi_first_strong(original, matching, 0, n) }
	}
	mut types := original.clone()
	mut levels := []int{len: n, init: base}
	mut stack := [BidiStatus{base, .on, false}]
	mut over_iso, mut over_emb, mut valid_iso := 0, 0, 0
	for i, orig in original {
		cur := stack.last()
		levels[i] = cur.level
		mut t := orig
		if orig == .fsi {
			end := if matching[i] < 0 { n } else { matching[i] }
			t = if bidi_first_strong(original, matching, i + 1, end) == 1 { .rli } else { .lri }
		}
		if t in [.rle, .lre, .rlo, .lro] || bidi_isolate(t) {
			is_iso := bidi_isolate(t)
			next := if t in [.rle, .rlo, .rli] { (cur.level + 1) | 1 } else { (cur.level + 2) & ~1 }
			if is_iso && cur.override != .on {
				types[i] = cur.override
			}
			if next <= 125 && over_iso == 0 && over_emb == 0 {
				ov := match t {
					.lro { BidiClass.l }
					.rlo { BidiClass.r }
					else { BidiClass.on }
				}
				stack << BidiStatus{next, ov, is_iso}
				if is_iso {
					valid_iso++
				}
			} else if is_iso {
				over_iso++
			} else if over_iso == 0 {
				over_emb++
			}
		} else if t == .pdi {
			if over_iso > 0 {
				over_iso--
			} else if valid_iso > 0 {
				over_emb = 0
				for !stack.last().isolate {
					stack.pop()
				}
				stack.pop()
				valid_iso--
			}
			levels[i] = stack.last().level
			if stack.last().override != .on {
				types[i] = stack.last().override
			}
		} else if t == .pdf {
			if over_iso == 0 {
				if over_emb > 0 {
					over_emb--
				} else if stack.len > 1 && !stack.last().isolate {
					stack.pop()
				}
			}
		} else if t == .b {
			levels[i] = base
		} else if t != .bn && cur.override != .on {
			types[i] = cur.override
		}
	}
	// X9 removal precedes level runs so removed controls cannot split a run.
	active := original.map(!bidi_removed(it))
	mut runs := [][]int{}
	mut run_of := []int{len: n, init: -1}
	mut last_lvl := -1
	for i in 0 .. n {
		if active[i] {
			if levels[i] != last_lvl {
				runs << []int{}
				last_lvl = levels[i]
			}
			runs[runs.len - 1] << i
			run_of[i] = runs.len - 1
		}
	}
	mut next_run := []int{len: runs.len, init: -1}
	mut incoming := []bool{len: runs.len}
	for id, run in runs {
		last := run.last()
		if bidi_isolate(original[last]) && matching[last] >= 0 && run_of[matching[last]] >= 0 {
			next_run[id] = run_of[matching[last]]
			incoming[next_run[id]] = true
		}
	}
	explicit := levels.clone()
	for id in 0 .. runs.len {
		if !incoming[id] {
			mut seq := []int{}
			for rid := id; rid >= 0; rid = next_run[rid] {
				seq << runs[rid]
			}
			first, last := seq[0], seq.last()
			prev_lvl := bidi_neighbor(active, explicit, base, first - 1, -1, -1)
			next_lvl := if bidi_isolate(original[last]) {
				base
			} else {
				bidi_neighbor(active, explicit, base, last + 1, 1, n)
			}
			bidi_resolve_sequence(runes, original, seq, bidi_edge(explicit[first], prev_lvl),
				bidi_edge(explicit[last], next_lvl), mut types, mut levels)
		}
	}
	for i, t in original {
		if bidi_removed(t) {
			levels[i] = -1
		}
	}
	order := bidi_line_order(base, original, 0, n, mut levels)
	return BidiParagraph{base, levels, order}
}

fn bidi_resolve_sequence(runes []rune, original []BidiClass, seq []int, sos BidiClass, eos BidiClass, mut types []BidiClass, mut levels []int) {
	// W1 retains the preceding type except across isolate boundaries.
	mut prev := sos
	for i in seq {
		if types[i] == .nsm {
			types[i] = if bidi_isolate(prev) || prev == .pdi { .on } else { prev }
		}
		prev = types[i]
	}
	// W2/W3: convert EN after AL to AN, and convert AL to R in one pass.
	mut strong := sos
	for i in seq {
		if types[i] == .en && strong == .al {
			types[i] = .an
		} else if types[i] == .al {
			strong = .al
			types[i] = .r
		} else if types[i] in [.l, .r] {
			strong = types[i]
		}
	}
	for p in 1 .. seq.len - 1 {
		i := seq[p]
		left, right := types[seq[p - 1]], types[seq[p + 1]]
		if types[i] == .es && left == .en && right == .en {
			types[i] = .en
		} else if types[i] == .cs && left == right && left in [.en, .an] {
			types[i] = left
		}
	}
	for p := 0; p < seq.len; {
		if types[seq[p]] == .et {
			start := p
			for p < seq.len && types[seq[p]] == .et {
				p++
			}
			left := if start == 0 { sos } else { types[seq[start - 1]] }
			right := if p == seq.len { eos } else { types[seq[p]] }
			if left == .en || right == .en {
				for q in start .. p {
					types[seq[q]] = .en
				}
			}
		} else {
			p++
		}
	}
	// W6/W7: remaining separators/terminators become ON; EN after L becomes L.
	strong = sos
	for i in seq {
		if types[i] in [.es, .et, .cs] {
			types[i] = .on
		} else if types[i] == .en && strong == .l {
			types[i] = .l
		} else if types[i] in [.l, .r] {
			strong = types[i]
		}
	}
	bidi_resolve_brackets(runes, original, seq, sos, mut types, levels)
	for p := 0; p < seq.len; {
		if bidi_neutral(types[seq[p]]) {
			start := p
			for p < seq.len && bidi_neutral(types[seq[p]]) {
				p++
			}
			left := bidi_strong(if start == 0 { sos } else { types[seq[start - 1]] })
			right := bidi_strong(if p == seq.len { eos } else { types[seq[p]] })
			resolved := if left == right { left } else { bidi_edge(levels[seq[start]], 0) }
			for q in start .. p {
				types[seq[q]] = resolved
			}
		} else {
			p++
		}
	}
	for i in seq {
		if levels[i] % 2 == 0 {
			if types[i] == .r {
				levels[i]++
			} else if types[i] in [.en, .an] {
				levels[i] += 2
			}
		} else if types[i] in [.l, .en, .an] {
			levels[i]++
		}
	}
}

fn bidi_canon(cp int) int {
	return if cp == 0x2329 || cp == 0x232a { cp + 0xcdf } else { cp }
}

fn bidi_resolve_brackets(runes []rune, original []BidiClass, seq []int, sos BidiClass, mut types []BidiClass, levels []int) {
	mut stack := []int{}
	mut pairs := []u64{} // (u64(open) << 32) | u64(close)
	for p, i in seq {
		cp := int(runes[i])
		e := if types[i] == .on { bidi_find(true, cp) } else { u64(0) }
		if e == 0 {
			continue
		}
		if (e & 1) != 0 {
			// UAX #9 BD16: stack overflow (> 63 entries) aborts bracket resolution for this sequence.
			if stack.len >= 63 {
				return
			}
			stack << p
		} else {
			want := bidi_canon(cp)
			for k := stack.len - 1; k >= 0; k-- {
				open_cp := int(runes[seq[stack[k]]])
				oe := bidi_find(true, open_cp)
				if bidi_canon(open_cp ^ int(oe >> 22)) == want {
					pairs << (u64(stack[k]) << 32) | u64(p)
					stack.trim(k)
					break
				}
			}
		}
	}
	pairs.sort()
	for pair in pairs {
		open, close := int(pair >> 32), int(pair & 0xffffffff)
		emb := bidi_edge(levels[seq[open]], 0)
		opp := if emb == .l { BidiClass.r } else { BidiClass.l }
		mut has_emb, mut has_opp := false, false
		for q in open + 1 .. close {
			t := bidi_strong(types[seq[q]])
			has_emb = has_emb || t == emb
			has_opp = has_opp || t == opp
		}
		mut resolved := BidiClass.on
		if has_emb {
			resolved = emb
		} else if has_opp {
			mut prec := sos
			for q := open - 1; q >= 0; q-- {
				t := bidi_strong(types[seq[q]])
				if t in [.l, .r] {
					prec = t
					break
				}
			}
			resolved = if prec == opp { opp } else { emb }
		}
		if resolved != .on {
			for pos in [open, close] {
				types[seq[pos]] = resolved
				for q := pos + 1; q < seq.len && original[seq[q]] == .nsm; q++ {
					types[seq[q]] = resolved
				}
			}
		}
	}
}

// bidi_line applies UAX #9 L1 and L2 to one laid-out line slice [start..end) of
// a resolved paragraph (in logical scalar indices). Returned levels retain full
// paragraph indices so a renderer can map visual scalars back to source offsets.
pub fn bidi_line(paragraph BidiParagraph, text string, start int, end int) !BidiParagraph {
	runes := text.runes()
	types := runes.map(bidi_class(it))
	if paragraph.base_level !in [0, 1] || start < 0 || end < start || end > types.len
		|| types.len != paragraph.levels.len || bidi_paragraph_end(runes, 0) != runes.len {
		return error('invalid bidi line input')
	}
	for i, t in types {
		lvl := paragraph.levels[i]
		if (bidi_removed(t) && lvl != -1) || (!bidi_removed(t) && (lvl < 0 || lvl > 126)) {
			return error('invalid bidi line input')
		}
	}
	mut levels := paragraph.levels.clone()
	order := bidi_line_order(paragraph.base_level, types, start, end, mut levels)
	return BidiParagraph{paragraph.base_level, levels, order}
}

fn bidi_reset_l1(types []BidiClass, start int, from int, base_level int, mut levels []int) {
	for j := from; j >= start; j-- {
		if !(types[j] in [.ws, .lri, .rli, .fsi, .pdi] || bidi_removed(types[j])) {
			break
		}
		if levels[j] >= 0 {
			levels[j] = base_level
		}
	}
}

// bidi_line_order applies L1 to levels[start..end) in place and returns its L2 order.
fn bidi_line_order(base_level int, types []BidiClass, start int, end int, mut levels []int) []int {
	for i in start .. end {
		if types[i] in [.b, .s] {
			levels[i] = base_level
			bidi_reset_l1(types, start, i - 1, base_level, mut levels)
		}
	}
	bidi_reset_l1(types, start, end - 1, base_level, mut levels)
	mut order := []int{}
	mut maximum, mut min_odd := 0, 127
	for i in start .. end {
		if levels[i] >= 0 {
			order << i
			if levels[i] > maximum {
				maximum = levels[i]
			}
			if levels[i] % 2 == 1 && levels[i] < min_odd {
				min_odd = levels[i]
			}
		}
	}
	for level := maximum; level >= min_odd; level-- {
		for p := 0; p < order.len; {
			if levels[order[p]] >= level {
				first := p
				for p < order.len && levels[order[p]] >= level {
					p++
				}
				order[first..p].reverse_in_place()
			} else {
				p++
			}
		}
	}
	return order
}

// bidi_paragraphs splits text into UAX #9 P1 paragraphs (keeping CRLF as a
// single paragraph separator) and resolves each paragraph independently.
pub fn bidi_paragraphs(text string, dir BidiDirection) []BidiParagraphRange {
	return bidi_paragraphs_runes(text.runes(), dir)
}

fn bidi_paragraphs_runes(runes []rune, dir BidiDirection) []BidiParagraphRange {
	mut result := []BidiParagraphRange{}
	for start := 0; start < runes.len; {
		end := bidi_paragraph_end(runes, start)
		result << BidiParagraphRange{start, end, bidi_paragraph_runes(runes[start..end], dir)}
		start = end
	}
	return result
}

// bidi_mark_joins reports whether the NSM at p follows a base on its line [start..p),
// skipping X9-removed characters; a mark that opens an isolate's content has none.
fn bidi_mark_joins(types []BidiClass, start int, p int) bool {
	mut q := p - 1
	for q >= start && bidi_removed(types[q]) {
		q--
	}
	return types[p] == .nsm && q >= start && !bidi_isolate(types[q])
}

// bidi_reorder returns text in visual display order per UAX #9 P1-L4. Lines end after
// U+000B, U+000C and U+2028, and those breaks and paragraph separators stay at the end
// of their line. NSM marks follow their base even across X9-removed characters (L3), and
// odd-level characters with a Bidi_Mirroring_Glyph use that substitute code point (L4).
pub fn bidi_reorder(text string, dir BidiDirection) string {
	runes := text.runes()
	mut output := []rune{cap: runes.len}
	for range in bidi_paragraphs_runes(runes, dir) {
		part := runes[range.scalar_start..range.scalar_end]
		types := part.map(bidi_class(it))
		mut levels := range.paragraph.levels.clone()
		for start := 0; start < part.len; {
			mut end := start
			for end < part.len && types[end] != .b && int(part[end]) !in [0x0b, 0x0c, 0x2028] {
				end++
			}
			for scalar in bidi_line_order(range.paragraph.base_level, types, start, end, mut levels) {
				if bidi_mark_joins(types, start, scalar) {
					continue
				}
				for p := scalar; p < end; p++ {
					if p > scalar && !bidi_removed(types[p]) && !bidi_mark_joins(types, start, p) {
						break
					}
					if !bidi_removed(types[p]) {
						output << if levels[p] % 2 == 1 { bidi_mirror(part[p]) } else { part[p] }
					}
				}
			}
			if end < part.len {
				output << part[end]
			}
			start = end + 1
		}
	}
	return output.string()
}
