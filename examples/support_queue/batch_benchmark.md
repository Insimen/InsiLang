# Fixed-model batch benchmark

Measured on a Linux x86-64 Cloud machine with the same
[`.insi` model file](batch_model.insi) and the same feature record throughout.
Each trial scored 1,024 records. Neither the source, weights, cutoff,
input values, nor output label changed. Five pairs of untraced trials
interleaved the two launch patterns.

| Launch pattern | Processes per trial | Median wall time | Range |
| --- | ---: | ---: | ---: |
| One record per process | 1,024 | 2.446 s (2.389 ms/record) | 1.181–17.065 s |
| 32 records per process | 32 | 0.194 s (0.189 ms/record) | 0.016–0.513 s |

Both include shell invocation, process startup, reading the frame and
setting up the model, repeated dot products, and exit. The batch amortizes
startup and model setup across 32 records. These noisy end-to-end results
do not isolate dot-loop latency or predict a production service.

Target-only `VmHWM` and `smaps_rollup` RSS both reported **28 KiB** for one
single-record run and one 32-record run when their output pipe was held
full after scoring. That is a sampled process high-water mark on this
machine, not the size of the writable scratch mapping or a cap on all
platforms. The samples are separate from the timing trials.

## Reproduce the timing

Run from the repository root in Bash on Linux x86-64, using the
[starter's standard utilities](../../bootstrap/README.md). The two temporary
frames contain the same model file and the same row repeated either once
or 32 times.

```sh
(
    set -eu
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    work=$(mktemp -d ./.insi-batch-bench.XXXXXXXX)
    trap 'rm -f -- "$work/seed" "$work/one.frame" "$work/batch.frame"; rmdir -- "$work"' 0
    seed="$work/seed"
    tr 'a-f' 'A-F' < bootstrap/linux-x86_64.hex | basenc --base16 --decode > "$seed"
    printf '%s  %s\n' '795f574fa4b49f3ef74d505b420d99538700b4d0d355c347d2233adb12d6ffdc' "$seed" | sha256sum --check --status
    chmod 700 "$seed"
    model=examples/support_queue/batch_model.insi
    { cat "$model"; printf '%s\n' '%%' '[18, 3, 0]'; } > "$work/one.frame"
    { cat "$model"; printf '%s\n' '%%'
      for ((i=0; i<32; i++)); do printf '%s\n' '[18, 3, 0]'; done
    } > "$work/batch.frame"
    TIMEFORMAT='%3R seconds'
    for ((trial=1; trial<=5; trial++)); do
        printf 'One record per process: ' >&2
        time for ((i=0; i<1024; i++)); do "$seed" < "$work/one.frame" >/dev/null; done
        printf '32 records per process: ' >&2
        time for ((i=0; i<32; i++)); do "$seed" < "$work/batch.frame" >/dev/null; done
    done
)
```

For target-only memory sampling, use the [output-backpressure method](benchmark.md)
with either frame as the child's stdin and the current seed as its executable.
