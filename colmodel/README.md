# `ui.colmodel`

Opt-in column layout for virtual tables (`import ui.colmodel`): columns pinned left or right, hidden columns, resizing, reordering, fitting to a width and sideways scrolling. It has no imports and no global state, works in whole units and draws nothing. The application keeps the scroll offset and draws `layout(scroll_x, viewport_width).visible`. It must clip the scrolling (`.none`) columns to the center, `[left_width, left_width + center_width)`, so that they never paint over pinned ones.

```v
import ui.colmodel

mut cols := colmodel.new_model(colmodel.Config{}, [
	colmodel.ColSpec{ id: 'name', width: 160, pin: .left, resizable: false },
	colmodel.ColSpec{ id: 'email', width: 240 },
	colmodel.ColSpec{ id: 'phone', width: 120, min_width: 80 },
	colmodel.ColSpec{ id: 'actions', width: 64, pin: .right, resizable: false },
])!
cols.set_visible('phone', false)!
view := cols.layout(100, 400)!
assert view.max_scroll_x == 64 && view.scroll_x == 64 && cols.column_at_x(390, 100, 400)!.id == 'actions'
assert view.visible.map('${it.id}@${it.x}') == ['name@0', 'email@96', 'actions@336']
cols.fit_width(600)! // Returns 600, the visible total.
assert cols.columns().map(it.width) == [160, 376, 120, 64]
```

## Semantics

- **Columns**: an id has 1 to 128 bytes and is unique, and `1 <= min_width <= width <= max_width <= 16384`. A model holds `max_cols` columns (128 by default, up to 512). Display order is every `.left` column, then every `.none` one, then every `.right` one, each zone in the order its columns arrived. `add_column` appends to the end of its zone.
- **Changes**: for a valid id that no column has, `remove_column` returns false, while `resize`, `set_visible`, `set_pin` and `move_column` fail. All five fail on an invalid id such as `''`. `resize` fails below 1 or on a column that is not resizable, and otherwise sets and returns the width held to `min_width..max_width`. `set_visible` keeps the width, zone and place of a hidden column. `set_pin` moves a column to the end of another zone. `move_column` takes a `zone_index` counted after the column is taken out.
- **Fitting**: `fit_width(viewport_width)` changes only visible resizable columns. They share `viewport_width` less the visible fixed columns, one more unit to the earliest for the remainder, held to their bounds as CSS flexbox does. The visible total equals `viewport_width` whenever the bounds allow it, and `fit_width` returns that total.
- **Layout**: the left zone starts at x 0 and the right zone at `max(left_width, viewport_width - right_width)`, with the center, `center_width` wide, between them. When the pinned columns are wider than `viewport_width`, `center_width` is 0 and the right-pinned columns directly follow the left-pinned ones, past `viewport_width`. `scroll_x` is held to `0..max_scroll_x`. `visible` lists every visible pinned column and the scrolling columns that overlap the center, and `index` counts every visible column. `column_at_x` matches a scrolling column only inside the center, so a pinned column wins over one scrolled under it.
- **Safety**: ids are RFC 3629 UTF-8 without control characters, the 25 `White_Space` characters or the 12 bidi controls such as U+202E. Viewport widths run from 0 (1 for `fit_width`) to 8388608. A `Pin` cast from a number that names no zone is an error. A failed call changes nothing, its error never repeats the input, and copies of a model never share columns. `Model{}` and a value decoded from JSON fail every changing call, `layout` and `column_at_x`; `is_initialized`, `len`, `columns` and `find` return false, 0, empty and none.
