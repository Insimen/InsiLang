# Fixed-capacity collections

Add only the `.insi` modules you use. The three modules work independently, with the
caller choosing a region of the 65,536 scalar scratch slots. Keys, priorities, and
values accept the whole signed 64-bit range. Operations allocate no vectors and need
no garbage collector.

| Module | Purpose | Scratch slots for capacity C | Maximum C at base 0 |
| --- | --- | ---: | ---: |
| [map.insi](map.insi) | Counts, indexes, membership | 4 + 2C | 32,766 |
| [queue.insi](queue.insi) | FIFO, stack, sliding window | 3 + C | 65,533 |
| [heap.insi](heap.insi) | Work priorities, top-k selection | 2 + 2C | 32,767 |

Multiply by eight for scratch bytes. These figures exclude the executable,
input, output, runtime and stack. Call `map_init(base, capacity)`,
`queue_init(base, capacity)` or `heap_init(base, capacity)` to initialize
a region and return its base. Capacity must be positive. Use each module's
`*_words(capacity)` to place the next collection.

```insi
fn main(n)
    let counts = map_init(0,128)
    let pending = queue_init(counts + map_words(128),32)
    let queued = queue_push(pending,42)
    let updated = map_add(counts,queue_pop(pending),1)
    write_lf(write_int(0,map_get(counts,42,0)))
```

This example needs `stdlib/native/io.insi`, `map.insi` and `queue.insi`.
For all three modules, `*_size(base)` returns the number of entries,
`*_capacity(base)` returns the configured limit and `*_clear(base)` resets
the size and returns zero. Clearing leaves stale values in unused slots.
Keep regions disjoint and private to one writer. Pass initialized bases
directly. Do not let input supply a handle or overwrite the headers.
Invalid sizes and out-of-range regions fail before initialization.

## Integer map

- `map_set(m,key,value)` returns 1 for insertion, 0 for replacement or −1 if
  a new key cannot fit. Replacing an existing key works in a full map.
- `map_add(m,key,delta)` inserts the delta or adds it to the old value with
  checked arithmetic. It returns the same status codes as `map_set`.
- `map_has(m,key)` returns 1 or 0. Use `map_set(m,key,1)` for a set.
- `map_get(m,key,fallback)` returns the stored value or the supplied default.
- `map_remove(m,key)` returns 1 when removed and 0 when absent.

Linear probing handles collisions. Deletion shifts entries back when their
probe path crosses a vacancy. Key zero has its own presence flag and still
counts toward capacity. Initialization and clearing take O(C) work. Allow
spare capacity for expected constant-time operations, for example twice
the expected distinct count. The deterministic hash has O(C) worst-case
operations. Keep workloads bounded when keys come from untrusted inputs.
Long probe chains use logarithmic stack depth.

## Double-ended queue

- `queue_push(q,value)` appends and `queue_push_front(q,value)` prepends.
  Each returns 1 on success or 0 when full, leaving a full queue unchanged.
- `queue_front(q)` reads the first value. `queue_at(q,i)` reads from
  zero-based offset `i` relative to the front.
- `queue_pop(q)` removes and returns the front. `queue_pop_back(q)` removes
  and returns the last value.
- `queue_replace_tail(q,keep,value)` keeps the first `keep` entries and
  appends one value. It returns 0 if the retained prefix fills the queue
  and 1 on success. The prefix length must be between zero and the size.

All these operations take O(1) time. Empty reads and pops, invalid offsets
and invalid prefix lengths fail. Check `queue_size(q)` when emptiness is
expected.

## Binary min-heap

- `heap_push(h,priority,value)` returns 1 on success or 0 when full.
- `heap_priority(h)` and `heap_peek(h)` read the minimum priority and its
  value. Equal priorities prefer the smaller value.
- `heap_pop(h)` removes that pair and returns its value.
- `heap_replace(h,priority,value)` replaces the root and returns its old
  value. It preserves size and sifts down once.

Reads take O(1) time and mutations take O(log C). Reading, popping or
replacing an empty root fails. Use `heap_size(h)` to check first.

## Run the examples

Use Bash from the repository root with the [Linux compiler](../../compiler/targets/README.md)
available as `./insic-linux-x64`.

```sh
set -euo pipefail
cat stdlib/native/io.insi stdlib/collections/{map,queue,heap}.insi examples/collections/activity.insi | ./insic-linux-x64 > activity
cat stdlib/collections/queue.insi examples/collections/window-max.insi | ./insic-linux-x64 > window
chmod 700 activity window
printf '\001\000\002\000\003\000\004\000\004\000\003\000\005\000\003\000' | ./activity
printf '\002\005\003\001\004\004\006' | ./window | od -An -tu1
```

[Activity](../../examples/collections/activity.insi) reads little-endian u16 user IDs.
It prints the peak number of distinct users in a rolling 1,024-event window,
then the final window's three most frequent IDs. Higher IDs win frequency
ties. The sample prints `peak=5`, `3=3`, `4=2` and `5=1` on separate lines.
The collections reserve 5,135 slots (41,080 bytes) regardless of input length.

[Window maximum](../../examples/collections/window-max.insi) reads a width
minus one, followed by unsigned bytes. The sample uses width three and
outputs bytes 5, 4, 4 and 6. Each input index enters the deque once and
can leave it once. The complete pass takes linear time, using at most
259 scratch slots (2,072 bytes) and at most 256 nested prefix checks.

## Sliding-window comparison

On Linux x86-64 with an AMD EPYC 9V74, the width-256 fixture produced
65,280 identical output bytes. The following compares two algorithms
compiled with the same InsiLang compiler. Smaller windows can favor a
direct scan. Timing varies with CPU load and data.

| Algorithm | Median elapsed time | Linux executable bytes |
| --- | ---: | ---: |
| [Scan each window](../../compiler/tests/collections-reference.insi) | 77.088 ms | 1,331 |
| Monotonic deque | 7.080 ms | 4,104 |

The median ratio was **10.9×** for this input. Five warmups per program
preceded 31 runs each in alternating order, measured with Bash
`EPOCHREALTIME` around each process including startup, input and output
to `/dev/null`. The compiler SHA-256 was
`ad1c7baf403ed9312f7cc1c112deed3b4894b87214650371c14b789b925a7d43`.

After building `window` above, reproduce the workload with these commands.

```sh
./insic-linux-x64 < compiler/tests/collections-fixture.insi > fixture
./insic-linux-x64 < compiler/tests/collections-reference.insi > reference
chmod 700 fixture reference
printf '\377' | ./fixture > input
./reference < input > expected
./window < input | cmp - expected
wc -c input expected reference window
time ./reference < input > /dev/null
time ./window < input > /dev/null
```

[CI](../../.github/workflows/collections.yml) checks output equivalence,
a full 257-key collision chain, mixed operations against a direct-address
reference, invalid regions, signed extrema, empty pops, wraparound,
adjacent storage and heap ordering.
