module displaywidth

fn test_unicode_version_constant() {
	assert unicode_version == '18.0.0'
}

fn test_ascii_printable_and_controls() {
	for c in u32(0x20) .. u32(0x7f) {
		r := rune(c)
		s := r.str()
		assert !is_wide(r)
		assert !is_zero_width(r)
		assert cluster_width(s) == 1
		assert text_width(s) == 1
	}
	for c in u32(0x00) .. u32(0x20) {
		r := rune(c)
		s := r.str()
		assert !is_wide(r)
		assert is_zero_width(r)
		assert cluster_width(s) == 0
		assert text_width(s) == 0
	}
	for c in u32(0x7f) .. u32(0xa0) {
		r := rune(c)
		s := r.str()
		assert !is_wide(r)
		assert is_zero_width(r)
		assert cluster_width(s) == 0
		assert text_width(s) == 0
	}
	assert cluster_width('') == 0
	assert text_width('') == 0
	assert cluster_width('\r\n') == 0
	assert text_width('\r\n') == 0
	assert text_width('hello, world!') == 13
	assert text_width('\x00a\tb\nc\r\nd\x1be\x7f') == 5
	// A string with a non-ASCII byte goes through the cluster scanner, where
	// U+001F and DEL must be controls too.
	assert text_width('a\u0080\u0085\u009fb\x1f\x7f') == 2
}

fn test_zero_width_combining_extend_zwj_and_controls() {
	zero_cps := [
		rune(0x00ad), // soft hyphen (GCB=Control)
		rune(0x0300), // combining grave
		rune(0x0301), // combining acute
		rune(0x0308), // combining diaeresis
		rune(0x061c), // arabic letter mark
		rune(0x200b), // zero-width space
		rune(0x200c), // ZWNJ
		rune(0x200d), // ZWJ
		rune(0x200e), // LRM
		rune(0x200f), // RLM
		rune(0x202a), // LRE
		rune(0x202e), // RLO
		rune(0x2060), // word joiner
		rune(0x2066), // LRI
		rune(0x2069), // PDI
		rune(0x20e3), // combining enclosing keycap
		rune(0x302a), // ideographic level tone mark (Mn, EAW=W)
		rune(0x3099), // combining katakana-hiragana voiced mark (Mn, EAW=W)
		rune(0x309a), // combining katakana-hiragana semi-voiced mark (Mn, EAW=W)
		rune(0xfe00), // VS1
		rune(0xfe0e), // VS15
		rune(0xfe0f), // VS16
		rune(0xfeff), // BOM
		rune(0x16fe4), // Khitan small script filler (Mn, EAW=W)
		rune(0x1f3fb), // Fitzpatrick skin tone 1-2 (Extend)
		rune(0x1f3ff), // Fitzpatrick skin tone 6 (Extend)
		rune(0xe0100), // VS17
		rune(0xe01ef), // VS256
	]
	for cp in zero_cps {
		s := cp.str()
		assert is_zero_width(cp)
		assert !is_wide(cp)
		assert cluster_width(s) == 0
		assert text_width(s) == 0
	}
	assert cluster_width('\u0301\u0302') == 0
	assert cluster_width('\u200d\ufe0f') == 0
	assert text_width('\u0301\u0302\ufe0f') == 0
	assert cluster_width('e\u0301') == 1
	assert cluster_width('e\u0301\u0308\u0323') == 1
	assert cluster_width('中\u0301\u0308') == 2
	assert cluster_width('a\u3099') == 1
	assert text_width('a\u3099b') == 2
	assert text_width('a\U0001f3fdb') == 2
	assert text_width('ae\u0301中') == 4
}

