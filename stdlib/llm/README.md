# Train and run a causal Transformer in InsiLang

For single-host training with persistent GPU buffers and direct peer reads, use the
experimental [CUDA backend](../../compiler/gpu/cuda/README.md). It reads the same FP32
checkpoints but takes requests in a different format.

Choose a [native server build](../../compiler/server/README.md) for
[Windows x64](../../compiler/server/windows.md), [macOS or Linux ARM64](../../compiler/server/arm64.md),
[Android or iOS ARM64](../../compiler/server/arm64.md#android-and-ios-applications),
or Linux x86-64. All use the same requests and checkpoint layout.
The [decoder](../../examples/llm/decoder.insi) initializes a model,
trains all its weights, evaluates mean next-token loss, resumes training,
generates tokens and exports a compact inference checkpoint. The model,
backpropagation, numerical kernels and compiler are written in InsiLang.

For existing legacy FP32 Llama weights, use the separate [Llama
inference guide](llama.md). That path supports grouped-query attention,
RoPE, SwiGLU and a KV cache. It accepts token IDs. The trainer below
uses its own architecture and checkpoint format. Neither path includes
a tokenizer for third-party models or pretrained weights.

For [GPU training](gpu-training.md) use the FP32 tensor build. For
synchronous data parallelism, exchange [gradient factors](factors.md)
or [checkpoint tiles](distributed.md). Each host needs access to the
full model. The examples include the worker and reducer programs.

## Train a small model

The commands below use Linux x86-64. First follow the
[server build](../../compiler/server/README.md#build-from-the-linux-seed).
Continue from the repository root in the same Bash session.

```sh
cat stdlib/native/{io,binary}.insi \
    stdlib/llm/{parallel,transformer,backward,checkpoint}.insi \
    examples/llm/decoder.insi | "$server" > "$work/decoder"
decoder="$work/decoder"
chmod 700 "$decoder"
printf 'i 32 4 64 2 32 256 42\n' | "$decoder" 4> "$work/initial.ilm"
cp "$work/initial.ilm" "$work/train.ilm"
printf 'e 1 8\nabcabcabc' | "$decoder" 3< "$work/train.ilm"
printf 't 1 50 20000 8\nabcabcabc' | "$decoder" 3<> "$work/train.ilm" > "$work/loss"
printf 'e 1 8\nabcabcabc' | "$decoder" 3< "$work/train.ilm"
printf 'g 1 8\na' | "$decoder" 3< "$work/train.ilm"
```

The first command that runs the decoder reports 139,264 bytes. The two
evaluations gave 6.192049 and 0.119103 nats per token on the same pattern.
After the prompt `a`, the model produced `bcabcabc`. This is a repeatable
memorization test. Measure generalization separately on held-out data.

### Compact CPU inference

```sh
printf 'b\n' | "$decoder" 3< "$work/train.ilm" 4> "$work/train.ilb"
printf 'e 1 8\nabcabcabc' | "$decoder" 3< "$work/train.ilb"
printf 'g 1 8\na' | "$decoder" 3< "$work/train.ilb"
```

The small model takes 90,112 bytes after conversion. On CPU the BF16
weights expand in registers, with no full FP32 model copy. Lower
precision can change predictions. Keep the FP32 file for training.

## Request format

Send one ASCII control line with single spaces and an LF, then the exact
payload bytes and EOF. All fields are unsigned decimal. For V up to 256,
each token is one byte, including any whitespace. For larger vocabularies,
use little-endian unsigned 32-bit token IDs for both input and generation.
All IDs must be below V. Use the same tokenizer and vocabulary throughout.
A training or evaluation window of T positions requires T + 1 tokens.

On Windows, FD 3 corresponds to `model.ilm` and FD 4 creates `output.ilm`
in the working directory. Embedded Android and iOS builds use input and
output memory regions. The numeric file descriptors apply to Linux and macOS.

| Control line | Payload and result |
| --- | --- |
| `s D A F L C V` | No payload. Report the FP32 checkpoint size in bytes without allocating it. |
| `i D A F L C V seed` | No payload. Write a new FP32 checkpoint on FD 4 and print its byte count on stdout. |
| `t P steps rate T` | Read and update the FP32 file on FD 3. Print one pre-update mean loss per step, in millionths of a nat. The learning rate is rate divided by 1,000,000. |
| `r P steps rate T` | Same update and output as `t` with [activation recomputation](recompute.md) to reduce peak RAM. |
| `e P T` | Evaluate exactly T + 1 tokens using FD 3. Print mean loss in millionths of a nat, truncated toward zero. |
| `g P G` | Supply one or more prompt tokens. Generate G additional tokens on stdout using greedy selection. Prompt length + G − 1 must fit C. |
| `b` | No payload. Convert FP32 on FD 3 to BF16 on FD 4. Print the resulting byte count. |

D is model width (1–65,536), A the number of heads dividing D, F the
feed-forward width (1–262,144), L the layer count (1–512), C the context
length (1–32,768) and V the vocabulary size (2–262,144). C × F and C × D
must each fit a signed 32-bit integer. P is the number of CPU processes
including the parent, from 1 to 16 on Linux x86-64 CPU. Use P = 1 on
all other builds including GPU builds. The seed is a 32-bit value. Each
training request accepts 1–32,768 steps and a rate of 1–1,000,000.
Use smaller rates if training diverges. These are format bounds, not
memory recommendations. The server's arena and host resources also apply.

Training reads the complete input once, up to the 1 GiB stdin limit.
It validates all IDs, splits the stream into windows starting T tokens
apart, skips incomplete tails and cycles through full windows. The first
window index is the completed step count modulo the number of full
windows. To resume exactly, use the same payload, T and learning rate.
A new invocation can read a different shard. Include the final label at
shard boundaries if you need every transition. The decoder does not
shuffle, schedule the rate or save dataset state.

```sh
{ printf 't 2 8 1000 16\n'
  cat corpus.bin
} | "$decoder" 3<> "$work/train.ilm"
```

Use trusted files and a single writer. FD 3 must be open read/write
during training. Keep an independent backup and do not edit or truncate
a mapped file. Always use a new output path for FD 4. A shell redirection
can truncate an existing file before the program starts. The update flag
helps detect interrupted writes, but it cannot guarantee crash recovery.
Restore a known good copy after a failed update. Running out of memory
or disk during training can leave a damaged file.

## Computation and memory

The [forward pass](transformer.insi) adds learned token and positional
embeddings. Each block performs pre-normalized causal multi-head attention
and a two-layer ReLU feed-forward transformation with residual connections.
RMS normalization uses epsilon 0.000001 and no learned gain. A separate
classifier follows the last normalization. The stable softmax subtracts
the largest score. Scalar arithmetic and CPU dot accumulators use FP64.
Activations, gradients and updates use FP32 storage.

The [CPU backward pass](backward.insi) computes each row's contribution to the
input derivative before updating its weights by SGD. This avoids storing
a second model-sized gradient array or optimizer moments. Attention
recomputes one row of probabilities at a time. Its compute cost remains
quadratic in sequence length. Inference reuses one block of activations.
Generation recomputes the prefix for each new token in this decoder.

On Linux x86-64, [CPU workers](parallel.insi) split output rows in the forward pass and
input columns in the backward pass. They write disjoint lanes and preserve
summation order. For fewer than 262,144 matrix coefficients or insufficient
work per process the code runs serially. A team is created per eligible
projection. Process startup, page faults and bandwidth can limit scaling.
Start with one worker and measure. The [GPU trainer](gpu-training.insi)
uses one host worker, runs the reverse pass and SGD on the device and
requires [additional scratch memory](gpu-training.md#temporary-memory).

Let B = T × D and H = T × F. Extra FP32 workspace in lanes, excluding
the model, standard input, stack, process overhead and OS cache, is

| Operation | Lanes |
| --- | --- |
| Training, `t` | L × (8B + H) + 8B + H + T × V + T |
| [Recompute](recompute.md), `r` | (L + 15) × B + 2H + T × V + T |
| Evaluation | 10B + H + T × V + T |
| Generation | 10B + H + V + T at the longest prefix |

Multiply by four for bytes. The [initializer](checkpoint.insi) streams
one MiB of weights at a time plus a 4 KiB header. Its deterministic
32-bit generator repeats after 2³² samples. For models beyond that
period, repeated initial weights can affect training. The exporter
uses a one MiB conversion buffer and a private input mapping.

## Checkpoint layout

A 4,096-byte little-endian header begins with ASCII `ILM1` for FP32
or `ILB1` for mixed BF16 inference. It contains nine more 32-bit fields
in order, version 1, D, A, F, L, C, V, update-in-progress flag and completed
step count. The maximum completed count is 2,147,483,647. Tensor shapes
are row-major. The payload is padded with zeros to the next 4 KiB boundary.

1. FP32 token embeddings [V,D] and position embeddings [C,D].
2. For each block, query, key, value and output matrices [D,D] followed
   by feed-forward input [F,D] and output [D,F].
3. Classifier [V,D].

The parameter count is (2V + C) × D + L × (4D² + 2FD).
In ILB1 the matrices in steps 2 and 3 use BF16 with round-to-nearest,
ties to even. D and F must be multiples of four. The CPU decoder rejects
training requests for ILB1. There is no automatic model conversion from
other formats.

## Billion-parameter test

The cross-platform scale test (historical CI run 52005739983)
uses one CPU worker on Windows x64, Linux ARM64 and macOS Apple Silicon.
Each job initializes dense weights, takes one step, resumes for two more,
checks the final loss is between 4.2 and 4.3 nats per token, then exports
the model and verifies identical generated bytes. With an available
Metal device, the macOS job also compares generation, updates a copy
with Metal forward and backward passes and SGD, and checks that loss decreases. The CPU
and Metal evaluations must differ by less than 0.001 nat per token
before and after this update. The [distributed Metal test](gpu-training.md#verification)
uses two different windows and checks both losses after the merge.
The mobile memory tests use a small model.

To repeat the scale tests in GitHub Actions, select **Native compiler
checks** and enable the large model input. The separate two-worker
Linux x86-64 measurements below use the same shapes and input data.

This test allocates real dense weights. Reserve at least 4.44 GB for
the FP32 checkpoint, another 2.22 GB for export and sufficient RAM for
the working set. Allow extra space for backups. The run used a Linux
x86-64 VM reporting an AMD EPYC 9V74, a four-CPU quota and 16 GiB of
memory. Avoid running it on a shared production host without a budget.

```sh
printf 's 2048 16 8192 22 128 256\n' | "$decoder"
printf 'i 2048 16 8192 22 128 256 42\n' | "$decoder" 4> "$work/large.ilm"
printf 'e 1 4\nInsi!' | "$decoder" 3< "$work/large.ilm"
printf 't 2 1 10 4\nInsi!' | "$decoder" 3<> "$work/large.ilm"
printf 'e 1 4\nInsi!' | "$decoder" 3< "$work/large.ilm"
printf 't 2 2 100 4\nInsi!' | "$decoder" 3<> "$work/large.ilm"
printf 'b\n' | "$decoder" 3< "$work/large.ilm" 4> "$work/large.ilb"
for model in "$work/large.ilm" "$work/large.ilb"
do
    printf 'e 1 4\nInsi!' | "$decoder" 3< "$model"
    printf 'g 2 4\nI' | "$decoder" 3< "$model" | od -An -tu1
done
```

The 22-layer model has **1,108,606,976 parameters**. The four inputs
were the bytes of `Insi` and the labels were `nsi!`. The mean loss on
this same window fell from 5.496555 to 5.437103 after one step and
4.297293 after two more steps in a new process. Both inference formats
generated IDs 115, 126, 115, 126. This demonstrates initialization, dense
training, persistence and inference at that size. Three steps on four
positions do not train a useful language model or establish sustained
throughput on a corpus.

A Linux x86-64 run with the original 28,863-byte decoder gave the following measurements.
Times include process startup. For each row, run GNU `time -f '%e %M'`
immediately before the decoder in the command above. The two-worker test
uses the same evaluation command with `e 2 4` in the control line.

| Format | Checkpoint bytes | Mean loss | One-worker evaluation | One-worker peak RSS | Two-worker evaluation |
| --- | ---: | ---: | ---: | ---: | ---: |
| FP32 | 4,434,432,000 | 4.297293 | 2.31 s | 4,328,736 KiB | 1.61 s |
| BF16 matrices | 2,218,790,912 | 4.294388 | 3.86 s | 2,164,512 KiB | 1.85 s |

On this host the smaller file reduced memory use and took longer to
evaluate. Streaming initialization reported 1,024 KiB peak RSS, excluding
the OS page cache. The first two-worker training step took 7.23 seconds
and the two resumed steps together took 17.29 seconds. These measurements
exclude a separate filesystem sync. Whole-team memory cannot be inferred
by adding individual RSS values because processes share pages. Timings
vary with scheduling and cache state. GPU throughput was not measured.

The [gradient test](../../compiler/server/tests/gradient.insi) compares
a representative derivative in each of 15 weight tensors with a central
finite difference on a two-layer model. The tolerance is 0.0002 plus
2% of the magnitude of the analytical result. The [workflow](../../.github/workflows/native.yml)
also compares every byte of a one-worker checkpoint to the result of
resuming two separate three-worker steps on identical data.

The Linux x86-64 CI job (historical CI run 52005739983)
ran the small tests and checked the large model's size without creating
the large file. The billion-parameter measurements above were collected
separately. The job also built the GPU programs. Testing the OpenCL
kernel on hardware requires a supported physical device.
