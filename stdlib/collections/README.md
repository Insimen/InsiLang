# Fixed-capacity collections

Add only the `.insi` modules you use. They work independently, with the
caller choosing a region of the 65,536 scalar scratch slots. Map, queue, heap
and ordered set accept the full signed 64-bit integer range; the dense bitset,
disjoint set and weight tree are for bounded nonnegative key domains.
Operations allocate no vectors and need no garbage collector.

| Module | Purpose | Scratch slots for capacity C | Maximum C at base 0 |
| --- | --- | ---: | ---: |
| [map.insi](map.insi) | Counts, indexes, membership | 4 + 2C | 32,766 |
| [queue.insi](queue.insi) | FIFO, stack, sliding window | 3 + C | 65,533 |
| [heap.insi](heap.insi) | Work priorities, top-k selection | 2 + 2C | 32,767 |
| [indexed_queue.insi](indexed_queue.insi) | Stable dense keys, changing priorities, min/max scheduling | 3 + 3C | 21,844 |
| [shortest_path.insi](shortest_path.insi) | Directed nonnegative shortest paths (include indexed queue) | 6V + 6 + 2E total | 10,921 vertices (E ≤ 2) |
| [ordered_set.insi](ordered_set.insi) | Sorted unique keys, rank and index access | 2 + C | 65,534 |
| [bitset.insi](bitset.insi) | Dense nonnegative membership | 3 + ceil(C/63) | 4,128,579 |
| [disjoint_set.insi](disjoint_set.insi) | Disjoint components, union/connectivity | 2 + C | 65,534 |
| [weight_tree.insi](weight_tree.insi) | Dynamic prefix/range weights and weighted ranks | 2 + C | 65,534 |
| [interval_set.insi](interval_set.insi) | Compact signed half-open coverage ranges | 2 + 2C | 32,767 |

Multiply by eight for scratch bytes. These figures exclude the executable,
input, output, runtime and stack. Call `map_init(base, capacity)`,
`queue_init(base, capacity)`, `heap_init(base, capacity)` or
`oset_init(base, capacity)` to initialize a region and return its base. Capacity must be positive. Use each module's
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
For all four modules, `*_size(base)` returns the number of entries,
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

## Indexed min/max priority queue

Include `indexed_queue.insi` when each dense key in `0..domain-1` has at
most one live priority. Unlike `heap.insi`, it can change an existing
key's priority in either direction or remove that key directly, without
adding stale duplicate entries. This is useful for bounded graph search
and scheduling. Priorities accept every signed 64-bit integer, including
both extrema. Equal priorities prefer the smaller key in both modes.

| Operation | Result |
| --- | --- |
| `ipq_words(domain)` | Required scratch words: `3 + 3*domain`, domain 1 through 21,844. |
| `ipq_init(base,domain,mode)` | Empty queue; mode 0 is min, 1 is max; returns base. |
| `ipq_capacity(base)`, `ipq_size(base)`, `ipq_mode(base)` | Domain, live count, mode. |
| `ipq_has(base,key)` | 1 present, 0 absent. |
| `ipq_priority(base,key)` | Priority of a live key; absent key fails. |
| `ipq_set(base,key,priority)` | 1 inserted, 0 updated (including unchanged priority). |
| `ipq_remove(base,key)` | 1 removed, 0 absent. |
| `ipq_peek(base)`, `ipq_peek_priority(base)` | Best live key and its priority; empty queue fails. |
| `ipq_pop(base)` | Remove and return best key; empty queue fails. |
| `ipq_clear(base)` | Empty the queue and reset inverse positions, returns 0. |

All valid keys fit at once; a full valid queue still permits updates of
any key. There is no reserved priority sentinel and no global sequence
clock. The mode is fixed at initialization. If the application needs an
arbitrary signed key or independent insertions with the same key, use
the map and ordinary heap as appropriate.

