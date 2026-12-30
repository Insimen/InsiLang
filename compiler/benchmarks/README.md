# INT8 CPU benchmark

The two programs use the same compiler and [driver](batch.insi). Each reads 65,536
bytes as two row-major 128 × 256 signed byte matrices, then multiplies A by the
transpose of B. That is 16,384 dot products and **4,194,304 signed products** per run.
The driver accumulates a weighted checksum without storing the output matrix. Both
print `-215387962112` on the [test input](../tests/ai-input.insi).

## Results

Measured in a Linux x86-64 VM reporting AMD EPYC 9V74. Hyperfine
1.19.0 started a fresh process on each run with 10 warmups and 60
measurements per program, then repeated the test in reverse order.
The figures include startup, input and output. The compiler is
revision 72b545a (historical revision 72b545a).

| Median wall time | [Scalar view arithmetic](scalar.insi) | [SSE2 dot8](packed.insi) | Ratio of medians |
| --- | ---: | ---: | ---: |
| Scalar first | 28.045 ms | 0.713 ms | 39.3× |
| Packed first | 35.048 ms | 0.730 ms | 48.0× |
| Executable size | 2,774 bytes | 2,582 bytes | |

The baseline uses the original checked byte access and integer operations
in an InsiLang fold. The packed version checks the lengths once and
processes 16 bytes per vector pass. The comparison measures both
changes together. It does not compare against an optimized external
library. The host exhibited timing variability, including an outlier
above 100 ms in the second scalar batch. These ratios apply only to
this computation and machine. They cannot predict full model latency,
training throughput or the number of users a server can handle.

Three snapshots of the packed program showed **80 KiB RSS** each.
Scalar snapshots showed 80–84 KiB. The measurement used the same
[blocked-output method](../performance.md#resident-memory) for both
processes and verified the checksum after draining each pipe. This
measures a single point after computation. The virtual region remains
2 MiB and peak memory was not measured.

## Reproduce on Linux x86-64

Run from the root of a trusted checkout using the modular seed. The
compiler and benchmarks require no external numerical runtime. Hyperfine
is only needed for repeated timing. Keep the JSON files to inspect the
median rather than relying on the printed mean.

```sh
set -euo pipefail
work=$(mktemp -d)
tr a-f A-F < compiler/seeds/insic-linux-x64.hex | basenc --base16 --decode > "$work/insic-linux-x64"
grep -F '  insic-linux-x64' compiler/seeds/SHA256SUMS | (cd "$work" && sha256sum --check)
chmod 700 "$work/insic-linux-x64"
"$work/insic-linux-x64" < compiler/tests/ai-input.insi > "$work/ai-input"
cat stdlib/native/io.insi compiler/benchmarks/scalar.insi compiler/benchmarks/batch.insi |
    "$work/insic-linux-x64" > "$work/scalar"
cat stdlib/native/io.insi compiler/benchmarks/packed.insi compiler/benchmarks/batch.insi |
    "$work/insic-linux-x64" > "$work/packed"
cd "$work"
chmod 700 ai-input scalar packed
./ai-input < /dev/null > ai.in
echo '872bf7fc5fd8fb8d3e844010a486f824066a29eb061bab72ba986833346b2c05  ai.in' | sha256sum --check
./scalar < ai.in > scalar.sum
./packed < ai.in > packed.sum
cmp scalar.sum packed.sum
printf '%s\n' '-215387962112' | cmp - packed.sum
hyperfine -N --warmup 10 --runs 60 --input ai.in --export-json first.json ./scalar ./packed
hyperfine -N --warmup 10 --runs 60 --input ai.in --export-json second.json ./packed ./scalar
grep -E '"command"|"median"' first.json second.json
```
