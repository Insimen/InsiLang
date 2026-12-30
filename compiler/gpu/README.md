# GPU training and matrix products

The [CUDA backend](cuda/README.md) keeps a device arena resident and reads directly
from peer GPUs for data-parallel training. It targets Linux x64, Linux ARM64, and
Windows x64. Hardware validation is still pending.

Choose [Metal on Apple Silicon or iOS](metal.md),
[OpenCL on Windows or Linux x64](opencl-training.md), or
[OpenCL libraries on Linux ARM64 or Android](arm.md).
The [FP32 trainer](../../stdlib/llm/gpu-training.md) shares its
[tile planner](tiles.insi) across devices. Use one host worker per
process. The standalone client below also supports matrix products.

## Linux x86-64 OpenCL

This experimental Linux x86-64 backend generates both the ELF host and its embedded SPIR-V 1.0 kernel in InsiLang. It needs the standard glibc loader, an OpenCL ICD loader exporting the 2.1 API in `libOpenCL.so.1`, and a little-endian 64-bit GPU driver accepting OpenCL SPIR-V through `clCreateProgramWithIL`. The client checks the first GPU on each of up to 32 platforms for address width, endianness and a nonempty IL version. The selected driver gets the final say when building the kernel. There is no CPU fallback.

## Build

Run in Bash at the repository root. Set `ic` to the native Linux x64 InsiLang compiler and `server` to the matching server compiler with the `gpumat` primitive. The standalone client needs only `ic`.

```sh
cat stdlib/native/{binary,io}.insi compiler/gpu/{product,elf,host,emit-client}.insi | "$ic" > build-gpu
cat stdlib/native/{binary,io}.insi compiler/gpu/{product,elf,host,link}.insi | "$server" > link-gpu
chmod +x build-gpu link-gpu
./build-gpu </dev/null > insi-gpu
chmod +x insi-gpu
```

Optional validation uses SPIRV-Tools. The second check compares the standalone module with the bytes sent to the driver.

```sh
cat stdlib/native/binary.insi compiler/gpu/{product,emit-kernel}.insi | "$ic" > make-spv
chmod +x make-spv
./make-spv </dev/null > product.spv
spirv-val --target-env opencl2.1 product.spv
dd if=insi-gpu bs=1 skip=2048 count="$(wc -c <product.spv)" status=none | cmp - product.spv
```

## Standalone protocol

The client accepts one binary request on stdin. All fields are little endian. Send three positive unsigned 32-bit integers `M, N, K`, followed by contiguous row-major FP32 matrices A of shape [M,K] and B of shape [N,K], then EOF. Stdout is the raw FP32 matrix C of shape [M,N] with no header. Each work item computes one dot product for `C[i,j] = sum(A[i,k] * B[j,k])` in FP32. Rounding can differ from CPU reductions. The global work size is [N,M].

Each matrix must fit within 2²⁸ elements (1 GiB) and the device allocation limits. The standalone host reuses the input storage for the result, mapping the larger of the combined input size and result size. The device holds three buffers. For the scalar case below, a successful run prints `1`.

```sh
printf '\001\000\000\000\001\000\000\000\001\000\000\000\000\000\200\077\000\000\200\077' > scalar.bin
./insi-gpu < scalar.bin > scalar.out && od -An -tf4 scalar.out
```

## Server integration

`gpumat(output, weights, input, rows, width, batch)` uses FP32 arena indices. Input is [batch,width], weights are [rows,width], and output is [batch,rows]. Use a writable output range. All three ranges and dimensions are checked before dispatch. The call blocks until readback and returns zero on success. Link only trusted server executables from this profile. The linker accepts server executables up to 1,036,288 bytes, leaving 12 KiB for the GPU bridge in the server output buffer. Model tensors and request data are separate. Unlinked calls trap.

The linker redirects the server primitive to an in-process OpenCL bridge. Submit calls serially from one process and avoid forking after GPU initialization. The bridge reuses its context, queue and built program until process exit. Each dispatch transfers fresh inputs and releases the three device buffers after readback.

```sh
cat stdlib/native/io.insi compiler/gpu/check.insi | "$server" > check-static
./link-gpu < check-static > check-gpu
chmod +x check-gpu
printf 1234 | ./check-gpu
./check-gpu </dev/null
```

The first check prints `Linked host ready`. The second requires hardware
and checks two consecutive non-square products and a strided readback
against exact values. One, two or three bytes on stdin test an
out-of-bounds output, a negative index and zero width respectively.
Lengths five, six and seven test a short pitch, a destination that
overflows only after accounting for row gaps, and an invalid pitch tag.
All six invalid requests should fail with status 1 before device selection.
Eight bytes exercise a valid rectangular transfer on its own. Nine
bytes deliberately raise a diagnostic after one successful GPU product
to test cleanup and error propagation.