Header and three dense lanes require exactly `3 + 3C` slots. At maximum
capacity this is 65,535 slots (524,280 scratch bytes, excluding runtime,
stack, input/output and executable), leaving one adjacent scratch slot;
the region also fits at base 1 through the final slot 65,535.
Initialization/clear are O(C); membership, priority read and peek are
O(1); update, remove, and pop are O(log C) with logarithmic stack depth.
No heap vector, sign negation, subtraction of priorities or host helper
is used. Before moving entries, validate the entire affected path and
its adjacent child edges and inverse links. Invalid public bounds,
region, mode, size, accessed inverse links and accessed order fail before
a mutation. These local checks are not a full integrity scan of unrelated
scratch words. The base must be a privately owned initialized region;
never let untrusted input supply a handle or overwrite headers/payloads.
Only positions are cleared; unused old priority and heap words are stale
and not a data-erasure guarantee. No concurrency or synchronization is
provided.

```insi
fn main(n)
    let q=ipq_init(0,8,0)
    let first=ipq_set(q,3,40)
    let second=ipq_set(q,1,20)
    let improved=ipq_set(q,3,10)
    write_lf(write_int(0,ipq_pop(q)))
```

With `stdlib/native/io.insi`, this prints `3` (one entry for each key).
The native/WASI collection gate includes the new independent direct-
address reference, 4,096 seeded mixed operations for each mode (8,192
total), signed extrema, exact maximum region and final slot, full-key
updates/pop ordering, adjacent canaries, and 36 exact failure cases.
The same `compiler/tests/test-ordered-set.sh` command below invokes it.

## Nonnegative directed shortest paths

Include `indexed_queue.insi` and then `shortest_path.insi` for a bounded
single-source shortest path on immutable compressed sparse row (CSR)
input. Vertices are dense keys 0 through V − 1, edges are directed,
parallel edges and self loops are legal, and weights are nonnegative
signed 64-bit integers. Negative weights are rejected even in a component
unreachable from the source. This is not a signed-weight solver.

The caller places the graph at a base in scratch:

- V + 1 offsets, nondecreasing, beginning at zero and ending at E;
- exactly E destination keys, each in 0 through V − 1;
- exactly E weights, each in 0 through 9,223,372,036,854,775,807.

The outgoing edges of vertex v occupy indices [offset[v], offset[v+1]).
Place the output/work region disjoint from the graph, in either order.

| Operation | Result |
| --- | --- |
| `sp_graph_words(V,E)` | Size of CSR input, V + 1 + 2E; checks aggregate capacity. |
| `sp_work_words(V)` | Result and queue scratch, 5V + 5 words. |
| `sp_solve(graph,work,V,E,source)` | Validate full input and regions, solve; return work base. Graph is unchanged. |
| `sp_vertices(work)` | Vertex count of completed result. |
| `sp_source(work)` | Source of completed result. |
| `sp_distance(work,key)` | Exact representable nonnegative distance, −1 unreachable, −2 reachable but shortest distance beyond signed64. |
| `sp_parent(work,key)` | Predecessor key of a representable path; −1 for source, unreachable and overflow-only targets. |

No representable distance is reserved, including INT64_MAX. Addition
occurs only when the weight fits the remaining signed64 range. An
overflow candidate never replaces a representable path, and a finite
alternative can replace an earlier overflow candidate. After the
representable distances are complete, the same queue propagates remaining
overflow-only reachability. Because weights are nonnegative, extending
such a path cannot return to the representable range. Unreachable and
overflow-only targets are therefore distinct, even through zero-weight
cycles. A path exceeding signed64 is classified, not returned as a
wrapped or saturated numeric distance.

The indexed min queue keeps at most one live entry per key; equal queue
priorities choose the smaller key. Predecessors change only for strictly
better paths. With the same CSR order and source, the result is
deterministic; it is not a promise of the lexicographically smallest
optimal path. For a finite target, follow predecessor keys to the source.
Each predecessor was already popped when the improvement occurred;
equal-distance zero-weight cycles cannot make a predecessor cycle.

