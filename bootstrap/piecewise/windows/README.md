# Windows x64 target

[windows.insi](windows.insi) writes a **144-byte COFF object** with one public
function, `insi_piece_v0`. Under the Windows x64 convention, the signed 32-bit
argument arrives in ECX and the signed 64-bit result leaves in RAX. Link the object
into a host or export the function from a DLL.

Follow the [piecewise build](../README.md) and substitute one descriptor
snapshot for every `MODEL` in [windows.txt](windows.txt). Submit all 18
records together to the [binary emitter](../../bytes/README.md). Each
model-dependent record checks all five fields against −999 through 999.
An invalid record withholds the whole object.

| File bytes | Contents |
| --- | --- |
| 0–19 | AMD64 COFF header with a zero timestamp |
| 20–59 | One read-execute `.text` section requesting 16-byte alignment |
| 60–71 | Sign-extend the input, compare against the signed threshold and branch to offset 88 on greater than or equal |
| 72–87 | Multiply by the first factor, add the first bias, return and pad |
| 88–101 | Multiply by the other factor, add the other bias and return |
| 102–107 | Zero padding outside the code section |
| 108–125 | One external function symbol |
| 126–143 | String table with the symbol name |

The five signed 32-bit constants start at offsets 64, 75, 81, 91 and
97. The signed word `-28570` encodes the two-byte padding `66 90`.
Multiplication and addition use 64 bits, with result magnitude bounded
by `2^31 × 999 + 999`. This leaf function makes no calls, uses no
stack frame and needs no relocations or external data.

## Link verification

LLVM 19.1.7 on Linux x86-64 decoded both objects and linked each into
a DLL with one export and no imports. Repeat these checks on a generated
`piece.obj` in a fresh directory.

```sh
llvm-readobj-19 --file-headers --sections --symbols piece.obj
llvm-objdump-19 -d piece.obj
lld-link-19 /dll /noentry /machine:x64 /nodefaultlib /export:insi_piece_v0 /out:piece.dll piece.obj
llvm-readobj-19 --coff-exports --coff-imports piece.dll
```

| Source | Object SHA-256 |
| --- | --- |
| [Baseline](../piece.insi) | `46d9a92fac670636addf47ff9bd31c131c9410468d85babb9301d11c2794d599` |
| [Changed](../changed.insi) | `263bb6fb987af5751ed9bc8392da5ccb210a6dcfa8ca43bff9ff97e7d04976b4` |

The emitter rejected four and six fields, values −1000 and 1000, and
an invalid arm in record 13 with exit status 2 and zero output bytes.
Execution on Windows remains unverified.
