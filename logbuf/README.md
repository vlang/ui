# logbuf

`logbuf` is an opt-in, pure-V model of a bounded structured log or transcript for console panes, build output, and streaming logs. It holds state only, with no rendering, I/O, clock, or locking, so threads sharing a buffer must synchronize access. Zero-value and JSON-decoded buffers refuse every change and search and otherwise read as empty. Copies of a buffer change independently.

```v
import ui.logbuf

fn main() {
	mut buf := logbuf.new(capacity: 500, max_pinned: 16)!
	seq := buf.push(logbuf.EntryInput{ level: .error, source: 'build', message: 'Link failed' })!
	buf.set_pinned(seq, true)!
	buf.set_follow(false)!
	buf.push(logbuf.EntryInput{ level: .info, source: 'agent', message: 'Retrying link' })!
	assert buf.unread_count() == 1
	page := buf.query(logbuf.Filter{ min_level: .warn, query: 'LINK' }, 0, 50)!
	assert page.total_matches == 1 && page.entries[0].pinned
	hit := buf.next_match(logbuf.Filter{ query: 'link' }, seq, true)!
	assert hit.found && hit.seq == 2
}
```

Capacity is 1 to 16384 (default 1024). `max_pinned` is 0 to 512 (default 64) and may not exceed capacity, so a capacity below 64 needs an explicit `max_pinned`. Each `push` does work proportional to the number of retained entries.

A full buffer evicts its oldest unpinned entry; if every entry is pinned, `push` fails and changes nothing. Sequence numbers start at 1 and are never reused, so `push` also fails once `next_seq` is `max_u64`. While paused, each `push` adds 1 to `unread_count`, which stops at 2147483647; `mark_read`, `set_follow(true)`, and `clear` reset it.

Filter facets combine with AND. `source` and `tag` match exactly, while `query` is an ASCII case-insensitive substring of the message or source. Pages run oldest first, and `match_index` is zero-based.

Sources and tags are 1 to 64 bytes of UTF-8 without white space, control, or bidirectional control characters, with at most 8 unique tags per entry. Messages and queries are up to 4096 bytes of UTF-8 and allow tab, LF, and CR but no other control or bidirectional control characters, so strip ANSI escapes before pushing.
