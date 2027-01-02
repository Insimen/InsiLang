# Parallel computation and grouped metrics

Schedule ranges, run exact aggregations, and feed data through separate input
adapters. The InsiLang implementations use fixed-capacity memory, with no vector
allocation per event or garbage collector. Start with a [command-line tool or HTTP
handler](../../examples/compute/README.md).

| Execution model | Sources in order | Scheduling |
| --- | --- | --- |
| Linux x64 server | [linux.insi](linux.insi), [ranges.insi](ranges.insi) | One to 16 processes including the caller |
| Single invocation on any target | [portable.insi](portable.insi), [ranges.insi](ranges.insi) | One caller |
| Grouped latency from bytes | Either pair above, [events.insi](events.insi), [buffer.insi](buffer.insi) | Two range jobs |
| Grouped latency from a file or server buffer | Either pair above, [events.insi](events.insi), [file.insi](file.insi) | Two passes through the server's `pread` interface |
| Concurrent portable analytics | Byte-based portable sources plus native I/O, native binary and [shards.insi](shards.insi) | Two to seven caller-scheduled jobs per phase and a reducer |

## General-purpose range API

Define two ordinary functions in your application. Calls are statically
resolved. The [range test](../../compiler/server/tests/compute-range.insi)
is an independent example with signed 64-bit values.

```insi
fn compute_range(data: [byte], first, end, id, job)
    let sum = for i in first..end with value = 0
        value + at(data,i)
    if id
        compute_store(id - 1,sum)
    else
        sum

fn compute_merge(acc, id, job)
    acc + compute_load(id - 1)

fn main(n)
    let team = compute_team(n,compute_limit(0),65536)
    let memory = compute_reserve(team - 1)
    let sum = compute_run(bytes(0,n),n,team,0)
    write_lf(write_int(0,sum))
```

Build this example with the Linux x64 **server** profile and
`stdlib/native/io.insi`. Its direct fold has server-sized bounds. On a
portable profile, split folds into segments with upper bounds of 256,
as [the byte scanner](buffer.insi) does.

- `compute_team(count, maximum, grain)` returns at least one worker.
  It enforces a positive budget up to `compute_limit(0)` and a positive
  minimum grain. Each parallel range contains at least `grain` items.
  Count can be zero and must fit a signed 32-bit nonnegative integer.
- `compute_reserve(words)` uses the one server arena for signed 64-bit
  shared words. Call once for a nonempty allocation, then reuse it.
  A zero-word reservation does nothing. Each word occupies two 32-bit
  lanes. `compute_store` and `compute_load` preserve all signed bits.
- `compute_run(data, count, workers, job)` assigns contiguous half-open
  intervals using floor(count × rank / team). Set count to the number
  of records. The worker decides how to interpret data and the integer
  job tag. A zero count calls the parent on an empty interval.
- The parent keeps its local result and calls `compute_merge` for each
  child in rank order after joining all children. The worker writes
  to disjoint slots before returning. The runtime propagates child
  failures. Avoid nested teams, forking after initializing a device
  driver, and simultaneous writes to a shared word. A two-lane write
  has no atomicity guarantee.
- The portable backend rejects a multi-worker request. To schedule
  parallel portable analytics, use the [rank protocol](../../examples/compute/README.md#parallel-jobs-on-portable-targets).

## Cooperative task scheduling

For a portable single-dispatcher ready queue and explicit task state
transitions, use [cooperative scheduling](cooperative.md). It is separate
from OS worker parallelism and does not provide preemptive execution.
For portable nonblocking FIFO messages between steps in that serial
dispatcher, use [cooperative message channels](cooperative-channel.md),
with explicit full/empty, close/drain and cancellation statuses. The optional
[mixed readiness selector](cooperative-mixed-select.md) polls task, result,
and channel readiness together without consumption or hidden wakeup.

## Worker communication

A Linux x86-64 server team can use [bounded worker channels](channel.md)
for nonblocking single-producer/single-consumer messages, close/drain,
and cooperative cancellation. These are separate from range aggregation;
they use checked atomic control words and a fixed caller-reserved arena.
For multiple independent producers feeding one consumer, use [bounded
fan-in](fanin.md), which retains a separate SPSC lane per producer.

## Event queries

The [example format](../../examples/compute/README.md#wire-format)
uses eight-byte records. Call `compute_reserve(events_words(groups,team))`
once for the largest planned team and group count before processing
queries. Keep the chosen team within that allocation.

`events_analyze(data, groups, team, lo, hi, slow)` takes a byte view of
the rows alone. `events_analyze_file(rows, groups, team, lo, hi, slow)`
uses server input file 3 and verifies its length. They return the count
of selected rows, or −1 for malformed input. A failed allocation,
unreadable file, child failure or inconsistent histogram can terminate
the operation. Ignore all results on failure.

Keep data immutable across both passes. Each status must be 100–599.
Filtering uses the inclusive interval [lo, hi]. The slow counter
includes durations equal to the threshold. Read the most recent
successful query with `events_value(group, field)`.

| Field | Meaning |
| ---: | --- |
| 0 | Number of matching rows |
| 1–5 | Counts by status class, from 1xx to 5xx |
| 6, 7 | Total latency in milliseconds and total response bytes |
| 8, 9 | Minimum and maximum latency in milliseconds |
| 10 | Slow request count |
| 11–13 | Exact nearest-rank p50, p95 and p99 in milliseconds |

An empty group returns zero for all fields. The first pass builds
the totals and one 256-bin histogram of the high latency byte per
group. The reducer finds the bin containing each requested percentile
at rank ceil(p × count / 100). The second pass counts the low bytes
of the selected bins. When several percentiles select the same high
byte, one low-byte histogram serves all of them. This produces integer
order statistics without sorting the records or allocating a full
65,536-bin histogram per group.

Per worker, each active group uses 800 private scalar words. With G
groups and W workers the shared reservation is
`8 × (W − 1) × (1 + 768 × G)` bytes. The same space handles both passes.
Groups occupy slots 0 through 800G − 1 for 1 ≤ G ≤ 64. Slots 51200
through 51205 hold query and rank state. The file backend uses slots
52000 through 64287 for a 96 KiB read buffer per worker. The server
can process up to 2,147,483,647 eight-byte records per file query.
All supported counts, totals and the example's rounded microsecond
mean fit signed 64-bit arithmetic.

For explicit serial channel park/wake integration (no reservation or threads),
see [cooperative wait bridge](cooperative-wait.md).
