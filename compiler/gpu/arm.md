# OpenCL model libraries for Linux ARM64 and Android ARM64

The experimental [ARM64 linker](arm.insi) adds an OpenCL bridge and
the [SPIR-V tensor kernel](product.insi) to a trusted raw model body.
Use this build in an application that already has a compatible GPU,
an OpenCL context and an in-order queue. The application supplies the
driver entry points at run time. Many Android devices do not expose
OpenCL or support SPIR-V ingestion. Use the CPU build on those systems.

The [tile planner](tiles.insi) limits each model buffer on the device
to 16 MiB and uses rectangular readback for partial rows. The
[training build](opencl-training.md) dispatches FP32 forward and backward
tensor operations, SGD and distributed averaging. Set the CPU worker
count to one. Use the CPU build for BF16 inference.

## Build

Run Bash at the repository root. Set `ic` to the verified modular Linux
compiler for the build host and `work` to an empty executable directory.
All three generators are InsiLang programs. The ARM64 server compiler
emits the raw model. The OpenCL linker installs its direct branch at
offset 208, preserving the runtime's dimension and tensor range checks.
The shared-library packager creates a 16 KiB aligned ELF file.

```sh
set -euo pipefail
cat compiler/core.insi compiler/targets/arm64.insi \
    compiler/server/arm-{numeric,runtime}.insi | "$ic" > "$work/arm-cc"
cat stdlib/native/{binary,io}.insi compiler/gpu/{product,arm}.insi |
    "$ic" > "$work/arm-link"
cat stdlib/native/{binary,io}.insi compiler/targets/android-lib.insi \
    compiler/server/arm-android.insi | "$ic" > "$work/shared-host"
chmod 700 "$work"/{arm-cc,arm-link,shared-host}
cat stdlib/native/io.insi compiler/gpu/check.insi |
    "$work/arm-cc" > "$work/check.raw"
cat stdlib/native/io.insi compiler/server/tests/gpu-functions.insi |
    "$work/arm-cc" > "$work/ops.raw"
cat stdlib/native/{io,binary}.insi compiler/gpu/{tiles,matvec}.insi \
    stdlib/llm/{transformer,gpu-training,checkpoint}.insi > "$work/train.insi"
cat "$work/train.insi" examples/llm/decoder.insi | "$work/arm-cc" > "$work/decoder.raw"
cat "$work/train.insi" stdlib/llm/{replica,distributed,distributed-gpu}.insi \
    examples/llm/distributed.insi | "$work/arm-cc" > "$work/rank.raw"
cat "$work/train.insi" stdlib/llm/{replica,factors}.insi \
    examples/llm/factors.insi | "$work/arm-cc" > "$work/factors.raw"
cat stdlib/native/{io,binary}.insi stdlib/math/{decay,scientific}.insi \
    compiler/gpu/{tiles,matvec}.insi stdlib/llm/llama.insi examples/llm/llama.insi |
    "$work/arm-cc" > "$work/llama.raw"
for model in check ops decoder rank factors llama
do
    mkdir -p "$work/$model"
    "$work/arm-link" < "$work/$model.raw" > "$work/$model.gpu"
    "$work/shared-host" < "$work/$model.gpu" > "$work/$model/libinsi.so"
done
```

Each library exports the same symbol and has the same soname. Choose one
for an application. Keep the driver table and the caller's objects alive
for the entire invocation. The linker accepts raw bodies up to 1,040,384
bytes. If a model exceeds the portable compiler's 65,536-byte input limit,
build the packagers with the [server compiler](../server/README.md).

## Calling convention

The public entry remains `insi_run(workspace, request_length, request)`.
Use a fresh zeroed 2 MiB workspace aligned to 16 bytes. In the ordinary
[ARM64 model workspace](../server/arm-runtime.insi), offset 16 holds the
tensor memory address, 24 the checkpoint length in bytes, 32 the total
capacity in bytes and 72 the writable flag. Activation memory after
the checkpoint must be zeroed. Training changes writable weights in
place. Supply the normal [decoder](../../stdlib/llm/README.md) or
[Llama](../../stdlib/llm/llama.md) request. A nonnegative result gives
the number of output bytes at workspace + 1 MiB. A negative value
indicates failure.