fn test_unicode_18_wide_fullwidth_and_range_boundaries() {
	wide_cps := [
		rune(0x1100), // Hangul Jamo L start
		rune(0x115f), // Hangul Jamo L end
		rune(0x3000), // ideographic space
		rune(0x3042), // Hiragana A
		rune(0x30a2), // Katakana A
		rune(0x4e2d), // CJK Zhong
		rune(0xac00), // Hangul syllable start
		rune(0xd55c), // Hangul Han
		rune(0xd7a3), // Hangul syllable end
		rune(0xff01), // fullwidth !
		rune(0xff21), // fullwidth A
		rune(0x18e00), // Unicode 18.0 wide block start
		rune(0x19191), // Unicode 18.0 wide block end
		rune(0x1fae0), // melting face (Unicode 14.0)
		rune(0x1fae8), // shaking face (Unicode 15.0)
		rune(0x1fa89), // harp (Unicode 16.0)
		rune(0x1fac6), // fingerprint (Unicode 16.0)
		rune(0x1fadf), // splatter (Unicode 16.0)
		rune(0x1fac8), // hairy creature (Unicode 17.0)
		rune(0x1faea), // distorted face (Unicode 17.0)
		rune(0x1faef), // fight cloud (Unicode 17.0)
		rune(0x1faeb), // Unicode 18.0 emoji
		rune(0x1faf9), // Unicode 18.0 emoji
		rune(0x1fafa), // Unicode 18.0 emoji
		rune(0x20000), // CJK Extension B start
		rune(0x3fffd), // Plane 3 wide end
	]
	for cp in wide_cps {
		s := cp.str()
		assert is_wide(cp)
		assert !is_zero_width(cp)
		assert cluster_width(s) == 2
		assert text_width(s) == 2
	}
	narrow_cps := [
		rune(0x00b1), // plus-minus (East Asian Ambiguous)
		rune(0x03b1), // Greek alpha (Ambiguous)
		rune(0x10ff), // just below 0x1100
		rune(0x1160), // just above 0x115f
		rune(0x2500), // box drawing (Ambiguous)
		rune(0xff71), // halfwidth Katakana A
		rune(0x1fac7), // gap between 0x1fac6 and 0x1fac8
		rune(0x1fac9), // just above 0x1fac8
		rune(0x1faec), // just above 0x1faeb
		rune(0x1fafb), // just above 0x1fafa
		rune(0x3fffe), // just above 0x3fffd
	]
	for cp in narrow_cps {
		s := cp.str()
		assert !is_wide(cp)
		assert !is_zero_width(cp)
		assert cluster_width(s) == 1
		assert text_width(s) == 1
	}
	// Out-of-range and surrogate values never report wide or zero-width.
	for bad in [rune(-1), rune(0xd800), rune(0xdfff), rune(0x110000), rune(0x7fffffff)] {
		assert !is_wide(bad)
		assert !is_zero_width(bad)
	}
	assert text_width('a🫠b🫨cＡｱ±　') == 13
}

fn test_emoji_presentation_selectors() {
	// Text default non-wide bases stay 1 alone and with U+FE0E, widen to 2 with U+FE0F.
	assert cluster_width('❤') == 1
	assert cluster_width('❤\ufe0e') == 1
	assert cluster_width('❤\ufe0f') == 2
	assert cluster_width('☀') == 1
	assert cluster_width('☀\ufe0e') == 1
	assert cluster_width('☀\ufe0f') == 2
	assert cluster_width('©') == 1
	assert cluster_width('©\ufe0e') == 1
	assert cluster_width('©\ufe0f') == 2
	assert cluster_width('a\ufe0e') == 1
	assert cluster_width('1\u20e3') == 1
	assert cluster_width('1\ufe0f\u20e3') == 2
	assert cluster_width('#\ufe0f\u20e3') == 2
	assert cluster_width('*\ufe0f\u20e3') == 2
	// Wide bases remain 2 with U+FE0E; later variation selector overrides earlier one.
	assert cluster_width('⭐\ufe0e') == 2
	assert cluster_width('中\ufe0e') == 2
	assert cluster_width('❤\ufe0f\ufe0e') == 1
	assert cluster_width('❤\ufe0e\ufe0f') == 2
	// Standalone presentation selectors have no base and measure 0.
	assert cluster_width('\ufe0f') == 0
	assert cluster_width('\ufe0e') == 0
	assert text_width('❤\ufe0e❤\ufe0f1\ufe0f\u20e3') == 5
}

