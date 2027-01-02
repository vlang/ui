# `ui.guides`

Opt-in snapping for a rectangle that is being dragged or resized (`import ui.guides`): to the edges and centers of the rectangles around it, to equal gaps between them, or to a grid. It keeps no state and draws nothing. It returns the snapped rectangle and the guide lines and gap marks to draw, in the same coordinates as its input.

## Usage

```v
import ui.guides

anchors := [guides.Anchor{ id: 'title', rect: guides.Rect{ x: 100, y: 0, width: 50, height: 20 } }]
cfg := guides.SnapConfig{}
moved := guides.snap_move(guides.Rect{ x: 104, y: 40, width: 30, height: 20 }, anchors, cfg)!
assert moved.rect.x == 100 && moved.dx == -4 && moved.guides[0].anchor_id == 'title'
grown := guides.snap_resize(guides.Rect{ x: 0, y: 40, width: 147, height: 20 }, .right, anchors, cfg)!
assert grown.rect.width == 150 && grown.dx == 3
```

## Semantics

- **Snaps**: x and y snap independently, each to the nearest place within `threshold` (6 by default; 0 finds only places already in line within 1e-5). `snap_move` lines up the left or right edge with an anchor's left or right edge, the center with an anchor's center, and the rectangle with an equal gap before, after or between two anchors when all three overlap across the axis by more than 1e-5 (touching is not enough). Both gaps have to be empty: a row does not count if another anchor reaches more than 1e-5 into one of them within the band that the three share, unless that anchor is a panel around both anchors of the row. With `grid_step` above 0, the left or top edge, or the dragged edge in a resize, also snaps to the nearest multiple of the step.
- **Ties**: of places equally near, an edge wins over a center, a center over a spacing and a spacing over the grid. Of the same kind, the place farther left or up wins. Places within 1e-5 count as equal, which is well above the rounding of sums of values up to `max_coord`, and the order of the anchors does not matter. Of the grid, only the line on each side of the edge is tried, each found with `math.fmod`, and the two compete like any other places.
- **Resize**: `snap_resize` moves only the dragged edge, or both edges of a dragged corner, to anchor edges, anchor centers or the grid, never to equal gaps. A place that would make the rectangle narrower than `min_width` or lower than `min_height` (1 by default) is skipped. It returns an error for an unnamed `ResizeEdge` value or a rectangle already below them.
- **Result**: `dx` and `dy` are how far the left and top edges moved, or the right and bottom ones when only they are dragged, measured to where the edge ends up after rounding. `snapped_x` is also true when the rectangle was already in line. `guides` has a `GuideLine` for every anchor or grid line within 1e-5 of where the rectangle ends up, also one just beyond `threshold` from the start, spanning the rectangle and the anchor, sorted by axis, kind, position and id, without duplicates. `spacings` has a `SpacingGuide` for every pair of anchors that the rectangle ends up spaced with, both gaps empty, above 1e-5 and within 1e-5 of each other, and `gap` equal to the first; `cross_pos` is the middle of the band that paired them, before the other axis snapped.
- **Limits**: coordinates are finite with magnitude at most `max_coord` (1e9), sizes and settings from 0 to `max_coord`, so sums stay finite. At most `max_items` (512) anchors, with unique ids of 1 to 128 bytes of UTF-8 without control characters or any of the 25 Unicode `White_Space` code points. A snap never produces a rectangle that a second call would reject, no field of a result is `-0.0`, and errors do not repeat the input.