The graph, distances, parents and queue together need exactly
`6V + 6 + 2E` scalar words, with V in 1 through 10,921, E in 0 through
32,762 and aggregate at most 65,536. For example, V = 10,921 and E = 2,
or V = 1 and E = 32,762, fits the full scratch space (524,288 bytes).
Read-only CSR validation and initialization are O(V + E); solving,
including overflow propagation, is O((V + E) log(V + 1)) work. Each
pass pops at most V vertices and examines each vertex's outgoing edges
at most once. There is no allocated vector or host helper; the queue's
movement uses logarithmic stack depth. These are storage-layout and
algorithmic bounds, not actual process RAM, code size or throughput
measurements.

Validate every input offset, destination, weight and region (including
overlap) before the first result/work write. These admission refusals
are read-only. Use privately owned disjoint scratch, supply the actual
graph and result bases, and do not modify graph/results during solving or
querying. Accessors check their local headers, bounds and result links;
they do not authenticate arbitrary overwritten storage or reconstruct an
entire corrupt chain. Only a completed solve publishes its result tag.
An interrupted computation or resource exhaustion is not transactional;
discard its work region. The graph's representation must remain
immutable until solving completes.

```insi
fn main(n)
    // 0 -> 1 (weight 9), 0 -> 2 (weight 2), 2 -> 1 (weight 3).
    let offsets=put(0,0)+put(1,2)+put(2,2)+put(3,3)
    let targets=put(4,1)+put(5,2)+put(6,1)
    let weights=put(7,9)+put(8,2)+put(9,3)
    let result=sp_solve(0,sp_graph_words(3,3),3,3,0)
    write_lf(write_int(0,sp_distance(result,1)))
```

Add `stdlib/native/io.insi` before the queue and path modules; the example
prints `5`. The existing native/WASI collection gate includes 32 seeded
graphs, 352 all-source solves, 3,872 vertex observations against independent
Floyd-Warshall and Warshall matrices, verified parent-edge chains, exact
signed64 extrema, overflow-only and unreachable cases, parallel edges,
zero-weight cycles, both maximum capacity arrangements, immutable inputs,
canaries and 38 exact negative contract tests. Run the same test adapter
documented below.

## Ordered integer set

Include `ordered_set.insi` for a fixed-capacity set that maintains keys
in ascending signed-integer order. Unlike a hash map used for membership,
it keeps one word per available key plus two header words. Every signed
64-bit key is representable, including zero and both extrema. There is no
allocation or reserved key sentinel.

| Operation | Result |
| --- | --- |
| `oset_words(capacity)` | Required scratch words: `2 + capacity`; capacity 1 through 65,534. |
| `oset_init(base, capacity)` | Initialize an empty set and return its base; invalid regions fail. |
| `oset_capacity(base)`, `oset_size(base)` | Configured capacity and current distinct count. |
| `oset_insert(base,key)` | 1 inserted, 0 already present, −1 if the set is full and the key absent. |
| `oset_has(base,key)` | 1 if present, 0 otherwise. |
| `oset_remove(base,key)` | 1 removed, 0 if absent. |
| `oset_lower_bound(base,key)` | Zero-based rank of the first key greater than or equal to `key`, which equals the number of keys strictly smaller than `key`. May equal size. |
| `oset_at(base,index)` | Key at zero-based ascending index; invalid or empty index fails. |
| `oset_clear(base)` | Reset size to zero, return zero. |

A duplicate insert is a no-op even at full capacity. A refused new key
or absent removal leaves the live set unchanged. Insertion and removal
preserve ascending order. Iterate `index` from zero up to (not including)
`oset_size(base)`; mutation can shift subsequent indices, so do not
assume that an index remains stable across edits. Initialization and
clear take O(1) time and leave unused slots stale. Membership and lower
bound take O(log n), index access O(1), and insertion/removal O(n) worst
case because entries shift. The binary search uses logarithmic stack
depth; shifts use bounded scalar folds without allocating temporary
arrays. This favors memory-constrained or read-heavy workloads that need
ordered enumeration; for high-churn large unordered data, the hash map
may be more appropriate. A set with capacity 65,534 occupies exactly
65,536 scratch words (524,288 bytes), excluding the runtime's normal
reserved memory, stack, input, output and executable. These are storage
layout bounds, not a process RSS claim.

