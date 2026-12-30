# Distributed SGD with factored gradients

For a short training window a dense layer's gradient can be much larger
than the two matrices that produce it. The [factor worker](factors.insi)
sends those matrices at their original FP32 precision. No decomposition,
quantization or extra optimizer is needed. Each worker uses a read-only
checkpoint. The reducer updates one writable copy, marks it incomplete
between ranks and advances the step counter **once** after the last rank.

Choose [Metal](../../compiler/gpu/metal.md) on Apple Silicon or iOS,
[OpenCL](../../compiler/gpu/opencl-training.md) on Windows or Linux x86-64,
or an [ARM64 OpenCL library](../../compiler/gpu/arm.md) on Linux or Android.
These are synchronous data-parallel workers. Each device needs access to
the full checkpoint. Arithmetic runs in GPU tiles. The host moves bytes,
indexes tensors and coordinates the workers. Use a trusted application
transport or a shared directory to send packets. The library does not
schedule a cluster or provide a network service.

## Run two workers

Use the [Metal build](../../compiler/gpu/metal.md#build-the-objects) to
create `decoder-metal` and `factors-metal`. Use absolute paths.
Set `decoder="$work/decoder-metal"` and `worker="$work/factors-metal"`.
For OpenCL, use `decoder` and `factors` from the
[build guide](../../compiler/gpu/opencl-training.md#build-on-linux-x86-64).
Reuse the worker executable on two machines with one device each.
When running both processes on one OpenCL machine, pin different
[device ordinals](../../compiler/gpu/opencl-training.md#assign-devices-to-distributed-ranks)
at link time. On a single Mac both processes share the default device.

Run in Bash in a new private directory. Assign rank zero and rank one
different samples of the same length. The workers can read a common
immutable source. On separate hosts verify each source matches before
starting, then transfer the completed packets to the reducer.

```sh
set -euo pipefail
umask 077
round=$(mktemp -d)
cd "$round"
rank0="$worker"
rank1="$worker"
printf 'i 32 4 64 2 32 256 42\n' | "$decoder" 4>base.ilm
printf 'f 17 0 0 2 20000 8\nabcabcabc' | "$rank0" 3<base.ilm 4>zero.ilf >zero.loss &
left=$!
printf 'f 17 0 1 2 20000 8\nbcabcabca' | "$rank1" 3<base.ilm 4>one.ilf >one.loss &
right=$!
wait "$left"
wait "$right"
wc -c zero.ilf one.ilf
cp base.ilm next.ilm
{ printf 'r\n'; cat zero.ilf; } | "$worker" 3<>next.ilm | grep -Fx partial
{ printf 'r\n'; cat one.ilf; } | "$worker" 3<>next.ilm | grep -Fx complete
printf 'e 1 8\nabcabcabc' | "$decoder" 3<next.ilm
```

Expect 39,032 bytes per worker. Compare the new loss in millionths of
a nat to `zero.loss`. Start the second round with the same RUN, STEP 1
and the completed model. A second option is to deliver both packets in
the same order to each replica. Verify that the resulting models agree
before the next round. Different GPU kernels can round differently.
Publishing one authoritative result avoids divergence.

On [Windows](../../compiler/server/windows.md#train-resume-and-generate)
use a separate directory per process. Put the base in `model.ilm` and
send an `f` request on stdin. Rename the new `output.ilm` to a packet
file before repeating. To reduce, place a writable copy of the base in
the reducer's `model.ilm`. Feed each `r` request followed by its packet
through binary redirection. Preserve the `model.ilm` between ranks.

On Android and iOS use the [buffer interface](../../compiler/server/arm64.md#android-and-ios-applications).
Export with write permission zero, a read-only model prefix, writable
scratch and a separate output buffer of the packet length. For reduction
set write permission one and leave the output model buffer absent.
The checkpoint prefix changes in place. Keep GPU functions and their
driver state valid for the call. Use a fresh workspace for each request.

## Request and packet format

`f RUN STEP RANK WORLD RATE T`, LF and exactly T + 1 tokens produce
one ILF1 packet and print the pre-update loss. The [rank and token
conventions](distributed.md) are shared with checkpoint averaging.
RANK starts at 0. Use WORLD from 2 through 65,536. Every rank must use
the same shape, base step, learning rate, window length and run ID.
Each gradient is computed at the original weights with activation
recomputation enabled.

`r`, LF and the complete binary packet apply one rank in ascending order.
The reducer checks the metadata, length, sum, token IDs and finiteness of
the supplied factors before applying updates. After an intermediate
packet it writes ILG1 and prints `partial`. The final packet changes
the header to ILM1 and prints `complete`. Discard any partial export.
Restore a known good base after a failed write or interrupted reduction.
The checks can catch accidental mix-ups. Authenticate peers and verify
file identity separately. **Packets contain token IDs, activations and
gradients. Protect them like the training data.**

All fields are little-endian 32-bit words. The first 20 words carry
ILF1, version, D, heads, F, L, C, V, zero, base step, RUN, WORLD, RATE,
T, two binary64 validation values occupying four words, RANK and total
packet length in words. The validation values are the sum of squares
and adjacent dot product of the original payload. Then come T input IDs,
the classifier's matrix pair, pairs for each block in reverse block
order and T embedding gradient rows. Within a block the order is
feed-forward output, feed-forward input, attention output, Q, K, V.
Each pair contains row-major X [T,input width] followed by dY
[T,output width]. The final two words store the signed 64-bit sum of
all preceding signed 32-bit words.

For each pair the reducer computes the tiled product
`transpose(dY) × X` with a multiplier of `−RATE / (1,000,000 × T × WORLD)`.
The embedding rows use the same multiplier. This implements mean SGD
for separate, equal-length causal windows. Rounding can differ from
[averaging checkpoints](distributed.md). Overlapping or unequal samples
can bias the result. Choose windows in the data loader.

## Storage and memory

The exact packet length in bytes is

```text
4 × (22 + T × (1 + 2D + V + L × (10D + 2F)))
```

For the [1,108,606,976-parameter test](README.md#billion-parameter-test)
at T = 4 that is 13,045,864 bytes per worker. A dense FP32 checkpoint
is 4,434,432,000 bytes. The 99.7% reduction compares worker output
only. It excludes base distribution, the final checkpoint, validation
and storage for the workers. At T = 128 a packet is 417,464,920 bytes.
When a packet plus the two command bytes would exceed 1 GiB, switch to
[8 MiB checkpoint tiles](distributed.md). Use that protocol also when
its payload is smaller.

The reducer buffers one packet per invocation and reserves the
[two gradient slabs](gpu-training.md#temporary-memory), one scalar and
`T × (D + max(D,F,V))` FP32 lanes for the largest pair. It checks
the updated model for nonfinite values before marking a rank complete.
It never constructs a full gradient tensor for the model.
