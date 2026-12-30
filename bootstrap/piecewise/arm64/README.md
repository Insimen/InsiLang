# ARM64 ELF target for Linux and Android native hosts

[The layout writer](layout.insi) puts the [Apple target’s](../apple/README.md) same 40
instruction bytes in a **552-byte little-endian AArch64 relocatable object**. Call ELF
symbol `insi_piece_v0` without a leading underscore. It takes a signed 32-bit integer,
returns a signed 64-bit integer, and needs no runtime library because it only uses
registers.

## Build

Use the [piecewise build](../README.md) to generate the instruction
batch once from [the encoder](../apple/piece.insi) and
[its five records](../apple/text.txt). Keep exactly 40 output bytes.
Generate the other three parts separately with the
[binary emitter](../../bytes/README.md) and `arm64/layout.insi`.
Concatenate all four successful outputs in this order.

| File bytes | Input | Contents |
| --- | --- | --- |
| 0–63 | [header.txt](header.txt) | ELF64 header for a relocatable AArch64 object |
| 64–103 | Shared ARM64 instructions | Executable, read-only code |
| 104–295 | [tables.txt](tables.txt) | Three symbols, one shared string table and the null section header |
| 296–551 | [sections.txt](sections.txt) | Section headers for `.text`, `.symtab`, `.strtab` and `.note.GNU-stack` |

The `span` helper computes sizes and offsets that include all ten
instructions. The symbol table contains a null entry, the local ARM64
code mapping symbol `$x` and the global function. The empty stack marker
requests no executable stack. Only the code bytes change with the model.
The metadata records describe this layout and are fixed build inputs.

## Inspect and cross-link

On Linux x86-64, LLVM 19.1.7 read both objects and linked both as
AArch64 shared libraries. For one generated `arm64.o` and its original
instruction batch saved as `text` in a fresh directory, repeat with

```sh
llvm-readelf-19 -h -S -s -r arm64.o
llvm-objdump-19 -d arm64.o
ld.lld-19 -m aarch64elf -shared -z defs -z noexecstack -z max-page-size=16384 \
    -soname libpiece.so -o libpiece.so arm64.o
llvm-readelf-19 -l -d --dyn-syms -r libpiece.so
llvm-objcopy-19 --dump-section .text=linked.text libpiece.so copy.so
cmp text linked.text
```

| Source | Object SHA-256 |
| --- | --- |
| [Baseline](../piece.insi) | `75f5665a5f5352cba8c1ea37e951712262c7f42a06c819e1fbf00a5cea978040` |
| [Changed](../changed.insi) | `d1508fea68a5860ff20e5aac1dafbd5a1234acaa3abde6191676fb0b513debed` |

Each linked library occupied 1,784 bytes with this linker. Its code
matched the original batch byte for byte. Each had one exported
function, no relocations or shared library dependencies, a
non-executable stack and 16 KiB load segment alignment. The sizes
measure file storage. Runtime RAM depends on the host and loader.

Execution on ARM64 Linux and Android remains unverified. Android
integration still requires an `arm64-v8a` host, native bindings,
packaging and device testing.
