# `ui.announce`

Opt-in queue of live-region announcements (`import ui.announce`) with no imports and no global state. It decides which status messages to pass on and in what order, for code that hands them to a screen reader and for agents that read them as a transcript. It speaks and draws nothing: show toasts with `NotificationList` in `ui`.

## Usage

```v
import ui.announce

mut queue := announce.new_queue(announce.QueueConfig{ dedupe_window_ms: 1000 })!
queue.register_region(announce.RegionSpec{ id: 'results', cooldown_ms: 500 })!
queue.register_region(announce.RegionSpec{ id: 'errors', politeness: .assertive })!
queue.post('results', '12 results', 0)!
queue.post('errors', 'Connection lost', 40)! // Drops the waiting '12 results'.
next := queue.poll()!
assert next.has_item && next.item.text == 'Connection lost' && next.item.preempted_count == 1
assert queue.history().map(it.text) == ['Connection lost']
```

## Semantics

- **Politeness**: an accepted `.assertive` post drops every waiting `.polite` announcement and counts them in `preempted_count`; waiting `.assertive` ones stay. `poll` delivers `.assertive` before `.polite`, oldest first. A post to an `.off` region is checked but never announced.
- **Suppression**: `post` returns `false` sooner than `cooldown_ms` after the region's last accepted post, whatever the politeness, and for a repeat of that post's text sooner than `dedupe_window_ms`. Suppressed posts do not extend either time. An accepted post counts even if it was dropped before `poll`.
- **Time**: `at_ms` is the caller's clock in milliseconds. It must not be negative or move backward, and one clock serves every region.
- **Limits**: a queue holds at most 128 regions. `max_pending` (1 to 256) and `max_history` (0 to 512) default to their upper limits. When the queue is full, a `.polite` post drops the oldest `.polite` announcement. If only `.assertive` ones wait, it returns `false` and does not count as accepted, while an `.assertive` post drops the oldest of them. `poll` adds to `history`, which keeps the newest `max_history`. `seq` counts accepted posts, so a gap in the history shows that some were dropped. `unregister_region` drops the region's waiting announcements and forgets its last post.
- **Safety**: ids are non-empty UTF-8 without white space, at most 256 bytes. Text is one line of UTF-8 that is not blank, at most 2048 bytes. Neither may hold control characters, tabs included. Errors change nothing and do not repeat the input. `Queue{}` fails closed, and value copies are independent.
