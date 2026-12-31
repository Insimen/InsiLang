# Native server compilers

Choose a native server compiler for [Transformer training and
generation](../../stdlib/llm/README.md) or [legacy FP32 Llama
inference](../../stdlib/llm/llama.md). All builds use the same model and checkpoint
sources. Commands accept up to 1 GiB from stdin; checkpoints have separate 64-bit
lengths.

| Build guide | Model storage | CPU workers | Optional FP32 training |
| --- | --- | ---: | --- |
| [Linux x86-64](#build-from-the-linux-seed) | FD 3 and FD 4 | 1–16 | [OpenCL](../gpu/opencl-training.md#build-on-linux-x86-64) |
| [Windows x64](windows.md) | `model.ilm` and `output.ilm` | 1 | [OpenCL](../gpu/opencl-training.md#build-on-windows-x64) |
| [Linux ARM64](arm64.md) | FD 3 and FD 4 | 1 | [OpenCL library](../gpu/arm.md) |
| [macOS Apple Silicon](arm64.md) | FD 3 and FD 4 | 1 | [Metal](../gpu/metal.md) |
| [Android ARM64](arm64.md#android-and-ios-applications) | Caller buffers or an authorized shell | 1 | [OpenCL library](../gpu/arm.md) |
| [iOS ARM64](arm64.md#android-and-ios-applications) | Caller buffers | 1 | [Metal](../gpu/metal.md) |

The [FP32 GPU build](../../stdlib/llm/gpu-training.md) runs backpropagation
and SGD on Metal or OpenCL. Each process schedules one device and uses
host memory for weights, scratch and packet transport.

The [resident CUDA trainer](../gpu/cuda/README.md) is a separate build
for Linux x86-64, Linux ARM64 and Windows x64. It loads the NVIDIA driver
and uses direct peer memory on compatible multi-GPU systems.

The mobile builds are integration libraries. CI exercises their shared
buffer entry on ARM64 Linux and macOS. Physical phone tests are pending.
The rest of this page documents Linux x86-64.

## Linux x86-64

This optional profile uses the same InsiLang frontend as the portable
targets. It emits ELF executables with SSE2 arithmetic, direct Linux
system calls, file-backed tensors and shared-memory CPU workers.
There is no dependency on an external language runtime or assembler.
The optional [GPU linker](../gpu/README.md) needs an OpenCL driver.

## Build from the Linux seed

Run these commands in Bash at the repository root on Linux x86-64.
Use a trusted checkout and a filesystem that permits execution.
Keep the shell and its variables for the [LLM examples](../../stdlib/llm/README.md).

```sh
set -euo pipefail
umask 077
work=$(mktemp -d)
ic="$work/insic-linux-x64"
xxd -r -p compiler/seeds/insic-linux-x64.hex > "$ic"
grep '  insic-linux-x64$' compiler/seeds/SHA256SUMS | (cd "$work" && sha256sum --check)
chmod 700 "$ic"
bash compiler/server/build-source --wide linux-x64 "$ic" > "$work/server.insi"
server="$work/insic-server"
bash compiler/server/build-cross linux-x64 "$ic" > "$server"
chmod 700 "$server"
"$server" < "$work/server.insi" > "$work/server2"
cmp "$server" "$work/server2"
```

The source assembler builds two InsiLang packing passes from the verified seed.
Each original and packed module remains limited to 65,536 bytes. The default
assembler also limits the combined source to 65,536 bytes; the explicit
`--wide` mode allows a combined source up to 1 MiB. Neither changes the portable
compiler's input limit. Output is published only after every module passes
admission.

The `build-cross TARGET VERIFIED_HOST_COMPILER` driver produces a runnable
compiler for the current build host, even when its chosen output target is
different. It does not execute foreign target binaries. It withholds the
executable until the assembled source, bootstrap and a smoke compilation
all pass. On ARM64 it uses the native packager; on macOS it links an object
with the installed SDK.

The portable seed builds a portable-runtime cross-compiler from the fixed,
SHA-256-checked [bootstrap sources](bootstrap/README.md). Compiling the same
snapshot again with the cross-compiler produces a native-runtime compiler.
Only the latter accepts the wider current source. The resulting server reproduces its own compiler bytes.
The wide mode raises the aggregate source assembly bound, not the compiler's
function, type, code, or relocation capacity. New source syntax must be
understood by the preceding bootstrap stage.

On Linux x86-64, run `compiler/server/test-cross "$ic"` for direct driver
verification and `compiler/server/test-wide-source "$ic"` for snapshot
tests. Both cover all three target sources, including inputs above 65,536
bytes; the driver test compiles additional real declarations and checks
self-reproduction. The [target instructions](../targets/README.md) describe bootstrapping
the portable seed itself.

## Limits and resource management

| Resource | Server profile |
| --- | --- |
| stdin, including source | Up to 1 GiB, buffered to EOF. Anonymous mappings start at 64 KiB and grow on demand. |
| Tensor address space | One nonempty arena per process. File length and additional storage must each be strictly below 16 TiB. Actual limits depend on the OS and hardware. |
| Loop bounds | Scalar folds can end at 2,147,483,647. Materialized vectors still hold 1–256 elements. |
| Standard buffered output | Up to 1 MiB, including compiler output. Use `dump` for large tensor streams. |
| CPU team size | 1–16 processes including the caller. |
| Functions and scratch | 512 top-level declarations and 65,536 scalar scratch slots, separate from tensors. |

The general [native language rules](../native.md) still apply except
where listed here. The server profile retains stack checks and drops the
portable call counter. Programs can run indefinitely. Use trusted code,
external resource limits and timeouts. The Linux kernel must support
`MAP_FIXED_NOREPLACE` and allow the required mappings. Parallel programs
also need permission to fork. A mapped file can exceed RAM, but active
pages consume memory and paging can dominate execution time.

## Server primitives

All extension arguments use the scalar calling convention. The frontend
checks arity and rejects view arguments. FP64 values travel in scalar
words. Use floating-point operations on these words and normal integer
arithmetic on indices and counts. A lane is four bytes. A failed runtime
check normally exits with status 2. Already written data and shared memory
changes are visible even if buffered stdout is withheld.

| Call | Contract |
| --- | --- |
| `arena(n)` | Allocate a zero-filled shared region of n FP32 lanes starting at index zero. |
| `rsskb(0)` | Linux x86-64 server only. Measure this process's peak resident set in KiB; return -1 if unavailable. |
| `mapf(extra, mode)` | Map FD 3 followed by extra shared zero-filled lanes. Return the file length in lanes. Mode 0 uses private file pages with a copied partial last page. Mode 1 writes through a shared mapping and needs a writable, 4 KiB aligned file. |
| `fsize(fd)`, `pread(fd, offset, slot, bytes)` | Get the file size in bytes or read exactly the requested bytes into scalar scratch starting at slot. The offset is measured in bytes. |
| `dump(fd, start, count)` | Write a contiguous range of lanes, handling short writes. Check exit status and discard partial output after failure. |
| `raw(i)`, `poke(i, x)` | Read a signed 32-bit word or store the low 32 bits. |
| `real(x)`, `trunc(x)` | Convert a signed integer to binary64 or truncate binary64 toward zero to a signed integer. |
| `fadd`, `fsub`, `fmul`, `fdiv`, `fgt` | Arithmetic and greater-than on two binary64 values. The comparison returns an integer. |
| `fsqrt(x)`, `flog(x)`, `fexp(x)` | Square root, natural logarithm and exponential. Transcendentals use x87 with a binary64 result. |
| `ld(i)`, `st(i, x)` | Load FP32 as FP64 or store FP64 rounded to FP32. The store returns the original argument. |
| `fdot(a, b, n)` | Dot product of n FP32 pairs with four FP64 accumulation lanes and a scalar tail. |
| `axpy(dst, src, n, k)` | FP32 update of dst by adding k times src. Exact aliasing is supported. Partial overlap fails. |
| `fzero(i, n)` | Clear n adjacent lanes. |
| `randf(i, n, seed, scale)` | Fill n lanes with scaled deterministic initialization values. Pass the returned state to the next chunk. Seeds 0 and 2³² are equivalent. The generator repeats after 2³² samples. |
| `bpack(dst, src, n)` | Round n FP32 values to BF16, nearest with ties to even. Output occupies n/2 disjoint lanes. |
| `bdot(w, x, n)` | Multiply n packed BF16 values by FP32 inputs, expanding in registers and accumulating in FP64. Both BF16 operations require a positive multiple of four elements. |
| `aload(i)` | Acquire-load one aligned signed 32-bit word in the checked shared arena (Linux x86-64 server). |
| `astore(i, value)` | Release-store a checked signed 32-bit word, returning the stored value. |
| `axchg(i, value)` | Atomically exchange a checked signed 32-bit word, returning its previous signed value. |
| `acas(i, expected, desired)` | Atomically compare and exchange a checked signed 32-bit word, returning the previous value whether or not it matched. |
| `launch(p)`, `join(id)` | Start a team and return worker IDs 0 through p−1. Each process must join with its own ID. Children exit at join. The original process waits for all children and propagates failure. |
| `gpumat(out, w, x, rows, width, batch)` | [OpenCL FP32 tensor operation](../gpu/opencl-training.md#operation-encoding) after linking. An unlinked call fails. |

Only the shared parts of the arena communicate worker results. Scalar
scratch, stack and standard output buffers are private after fork.
Assign disjoint writes and join before consuming another worker's result.
For communication during a team, the Linux x86-64 server additionally
supports checked 32-bit atomic words. Exchanges and compare-exchanges use
locked operations; aligned loads acquire and aligned stores release published writes on x86-64.
Every index must be inside the initialized arena, and exchange operands
must fit signed 32 bits, even when the expected value does not match.
Do not mix ordinary writes or floating-point access with atomic control
words. This does not make arbitrary shared access thread safe. See
[bounded worker channels](../../stdlib/compute/channel.md) for a restricted
single-producer/single-consumer protocol. Portable, Windows and ARM64
server profiles do not supply these four primitives.
Nested teams are rejected. Never fork after initializing the GPU driver.
Do not resize a file while it is mapped. External faults such as truncation,
disk exhaustion or the OS killing a process can interrupt a program.

## Native process memory

The Linux x86-64 **server** compiler exposes `rsskb(0)`. It queries the
kernel's `getrusage(RUSAGE_SELF)` interface directly using a private 144-byte
stack buffer and reads its signed 64-bit `ru_maxrss` field. It returns the
kernel-reported high-water resident set in KiB (1,024 bytes), including zero
if the kernel reports zero. Every nonzero reserved argument returns -1
without a query; a failing kernel call or negative reading also returns -1.
The caller must handle this value before converting units or computing a
percentage.

This is actual process RSS accounting, not allocated virtual bytes, current
RSS, WASM linear memory, GPU memory, or a sum over child workers. It can
include accounting inherited across process execution and shared resident
pages; RSS is not uniquely owned physical memory. Kernel accounting can
lag individual touches, and the peak can increase after a reading. The
measurement is read-only and does not accept a process ID; it opens no file,
touches no application arena, and grants no measurement of other processes.

Portable Linux x86-64, all ARM64 targets, Windows, macOS, iOS, Android and
WASI do not provide this primitive. On those targets an unresolved call
is a compile-time unknown-name error, not a zero-valued measurement.
Use the native server compiler built from the current source above;
frozen bootstrap seeds do not contain this primitive.

To exercise bounded touched pages, using the current Linux x86-64 server
compiler:

```sh
cat stdlib/native/io.insi compiler/server/tests/rss-self.insi |
    "$server" > "$work/rss-self"
chmod 700 "$work/rss-self"
"$work/rss-self" </dev/null
printf '\001' | "$work/rss-self"
printf '\000' | "$work/rss-self"
```

Each line reports peak before mapping, peak after reserving a 16 MiB
virtual arena, peak after touching the selected MiB count, verified page
stride writes, and two invalid-argument results. The default touches
16 MiB; a one-byte stdin value in 0..16 selects fewer writes. The test
checks monotonic readings, readback and refusal; no fixed RSS value is
required because the host determines accounting. A host-side check may
compare the final reading to the process's peak at exit from `wait4`;
the later value can be greater, and must not be treated as a simultaneous
measurement.

## Checks

The [native workflow](../../.github/workflows/native.yml) checks compiler
reproduction, a padded source, a 1 MiB plus one byte signed dot product,
worker failure, numerical domains, BF16 rounding, model training and
inference. To repeat the larger input boundary test locally, allow over
one GiB of free memory.

```sh
cat stdlib/native/io.insi stdlib/llm/parallel.insi compiler/server/tests/scale.insi |
    "$server" > "$work/scale"
chmod 700 "$work/scale"
head -c 1073741824 /dev/zero | tr '\000' '\200' | "$work/scale"
```

The expected sum is 17,592,186,044,416. One additional byte fails with
status 2. This limit applies to stdin. Checkpoint mapping uses separate
64-bit offsets.

Use `compiler/server/build-packagers --device VERIFIED_HOST_COMPILER OUTPUT_DIRECTORY` for the two bounded wide host device verification tools, `build-check` and `build-probe`. Their fixture input limits do not change the portable device compiler source limit. See [device verification](../device/ios-check.md).
