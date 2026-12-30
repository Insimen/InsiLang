# Byte operations and HTTP performance

Compare byte operations and HTTP against
cb632ac (historical revision cb632ac).
Each build uses its own verified compiler and standard library. The new seed SHA-256
prefixes are `477e754b26d8` for Linux x64 and `dcb88c724950` for WASI. Read the [raw
samples](samples.tsv) or the [earlier comparison](../general/README.md).

## Linux x86-64

Median wall time per process includes startup, input and output.
The ratio is the old median divided by the new median. Every timed run
produced the same output bytes as the corresponding reference.

| Work per process | cb632ac | Current | Ratio | Executable bytes, old → new | RSS in KiB, old → new |
| --- | ---: | ---: | ---: | ---: | ---: |
| 4,096 parses of a 48-byte GET | 4.639 ms | 1.173 ms | 3.95× | 9,684 → 10,216 | 32 → 32 |
| 4,096 parses of a 218-byte POST, seven headers and a body | 16.001 ms | 5.126 ms | 3.12× | 9,684 → 10,216 | 32–36 → 32–36 |
| 4,096 parses of a 1,853-byte GET | 60.122 ms | 1.757 ms | 34.22× | 9,684 → 10,216 | 32–36 → 32–36 |
| 128 HTTP responses with a 64 KiB body | 44.841 ms | 0.868 ms | 51.66× | 3,777 → 3,741 | 148–152 → 148–152 |
| 128 sums of 64 KiB of unsigned bytes | 18.841 ms | 0.837 ms | 22.51× | 1,993 → 1,948 | 80–84 → 80–84 |
| 256 searches for a final LF in 64 KiB | 1.242 ms | 0.871 ms | 1.43× | 3,560 → 3,266 | 80–84 → 80 |
| 8,192 pairs of query lookups | 4.563 ms | 2.338 ms | 1.95× | 16,637 → 17,195 | 40 → 40–44 |
| INT8 matrix product, 4,194,304 signed products | 0.727 ms | 0.746 ms | 0.97× | 2,442 → 2,418 | 80–84 → 80–84 |

The [parser driver](../general/request.insi) calls the full in-memory
parser every time. Long, mostly printable targets benefit most from
scanning several bytes per instruction. Short requests spend more
time in framing, field handling and process startup. The
[compatibility corpus](../../tests/http-corpus.md) compares success,
rejection, incomplete requests and accepted field data against cb632ac.

The [response driver](response.insi) recreates headers and copies the
body on each pass, reusing the same output buffer. Only the last response
is drained. The [sum driver](reduce.insi) explicitly replaces a
[scalar fold](scalar.insi) with [sum8](packed.insi). The compiler does
not rewrite arbitrary loops into reductions. All other drivers use the
same application code in both versions. The [matrix control](../batch.insi)
already used `dot8` and showed a small slowdown in this sample.

## WebAssembly under WasmEdge 0.14.1

| Work per process | cb632ac | Current | Ratio |
| --- | ---: | ---: | ---: |
| 4,096 parses of a 48-byte GET | 662.093 ms | 127.358 ms | 5.20× |
| 4,096 parses of a 1,853-byte GET | 9,998.848 ms | 883.758 ms | 11.31× |

The WASI request module grew from 6,650 to 7,478 bytes. Both historical builds used 33 pages
of linear memory. Engine overhead is additional. The compiler itself
grew from 20,309 to 27,387 bytes. Helpers are shared and generated on
demand, so unused operations add no helper bodies to compiled applications.

## Scope and method

The shared Linux VM reported an AMD EPYC 9V74. Bash 5.2.37 recorded
microseconds with `EPOCHREALTIME`. On logical CPU 2 each native
binary ran three warmups, then 21 samples per input. On CPU 3 each
WasmEdge command ran one warmup and five samples per input. The first
pair ran the old binary first. Each subsequent pair reversed the order.
Output checks were outside the timed interval. Scheduler load, wall clock
adjustments and process overhead can dominate short runs. No outliers
were removed. These results exclude sockets, TLS and network transport.
They do not predict a universal speedup or performance on other systems.

