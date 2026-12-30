# FP32 Transformer training on Metal and OpenCL

The [trainer](gpu-training.insi) implements the tensor operations of the
[causal decoder](transformer.insi) in InsiLang. Use the same
[requests and ILM1 checkpoints](README.md#request-format) as the CPU
trainer. Use a single host worker per GPU process. The example below
takes three SGD steps and then evaluates the model on the same sample.

| Host | Build | Device selection |
| --- | --- | --- |
| macOS Apple Silicon | [Metal commands](../../compiler/gpu/metal.md) | System default device |
| iOS ARM64 | [Metal objects](../../compiler/gpu/metal.md#link-for-ios) | System default device, caller buffers and signed host app |
| Linux x86-64, Windows x64 | [OpenCL commands](../../compiler/gpu/opencl-training.md) | Driver discovery or one-based GPU ordinal at link time |
| Linux ARM64, Android ARM64 | [OpenCL shared libraries](../../compiler/gpu/arm.md) | Caller-supplied GPU, context, queue and driver table |

On macOS set `decoder="$work/decoder-metal"`. On Linux x86-64 set
`decoder="$work/decoder"` after the **OpenCL** build. Run in Bash with
an absolute path to the executable.

```sh
set -euo pipefail
run=$(mktemp -d)
printf 'i 32 4 64 2 32 256 42\n' | "$decoder" 4>"$run/new.ilm"
printf 'r 1 3 20000 8\nabcabcabc' | "$decoder" 3<>"$run/new.ilm"
printf 'e 1 8\nabcabcabc' | "$decoder" 3<"$run/new.ilm"
```

Use a writable copy for every update and restore the original after an
interrupted write. Windows uses named files and mobile builds use memory
buffers. The Apple backend calls the OS Metal Performance Shaders and
MPSGraph APIs directly. The OpenCL backend generates SPIR-V from
InsiLang. It needs a driver that accepts this binary format. There is
no automatic CPU fallback. BF16 inference uses the CPU decoder.
[Legacy Llama](llama.md) is a separate inference program with optional
GPU projections. The portable WebAssembly profile has no GPU trainer.

## What runs on the GPU

The device computes embedding sums, RMS normalization, Q/K/V and output
projections, masked self-attention, feed-forward layers, residual sums,
softmax and mean cross-entropy. The reverse pass computes the associated
derivatives, including queries, keys, values and both embeddings. For a
dense layer it reads the old weight tile for every required input
gradient before applying SGD. Repeated token IDs accumulate in sequence
order. For a target probability close to zero, the trainer recomputes
two logits on the device and uses their difference plus a reference log
probability. This avoids taking the logarithm of zero after FP32 rounding.

The host initializes weights, schedules work, supplies constants, gathers
token rows, writes masks, transposes and zeroes buffers, checks inputs
and stores the checkpoint. It also selects the winning token during
generation. Each operation uses blocking readback. Weights and
intermediate results reside in host-accessible memory between calls.
Copies, validation and dispatch latency can dominate execution,
particularly with very few tokens.

Use [factored gradients](factors.md) for short distributed windows and
[tiled checkpoint averaging](distributed.md) for longer ones. Both
protocols use synchronous data parallelism and equal window lengths.
The host delivers packets in rank order. Each worker needs the full
base model. The Metal and OpenCL protocols do not offer direct peer
access, automatic launch, tensor parallelism or pipeline parallelism.
For compatible NVIDIA devices on one machine, see the separate
[resident CUDA trainer](../../compiler/gpu/cuda/README.md).

## Temporary memory

Add the following FP32 lanes to the [common workspace](README.md#computation-and-memory).
T is the number of input positions, D the model width, F the feed-forward
width and V the vocabulary size. Define H = D / heads, M = max(D,F,V),
G = 4,194,304, A = min(G,T × D), and P = min(G,T²). A head must fit
T × H ≤ G. Each attention call handles one head and at most floor(G / T)
query rows. A single generation request reserves enough space for its
longest prefix.

| Request | Extra FP32 lanes |
| --- | --- |
| Training or export of gradient factors | 1 + max(20 + T, 7TH + 3P + T, 2A + 2T, 2S) |
| Evaluation or generation | 1 + max(3T + 2, 4TH + P, A + T) |

For ordinary training S = min(G,M × max(T,D)). For a worker exporting
gradient factors S = min(G,M × T), since it only needs input gradients.
The factor reducer uses its own workspace of 1 + 2S + T × (D + M)
lanes with the ordinary S and one incoming packet. It has no activation
tape. Multiply lane counts by four for bytes.

For the dense test at T = 4 the extra training workspace is 33,554,436
bytes. The factor worker needs 262,148 bytes and evaluation needs 32,788
bytes. These are allocation sizes for scratch alone. Allow additional
memory for the 4,434,432,000-byte checkpoint, common workspace, input,
runtime, OS cache and driver resources. Each explicit device buffer in
the tile plan is at most 16 MiB. Three simultaneous buffers can require
48 MiB. Framework workspaces, cached graphs and device allocations are
additional. Neither figure is a bound on total RAM or GPU memory.

## Verification

The dense run (historical CI run 52005739983)
used the [1,108,606,976-parameter model](README.md#billion-parameter-test).
The macOS job (historical CI run 52005739983)
checked 15 analytical gradients on a small model, compared ordinary and
recomputed updates, and ran a dense Metal training step and CPU reload.

Rank 0 (historical CI run 52005739983)
used `Insi!` and rank 1 (historical CI run 52005739983)
used `Lang!`. Both macOS jobs required successful Metal computations.
Each exported a 13,045,864-byte packet for four positions at learning
rate 0.00001. The Metal reducer (historical CI run 52005739983)
combined both packets. CPU evaluation confirmed lower loss on both
windows, between 5.459 and 5.462 nats per token on the first and
between 6.406 and 6.409 on the second. A separate small test checked
every merged parameter against the mean of independently updated weights.

To repeat the checks, run **Native compiler checks** with the large
model option. The [workflow](../../.github/workflows/native.yml) also
replays packets on independent runners, checks the resulting checkpoint
hashes and resumes training for another round. The jobs exchange
artifacts. Hosted runners do not establish physical GPU identity or
interconnect speed. These short synthetic windows test correctness.
They do not establish sustained training throughput, model quality or
convergence on a large corpus.

[OpenCL verification](../../compiler/gpu/opencl-training.md#verification)
used a CPU implementation of the API for numerical tests. CI checks
the native builds, ARM64 host interfaces and iPhoneOS SDK linkage.
Physical OpenCL GPUs and mobile devices remain unverified.
