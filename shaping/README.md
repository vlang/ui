# `ui.shaping`

Opt-in UTF-8 text shaping sub-module (`import ui.shaping`). Default builds are pure V with zero C dependencies and use a deterministic codepoint fallback. Pass `-d ui_harfbuzz` to compile against HarfBuzz via `pkg-config` for OpenType shaping (ligatures, kerning, and complex scripts).

## Usage

```v
import ui.shaping

fn main() {
	run := shaping.shape_run('Hello', 'assets/fonts/Roboto-Regular.ttf', 16.0, .ltr)!
	println('${run.backend}: ${run.glyphs.len} glyphs, advance=${run.total_advance}')
}
```

Enable HarfBuzz shaping at build time:

```sh
v -d ui_harfbuzz run app.v
```

## Semantics

- **Validation**: `shape_run` fails closed on invalid directions, a `size_px` that is not positive, NaN, infinite or above 16,777,216, invalid UTF-8, or inputs longer than `max_text_bytes` (65,536 bytes). Empty `text` returns an empty `ShapedRun` without touching disk or C APIs.
- **HarfBuzz (`-d ui_harfbuzz`)**: requires a regular font file at `font_path`, shapes in the font's own units, multiplies by `size_px` over units per em in `f64` to return pixels (y up), honors explicit `.ltr`/`.rtl` direction, and destroys every `hb_blob`, `hb_face`, `hb_font`, and `hb_buffer` handle on every exit path.
- **Fallback (default)**: emits one `ShapedGlyph` per Unicode scalar value, with the scalar value itself in `glyph_id` and exact UTF-8 byte `cluster` offsets, reverses visual order for `.rtl`, and estimates `x_advance` as `size_px * 0.6`.
