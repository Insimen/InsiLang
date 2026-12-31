# Mixed cooperative readiness selection

This optional pure InsiLang module lets one serial dispatcher poll task,
result-mailbox and channel readiness together. Include `cooperative.insi`,
`cooperative-results.insi`, `cooperative-select.insi`,
`cooperative-channel.insi` and `cooperative-mixed-select.insi` in that order.
The existing task selector remains independent and unchanged.

## Storage and ownership

Reserve `coop_mixed_words(capacity)` disjoint scalar words. Capacity is
1–256; maximum storage is 772 words (6,176 logical bytes) with no heap
or vector allocation. The first word must be zero for initialization.
This table has a different marker from the ordinary selector: neither
API can modify the other's table. Watches are one-based positions local
to the current membership epoch. Reset abandons watches, not target tasks
or channels; discard old watch positions after reset.

Kinds 1, 2 and 3 refer to exact generation task tokens in a scheduler
or result mailbox. Kinds 4 and 5 refer to a channel base and its capacity
at registration. The module checks each referenced region, scheduler
relationship, generation and overlap at registration and when polling.
A channel is caller-owned and has no generation token: do not discard or
externally clear/reinitialize a channel while watches remain. A different
capacity or invalid header is detected as stale; replacing a live channel
out of band with the same capacity is outside the contract. All regions
must remain disjoint and externally unmodified; the caller is responsible
for unrelated reservations. Use only in a single serial dispatcher.

## Public API

| Operation | Result |
| --- | --- |
| `coop_mixed_words(capacity)` | Required words, or −1 for invalid capacity |
| `coop_mixed_init(base,capacity)` | 1 fresh selector, else −1 |
| `coop_mixed_watch_ready(base,scheduler,token)` | Register kind 1 ready-task watch |
| `coop_mixed_watch_terminal(base,scheduler,token)` | Register kind 2 terminal-task watch |
| `coop_mixed_watch_result(base,mailbox,token)` | Register kind 3 result watch |
| `coop_mixed_watch_send(base,channel)` | Register kind 4 channel-send watch |
| `coop_mixed_watch_recv(base,channel)` | Register kind 5 channel-receive watch |
| `coop_mixed_size(base)` | Count, or −1 invalid |
| `coop_mixed_kind(base,watch)` | Registered kind, or −1 invalid watch |
| `coop_mixed_base(base,watch)` | Referenced table base, or −1 invalid watch |
| `coop_mixed_token(base,watch)` | Task token for kinds 1–3, otherwise −1 |
| `coop_mixed_channel_capacity(base,watch)` | Recorded channel capacity for kinds 4–5, otherwise −1 |
| `coop_mixed_status(base,watch)` | Availability or terminal status, described below |
| `coop_mixed_ready_count(base)` | Count actionable watches, or −1 invalid |
| `coop_mixed_stale_count(base)` | Count stale/invalid watches, or −1 invalid |
| `coop_mixed_poll(base)` | Next actionable watch index; 0 none/no stale; −2 none/stale; −1 invalid selector |
| `coop_mixed_reset(base)` | 1 reset, −1 invalid |

Registration returns a positive one-based watch position, 0 full, −1
invalid or duplicate kind/target/reference. A channel can have both a send
and receive watch. Registration of a valid closed/cancelled channel is
allowed: the terminal outcome is immediately actionable if that operation
would return a terminal status. Invalid registration and unavailable polls
do not change the selector or target tables.

Status 1 means operation ready and 0 means pending. Channel status −2
means closed (or closed and drained for receive); −3 means cancelled.
A valid closed channel with buffered data still has receive status 1.
Status −1 means a stale/invalid target or watch. Only 1, −2 and −3 are
**actionable** and counted by ready-count, so a closed/cancelled operation
can be handled without blocking. Poll returns only a watch position for
an actionable status; the caller queries status separately. If all watches
are pending/stale and any are stale, poll returns −2 with the cursor
unchanged. Stale references do not block healthy watches.

Each successful poll advances only the selector cursor, scanning after
the previous selection and wrapping. A continuously actionable watch is
selected within one full rotation of successful polls. A terminal or
ready watch can appear again until the caller handles it or resets the
list. Status, count and polling neither consume a message/result nor
reserve readiness or modify task states. The caller may explicitly call
`coop_chan_try_recv`, `coop_result_take`, `coop_block` or `coop_wake` as
appropriate. There is no hidden execution, wakeup, thread synchronization,
blocking wait, async runtime or automatic scheduler.

Registration, counting, polling and reset are bounded by capacity; field
access and one-watch status are constant-time. The mixed selector does
not add a channel dependency to existing task-selector programs.

## Local verification

The existing selector test gate runs the unchanged ordinary selector
first, followed by the separate mixed readiness guard and model corpus:

```sh
bash compiler/tests/test-cooperative-select.sh "$INSIC_NATIVE"
bash compiler/tests/test-cooperative-select.sh "$WASI_RUNNER" "$INSIC_WASM"
```

For an isolated mixed run, compile the guard from `stdlib/native/io.insi`, the five compute modules
listed in the introduction, and
`compiler/tests/cooperative-mixed-select-guards.insi` last. Successful
stdout with empty input is exactly `A`. Compile the replay driver from
`stdlib/native/io.insi`, `stdlib/native/binary.insi`, the five compute
modules, the prefixes of `cooperative-results-driver.insi` and
`cooperative-channel-driver.insi` before their respective `fn main(n)`
entries, and `cooperative-mixed-select-driver.insi` last.

Use the existing `compiler/tests/test-cooperative.sh --replay` mode with
`compiler/tests/cooperative-fixtures/cooperative-mixed-select.cases`,
2,291 operations across four transcripts, label `mixed-readiness`, and
the compiled driver (or WASI runner followed by the driver). The fixture
is inert data calculated by an independent model. The original selector
module and its old test assembly remain unchanged.
