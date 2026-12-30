# Server builds for Linux ARM64, Apple Silicon, Android and iOS

The [ARM64 compiler](arm-runtime.insi) emits one position-independent
body per program. It includes the checked tensor operations, [Advanced
SIMD kernels](arm-numeric.insi) and a native buffer entry. The InsiLang
packagers add an ELF command for Linux or an authorized Android shell,
a macOS terminal entry, an Android shared library or an iOS device object.
All four targets accept the same model formats. Use one CPU worker on
these builds. The desktop commands also accept the Linux x86-64 server's
stdin protocol and file descriptors.

## Build the compiler and models

Use Bash at the repository root. The following commands start from the
trusted portable seed on Linux x86-64, Linux ARM64 or macOS Apple Silicon.
They build all four target formats on any of these three hosts. Keep
the generated files in the fresh working directory for later commands.

```sh
set -euo pipefail
umask 077
work=$(mktemp -d "$PWD/.arm-models.XXXXXXXX")
case "$(uname -s)-$(uname -m)" in
  Linux-x86_64) seed=insic-linux-x64 ;;
  Linux-aarch64) seed=insic-arm64 ;;
  Darwin-arm64) seed=insic-macos.o ;;
  *) exit 1 ;;
esac
xxd -r -p "compiler/seeds/$seed.hex" > "$work/$seed"
grep -F "  $seed" compiler/seeds/SHA256SUMS | (cd "$work" && shasum -a 256 -c -)
if test "$seed" = insic-macos.o
then
    sdk=$(xcrun --sdk macosx --show-sdk-path)
    version=$(xcrun --sdk macosx --show-sdk-version)
    xcrun ld -arch arm64 -platform_version macos 13.0 "$version" -syslibroot "$sdk" \
        -e _start "$work/$seed" -lSystem -o "$work/portable"
else
    cp "$work/$seed" "$work/portable"
fi
chmod 700 "$work/portable"
bash compiler/server/build-source arm64 "$work/portable" > "$work/core-server.insi"
bash compiler/server/build-packagers "$work/portable" "$work"
"$work/portable" < "$work/core-server.insi" > "$work/core-server.build"
if test "$seed" = insic-macos.o
then
    mv "$work/core-server.build" "$work/core-server.o"
    xcrun ld -arch arm64 -platform_version macos 13.0 "$version" -syslibroot "$sdk" \
        -e _start "$work/core-server.o" -lSystem -o "$work/core-server"
else
    mv "$work/core-server.build" "$work/core-server"
fi
chmod 700 "$work/core-server"
cat stdlib/native/{io,binary}.insi stdlib/llm/{serial,parallel,transformer,backward,checkpoint}.insi \
    examples/llm/decoder.insi > "$work/decoder.insi"
cat stdlib/native/{io,binary}.insi stdlib/math/{decay,scientific}.insi \
    stdlib/llm/{serial,parallel,llama}.insi examples/llm/llama.insi > "$work/llama.insi"
for name in core-server decoder llama
do
    "$work/core-server" < "$work/$name.insi" > "$work/$name.raw"
    mkdir -p "$work/$name-android"
    "$work/shared-host" < "$work/$name.raw" > "$work/$name-android/libinsi.so"
    { printf l; cat "$work/$name.raw"; } | "$work/host" > "$work/$name-linux"
    { printf m; cat "$work/$name.raw"; } | "$work/host" > "$work/$name-macos.o"
    { printf i; cat "$work/$name.raw"; } | "$work/host" > "$work/$name-ios.o"
    chmod 700 "$work/$name-linux"
done
```

Use the **raw body** as input to the packagers. Its first instruction is
the native buffer entry. A raw file alone lacks an OS executable header.
The packagers are bootstrapped with the host native server to accept bodies
larger than the portable 65,536-byte input bound. Their output remains bounded
by the server buffer; oversize output fails rather than returning a partial file.
The resulting server commands accept up to 1 GiB of input and keep
checkpoint files separate.

### Wider compiler sources

