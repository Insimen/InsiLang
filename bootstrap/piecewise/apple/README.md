# macOS ARM64 target

[The encoder](piece.insi) writes a **384-byte Mach-O object** for Apple Silicon on
macOS 13.0. A native host links it and calls `insi_piece_v0` with a signed 32-bit
input. The result is signed 64-bit. Look for `_insi_piece_v0` in the Mach-O symbol
table.

## Generate the object

Follow the [piecewise build](../README.md) with the
[binary emitter](../../bytes/README.md). Substitute the same five-field
descriptor for every `MODEL` in [text.txt](text.txt) and submit these
five records together with the encoder. It checks the length and each
field against −999 through 999, including fields in the other arm.
A bad record suppresses the entire instruction batch.

Run the existing [Apple layout library](../../apple-score/layout.insi)
on each of the other three record sets separately. Concatenate the four
successful outputs in the order below.

| File bytes | Record set | Contents |
| --- | --- | --- |
| 0–183 | [header.txt](header.txt) | ARM64 object header, segment and one four-byte-aligned code section |
| 184–311 | [tables.txt](tables.txt) | macOS version and symbol table commands |
| 312–351 | [text.txt](text.txt) | Ten instructions |
| 352–383 | [symbol.txt](symbol.txt) | One external symbol entry and its name |

The first two instructions load the threshold and compare the input
against it as signed 32-bit values. Four constant loads preserve the
comparison flags. Two conditional selects choose the factor and bias
from the lower arm only for strict less-than. A signed widening
multiply-add computes the full result before the return. Its magnitude
is at most `2^31 × 999 + 999`. The function uses caller-saved registers,
no stack space, no data loads, no imports and no relocations.

## Verification

On Linux x86-64, LLVM 19.1.7 inspected both object files and
`ld64.lld` linked each into a macOS ARM64 dynamic library with the
single expected export. The following commands repeat that check for
a generated object named `piece.o` in a fresh directory.

```sh
llvm-objdump-19 --macho --all-headers --disassemble piece.o
ld64.lld-19 -dylib -arch arm64 -platform_version macos 13.0 13.0 -o libpiece.dylib piece.o
llvm-nm-19 libpiece.dylib
```

| Source | Object SHA-256 |
| --- | --- |
| [Baseline](../piece.insi) | `ebe58812f5a3c811731ac732a87932b72211878b689ccacb25f1dc26e47aa2b1` |
| [Changed](../changed.insi) | `a96d3aa3e271836a5fac666e76bc2a0fa1d36f0e6adc488c4eac2b7a17666363` |

Inspection also covered constants −999, 999, 0 and −1. Four- and
six-field inputs, a field of magnitude 1,000 in each of the five
positions and an invalid slot all produced zero instruction bytes.
Native execution on macOS remains unverified.
