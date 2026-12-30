# Compile one InsiLang function for five targets

Run [one function](piece.insi) in the evaluator, compile it to WebAssembly or a native
streaming command, or link it into a host application. The compiler and all target
encoders here are InsiLang source.

```insi
fn piece(x)
    if x < -10
        x*-3+7
    else
        x*125-50
```

For `piece(-11)` the first arm gives **40**. At the exact threshold
`piece(-10)` the second arm gives **−1300**. The
[second program](changed.insi) changes all five constants and moves
the threshold to 25.

| Target | Output | File size | Verification on Linux x86-64 |
| --- | --- | ---: | --- |
| [WebAssembly](web/README.md) | `piece.wasm` | 72 bytes | Validated and executed in WABT |
| [Linux x86-64](linux/README.md) | `piece` | 344 bytes | Executed, streamed and measured |
| [Windows x64](windows/README.md) | `piece.obj` | 144 bytes | Inspected and linked to a DLL |
| [macOS ARM64](apple/README.md) | `piece.o` | 384 bytes | Inspected and linked to a dylib |
| [Linux / Android ARM64](arm64/README.md) | `arm64.o` | 552 bytes | Inspected and linked to an ELF shared library |

Sizes refer to the generated example files. The WebAssembly module has
no imports or linear memory. The native objects expose `insi_piece_v0`
and have no dependency on the compiler. Browser and device execution
of the linked libraries still need separate verification.

## Supported source

Use the exact five-line layout above, including the name, spacing,
indentation, and final LF. Only the threshold, two factors and two
biases vary. Magnitudes use one to three ASCII decimal digits. A
threshold or factor may have a leading minus. A bias must have a
`+` or `-`. Leading zeros and negative zero are accepted. Extra lines,
comments, CRLF, decimal fractions and other operators are outside
this compiler's grammar.

The compiled input is a signed 32-bit integer and the result is a signed
64-bit integer. Both possible results fit, even at the input endpoints.
The bound is `2^31 × 999 + 999`. This permits the Linux encoder to
evaluate both arms and select the correct value without an input-dependent
jump. General InsiLang expressions can fail and must retain their normal
selected-branch semantics.

## Rebuild from the repository root

Use a fresh Bash session on Linux x86-64 with GNU coreutils and sed.
Run the blocks in order in that session. The commands transport records
and bytes between the two pinned bootstrap executables. All parsing,
numeric checks and target code generation run in InsiLang. No additional
compiler or assembler is needed. The optional inspection tools below
are separate from the build.

### 1. Run the source to get reference answers

```sh
set -euo pipefail
umask 077
test "$(uname -s)-$(uname -m)" = Linux-x86_64
boot="$PWD/bootstrap"
pkg="$boot/piecewise"
work=$(mktemp -d "$PWD/.piece.XXXXXXXX")
cd "$work"
tr a-f A-F < "$boot/vector-cache/linux-x86_64.hex" | basenc --base16 --decode > evaluate
tr a-f A-F < "$boot/bytes/linux-x86_64.hex" | basenc --base16 --decode > emit
printf '%s\n' \
  'd2d4ba495bd1a0643750cd09a2e582a8f1cec1347d32e5e1f69037c8e2eb3bd5  evaluate' \
  'd2716b2e8394d7857a763152f4f8bf71a25f92595384bc5de8039f6291bcff8a  emit' |
  sha256sum --check
chmod 700 evaluate emit
cp "$pkg/piece.insi" source.insi
{ cat source.insi; echo '%%'; cat "$pkg/calls.txt"; } | ./evaluate > reference
paste "$pkg/calls.txt" reference
```

The [16 calls](calls.txt) include both signed endpoints, each threshold
and the values immediately on either side. To reproduce the second
program instead, use `changed.insi` in the copy command and
`changed-sha256.txt` in the verification step.

### 2. Compile once

Each byte view in the [existing evaluator](../vector-cache/README.md)
is limited to 64 bytes. Split the file after the second line without
dropping any bytes. [layout.insi](layout.insi) checks the literal parts
and isolates the three numeric lines. [parse.insi](parse.insi) checks
the operands and returns a compact integer vector.

```sh
header=$(head -n 2 source.insi | od -An -v -tx1 | tr -d '[:space:]')
body=$(tail -n +3 source.insi | od -An -v -tx1 | tr -d '[:space:]')
fields=$({ cat "$pkg/layout.insi"; echo '%%'; printf 'fields(hex"%s",hex"%s")\n' "$header" "$body"; } | ./evaluate)
model=$({ cat "$pkg/parse.insi"; echo '%%'; printf 'parse_piece(%s)\n' "$fields"; } | ./evaluate)
printf '%s\n' "$model"
```

The output is `[-10,-3,7,125,-50]` for the original and
`[25,8,-1,-2,999]` for the second program. The five fields are threshold,
first factor, first bias, second factor and second bias. Every target
uses this one vector. Use only the compiler output for `model`.
The fixed record sets are trusted compiler inputs. Do not substitute
arbitrary external text into an emitter frame.

### 3. Emit the targets

Each invocation of the [binary emitter](../bytes/README.md) returns
eight bytes per record. Replacing `MODEL` passes the same vector to
every record that needs it. Keep the headers and code from the same
build together.

