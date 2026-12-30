# HTTP service analytics

Analyze binary service events in memory, stream a seekable file in bounded blocks, or
query one batch over HTTP. Results use integer arithmetic and exact nearest-rank
percentiles. The [compute library](../../stdlib/compute/README.md) explains scheduling
and memory limits.

## Wire format

The query header and each record occupy eight bytes. Use unsigned
little-endian 16-bit fields except for the first two query bytes.

| Offset | Query header | Event record |
| ---: | --- | --- |
| 0 | Worker budget, one byte | Route index starting at zero |
| 1 | Group count, one byte | High byte of route index |
| 2 | Minimum included HTTP status | HTTP status |
| 4 | Maximum included HTTP status | Duration in milliseconds |
| 6 | Slow threshold in milliseconds | Response size in bytes |

Use 1–64 groups, valid route indices and HTTP statuses 100–599.
Duration and size must fit 0–65,535. Reject or separately encode
larger measurements at ingestion. The binary input has no trailing
newline. Output is JSON with original and selected row counts and
the nonempty groups in ascending route order. The status array counts
1xx through 5xx, and meanUs is rounded to the nearest microsecond
with half units rounded up.

## Linux x64 server

Follow the [server build](../../compiler/server/README.md#build-from-the-linux-seed)
first. Keep the shell, `$server` and `$work`. From the repository root
use Bash to build the two commands and a deterministic test log.

```sh
set -euo pipefail
cat stdlib/native/io.insi stdlib/compute/{linux,ranges,events}.insi > "$work/compute.insi"
cat "$work/compute.insi" stdlib/compute/buffer.insi \
    examples/compute/{request,report,metrics}.insi | "$server" > "$work/metrics"
cat "$work/compute.insi" stdlib/compute/file.insi \
    examples/compute/{report,file}.insi | "$server" > "$work/file-metrics"
cat stdlib/native/binary.insi compiler/server/tests/compute-fixture.insi |
    "$server" > "$work/fixture"
chmod 700 "$work/metrics" "$work/file-metrics" "$work/fixture"
"$work/fixture" < /dev/null > "$work/batch"
printf '\004\002\144\000\127\002\000\300' > "$work/query"
cat "$work/query" "$work/batch" | "$work/metrics" > "$work/report"
"$work/file-metrics" < "$work/query" 3<"$work/batch" | tee "$work/file-report"
cmp "$work/report" "$work/file-report"
```

The example selects all statuses for two routes and counts durations
at least 49,152 ms as slow. The log contains every possible 16-bit
latency once per route in permuted order. Both routes have a median
of 32,767 ms, p95 of 62,259 ms and p99 of 64,880 ms.

The Linux x64 server worker budget is 1–16. The examples choose at
least 8,192 rows per parallel worker to limit process startup costs.
The buffered command accepts up to 1 GiB in total on stdin. For large
files, supply only the query on stdin and keep a **stable, seekable**
row file open on FD 3 until both passes finish. The file command reads
96 KiB per block. Changes that preserve file length can go undetected.
Use a snapshot or a closed log segment. Limit concurrency outside the
command when multiple service requests arrive at once.

To produce single-worker file commands for the other [server targets](../../compiler/server/README.md),
replace `linux.insi` with `portable.insi` in the first source list
and use the target's server compiler. Supply the event file as
`model.ilm` in a dedicated working directory on Windows. On ARM64,
the host supplies its usual file 3 mapping or buffer. ARM64 mappings
may touch more pages than the explicit read buffer. No model is needed.

## Portable command and HTTP endpoint

Set `ic` to a [verified portable compiler](../../compiler/seeds/README.md)
for Linux x64 or Linux ARM64. Other [target compilers](../../compiler/targets/README.md)
use the same source units. The ordinary portable command and handler
take a budget of one. A request fits within 65,536 bytes including
all headers.

```sh
set -euo pipefail
work=$(mktemp -d)
cat stdlib/native/io.insi stdlib/compute/{portable,ranges,events,buffer}.insi > "$work/base.insi"
cat "$work/base.insi" examples/compute/{request,report,metrics}.insi |
    "$ic" > "$work/serial"
cat "$work/base.insi" examples/compute/{request,report}.insi \
    stdlib/web/{views,request,response}.insi examples/compute/http.insi \
    stdlib/web/app.insi | "$ic" > "$work/http"
cat "$work/base.insi" stdlib/native/binary.insi stdlib/compute/shards.insi \
    examples/compute/{report,shards}.insi | "$ic" > "$work/shards"
chmod 700 "$work/serial" "$work/http" "$work/shards"
printf '\001\002\144\000\127\002\012\000' > "$work/header"
printf '\000\000\310\000\013\000\177\177\001\000\365\001\023\000\001\000\000\000\224\001\000\000\000\000' > "$work/sample"
cat "$work/header" "$work/sample" | "$work/serial" > "$work/small"
printf 'POST /metrics HTTP/1.1\r\nHost: localhost\r\nContent-Length: 32\r\n\r\n' > "$work/prefix"
cat "$work/prefix" "$work/header" "$work/sample" | "$work/http"
```

The [HTTP route](http.insi) accepts POST /metrics and returns 400 for
invalid batches. The [listener guide](../web/README.md#serve-on-loopback)
shows how to add the local Linux adapter. Request-level parallelism
can run separate handlers independently.

## Parallel jobs on portable targets

The [shard command](shards.insi) communicates through bytes. The caller
starts independent jobs in parallel with separate processes, workspaces
or WASI instances. No driver, external compute library or shared file
is required. The caller supplies scheduling and trusted transport.
A portable job accepts 2–7 workers, 1–4 groups and at most 8,183
rows per worker, including workers with zero rows.

Continue in the previous Bash session. The two workers process the
first event and the remaining two respectively. Shell redirection
only supplies inputs, schedules the commands and compares outputs.
Both map and reduction logic are InsiLang.

```sh
(
    cd "$work"
    printf '\002\002\144\000\127\002\012\000' > query
    head -c 8 sample > rows0
    tail -c 16 sample > rows1
    printf '\000' > id0
    printf '\001' > id1
    { printf a; cat query id0 rows0; } | ./shards > a0 & left=$!
    { printf a; cat query id1 rows1; } | ./shards > a1 & right=$!
    wait "$left"
    wait "$right"
    { printf b; cat a0 a1; } | ./shards > broadcast
    { printf c; cat broadcast id0 rows0; } | ./shards > c0 & left=$!
    { printf c; cat broadcast id1 rows1; } | ./shards > c1 & right=$!
    wait "$left"
    wait "$right"
    { printf d; cat a0 a1 c0 c1; } | ./shards | cmp - small
)
```

A request starts with a lowercase ASCII stage byte. Stage a takes the
query header, one byte of rank and that worker's rows. Stage b takes
all stage-a packets in rank order and returns the selected high bytes.
Stage c takes that broadcast, the rank byte and the same worker rows.
Stage d consumes the original stage-a packets followed by all stage-c
packets, each set in rank order, and returns the final JSON. The
reducer checks lengths, phase, query agreement, rank ordering and
selected histogram counts. A rolling checksum detects common replay
mistakes. It cannot authenticate a sender or make a shared input safe
against deliberate manipulation. Keep each reduction within one
trusted job and discard all packets on error.

## Local measurements and limits

On Linux x86-64 with an AMD EPYC 9V74 and a four-CPU quota, a 64 MiB
file of 64 repeated fixture batches contained 8,388,608 events. Three
warm-file runs took 0.71, 0.70 and 0.65 seconds with one worker and
0.29, 0.29 and 0.30 seconds with four. The median elapsed-time ratio
was 2.41. The four-worker run used more aggregate CPU time. Timings
include process setup, both reads and JSON output. A separate four-worker
run over 1,025 batches (1,074,790,400 bytes, 134,348,800 events) took
4.24 seconds. GNU time reported 128 KiB maximum resident memory for
one process. This excludes a summed team working set and the file cache.

The native x64 file analyzer occupies 17,177 bytes on disk, the buffered
parallel analyzer 16,420 bytes, the portable single-worker analyzer
13,747 bytes, the HTTP handler 24,617 bytes and the portable shard
command 24,508 bytes. The [compute workflow](../../.github/workflows/compute.yml)
compares the file and memory paths at one, two, three, four, seven
and sixteen workers. It includes malformed records, filters, unequal
partitions, replay checks and the maximum seven-worker request.
These measurements characterize the synthetic workload on one host.
