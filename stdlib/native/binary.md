# Binary integers

Include [binary.insi](binary.insi) before your program. This portable
module uses only InsiLang's checked byte views, integer operations and
output buffer. It needs no other library modules or scratch slots.
Choose the byte order of the data explicitly on every platform.

| Field | Little-endian reader and writer | Big-endian reader and writer |
| --- | --- | --- |
| Unsigned 16-bit | `read_u16_le`, `write_u16_le` | `read_u16_be`, `write_u16_be` |
| Unsigned 32-bit | `read_u32_le`, `write_u32_le` | `read_u32_be`, `write_u32_be` |
| Signed 64-bit | `read_i64_le`, `write_i64_le` | `read_i64_be`, `write_i64_be` |

A reader takes `(source, index)` and returns one integer. The offset is
zero-based relative to the supplied `[byte]` view. Unaligned fields are
allowed. A negative offset or a field extending beyond the view fails.

A writer takes `(index, value)`, stores the bytes in the output buffer
and returns the next free offset. Start at 0 and pass each returned
offset to the next writer. Return the last offset from `main` to publish
the result. The field must fit entirely in the 1 MiB output buffer.

Unsigned fields accept 0 through 65,535 or 4,294,967,295 respectively.
Out-of-range values fail before any field bytes are written. Signed
fields use two's complement and accept the entire signed 64-bit range,
including −9,223,372,036,854,775,808. Reading starts with a sign-extended
high byte for signed fields. Writing removes the low byte before division
so negative values round correctly without negating the signed minimum.

## Convert a packet header

The following program reads a big-endian identifier and length from the
first six bytes and writes them in little-endian order. Extra input bytes
are ignored. A short header fails before publication.

```insi
fn main(n)
    let packet = bytes(0, n)
    let id = read_u16_be(packet, 0)
    let size = read_u32_be(packet, 2)
    let next = write_u16_le(0, id)
    write_u32_le(next, size)
```

For input bytes `12 34 89 AB CD EF` in hexadecimal, the output bytes are
`34 12 EF CD AB 89`. Each field takes one pass over 2, 4 or 8 bytes.
The `binary_` helpers are internal.
