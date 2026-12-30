# UTF-8 validation and counting

Include [utf8.insi](utf8.insi) before a program for the
[native compiler](../../compiler/insic.insi). This module accepts a
`[byte]` view of the entire input or any slice of it. A slice must
start and end on scalar boundaries to form valid UTF-8.

| Call | Result |
| --- | --- |
| `utf8_valid(source)` | 1 for well-formed UTF-8, 0 otherwise |
| `utf8_size(source)` | Number of Unicode scalar values, or −1 for malformed input |
| `utf8_count(source)` | Number of Unicode scalar values, or fail with `Invalid UTF-8.` |

Use `utf8_size` to check and count in a single pass when your program
handles errors itself. An empty view is valid and contains zero scalars.
The scanner accepts NUL, counts a leading byte order mark as one scalar
and leaves normalization unchanged. It rejects stray continuations,
truncated sequences, overlong encodings, surrogate code points and
values above U+10FFFF.

Combine [io.insi](io.insi), [utf8.insi](utf8.insi) and the following source
to print a strict count.

```insi
fn main(n)
    let count = utf8_count(bytes(0, n))
    write_lf(write_int(0, count))
```

The input `A😁é€` without a final line feed has 10 bytes and 4 scalars.
An e followed by a combining acute accent has 2 scalars even though it
usually displays as a single character.

The scanner visits each byte at most once, carries the decoder state
across blocks of up to 256 bytes and requires no scratch slots or arrays.
At the 65,536-byte native input limit, splitting the range in half takes
eight levels. A four-byte scalar starting at byte offset 255 is valid even
when it spans two blocks.
