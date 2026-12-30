# Signed decimal fields and line totals

Use [decimal.insi](decimal.insi) on an immutable byte view. It works
independently of the other modules. To print the result, include
[io.insi](io.insi) as well.

| Function | Result |
| --- | --- |
| `parse_decimal(source, start, end)` | Parse one signed integer from a nonempty range. The byte offset `start` is inclusive and `end` is exclusive. |
| `sum_decimal_lines(source)` | Sum one or more signed integers in input order. Use LF or CRLF between lines. A final line ending is optional. |

Each number requires at least one ASCII digit and may begin with a
single minus sign. Leading zeros and negative zero are valid. The parser
rejects spaces, plus signs, decimal points, empty fields, blank lines and
a lone carriage return. Offsets are relative to the view and must satisfy
`0 <= start < end <= len(source)`. Every input value and running sum must
fit a signed 64-bit integer, even if a later number would bring the total
back into range.

For example, `parse_decimal("id=-0042!", 3, 8)` gives −42. The parser
accumulates digits as a nonpositive value, allowing the signed minimum
without forming its positive magnitude. A line contributes once at its
first byte, even when it spans multiple blocks. The scan and digit folds
run in linear time and use no vectors, scratch slots or copies of the
input. Direct line scans take at most 128 steps before a split. Longer
ranges split in half so call depth stays bounded even for one 65,536-byte
number with leading zeros.

## Try the line total

Use the verified [Linux compiler](../../compiler/README.md#reproduce-the-compiler)
in the same terminal at the repository root. The
[example](../../compiler/tests/decimal.insi) prints only the final sum
and a line feed.

```sh
cat stdlib/native/io.insi stdlib/native/decimal.insi compiler/tests/decimal.insi | "$work/insic" > "$work/sum-decimal"
chmod 700 "$work/sum-decimal"
printf '2147483648\r\n-2147483648\n42' | "$work/sum-decimal"
printf '%s\n' '-9223372036854775808' '9223372036854775807' | "$work/sum-decimal"
head -c 65534 /dev/zero | tr '\000' 0 > "$work/long-decimal"
printf '42' >> "$work/long-decimal"
"$work/sum-decimal" < "$work/long-decimal"
```

Expect `42`, `-1` and `42` on separate lines. The final input fills
the entire native input buffer.

## Rejection checks

A blank line and a running overflow must each exit with status 2
and leave stdout empty.

```sh
status=0
printf '1\n\n2' | "$work/sum-decimal" > "$work/rejected-total" || status=$?
test "$status" = 2
test ! -s "$work/rejected-total"
status=0
printf '%s\n' '9223372036854775807' '1' '-1' | "$work/sum-decimal" > "$work/rejected-total" || status=$?
test "$status" = 2
test ! -s "$work/rejected-total"
```
