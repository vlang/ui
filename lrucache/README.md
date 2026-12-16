# lrucache

- `import ui.lrucache` opts into an LRU cache bounded by entry count and weight on a caller-supplied logical clock. The inclusive range for `max_entries` is 1 through 16384 (default 256) and for `max_weight` is 1 through 1000000000000 (default 16777216). Each entry weighs 1 through `max_weight`. Keys are 1 through 256 bytes, and values are 0 through 65536 bytes. The inclusive range for `now_ms` and `default_ttl_ms` is 0 through 4000000000000000. Set `ttl_ms` to -1 to use `default_ttl_ms`, 0 to disable expiration, or 1 through 4000000000000000 for an explicit TTL. The sum of `now_ms` and the effective TTL must be at most 4000000000000000. An entry with an expiration expires when `now_ms >= expires_at_ms`.
- Keys and values are strict RFC 3629 UTF-8. Keys reject C0, DEL, C1, all 25 Unicode `White_Space` points and the 12 bidirectional controls (U+061C, U+200E-200F, U+202A-202E, U+2066-2069). Values allow tab, LF and CR and reject other C0, DEL, C1 and the same 12 controls.
- `put`, `get`, `peek`, `pin` and `prune_expired` refuse a `now_ms` below the cache's stored clock. Only `put`, `get`, `pin` and `prune_expired` advance that clock. `peek` checks it without advancing it, and `remove` and `clear` never touch it.
- Errors return fixed strings that omit caller input. They keep the cache, clock and counters intact, with one exception. A `get` miss returns an error while counting the miss, advancing the clock and removing an expired entry if present. For `Cache{}` and a JSON-decoded `Cache`, every fallible method returns `cache not initialized`. `len` and `stats` return zeros and `keys_mru` returns an empty array.
- `put` purges expired entries, keeps the pin of a live key, promotes it to most recent, then evicts least recent unpinned entries. It fails if pinned entries block insertion. `get` promotes hits and counts hits and misses. `peek` is read-only, and `clear` keeps counters and the clock. `len`, `stats` and `keys_mru` include expired entries until purged.
- In value-semantics V code, `mut b := a` shares the entry slice until either cache is edited. Mutators replace the slice so each cache can be edited independently. Operations that scan the entries take O(n) time for at most 16384 entries.

```v
module main

import ui.lrucache

fn main() {
	mut c := lrucache.new(lrucache.Options{ max_entries: 1 }) or { panic('new') }
	c.put('a', 'one', 1, 0, 10) or { panic('put a') }
	c.put('b', 'two', 1, 0, 11) or { panic('put b') }
	if c.keys_mru().join(',') != 'b' {
		panic('a should be evicted')
	}
	e := c.get('b', 12) or { panic('get b') }
	if e.value != 'two' {
		panic('wrong value')
	}
}
```