```insi
fn main(n)
    let s = oset_init(0,4)
    let a = oset_insert(s,42)
    let b = oset_insert(s,-7)
    let c = oset_insert(s,3)
    let d = oset_insert(s,42)
    for index in 0..oset_size(s) with output = 0
        write_lf(write_int(output,oset_at(s,index)))
```

Include `stdlib/native/io.insi` before `ordered_set.insi` for the
[printing example](../../examples/collections/sorted-set.insi). It outputs
`-7`, `3`, `42` on separate lines. As for the other collections, use exclusively owned initialized scratch regions; this is
not a concurrency primitive or a protection boundary for overwritten
scratch storage. Invalid bases, capacities, region bounds, sizes and
indices fail before the operation proceeds.

The native and WASI synthetic conformance suite checks signed extrema,
4,096 deterministic updates against a direct-address reference, ordered
iteration and rank after every update, full capacity and maximal suffix
shifts, disjoint adjacent regions, exact final slot and invalid contract
refusals:

```sh
bash compiler/tests/test-ordered-set.sh "$INSIC"
bash compiler/tests/test-ordered-set.sh "$WASI_RUNNER" "$INSIC_WASM"
```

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

## Dense bounded integer bitset

Include `bitset.insi` for membership over a fixed nonnegative integer
domain, with valid keys 0 through domain − 1. Unlike the ordered set,
it stores 63 nonnegative bits per scratch word; no sorting, arbitrary
signed keys, heap allocation or garbage collection is needed.

| Operation | Result |
| --- | --- |
| `bset_words(domain)` | Required scratch words: 3 + ceil(domain / 63). Domain 1 through 4,128,579. |
| `bset_init(base,domain)` | Initialize an empty bitset and return its base. |
| `bset_capacity(base)`, `bset_size(base)` | Domain bound and current cardinality. |
| `bset_has(base,key)` | 1 present, 0 absent. |
| `bset_insert(base,key)` | 1 newly inserted, 0 already present. |
| `bset_remove(base,key)` | 1 removed, 0 already absent. |
| `bset_clear(base)` | Clear every payload word and reset cardinality; returns 0. |

Initialization validates the complete region before writes. Header,
cardinality, selected payload word (including unused tail bits) and key
bounds are checked before mutation; unused padding stays zero. No signed
overflow occurs when setting an absent bit or clearing a present bit.
This is not a corruption detector for arbitrary overwritten scratch, a
protection boundary, or a multi-writer synchronization primitive. Keep
regions initialized, exclusive and disjoint as for other collections.

Membership, insertion and removal use at most 62 scalar doublings
to select a bit; no loop over the domain. Initialization and clearing
take O(ceil(domain / 63)) work. For a 65,536-key domain there are 1,041
payload words plus three headers (8,352 scratch bytes). The maximum
domain uses all 65,536 scratch words at base zero. These are storage
layout bounds, **not process RSS measurements**. Runtime, executable,
input, output and stack are excluded.

The existing ordered-set conformance adapter also checks bitsets on
native and WASI: 4,096 direct-address reference updates, full 63-bit
word and maximum scratch placement, adjacent canaries, clear/reuse,
seven inert independent operation streams (9,509 operations) and
23 exact contract refusals.


## Bounded disjoint set (union-find)

Include `disjoint_set.insi` for incremental connectivity over integer keys
from zero through domain minus one. Use it to group records, track connected
components or test whether adding an edge joins two components. It does not
store edges, remove an edge, split a component or implement a graph solver.

| Operation | Result |
| --- | --- |
| `dset_words(domain)` | Scratch words: 2 + domain; domain 1 through 65,534. |
| `dset_init(base,domain)` | Initialize every key as a singleton; return base. |
| `dset_capacity(base)` | Configured key domain. |
| `dset_count(base)` | Current number of components. |
| `dset_find(base,key)` | Current representative index of a key. |
| `dset_component_size(base,key)` | Number of keys in that component. |
| `dset_same(base,left,right)` | 1 if in the same component, otherwise 0. |
| `dset_union(base,left,right)` | 1 joins distinct components; 0 if already joined. |
| `dset_reset(base)` | Reset all keys to singletons, return zero. |

