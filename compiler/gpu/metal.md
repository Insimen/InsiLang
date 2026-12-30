# Metal training for Apple Silicon and iOS

The [InsiLang Metal linker](metal.insi) takes a trusted ARM64 server
object and emits ARM64 calls and Mach-O relocations for Metal Performance
Shaders (MPS) and MPSGraph. The Apple SDK linker resolves the system
symbols. All application and generator sources are InsiLang.

Choose a program according to the workload. Each request uses one host
worker and the system default Metal device. Use the CPU build for BF16
inference.

| Program | Work submitted to Metal |
| --- | --- |
| `decoder-metal` | [FP32 Transformer](../../stdlib/llm/gpu-training.insi) tensor operations including attention, forward projections, loss, backpropagation and SGD |
| `distributed-metal` | The same training operations plus weighted model reduction for [synchronous replicas](../../stdlib/llm/distributed.md) |
| `factors-metal` | [Gradient factor export and reduction](../../stdlib/llm/factors.md) using tiled products on Metal |
| `hybrid-metal` | Hybrid decoder with FP32 forward projections on Metal and the CPU reverse pass |
| `llama-metal` | FP32 projections for [legacy Llama inference](../../stdlib/llm/llama.md) |

The host schedules the computations, supplies constants, stages and
reorders data, handles checkpoints and transports replica packets.
Tensors move between host memory and Metal at operation boundaries.
Multiple replicas can use separate machines. Two workers on one Mac
share its default device.

## Build the objects

