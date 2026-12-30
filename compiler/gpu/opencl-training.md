# OpenCL tensor training and GPU selection

The [InsiLang generator](product.insi) emits one SPIR-V 1.0 module for
the [Linux x86-64](link.insi), [Windows x64](../server/windows-gpu.insi)
and [ARM64](arm.md) bridges. The driver builds it once per command or
buffer invocation. The [GPU trainer](../../stdlib/llm/gpu-training.insi)
uses it for FP32 forward and backward tensor operations, SGD and
[distributed averaging](../../stdlib/llm/distributed-gpu.insi). The host
schedules operations, packs views, supplies constants and token indices,
moves buffers, validates packets and manages checkpoints. There is no
requirement to fit the whole model in device memory.

Each submission copies inputs into separate read-only OpenCL allocations
before any output reaches the host. This permits an in-place update to
either input. The output uses a third buffer and a blocking read.
The trainer caps each device buffer at 16 MiB. The driver, program,
context and queue use additional memory. Transfer and launch overhead
can be substantial, especially for short windows.

## Build on Linux x86-64

Follow the [server build](../server/README.md#build-from-the-linux-seed).
Use the same Bash session from the repository root. Run on a host meeting
the [OpenCL requirements](README.md#linux-x86-64-opencl).

```sh
cat stdlib/native/{binary,io}.insi compiler/gpu/{product,elf,host,link}.insi |
    "$server" > "$work/link"
chmod 700 "$work/link"
cat stdlib/native/io.insi compiler/server/tests/gpu-functions.insi |
    "$server" > "$work/ops.static"
cat stdlib/native/{io,binary}.insi compiler/gpu/{tiles,matvec}.insi \
    stdlib/llm/{transformer,gpu-training,checkpoint}.insi > "$work/train.insi"
cat "$work/train.insi" examples/llm/decoder.insi | "$server" > "$work/decoder.static"
cat "$work/train.insi" stdlib/llm/{replica,distributed,distributed-gpu}.insi \
    examples/llm/distributed.insi | "$server" > "$work/rank.static"
cat "$work/train.insi" stdlib/llm/{replica,factors}.insi \
    examples/llm/factors.insi | "$server" > "$work/factors.static"
for program in ops decoder rank factors
do
    "$work/link" < "$work/$program.static" > "$work/$program"
    chmod 700 "$work/$program"
done
"$work/ops" </dev/null
```

Expect `GPU tensor checks passed`. From the
[request format](../../stdlib/llm/README.md#request-format), use one
worker for the GPU decoder. The following test creates a fresh checkpoint.

```sh
printf 'i 32 4 64 2 32 256 42\n' | "$work/decoder" 4>"$work/test.ilm"
printf 'r 1 3 20000 8\nabcabcabc' | "$work/decoder" 3<>"$work/test.ilm"
printf 'e 1 8\nabcabcabc' | "$work/decoder" 3<"$work/test.ilm"
```

## Build on Windows x64

Run in Git Bash at the repository root with the
[Windows server](../server/windows.md#build-and-reproduce-on-windows)
already built. Compile and link the adapter from the same revision.
The adapter must be first. Use files for Windows binary redirection.

```sh
cat stdlib/native/{binary,io}.insi compiler/gpu/product.insi \
    compiler/server/windows-gpu.insi > "$work/link.insi"
cat compiler/server/windows-device.insi stdlib/native/io.insi \
    compiler/server/tests/gpu-functions.insi > "$work/ops.insi"
cat compiler/server/windows-device.insi stdlib/native/{io,binary}.insi \
    compiler/gpu/{tiles,matvec}.insi stdlib/llm/{transformer,gpu-training,checkpoint}.insi \
    > "$work/train.insi"
cat "$work/train.insi" examples/llm/decoder.insi > "$work/train-decoder.insi"
cat "$work/train.insi" stdlib/llm/{replica,distributed,distributed-gpu}.insi \
    examples/llm/distributed.insi > "$work/rank.insi"
cat "$work/train.insi" stdlib/llm/{replica,factors}.insi \
    examples/llm/factors.insi > "$work/factors.insi"
"$work/insic-server.exe" < "$work/link.insi" > "$work/link.exe"
for program in ops train-decoder rank factors
do
    "$work/insic-server.exe" < "$work/$program.insi" > "$work/$program.static"
    "$work/link.exe" < "$work/$program.static" > "$work/$program.exe"
done
"$work/ops.exe" < /dev/null
```

Follow the Windows [checkpoint conventions](../server/windows.md#train-resume-and-generate).
Use a private working directory per rank.

## Assign devices to distributed ranks

The default desktop linker takes an unmodified server executable.
The resulting program checks the first GPU of each of up to 32 OpenCL
platforms for compatibility. To pin a worker, prefix the input file
**at link time** with a single binary byte from 1 through 32. This is
a one-based device ordinal in the OpenCL enumeration order across
platforms. A pinned but missing or incompatible GPU fails with code 4.
An ordinal identifies an OpenCL device. Verify its physical GPU with
the driver tools, especially when multiple installed ICDs expose the
same hardware. Enumeration can change after a driver update.

```sh
{ printf '\001'; cat "$work/rank.static"; } > "$work/first.input"
{ printf '\002'; cat "$work/rank.static"; } > "$work/second.input"
"$work/link" < "$work/first.input" > "$work/rank0"
"$work/link" < "$work/second.input" > "$work/rank1"
chmod 700 "$work/rank0" "$work/rank1"
```

On Windows use `link.exe` and output names ending in `.exe`.
For ARM64, choose the device in the
[driver table](arm.md#assign-a-device-to-each-rank).
The rank in each [distributed request](../../stdlib/llm/distributed.md)
is zero-based and independent of the local device ordinal. Run rank zero
on the first device and rank one on the second. With one GPU per host,
both workers can select local ordinal one. Each rank begins with a
private copy of the same FP32 checkpoint. Transfer complete packets
in rank and tile order to the reducer, then distribute the new checkpoint
before the next step. The caller manages worker launches and transport.

For shorter windows, the [factor protocol](../../stdlib/llm/factors.md)
can reduce packet sizes. Pin `factors.static` the same way. Each worker
reads the base model without changing it, then emits a single packet
containing activations and upstream gradients. Reduce one packet from
each rank in order into a writable copy of the base. Do not mix full
checkpoint tiles and factor packets in the same step.

## Operation encoding

`gpumat(dst, B, A, N, K + op * 4294967296, M)` takes arena offsets
and positive dimensions. A is [M,K], the result is [M,N] and only
operation zero accepts the [output pitch](README.md#tiling-and-weight-traffic).
The runtime validates the complete operand spans before driver dispatch.
Unary operations reserve one valid B lane as a placeholder.

| Op | Result | B shape | N |
| ---: | --- | --- | --- |
| 0 | A × transpose(B) | [N,K] | output columns |
| 1, 2, 6 | elementwise add, multiply, subtract | [M,K] | K |
| 3, 9 | multiply or add a scalar | [1] | K |
| 4 | ReLU(A) | [1] | K |
| 5 | B where A > 0, zero elsewhere | [M,K] | K |
| 7, 8 | natural logarithm, reciprocal square root | [1] | K |
| 10 | softmax across each row | [1] | K |
| 11 | sum across each row | [1] | 1 |
| 12, 13 | multiply or subtract the corresponding row factor | [M] | K |
| 14 | A × B | [K,N] | output columns |

For softmax, one work item per row makes three linear passes. It finds
the largest logit, sums exponentials of the shifted values, then writes
each normalized value. Both softmax and row sums use Kahan summation to
retain small contributions with FP32 arithmetic. No per-column reduction
or device scratch array is needed. This implementation prioritizes bounded
memory over intra-row parallelism. Floating-point results can depend on
device math and reduction order.

## Verification

The [tensor test](../server/tests/gpu-functions.insi) checks each
operation and an in-place add. A single byte 1–14 selects one operation.
Bytes 15–18 test rejection of an unsupported tag, a short right operand,
an inconsistent output width and a forbidden pitch, respectively.
Use [SPIRV-Tools](README.md#build) to validate the module independently.

The [precision test](../server/tests/opencl-precision.insi) uses a
65,537-column row. It checks a sum of one plus 65,536 copies of 2⁻²⁵
and the probability of the dominant token after in-place softmax. Both
results must be within 0.000001 of the FP64 reference.

```sh
cat stdlib/native/io.insi compiler/server/tests/opencl-precision.insi |
    "$server" | "$work/link" > "$work/precision"
chmod 700 "$work/precision"
"$work/precision" < /dev/null
```

A test build selecting a PoCL 6.0 **CPU** device on Linux x86-64 ran the
same SPIR-V module for all operations, strided products, training,
generation and a two-rank update on two logical OpenCL CPU devices.
The two ranks used the [example windows](../../stdlib/llm/distributed.md#run-two-ranks).
Both protocols returned a merged model with loss 5.462101 on the first
window. Each factor packet was 39,032 bytes. The production linkers request GPUs
only. Physical OpenCL GPU compatibility and multi-GPU throughput remain
unverified.