For this build, set the pointer at byte offset **96** to a trusted,
immutable array of 13 eight-byte words in the following order. Leave
offset 88 zero. The bridge reserves bytes 104 through 287 for state.

| Index | Value |
| ---: | --- |
| 0 | Selected GPU `cl_device_id` |
| 1 | `cl_context` including that GPU |
| 2 | In-order `cl_command_queue` for that context and device |
| 3 | `clCreateProgramWithIL` or its signature-compatible KHR extension |
| 4 | `clBuildProgram` |
| 5 | `clCreateKernel` |
| 6 | `clCreateBuffer` |
| 7 | `clSetKernelArg` |
| 8 | `clEnqueueNDRangeKernel` |
| 9 | `clEnqueueReadBufferRect` |
| 10 | `clReleaseMemObject` |
| 11 | `clReleaseKernel` |
| 12 | `clReleaseProgram` |

All addresses must use the native AAPCS64 calling convention. The host
must verify little-endian operation, 64-bit device addresses, support
for OpenCL SPIR-V 1.0 and the required allocation sizes. Null entries
are rejected. The bridge cannot establish the validity of non-null
pointers. Never populate this table from model data or network input.

The bridge builds the program once per invocation, reuses its kernel
and releases the three device buffers after each blocking read. Cleanup
on return or trap also releases partial allocations, the kernel and the
program. The caller retains ownership of the context, device and queue.
Use a dedicated queue and finish outstanding work after a driver error
before reusing the queue.

### Assign a device to each rank

Use one device table per [distributed worker](../../stdlib/llm/distributed.md).
Choose a local OpenCL device ordinal in the **host** by enumerating
GPUs with the platform's OpenCL API. Put the selected device handle in
table entry 0, its context in entry 1 and an in-order command queue
created for that device and context in entry 2. The rank ID in the
training request remains independent of the local ordinal. The ARM64
bridge takes handles directly. It does not accept the desktop linker's
ordinal prefix or select a different device automatically.

Run each worker with a separate workspace and a private copy of the same
checkpoint. On a host with two GPUs, assign different device handles to
ranks zero and one. With one GPU per host the device ordinal can be the
same across hosts. Transfer each worker's packets to rank zero using the
host transport. Submit reduction requests using rank zero's table and
redistribute the completed checkpoint before the next step.

Workspace offset 104 is a 64-bit diagnostic. Zero means no recorded
bridge error. Input validation can fail before reaching the bridge.
A value of 4 means a missing table or entry or mismatched tensor ABI,
6 a program or kernel
failure, 7 a device allocation error, 8 a kernel argument error, 9 a
dispatch or readback failure and 10 a release failure.

## Checks

Use the `check` library with 64 zeroed tensor bytes, a zero checkpoint
length and the driver table above. Empty input exercises contiguous and
rectangular products and expects `GPU checks passed` with LF. Four input
bytes exercise the host without calling the driver. With an absent table,
empty input must fail with diagnostic 4.

For the `ops` library, provide 76 zeroed tensor bytes, a zero checkpoint
length and an empty request. The result should be `GPU tensor checks passed`
followed by LF. See the [operation tests](opencl-training.md#verification)
for individual requests.

The following smoke test uses a native ARM64 Linux command with no
driver table. Run this block on ARM64 Linux after the build above.
The CLI cannot supply OpenCL handles. It only exercises host execution
and the missing-table path.

```sh
cat stdlib/native/{binary,io}.insi compiler/targets/{elf-arm64,apple}.insi \
    compiler/server/arm-{cli,host}.insi | "$ic" > "$work/host"
chmod 700 "$work/host"
{ printf l; cat "$work/check.gpu"; } | "$work/host" > "$work/check-command"
chmod 700 "$work/check-command"
printf 1234 | "$work/check-command" | grep -Fx 'Linked host ready'
status=0
"$work/check-command" </dev/null > "$work/unexpected" || status=$?
test "$status" = 2
test ! -s "$work/unexpected"
```

The check, training and Llama bodies were cross-built and packaged.
LLVM disassembly confirmed the native argument layout, and the embedded
kernel matched the validated SPIR-V module byte for byte. Physical GPU
execution, Android driver compatibility and throughput remain unverified.
