# Linux x86-64 scoring benchmark

Measured on Linux 6.18.64, x86-64, AMD EPYC 7763, using the
[pinned single-record starter](baseline/linux-x86_64.hex).
For the current model-input implementation see the [batch benchmark](batch_benchmark.md). The scorer has one three-element dot product and one threshold
branch. Data and weights are synthetic. This does not measure model
training, large models, or another language.

## Results

| Workload | Median end-to-end time per fresh process | Range across batches |
| --- | ---: | ---: |
| Scalar dot from the priority case | 1.776 ms | 1.723–5.500 ms |
| Same dot, followed by the priority branch | 2.719 ms | 1.549–4.615 ms |

Five interleaved batches of 1,000 invocations per workload. Each batch
used the shell's elapsed wall time divided by 1,000. This includes
process startup, input redirection, the computation, output to
`/dev/null`, and waiting for exit. It is not isolated dot-product time.
The ranges overlap; do not infer branch overhead by subtraction.

The **highest observed target `VmHWM` was 28 KiB** in 24 separate samples
(eight per source case). `/proc/<pid>/smaps_rollup` also reached 28 KiB.
The target was held by a full output pipe after evaluating the case.
These readings exclude the shell, sampler, and filler process. This is
the observed process high-water mark at the output boundary, not the size
of the ELF's scratch mapping or a guarantee on another OS. Timing above
was measured separately with normal, unblocked output.

510 correctness checks passed: the three maintained cases and 252
generated feature vectors, with a fresh scalar score check and a
fresh classifier check for each vector. The reference was exact integer
arithmetic, not statistical accuracy against customer outcomes.

## Repeat on Linux x86-64

From the repository root, in Bash. This needs the standard command-line
utilities documented by the starter, Linux `/proc`, and permission to
inspect the child process. The transient seed and scalar input are
removed on exit.

```sh
(
    set -eu
    work=$(mktemp -d ./.insi-bench.XXXXXXXX)
    trap 'rm -f -- "$work/seed" "$work/scalar.insi"; rmdir -- "$work"' 0
    seed="$work/seed"
    source=examples/support_queue/priority.insi
    cat examples/support_queue/baseline/linux-x86_64.hex |
        tr 'a-f' 'A-F' | basenc --base16 --decode > "$seed"
    printf '%s  %s\n' '0a73dd7876d0c3c913c78f1b602fb9b37f2101deb750a57b36eb5f2e71add6c0' "$seed" | sha256sum --check --status
    chmod 700 "$seed"
    sed -n '1s/^let priority_score = //p' "$source" > "$work/scalar.insi"

    TIMEFORMAT='%3R seconds'
    for ((batch=1; batch<=5; batch++)); do
        for input in "$work/scalar.insi" "$source"; do
            printf '%s: ' "$input" >&2
            time for ((i=0; i<1000; i++)); do "$seed" < "$input" >/dev/null; done
        done
    done

    (
        fifo="$work/rss.fifo"
        mkfifo "$fifo"
        filler= subject= drainer=
        trap 'for child in $filler $subject $drainer; do
                  kill "$child" 2>/dev/null || :
              done
              rm -f -- "$fifo"' 0
        exec 9<>"$fifo"
        yes >&9 &
        filler=$!
        sleep 0.04
        "$seed" < "$source" >&9 &
        subject=$!
        sleep 0.04
        grep -E '^Vm(HWM|RSS):' "/proc/$subject/status"
        grep '^Rss:' "/proc/$subject/smaps_rollup"
        kill "$filler"
        wait "$filler" 2>/dev/null || :
        filler=
        cat "$fifo" 9>&- >/dev/null &
        drainer=$!
        exec 9>&-
        wait "$subject"
        subject=
        wait "$drainer"
        drainer=
    )
)
```
