# ASCII text and hexadecimal bytes

Both modules use the [stock launcher](../bootstrap/launcher/README.md)
and take seven function slots each. Compose one with an application
or invoke it directly. All offsets count bytes from zero. The names
below form the public API. The remaining functions are internal helpers.

## ASCII case and trimming

[Text source](text.insi) works on unsigned bytes. A scalar byte must be
in 0–255. Case conversion preserves punctuation, NUL and all bytes above
127. The functions have no Unicode or locale rules.

| Call | Result |
| --- | --- |
| `ascii_lower(65)` | `97`. Map A–Z to a–z. |
| `ascii_upper(122)` | `90`. Map a–z to A–Z. |
| `ascii_space(10)` | `1` for bytes 9–13 and 32, otherwise `0`. |
| `ascii_trim_start("  A  ")` | `2`. Skip leading ASCII whitespace, up to the full length. |
| `ascii_trim_end("  A  ", 2)` | `3`. Drop trailing whitespace from the suffix beginning at the supplied start and return its exclusive end. Require `0 <= start <= len(source)`. |
| `ascii_trim("  A  ")` | `[2,3]`. Return both bounds of the trimmed view. Empty input gives `[0,0]` and all-whitespace input gives `[length,length]`. |

The start fold advances only while its position matches the current
index. After the first non-space byte the divisor exceeds one, so a
later space contributes zero. The end fold remembers the position
after the last non-space byte. Both scans use constant storage.

[Normalize a tag](examples/normalize_tag.insi) uses those bounds to
emit lowercase byte values. It preserves internal spaces. The trimmed
tag must contain 1–32 bytes. For input that could trim to an empty
range, use `ascii_trim` first.

## Hexadecimal codec

[Codec source](codec.insi) accepts uppercase and lowercase ASCII hex
digits. Blanks, separators, prefixes and non-ASCII digits are invalid.
The launcher's `hex"..."` input notation passes raw bytes.

| Call | Result |
| --- | --- |
| `hex_nibble("aF", 1)` | `15`. Decode the digit at one offset. |
| `hex_read("id:FF", 3)` | `255`. Decode two digits starting at the offset, high digit first. |
| `hex_digit(10)` | `97`, the byte value of lowercase a. Accept a nibble from 0 through 15. |
| `hex_decode("00aBfF")` | `[0,171,255]`. Require 2–64 digits in whole pairs. |
| `hex_encode(hex"00abff")` | `[48,48,97,98,102,102]`. Encode 1–16 raw bytes as lowercase hexadecimal ASCII byte values. |

The scalar readers check just the requested digits. Missing bytes or
invalid offsets fail. The [RGB example](examples/rgb24.insi) checks for
exactly six digits and packs the three decoded bytes into an integer.
For example, `rgb24("Ff8000")` gives `16744448`.

## Run the examples

[Verify and unpack the launcher](../bootstrap/launcher/README.md#unpack-and-try-it)
as `./insi` on Linux x86-64. From the repository root, use a fresh
directory so every result has a new filename.

```sh
mkdir text-demo
cp stdlib/text.insi stdlib/codec.insi stdlib/examples/normalize_tag.insi stdlib/examples/rgb24.insi text-demo/
cp stdlib/examples/text.txt stdlib/examples/codec.txt stdlib/examples/rgb24.txt text-demo/
cd text-demo
../insi compose text.insi normalize_tag.insi tag.insi
../insi compose codec.insi rgb24.insi color.insi
../insi run tag.insi text.txt text.out
../insi run color.insi codec.txt codec.out
../insi run color.insi rgb24.txt rgb24.out
cat text.out codec.out rgb24.out
```

Expected output for the [text](examples/text.txt), [codec](examples/codec.txt)
and [RGB](examples/rgb24.txt) records in order.

```text
[0,0]
[3,3]
[6,7]
[1,3]
[105,110,115,105,32,52,50]
[97,0,255,122]
[0,171,255]
[48,48,97,98,102,102]
[1,35,69,103,137,171,205,239]
[52,57,54,101,55,51,54,57]
0
65280
16744448
16777215
31
102
```

A frame holds at most 4,096 bytes including source. Up to 32 records
share 8,192 work units. A byte view holds up to 64 bytes and a vector
result has 1–32 lanes, with 64 result lanes per batch. Keep scalar
and vector results in separate runs. To check error handling, replace
the second record of a fresh copy of the codec input with
`hex_decode("FG")` or `hex_decode("FFF")`. Each fails at record 2
and the launcher leaves the requested output file absent.
