# Experimental binary output

On Linux x86-64, this experimental bootstrap writes evaluated InsiLang values as
binary. It is not part of the [ordinary evaluator](../evaluator/README.md) or [file
launcher](../launcher/README.md). Neither accepts the annotation shown here.

```insi
fn next(value) -> i64le
    value + 1
```

Call `next(255)` after the usual `%%` separator to get eight raw bytes: `00 01 00 00 00 00 00 00`. The result is a checked signed 64-bit integer serialized in little-endian two's-complement order, without a separator or trailing newline. It is not a byte-array value inside the language. An `i64le` function can call an ordinary integer helper but cannot itself be used inside an expression. Each invocation adds exactly eight bytes in order. A batch with binary results may not also invoke a text or ordinary integer result. The previous mixed text/integer behavior still works when the binary type is not used.

Limits remain 4,096 framed input bytes, 1–32 records, 8,192 work units shared across records, and 12 KiB of fixed writable scratch plus the process stack. A raw batch is at most 256 bytes and is written only after successful validation and evaluation of all records. An output stream can still fail during its final write. The bootstrap uses only standard input, standard output, standard error and process exit; it cannot open, install or run emitted artifacts. This is not a host sandbox or a wall-clock limit.

## Run a small WASM function locally

[Emit a fixed-point score](wasm.md) or [emit a typed clamp](wasm_clamp.md).
The clamp uses signed conditional branches and traps on invalid bounds.
Both examples were verified in a local Node runtime, not in a browser.

## Resolve native branch labels

[Build a native clamp](native-clamp.md) with checked signed branch fixups.
Reordering the source blocks changes the emitted relative jumps.
[Build a native piecewise score](native-rel32.md) with variable-size blocks and
signed rel32 fixups. Its 431-byte example takes both long forward and backward
branches, without changing the prebuilt seed.
[Generate the native scalar VM component](../native-vm/README.md) to
use the same relocation idea for an actual bytecode evaluator.

## Build a 304-byte native arithmetic program

[Compile an affine expression](native-affine.md) from source into an executable
that computes from stdin. This example emits the header and text separately, so
the same 256-byte per-run cap still applies.

## Build a real 192-byte program

[exit.insi](exit.insi) calculates the ELF identification and field packing, the two program-header records, and the x86-64 instructions for a program whose only operation is to exit. [exit42.txt](exit42.txt) calls these functions in layout order and supplies the exit status. Nothing decodes or copies a stored ELF template, and no generated executable is checked in.

| Artifact offsets | Source and data |
| --- | --- |
| 0–63 | ELF64 header: type, machine, entry address, program-header sizes and count. |
| 64–119 | One read-execute load segment covers the 192 bytes. |
| 120–175 | A non-executable stack program-header declaration. |
| 176–191 | Instructions set the exit syscall number and selected status, then exit. The final four bytes are padding. |

The [verification steps](validation.md) generate the example twice from source, compare the files, and verify exit codes 42 and 17. They also test that editing an Insi function changes the result, and that a later error leaves standard output empty.

It is possible to regenerate this **example artifact** from the reviewed inputs and a pinned prebuilt experimental seed. The seed itself remains an approved hand-encoded bootstrap and is not rebuilt by these steps. Rebuilding the larger evaluator would still need reviewed Insi source for its parsing, evaluation and machine-code emission, a scalable emission path for the full evaluator within bounded frames, and two clean independent rebuilds plus behavioral parity checks. This is a step toward that goal, not an InsiLang self-hosted compiler, general binary writer, or cross-platform release.
