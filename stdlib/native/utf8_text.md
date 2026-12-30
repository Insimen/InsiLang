# UTF-8 scalar access and slicing

Combine [io.insi](io.insi), [utf8.insi](utf8.insi) and
[utf8_text.insi](utf8_text.insi) before your program. The library
distinguishes **byte offsets** from **scalar positions**. Both start at
zero. Ranges include `first` and exclude `stop`.

| Call | Result |
| --- | --- |
| `utf8_try_decode(source, index)` | Scalar starting at byte offset `index`, or −1 for an invalid offset or encoding |
| `utf8_decode(source, index)` | Same scalar, with failure on an invalid offset or encoding |
| `utf8_next(source, index)` | Byte offset immediately after the scalar starting at `index` |
| `utf8_scalar_valid(value)` | 1 for U+0000 through U+10FFFF excluding U+D800 through U+DFFF, otherwise 0 |
| `utf8_width(value)` | Number of UTF-8 bytes for a valid scalar, from 1 to 4 |
| `utf8_offset(source, ordinal)` | Byte offset at a scalar position, including the position at the end |
| `utf8_slice(input_start, input_count, first, stop)` | A zero-copy `[byte]` slice of the original input, using scalar positions within `bytes(input_start, input_count)` |
| `write_utf8_scalar(index, value)` | Write one scalar to the output buffer and return the next byte offset |
| `write_utf8_range(index, source, first, stop)` | Write the selected scalar range from a byte view or text literal and return the next byte offset |

Decoding and stepping inspect just one scalar, at most four bytes.
They reject a continuation byte at the starting index, a truncated
sequence, an overlong encoding, an encoded surrogate or a value beyond
U+10FFFF. Use `utf8_try_decode` for recoverable errors. For a sequential
scan, advance by `utf8_width(value)` after decoding each scalar.

Offset, slice and range calls validate the whole supplied view, including
bytes outside the selected range. An empty range at any valid scalar
boundary is allowed. Slicing takes the original input's byte start and
length because the native `bytes` primitive creates views into stdin.
The other accessors work on any `[byte]` view. Writers compose with
[buffered output](README.md) and preserve NUL bytes.

The operations allocate no arrays and use no scratch slots. A range
operation walks the view once to locate and validate its boundaries.
Writing then copies only the selected bytes. The scan divides long
ranges into folds of at most 256 iterations and supports the full
65,536-byte input. Positions count Unicode scalars, so a letter followed
by a combining mark occupies two positions.

## Example

Given `A😁é€` without a trailing newline, the four scalars start at
byte offsets 0, 1, 5 and 7. The following program writes `😁é!` and LF.

```insi
fn main(n)
    let middle = utf8_slice(0, n, 1, 3)
    let next = write_bytes(0, middle)
    write_lf(write_utf8_scalar(next, 33))
```

## Reproduce the tests on Linux x86-64

From the repository root, continue in the [native compiler build
session](../../compiler/README.md) with `$work/insic` available.
The [test program](../../compiler/tests/unicode.insi) checks valid
and invalid offsets, a slice with a nonzero input start, empty ranges,
scalar limits, malformed input and a four-byte sequence spanning a
block boundary.

```sh
set -euo pipefail
cat stdlib/native/io.insi stdlib/native/utf8.insi stdlib/native/utf8_text.insi \
    compiler/tests/unicode.insi | "$work/insic" > "$work/unicode"
chmod 700 "$work/unicode"
printf 'A\xf0\x9f\x98\x81\xc3\xa9\xe2\x82\xac' > "$work/sample"
"$work/unicode" < "$work/sample" > "$work/actual"
cmp "$work/sample" "$work/actual"
printf '\x00\x7f\xc2\x80\xdf\xbf\xe0\xa0\x80\xed\x9f\xbf\xee\x80\x80\xef\xbf\xbf\xf0\x90\x80\x80\xf4\x8f\xbf\xbf' > "$work/edges"
"$work/unicode" < /dev/null > "$work/actual"
cmp "$work/edges" "$work/actual"
(
    head -c 255 /dev/zero
    printf '\xf4\x8f\xbf\xbf'
    head -c 65277 /dev/zero
) > "$work/full"
"$work/unicode" < "$work/full" > "$work/actual"
cmp "$work/full" "$work/actual"
```

These four cases exercise a surrogate encoding, an invalid scalar to
write, reversed bounds and a truncated suffix outside the requested
range. Each invocation must return status 2 and publish zero bytes,
including when the program already buffered a byte.

```sh
status=0
printf '\xed\xa0\x80' | "$work/unicode" > "$work/actual" || status=$?
test "$status" -eq 2
test ! -s "$work/actual"
status=0
printf '%s' '-' | "$work/unicode" > "$work/actual" || status=$?
test "$status" -eq 2
test ! -s "$work/actual"
status=0
printf '?' | "$work/unicode" > "$work/actual" || status=$?
test "$status" -eq 2
test ! -s "$work/actual"
status=0
printf '#\xc2' | "$work/unicode" > "$work/actual" || status=$?
test "$status" -eq 2
test ! -s "$work/actual"
```
