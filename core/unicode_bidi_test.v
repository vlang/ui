module ui

fn test_bidi_empty_and_pure_ltr_ascii() ! {
	empty_auto := bidi_paragraph('', .auto)!
	assert empty_auto.base_level == 0
	assert empty_auto.levels == []int{}
	assert empty_auto.visual_order == []int{}
	assert bidi_paragraph('', .rtl)!.base_level == 1
	assert bidi_paragraphs('', .auto).len == 0
	assert bidi_reorder('', .auto) == ''

	plain := bidi_paragraph('Hello, world! (123)', .auto)!
	assert plain.base_level == 0
	assert plain.levels == []int{len: 19, init: 0}
	assert plain.visual_order == [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17,
		18]
	assert bidi_reorder('Hello, world! (123)', .auto) == 'Hello, world! (123)'
}

fn test_bidi_auto_direction_and_isolate_skip_p2_p3() ! {
	// P2/P3 picks the first strong L, R, or AL character outside isolates.
	assert bidi_paragraph('123 שלום', .auto)!.base_level == 1
	assert bidi_paragraph('123 مرحبا', .auto)!.base_level == 1
	assert bidi_paragraph('123 abc שלום', .auto)!.base_level == 0
	assert bidi_paragraph('12345 !@#', .auto)!.base_level == 0
	// Isolate contents are skipped when determining paragraph base level.
	assert bidi_paragraph('\u2066שלום\u2069 hello', .auto)!.base_level == 0
	assert bidi_paragraph('\u2066hello\u2069 שלום', .auto)!.base_level == 1
	// Unmatched isolate hides the rest of the paragraph from P2/P3; unmatched PDI is ignored by P2.
	assert bidi_paragraph('\u2066שלום', .auto)!.base_level == 0
	assert bidi_paragraph('\u2069א', .auto)!.base_level == 1
	// FSI stops scanning at its matching PDI (X5c), so '!' stays in an LRI (level 2) not RLI (level 1).
	assert bidi_paragraph('\u2068!\u2069א', .ltr)!.levels == [0, 2, 0, 1]
	// FSI jumps over a nested isolate to its PDI, so the L after it makes the FSI an LRI.
	assert bidi_paragraph('\u2068\u2066\u05d0\u2069b\u2069', .rtl)!.levels == [1, 2, 5, 2, 2, 1]
	// Explicit direction overrides auto detection.
	assert bidi_paragraph('hello', .rtl)!.base_level == 1
	assert bidi_paragraph('שלום', .ltr)!.base_level == 0
}

fn test_bidi_numbers_weak_types_and_separators_w1_w7() ! {
	// European numbers inside RTL stay LTR at level 2 (W2/I2).
	p_he := bidi_paragraph('שלום 123', .rtl)!
	assert p_he.base_level == 1
	assert p_he.levels == [1, 1, 1, 1, 1, 2, 2, 2]
	assert p_he.visual_order == [5, 6, 7, 4, 3, 2, 1, 0]
	assert bidi_reorder('שלום 123', .rtl) == '123 םולש'

	// Arabic-Indic and European numbers after AL become AN (W2) so ET '$' stays neutral (unlike after R).
	p_ar := bidi_paragraph('مرحبا 12.5', .auto)!
	assert p_ar.base_level == 1
	assert p_ar.levels == [1, 1, 1, 1, 1, 1, 2, 2, 2, 2]
	assert bidi_reorder('مرحبا 12.5', .auto) == '12.5 ابحرم'
	assert bidi_paragraph('א $1', .rtl)!.levels == [1, 1, 2, 2]
	assert bidi_paragraph('م $1', .rtl)!.levels == [1, 1, 1, 2]
	// In an LTR paragraph only W3 (AL to R) and W1 (NSM takes its base type) lift
	// Arabic and a trailing niqqud to odd levels; RTL paragraphs hide both rules.
	assert bidi_paragraph('م שָ a', .ltr)!.levels == [1, 1, 1, 1, 0, 0]

	// W4/W5: ES between EN and ET adjacent to EN stay numeric; W7: EN after L becomes L.
	p_num := bidi_paragraph('א +100% ב', .rtl)!
	assert p_num.levels == [1, 1, 1, 2, 2, 2, 2, 1, 1]
	p_es := bidi_paragraph('א 1+2 ב', .rtl)!
	assert p_es.levels == [1, 1, 2, 2, 2, 1, 1]
	p_w7 := bidi_paragraph('a 123', .ltr)!
	assert p_w7.levels == [0, 0, 0, 0, 0]
}