First follow [the ARM64 build](../server/arm64.md#build-the-compiler-and-models)
on an Apple Silicon Mac. Continue in the same Bash session at the
repository root with the generated tools, SDK and work directory.

```sh
cat stdlib/native/{io,binary}.insi compiler/targets/apple.insi compiler/gpu/metal.insi |
    "$work/portable" > "$work/metal.o"
xcrun ld -arch arm64 -platform_version macos 13.0 "$version" -syslibroot "$sdk" \
    -e _start "$work/metal.o" -lSystem -o "$work/metal"
cat stdlib/native/io.insi compiler/gpu/check.insi |
    "$work/core-server" > "$work/check-gpu.raw"
cat stdlib/native/io.insi compiler/server/tests/gpu-functions.insi |
    "$work/core-server" > "$work/functions-gpu.raw"
cat stdlib/native/{io,binary}.insi compiler/gpu/{tiles,matvec}.insi \
    stdlib/llm/{transformer,gpu-training,checkpoint}.insi > "$work/training.insi"
cat "$work/training.insi" examples/llm/decoder.insi |
    "$work/core-server" > "$work/decoder-gpu.raw"
cat "$work/training.insi" compiler/server/tests/gradient.insi |
    "$work/core-server" > "$work/gradient-gpu.raw"
cat "$work/training.insi" compiler/server/tests/gpu-loss.insi |
    "$work/core-server" > "$work/loss-gpu.raw"
cat "$work/training.insi" stdlib/llm/{replica,factors}.insi \
    examples/llm/factors.insi | "$work/core-server" > "$work/factors-gpu.raw"
cat "$work/training.insi" stdlib/llm/{replica,distributed,distributed-gpu}.insi \
    examples/llm/distributed.insi | "$work/core-server" > "$work/distributed-gpu.raw"
cat stdlib/native/{io,binary}.insi stdlib/llm/serial.insi compiler/gpu/{tiles,matvec}.insi \
    stdlib/llm/{transformer,backward,checkpoint}.insi examples/llm/decoder.insi |
    "$work/core-server" > "$work/hybrid-gpu.raw"
cat stdlib/native/{io,binary}.insi stdlib/math/{decay,scientific}.insi \
    compiler/gpu/{tiles,matvec}.insi stdlib/llm/llama.insi examples/llm/llama.insi |
    "$work/core-server" > "$work/llama-gpu.raw"
for name in check functions decoder gradient loss distributed factors hybrid llama
do
    { printf m; cat "$work/$name-gpu.raw"; } | "$work/host" | "$work/metal" > "$work/$name-metal.o"
    { printf i; cat "$work/$name-gpu.raw"; } | "$work/host" | "$work/metal" > "$work/$name-metal-ios.o"
    xcrun ld -arch arm64 -platform_version macos 13.0 "$version" -syslibroot "$sdk" \
        -e _start "$work/$name-metal.o" -framework Metal -needed_framework MetalPerformanceShaders \
        -needed_framework MetalPerformanceShadersGraph -lobjc -lSystem -o "$work/$name-metal"
done
```

## Check the driver and train

```sh
printf 1234 | "$work/check-metal"
"$work/check-metal" < /dev/null
"$work/functions-metal" < /dev/null
"$work/gradient-metal" < /dev/null
"$work/loss-metal" < /dev/null
printf 'i 32 4 64 2 32 256 42\n' | "$work/decoder-metal" 4> "$work/metal.ilm"
printf 'r 1 3 20000 8\nabcabcabc' | "$work/decoder-metal" 3<> "$work/metal.ilm"
printf 'e 1 8\nabcabcabc' | "$work/decoder-metal" 3< "$work/metal.ilm"
```

The first check prints `Linked host ready` without submitting a product.
The second requires a device and prints `GPU checks passed` after two
rectangular products and a strided output check. The third prints
`GPU tensor checks passed` after [14 operations and an in-place
update](../server/tests/gpu-functions.insi). The fourth compares
gradients in 15 tensors with central finite differences and prints
`15 gradient checks passed`. These four checks ran on the
Apple Silicon runner (historical CI run 52005242976).
The fifth covers softmax underflow and a tied pair of logits. Expect
`GPU loss checks passed`.

Missing hardware produces `No Metal device.` and exit status 2. A failed
training request can leave partial updates. Work on a copy of a trusted
checkpoint. See the [request format](../../stdlib/llm/README.md#request-format)
for token encoding and the [recomputation guide](../../stdlib/llm/recompute.md)
for the memory trade-off between `r` and `t`.

For the [two-rank example](../../stdlib/llm/distributed.md#run-two-ranks),
set `decoder="$work/decoder-metal"` and `distributed="$work/distributed-metal"`.
Each rank updates an independent copy of the same FP32 checkpoint.
The distributed test (historical CI run 52005242976)
ran one eight-position step on each of two macOS workers. A third job
combined the results on Metal, checked every parameter against the
reference mean and verified that loss decreased on each window. Each
job required successful GPU computations. The test used a small model
and exchanged files through GitHub Actions. It does not measure
multi-GPU throughput or identify the physical devices behind the runners.

The dense distributed check (historical CI run 52005739983)
also ran forward and backward passes for 1,108,606,976 parameters on
two workers, then combined the gradient factors on a third Metal runner.
See the [training guide](../../stdlib/llm/gpu-training.md#verification)
for the scope of those results.

## Link for iOS

With the iPhoneOS SDK installed, check linkage for a physical ARM64 target.

```sh
xcrun ld -arch arm64 -dylib -platform_version ios 15.0 "$(xcrun --sdk iphoneos --show-sdk-version)" \
    -syslibroot "$(xcrun --sdk iphoneos --show-sdk-path)" "$work/decoder-metal-ios.o" \
    -framework Metal -needed_framework MetalPerformanceShaders \
    -needed_framework MetalPerformanceShadersGraph -lobjc -lSystem -o "$work/decoder-metal-ios.dylib"
```

Use one device object per module and the same [mobile buffer
ABI](../server/arm64.md#android-and-ios-applications) as the CPU build.
Keep the reserved workspace zeroed, including bytes 96 through 471 for
Metal state. Link both MPS frameworks explicitly because class names are
resolved at runtime. Sign the application through the normal device
workflow. Device SDK linking does not verify memory budgets, platform
restrictions or GPU behavior on a phone.

## Operation layout

For `gpumat(dst, b, a, N, K + op × 2³², M)`, input A has shape [M,K].
A plain product (op 0) also accepts the existing encoded row pitch.
Tagged operations use compact output. The [server](../server/arm-runtime.insi)
validates the dimensions and complete arena spans before device access.

| Op | Result | B shape |
| ---: | --- | --- |
| 0 | A times transposed B | [N,K] |
| 1, 2, 6 | Elementwise addition, multiplication, subtraction | [M,K] |
| 3, 9 | Multiply or add a scalar | [1,1] |
| 4, 7, 8 | ReLU, natural logarithm, reciprocal square root | One reserved lane |
| 5 | ReLU gradient with incoming derivative B | [M,K] |
| 10, 11 | Row softmax or row sum | One reserved lane |
| 12, 13 | Multiply or subtract by row | [M,1] |
| 14 | A times B | [K,N] |

The row sum returns one value per input row. Other graph operations
preserve the input shape. Direct matrix multiplication lets the derivative
of a dense projection read the original weight matrix without an extra
transposed copy.

## Memory and execution

The [tile planner](README.md#tiling-and-weight-traffic) groups tokens
to reuse weights. The bridge acquires the Metal device and queue on first
use. Matrix products use three shared buffers with up to 16 MiB each
under the planner. Paired vector loads and stores transfer eight output
values at a time. A scalar loop handles the end of each row.

MPSGraph runs synchronously on that queue. The bridge caches up to 64
graphs and their tensor definitions per request, keyed by operation and
input dimensions. It clears the cache before adding another shape at
capacity. Inputs are copied into fresh Metal buffers so in-place updates
and repeated calls see the correct weights. The bridge checks the output
byte count before copying the result into the arena. An autorelease pool
limits transient object lifetimes to each submission. Normal and error
exits release the cache, queue and device.

Allow extra space for the host checkpoint, activation workspace,
framework allocations and driver resources. Copies, graph setup and
synchronization can dominate short sequences. Reduction order and FP32
rounding can change predictions and gradients. Measure the actual
workload before selecting a backend.
