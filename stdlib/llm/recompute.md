# Training with activation recomputation

Use `r P steps rate T` in place of `t P steps rate T` when saved layer
activations consume too much RAM. Both commands follow the [same
request format](README.md#request-format), require a writable FP32
checkpoint and train every parameter using SGD. They use the same
step counter, rate units, token encoding and window selection. You can
switch between modes when resuming a checkpoint.

The [forward pass](transformer.insi) retains each layer's input and one
shared set of intermediate activations. The [backward pass](backward.insi)
uses the last layer's activations immediately. It rebuilds the others
one layer at a time, just before applying that layer's updates. Replay
skips the last feed-forward projection because its output is already
available in the residual stream. No extra checkpoint files are needed.

The lower memory cost comes with more projection and attention work.
For a single layer the two modes use the same space and there is no
replay. Use the same worker count limits as the original training path.
The [GPU trainer](gpu-training.md) runs both replay and gradient math
on the device. The hybrid build only sends forward projections to the
GPU. Hardware and floating-point reduction order can affect results.

## Temporary memory

For T training positions, model width D, feed-forward width F,
L layers and vocabulary size V, let B = T × D and H = T × F.
Add the [tensor scratch space](gpu-training.md#temporary-memory) on GPU builds.

| Mode | Additional FP32 lanes |
| --- | ---: |
| Full activations, `t` | L × (8B + H) + 8B + H + T × V + T |
| Recompute, `r` | (L + 15) × B + 2H + T × V + T |
| Savings | (L − 1) × (7B + H) |

Multiply by four for bytes. These formulas exclude weights, input data,
stack, process overhead and any device allocations. The checkpoint has
the same size in both modes. Large vocabularies still require a full
T × V buffer. If you call the library directly, set scratch slot 26
to 1 before opening the writable checkpoint with `lm_open`. Keep this
setting throughout the step. A zero in slot 26 selects full activations.

## Reproduce the comparison

Follow the [CPU decoder build](README.md#train-a-small-model). Run in
Bash on Linux x86-64 with GNU time installed. The example uses a fresh
directory and two independent copies of one initial checkpoint.

```sh
set -euo pipefail
sample=$(mktemp -d)
printf 'i 96 3 384 24 256 256 42\n' | "$decoder" 4> "$sample/initial.ilm"
for mode in t r
do
    cp "$sample/initial.ilm" "$sample/$mode.ilm"
    {
        printf '%s 1 1 1000 256\n' "$mode"
        printf 'InsiLang%.0s' {1..32}
        printf '!'
    } | /usr/bin/time -f "$mode %e seconds %M KiB" "$decoder" \
        3<> "$sample/$mode.ilm" > "$sample/$mode.loss"
done
cmp "$sample/t.loss" "$sample/r.loss"
cmp "$sample/t.ilm" "$sample/r.ilm"
```

One run on a Linux x86-64 VM reporting an AMD EPYC 9V74 gave the
following results. Both commands used a single CPU worker. The loss
was 5.872528 nats per token and the updated 10,915,840-byte files
matched byte for byte.

| Mode | Temporary tensor bytes | Peak process RSS | Elapsed time |
| --- | ---: | ---: | ---: |
| Full activations | 29,754,368 | 39,712 KiB | 1.09 s |
| Recompute | 4,883,456 | 15,392 KiB | 1.54 s |

Peak process RSS fell by about 61% in this run. The extra work took
0.45 seconds. Timings and resident page counts depend on the system.

A separate run used the [1,108,606,976-parameter model](README.md#billion-parameter-test)
with seed 42. The requests `t 2 1 10 4` and `r 2 1 10 4`, each with an
LF then the bytes `Insi!`, started from identical dense initial weights.
Both produced byte-identical 4,434,432,000-byte checkpoints. Reloading
the recomputed checkpoint gave a loss of 5.437103 after the step,
down from 5.496555. At four positions, recomputation saves only
7,569,408 bytes of temporary tensors. The weights dominate memory at
this short length. These checks compare update correctness and memory
use on a synthetic sample. They do not establish model quality.
