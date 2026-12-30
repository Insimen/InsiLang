# Windows x64 server compiler

This profile emits native PE32+ console programs from InsiLang. Its
[Win32 backend](windows.insi) calls KERNEL32.dll directly. The CPU
[arithmetic](numeric.insi), [initializer](random.insi) and
[Transformer](../../stdlib/llm/README.md) sources are shared with Linux
x86-64. Use **one worker**. The [OpenCL training build](../gpu/opencl-training.md#build-on-windows-x64)
runs FP32 tensor operations, backpropagation, SGD and replica updates.
For a hybrid build see [optional OpenCL projections](#optional-opencl-projections).

## Build and reproduce on Windows

Use a trusted checkout on x64 Windows. The example uses Git Bash to
concatenate sources, create LF-delimited binary requests and compare
files. The compiler, trainer and decoder all run as Windows executables.
Run from the repository root.

```sh
set -euo pipefail
work=$(mktemp -d "$PWD/win-llm.XXXXXXXX")
xxd -r -p compiler/seeds/insic.exe.hex > "$work/insic.exe"
grep '  insic.exe$' compiler/seeds/SHA256SUMS | (cd "$work" && sha256sum --check)
bash compiler/server/build-source --wide windows-x64 "$work/insic.exe" > "$work/server.insi"
bash compiler/server/bootstrap-source windows-x64 > "$work/bootstrap.insi"
"$work/insic.exe" < "$work/bootstrap.insi" > "$work/portable-cross.exe"
"$work/portable-cross.exe" < "$work/bootstrap.insi" > "$work/server0.exe"
"$work/server0.exe" < "$work/server.insi" > "$work/insic-server.exe"
"$work/insic-server.exe" < "$work/server.insi" > "$work/server2.exe"
cmp "$work/insic-server.exe" "$work/server2.exe"

cat stdlib/native/{io,binary}.insi \
    stdlib/llm/{serial,parallel,transformer,backward,checkpoint}.insi \
    examples/llm/decoder.insi > "$work/decoder.insi"
"$work/insic-server.exe" < "$work/decoder.insi" > "$work/decoder.exe"
cat stdlib/native/{io,binary}.insi stdlib/math/{decay,scientific}.insi \
    stdlib/llm/{serial,parallel,llama}.insi examples/llm/llama.insi > "$work/llama.insi"
"$work/insic-server.exe" < "$work/llama.insi" > "$work/llama.exe"
cat stdlib/native/binary.insi compiler/server/tests/llama-fixture.insi > "$work/fixture.insi"
"$work/insic-server.exe" < "$work/fixture.insi" > "$work/fixture.exe"
```

The [source packer](../tools/README.md#pack-source-modules) removes blank
and comment-only lines before concatenation to fit the portable input.
To cross-build on Linux x86-64, compile and run the packer with the
[verified Linux compiler](README.md#build-from-the-linux-seed), then
build a native-runtime Linux host compiler as described in that guide.
Use it to compile the wider Windows source into a Linux-hosted cross-compiler;
mark it executable and use it to compile the application sources above into
Windows executables. A resulting
Windows executable is not a Linux host compiler.

## Train, resume and generate

The [request format](../../stdlib/llm/README.md#request-format) uses
stdin and stdout. The Windows runtime binds logical file 3 to
`model.ilm` in the current working directory and logical file 4 to
`output.ilm`. Initialization and export require an **absent** output
file. Training changes `model.ilm` in place. Use a fresh, private
working directory per model and keep a separate backup.

```sh
cd "$work"
printf 'i 32 4 64 2 32 256 42\n' > init.req
printf 't 1 25 20000 8\nabcabcabc' > train.req
printf 'e 1 8\nabcabcabc' > eval.req
printf 'g 1 8\na' > generate.req
printf 'b\n' > export.req
./decoder.exe < init.req
mv output.ilm model.ilm
./decoder.exe < eval.req
./decoder.exe < train.req > first.loss
./decoder.exe < train.req > second.loss
./decoder.exe < eval.req
./decoder.exe < generate.req > generated
printf 'bcabcabc' | cmp - generated
./decoder.exe < export.req
mv model.ilm trained-fp32.ilm
mv output.ilm model.ilm
./decoder.exe < generate.req > compact
cmp generated compact
```

The first execution creates a 139,264-byte FP32 checkpoint. Two separate
25-step requests resume from the stored step count. The expected
continuation after training on this repetitive pattern is `bcabcabc`.
The 90,112-byte BF16 export is for CPU inference only. Restore the FP32
file before further training.

## Legacy Llama inference

Use the same input filename for a trusted [legacy FP32 Llama
checkpoint](../../stdlib/llm/llama.md). The example runs the synthetic
two-layer test fixture in a different directory.

```sh
mkdir llama-test
cd llama-test
../fixture.exe < /dev/null > model.ilm
printf '\001\003\000\000\000\000\000\000\000\001\000\000\000' > request
../llama.exe < request > tokens
printf '2\n3\n0\n' | cmp - tokens
```

## Memory and storage

- The runtime reserves a fixed stdin address range and commits 64 KiB
  blocks as it reads up to 1 GiB. The compiler's buffered output is
  limited to 1 MiB including headers. The checkpoint path uses separate
  64-bit file offsets. It supports files above four GiB.
- The tensor arena places a file view before anonymous scratch space.
  Mapped bytes cover the largest whole multiple of 64 KiB. The final
  partial block shares an allocation with scratch. Training writes the
  tail back and flushes the mapped prefix and file before publishing
  stdout. Do not resize, move, or replace files while the process runs.
- Read-only requests use a private copy-on-write view. Windows can charge
  the entire view against the system commit limit even though only
  changed pages require private physical copies. Allow enough RAM,
  paging file capacity, disk space and contiguous virtual address space.
  Kernel limits and memory pressure can reject a valid model shape.
- A failed request can leave partial file writes even when stdout is
  empty. Check exit status, discard incomplete output and restore a
  known good checkpoint after an interrupted training run.

## Optional OpenCL projections

The hybrid decoder uses the [Windows adapter](windows-device.insi) and [native PE
linker](windows-gpu.insi) with the [same tiling and SPIR-V
kernel](../gpu/README.md) as Linux. This experimental path needs a
64-bit Windows OpenCL driver that accepts SPIR-V through
`clCreateProgramWithIL`. The host looks for `OpenCL.dll` in the system
directory on first use. It queries up to 32 platforms for a compatible
little-endian 64-bit GPU. It keeps the context, queue and kernel alive
between products in one process. Device buffers are released after
each tile. A pitched rectangular read transfers partial output rows
directly into the result tensor.

Run these commands from the repository root in Git Bash after the
server build above. The adapter must be the **first** source file.
Use only trusted executables built from the matching server source.

```sh
cat stdlib/native/{binary,io}.insi compiler/gpu/product.insi \
    compiler/server/windows-gpu.insi > "$work/link.insi"
cat compiler/server/windows-device.insi stdlib/native/io.insi \
    compiler/gpu/check.insi > "$work/check.insi"
cat compiler/server/windows-device.insi stdlib/native/{io,binary}.insi \
    stdlib/llm/serial.insi compiler/gpu/{matvec,tiles}.insi \
    stdlib/llm/{transformer,backward,checkpoint}.insi \
    examples/llm/decoder.insi > "$work/train-gpu.insi"
cat compiler/server/windows-device.insi stdlib/native/{io,binary}.insi \
    stdlib/math/{decay,scientific}.insi compiler/gpu/{matvec,tiles}.insi \
    stdlib/llm/llama.insi examples/llm/llama.insi > "$work/llama-gpu.insi"
cd "$work"
./insic-server.exe < link.insi > link.exe
for name in check train-gpu llama-gpu
do
    ./insic-server.exe < "$name.insi" > "$name-static.exe"
    ./link.exe < "$name-static.exe" > "$name.exe"
done
printf 1234 > host.req
./check.exe < host.req
./check.exe < /dev/null
```

The first check prints `Linked host ready` without opening the driver.
The second requires a physical GPU and checks numerical results for
both packed and strided output. Exit code 4 indicates an unavailable
loader, missing entry point or incompatible GPU, 5–6 a context or
program error, and 7–9 a buffer or dispatch failure. No CPU fallback
is selected implicitly. Hardware accuracy and throughput remain
unverified.

Use `train-gpu.exe` with **FP32** checkpoints for training or
generation and `llama-gpu.exe` for legacy FP32 inference. In this hybrid build
the host worker executes the reverse pass on CPU. Use the
[GPU trainer](../gpu/opencl-training.md) for device gradients and
the CPU decoder for BF16 inference.
