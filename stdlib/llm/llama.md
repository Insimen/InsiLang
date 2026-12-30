# CPU inference for legacy FP32 Llama checkpoints

The [decoder](llama.insi) implements a Llama 2 style causal transformer
in InsiLang. Linux and macOS commands read an FP32 checkpoint from
file descriptor 3. [Windows x64](../../compiler/server/windows.md#legacy-llama-inference)
opens `model.ilm`. The [mobile builds](../../compiler/server/arm64.md#android-and-ios-applications)
accept the same bytes in memory. Its
[driver](../../examples/llm/llama.insi) reads prompt **token IDs** and
prints generated IDs, one decimal ID per line. Use the tokenizer that
belongs to your weights to convert text to and from these IDs.

Each transformer block runs pre-attention RMSNorm, query/key/value
projections, rotary position encoding, causal grouped-query attention,
a residual projection, a second RMSNorm and a SwiGLU residual block.
The decoder caches each key and value once per KV head. Prefix tokens
skip the output classifier. Prediction chooses the largest final logit
and breaks ties toward the lowest ID. It generates exactly the requested
count, including any end-of-sequence IDs.

## Build and run

For Linux x86-64, set `ic` to the verified **server compiler**
and `work` to a fresh executable directory. Keep the same terminal for
all commands. No checkpoint download is required for the tests.

```sh
set -euo pipefail
cat stdlib/native/io.insi stdlib/native/binary.insi \
    stdlib/math/decay.insi stdlib/math/scientific.insi \
    stdlib/llm/parallel.insi stdlib/llm/llama.insi > "$work/decoder.insi"
cat "$work/decoder.insi" examples/llm/llama.insi | "$ic" > "$work/llama"
cat stdlib/native/binary.insi compiler/server/tests/llama-fixture.insi |
    "$ic" > "$work/fixture"
chmod 700 "$work/llama" "$work/fixture"
"$work/fixture" < /dev/null > "$work/untied.bin"
printf x | "$work/fixture" > "$work/tied.bin"
printf '\001\003\000\000\000\000\000\000\000\001\000\000\000' > "$work/prompt"
"$work/llama" 3< "$work/untied.bin" < "$work/prompt" > "$work/untied.out"
"$work/llama" 3< "$work/tied.bin" < "$work/prompt" > "$work/tied.out"
printf '2\n3\n0\n' | cmp - "$work/untied.out"
printf '1\n1\n1\n' | cmp - "$work/tied.out"
```

A request consists of one unsigned worker-count byte (1–16 on Linux
x86-64 CPU, 1 on all other builds), a
little-endian unsigned 32-bit prediction count (1–65,536) and one or
more little-endian unsigned 32-bit prompt token IDs. The request above
uses one worker and requests three predictions after tokens 0 and 1.
Include any needed beginning-of-sequence token yourself. Neither
padding nor a trailing newline is allowed. All IDs must be inside the
vocabulary. If the prompt has P tokens and the requested output has G,
the model processes T = P + G − 1 positions. T must fit the checkpoint
context window.

The [fixture generator](../../compiler/server/tests/llama-fixture.insi)
creates a 75,836-byte model with two layers, two query heads sharing one
KV head, and a separate output classifier. A nonempty input selects a
75,708-byte variant with tied embeddings. Both are deterministic
synthetic checkpoints. For an additional check, derive all four logits
of the second position directly from the fixture geometry and compare
them to the decoder with an absolute tolerance of 0.00001.

```sh
cat "$work/decoder.insi" compiler/server/tests/llama-check.insi |
    "$ic" > "$work/check-logits"
chmod 700 "$work/check-logits"
"$work/check-logits" 3< "$work/untied.bin" < /dev/null
```

Expect `Llama logits passed`. Truncated files, extra checkpoint bytes,
invalid head counts, invalid requests, out-of-range tokens and
nonfinite scores must fail with status 2 and no output on stdout.

## Checkpoint layout

Use the legacy seven-integer FP32 format associated with llama2.c.
The file starts with seven signed 32-bit little-endian integers in
order. They are model width D, hidden width H, layer count L, query
head count A, KV head count B, signed vocabulary size and context
capacity S. The absolute vocabulary size is V. A negative vocabulary
field appends a separate output classifier. A positive one ties the
classifier to the embedding matrix.

D must be divisible by A. The head width R = D / A must be even and B
must divide A. The KV width is K = B × R. The decoder checks the file
length before mapping. This implementation accepts D from 2 to 131,072,
H from 1 to 524,288, L from 1 to 4,096, V from 1 to 2,097,152 and S
from 1 to 16,777,216. The [server runtime](../../compiler/server/) and
available host memory impose additional constraints.

After the 28-byte header, consecutive row-major little-endian FP32
tensor groups appear in this exact order. All layers of a group are
stored together.

| Group | Shape |
| --- | --- |
| Token embedding | V × D |
| Attention RMSNorm | L × D |
| Query, key, value, output | L × D × D, L × K × D, L × K × D, L × D × D |
| Feed-forward RMSNorm | L × D |
| Gate, down, up | L × H × D, L × D × H, L × H × D |
| Final RMSNorm | D |
| Legacy rotary cosine and sine tables | S × R/2 each |
| Separate classifier, when present | V × D |

Rotations use adjacent pairs, base 10,000, and the absolute token
position. The two legacy tables must occupy their original space.
The decoder recomputes each position's angles once and uses
[fixed-point sine and cosine](../math/scientific.md) at a scale of
10⁹. The RMSNorm epsilon is 0.00001. Activations and caches use FP32
storage with FP64 scalar operations. Rounding and reduction order can
affect closely spaced logits. Other formats, quantized weights, scaled
RoPE, biases and alternate normalization are outside this contract.
Use trusted, immutable files. Do not truncate or edit a mapped file
while a request is running.

## Memory and scale

Call `llama_open(T, workers)` once per process. It maps FD 3 and returns
the number of additional FP32 lanes. Reserve scratch slots 1000–1049.
Call `llama_step(token, position)` for prefix-only positions, then
`llama_next(token, position)` for positions requiring a prediction.
Positions must advance from zero without gaps. Each prediction stores
the full vocabulary logits beginning at lane `get(1030)`.

The extra FP32 workspace in bytes is

```text
4 × (4D + 2H + V + T + R + 2LTK)
```

The last term is the KV cache. One attention score row is reused for
all heads and layers. The formula excludes the checkpoint's resident
pages, the process and stack, standard input/output and worker overhead.
Mapped weights still consume memory when read. A complete generation
step visits every layer and the output classifier. Parallel projection
can increase page fault and worker startup costs.

### Optional stress test above four GiB

Run this on a host with adequate address space and memory. The
[sparse fixture](../../compiler/server/tests/llama-sparse.insi)
has D = 2,048, H = 5,632, L = 23, A = 32, B = 8, V = 32,000 and
S = 8. This gives **1,102,673,920 parameter positions**. Three entries
are nonzero. Token 0 and token 7 have first embedding components 1
and 2, respectively. A single final RMSNorm coefficient beyond the
four-GiB boundary passes the first component to the tied classifier.
This tests addressing and execution at a large shape. It measures
neither language quality nor throughput on a trained model.

```sh
cat stdlib/native/binary.insi compiler/server/tests/llama-sparse.insi |
    "$ic" > "$work/sparse"
chmod 700 "$work/sparse"
"$work/sparse" < /dev/null > "$work/shape.bin"
truncate -s 4410697756 "$work/shape.bin"
printf x | "$work/sparse" |
    dd of="$work/shape.bin" bs=4 seek=1102671879 conv=notrunc status=none
printf '\001\001\000\000\000\000\000\000\000' |
    "$work/llama" 3< "$work/shape.bin" > "$work/one.out"
printf '\002\001\000\000\000\000\000\000\000' |
    "$work/llama" 3< "$work/shape.bin" > "$work/two.out"
printf '7\n' | cmp - "$work/one.out"
cmp "$work/one.out" "$work/two.out"
dd if=/dev/zero of="$work/shape.bin" bs=4 count=1 seek=1102671879 conv=notrunc status=none
printf '\002\001\000\000\000\000\000\000\000' |
    "$work/llama" 3< "$work/shape.bin" > "$work/control.out"
printf '0\n' | cmp - "$work/control.out"
unlink "$work/shape.bin"
```

On the x86-64 Linux test host both worker counts produced token 7.
Clearing only the high-offset coefficient changed the answer to token
0. The sparse file occupied 64 KiB on disk here, with a logical length
of 4,410,697,756 bytes. One position needed 300,292 bytes of FP32
workspace. A sample of `/proc/PID/status` during a one-worker pass
showed a resident high-water mark of 4,275,524 KiB, mostly file-backed.
Plan for the full working set even if a synthetic file takes little
disk space. A densely populated FP32 checkpoint at this shape needs
about 4.41 GB of actual storage.
