# Resident tensor kernel

The [InsiLang generator](kernel.insi) emits a NUL-terminated PTX 7.0
module for the NVIDIA driver. It uses 64-bit global addresses for
operands, including peer mappings. The [driver](driver.insi) loads
the module once per context with `cuModuleLoadData` and looks up
`resident`. No external source compiler is needed to build the module.

## Build and inspect

At the repository root, set `ic` to a [verified native compiler](../../seeds/README.md)
for Linux x86-64. Use a new private directory on an executable filesystem.

```sh
set -euo pipefail
work=$(mktemp -d)
cat stdlib/native/{io,binary}.insi compiler/gpu/cuda/{kernel,emit-kernel}.insi |
    "$ic" > "$work/emit"
chmod 700 "$work/emit"
"$work/emit" </dev/null > "$work/resident.ptx"
wc -c "$work/resident.ptx"
```

For optional offline validation with a compatible NVIDIA toolkit, assemble
the output for the intended processor. For example, this checks SM 80.

```sh
ptxas -v --warn-on-spills --gpu-name sm_80 "$work/resident.ptx" -o "$work/resident.cubin"
```

The native portable and server compilers produced identical 8,998-byte
modules including the terminator. NVIDIA ptxas 12.9.86 assembled the
output for SM 70, 75, 80, 86, 89, 90, 100 and 120. All eight builds
reported 2,176 bytes of shared memory per block, no stack frame and
zero register spills. Those results verify assembly. The JIT driver
may allocate resources differently. Device execution and peer access
must be verified separately on working hardware.

## Kernel interface

The eight parameters are unsigned 64-bit words in order `C, A, B, M, K,
N, op, aux`. The first three are device byte addresses. Tensor elements
are row-major FP32. Scalars use their FP32 bit pattern in the low word
of `aux`. A label or row origin uses an integer. C has shape [M,N]
except for the transpose, loss and strided write cases. M, K and N
must be positive. For ordinary vector operations K = N.

| Op | Inputs and output |
| ---: | --- |
| 0 | A[M,K] times transposed B[N,K] |
| 1, 2, 6 | A and B of equal shape, added, multiplied or subtracted elementwise |
| 3, 9 | Multiply A by the scalar or add the scalar |
| 4, 5 | ReLU of A or the incoming derivative B where A is positive, zero elsewhere |
| 7, 8 | Natural logarithm or reciprocal square root of A |
| 10 | Row softmax of A[M,K] |
| 11 | Row sum of A[M,K], N = 1 |
| 12, 13 | Multiply each row of A by B[row] or subtract B[row] |
| 14 | A[M,K] times B[K,N] |
| 15, 16 | Copy A to C or fill C with the scalar |
| 17 | Transpose A[M,N] into C[N,M] |
| 18 | Keep pre-scaled A[i,j] for j ≤ i + aux. Set later scores to the most negative finite FP32 value |
| 19 | Add scalar times transpose(A[K,M]) times B[K,N] to C |
| 20 | Add scalar times A to C |
| 21 | Replace a single row of logits A with softmax(A) minus the target indicator and write negative log likelihood to C[0]. M = 1 and aux is the target index in [0,N) |
| 22, 23 | Copy M rows of N values from stride K into compact storage or from compact storage into stride K, with K ≥ N |
| 24 | Scan M × N weights for NaN and infinity. A failing lane atomically sets bit 0 of a separate, initially zero C[0]. |

Matrix products, transpose, sum, loss and strided copies require separate
input and result ranges. The loss operation also overwrites A. Exact
in-place softmax is supported, as are exact in-place elementwise
updates with independent broadcast factors. Partial overlaps are unsafe.
Use only trusted dimensions and addresses from the resident scheduler.

## Launch and data flow

Every block has 256 threads. Launches use a one-dimensional grid.

- Ops 0, 14 and 19 use ceil(M/16) × ceil(N/16) blocks. Each block covers
  one output tile and loads two 16 × 16 tiles into padded shared storage.
  Lanes outside the input supply zeros and still take part in barriers.
  The compiler unrolls all 16 fused multiply-add instructions. Op 19
  updates weights directly, avoiding a full gradient matrix.
- Ops 10, 11 and 21 use M blocks. Each lane processes every 256th
  column. Compensated sums within lanes and butterfly reductions within
  warps share just eight partials per row. The loss uses the maximum
  logit minus the target plus the logarithm of the shifted exponential
  sum. This remains usable when the target probability rounds to zero.
- Other operations use ceil(M × N / 256) blocks. Every lane owns one
  element. A peer transfer uses op 15 to copy the peer's mapped
  activation and derivative into local scratch on the receiving GPU.
  The local matrix update can then reuse both tiles. Op 20 can read
  embedding gradients directly from the other device.
- Op 24 checks each replica before checkpoint download. A single status
  word follows each loss history in the same transfer.

The [training scheduler](../../../stdlib/llm/resident.insi) brackets
peer use with driver events. Producers must retain source storage until
all consumers have finished reading. No kernel can grant peer access or
verify the physical interconnect itself. The [test-only CPU reference](../../server/tests/peer-ops.insi)
uses higher-precision accumulation, so small numerical differences are
expected.