The larger component's root remains representative; equal-sized components
choose the smaller root index. The representative can change when another
union occurs, so do not treat it as a durable identity. Read-only queries
do not compress paths or mutate scratch. From a valid initialized forest,
union by size gives each key at most 15 parent edges across the supported
domain. Find, same, size and union require at most logarithmic root traversal;
count and capacity are constant-time, while init/reset touch all domain
words. The maximum region occupies exactly 65,536 scratch words (524,288
bytes); this is a layout bound, not process RAM or measured speed.

The caller must exclusively own an initialized nonoverlapping region and
pass only its actual base. Region, tag, component count, keys and traversed
links are checked before use; malformed traversed paths are bounded,
including cycles, invalid parent indices and implausible root sizes.
Distinct-root union also checks the combined size/count before its three
scratch writes. Invalid keys or those detected local invariants fail before
any write in union; duplicate unions perform no writes. Reset validates the
header/count and overwrites all old links without trusting them. This is
not an integrity scan of untouched links or a recovery/authentication API.
Do not expose the region or the internal helper functions to untrusted
callers. Fuel exhaustion, interruption and process failure do not imply
atomic rollback; the caller should discard interrupted mutation state.

```insi
fn main(n)
    let s=dset_init(0,8)
    let first=dset_union(s,0,3)
    let second=dset_union(s,3,7)
    write_lf(write_int(0,dset_component_size(s,7)))
```

This example prints 3 and needs `stdlib/native/io.insi` and
`disjoint_set.insi`.


## Dynamic nonnegative weight tree (Fenwick)

Use `weight_tree.insi` to track a mutable sequence of nonnegative integer
weights: event counts, histogram buckets or weighted ranks, without
materializing conceptual repeated values. The key domain is zero through
domain minus one, and the sum of all weights cannot exceed the signed
64-bit maximum (9,223,372,036,854,775,807). This is not floating-point
sampling, sorting, a random generator or a signed-weight structure.

| Operation | Result |
| --- | --- |
| `wtree_words(domain)` | Required scratch words: 2 + domain; domain 1 through 65,534. |
| `wtree_init(base,domain)` | Set all weights to zero, return base. |
| `wtree_capacity(base)` | Configured domain. |
| `wtree_total(base)` | Cached current total. |
| `wtree_prefix(base,end)` | Sum on half-open range [0,end). |
| `wtree_range(base,start,end)` | Sum on half-open range [start,end); empty ranges return zero. |
| `wtree_point(base,key)` | Current weight of one key. |
| `wtree_add(base,key,amount)` | 1 updates weight by a positive amount; 0 for zero amount. |
| `wtree_sub(base,key,amount)` | 1 subtracts a positive amount; 0 for zero amount. |
| `wtree_rank(base,rank)` | Zero-based key containing zero-based cumulative rank; require 0 <= rank < total. Zero-weight keys are skipped. |
| `wtree_clear(base)` | Reset all weights to zero, return zero. |

One partial-sum word per key and two header words occupy at most 65,536
scratch words (524,288 bytes). No allocatable array, additional scratch or
host helper is used. For valid initialized regions, prefix traverses at
most sixteen disjoint Fenwick nodes, and a point update touches at most
sixteen ancestors. The low-bit step uses four bounded divisibility tests
for each positive index. Prefix, range, point and update use logarithmic
node visits; rank uses sixteen binary descent steps plus bounded prefix
validation. Capacity and cached total are constant-time; init/clear touch
every domain word. These are layout/algorithmic bounds, not measured
process RAM, binary-size or throughput claims.

The caller must exclusively own the actual initialized region, disjoint
from other storage. Negative amounts, invalid keys/ranges/ranks, total
overflow, and subtracting more than a point's current weight fail.
Region/header and examined nodes are checked before access; summed prefix
nodes cannot exceed cached total. A full-domain prefix must equal total.
An update checks the full-domain total and point, then validates every
ancestor word before the first mutation. With valid serialized state and
sufficient runtime resources, checked rejection happens without scratch
writes. Zero-amount updates make no writes. Read queries make no writes;
rank also checks its returned key's prefix boundaries. This is not a full
integrity scan of untouched nodes or an authentication API. Internal
helpers are not public untrusted input interfaces. Interruption/fuel
exhaustion during mutation is not transactional; discard interrupted
state. Clear checks the header and resets all old partial sums.

