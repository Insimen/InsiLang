# Self-hosting InsiLang on WebAssembly

Combine the [shared frontend](../core.insi) with the
[WebAssembly backend](wasm.insi) to build a wasm32 command for WASI
Preview 1. The source assembly selects the explicit WASI frontend regions with the
[bounded projector](../tools/project-wasm.insi) and includes the
[arithmetic proof unit](wasm-proof.insi). Native source assembly remains
unchanged. Use the build driver rather than concatenating raw source files.
The same compiler accepts its own assembled source and ordinary InsiLang
programs. InsiLang writes the binary module directly, including checked
integer operations, views, arrays, loops, function calls and I/O.

## Build a first module

Use the repository root and the [current verified Linux compiler](README.md#build-all-formats-from-the-earlier-linux-compiler)
from the same terminal session. If you already have a trusted
`insic.wasm` and the matching assembled source, you can go straight to rebuilding
with a WASI runtime.

```sh
set -euo pipefail
compiler/build-source insic.wasm "$work/insic" > "$work/wasm.insi"
"$work/insic" < "$work/wasm.insi" > "$work/to-wasm"
chmod 700 "$work/to-wasm"
"$work/to-wasm" < "$work/wasm.insi" > "$work/insic.wasm"
```

The intermediate `to-wasm` runs on Linux. Its output `insic.wasm` runs
on a WebAssembly host. Transfer that module and the assembled source unit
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
compiler/build-source insic-linux-x64 "$work/insic" > "$work/linux.insi"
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

Each module exports `memory` and `_start`. Argument-free programs import only
`fd_read`, `fd_write` and `proc_exit` from `wasi_snapshot_preview1`. Programs
using argument primitives additionally import `args_sizes_get` and `args_get`.
Standard input carries at most 65,536 bytes. The entry point reads to
EOF, runs `main(n)`, then drains a prefix of up to 1 MiB on stdout.
Partial transfers and interrupted operations are handled in a loop.
As with the native compiler, arithmetic faults or invalid views cause
status 2 before output is drained. A failed host write can leave a
partial stream.

A browser embedding an argument-free module must provide the three WASI functions,
binary-safe stdin and stdout, and exit handling. The module has no DOM
interface. It needs neither file-system grants nor network access.

The compiler emits `find8`, `span8`, `same8`, `copy8` and `sum8` helpers
on first use, sharing one body per operation. Complete groups use
64-bit loads and the remaining bytes use bounded scalar loops. The
helpers require no SIMD extension, bulk-memory extension or new imports.

Linear memory starts at one page (64 KiB), or two if required for the
literal segment, and grows on demand. The compiler packs literal bytes,
input and output consecutively rather than reserving separate full pages
for each region. The input base is a patched compile-time immediate; the
output base is set only after reaching input EOF, so input views remain
valid and output starts after the final input byte. Programs whose
literal, input and output bytes fit in the first page can stay at one
page. The argument-free maximum remains 33 pages, and the logical capacities are
unchanged.

| Byte range (exclusive end) | Contents |
| --- | --- |
| 0–16 | WASI I/O vector and completed byte count |
| 16–16+literal length | Literal pool (up to 64 KiB) |
| Input base–input base+input length | Input (up to 64 KiB) |
| Output base–output base+1 MiB | Buffered output, grown on demand |
| 1,179,664–1,703,952 | 65,536 signed 64-bit scratch slots |
| 1,703,952–2,097,168 | Integer vector arena, including lengths |

The input reader requests only the writable bytes available within the
current memory and the remaining input limit, grows before an end-of-page
probe, retries interrupted transfers, and rejects an invalid reported
count. A 65,537th input byte is rejected before user code runs. All endpoints
are bounded before memory growth; an unsuccessful grow terminates without
publishing buffered output. Unwritten output and newly grown scratch
memory remain zero-filled. Large programs may still require all 33 pages.
Host overhead and call stack limits depend on the engine.

### Process arguments

Programs using `argc(0)`, `arglen(i)` or `argchr(i,j)` gain the two Preview 1
argument imports and a bounded read-only argument region. The calls return the
actual argument count (including argument zero), the length of one argument
in bytes excluding its NUL, or an unsigned byte at a checked argument index
and byte offset. `argc` requires a zero operand. The ABI admits at most
128 arguments, 4,096 bytes each, and 524,416 total argument bytes including
their NUL terminators. An empty argument has length zero; it has no valid
byte index. Bytes are not necessarily valid UTF-8.

Before stdin is read, the guest asks the host for sizes and grows only enough
for the actual admitted data and tables. A valid empty list requires no call
to `args_get`. Host pointers must describe contiguous NUL-terminated strings
entirely inside the admitted byte interval. Oversized counts, sizes, strings,
malformed pointers or host errors fail with status 2 without releasing output
or reaching user code. Unlike the native lazy per-argument check, WASI validates
the entire supplied argument vector before running the program.

The argument region follows the literal pool: four bytes per pointer, four
bytes per validated length, then argument bytes. Its total size is rounded
up to eight bytes. Input, output, scratch and arena locations move by this
actual delta, retaining their existing logical capacities and keeping
argument storage outside public views and scratch slots. No address is
returned to user code. The argument-enabled maximum is 41 pages, but small
arguments can stay within one page; the maximum argument payload alone
requires nine pages. Programs without source calls to these primitives retain the
three-import layout, one/two-page initial memory, 33-page maximum and
byte-identical executable output.

### Measure linear memory from InsiLang

`mempg(0)` returns the number of currently allocated 64 KiB WebAssembly
linear-memory pages as an InsiLang integer. It emits the WebAssembly
`memory.size` instruction directly; it needs no additional import or host
callback and does not grow memory. The single scalar argument follows the
language's call syntax: it is evaluated once, then discarded. Use zero
when no input expression is needed.

```insi
fn main(n)
    let pages=mempg(0)
    let used=send(0,pages)
    1
```

This example writes the page count as one byte (the maximum is 33 without
argument imports, or 41 with them). In a normal report, multiply the result by 65,536 for the size in
bytes. In the current runtime, memory can grow but cannot shrink: a
measurement is therefore a high-water mark through that instruction.
It is not necessarily the final high-water mark after the output drain,
and is not physical RAM, native process RSS, host engine memory, stack
usage, or the number of live arena bytes. A later scoped allocation may
reclaim its arena cursor without reducing the number of pages.

The intrinsic is available only in the current WASI compiler. Native
compilers do not implement it and reject calls to an undefined
`mempg` as an unknown name. The module resolver recognizes the name
for WASI use; a native module still fails at compiler verification.
Previously built WASI compilers do not recognize the new intrinsic.

The [guest-side conformance program](../tests/wasm-memory-pages.insi)
checks empty and maximum-size input, sparse output, scratch, a scoped
arena peak and the argument evaluation order. It returns short byte
sequences recording each measurement. The independently inspected host
test below is still necessary for growth during output drain, exact
initial memory, partial I/O, interrupted calls and over-reported counts.

Run `node compiler/tests/test-wasm-memory.cjs PATH_TO_VERIFIED_WASM_COMPILER`
to verify initial and high-water pages, full-capacity sparse output, scratch
and arena boundaries, literal integrity, partial and interrupted I/O,
and output withholding.

The backend counts column-zero function declarations before emitting code.
The function table reserves entries for all declared functions and at most
five optional byte kernels, in addition to the fixed runtime. A custom section
with at most five padding bytes accommodates unused kernel entries. This
removes the old fixed-size executable prefix. Three-byte padded unsigned LEB128
fields hold section lengths, function sizes and patched calls. All scalar
values and view handles use i64. Module globals hold the input size, arena
cursor, call budget and dynamic output base. The frontend's [language limits](../native.md)
apply, with an additional cap of 17,536 recorded text spans per unit.
The compiler records spans from scratch slot 65,535 down through 48,000.
The call table starts at 2,048. Each forward call uses one slot.
Calls to known functions need no table entry. Even the shortest user
call takes at least three syntax bytes, so the two tables cannot
overlap within the input limit.

## Implementation notes

The source stays within the portable compiler input limit. Detailed notes for internal routines:

**`fn wasm_preamble(count)`**

Reserve space for up to 512 declaration types. Place remaining padding in a custom section so the following machine code never needs to be moved.

**`fn wasm_transfer(index)`**

fd_read and fd_write use a single iovec at 0 and a transfer count at 8. Retry WASI errno 27 (interrupted), with the existing loop as branch 0.

**`fn wasm_pool(start, length, lf)`**

Collect source spans above the call table and emit them once in the final active data segment. The low bit requests a trailing line feed.

**`fn array_value(count)`**

Temporary locals 23 and 24 hold an array pointer and a lane value. The loop cursor occupies local 25 so lane expressions can allocate arrays.

**`fn wasm_dot_load(index)`**

Portable WASI loop. Check the lengths once, then walk backwards using signed byte loads. Locals 2 and 3 contain remaining length and sum.

**`fn find8_call(op)`**

Reserve each helper's ordinal when first referenced. Slot 81 and slots 83..86 cache ordinals. Slot 82 is the emission queue, one digit per operation. Drain it after the current function in reservation order.

**`fn wasm_ops(code: [int])`**

All sequences below are emitted once at most. Use unaligned i64 loads for complete groups without requiring WebAssembly SIMD or bulk memory.

**`fn wasm_find(n)`**

Find a zero byte in x = word XOR broadcast(needle). The first set high bit of (x - 0x0101...) AND NOT x AND 0x8080... marks the first match. Any propagated borrow affects only later bytes.

**`fn wasm_same(n)`**

Compare entire equal words in one pass. If a word differs, compare the remainder bytewise. ASCII case pairs differ by exactly bit 5 and their common lowercase value is in the range 'a' through 'z'.

**`fn wasm_byte_sum(n)`**

Add adjacent bytes in u16 lanes. Multiplication by 0x0001000100010001 reduces all four lanes into the top lane. Each group sums to <= 2040.

**`fn wasm_drain(n)`**

drain(count, fd, base) returns zero once all bytes have been transferred.

**`fn wasm_sum(sub)`**

For addition, test the sign bit of (a XOR r) AND (b XOR r). Subtraction uses (b XOR a) in the second term instead.

**`fn wasm_div_guard(i)`**

Check MIN / -1 before invoking signed division, even for the product round-trip test. Either operand can be the signed minimum.

**`fn wasm_ascii_group(n)`**

For hi < 128, a set high bit in x, x - low or high - x signals failure. Inter-byte borrows can occur only in a failing group.

**`fn wasm_byte_group(n)`**

For arbitrary ranges, split into even and odd u16 lanes. Each subtraction that borrows sets bit 8 in its lane.

**`fn wasm_copy(n)`**

The output region is disjoint from input and literals. Validate both bounds before the first store, even when the view is empty.

**`fn wasm_patch(site, value)`**

Reserve three unsigned LEB128 bytes for each patch within the 1 MiB file.

**`fn wasm_guard(n)`**

Consume an i32 condition. Abort with status 2 when it is true.

**`fn push_value(kind)`**

WebAssembly arguments already occupy the operand stack in source order.

**`fn slice_call(op)`**

Pop the three evaluated arguments into compiler-owned temporary locals.

**`fn logic_start(op)`**

A typed if yields the boolean RHS or the known value of the LHS.

**`fn wasm_scan_head(locals)`**

Check unsigned start <= end <= len(data) before unpacking the view.

**`fn wasm_byte_span(n)`**

A failed group falls back to the byte loop to find the exact index.