To offload the Llama decoder's dense projections, substitute `tiles.insi`
and `matvec.insi` for the CPU parallel module. Set the request worker
byte to 1. Other decoder operations stay on CPU. Transfers and
synchronization can dominate small requests.

```sh
cat stdlib/native/{binary,io}.insi stdlib/math/{decay,scientific}.insi compiler/gpu/{tiles,matvec}.insi stdlib/llm/llama.insi examples/llm/llama.insi | "$server" > llama-static
./link-gpu < llama-static > llama-gpu
chmod +x llama-gpu
./llama-gpu 3<model.bin <request.bin
```

The [trainable decoder](../../stdlib/llm/README.md) uses this same backend
for forward and backward tensor operations and SGD. Use one host worker.
BF16 inference uses the CPU build. See the [OpenCL training guide](opencl-training.md)
for device selection, gradient exchange and additional tensor operations.

```sh
cat stdlib/native/{io,binary}.insi compiler/gpu/{tiles,matvec}.insi \
    stdlib/llm/{transformer,gpu-training,checkpoint}.insi examples/llm/decoder.insi |
    "$server" > decoder-static
./link-gpu < decoder-static > decoder-gpu
chmod 700 decoder-gpu
printf 'e 1 8\nabcabcabc' | ./decoder-gpu 3< "$work/train.ilm"
```

## Tiling and weight traffic

The [planner](tiles.insi) splits a projection along its weight rows
and token positions. Each of the three OpenCL buffers is limited to
16 MiB, or 48 MiB combined, excluding driver resources. For width K
and budget B = 4,194,304 FP32 elements, a tile has at most floor(B/K)
weight rows. For a tile of R rows, each dispatch handles up to
min(floor(B/K), floor(B/R)) consecutive tokens. Input strips may need
to be uploaded again for different weight tiles.

The [bridge](link.insi) uses `clEnqueueReadBufferRect` to place each
tile directly into the final output matrix. There is no extra host
staging buffer. For a partial row, `gpu_shape` stores the token count
in the low word of the last argument and 0x40000000 plus the destination
pitch in the high word. A zero high word selects contiguous output.
The bridge checks the pitch in lanes and the entire host span including
row gaps before calling the driver.

For either feed-forward projection in the [1.1B model](../../stdlib/llm/README.md#billion-parameter-test)
with **128 positions**, the plan changes as follows.

| Shape | Per-token dispatches | Batched dispatches | Scheduled weight bytes before | Scheduled weight bytes after |
| --- | ---: | ---: | ---: | ---: |
| 8,192 × 2,048 | 512 | 4 | 8 GiB | 64 MiB |
| 2,048 × 8,192 | 512 | 4 | 8 GiB | 64 MiB |

These counts describe scheduled uploads for one forward projection.
They exclude input and output traffic. Actual transfer costs and
throughput depend on the driver and device. A single-token request
has no inter-token reuse.

The following CPU-only test checks tile shapes, dispatch counts, weight
traffic and output placement. It uses the production planner and a
[reference implementation](../server/tests/gpu-tiles.insi) of the
transport. It also checks a 2,049 × 2,048 matrix above the tile limit
and short final strips on both axes. No OpenCL installation is required.

```sh
cat stdlib/native/io.insi compiler/gpu/tiles.insi compiler/server/tests/gpu-tiles.insi |
    "$server" > gpu-tiles
chmod 700 gpu-tiles
./gpu-tiles < /dev/null
```

Expect `GPU tile checks passed`.

## Diagnostics and verification

| GPU exit code | Meaning |
| --- | --- |
| 1 | Invalid dimensions, arena range or trailing bytes |
| 2 | Truncation or read error |
| 3 | Host mapping failed |
| 4 | No compatible GPU found |
| 5 | Context or queue creation failed |
| 6 | Driver rejected the module, build or kernel |
| 7 | Device buffer allocation failed |
| 8 | Kernel argument failed |
| 9 | Dispatch or blocking read failed |
| 10 | Output write failed |

The dynamic loader can fail before the program starts if the ICD loader is missing. The server also uses its own trap code 2. The module passed OpenCL 2.1 SPIR-V validation. The standalone and linked clients, including both decoders and the rectangular transfer check, reached the no-device diagnostic on Linux. [OpenCL CPU tests](opencl-training.md#verification) cover numerical output and distributed updates. Physical OpenCL GPU execution and throughput remain unverified.
