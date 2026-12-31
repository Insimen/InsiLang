# Bounded worker fan-in

One consumer can receive from up to 15 independent producers on the Linux
x86-64 server profile. Include `channel.insi` followed by `fanin.insi`.
Each producer owns its own SPSC lane, including the authority to close
it. The consumer owns its round-robin cursor. This is not an MPMC queue.

Reserve `fanin_words(producers, cap)` consecutive 32-bit arena lanes,
or `3 + producers * (cap + 5)` words. The three group words hold the
producer count, capacity and cancellation flag. Each of 1–15 producers
has its own ring of capacity 1–65,536. Initialize the entire disjoint
range once before launching workers; all group and ring headers must
be zero. A failed extent or header preflight publishes nothing. A group
cannot be reset or reused, even after close or cancellation. Use no
direct channel API or raw memory operations on its lanes. Worker IDs
may be mapped to lane IDs by the caller; the API cannot prove ownership.

| Operation | Result |
| --- | --- |
| `fanin_words(producers, cap)` | Arena lanes required. |
| `fanin_init(base, producers, cap)` | Initialize all rings and publish the layout; return reserved lane count. |
| `fanin_try_send(base, producers, cap, producer, value)` | 1 sent, 0 full, -2 lane closed, -3 group cancelled. Only the designated producer may call. Signed i32 payloads only. |
| `fanin_close(base, producers, cap, producer)` | 1 closed or already closed, -3 group cancelled. Only the designated producer may call. |
| `fanin_try_recv(base, producers, cap, cursor)` | Packed nonnegative result on success, -1 empty snapshot with an open lane, -2 every lane closed and drained, -3 cancelled. Single consumer only. |
| `fanin_producer(result)` | Producer ID from a successful receive. |
| `fanin_value(result)` | Signed i32 payload from a successful receive. |
| `fanin_next(producers, cursor, result)` | Next polling cursor after a successful receive; preserve cursor for valid negative status. |
| `fanin_cancel(base, producers, cap)` | Idempotently cancel the group; return 1. Either side may call. |

The success encoding is `producer * 4294967296 + value + 2147483648`.
It fits a signed 64-bit value for every supported producer and payload.
For example, start the consumer cursor at zero:

```insi
let result = fanin_try_recv(base,producers,cap,cursor)
let next = fanin_next(producers,cursor,result)
if result >= 0
    let producer = fanin_producer(result)
    let value = fanin_value(result)
    handle(producer,value)
```

Use `next` for the next receive attempt. A poll scans at most one ring
per producer and stops at the first message. Advancing the cursor after
each delivery prevents a continuously ready lane from monopolizing
polls; the OS may still delay a producer. Each lane preserves FIFO
order, but there is no global publication order. Empty/full statuses
are snapshots, not durable promises. Closing one lane leaves the
other lanes active. A closed lane can still be drained.

Group cancellation is a monotonic flag checked by all wrapper operations.
A poll, publication or close that already observed an open group may
complete concurrently with cancellation. Future calls observing the
flag return -3; pending messages are abandoned rather than drained.
Cancellation neither rolls back prior work nor interrupts a worker.
Callers must join workers, bound their polling and handle worker failure.
No dynamic allocation, wait loop, blocking scheduler or per-message
record is used by the fan-in implementation itself.

Run the direct test suite with an independently verified Linux x86-64
server compiler:

```sh
bash compiler/server/tests/test-fanin.sh /path/to/verified-server-compiler
```

See [worker channel internals](channel.md) for the underlying acquire and
release atomic protocol. Other compiler targets do not expose the
required atomics.
