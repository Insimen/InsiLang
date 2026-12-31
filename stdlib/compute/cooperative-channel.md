# Portable cooperative message channels

`cooperative-channel.insi` provides a bounded nonblocking FIFO of signed
64-bit messages for a single serial dispatcher. Cooperative tasks can send
and receive messages while running, rather than only publishing a final
result. The module does not execute, block, wake or cancel tasks on its own.
It is not a thread-safe channel, an OS queue, an async runtime, a network
service or a replacement for the Linux shared-worker channel.

## Storage and invariants

Reserve `coop_chan_words(capacity)` exclusive consecutive scalar words.
Capacity is 1–256. The five header words hold a marker, capacity, state,
count and ring head, followed by `capacity` payloads. The maximum table
uses 261 words (2,088 logical bytes). It allocates no vectors, uses the
existing bounded scalar workspace, and has no external dependencies.

Initialization requires a zero marker and validates the entire region
before clearing and initializing it. An initialized channel cannot be
reset or reinitialized, including after close or cancellation. To discard
a channel, abandon all references and clear its entire reserved region
outside this API. The caller owns reservations; disjoint channels must
not overlap each other, scheduler state, or unrelated scratch data. No
concurrent calls or external writes to a live channel are supported.

The operations check the marker, capacity, complete region, state, ring
head and count before accessing payloads. A cancelled table has zero count
and head. Numeric bounds are checked before any out-of-range access.
The output slot must be 0–65535 and outside the channel's entire region.
The caller is responsible for all other output reservations.

## Public API

| Operation | Behavior |
| --- | --- |
| `coop_chan_words(capacity)` | Required words, or −1 invalid |
| `coop_chan_init(base,capacity)` | 1 fresh channel, or −1 invalid/already initialized |
| `coop_chan_state(base)` | 1 open, 2 closed, 3 cancelled, −1 invalid |
| `coop_chan_count(base)` | Queued messages, or −1 invalid |
| `coop_chan_send_ready(base)` | 1 space available, 0 full, −2 closed, −3 cancelled, −1 invalid |
| `coop_chan_recv_ready(base)` | 1 message available, 0 empty/open, −2 closed/drained, −3 cancelled, −1 invalid |
| `coop_chan_try_send(base,value)` | Same status as send-ready; 1 publishes value |
| `coop_chan_try_recv(base,out)` | Same status as recv-ready; 1 writes and consumes value, −1 invalid output |
| `coop_chan_peek(base,out)` | Same status as receive, but does not consume |
| `coop_chan_close(base)` | 1 close or already closed, −3 already cancelled, −1 invalid |
| `coop_chan_cancel(base)` | 1 cancel or already cancelled, −1 invalid |

Every signed 64-bit value, including 0, negative status numbers, and the
signed endpoints, is valid payload data. The status is returned separately
from the payload at `out`. Invalid output locations take precedence over
availability; a failed send, receive or peek never mutates the channel or
output. Close preserves queued messages in FIFO order and forbids new
sends. Cancellation is terminal, wins over close, abandons queued messages,
and clears their storage. A consumed message slot is also cleared. This is
ordinary local state clearing, not a secure-erasure guarantee. Readiness
is a nonmutating snapshot, not a reservation or an automatic wake.

Queries, send, receive, peek and close take constant time; initialization
and cancellation scan at most the capacity. A caller may use the existing
cooperative scheduler to block and explicitly wake tasks when readiness
changes. No operation transitions any scheduler state itself.

## Local verification

The existing cooperative test gate now runs the unchanged scheduler corpus
and this separate channel guard and model corpus:

```sh
bash compiler/tests/test-cooperative.sh "$INSIC_NATIVE"
bash compiler/tests/test-cooperative.sh "$WASI_RUNNER" "$INSIC_WASM"
```

For an isolated channel run, include `stdlib/native/io.insi`, `stdlib/native/binary.insi`,
`stdlib/compute/cooperative-channel.insi` and
`compiler/tests/cooperative-channel-driver.insi` in that order to compile
the pure replay driver. The separate guard program also includes
`stdlib/compute/cooperative.insi` before the channel module and
`compiler/tests/cooperative-channel-guards.insi` last. Run the guard
with empty stdin; successful stdout is exactly `A`.

Use the existing `compiler/tests/test-cooperative.sh --replay` adapter
with `compiler/tests/cooperative-fixtures/cooperative-channel.cases`,
2,596 operations across four transcripts, label `cooperative-channel`,
and the compiled driver (or WASI runner followed by the driver). No executable foreign reference implementation is in the
repository. The independent model and fixture are deterministic.
