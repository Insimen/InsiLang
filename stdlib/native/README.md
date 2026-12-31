# Native standard library

Read [decimal ranges and line totals](decimal.md) without temporary arrays. Use
[Unicode text](utf8_text.md) to decode scalars, return views into the original bytes,
or write a validated UTF-8 range. Convert [Gregorian dates](calendar.md) to and from
Unix days and print them as YYYY-MM-DD. Use [UTC timestamps](utc.md) for signed
epoch seconds, strict UTC text and checked second arithmetic. [Path helpers](path.md) extract names and
extensions from either slash style without opening files. [CSV records and field quoting](csv.md) read bounded
quoted or plain fields and produce escaped CSV fields without opening files.

The same modules work with [all compiler targets](../../compiler/targets/README.md),
including WebAssembly. Use [binary integers](binary.md) for signed
64-bit and unsigned 16-bit and 32-bit fields in either byte order.
[Standard Base64](base64.md) converts binary input to ASCII and rejects
incorrect padding on decode. The [wire test](../../compiler/tests/wire.insi)
checks byte-for-byte results across targets.

Use [UTF-8 validation and counting](utf8.md) for byte views and
[web writers](web.md) to escape HTML text, quote JSON strings or
encode URL components. All modules use the native InsiLang compiler.
A separate Linux x86-64 server-only module provides [named read-only file
capabilities](../server/capability_file.md) through trusted inherited regular-file
descriptors; it does not open paths.

## Buffered output

Place [io.insi](io.insi) before your program in one source unit for the
[Linux x86-64 compiler](../../compiler/README.md). Start at byte index
zero. Each writer returns the next free index. Pass that index to the
next writer, then return the final index from `main` to publish exactly
that many bytes on standard output.

| Call | Output |
| --- | --- |
| `write_byte(index, byte)` | One raw byte from 0 through 255 |
| `write_lf(index)` | One line feed, byte 10 |
| `write_int(index, value)` | A signed 64-bit decimal integer in ASCII, up to 20 bytes |
| `write_bytes(index, source)` | The exact bytes of a `[byte]` input view, including any zeros |
| `write_ints(index, values)` | A nonempty `[int]` view as comma-separated decimals without brackets |
| `write_octets(index, values)` | Raw bytes from an `[int]` view, checking each value is in 0–255 |

For example, with the three input bytes `sum`, this program returns
`sum:42,-7,0` followed by a line feed.

```insi
fn main(n)
    let end = write_bytes(0, bytes(0, n))
    let start = write_byte(end, 58)
    let numbers = write_ints(start, [42, -7, 0])
    write_lf(numbers)
```

An empty byte view leaves the index unchanged. Longer byte views split
into ranges of at most 256 bytes per fold. Decimal formatting keeps
intermediate values nonpositive so it can print `-9223372036854775808`.
The writers use the compiler's checked `send` primitive. Out-of-bounds
writes and invalid byte values fail before the output is published.
The library requires no scratch slots. The `io_` helpers are internal.

For example, include [codec.insi](../codec.insi) and use
`write_octets(0, hex_decode("410042"))` to produce the three bytes
`41 00 42` in hex, including the embedded zero.

See [sum signed decimal lines](../../examples/selfhost/README.md) for a
complete program and input fixtures.
