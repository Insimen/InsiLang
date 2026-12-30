# HTML page rendering performance

These measurements use the original unstyled shell and the exact revisions
listed below. They do not include the later responsive stylesheet.

The page writers keep the same size, NUL, UTF-8 and local-link checks.
Text with no HTML delimiters takes the bounded copy path after validation. Text containing
HTML delimiters uses the existing byte escaper; non-ASCII still passes
strict UTF-8 validation before writing. The fast path avoids rescanning
validated UTF-8 and does not alter routing or response framing.

## Measurements

Linux x86-64 Cloud test machine, AMD EPYC 7763, kernel 6.18.64.
The baseline is the original page component commit (historical revision 6cff669).
Both builds use Linux seed SHA-256
`477e754b26d8285e187e68506ba6f819299c7a5a3ee620e8e2c3a59afcb63cc6`
without dead-code trimming. Times are wall-clock milliseconds,
median (min–max). These are workloads, not language-wide results.

| Workload | Original InsiLang | Updated InsiLang | Rust reference |
| --- | ---: | ---: | ---: |
| 4,096 renders, 517 bytes plain ASCII | 75.026 (68.537–98.526) | 5.275 (4.905–7.789) | 4.111 (3.686–14.160) |
| 4,096 renders, 456 bytes punctuation and UTF-8 | 71.709 (66.753–78.879) | 52.534 (47.176–59.271) | 5.989 (5.240–21.260) |
| 1,800 sequential loopback requests | 241.245 (219.850–251.032) | 238.484 (229.832–275.521) | Not compared |

The first two rows time one process per sample, including startup and
a single read/write, after one warm-up per implementation. A fixed
shuffle changes which binary runs first in each of 15 rounds. Each
[render fixture](render-batch.insi) writes each document to the same
output region and returns the final document. The external Rust reference
uses a preallocated reusable output, strict UTF-8 and link checks, a
text escape loop copying unmarked ranges, and compiler barriers on the
render input and output. It used Rust 1.101.0 with `-Copt-level=3
-Clto=fat -Ccodegen-units=1 -Cpanic=abort -Cstrip=symbols`.
Exit status and output bytes matched for the two test payloads and nine
additional input fixtures. Rust had the lower median in both render workloads;
the ranges overlap for the plain fixture.

For loopback the client and server use separate fixed CPUs, one
connection per request, 120 warm-up requests and nine paired rounds.
Each measured round repeats this six-request mix 300 times:
GET root, GET both guides, GET an unknown guide, HEAD storage, and
OPTIONS root. The client verifies every raw response against baseline
bytes. The medians correspond to about 7,461 and 7,548 requests per
second. The ranges overlap; this does **not** demonstrate a server
throughput improvement. No TLS, persistent connections, internet,
concurrency, storage or production load was tested.

| Native executable bytes | Original | Updated |
| --- | ---: | ---: |
| InsiLang handler (pipe) | 27,697 | 28,079 |
| InsiLang handler with loopback listener | 28,659 | 29,035 |
| InsiLang isolated render fixture | 7,903 | 8,484 |

The equivalent Rust render executable is 302,704 bytes and dynamically
links standard system libraries. This is a file-size comparison, not
a comparison of deployment packages, a server built in Rust, or RAM.
Linux `/proc/<pid>/smaps_rollup` sampled listener RSS after the round:
48 KiB median (44–52) before, and 52 KiB (48–56) after. The resident page
count did not improve. The pipe harness's inherited process high-water
accounting was not suitable for a cross-language RAM comparison.
There is no storage or RAM reduction over the original InsiLang build.

## Reproduce the render workload

Use Bash and the same verified `$ic` and scratch directory `$work` from
[Build and run](README.md#build-and-run). From the repository root:

```sh
base=6cff669a02cfad778f140e07f999f67a47297b1a
fast=97b40b29248c7db09179e50d9c5937a3a5ff9f7c
git show "$base:stdlib/web/pages.insi" > "$work/pages-before.insi"
git show "$fast:stdlib/web/pages.insi" > "$work/pages-fast.insi"
for variant in before after; do
    if test "$variant" = before; then
        pages="$work/pages-before.insi"
    else
        pages="$work/pages-fast.insi"
    fi
    cat stdlib/native/{io,utf8,web}.insi "$pages" examples/web/pages/render-batch.insi \
        | "$ic" > "$work/$variant"
    chmod 700 "$work/$variant"
done
printf 'Keep durable data separate from request state. %.0s' {1..11} > "$work/plain"
printf 'Design with "care" & keep <tokens> around Café and 雨. %.0s' {1..8} > "$work/mixed"
for data in plain mixed; do
    "$work/before" < "$work/$data" > "$work/old-output"
    "$work/after" < "$work/$data" > "$work/new-output"
    cmp "$work/old-output" "$work/new-output"
    sha256sum "$work/new-output"
    for round in {1..15}; do
        if (( round % 2 )); then variants=(before after)
        else variants=(after before)
        fi
        for variant in "${variants[@]}"; do
            printf '%s %s %s: ' "$data" "$round" "$variant"
            TIMEFORMAT='%3R seconds'
            time "$work/$variant" < "$work/$data" > /dev/null
        done
    done
done
```

Expected output hashes:

- Plain: `9277b8a1586f84190a5e301faa29e978cb971a7221cf5bbc98ea1b330c0d7e04`
- Mixed: `879386dfdf97653e1590b01969ed40f61341cc4e527c6f9da85a8326ebacf94a`

For the listener measurement, build the handler twice with the same
`pages` selection above and link each variant as in the handbook README.
Use an unused loopback port, warm each process, alternate the process
order across rounds, and compare responses before timing. Record the
timed request mix, full sample range, and RSS separately.