```insi
fn main(n)
    let w=wtree_init(0,8)
    let first=wtree_add(w,2,4)
    let second=wtree_add(w,6,3)
    write_lf(write_int(0,wtree_rank(w,4)))
```

This example prints 6 and needs `stdlib/native/io.insi` and
`weight_tree.insi`.


## Canonical half-open interval set

Include `interval_set.insi` to represent sparse coverage ranges instead
of enumerating individual keys: received byte extents, covered time
ranges, reserved spans or deduplicated ranges. Each nonempty interval is
half-open [lo,hi), with lo < hi. Both endpoints may be any signed 64-bit
value, including both extrema; the largest signed value may be an end
but cannot itself be contained because no greater signed endpoint exists.
Adjacent or overlapping intervals coalesce. Live intervals are sorted,
nonoverlapping and nonadjacent. No endpoint addition, subtraction or
length calculation is needed, so wide ranges do not overflow.

| Operation | Result |
| --- | --- |
| `iset_words(capacity)` | Scratch words: 2 + 2*capacity; 1 through 32,767 intervals. |
| `iset_init(base,capacity)` | Empty collection, return base. |
| `iset_capacity(base)`, `iset_size(base)` | Configured capacity and current canonical interval count. |
| `iset_start(base,index)`, `iset_end(base,index)` | Signed endpoints at zero-based sorted interval index. |
| `iset_contains(base,key)` | 1 if the key is covered, else 0. |
| `iset_covers(base,lo,hi)` | 1 if the entire nonempty range is covered, else 0. |
| `iset_overlap(base,lo,hi)` | 1 if a nonempty intersection exists, else 0; touching alone is not overlap. |
| `iset_add(base,lo,hi)` | 1 changes coverage, 0 already covered, -1 insufficient canonical interval capacity. |
| `iset_remove(base,lo,hi)` | 1 changes coverage, 0 no intersection, -1 insufficient capacity to retain split fragments. |
| `iset_clear(base)` | Empty collection, return zero. |

Invalid/inverted or empty ranges, invalid indexes and invalid examined
metadata fail explicitly. Capacity refusals and already-covered/absent
operations do not write scratch. Adding a range can merge several stored
intervals while full; cutting one interior range can create two fragments.
No mutation expands covered keys. The maximum collection region occupies
exactly 65,536 scratch words (524,288 bytes), not an RSS measurement.

Header access and indexed endpoints take constant-time slot checks.
Contains/covers/overlap use binary search over live intervals, at most
15 nonterminal search levels for the admitted capacity. Add/remove
search both boundaries, check affected pairs plus moved suffix when
needed, then shift overlapping pairs in the correct direction and write
at most two result pairs. Worst-case mutation visits O(C) live pairs with
O(log C) boundary search; no heap/vector or temporary scratch array.
Init/clear change headers only and leave unused slots stale.

The caller must exclusively own the initialized, nonoverlapping region
and pass the actual base. Local pair and neighboring separation checks
bound reads and writes, but binary searches assume a valid initialized
canonical set; this is not an integrity scan of untouched pairs or an
untrusted caller authentication API. A modifying operation validates
both boundary locations, all affected pairs and moved suffix before
writing; capacity/duplicate/no-intersection refusal paths stay read-only.
No transactional rollback is provided for interrupted mutation or fuel
exhaustion. Internal helper functions are not untrusted entry points.

```insi
fn main(n)
    let s=iset_init(0,16)
    let a=iset_add(s,0,100)
    let b=iset_add(s,100,200)
    let c=iset_remove(s,40,60)
    write_lf(write_int(0,iset_size(s)))
```

The example prints 2 and needs `stdlib/native/io.insi` and
`interval_set.insi`.
