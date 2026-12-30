# Latency report v1

Pipe a normalized HTTP request log into this command for per-route request counts,
server errors, mean latency, and exact percentiles. Use it offline or in a scheduled
batch after normalizing the log. It makes no network calls, starts no background
process, and stores no input on disk.

## Build and run

From a trusted checkout on x86-64 GNU/Linux, run one command:

```sh
compiler/modules/build --package tools/latency-report/insi.package --locked tools/latency-report/insi.lock -o latency-report
```

```sh
./latency-report < tools/latency-report/sample.tsv
```

For WASI Preview 1 use `wasi.package` and `wasi.lock` at the same paths
and change the output to `latency.wasm`. Run it in a compatible WASI runtime.
The wrapper is not needed to execute the generated native binary. Neither
build downloads dependencies. Outputs are new files; an existing artifact is
never overwritten. The lock checks the precise source and build-tool inputs.

## Input and output contract

Input is ASCII tab-separated text. The first line is exactly
`latency-v1`, with no column header. Each following line must contain
exactly three fields: route label, HTTP status, and integer milliseconds.
There are no blank records or quoted fields. Use LF or CRLF, optionally
without a final newline. A header-only input has zero samples and is valid.

- Route labels are case-sensitive, start with `/`, and contain 1–48 ASCII
  bytes. Allowed characters are letters, digits and `/_.:-`. Normalize
  dynamic URLs upstream to omit query strings and avoid grouping by
  customer IDs. For example, supply `/orders/:id`, not individual order URLs.
- HTTP status has exactly three decimal digits and ranges from 200 to 599.
  Only 500–599 count as server errors. Client errors remain part of the
  denominator and latency distribution.
- Latency is 1–5 decimal digits, 0–60,000 ms. All accepted records, including
  errors, contribute to latency statistics.
- One invocation accepts at most 32,768 input bytes, 2,048 records and 32
  distinct routes. Larger input is rejected, not silently truncated.

Output has LF endings, begins with `latency-report-v1`, and includes the
fixed column header in [expected.tsv](expected.tsv). Each route appears once,
in first-seen order. `5xx_bp` is floor(10,000 × 5xx / requests),
`mean_ms` uses integer floor, and percentiles use the nearest-rank
definition: sort the N samples and take element ceil(N × percentile / 100),
with positions starting at 1. `max_ms` is exact. Do not average or sum
percentiles from multiple invocations to obtain a combined percentile.

A successful process exits 0, including a report containing server errors.
Malformed app input exits 2, writes no stdout and emits
`LATENCY-E<code> line <number>` to stderr (one-based, except whole-input
checks use 0). The generated runtime rejects input above its 64 KiB transport
limit before the app runs, so these inputs can fail without an app diagnostic.
Upstream I/O failures are also outside the app diagnostic contract.

| Code | Meaning |
| --- | --- |
| 1 | Missing or unsupported input header |
| 2 | Payload exceeds the app byte limit |
| 10 | Record does not have exactly three fields |
| 11 | Invalid route label |
| 12 | Invalid status |
| 13 | Invalid latency |
| 20 | Too many requests |
| 21 | Too many distinct routes |

Treat the two v1 headers, output columns, math, ordering, and error format as
the compatibility contract. Incompatible input or output changes require new
versions and migration documentation; do not rewrite v1 expected output in
place to bless a change.

## Bounded implementation and admission

The [modules](insi.package) separate formatting, input validation, statistics,
and I/O. One scratch word per accepted sample packs latency and a prior link;
the route label is a view into input. The app reuses one 256-counter histogram
and narrows exact percentile buckets from high to low bytes, reusing the low
histogram when neighboring percentiles share a bucket. No duplicate sample
lists, sorting workspace, garbage collector, or floating-point math are
needed. The highest explicitly used scratch slot is 2,560; this is not a
measurement of total memory. Input/output buffers and runtime memory are
separate.

Run `bash tools/latency-report/test.sh` on x86-64 GNU/Linux with Node.js 22 or
newer. It checks bytes across native and WASI, lock reproducibility after moving
the package, bad schema/errors, exact reach of every size bound, tamper
rejection and a 12 KiB per-artifact budget. With the pinned project and
compiler, candidate sizes were 8,402 B native and 6,759 B WASI. No macOS,
Windows, browser, or production service runtime is claimed; WASI here means
execution in a WASI Preview 1 host, not browser deployment.
