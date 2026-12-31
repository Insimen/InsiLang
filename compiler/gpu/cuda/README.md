# Resident CUDA training with direct peer access

This experimental backend trains the [causal
Transformer](../../../stdlib/llm/README.md) from an FP32 ILM1 checkpoint on one to
eight NVIDIA GPUs on one host. Each GPU keeps a full model replica, its training
window, and reusable scratch space. It reads peer activations and derivatives directly
from device memory. The CPU handles orchestration, token indices, scalar launch
parameters, the initial upload, and final checkpoint and loss I/O. The backend writes
no intermediate model or gradient files.

The implementation, [device code generator](kernel.insi), [scheduler](../../../stdlib/llm/resident.insi),
[driver calls](driver.insi) and native linkers are InsiLang. The generated
[PTX module](kernel.md) is embedded in the executable. The NVIDIA driver
compiles it on the target machine. No separate CUDA toolkit, framework
or language runtime is required to run the trainer.

## Compatibility

| Target | Required support |
| --- | --- |
| Linux x86-64 | Standard x86-64 ELF loader and NVIDIA `libcuda.so.1` |
| Linux ARM64 | Standard AArch64 ELF loader, compatible page size and NVIDIA `libcuda.so.1` |
| Windows x64 | [PE build](windows.md) and system NVIDIA driver with peer support for the selected devices |

Use matching compute capabilities of at least 7.0, unified addressing
and a driver accepting PTX 7.0. Multi-GPU runs require a fully connected
set of devices. The command checks peer accessibility and the P2P access
attribute in **both directions for every pair**, enables those mappings
and fails if any requirement is missing. The driver determines the
physical route. This build provides no CPU transport fallback, inter-host
RDMA, model sharding, tensor parallelism or pipeline parallelism.

[Metal](../metal.md) on Apple Silicon and iOS and [OpenCL](../arm.md)
on Android use the separate host-staged protocol. A device with a single
GPU cannot perform multi-GPU transfers. WebAssembly has no native CUDA
driver entry. This backend has no physical GPU or production-scale
throughput validation yet.

## Build on Linux

