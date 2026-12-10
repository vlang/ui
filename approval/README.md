# `ui.approval`

Opt-in approval queue for actions that a person should confirm, such as the tool calls of an assistant or a plugin (`import ui.approval`). It queues requests, remembers "always allow" and "always deny" for one action in one scope, and keeps a bounded history of what was decided. It has no imports, no global state and reads no clock. It shows no dialog and runs no action: draw `pending()` with `alert_dialog` or a list, and run an action only after `submit` returns `.allowed_by_grant` or `decide` returns an entry with `kind` `.allowed`. After an error, do not run it.

## Usage

```v
import ui.approval

mut gate := approval.new_gate(approval.PolicyConfig{}, 0)!
build := approval.ActionSpec{ action: 'shell.run', scope: 'make', risk: .medium, summary: 'Run make test' }
asked := gate.submit(build, 10)!
assert asked.outcome == .pending && gate.pending()[0].summary == 'Run make test'
answer := gate.decide(asked.request_id, .allow_scope, approval.GrantOptions{ max_uses: 5 }, 20)!
assert answer.kind == .allowed
again := gate.submit(build, 30)!
assert again.outcome == .allowed_by_grant && gate.grants()[0].uses == 1
```

- **Grants**: `.allow_scope` and `.deny_scope` answer the request and install a grant with a new id, which replaces any grant for the same `action` and `scope`. Both strings are compared byte by byte, without wildcards. A grant answers later submissions only: requests already pending stay pending, and the decision itself is not a use. `max_uses: 0` means unlimited uses, and `ttl_ms: 0` means no expiry. After a grant ends (it expires, is revoked or reaches `max_uses`), a later valid submission for that pair queues if `max_pending` has room and fails if the queue is full. `.allow_once` and `.deny_once` refuse grant options.
- **Risk**: an allow grant answers up to its `max_risk`, the risk of the request it came from, so `.allow_scope` for a `.low` request does not cover a `.medium` one. The gate's `max_grant_risk` (`.high` by default) is a second limit: `.allow_scope` for a request above it is an error. A submission above either limit is pending and does not use the grant. `max_grant_risk` cannot be `.critical`, so a person decides on every critical action unless a deny grant refuses it. Deny grants answer every risk and have the `max_risk` `.critical`.
- **Time**: pass a monotonic `now_ms`. A time before that of the last successful call is an error. A request expires after its `ttl_ms` or `default_request_ttl_ms` (60 s by default, 0 for never), is recorded as `.expired` and can no longer be decided. Expiry times stop at `max_u64`. When `now_ms` is already `max_u64`, `submit` returns an error instead of queueing a request with an expiry, and so does `decide` instead of installing a grant with one. Without an expiry both still work. Every successful call with `now_ms` drops what has expired, also `cancel_request` and `revoke_grant` when they return `false` because the id is not there. `pending`, `grants` and `history` take no time and show the gate as of the last such call, so call `sweep` before reading after a pause.
- **History**: each decision, answer by a grant, expired or canceled request and revoked grant gets one entry with a `seq` that counts from 1. The `risk` of a revoked grant is its `max_risk`. The oldest entries over `max_history` are dropped. New requests and expired, used up or replaced grants get none.
- **Limits**: `max_pending` is at most 128, `max_grants` 256 and `max_history` 512. A full queue refuses new requests and full grants refuse a new pair, while grants still answer and can be replaced. `action` and `scope` have 1 to 128 bytes of UTF-8 without white space or control characters, so encode a path with spaces. `summary` is one line of 1 to 512 bytes that may have spaces. All three refuse the 12 bidirectional controls of Unicode, such as U+202E, because they can disguise what a person approves. Right-to-left letters are accepted, and so are look-alike characters, so show `action` and `scope` beside the summary. Ids count from 1 and are never reused, and after `max_u64` a call that needs a new one fails.
- **Safety**: failed calls change nothing, and errors never repeat the input. Value copies of a gate are independent. The first value of each enum allows nothing: a `risk` left out is `.critical`, and the zero values of `Decision`, `GateOutcome` and `AuditKind` are `.deny_once`, `.pending` and `.denied`. On `ApprovalGate{}` and a gate decoded from JSON, the five calls with `now_ms` return errors, `is_initialized` returns `false` and the other three return empty arrays.
