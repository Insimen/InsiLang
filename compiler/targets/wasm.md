# Self-hosting InsiLang on WebAssembly

Combine the [shared frontend](../core.insi) with the
[WebAssembly backend](wasm.insi) to build a wasm32 command for WASI
Preview 1. The same compiler accepts its own source and ordinary InsiLang
programs. InsiLang writes the binary module directly, including checked
integer operations, views, arrays, loops, function calls and I/O.

## Build a first module

Use the repository root and the [verified Linux compiler](../README.md#reproduce-the-compiler)
from the same terminal session. If you already have a trusted
`insic.wasm` and the matching source, you can go straight to rebuilding
with a WASI runtime.

```sh
set -euo pipefail
cat compiler/core.insi compiler/targets/wasm.insi > "$work/wasm.insi"
"$work/insic" < "$work/wasm.insi" > "$work/to-wasm"
chmod 700 "$work/to-wasm"
"$work/to-wasm" < "$work/wasm.insi" > "$work/insic.wasm"
```

The intermediate `to-wasm` runs on Linux. Its output `insic.wasm` runs
on a WebAssembly host. Transfer that module and the two source files
to another WASI host to rebuild there.

## Rebuild inside WebAssembly

These commands use WasmEdge 0.14.1 to execute the module. Use a fresh
instance for every invocation. Keep the files separate because
redirection truncates the destination. WABT's `wasm-validate` is an
optional independent format check.

```sh
wasmedge "$work/insic.wasm" < "$work/wasm.insi" > "$work/stage1.wasm"
cmp "$work/insic.wasm" "$work/stage1.wasm"
wasmedge "$work/stage1.wasm" < "$work/wasm.insi" > "$work/stage2.wasm"
cmp "$work/stage1.wasm" "$work/stage2.wasm"
wasm-validate "$work/stage2.wasm"
sha256sum "$work/insic.wasm" "$work/stage1.wasm" "$work/stage2.wasm"
```

All three modules should be identical. Compare bytes from the same
checkout and source order. The compiler emits no timestamps or input
path names. This test confirms reproducibility from the supplied seed.
It does not independently establish trust in that seed.

## Exercise emitted programs

```sh
wasmedge "$work/stage2.wasm" < compiler/tests/language.insi > "$work/language.wasm"
wasmedge "$work/language.wasm" < /dev/null
cat stdlib/*.insi stdlib/native/*.insi compiler/tests/library.insi |
    wasmedge "$work/stage2.wasm" > "$work/library.wasm"
wasmedge "$work/library.wasm" < examples/json_exchange/request_normal.json
cat stdlib/native/*.insi examples/selfhost/web.insi |
    wasmedge "$work/stage2.wasm" > "$work/web.wasm"
printf '%s' 'Coffee & <café> "A"' | wasmedge "$work/web.wasm" | cmp - examples/selfhost/web.txt
status=0
wasmedge "$work/stage2.wasm" < compiler/tests/reject.insi > "$work/bad.wasm" 2> "$work/error" || status=$?
test "$status" = 2
test ! -s "$work/bad.wasm"
printf 'Insi E6 at byte 52: unknown name\n' | cmp - "$work/error"
```

Expect `OK` from the language test, the library test's success count
and no differences from either comparison. For an additional check,
change the error string in a copy of the frontend, rebuild twice using
WasmEdge and repeat the rejection test with the changed message.

## Cross-compile back to Linux

A compiler running in WebAssembly can build an InsiLang program that
emits another target. To repeat the round trip on Linux x86-64, use
the [x64 backend](x64.insi) and [Linux runtime](linux-x64.insi).

```sh
cat compiler/core.insi compiler/targets/x64.insi compiler/targets/elf-x64.insi compiler/targets/linux-x64.insi > "$work/linux.insi"
wasmedge "$work/stage2.wasm" < "$work/linux.insi" > "$work/to-linux.wasm"
wasmedge "$work/to-linux.wasm" < "$work/linux.insi" > "$work/linux-from-wasm"
"$work/insic" < "$work/linux.insi" > "$work/to-linux"
chmod 700 "$work/to-linux"
"$work/to-linux" < "$work/linux.insi" > "$work/linux-direct"
cmp "$work/linux-direct" "$work/linux-from-wasm"
chmod 700 "$work/linux-from-wasm"
"$work/linux-from-wasm" < "$work/wasm.insi" > "$work/back-to-wasm"
chmod 700 "$work/back-to-wasm"
"$work/back-to-wasm" < "$work/wasm.insi" > "$work/roundtrip.wasm"
cmp "$work/insic.wasm" "$work/roundtrip.wasm"
```

## Host contract and resource limits

Each module exports `memory` and `_start`. Its only imports are
`fd_read`, `fd_write` and `proc_exit` from `wasi_snapshot_preview1`.
Standard input carries at most 65,536 bytes. The entry point reads to
EOF, runs `main(n)`, then drains a prefix of up to 1 MiB on stdout.
Partial transfers and interrupted operations are handled in a loop.
As with the native compiler, arithmetic faults or invalid views cause
status 2 before output is drained. A failed host write can leave a
partial stream.

A browser embedding the module must provide the three WASI functions,
binary-safe stdin and stdout, and exit handling. The module has no DOM
interface. It needs neither file-system grants nor network access.

The compiler emits `find8`, `span8`, `same8`, `copy8` and `sum8` helpers
on first use, sharing one body per operation. Complete groups use
64-bit loads and the remaining bytes use bounded scalar loops. The
helpers require no SIMD extension, bulk-memory extension or new imports.

Linear memory is fixed at 33 WebAssembly pages of 64 KiB each.
Host overhead and call stack limits depend on the engine.

| Pages, inclusive | Contents |
| --- | --- |
| 0 | One WASI I/O vector and the completed byte count |
| 1 | Input |
| 2–9 | 65,536 signed 64-bit scratch slots |
| 10–15 | Integer vector arena, including lengths |
| 16–31 | Output |
| 32 | Literal text and failure messages |

The backend reserves a small custom section before code to allow function
types to be filled in declaration order. Three-byte padded unsigned LEB128
fields hold section lengths, function sizes and patched calls. All scalar
values and view handles use i64. Module globals hold the input size, arena
cursor and call budget. The frontend's [language limits](../native.md)
apply, with an additional cap of 17,536 recorded text spans per unit.
The compiler records spans from scratch slot 65,535 down through 48,000.
The call table starts at 2,048. Each forward call uses one slot.
Calls to known functions need no table entry. Even the shortest user
call takes at least three syntax bytes, so the two tables cannot
overlap within the input limit.