fn test_zwj_emoji_sequences() {
	assert cluster_width('👨‍👩‍👧') == 2
	assert text_width('👨‍👩‍👧') == 2
	assert text_width('👨‍👩‍👧‍👦') == 2
	assert text_width('👩‍❤️‍👨') == 2
	assert text_width('🧑‍💻') == 2
	assert text_width('👩‍🔬') == 2
	assert text_width('👩🏽‍💻') == 2
	assert text_width('👍🏽') == 2
	assert text_width('🏳️‍🌈') == 2
	assert text_width('👁️‍🗨️') == 2
	// Non-wide first pictographic joined by ZWJ to a wide pictographic without VS16.
	assert text_width('🏳\u200d🌈') == 2
	// Tag-sequence subdivision flag (black flag + tag Extends).
	assert text_width('🏴󠁧󠁢󠁥󠁮󠁧󠁿') == 2
	// ZWJ between non-pictographic letters splits into two narrow clusters.
	assert text_width('a\u200db') == 2
	// ZWJ after a non-pictographic base does not join a following emoji.
	assert text_width('a\u200d👩') == 3
	assert text_width('👨‍👩‍👧x❤️y') == 6
}

fn test_regional_indicator_flag_pairs() {
	assert cluster_width('🇺') == 1
	assert text_width('🇺') == 1
	assert cluster_width('🇺🇸') == 2
	assert text_width('🇺🇸') == 2
	assert text_width('🇯🇵') == 2
	assert text_width('🇺🇸🇯🇵') == 4
	assert text_width('🇺🇸🇺') == 3
	assert text_width('a🇺🇸🇯🇵b') == 6
	assert text_width('🇺🇸\u0301') == 2
}

fn test_indic_gb9c_and_hangul_jamo_and_prepend() {
	// Devanagari conjunct: ka + virama + ssa -> single grapheme cluster, width 1.
	ksha := '\u0915\u094d\u0937'
	assert cluster_width(ksha) == 1
	assert text_width(ksha) == 1
	assert text_width('${ksha}a') == 2
	assert clip_to_width('${ksha}a', 1) == ksha
	assert clip_to_width('${ksha}a', 0) == ''
	// Multi-consonant conjunct and linker + InCB=Extend + consonant.
	kshma := '\u0915\u094d\u0937\u094d\u092e'
	assert text_width(kshma) == 1
	assert clip_to_width('${kshma}z', 1) == kshma
	with_zwj := '\u0915\u094d\u200d\u0937'
	assert text_width(with_zwj) == 1
	assert clip_to_width('${with_zwj}z', 1) == with_zwj
	with_nukta := '\u0915\u094d\u093c\u0937'
	assert text_width(with_nukta) == 1
	assert clip_to_width('${with_nukta}z', 1) == with_nukta
	// UAX #29 rev 49 (Unicode 18.0.0): Linker directly followed by Consonant without leading Consonant.
	linker_cons := '\u094d\u0915'
	assert text_width(linker_cons) == 1
	assert clip_to_width('${linker_cons}z', 1) == linker_cons
	// ZWNJ (InCB=None) after the linker ends the conjunct, so the next consonant starts a cluster.
	assert text_width('\u0915\u094d\u200c\u0937') == 2
	// A SpacingMark vowel sign stays in its consonant's cluster (GB9a), and a
	// spacing mark with no base before it is a cluster of one column.
	assert text_width('\u0cf3\u0915\u093e') == 2
	assert clip_to_width('\u0915\u093ea', 1) == '\u0915\u093e'
	// Decomposed Hangul Jamo L + V + T forms one width-2 cluster.
	jamo := '\u1112\u1161\u11ab'
	assert cluster_width(jamo) == 2
	assert text_width(jamo) == 2
	assert clip_to_width('${jamo}a', 1) == ''
	assert clip_to_width('${jamo}a', 2) == jamo
	assert clip_to_width('${jamo}a', 3) == '${jamo}a'
	// Hangul pairs that join (GB6 to GB8): L+L, L+LV, L+LVT, LV+V, LV+T, V+V, V+T, LVT+T, T+T.
	assert text_width('\u1100\u1100') == 2
	assert text_width('\u1100\uac00') == 2
	assert text_width('\u1100\uac01') == 2
	assert text_width('\uac00\u1161') == 2
	assert text_width('\uac00\u11a8') == 2
	assert text_width('\u1161\u1162') == 1
	assert text_width('\u1161\u11a8') == 1
	assert text_width('\uac01\u11a8') == 2
	assert text_width('\u11a8\u11a9') == 1
	// Hangul pairs that split: LV+L, LVT+V, T+V.
	assert text_width('\uac00\u1100') == 4
	assert text_width('\uac01\u1161') == 3
	assert text_width('\u11a8\u1161') == 2
	// Prepend + wide stays one width-2 cluster.
	prep_wide := '\u0600中'
	assert text_width(prep_wide) == 2
	assert clip_to_width('${prep_wide}a', 1) == ''
	assert clip_to_width('${prep_wide}a', 2) == prep_wide
}