**WebAssembly**

```sh
{ cat "$pkg/web/web.insi"; echo '%%'; sed "s/MODEL/$model/g" "$pkg/web/web.txt"; } |
  ./emit > piece.wasm
```

**Linux x86-64**

```sh
{ cat "$boot/bytes/native-affine-header.insi"; echo '%%'
  sed 's/TEXT_WORDS/21/g' "$boot/bytes/native-affine-header.txt"; } | ./emit > elf.header
{ cat "$pkg/linux/linux.insi"; echo '%%'; sed "s/MODEL/$model/g" "$pkg/linux/text.txt"; } |
  ./emit > elf.text
test "$(wc -c < elf.header)" -eq 176
test "$(wc -c < elf.text)" -eq 168
cat elf.header elf.text > piece
```

**Windows x64**

```sh
{ cat "$pkg/windows/windows.insi"; echo '%%'; sed "s/MODEL/$model/g" "$pkg/windows/windows.txt"; } |
  ./emit > piece.obj
```

**Apple Silicon and ARM64 ELF**

Both object formats share the exact same 40 bytes of ARM64 instructions.

```sh
{ cat "$pkg/apple/piece.insi"; echo '%%'; sed "s/MODEL/$model/g" "$pkg/apple/text.txt"; } |
  ./emit > text
test "$(wc -c < text)" -eq 40

{ cat "$boot/apple-score/layout.insi"; echo '%%'; cat "$pkg/apple/header.txt"; } | ./emit > mac.header
{ cat "$boot/apple-score/layout.insi"; echo '%%'; cat "$pkg/apple/tables.txt"; } | ./emit > mac.tables
{ cat "$boot/apple-score/layout.insi"; echo '%%'; cat "$pkg/apple/symbol.txt"; } | ./emit > mac.symbol
cat mac.header mac.tables text mac.symbol > piece.o

{ cat "$pkg/arm64/layout.insi"; echo '%%'; cat "$pkg/arm64/header.txt"; } | ./emit > arm.header
{ cat "$pkg/arm64/layout.insi"; echo '%%'; cat "$pkg/arm64/tables.txt"; } | ./emit > arm.tables
{ cat "$pkg/arm64/layout.insi"; echo '%%'; cat "$pkg/arm64/sections.txt"; } | ./emit > arm.sections
cat arm.header text arm.tables arm.sections > arm64.o
```

### 4. Check the artifacts and compare all Linux results

Use the manifest for the [original](piece-sha256.txt) or
[changed](changed-sha256.txt) source before running a generated command.
These digests pin the two reviewed examples. They do not establish
the safety of changed encoders or record sets.

```sh
{ cat "$pkg/linux/inputs.insi"; echo '%%'; cat "$pkg/linux/inputs.txt"; } | ./emit > inputs
sha256sum --check "$pkg/piece-sha256.txt"
chmod 700 piece
./piece < inputs | od -An -v -td8 -w8 | tr -d ' ' | cmp - reference
wc -c piece piece.wasm piece.o arm64.o piece.obj
```

### 5. Compare WebAssembly results with the same reference

With WABT 1.0.36 and GNU xargs installed, these commands run all 16
inputs against the exported function. WABT prints the integer bit
patterns as unsigned decimal. The conversion below preserves all 64
bits on the way back to signed decimal. Both comparisons with
`reference` are silent on success.

```sh
wasm-validate piece.wasm
od -An -v -tu4 -w4 inputs | tr -d ' ' |
  xargs -I@ wasm-interp piece.wasm -r piece -a i32:@ |
  cut -d: -f3 | xargs printf '%016X' | basenc --base16 --decode |
  od -An -v --endian=big -td8 -w8 | tr -d ' ' | cmp - reference
```

The files are in `$work`. The three object format guides above show
the optional LLVM inspection and linking commands. No generated files
are needed in the checkout after testing.

## How the front end fits the bootstrap

The two passes keep each program inside the existing eight-function,
256-instruction limits. The layout pass compares fixed strings as
big-endian words of at most eight bytes. In order, these are
`fn piece`, `(x)\n    `, `if x < `, eight spaces, `x*`, `\n    els`
and `e\n`. It retains the LF after each number or pair of numbers.
For the original function the intermediate integers spell
`-10\n-3+7\n125-50\n`. The cursor holds the first arm's line break
and a position in base 128. Once past that break, the source index
skips the 19 fixed bytes of the else line and the next arm prefix.

The decimal scanner visits up to three digits. Its cursor packs
`1024 × end + magnitude`. A completed token packs
`2048 × end + 1000 + signed value`. The five cached tokens fit in
the evaluator's private integer view. The pass checks separators
and requires the last bias to end immediately before the final LF.
For example, changing `x*125-50` to `x*125-5000` must fail before
emitting any target. Negative tests also covered a missing operand,
an extra sign, a changed comparison, malformed indentation, a missing
else line, extra trailing input and out-of-range target fields.

This is a compiler for one bounded function shape. The original
Linux bootstrap still supplies the evaluator and binary emitter.
Rebuilding either bootstrap from its own source remains open.
