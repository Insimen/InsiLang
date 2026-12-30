# Standard Base64

Compile [io.insi](io.insi), [base64.insi](base64.insi) and the program
together, in that order, with the [native compiler](../../compiler/README.md).
Both writers take an output byte index and an immutable byte view. They
return the next free index. Empty input leaves the index unchanged.

| Writer | Result |
| --- | --- |
| `write_base64(index, source)` | Encode arbitrary bytes using the [RFC 4648 section 4](https://www.rfc-editor.org/rfc/rfc4648#section-4) alphabet, including `+` and `/`. Emit required `=` padding and no line breaks. |
| `write_decoded_base64(index, source)` | Decode a canonical standard Base64 string to raw bytes, including any NUL or non-UTF-8 bytes. |

## Example

```insi
fn main(n)
    let first = write_bytes(0, "encoded:")
    let encoded = write_base64(first, "Insi")
    let second = write_bytes(encoded, " decoded:")
    write_decoded_base64(second, "SW5zaQ==")
```

This writes `encoded:SW5zaQ== decoded:Insi` with no trailing newline.
To encode standard input, use `write_base64(0, bytes(0, n))` as the
body of `main`. For decoding use `write_decoded_base64(0, bytes(0, n))`.

| Raw ASCII | Encoded ASCII |
| --- | --- |
| `f` | `Zg==` |
| `fo` | `Zm8=` |
| `foo` | `Zm9v` |
| `foob` | `Zm9vYg==` |
| `fooba` | `Zm9vYmE=` |
| `foobar` | `Zm9vYmFy` |

## Input checks and limits

The decoder requires a multiple of four bytes. It rejects whitespace,
including a trailing newline, and the URL-safe alphabet's `-` and `_`.
Only the final group may contain padding. Two trailing equals signs
require four zero low bits in the second digit. One trailing equals
sign requires two zero low bits in the third digit. Thus `Zh==` and
`Zm9=` fail. A malformed group aborts the program before stdout is
published, even when earlier groups succeeded.

The writers split on group boundaries and process at most 256 groups
per fold. They allocate no intermediate vectors. The native input limit
of 65,536 bytes permits up to 87,384 bytes of encoded output, or up to
49,152 bytes of decoded output. A full-size encoded result therefore
exceeds the input limit of a second process. Keep the total output
within the runtime's 1 MiB buffer.