Start at the repository root in Bash. Follow the [Linux x64 server build](../../server/README.md#build-from-the-linux-seed)
or [Linux ARM64 server build](../../server/arm64.md#build-the-compiler-and-models).
Keep the same shell and its private `$work` directory. On ARM64 the
compiler emits a raw core that the host packager wraps as an ELF command.

```sh
set -euo pipefail
src=compiler/gpu/cuda
cat stdlib/native/io.insi "$src"/{kernel,emit-kernel}.insi > "$work/emit.insi"
cat stdlib/native/{binary,io}.insi compiler/gpu/{elf,host}.insi \
    "$src"/{imports,linux}.insi > "$work/cuda-link.insi"
cat "$src/stub.insi" stdlib/native/{io,binary}.insi \
    stdlib/llm/{transformer,resident,checkpoint,replica}.insi \
    "$src/driver.insi" examples/llm/resident.insi > "$work/trainer.insi"
for name in emit cuda-link trainer; do
    case "$(uname -m)" in
        x86_64) "$server" < "$work/$name.insi" > "$work/$name" ;;
        aarch64)
            "$work/core-server" < "$work/$name.insi" > "$work/$name.raw"
            { printf l; cat "$work/$name.raw"; } | "$work/host" > "$work/$name" ;;
        *) exit 1 ;;
    esac
    chmod 700 "$work/$name"
done
"$work/emit" < /dev/null > "$work/resident.ptx"
cat "$work/resident.ptx" "$work/trainer" | "$work/cuda-link" > "$work/resident"
chmod 700 "$work/resident"
wc -c "$work/resident"
```

Keep the NUL at the end of the kernel image. The linker expects the
adapter as the first function. On both Linux x86-64 and ARM64, the
matching compiler supplies a versioned declaration offset in reserved
header padding; the linker bounds-checks that offset and verifies the
stub before patching. The known legacy x64 fixed layout is accepted only
with zeroed metadata and its exact stub signature. Rebuild older ARM64
cores with the matching compiler instead of using a stale linker offset. Feed it trusted compiler output only. Use the server profile
for the linker because combined inputs can exceed 65,536 bytes. The
Linux x64, Linux ARM64 and Windows x64 commands built from this revision
occupy 56,213, 72,952 and 56,832 bytes respectively.

## Run a two-device smoke test

Build the [decoder](../../../stdlib/llm/README.md) first and set `decoder`
to its absolute path. Work on a private copy with one writer. Always
keep the original checkpoint available for recovery.

```sh
printf 'i 32 4 64 2 32 256 42\n' | "$decoder" 4>"$work/seed.ilm"
cp "$work/seed.ilm" "$work/run.ilm"
printf 'r 2 0 1 20000 8\nabcabcabcbcabcabca' |
    "$work/resident" 3<>"$work/run.ilm"
printf 'e 1 8\nabcabcabc' | "$decoder" 3<"$work/run.ilm"
printf 'e 1 8\nbcabcabca' | "$decoder" 3<"$work/run.ilm"
```

On Windows, [build the PE command](windows.md) and put the writable
copy in `model.ilm` in its working directory. Supply the same binary
request on stdin. Keep a backup outside that directory.

The header is `r WORLD FIRST STEPS RATE T` followed by LF. Append one
or more complete groups without separators or trailing whitespace.

| Field | Meaning |
| --- | --- |
| WORLD | 1–8 GPUs. One GPU uses local memory only. |
| FIRST | First zero-based visible device ordinal. Select consecutive ordinals with FIRST + WORLD ≤ 256. |
| STEPS | Positive update count. STEPS × WORLD ≤ 32,768. |
| RATE | Positive learning rate in millionths, at most 1,000,000. |
| T | Positions per window, between 1 and the checkpoint context length. |
| Group | WORLD windows in device order. Each contains T + 1 token IDs, one byte each for vocabularies ≤ 256, otherwise unsigned little-endian 32-bit IDs. |

Input is bounded by the server's 1 GiB request limit. To resume, keep
the same group sequence. The next group is the completed step count
modulo the number of groups. Output contains the pre-update mean loss
in millionths, one line per step for rank zero, then all steps for
rank one, and so on. The command checks loss values and device weight
status before marking the checkpoint dirty. An interrupted save can
leave an unusable file. Discard it and restore the backup.

## Device memory and synchronization

1. Allocate one contiguous device arena per rank. Upload the checkpoint
   once to rank zero. The remaining ranks read that copy via peer mappings.
2. Compute forward activations and cross-entropy on each GPU. Keep layer
   inputs, replay the internal activations for each layer during the
   reverse pass and recompute masked attention in bounded query strips.
3. Compute input derivatives with the original weights. Record an event
   in every context and enqueue cross-device waits before any peer reads.
4. For each source rank in order, fetch its input X and output derivative
   dY into reusable local scratch and accumulate
   `W += (-rate / (WORLD × T)) × transpose(dY) × X` on every GPU.
   Local pairs skip the copy. The fused operation avoids a second
   model-sized gradient buffer. Embedding updates consume peer values
   directly. A second event barrier protects source storage before reuse.
5. After the last update, scan each device's weights for NaN or infinity.
   Synchronize all contexts, download each loss history with its status
   word, then download rank zero's weights once. Context destruction
   releases the allocations. Device errors terminate the command.

There are no host copies of intermediate activation or gradient payloads.
The host still issues kernel launches and submits event dependencies.
Driver scheduling can block. Floating-point results can vary with device,
driver and summation order. The algorithm repeats outer products on all
replicas. Its communication and event counts grow quadratically with
device count.

For width D, head width H, feed-forward width F, vocabulary V, layers L
and step count S, let Q = min(T, floor(4,194,304 / T)). Add the following
FP32 lanes to the size of one checkpoint **on every device**.

```text
(L + 15)TD + 2TF + TV + T + S
+ max(7TH + 3TQ + T, T(D + max(D,F,V)), 2T(D + 1))
```

For D = 2,048, 16 heads, F = 8,192, L = 22, V = 256, context 128,
T = 4 and S = 1, this is 4,434,432,000 checkpoint bytes plus 1,642,516
bytes per GPU. Longer windows can require much more scratch. Include
driver allocations, contexts, the host mapping of the full checkpoint,
input and output buffers in capacity planning. The host's extra mapped
tensor space is one FP32 word plus S FP32 values.

## What has been checked

The [Linux workflow](../../../.github/workflows/peer.yml) builds both ELF
targets. An isolated ABI fixture exercises all 21 imports. On Linux x64
the [test driver](../../server/tests/peer-driver.insi) uses a separate
CPU arena per rank and the [reference operations](../../server/tests/peer-ops.insi).
It checks transfer sizes, peer access, event order, replica agreement,
resume behavior and rejection before file changes. It compares every
weight of a two-rank step against the mean of two independent CPU SGD
workers with absolute tolerance 0.000001. The [Windows workflow](../../../.github/workflows/native.yml)
builds the trainer and checks bridge addresses without loading a GPU driver.
These fixtures are excluded from the trainer.

A CPU reference experiment used the 1,108,606,976-parameter shape above
with two windows, `Insi!` and `Lang!`, and RATE = 10. After one step the
independent decoder measured loss changes from 5.496555 to 5.460542 and
6.445534 to 6.407231. This exercised the layout and arithmetic with
host-backed replicas before the final device status scan was added.
It does not measure physical GPU speed, P2P bandwidth or model quality.
Before relying on hardware, compare a small run with independent workers,
check device traces for direct loads and measure memory and throughput
on the target interconnect.