The default commands above retain the portable aggregate limit. For a larger
current server compiler source, assemble it with
`compiler/server/build-source --wide arm64 "$work/portable"`. An ordinary
portable compiler cannot consume the result once it exceeds 65,536 bytes.
On Linux x86-64, first build the native-runtime Linux compiler as described
in [the Linux guide](README.md#build-from-the-linux-seed). Compile the wide
ARM64 source with that native Linux compiler to obtain a Linux-hosted ARM64
cross-compiler.

On a matching ARM64 host, start with
`compiler/server/bootstrap-source arm64 > "$work/bootstrap.insi"`.
Compile that source using the portable compiler, link the output on macOS,
and run the resulting cross-compiler on the same snapshot to obtain an ARM64
raw body. Use the native packager from `build-packagers` to wrap that body
with the `l` (Linux) or `m` (macOS) prefix; link the macOS object as shown
below. The resulting native-runtime compiler accepts the wider current source
and emits a new raw body. Wrap that body in the same manner. The fixed
bootstrap does not depend on the current aggregate source fitting a portable
input buffer.

### Linux ARM64 and macOS

Continue on the matching host. On a Mac the linker resolves the platform
entry with the installed SDK. There is no compiler frontend from another
language in this build.

```sh
if test "$(uname -s)" = Darwin
then
    for name in core-server decoder llama
    do
        xcrun ld -arch arm64 -platform_version macos 13.0 "$version" -syslibroot "$sdk" \
            -e _start "$work/$name-macos.o" -lSystem -o "$work/$name-macos"
    done
    platform=macos
else
    test "$(uname -m)" = aarch64
    platform=linux
fi
"$work/core-server-$platform" < "$work/core-server.insi" > "$work/rebuilt.raw"
cmp "$work/rebuilt.raw" "$work/core-server.raw"
decoder="$work/decoder-$platform"
printf 'i 32 4 64 2 32 256 42\n' | "$decoder" 4> "$work/train.ilm"
printf 'r 1 50 20000 8\nabcabcabc' | "$decoder" 3<> "$work/train.ilm" > "$work/loss"
printf 'g 1 8\na' | "$decoder" 3< "$work/train.ilm"
```

Expect `bcabcabc`. See [training and checkpoint formats](../../stdlib/llm/README.md)
and [legacy Llama inference](../../stdlib/llm/llama.md). The CLI reserves
virtual space for up to 1 GiB of request data, 2 MiB of workspace and
8 GiB of temporary tensor storage beyond the model. Physical pages are
populated on demand. Model pages count toward the working set. An
address-space limit can prevent startup even for a small input.

The [command host](arm-cli.insi) maps whole 16 KiB file regions and
keeps the final partial region in anonymous memory. Single-letter training commands
`t` and `r` followed by a space or LF use shared file pages and write the final fragment back
before publishing stdout. Keep a backup. A failed or interrupted write
can damage a checkpoint. FD 3 must be a seekable regular file for
existing models. Leave FD 3 closed for initialization. Use a new file
on FD 4 for initialization, BF16 export or distributed packets. The Android command requires
a compatible ARM64 shell with permission to execute it.

## Android and iOS applications

Choose one model body per library. On Android arm64-v8a, package the
corresponding `libinsi.so` with the app. The load segment supports 4 KiB
and 16 KiB pages. On Apple devices, link the corresponding `*-ios.o` with
the iPhoneOS SDK targeting iOS 15 or later, then sign the app normally.
The symbols are `insi_run` on ELF and `_insi_run` on Mach-O. Different
bodies share the same symbol name. Use separate linked modules when
embedding more than one. Keep the model data separate from program code.

The model ABI is distinct from the two-argument portable compiler ABI.
Call `insi_run(workspace, request_length, request)` with three 64-bit
arguments following AAPCS64. Use a fresh, zeroed, 16-byte-aligned
2 MiB workspace and a separate request buffer. The request contains the
same bytes as stdin on the desktop. The 64-bit fields below use little
endian byte offsets from the start of the workspace.

| Offset | Field |
| ---: | --- |
| 0, 8 | Reserved for the active tensor base and lane count |
| 16 | Address of the contiguous tensor region, aligned to at least four bytes |
| 24 | File byte count, zero when initializing a new model |
| 32 | Total region capacity in bytes, including the model and temporary tensors |
| 40, 48 | Separate output address and byte capacity for initialization, BF16 export or distributed packets |
| 56 | Number of output model bytes written, initially zero |
| 64 | Required tensor region bytes when allocation is attempted |
| 72 | Set to one only for an authorized writable training request |
| 80, 88 | Reserved. Leave zero in mobile builds. |
| 96–471 | Reserved for optional accelerator state. Only the [OpenCL build](../gpu/arm.md) accepts a driver table at offset 96. |
| 1,048,576 | Start of the one MiB result or diagnostic buffer |

The tensor region starts with the exact checkpoint bytes followed by
zeroed writable scratch. `arena` uses scratch starting at the next
four-byte boundary after any input file, without including that file in
its active lanes. `pread` keeps the original file base; `mapf` instead
includes the file in its active lanes. The declared capacity and required
byte count include the alignment padding and file prefix for `arena`. Use the [workspace formulas](../../stdlib/llm/README.md#computation-and-memory)
and include [GPU workspace](../../stdlib/llm/gpu-training.md#temporary-memory)
when using a GPU model. The host also reports required bytes at offset 64. Bound the request,
arena, output file and workspace with disjoint allocations. Keep them
alive throughout the call. Host pointers and capacities must be valid.
Initialization needs 1,052,672 bytes of tensor space and a separate file
destination of the size returned by `s`. BF16 export needs one MiB of
scratch beyond the input. Its input stays unchanged. Training updates
the first file-length bytes in place. Save only that prefix.

A nonnegative signed 64-bit return value is the byte count of the normal
result at workspace + 1 MiB. For a negative result, the diagnostic byte
count there is `-1 - result`. Discard partial exports on failure. Use a
new workspace for each call, exclusive write access to checkpoints and a
thread with enough stack for the 256 KiB guard and system calls. Avoid
large models on devices without enough memory. Mapping a model does
not exempt it from the OS memory budget.

The [buffer probe](tests/arm-buffer.insi) calls the same decoder bytes
without file callbacks on Linux ARM64 and Apple Silicon. It checks
capacity and write permission failures, initialization, 50 updates,
generation, export and the original header after export. CI compares
the instruction bytes of each mobile artifact with the tested core and
links the iOS object against the device SDK. Physical Android and iOS
execution was not tested. For accelerator requirements see [Metal](../gpu/metal.md)
and [ARM64 OpenCL](../gpu/arm.md).
