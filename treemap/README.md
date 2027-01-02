# treemap

Opt-in, import-free, integer-only squarified treemap layout for disk, memory, bundle and profiler views.

`treemap.new(Options{})` creates a map; `add`, `update`, `remove` and `clear` mutate it, and `layout(bounds, inset)` returns one `Tile` per item in insertion order. Items are placed by descending weight (ties keep insertion order) in strips along the shorter side, and a strip grows while its worst aspect ratio does not get worse. For a non-empty map, tiles cover `bounds` with no gaps or overlaps, so the pixel areas add up to `width * height`.

An empty map yields an empty layout; a non-empty map needs `width` and `height` of at least 1. Sizes are whole pixels, so some tiles have zero area when items outnumber pixels, and a light tile can have zero area when the strip before it rounds up to the full side, for example weights 1999 and 1 in 1000 by 1000 pixels. The areas still add up exactly. `inner` is the tile shrunk by `inset` on every side. Each axis collapses on its own: where `2 * inset` reaches the tile's width or height, `inner` is 0 on that axis and sits at the center, rounded down.

Weights are `1..max_weight`, `x` and `y` are `-max_extent..max_extent`, `width` and `height` are `1..max_extent` (an empty map also accepts 0), and `inset` is `0..max_extent`, all inclusive. Ids are 1 to 64 bytes and labels 0 to 256 bytes of valid UTF-8 without control characters, U+2028, U+2029 or bidi controls, and ids also reject Unicode white space. A zero value or decoded `TreeMap` is never initialized, so mutators and `layout` return an error and `items` returns an empty array.

```v
import ui.treemap

fn main() {
	mut t := treemap.new(treemap.Options{})!
	t.add(treemap.Item{ id: 'src', label: 'Sources', weight: 3 })!
	t.add(treemap.Item{ id: 'doc', label: 'Docs', weight: 1 })!
	l := t.layout(treemap.Rect{0, 0, 80, 40}, 1)!
	assert l.tiles[0].rect == treemap.Rect{0, 0, 60, 40}
	assert l.tiles[0].inner == treemap.Rect{1, 1, 58, 38}
	assert l.tiles[1].rect == treemap.Rect{60, 0, 20, 40}
	assert (l.hit_test(79, 39) or { -1 }) == 1
	assert l.total_weight == 4
}
```
