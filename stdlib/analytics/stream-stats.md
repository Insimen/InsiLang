# Exact streaming integer statistics

[stream-stats.insi](stream-stats.insi) maintains a bounded summary of
successive signed 16-bit readings. It retains five scalar slots rather
than the input values, and can combine summaries from independent
partitions. Use it for quantities, sensor readings or other integers
between -32,768 and 32,767.

## State and calls

Reserve five consecutive scalar scratch slots beginning at a base in
0 through 65,531. Keep each state separate from other live scratch
reservations. Only the library may write the state after initialization.

| Offset | Meaning |
| --- | --- |
| 0 | Number of readings, from 0 to 65,536 |
| 1 | Exact signed sum |
| 2 | Exact sum of squares |
| 3 | Minimum, or 0 when empty |
| 4 | Maximum, or 0 when empty |

| Call | Effect |
| --- | --- |
| `stream_init(base)` | Reset all five slots to the empty state. |
| `stream_push(base,value)` | Incorporate one signed16 reading. |
| `stream_merge(base,other)` | Add the readings summarized by a disjoint state to the destination. The source is unchanged. |
| `stream_variance(base,sample,out)` | Write exact variance as an unreduced numerator and denominator to two disjoint scalar slots at `out`, from 0 through 65,534. Mode 0 is population variance; mode 1 is sample variance. |

All four calls return 1 on success. A reservation, structurally invalid
state or variance mode is refused with -1; an out-of-domain reading
with -2; an aggregate exceeding 65,536 readings with -3; and a variance
without enough readings with -4. No slots are changed on refusal.
Population variance requires at least one reading, sample variance
at least two. Empty merge sources are permitted. The exact mean is
sum/count for nonempty states.

Initialize using `stream_init` and update only through the public calls.
The internal state checks bound arithmetic and reject some structurally
invalid states. They cannot establish the history of arbitrary manually
edited scratch slots. This is not a proof of scratch ownership,
synchronization or a thread-safe shared accumulator.

Include `native/io.insi` and this module, followed by your application:

```insi
fn main(n)
    let a=stream_init(0)
    let b=stream_push(0,2)
    let c=stream_push(0,4)
    let d=stream_variance(0,1,5)
    if a+b+c+d!=4
        fail "Statistics refused."
    else
        write_lf(write_int(write_byte(write_int(0,get(5)),47),get(6)))
```

It prints `4/2`, i.e. exact sample variance 2. Partition the same
readings into separate initialized states and merge them for an identical
summary and fraction. The source state remains available; merging it
again counts those readings again.

## Arithmetic and storage

Let `n <= 2^16`, `|x| <= 2^15`, `s = sum(x)`, and `q = sum(x*x)`.
Then `|s| <= 2^31`, `0 <= q <= 2^46`, and both `n*q` and `s*s`
are at most 2^62, within signed64 range. For admitted summaries,
`n*q-s*s >= 0` by Cauchy–Schwarz. Population variance has denominator
`n*n`; sample variance has denominator `n*(n-1)`. Neither exceeds
2^32. This keeps the exact unreduced fraction representable without
floating-point rounding or multiplication overflow.

Push, merge and variance use constant scalar work and no per-reading
allocation. The five state slots and optional two result slots describe
caller scratch usage, not total process memory. The library is serial;
partitions can be processed independently and merged after completion.

## Verification

Run `bash compiler/tests/test-stream-stats.sh /path/to/insic-linux-x64`
or `bash compiler/tests/test-stream-stats.sh /path/to/wasi-run /path/to/insic.wasm`.
The independent synthetic oracle uses Python exact integers and rational
arithmetic. It checks each operation, including full capacity, signed16
extrema, empty and singleton states, same readings split into partitions,
overlap and bounds refusal, unchanged source and guard slots, and the last
available scratch reservation. No extra dependencies are used by the
InsiLang module.
