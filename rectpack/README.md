# rectpack

Opt-in, pure-integer 2D skyline (bottom-left) rectangle packer for glyph and icon atlases, sprite sheets and card layouts (`import ui.rectpack`). It has no floats, no imports and no global state, so the same requests give the same layout on every platform.

- Limits, both ends included: `bin_width`, `bin_height` and a request's `width` and `height` are 1 through 16384, `padding` is 0 through 64, an `id` is 1 through 64 UTF-8 bytes, and a packer holds at most 4096 items.
- Ids must be strict UTF-8 without C0, DEL or C1 controls, the 25 Unicode White_Space code points or the 12 bidirectional controls. This is not a full spoofing defense.
- Placement: an item reserves `[x, x + width + padding)` by `[y, y + height + padding)`, which must lie inside `[0, bin_width]` by `[0, bin_height]`. `hit_test` matches only the unpadded rectangle, and `fill_permille` is `used_area * 1000 / bin_area`, rounded down.
- Order: the lowest resulting top wins, then the smallest `x`. With `allow_rotate`, a non-square item is also tried turned by 90 degrees, and the unturned one wins a full tie. `pack_batch` sorts a copy by longest side, then area (both descending), then id in byte order, and lists the ids that do not fit in `overflow`.
- Errors: `new`, `insert`, `clear` and `pack_batch` return fixed ASCII errors that never echo input, and a failed `insert` leaves the packer unchanged. The zero `Packer` and any `x.json2`-decoded one (every field is private and `@[skip]`) are uninitialized: `insert` and `clear` return an error, while `len`, `used_area`, `fill_permille`, `placements` and `hit_test` return 0, an empty list or `none`.
- Copy-on-write: `mut b := a` shares slice storage at first, but every mutator builds new slices before it writes, so changing either copy never changes the other. Stored and returned slices carry no spare capacity.
- Cost: `insert` takes O(n) for the duplicate check and the copy, plus up to two skyline scans of at most O(s^2) each for s segments. `pack_batch` adds an O(n^2) duplicate check and runs up to two skyline scans per request, and `hit_test` is O(n).

```v
module main

import ui.rectpack

fn main() {
	mut p := rectpack.new(rectpack.Options{ bin_width: 10, bin_height: 10 }) or { panic('new failed') }
	a := p.insert(rectpack.Request{ id: 'a', width: 6, height: 4 }) or { panic('insert a failed') }
	b := p.insert(rectpack.Request{ id: 'b', width: 4, height: 4 }) or { panic('insert b failed') }
	if a.x != 0 || a.y != 0 || b.x != 6 || b.y != 0 { panic('unexpected layout') }
	if (p.hit_test(7, 3) or { '' }) != 'b' || p.fill_permille() != 400 { panic('unexpected reads') }
	mut zero := rectpack.Packer{}
	zero.clear() or { return }
	panic('zero value must fail closed')
}
```