RSS is the range of three [blocked-output snapshots](../../performance.md#resident-memory)
per native executable and input. The measurements use
`/proc/PID/smaps_rollup` after computation, before draining and comparing
the output. Peak memory was not measured. Both portable native builds
reserve the same 2 MiB virtual workspace. No garbage collector is used.

The [native timing workflow](../../../.github/workflows/http-timing.yml)
also targets Linux ARM64, Windows x64 and macOS ARM64. Its summaries
time five launches per sample to accommodate shell clock resolution.
Read the results for the specific revision and host before comparing.
The [target table](../../targets/README.md) distinguishes cross-builds
and on-device testing.

## Reproduce the measurements

Run these commands in Bash 5 from a trusted checkout on Linux x86-64.
Choose available logical CPUs. The second section uses WasmEdge for WASI.

```sh
set -euo pipefail
export LC_ALL=C
repo=$PWD
bench="$repo/compiler/benchmarks"
work=$(mktemp -d)
mkdir "$work"/{old,before,after}
git archive cb632ac -- compiler/seeds stdlib/native stdlib/web | tar -x -C "$work/old"
build_benchmarks() (
    cd "$1"
    dir="$work/$2"
    for seed in insic-linux-x64 insic.wasm; do
        tr a-f A-F < "compiler/seeds/$seed.hex" | basenc --base16 --decode > "$dir/$seed"
        grep "  $seed$" compiler/seeds/SHA256SUMS | (cd "$dir" && sha256sum -c -)
    done
    ic="$dir/insic-linux-x64"
    chmod 700 "$ic"
    cat stdlib/native/io.insi stdlib/web/views.insi > "$dir/base"
    cat "$dir/base" "$bench/general/scan.insi" | "$ic" > "$dir/scan"
    cat stdlib/web/request.insi >> "$dir/base"
    cat "$dir/base" "$bench/general/request.insi" > "$dir/http.insi"
    "$ic" < "$dir/http.insi" > "$dir/request"
    cat "$dir/base" stdlib/native/{utf8,web}.insi stdlib/web/query.insi "$bench/general/query.insi" | "$ic" > "$dir/query"
    cat stdlib/native/io.insi stdlib/web/response.insi "$bench/bulk/response.insi" | "$ic" > "$dir/response"
    cat stdlib/native/io.insi "$bench/bulk/$3.insi" "$bench/bulk/reduce.insi" | "$ic" > "$dir/reduce"
    cat stdlib/native/io.insi "$bench"/{packed,batch}.insi | "$ic" > "$dir/matrix"
    cp "$dir/request" "$dir/short"
    cp "$dir/request" "$dir/headers"
    chmod 700 "$dir"/{short,headers,request,response,reduce,scan,query,matrix}
)
build_benchmarks "$work/old" before scalar
build_benchmarks "$repo" after packed
cd "$work"
cat "$repo"/{stdlib/native/io,compiler/tests/db-input}.insi | after/insic-linux-x64 > ramp
after/insic-linux-x64 < "$repo/compiler/tests/ai-input.insi" > input
chmod 700 ramp input
./ramp </dev/null > reduce.in
./input </dev/null > matrix.in
head -c 65536 /dev/zero | tr '\000' a > response.in
{ head -c 65535 /dev/zero; printf '\n'; } > scan.in
printf 'GET /sum?a=13&b=29 HTTP/1.1\r\nHost: localhost\r\n\r\n' > short.in
printf 'GET /sum?pad=%01800d&a=13&b=29 HTTP/1.1\r\nHost: localhost\r\n\r\n' 0 > request.in
cp request.in query.in
printf 'POST /api/v1/upload?part=2 HTTP/1.1\r\nHost: api.example.org:443\r\nAccept: application/json\r\nUser-Agent: Example/1.0\r\nX-Request-ID: 0123456789abcdef\r\nContent-Type: text/plain\r\nContent-Length: 5\r\nConnection: close\r\n\r\nhello' > headers.in

measure_pair() {
    local name=$1 app=$2 warm=$3 runs=$4 i version order start stop
    "before/$name" < "$name.in" > expected
    for version in before after; do
        : > "$version/$name.$app.times"
        for ((i=0; i<warm; i++)); do
            "${runner[@]}" "$version/$app" < "$name.in" | cmp - expected
        done
    done
    for ((i=1; i<=runs; i++)); do
        order='before after'
        if ((i % 2 == 0)); then order='after before'; fi
        for version in $order; do
            start=$EPOCHREALTIME
            "${runner[@]}" "$version/$app" < "$name.in" > check
            stop=$EPOCHREALTIME
            echo "$((${stop/./} - ${start/./}))" >> "$version/$name.$app.times"
            cmp check expected
        done
    done
    for version in before after; do
        echo "$version/$name median (us)"
        sort -n "$version/$name.$app.times" | sed -n "$(((runs + 1) / 2))p"
    done
}
taskset -pc 2 "$$"
runner=()
for name in short headers request response reduce scan query matrix; do
    measure_pair "$name" "$name" 3 21
done
```

Continue in the same shell for the WASI runs.

```sh
taskset -pc 3 "$$"
runner=(wasmedge)
for version in before after; do
    wasmedge "$version/insic.wasm" < "$version/http.insi" > "$version/request.wasm"
done
for name in short request; do measure_pair "$name" request.wasm 1 5; done
```
