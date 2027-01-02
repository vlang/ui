# `ui.clipring`

Opt-in clipboard history and kill ring (`import ui.clipring`). It has no imports, no global state and reads no clock: every call that can change the ring takes the time as `now_ms`. It keeps the values an application copies, newest first, and never touches the system clipboard: put the chosen entry there with `set_clipboard_text` in `ui`.

## Usage

```v
import ui.clipring

mut ring := clipring.new_ring(clipring.RingConfig{ max_entries: 3 }, 0)!
first := ring.push(clipring.PushSpec{ payload: 'hello' }, 10)!
ring.push(clipring.PushSpec{ payload: 'hunter2', sensitivity: .sensitive }, 20)!
ring.set_pinned(first, true, 30)!
assert ring.list().map(it.payload) == ['hunter2', 'hello']
popped := ring.rotate_next(40)!
assert popped.payload == 'hello'
purged := ring.sweep(30_020)! // The sensitive entry expires 30 s after its push.
assert purged == 1 && ring.list().map(it.payload) == ['hello']
```

## Semantics

- **Push**: `push` puts a value first, points the cursor at it and returns its id. Ids start at 1 and are never reused; once `max_u64` has been handed out, a new value is refused. With `deduplicate` (the default), a value already stored under the same mime moves to the front and keeps its id and pin, taking the new time, sensitivity, expiry and tags.
- **Limits**: when `max_entries` or `max_total_bytes` is exceeded, the oldest unpinned entries are evicted, never the one just pushed. If pinned entries leave no room, `push` fails. A payload is 1 to `max_entry_bytes` of UTF-8 and may hold any text. A mime type is a lowercase `type/subtype` of at most 128 bytes, each part a letter or digit followed by letters, digits and `!#$&^.+_-` (RFC 6838 section 4.2). An entry has at most 16 distinct tags, each 1 to 64 bytes of UTF-8 without controls or white space.
- **Expiry**: an entry with `ttl_ms` expires at `now_ms + ttl_ms`, capped at `max_u64`; a push that would expire at once (only at `now_ms` `max_u64`) fails. A `.sensitive` entry without `ttl_ms` gets `default_sensitive_ttl_ms` (30 s by default). Every call that takes `now_ms` and succeeds drops what has expired; `len`, `total_bytes`, `current`, `get`, `list` and the filters show the ring as of the last such call, so call `sweep` before reading after a pause.
- **Pins**: a pinned entry is never evicted or expired, so a `.sensitive` or expiring entry cannot be pinned. With `deduplicate`, pushing a pinned value again under the same mime as `.sensitive` or with `ttl_ms` fails; without it, that push adds a separate unpinned entry. `clear_unpinned` keeps it; `remove` and `clear_all` drop it.
- **Cursor**: `rotate_next` steps to the next older entry and `rotate_prev` to the next newer one, both wrapping, for yank-pop. The cursor stays on its entry when others go, and moves to the newest entry when its own goes, so a rotate after the entry under the cursor expired steps one from the newest live entry. With no live entry, a rotate returns an error and changes nothing.
- **Safety**: `now_ms` must not go back. Failed calls change nothing, and errors never repeat the input. An unnamed `Sensitivity` is refused. `ClipRing{}` and a ring decoded from JSON fail closed: every call that can fail returns an error, and the other calls return empty or zero values. Value copies of a ring are independent, and returned entries are copies.