fn test_bidi_explicit_embeddings_overrides_and_isolates_x1_x10() ! {
	// X9 removes LRE/RLE/LRO/RLO/PDF/BN with level -1 and omits them from visual_order.
	p_rlo := bidi_paragraph('a\u202ebc\u202cd', .ltr)!
	assert p_rlo.levels == [0, -1, 1, 1, -1, 0]
	assert p_rlo.visual_order == [0, 3, 2, 5]
	assert bidi_reorder('a\u202ebc\u202cd', .ltr) == 'acbd'

	// LRO forces RTL letters to behave as strong L inside an RTL paragraph.
	p_lro := bidi_paragraph('\u202dאב\u202c', .rtl)!
	assert p_lro.levels == [-1, 2, 2, -1]
	assert p_lro.visual_order == [1, 2]
	assert bidi_reorder('\u202dאב\u202c', .rtl) == 'אב'

	// Isolates (FSI/LRI/RLI/PDI) keep level >= 0 and isolate surrounding neutrals.
	p_fsi := bidi_paragraph('a \u2068שלום\u2069 b', .ltr)!
	assert p_fsi.base_level == 0
	assert p_fsi.levels == [0, 0, 0, 1, 1, 1, 1, 0, 0, 0]
	assert p_fsi.visual_order == [0, 1, 2, 6, 5, 4, 3, 7, 8, 9]

	// Deep embedding overflow past level 125 stays bounded, and L2 preserves all-even level 126 runs.
	deep := '\u202b'.repeat(70) + 'a' + '\u202c'.repeat(70)
	p_deep := bidi_paragraph(deep, .ltr)!
	assert p_deep.levels[70] == 126
	assert p_deep.visual_order == [70]
	deep_pair := '\u202b'.repeat(63) + 'ab'
	p_pair := bidi_paragraph(deep_pair, .ltr)!
	assert p_pair.levels[63..] == [126, 126]
	assert p_pair.visual_order == [63, 64]
	assert bidi_reorder(deep_pair, .ltr) == 'ab'
	assert bidi_paragraph('\u202a'.repeat(62) + '\u0660\u0661', .ltr)!.visual_order == [
		62,
		63,
	]
}

fn test_bidi_paired_brackets_n0_canonical_and_bd16_overflow() ! {
	// N0 resolves paired brackets around RTL text in an RTL paragraph to R and mirrors on L4.
	p := bidi_paragraph('שלום (123)', .rtl)!
	assert p.levels == [1, 1, 1, 1, 1, 1, 2, 2, 2, 1]
	assert bidi_reorder('שלום (123)', .rtl) == '(123) םולש'

	// Canonical equivalence between U+2329/U+232A and U+3008/U+3009 (N0 / BD16).
	// In LTR embedding after alef (U+05D0), canonical pairing resolves U+3009 (index 4) to R (level 1);
	// without canonical pairing it stays neutral between R and L -> level 0.
	p_canon := bidi_paragraph('א \u2329א\u3009 b', .ltr)!
	assert p_canon.levels[4] == 1

	// BD16 fixed 63-entry bracket stack: 63 nested pairs resolve; 64th aborts BD16 for the sequence.
	s63 := 'a' + '('.repeat(63) + 'b' + ')'.repeat(63)
	p63 := bidi_paragraph(s63, .rtl)!
	assert p63.levels[p63.levels.len - 1] == 2

	s64 := 'a' + '('.repeat(64) + 'b' + ')'.repeat(64)
	p64 := bidi_paragraph(s64, .rtl)!
	assert p64.levels[p64.levels.len - 1] == 1

	// BD16 overflow discards earlier completed pairs in the same isolating run sequence.
	// Without overflow, '(' bet ')' after alef resolves ')' (index 3) to R (level 1) by N0c;
	// when the 64th nested '(' overflows BD16, ')' stays neutral between R and L -> level 0.
	assert bidi_paragraph('א(ב)a', .ltr)!.levels[3] == 1
	s_prior := 'א(ב)a' + '('.repeat(64) + 'a' + ')'.repeat(64)
	assert bidi_paragraph(s_prior, .ltr)!.levels[3] == 0
}

fn test_bidi_line_wrapping_and_l1_whitespace_reset() ! {
	text := 'שלום   שלום'
	p := bidi_paragraph(text, .ltr)!
	assert p.levels == [1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1]

	// Wrapping after the spaces resets trailing whitespace on line 1 to base_level (0).
	line1 := bidi_line(p, text, 0, 7) or { panic(err) }
	assert line1.levels[0..7] == [1, 1, 1, 1, 0, 0, 0]
	assert line1.visual_order == [3, 2, 1, 0, 4, 5, 6]

	line2 := bidi_line(p, text, 7, 11) or { panic(err) }
	assert line2.visual_order == [10, 9, 8, 7]

	// Empty line slice succeeds cleanly.
	empty := bidi_line(p, text, 4, 4) or { panic(err) }
	assert empty.visual_order == []int{}

	// Out-of-bounds, inverted, length-mismatched, and invalid base_level calls return errors.
	mut bad_count := 0
	for args in [[-1, 2], [5, 3], [0, 12]] {
		bidi_line(p, text, args[0], args[1]) or {
			bad_count++
			continue
		}
	}
	assert bad_count == 3
	mut mismatch := false
	bidi_line(p, 'short', 0, 2) or { mismatch = true }
	assert mismatch
	mut bad_base := false
	bidi_line(BidiParagraph{ base_level: 3, levels: [0] }, 'a', 0, 1) or { bad_base = true }
	assert bad_base
	mut bad_level := false
	bidi_line(BidiParagraph{ base_level: 0, levels: [200] }, 'a', 0, 1) or { bad_level = true }
	assert bad_level
	mut bad_removed := false
	bidi_line(BidiParagraph{ base_level: 0, levels: [-1] }, 'a', 0, 1) or { bad_removed = true }
	assert bad_removed
	mut bad_non_removed := false
	bidi_line(BidiParagraph{ base_level: 0, levels: [0] }, '\u202e', 0, 1) or {
		bad_non_removed = true
	}
	assert bad_non_removed
	mut bad_outside := false
	bidi_line(BidiParagraph{ base_level: 0, levels: [0, 200] }, 'ab', 0, 1) or {
		bad_outside = true
	}
	assert bad_outside
}

