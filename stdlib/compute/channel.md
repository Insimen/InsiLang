# Bounded worker channels

The Linux x86-64 server profile supports fixed-capacity signed 32-bit
channels between the existing forked workers. Include
`stdlib/compute/channel.insi` in the application. No garbage collection,
per-message allocation, kernel wait or polling loop is performed by the
channel itself.

Allocate the shared arena with `arena` before calling `launch`. Each
channel consumes `channel_words(capacity)` consecutive 32-bit lanes
(`capacity + 5`, including four header lanes and one spare ring slot).
Capacity must be between 1 and 65,536. Place each channel in a disjoint
range of the arena and initialize its initially zero header once, before
the workers start. Do not modify or alias channel memory using other
arena functions, and do not reset a live or closed channel. The API
checks numeric address bounds, capacity consistency, header state and
both ring indices. Runtime lane accesses remain bounds-checked.

| Operation | Result |
| --- | --- |
| `channel_words(cap)` | Required arena lanes. |
| `channel_init(base, cap)` | Validate the entire region and publish the immutable capacity; returns required lanes. |
| `channel_try_send(base, cap, value)` | 1 if sent, 0 if full, -2 if closed, -3 if cancelled. Values outside signed i32 fail. |
| `channel_try_recv(base, cap)` | A nonnegative encoded signed i32 payload, -1 if empty/open, -2 if closed/drained, -3 if cancelled. |
| `channel_value(result)` | Decode a successful receive result; rejects all status values. |
| `channel_close(base, cap)` | Producer-only. Return 1 when closing or already closed, -3 if cancelled. |
| `channel_cancel(base, cap)` | Either side. Return 1, idempotently cancelling the channel. |

A receive result is the signed payload plus 2,147,483,648. This makes
every signed i32 value representable without allocating a result record
or confusing the payload with an empty/full/error status.

Exactly one producer may send and close, and exactly one consumer may
receive. On this target, checked acquire loads and release stores ensure
the producer publishes a slot only after writing the payload and the
consumer releases a slot only after reading it. When the producer closes,
the consumer can continue draining previously published values. After
drain, reads return -2. A full/empty response is a snapshot: the caller
may retry within its own bounded wait policy.

Cancellation wins any race with close; it abandons queued payloads
instead of draining them. An operation that observed open (or a receive
that observed closed) before a concurrent cancellation may complete.
Operations that observe cancellation return -3 without reading or
publishing a payload. Cancellation is not rollback of previously
completed operations.

This is a narrow SPSC protocol on Linux x86-64 shared worker memory,
not general threads, an asynchronous scheduler, a wait-free MPMC queue,
or automatic ownership transfer. Concurrent producers or consumers,
external header mutation, overlapping regions, and reuse after reset
are not supported. Other target profiles do not expose these atomic
primitives. The caller owns worker lifetime, timeout, failure handling
and polling policy. A failed worker is not automatically converted to
a channel cancellation signal.

For multiple independent producers and one consumer, see
[bounded fan-in](fanin.md). Each lane still has one producer and one consumer.
