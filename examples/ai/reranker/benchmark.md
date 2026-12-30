# InsiRank: benchmark and offline replay

## Measured result

Linux x86-64 Cloud VM, AMD EPYC 9V45, one pinned logical CPU per binary.
The fixture has 64 candidate rows of 128 signed bytes (a shared **8,192-byte
model**) and 1 or 32 queries. Request files are 8,328 and 12,296 bytes.
Both implementations compute and write the same binary response. There
are no services, accelerators, external data, concurrency, or tokens.

| Scenario | InsiLang initial p50 / p95 | InsiLang #66 p50 / p95 | Rust SSE2 p50 / p95 | #66 queries/s | Rust queries/s |
| --- | ---: | ---: | ---: | ---: | ---: |
| Fresh process, batch 1 | 123.367 / 368.878 μs | 133.742 / 362.078 μs | 417.943 / 706.820 μs | 7,477 | 2,393 |
| Fresh process, batch 32 | 161.194 / 338.282 μs | 159.712 / 326.985 μs | 456.421 / 1,008.251 μs | 200,361 | 70,111 |
| Repeat, batch 1 | 1.519 / 2.788 μs | 1.276 / 3.258 μs | 2.351 / 4.415 μs | 783,558 | 425,347 |
| Repeat, batch 32 | 39.713 / 55.875 μs | 31.262 / 39.243 μs | 24.345 / 32.977 μs | 1,023,614 | 1,314,420 |

Six initial samples were discarded before the measured rounds. The three
builds were interleaved in a fixed pseudo-random order: 120 fresh-process
samples, then 48 repeated samples per batch and build. Fresh-process means
startup + one frame + pipes, **not** dropping the operating-system page
cache. Repeated values are elapsed time divided by 256 complete passes
within one process, including amortized startup and I/O. Their p95 is a
percentile of amortized groups, not per-query tail latency. Throughput
is query count divided by median time, not a concurrent serving result.
Output was compared byte-for-byte after each timed sample.

InsiLang's fixed four-slot insertion and specialized output path reduced
batch-32 repeated p50 by **21.3%** and production ELF from 6,289 to
**3,777 bytes**. It did **not** beat the matched Rust reference in repeated
batch 32. The single static Rust reference ELF was **1,164,072 bytes**;
only it includes the Rust standard library and static C runtime, so this
is a comparison between these self-contained builds, not a universal
size comparison. The 8,192-byte model is identical in both; separately
counted binary plus raw model is 11,969 and 1,172,264 bytes respectively.
Toolchain downloads, input framing and the host operating system are
not part of either package.

Separate 512-pass memory runs sampled `VmHWM` and `smaps_rollup` after
observing the target executable in `/proc/<pid>/exe`. The observer ran on
a different CPU. Across nine executions per cell the medians of the
sampled high-water RSS were **40 / 44 KiB** for both InsiLang variants
and **796 / 856 KiB** for Rust (batch 1 / 32). Median maximum sampled
PSS was **40 / 44 KiB** for InsiLang and **792 / 852 KiB** for Rust.
These are in-flight sampled lower bounds, not exact process peaks and
not a cold-process memory measurement. Memory did not measurably
improve against the initial InsiLang version.

## Second pass: target repeat batch 32

A paired substitution probe kept the same frame and inputs and replaced
the final work in three ways. At 32 queries, the median was 17.052 μs
for dot products with a data-dependent checksum, 25.396 μs for scoring and
top four with a compact probe output, and 27.921 μs for the full response.
Each probe was checked against a separate expected output. These are
different kernels/outputs, not additive stage durations or hardware
performance counters.

The tuned scorer puts the dot result and ID directly into the insertion
call, removing an intermediate function per candidate. The highest
signed score byte is computed from its sign: 256 signed INT8 products fit
in 24 signed bits. The output remains the complete original i32 and the
input limits, guards, SIMD kernel and four scratch slots are unchanged.

| Repeated scenario | #66 p50 / p95 | Tuned p50 / p95 | Same Rust p50 / p95 |
| --- | ---: | ---: | ---: |
| Batch 32, 72 groups | 29.210 / 40.293 μs | 27.276 / 35.321 μs | 22.029 / 30.381 μs |
| Batch 32, 48-group confirmation | 27.587 / 38.097 μs | 26.466 / 31.437 μs | 20.706 / 26.719 μs |
| Batch 1, 48-group confirmation | 1.153 / 1.729 μs | 1.197 / 2.794 μs | 2.123 / 2.830 μs |

The repeat harness used 256 checked complete frames per timed process,
the same 64-by-128 model, one pinned CPU, interleaved order, and six
warmups per cell. Repeated batch-32 p50 improved **4.1–6.6%** and p95
**12.3–17.5%**. Rust still led on this warmed batch. Fresh-process batch
32 medians remained about 141 μs for both InsiLang variants. Batch 1
did not improve reliably across these samples, so this is specifically
a batch-32 optimization.

The CLI ELF declined from **3,777 to 3,724 bytes**; the repeat ELF
from 4,120 to 4,067 bytes. In the separate confirmation memory sample,
median sampled high-water RSS at batch 32 was 44 KiB before and
40 KiB after, with the same model and scratch. It is not a measured
reduction in exact peak RAM. The new binaries again matched the full
independent corpus, malformed-frame checks, and all 10,016 offline
synthetic replay queries.

See [what reranking does not provide](llm-bridge.md) before treating this
kernel as a text model or a generation backend.

## Recreate the comparison

Build the InsiLang entry points and test fixtures using the
[verification steps](README.md#build-and-verify). A Rust comparator may
be built in an isolated directory for benchmarking; it is **not**
part of this repository or a dependency. Use the same `IRK1` input
and `IRO1` output, one thread, the same limits, four sorted fixed
entries, deterministic tie break, and no per-query model copies. A
separate scalar oracle should compute full candidate scores and sort
by descending score, then ascending ID, independently of either
implementation's top-four insertion.

For the SIMD comparator, process complete 16-byte blocks with
SSE2 signed-byte extension and 16-bit pair multiply-add accumulated in
i32, followed by a scalar tail. Expose both CLI modes and guard the
repeated frame/result across benchmark iterations with a compiler
barrier. The measured reference used Rust 1.85.1 and
`-C opt-level=3 -C lto=fat -C codegen-units=1 -C panic=abort -C strip=symbols -C target-feature=+crt-static`.
The binary digest was
`a92379ca1669c484419316391a217394f986f73c110486373a0aa32cbad6501c`
and comparator source digest was
`ecda4ca996a0f8bb1ec3305a3e3205df8b19613d3dafecacbdcd8f7ba4160a63`.

Both tested binaries matched the independent scalar comparator on
1,024 generated input frames and 38 explicit valid shapes, signed
lane extremes, ties and deterministic fixtures. Both rejected 19
malformed inputs without output. Six repetition cases matched.
A separate synthetic shadow replay scored 313 batches of 32 queries
(**10,016 decisions**) using a fixed 32-candidate, 32-lane model and
varying queries. Both implementations matched the scalar comparator
exactly. No users, adaBrain or Synara traffic, credentials, model
artifacts or deployments were involved.

For a future private pilot, pin a model and wire version, replay authorized
representative input through both versions, and compare exact IDs and
scores. Measure process startup and steady serving separately, set a
latency and memory gate ahead of time, keep an existing fallback, and
require a new decision before ever connecting actual traffic.
