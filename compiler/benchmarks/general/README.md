# Checked search and HTTP performance

This comparison stops at `cb632ac`. For later search and HTTP changes, see the [byte
operations benchmark](../bulk/README.md).

These are elapsed times for complete Linux x86-64 processes. Each
driver uses the same public functions with both revisions. We compiled
the baseline with 560d775 (historical revision 560d775)
and its libraries. We compiled the other column with the modular Linux
seed whose SHA-256 begins with `ad1c7baf403e` and its matching libraries.
Inputs, drivers and checked output bytes were identical.

| Work per process | Before, median | After, median | Ratio | Executable bytes, before → after | RSS, before → after |
| --- | ---: | ---: | ---: | ---: | ---: |
| [256 searches](scan.insi) for the last byte of a 64 KiB input | 119.190 ms | 1.456 ms | 81.9× | 4,190 → 3,560 | 84–88 → 80 KiB |
| [8,192 pairs of field lookups](query.insi) after one HTTP parse | 194.536 ms | 4.714 ms | 41.3× | 18,251 → 16,637 | 40–44 → 40 KiB |
| [4,096 full HTTP parses](request.insi), 1,853 bytes each | 106.400 ms | 55.890 ms | 1.90× | 10,600 → 9,684 | 32–36 → 32 KiB |
| [4,096 full HTTP parses](request.insi), 48 bytes each | 7.651 ms | 4.478 ms | 1.71× | 10,600 → 9,684 | 32 → 32 KiB |

The first workload searches a long range with the only match at the
end. The second repeatedly retrieves two numeric fields after a long
padding parameter. Both favor fast delimiter search. A full parse still
validates the request line, header names and values. Network connections,
TLS, disk access and model training are outside this test. The timing
ratios cannot predict speedups for arbitrary code or other platforms.

The old scanner split ranges recursively and checked individual bytes.
The new `find8` checks bounds once, uses SSE2 on x64 and Advanced SIMD
on ARM64 for complete 16-byte blocks, and handles the tail one byte at
a time. WASI uses a bounded byte loop. Compilers emit one scanner per
program only when needed. On x64, the compiler can also replace adjacent
loads and pushes with one instruction for small constants and frame
slots. HTTP code uses short-circuit tests and a single scalar fold.

## Measurements

The Linux VM reported an AMD EPYC 9V74. Bash 5.2.37 ran on one logical
CPU. Each binary had three warmups and 21 measured runs, alternating the
order within each pair. [Raw samples](samples.tsv) are in microseconds
from Bash `EPOCHREALTIME`. They include redirection, process startup,
input and output. Checking the output happens after the timed command.
Use the middle sorted value for each median. Shared VM load and wall
clock adjustments can affect timings.

RSS is the range of three separate snapshots using the
[blocked-output method](../../performance.md#resident-memory).
A full pipe held the process in `anon_pipe_write` while reading
`/proc/PID/smaps_rollup`. The drained result was compared with the
expected bytes. This samples resident memory after computation. Peak
memory and the OS page cache are unmeasured. The portable ELF reserves
the same 2 MiB virtual workspace in both versions.

## Repeat the comparison

Use a trusted checkout with the baseline in its Git history. Run this
Bash block from the repository root on Linux x86-64. All three drivers
are ordinary InsiLang programs. Pick an available CPU for `taskset`.

```sh
set -euo pipefail
export LC_ALL=C
repo=$PWD
work=$(mktemp -d)
mkdir "$work"/{old,new,before,after}
git archive 560d775 -- compiler/seeds stdlib/native stdlib/web | tar -x -C "$work/old"
git archive cb632ac -- compiler/seeds stdlib/native stdlib/web | tar -x -C "$work/new"
build_drivers() (
    cd "$1"
    dir="$work/$2"
    tr a-f A-F < compiler/seeds/insic-linux-x64.hex | basenc --base16 --decode > "$dir/insic-linux-x64"
    grep '  insic-linux-x64$' compiler/seeds/SHA256SUMS | (cd "$dir" && sha256sum --check)
    chmod 700 "$dir/insic-linux-x64"
    cat stdlib/native/io.insi stdlib/web/views.insi > "$dir/base"
    for name in scan request query; do
        case "$name" in
            request) cat stdlib/web/request.insi >> "$dir/base" ;;
            query) cat stdlib/native/{utf8,web}.insi stdlib/web/query.insi >> "$dir/base" ;;
        esac
        cat "$dir/base" "$repo/compiler/benchmarks/general/$name.insi" | "$dir/insic-linux-x64" > "$dir/$name"
        chmod 700 "$dir/$name"
    done
    cp "$dir/request" "$dir/short"
)
build_drivers "$work/old" before
build_drivers "$work/new" after
cd "$work"
{ head -c 65535 /dev/zero; printf '\n'; } > scan.in
printf 'GET /sum?pad=%01800d&a=13&b=29 HTTP/1.1\r\nHost: localhost\r\n\r\n' 0 > query.in
cp query.in request.in
printf 'GET /sum?a=13&b=29 HTTP/1.1\r\nHost: localhost\r\n\r\n' > short.in
printf '16776960\n' > scan.out
printf '344064\n' > query.out
printf '819200\n' > request.out
cp request.out short.out
taskset -pc 2 "$$"
for name in scan query request short; do
    for v in before after; do
        for i in {1..3}; do "$v/$name" < "$name.in" | cmp - "$name.out"; done
        : > "$v/$name.times"
    done
    for i in {1..21}; do
        order='before after'
        if (( i % 2 == 0 )); then order='after before'; fi
        for v in $order; do
            start=$EPOCHREALTIME
            "$v/$name" < "$name.in" > check
            stop=$EPOCHREALTIME
            echo "$((${stop/./} - ${start/./}))" >> "$v/$name.times"
            cmp check "$name.out"
        done
    done
    for v in before after; do
        echo "$v/$name median (us)"
        sort -n "$v/$name.times" | sed -n '11p'
    done
done
```