fn test_clip_to_width_edges_and_invariants() {
	assert clip_to_width('', 0) == ''
	assert clip_to_width('', 5) == ''
	assert clip_to_width('abc', 0) == ''
	assert clip_to_width('abc', -1) == ''
	assert clip_to_width('abc', min_int) == ''
	assert clip_to_width('abc', max_int) == 'abc'
	assert clip_to_width('abc', 2) == 'ab'
	assert clip_to_width('a中b', 1) == 'a'
	assert clip_to_width('a中b', 2) == 'a'
	assert clip_to_width('a中b', 3) == 'a中'
	assert clip_to_width('a中b', 4) == 'a中b'
	assert clip_to_width('中a', 1) == ''
	assert clip_to_width('e\u0301x', 1) == 'e\u0301'
	assert clip_to_width('❤\ufe0fa', 1) == ''
	assert clip_to_width('❤\ufe0fa', 2) == '❤\ufe0f'
	assert clip_to_width('👨‍👩‍👧x', 1) == ''
	assert clip_to_width('👨‍👩‍👧x', 2) == '👨‍👩‍👧'
	assert clip_to_width('🇺🇸🇯🇵', 1) == ''
	assert clip_to_width('🇺🇸🇯🇵', 2) == '🇺🇸'
	assert clip_to_width('🇺🇸🇯🇵', 3) == '🇺🇸'
	assert clip_to_width('🇺🇸🇯🇵', 4) == '🇺🇸🇯🇵'
	// GB4 breaks after LF and after a control, even before a spacing mark.
	assert clip_to_width('a\r\n\u0903', 1) == 'a\r\n' && clip_to_width('a\x01\u093e', 1) == 'a\x01'
	assert clip_to_width('a\u200b', 1) == 'a\u200b'
	assert clip_to_width('\u0301中', 1) == '\u0301'
	assert clip_to_width('\u0301a', 0) == ''
	assert clip_to_width('\u0301a', 1) == '\u0301a'
	samples := [
		'',
		'plain ascii',
		'a\x00b\r\nc\x1bd',
		'a中b漢c',
		'e\u0301a\u0308\u0323x',
		'👨‍👩‍👧🇺🇸❤️1\ufe0f\u20e3',
		'\u0915\u094d\u0937\u094d\u092e\u1112\u1161\u11ab',
		'\u0301\u200d\ufe0f中',
	]
	for s in samples {
		full_w := text_width(s)
		mut prev := ''
		for k in -1 .. full_w + 3 {
			clipped := clip_to_width(s, k)
			bound := if k < 0 { 0 } else { k }
			assert text_width(clipped) <= bound
			assert clip_to_width(clipped, k) == clipped
			assert clipped.starts_with(prev)
			if k > 0 && k >= full_w {
				assert clipped == s
			}
			prev = clipped
		}
	}
}