fn test_bidi_paragraphs_crlf_and_reorder_l3_l4() ! {
	// P1 keeps CRLF as a single paragraph separator and preserves line breaks during reorder.
	multi := 'שלום\r\nעולם\n\nhello'
	paras := bidi_paragraphs(multi, .auto)
	assert paras.len == 4
	assert paras[0].scalar_start == 0 && paras[0].scalar_end == 6 && paras[0].paragraph.base_level == 1
	assert paras[1].scalar_start == 6 && paras[1].scalar_end == 11 && paras[1].paragraph.base_level == 1
	assert paras[2].scalar_start == 11 && paras[2].scalar_end == 12 && paras[2].paragraph.base_level == 0
	assert paras[3].scalar_start == 12 && paras[3].scalar_end == 17 && paras[3].paragraph.base_level == 0
	assert bidi_reorder(multi, .auto) == 'םולש\r\nםלוע\n\nhello'

	// bidi_paragraph and bidi_line refuse a paragraph separator before the end of the text;
	// a final CRLF is one separator.
	mut refused := 0
	for text in ['\u202b\u05d0\nb', '123\n\u05d0', 'a\n\r', 'a\u2029b'] {
		bidi_paragraph(text, .auto) or {
			refused++
			continue
		}
	}
	assert refused == 4
	assert bidi_paragraph('\u05d0\r\n', .auto)!.levels == [1, 1, 1]
	mut line_refused := false
	bidi_line(BidiParagraph{ base_level: 0, levels: [0, 0, 0] }, 'a\nb', 0, 3) or {
		line_refused = true
	}
	assert line_refused

	// U+2028, U+000C and U+000B end a line: each line is reordered on its own and the
	// break stays at the end of its line, even in an RTL paragraph.
	assert bidi_reorder('\u05d0\u2028\u05d1', .auto) == '\u05d0\u2028\u05d1'
	assert bidi_reorder('\u05d0\u05d1 \u2028a\x0cb\x0bc', .rtl) == ' \u05d1\u05d0\u2028a\x0cb\x0bc'

	// L3 keeps NSM combining marks (Hebrew niqqud) after their base consonant in RTL visual order,
	// including across X9-removed format/BN characters such as soft hyphen (U+00AD).
	niqqud := '\u05e9\u05b8\u05dc\u05d5\u05b9\u05dd'
	assert bidi_reorder(niqqud, .rtl) == '\u05dd\u05d5\u05b9\u05dc\u05e9\u05b8'
	assert bidi_reorder('א\u00ad\u05b8', .rtl).runes() == [`\u05d0`, `\u05b8`]
	// A mark follows its base, at the base's place, when an X9-removed control gives it
	// another level, and a mark that opens an isolate's content stays inside the isolate.
	assert bidi_reorder('\u05d0\u202b\u05b8', .auto) == '\u05d0\u05b8'
	assert bidi_reorder('\u05d0\u202a\u05b8b', .rtl) == 'b\u05d0\u05b8'
	assert bidi_reorder('\u05d0\u2066\u05b8b\u2069', .rtl) == '\u2069\u05b8b\u2066\u05d0'

	// L4 Bidi_Mirroring_Glyph covers ASCII and Unicode brackets; mirrored glyphs with no substitute
	// code point (such as U+222B integral) are returned unchanged for renderer-level mirroring.
	assert bidi_mirror(`(`) == `)`
	assert bidi_mirror(`)`) == `(`
	assert bidi_mirror(`[`) == `]`
	assert bidi_mirror(`<`) == `>`
	assert bidi_mirror(`\u2264`) == `\u2265`
	assert bidi_mirror(`\u222b`) == `\u222b`
	assert bidi_reorder('\u222b', .rtl) == '\u222b'
	assert bidi_mirror(`A`) == `A`
	assert bidi_mirror(`א`) == `א`
	assert bidi_unicode_version == '18.0.0'
}
