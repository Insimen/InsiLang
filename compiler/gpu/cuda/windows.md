# Windows x64 CUDA Driver linker

The [InsiLang PE linker](windows.insi) embeds the [generated kernel](kernel.insi)
and connects the [accelerator entry](stub.insi) to the 64-bit NVIDIA
driver. Direct communication requires compatible GPUs and driver support
for peer access in both directions.

## Build and check the bridge

Start with the [Windows server build](../../server/windows.md#build-and-reproduce-on-windows).
Continue in Git Bash from the repository root using the same working
directory. Preserve binary data and the trailing NUL in the module.

```sh
set -euo pipefail
src=compiler/gpu/cuda
cat stdlib/native/{binary,io}.insi "$src"/{imports,windows}.insi > "$work/cuda-link.insi"
cat stdlib/native/io.insi "$src"/{kernel,emit-kernel}.insi > "$work/emit.insi"
cat "$src/stub.insi" stdlib/native/io.insi "$src/windows-check.insi" > "$work/check.insi"
"$work/insic-server.exe" < "$work/cuda-link.insi" > "$work/cuda-link.exe"
"$work/insic-server.exe" < "$work/emit.insi" > "$work/emit.exe"
"$work/insic-server.exe" < "$work/check.insi" > "$work/check-static.exe"
"$work/emit.exe" < /dev/null > "$work/kernel.ptx"
cat "$work/kernel.ptx" "$work/check-static.exe" > "$work/link-input"
"$work/cuda-link.exe" < "$work/link-input" > "$work/check.exe"
"$work/check.exe" < /dev/null
printf x > "$work/invalid"
status=0
"$work/check.exe" < "$work/invalid" > "$work/unexpected" || status=$?
test "$status" = 2
test ! -s "$work/unexpected"
```

The first invocation prints `Windows CUDA bridge checked`. It verifies
the four pointer queries, including the change in the tensor base after
allocation. The second invokes an invalid function ID. Both checks run
before driver loading. Device execution, numerical accuracy, peer
communication and throughput require separate hardware tests.

## Train with two devices

Continue in Git Bash. The server executable must have `stub.insi` first.
Use a fresh working directory for the writable checkpoint.

```sh
cat "$src/stub.insi" stdlib/native/{io,binary}.insi \
    stdlib/llm/{transformer,resident,checkpoint,replica}.insi \
    "$src/driver.insi" examples/llm/resident.insi > "$work/trainer.insi"
"$work/insic-server.exe" < "$work/trainer.insi" > "$work/trainer.exe"
cat "$work/kernel.ptx" "$work/trainer.exe" > "$work/trainer-input"
"$work/cuda-link.exe" < "$work/trainer-input" > "$work/resident.exe"
(
    cd "$(mktemp -d)"
    printf 'i 32 4 64 2 32 256 42\n' > init.req
    "$work/decoder.exe" < init.req
    cp output.ilm model.ilm
    printf 'r 2 0 1 20000 8\nabcabcabcbcabcabca' > peer.req
    "$work/resident.exe" < peer.req
    printf 'e 1 8\nabcabcabc' > eval.req
    "$work/decoder.exe" < eval.req
    pwd
)
```

See the [request format and hardware limits](README.md#run-a-two-device-smoke-test).
The output is a PE32+ command with the same model file conventions as the
[Windows server](../../server/windows.md#train-resume-and-generate).
The standalone kernel file is only required at link time.

## ABI and lifetime

The linker retains the fixed import RVA, extends the KERNEL32 import
table and places the code and device module in the read-only executable
section. Linking adds 2,048 bytes plus the module length rounded up to
a 512-byte boundary. The module, including the terminating NUL, must fit
in 65,536 bytes. The entire output must fit the 1 MiB compiler buffer.
Only link trusted inputs built from the same source revision.

`accelerator(id)` returns a 64-bit pointer for four indices.

| ID | Pointer |
| ---: | --- |
| 0 | Scalar scratch slot zero |
| −1 | Current tensor base, zero before allocation |
| −2 | Embedded module |
| −3 | NUL-terminated kernel name |

The first positive call uses `LoadLibraryExA` with
`LOAD_LIBRARY_SEARCH_SYSTEM32` and resolves the [driver exports](imports.insi)
once. A missing DLL or entry point exits with code 4. There is no
automatic CPU fallback. The process retains the library and function
table until exit.

IDs 1–21 read up to eleven integer or pointer arguments from scratch
slots 1024–1034 and return a zero-extended `CUresult`. Win64 passes
the first four through RCX, RDX, R8 and R9. The remaining arguments
follow the 32-byte home area on the aligned stack. Only the native host
implementation should populate this call frame. Keep the pointed-to
data live for as long as the driver requires it.
