# displaywidth

`import ui.displaywidth` provides Unicode 18.0.0 terminal and monospace display
width for single code points, grapheme clusters, and UTF-8 strings. It has no
imports, and `text_width` and `cluster_width` allocate nothing.

- **Control characters and zero-width code points:** C0 controls
  (`U+0000..U+001F`, including NUL, TAB, LF, CR, ESC), DEL (`U+007F`), C1
  controls (`U+0080..U+009F`), Unicode `Grapheme_Cluster_Break=Control` format
  controls (such as ZWSP `U+200B`, BOM `U+FEFF`, soft hyphen `U+00AD`, and bidi
  controls), nonspacing and enclosing marks and the other `Extend` code points
  (including variation selectors `U+FE00..U+FE0F` and `U+E0100..U+E01EF`), and
  ZWJ (`U+200D`) all return `is_zero_width(cp) == true` and measure 0 columns
  standalone or inside a cluster. Spacing marks
  (`Grapheme_Cluster_Break=SpacingMark`, such as `U+0903` and `U+0CF3`) are not
  zero width: one measures 1 column on its own and joins the cluster of a base
  before it.
- **Wide and narrow code points:** `is_wide(cp)` follows Unicode 18.0.0
  `EastAsianWidth.txt` (`W` and `F`, 2 columns). Narrow, Halfwidth, Neutral, and
  Ambiguous code points measure 1 column unless they are zero width, as the
  Ambiguous soft hyphen `U+00AD` and combining marks `U+0300..U+036F` are.
  `is_zero_width` takes precedence over East Asian Width for `Extend` code
  points (such as CJK combining marks `U+3099..U+309A` and standalone skin-tone
  modifiers `U+1F3FB..U+1F3FF`) so `is_wide` and `is_zero_width` are mutually
  exclusive and match `cluster_width`.
- **Grapheme cluster width:** `text_width` and `clip_to_width` segment UTF-8
  text into Unicode 18.0.0 UAX #29 rev 49 extended grapheme clusters (including
  GB9c Indic conjunct sequences, Hangul Jamo composition, ZWJ emoji sequences,
  and Regional Indicator flag pairs). A cluster with no non-zero-width base
  measures 0 (including `\r\n` and standalone `U+FE0F`). A cluster with a base
  measures 2 when it contains a wide non-zero-width code point, a Regional
  Indicator pair, or an emoji presentation selector `U+FE0F` not canceled by a
  later `U+FE0E`; otherwise it measures 1 (so non-wide bases with `U+FE0E` stay
  1, and lone Regional Indicators measure 1). `cluster_width` measures one
  pre-segmented cluster directly.
- **Clipping and malformed UTF-8:** `clip_to_width(s, max_cols)` returns `''`
  when `max_cols <= 0`; otherwise it returns the longest prefix of whole
  grapheme clusters whose display width is at most `max_cols`, never splitting a
  UTF-8 sequence, grapheme cluster, or wide character. Invalid or truncated
  UTF-8 bytes decode one byte at a time as `U+FFFD` (width 1) without panicking
  or slicing out of bounds.

The three string functions take `string` by value, so a program built with
`-ownership` passes `s.clone()` to keep using `s`. The example exits with a
nonzero status if any check fails, including under `-prod`.

```v
module main

import ui.displaywidth

fn main() {
	if displaywidth.unicode_version != '18.0.0' { panic('unexpected version') }
	if !displaywidth.is_wide(`中`) || !displaywidth.is_zero_width(`\u0301`) { panic('bad rune class') }
	if displaywidth.cluster_width('👨‍👩‍👧') != 2 || displaywidth.cluster_width('❤️') != 2 { panic('bad cluster') }
	if displaywidth.text_width('ae\u0301中🇺🇸') != 6 { panic('bad text width') }
	if displaywidth.clip_to_width('a中b', 2) != 'a' { panic('split wide char') }
	if displaywidth.clip_to_width('👨‍👩‍👧x', 2) != '👨‍👩‍👧' { panic('split cluster') }
}
```