fn test_malformed_and_truncated_utf8_safety() {
	cases := [
		[u8(0x80)], // lone continuation
		[u8(0xbf)], // lone continuation max
		[u8(0xc0), 0xaf], // overlong 2-byte
		[u8(0xc1), 0xbf], // overlong 2-byte
		[u8(0xc2)], // truncated 2-byte
		[u8(0xe4), 0xb8], // truncated 3-byte (start of CJK)
		[u8(0xe0), 0x9f, 0xbf], // overlong 3-byte
		[u8(0xed), 0xa0, 0x80], // UTF-16 surrogate U+D800
		[u8(0xed), 0xbf, 0xbf], // UTF-16 surrogate U+DFFF
		[u8(0xf0), 0x8f, 0xbf, 0xbf], // overlong 4-byte
		[u8(0xf0), 0x9f, 0x98], // truncated 4-byte emoji
		[u8(0xf4), 0x90, 0x80, 0x80], // above U+10FFFF
		[u8(0xf5), 0x80, 0x80, 0x80], // invalid lead > 0xf4
		[u8(0xff)], // invalid 0xff
	]
	for raw in cases {
		s := raw.bytestr()
		// An ASCII letter put before, inside or after the sequence stays one
		// column, so no lead byte takes a byte that is not a continuation byte.
		mut with_letter := []int{}
		for i in 0 .. raw.len + 1 {
			with_letter << text_width(s[..i] + 'A' + s[i..])
		}
		assert text_width(s) == raw.len && with_letter == []int{len: raw.len + 1, init: raw.len + 1}
		assert cluster_width(s) == 1
		for k in 0 .. raw.len + 2 {
			c := clip_to_width(s, k)
			expected := if k < raw.len { k } else { raw.len }
			assert c.len == expected
			assert text_width(c) == expected
		}
	}
	// Malformed bytes adjacent to valid wide CJK and combining marks.
	bad_plus_cjk := [u8(0xff), 0xe4, 0xb8, 0xad].bytestr()
	assert text_width(bad_plus_cjk) == 3
	assert clip_to_width(bad_plus_cjk, 1) == [u8(0xff)].bytestr()
	assert clip_to_width(bad_plus_cjk, 2) == [u8(0xff)].bytestr()
	assert clip_to_width(bad_plus_cjk, 3) == bad_plus_cjk
	// Invalid byte followed by combining acute merges into one width-1 cluster.
	bad_plus_comb := [u8(0xff), 0xcc, 0x81].bytestr()
	assert text_width(bad_plus_comb) == 1
	assert clip_to_width(bad_plus_comb, 1) == bad_plus_comb
}

fn test_single_rune_invariants_and_hangul_formula() {
	spans := [
		[u32(0x0000), u32(0x0380)],
		[u32(0x1100), u32(0x1200)],
		[u32(0x2000), u32(0x2100)],
		[u32(0x3000), u32(0x3100)],
		[u32(0xfe00), u32(0x10000)],
		[u32(0x1f1e0), u32(0x1f210)],
		[u32(0x1f3f0), u32(0x1f410)],
		[u32(0x1fa70), u32(0x1fb00)],
	]
	for span in spans {
		for cp in span[0] .. span[1] {
			r := rune(cp)
			w := is_wide(r)
			z := is_zero_width(r)
			assert !(w && z)
			s := r.str()
			expected := if z {
				0
			} else if w {
				2
			} else {
				1
			}
			assert cluster_width(s) == expected
			assert text_width(s) == expected
		}
	}
	// Verify every Hangul syllable U+AC00..U+D7A3 matches both LV/LVT formula and wide width.
	for cp in u32(0xac00) .. u32(0xd7a4) {
		r := rune(cp)
		assert is_wide(r)
		assert !is_zero_width(r)
		expected_flag := if (cp - 0xac00) % 28 == 0 { gcb_lv } else { gcb_lvt }
		assert grapheme_flags(cp) == expected_flag
	}
}

fn test_data_tables_sorted_and_disjoint() {
	mut prev_hi := u32(0)
	for i, entry in grapheme_ranges {
		lo := u32(entry >> 28)
		hi := u32((entry >> 7) & 0x1fffff)
		assert lo <= hi
		assert hi <= 0x10ffff
		assert hi < 0xac00 || lo > 0xd7a3
		if i > 0 {
			assert prev_hi < lo
		}
		prev_hi = hi
	}
	mut prev_wide_hi := u32(0)
	for i, entry in wide_ranges {
		lo := u32(entry >> 21)
		hi := u32(entry & 0x1fffff)
		assert lo <= hi
		assert lo >= 0x1100
		assert hi <= 0x3fffd
		if i > 0 {
			assert prev_wide_hi + 1 < lo
		}
		prev_wide_hi = hi
	}
}
