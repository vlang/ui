# `ui.frecency`

Opt-in ranking by frequency and recency (`import ui.frecency`), for recent files and projects, pinned items and a Ctrl+Tab switcher. It has no imports and no global state, computes in integers and reads no clock: the application passes the time as `now_ms`. It draws nothing and opens nothing.

## Usage

```v
import ui.frecency

mut files := frecency.new_index(frecency.FrecencyConfig{ max_items: 100 }, 0)!
files.record_visit('main.v', 1, 1_000)!
files.record_visit('main.v', 2, 2_000)! // An edit counts twice here.
files.record_visit('README.md', 1, 3_000)!
ranked := files.rank(10, 4_000)!
latest := files.mru(10)!
assert ranked.map(it.id) == ['main.v', 'README.md'] && latest[0].id == 'README.md'
files.set_pinned('README.md', true)!
best := files.rank(1, 4_000)!
assert best[0].id == 'README.md' && best[0].score == 100
```

## Semantics

- **Score**: each visit has a boost from 1 to 100 and a weight for its age: 100 up to an hour, 70 up to a day, 50 up to 7 days, 30 up to 30 days and `older_weight` (10) after that. A bucket includes its `max_age_ms`. The score is the sum of boost times weight over the last `visits_per_item` visits (10), times `total_visits`, divided by the number of visits in the sum and rounded down. Once an item has more visits than that, a visit with a lower boost than the one it displaces can lower the score.
- **Order**: `rank` lists pinned items first (unless `pins_first` is off), then the highest score, then the latest visit. `mru` lists the latest visit first and ignores scores and pins; its scores are as of the last recorded visit. Visits in the same millisecond count in the order they were recorded. A limit of 0 means all items, and a negative one is refused.
- **Limits**: a new id in a full index evicts the unpinned item with the lowest score, and among equals the one visited longest ago. If every item is pinned, it is refused. `max_items` goes up to 2,048 (256 by default), `visits_per_item` up to 16, and an item up to 1,000,000,000 visits, after which its visits are refused. No score can overflow.
- **Buckets**: `buckets` replaces the default ones with 1 to 8 others. Ages must rise, weights are 1 to 10,000 and must not rise, and `older_weight` is at least 1 and at most the last weight.
- **Safety**: `now_ms` must not be before the last recorded visit or before the `start_ms` given to `new_index`. `rank` and `inspect` do not move that limit. An id is 1 to 256 bytes of UTF-8 without control characters (C0, DEL, C1), U+2028 or U+2029. Spaces are allowed, so `My Notes/plan.md` is an id. Ids are compared byte by byte. `set_pinned` and `remove` return `false` for a valid id that is not in the index, and `inspect` returns an error. Failed calls change nothing, and errors never repeat the id. `FrecencyIndex{}` and an index decoded from JSON fail closed: `is_initialized` returns `false`, `len` returns 0 and every other call returns an error. Value copies are independent.
