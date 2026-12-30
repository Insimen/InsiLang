# Synchronous data parallel training

The [distributed driver](../../examples/llm/distributed.insi) runs one
local SGD step per rank. A **rank** is a worker with a unique integer
index, a private writable copy of the current FP32 checkpoint and its
own token window. Assign one GPU process per device. Ranks on separate
machines can exchange binary packets through pipes, a shared filesystem
or a trusted application transport. Each host needs room for one full
replica and its [activation workspace](recompute.md). For short windows
[gradient factors](factors.md) can greatly reduce worker traffic.

The [reducer](distributed.insi) starts with rank zero's local result.
It incorporates each other rank's updated weights one tile at a time,
in ascending rank order. The result is an ordinary [ILM1 checkpoint](README.md#checkpoint-layout)
with the step count advanced **once**. Distribute that file to all
workers before starting another step. The host is responsible for
launching workers, choosing their devices and windows, transporting the
packets and waiting for completion. This implementation uses explicit
synchronization between steps. It has no device discovery service,
peer-to-peer memory transport, model sharding or optimizer state.

All ranks use the same base weights W, number of training positions T
and learning rate η. Each local update is Wᵢ = W − ηgᵢ, where gᵢ is
the mean gradient for its own window. Their mean is W − η times the
mean of those gradients. This equivalence assumes one SGD step per
worker with equal T and holds up to floating-point rounding. Each
window has its own causal attention context. The local trainer uses
activation recomputation.

## Build

Use the matching [server compiler](../../compiler/server/README.md)
and the same sources as the trainable decoder. For Linux x86-64 CPU,
continue from the [small model build](README.md#train-a-small-model)
at the repository root.

```sh
cat stdlib/native/{io,binary}.insi \
    stdlib/llm/{parallel,transformer,backward,checkpoint,replica,distributed,distributed-cpu}.insi \
    examples/llm/distributed.insi | "$server" > "$work/distributed"
chmod 700 "$work/distributed"
distributed="$work/distributed"
```

On Windows x64 and ARM64 CPU builds insert `stdlib/llm/serial.insi`
immediately before `parallel.insi`. For GPU builds follow the platform's
[GPU decoder build](../../compiler/gpu/README.md). Keep its trainer
sources and linker. Replace the final `examples/llm/decoder.insi` with
these four files in order.

1. `stdlib/llm/replica.insi`
2. `stdlib/llm/distributed.insi`
3. `stdlib/llm/distributed-gpu.insi`
4. `examples/llm/distributed.insi`

The [GPU reducer](distributed-gpu.insi) uses a matrix product of width
two to combine every pair of corresponding coefficients. The [CPU
reference](distributed-cpu.insi) uses a two-lane FP64 dot product and
rounds each result to FP32. Both store their two averaging coefficients
in FP32. The host checks metadata, packs data, tests finiteness and
handles checkpoint I/O. There is no implicit switch to CPU averaging.

## Run two ranks

Use Bash on Linux or macOS. Set `decoder` and `distributed` to absolute
executable paths and start in a private directory. The commands below
run two processes on the current machine. On separate hosts, copy the
same seed to each worker and run the corresponding worker command there.
A pair of processes on one default device can test the protocol but
cannot establish scaling across physical GPUs.

```sh
set -euo pipefail
round=$(mktemp -d)
cd "$round"
printf 'i 32 4 64 2 32 256 42\n' | "$decoder" 4> base.ilm
cp base.ilm rank0.ilm
cp base.ilm rank1.ilm
printf 't 17 0 0 2 20000 8\nabcabcabc' | "$distributed" 3<>rank0.ilm > loss0 &
first=$!
printf 't 17 0 1 2 20000 8\nbcabcabca' | "$distributed" 3<>rank1.ilm > loss1 &
second=$!
wait "$first"
wait "$second"
printf 'q\n' | "$distributed" 3<rank1.ilm
printf 'p 0\n' | "$distributed" 3<rank1.ilm 4> rank1.packet
{ printf 'r\n'; cat rank1.packet; } | "$distributed" 3<>rank0.ilm > state
grep -Fx complete state
mv rank0.ilm global.ilm
printf 'e 1 8\nabcabcabc' | "$decoder" 3<global.ilm
```

On the Linux x86-64 CPU build the two workers reported 6192049 and
5971049 millionths of a nat per token, the packet contained 135,256
bytes and the final evaluation on the first window was 5462101.
The next round starts with a private copy of `global.ilm` on each worker
and uses base step 1 in both requests.

For [Windows](../../compiler/server/windows.md), put each worker in a
separate directory with its copy named `model.ilm`. Requests use the same
binary stdin. The publisher writes `output.ilm` in its directory. Use a
fresh path each time and transfer that file unchanged. The reducer
updates rank zero's `model.ilm`. For [Android and iOS](../../compiler/server/arm64.md#android-and-ios-applications)
use a separate buffer per rank and set the workspace write flag only
for `t` and `r`. A `p` call needs 88 bytes of scratch and a separate
output buffer for one packet. An `r` call needs two FP32 lanes per
payload value plus two more for coefficients, up to 16 MiB + 8 bytes
beyond the model, in addition to the request and normal host workspace.

## Requests and packet order

Every ASCII line ends with LF. Send one request per invocation. Keep
the input checkpoint exclusively owned while updating it.

| Request | Input and effect |
| --- | --- |
| `t RUN STEP RANK WORLD RATE T` | Supply exactly T + 1 [tokens](README.md#request-format) after LF. Take one local step and print its pre-update loss in millionths of a nat. |
| `q` | Print three decimal fields. A worker reports its own rank, zero and total tile count. A partial aggregate reports the next expected rank, next tile and total tiles per rank. |
| `p TILE` | Read a nonzero worker rank. Export one packet on logical FD 4 and print its byte length. The worker stays unchanged. |
| `r` | Supply exactly one packet after LF. Update rank zero or the partial aggregate. Print `partial` or `complete`. |

Use a distinct RUN in 1–2,147,483,647 per training job. STEP must equal
the base checkpoint's completed step count. WORLD is 2–65,536 and
RANK is 0 through WORLD − 1. RATE is 1–1,000,000 in millionths. T is
1 through the model's context length. All ranks must agree on every
field except RANK and on the exact base file. Each worker can select
its own valid input window.

A worker output has magic `ILR1`. A partial aggregate has magic
`ILA1`. Only a complete aggregate returns to `ILM1`. The ordinary
decoder rejects both intermediate formats. Missing packets prevent
completion. Duplicate, stale, out-of-order, truncated or mismatched
packets fail before a write. Keep the original checkpoint and restore
it on an interrupted write, failed GPU dispatch or storage failure.
The dirty flag and file signatures cannot guarantee crash recovery.

## Memory, storage and transport

The model's 4 KiB header stays local. Every other byte, including final
padding, is covered once per sender. Each packet has an 88-byte header
followed by at most 8 MiB of FP32 lanes. Process every tile of rank 1,
then every tile of rank 2 and so on. A sender can publish directly into
a reducer pipe. The following Bash loop replaces the single-packet
commands above for a two-rank job of any supported size.

```sh
count=$(printf 'q\n' | "$distributed" 3<rank1.ilm | cut -d' ' -f3)
for ((tile=0; tile<count; ++tile))
do
    {
        printf 'r\n'
        printf 'p %s\n' "$tile" | "$distributed" 3<rank1.ilm 4>&1 >/dev/null
    } | "$distributed" 3<>rank0.ilm > state
    if ((tile + 1 == count))
    then
        grep -Fxq complete state
    else
        grep -Fxq partial state
    fi
done
```

The reducer maps its own result and only needs one incoming packet at
a time. The GPU processes at most 65,536 pairs per product. The memory
budget must also cover OS mappings, driver allocations and the runtime.
Each rank sends approximately one model's worth of data per step, and
the next round needs one copy of the completed model per worker. This
centralized reduction can be limited by bandwidth and process startup.

Packet fields use little-endian 32-bit words. Word 0 is `ILP1`. Words
1–9 match the ordinary model header. Words 10–13 record RUN, WORLD,
RATE and T. Words 14–17 hold the binary64 squared norm and lag-one
dot product of the original model payload. Words 18–19 identify the
sender rank and zero-based tile. Words 20–21 contain the signed 64-bit
sum of the payload's signed 32-bit words. A worker or partial aggregate
uses header words 10–19 for the same fields and cursor. The checks are
for accidental mismatches and can collide. Use a trusted transport and
verify base file identity independently before starting each round.

## Validation

The [small numerical check](../../compiler/server/tests/distributed.insi)
reads two completed local replicas and the final checkpoint concatenated
on logical FD 3. It checks every lane against the independent mean with
an absolute tolerance of 0.000001 and requires distinct local updates.
Only the test needs all three small files together.

A Linux x86-64 CPU test used the [1,108,606,976-parameter configuration](README.md#billion-parameter-test)
with seed 42 and two concurrent rank processes. The requests were
`t 81 0 0 2 10 4` followed by LF and `Insi!`, and `t 81 0 1 2 10 4`
followed by LF and `Lang!`. A pipe carried 529 packets, with no
intermediate packet files. The two pre-update losses were 5.496555
and 6.445535 nats per token. The merged 4,434,432,000-byte checkpoint
gave 5.460545 and 6.407232 on those same samples. The largest individual
reducer invocation reported 33,444 KiB peak RSS. Each training process
used about 4.13 GiB peak RSS. Those numbers exclude page cache and
other processes. This is a one-step CPU scale check with synthetic
data. It does not measure multi-GPU throughput or language quality.
