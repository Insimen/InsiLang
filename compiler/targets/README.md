# Build and reproduce the target compilers

Build a compiler by combining the [shared frontend](../core.insi) with the InsiLang
sources for **one output format**. It reads stdin and writes the binary to stdout.
Portable builds accept 65,536 source bytes and emit up to 1 MiB without translating
through another language. The optional [server builds](../server/README.md) for Linux
x86-64 and ARM64, Windows x64, and Apple Silicon accept up to 1 GiB on stdin and map
checkpoints separately. [Android and
iOS](../server/arm64.md#android-and-ios-applications) can call the same ARM64 model
core with caller-provided buffers.

## What was verified

All seven current seeds were regenerated from the previously verified modular compiler on Linux x86-64, then compared against independent cross-builds. The Linux x86-64 and WASI compilers each reproduced
themselves byte for byte, including a round trip through WebAssembly back
to Linux. The other current formats were cross-compiled. See the [native test recipe](../../.github/workflows/native.yml) for the historical host test steps; current maintenance runs tests directly on authorized hosts.

The earlier native workflow (historical CI run 52005739983)
compares two consecutive builds on Windows x64, macOS ARM64, Linux x86-64 and Linux
ARM64. The Windows build compares complete executables. The Apple build
compares complete objects before the system linker adds its own metadata.

| Output | Current bytes | Platform test coverage across revisions |
| --- | ---: | --- |
| Linux x86-64 ELF | 69,361 | Two native rebuilds and [benchmarks](../performance.md) |
| [Windows x64 PE32+](windows.md) | 77,312 | Windows Server 2025 console, language, library and binary I/O checks |
| [Linux and Android ARM64 CLI](arm64.md) | 73,284 | Two native Linux ARM64 rebuilds, language and library checks |
| [Android ARM64 shared library](arm64.md) | 74,244 | Two native rebuilds through the Linux ARM64 loader |
| [macOS ARM64 object](apple.md) | 75,520 | macOS 15 on Apple Silicon, language, library and binary I/O checks |
| [iOS ARM64 device object](apple.md) | 73,136 | Full object reproduced by the ARM64 function on a Mac. Unsigned app built with the iPhoneOS SDK |
| [WebAssembly wasm32-wasip1](wasm.md) | 47,886 | Two rebuilds in WasmEdge 0.14.1, WABT validation, library and web checks |

The [device tests](../device/README.md) cover Android's system loader
and a development-signed iOS app. Both still need physical devices. A
Mac test also checks the original Android compiler functions using their
buffer interface. All comparisons use the complete generated files.

## Start from a target seed

[Hexadecimal seeds](../seeds/) and [SHA-256 hashes](../seeds/SHA256SUMS)
are included for independent use on each target. The manifest describes
the decoded files. Choose a trusted checkout. Do not run an unverified
compiler or overwrite the compiler currently executing. To decode a
single file with GNU coreutils, use this example from the repository root.

```sh
set -euo pipefail
umask 077
work=$(mktemp -d "$PWD/.targets.XXXXXXXX")
tr a-f A-F < compiler/seeds/insic.wasm.hex | basenc --base16 --decode > "$work/insic.wasm"
grep '  insic.wasm$' compiler/seeds/SHA256SUMS | (cd "$work" && sha256sum --check)
# Assemble on a trusted native host using the pinned native compiler.
tr a-f A-F < compiler/seeds/insic-linux-x64.hex | basenc --base16 --decode > "$work/insic-linux-x64"
grep '  insic-linux-x64$' compiler/seeds/SHA256SUMS | (cd "$work" && sha256sum --check)
chmod 700 "$work/insic-linux-x64"
compiler/build-source insic.wasm "$work/insic-linux-x64" > "$work/wasm.insi"
wasmedge "$work/insic.wasm" < "$work/wasm.insi" > "$work/rebuilt.wasm"
cmp "$work/insic.wasm" "$work/rebuilt.wasm"
```

See the linked platform guides for the corresponding native commands.
Hex encoding keeps the repository copies non-executable. The native rebuild needs only the seed for its host; a WASI-only host can
rebuild from the verified module and the packed source prepared on a native
host. A digest
checks integrity against this checkout. Reproduction alone cannot prove
the seed's origin.

## Build all formats from the earlier Linux compiler

Start with the current verified Linux x86-64 seed. The host assembles each
compiler source from a fixed target recipe, using the InsiLang lexical packers.
The original [single-file bootstrap](../README.md#reproduce-the-compiler) remains
available for its historical compiler.

```sh
set -euo pipefail
umask 077
work=$(mktemp -d "$PWD/.targets.XXXXXXXX")
tr a-f A-F < compiler/seeds/insic-linux-x64.hex | basenc --base16 --decode > "$work/insic"
grep '  insic-linux-x64$' compiler/seeds/SHA256SUMS | sed 's/insic-linux-x64$/insic/' | (cd "$work" && sha256sum --check)
chmod 700 "$work/insic"
compiler/build-source insic-linux-x64 "$work/insic" > "$work/linux.insi"
"$work/insic" < "$work/linux.insi" > "$work/intermediate"
chmod 700 "$work/intermediate"
"$work/intermediate" < "$work/linux.insi" > "$work/insic-linux-x64"
chmod 700 "$work/insic-linux-x64"
"$work/insic-linux-x64" < "$work/linux.insi" > "$work/again"
cmp "$work/insic-linux-x64" "$work/again"
compiler/build-source insic.exe "$work/insic" > "$work/windows.insi"
compiler/build-source insic.wasm "$work/insic" > "$work/wasm.insi"
compiler/build-source insic-arm64 "$work/insic" > "$work/arm64.insi"
compiler/build-source libinsi.so "$work/insic" > "$work/android.insi"
compiler/build-source insic-macos.o "$work/insic" > "$work/macos.insi"
compiler/build-source insic-ios.o "$work/insic" > "$work/ios.insi"
```

The packer bounds each source file and assembled unit to 65,536 bytes.
The current WASI compiler unit is 59,920 packed bytes; its raw source
is 85,152 bytes and cannot be passed directly to the portable compiler.
Raw application inputs keep their original limits. Packing preserves the
code generator behavior; the WASI backend now grows memory on demand.

Compile each source unit once to get a Linux program which writes the
chosen target format. Then feed each program its own source to get the
compiler for that target. No external assembler or linker is used to
produce any file in the manifest.

```sh
"$work/insic-linux-x64" < "$work/windows.insi" > "$work/to-windows"
"$work/insic-linux-x64" < "$work/wasm.insi" > "$work/to-wasm"
"$work/insic-linux-x64" < "$work/arm64.insi" > "$work/to-arm64"
"$work/insic-linux-x64" < "$work/android.insi" > "$work/to-android"
"$work/insic-linux-x64" < "$work/macos.insi" > "$work/to-macos"
"$work/insic-linux-x64" < "$work/ios.insi" > "$work/to-ios"
chmod 700 "$work"/to-*
"$work/to-windows" < "$work/windows.insi" > "$work/insic.exe"
"$work/to-wasm" < "$work/wasm.insi" > "$work/insic.wasm"
"$work/to-arm64" < "$work/arm64.insi" > "$work/insic-arm64"
"$work/to-android" < "$work/android.insi" > "$work/libinsi.so"
"$work/to-macos" < "$work/macos.insi" > "$work/insic-macos.o"
"$work/to-ios" < "$work/ios.insi" > "$work/insic-ios.o"
manifest="$PWD/compiler/seeds/SHA256SUMS"
(cd "$work" && sha256sum --check "$manifest")
```

The manifest covers exactly those source orders. For any other program
replace the target compiler's input with its own source and any required
modules. Do not concatenate multiple backends into the same program.

## Conformance checks

Run these examples with the modular Linux compiler. For other formats
use that target's execution instructions in place of the two Linux program
invocations at each step. The source and expected bytes are the same.

```sh
"$work/insic-linux-x64" < compiler/tests/language.insi > "$work/check"
cat stdlib/*.insi stdlib/native/*.insi compiler/tests/library.insi | "$work/insic-linux-x64" > "$work/library"
cat stdlib/native/*.insi compiler/tests/wire.insi | "$work/insic-linux-x64" > "$work/wire"
chmod 700 "$work/check" "$work/library" "$work/wire"
"$work/check" < /dev/null
"$work/library" < examples/json_exchange/request_normal.json
printf 'ABCDEFGH' | "$work/wire" > "$work/wire.out"
printf 'ABCDEFGH\nQUJDREVGR0g=\nABCDEFGH\n\000\000\000\000\000\000\000\200\177\377\377\377\377\377\377\377' | cmp - "$work/wire.out"
```

Expect `OK`, then `Library checks passed = 50`, then no output from
`cmp`. The [wire test](../tests/wire.insi) additionally checks endian
conversion, hexadecimal literals, Base64 encoding and decoding, and both
signed integer extremes.

## Implementation contract

The [modular language](../native.md#modular-language) extends the original
compiler with signed remainder, short-circuit logic, larger scalar folds,
checked subviews and byte search. It also supports
[signed byte dot products](../../stdlib/ai/README.md#signed-dot-products)
and `0x` and `0X` literals with 1–16
hexadecimal digits in the range 0 through 9,223,372,036,854,775,807.
The frontend validates types and calls, emits branch and loop events,
then resolves function references. Targets emit machine code or WebAssembly
instructions and supply their own startup and container format. Native
views and call frames are internal to each target. Exchange byte buffers
at an external interface. The compiler and programs are bounded and do
not provide an OS sandbox.

## Checked scalar-fold lowering (portable Linux x64)

The compiler may recognize an already checked immutable input-byte fold whose
body is one admitted two-scalar recurrence. It retains the normal parser,
unsigned range and input checks, logical call budget, signed arithmetic
checks and stack-floor semantics. A fast loop runs only after a sufficient
range and virtual-stack preflight; otherwise a checked continuation preserves
refusal order. At most 17 cold continuations are recorded; ordinary loops
remain the fallback for other traces. Hot code retains the original fold
footprint, and cold continuations are appended after regular functions. If
the existing output budget cannot hold the tail, the compiler restores
checked register loops in place, with padding preserving ordinary function
locations. The portable source and output admission limits are unchanged.
