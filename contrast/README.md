# `ui.contrast`

Use `import ui.contrast` for WCAG 2.1/2.2 color contrast, Porter-Duff source-over compositing, foreground selection, contrast repair, and hex parsing and formatting. The module uses only the V standard library and works with every UI backend.

## Usage

```v
import ui.contrast

bg := contrast.parse_hex('#ffffff')!
fg := contrast.parse_hex('#777777')!
if !contrast.meets(fg, bg, .aa_normal)! {
	fixed := contrast.adjust_for_contrast(fg, bg, contrast.min_ratio(.aa_normal))!
	println(fixed.hex_rgb())
}
```

## Semantics

- `relative_luminance` uses the WCAG sRGB linearization threshold of `0.04045` and channel weights `(0.2126, 0.7152, 0.0722)`. `contrast_ratio` and `meets` require an opaque backdrop (`bg.a == 255`) and composite the foreground before computing `(L1 + 0.05) / (L2 + 0.05)`.
- `min_ratio` returns `3.0` for `aa_ui` and `aa_large`, `4.5` for `aa_normal` and `aaa_large`, and `7.0` for `aaa_normal`.
- `pick_foreground` selects the highest-contrast candidate from 1 to 256 entries and keeps the first candidate on a tie.
- `adjust_for_contrast` composites the foreground over the opaque backdrop, then binary-searches for the smallest blend toward black or white whose quantized `Rgba` reaches `min_target`. It returns an error when the target is unreachable on that backdrop.
- `parse_hex` accepts `#rgb`, `#rgba`, `#rrggbb`, and `#rrggbbaa`, with an optional `#`. `hex_rgb` and `hex_rgba` emit lowercase `#rrggbb` and `#rrggbbaa`.
