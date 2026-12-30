# InsiLang lexer leaf

The [InsiLang identifier rules](identifier_bytes.insi) classify ASCII bytes: `S` can
start or continue a name, `D` can only continue it, and `.` cannot appear in a name.
These rules live in source, not in the seed. The [decimal rules](decimal_bytes.insi)
use the same primitive for decimal digits and horizontal whitespace.

```insi
byteclass
    65..90 "S"
    95..95 "S"
    97..122 "S"
    48..57 "D"
else
    "."
```

On Linux x86-64, `sum_2+=7` produces `SSSSD..D` with the identifier rules.
The decimal rules label `a9 2` as `.DWD`. See
[the exact commands](../README.md).

## Bootstrap-only primitive

Start with `byteclass` on its own line. Each of one to 32 rules has four
leading ASCII spaces, an inclusive `lo..hi` range from 0 to 255, one or more
spaces, and a quoted single printable ASCII byte. No escapes are supported.
Use `else` at column zero and a default label indented four spaces.
Ranges must be disjoint; all rules are checked before any output.

The seed receives the `.insi` source followed by a separate line containing
`%%`, then a raw byte payload. The separator is transport framing, not a
line in the InsiLang source. LF and CRLF are accepted in the source. The
payload has no encoding or newline requirements. Empty input is allowed.
For each payload byte, emit the matching label (or the default) and then
end the whole result with one newline. Nothing from the payload is parsed
as code.

The combined frame is bounded at 4,096 bytes, with at most 256 payload bytes.
Disjoint ranges limit successful construction of the lookup table to
256 entries. The seed checks the payload extent before producing output.
Malformed source, overlapping ranges, or exceeded bounds return an English
diagnostic and no partial output.

## Bootstrap-only spans

Add `spans "S" "D"` after the default label to find maximal runs that
start on `S` and continue on either `S` or `D`. Both labels use the same
single printable ASCII character syntax as a rule label. The directive
is optional. Without it, the starter still returns one label per byte.

The [identifier-span rule](identifier_spans.insi) returns `0:5` for
`sum_2+=7`. Change only the directive to `spans "D" "D"` and the
[decimal-span rule](decimal_spans.insi) returns `4:5` and `7:8` for the same
input. Each line is a zero-based `start:end` byte range with an exclusive
end. No match produces no output. The cursor scans each bounded payload
once after validating the rules. Each record is at most eight bytes;
a 256-byte payload can have at most 128 spans.

This is the lexer stage that groups labels into spans. It does not parse
strings, comments, punctuation, decimal syntax, or malformed identifiers
in context. For example, it finds the name span within `9abc` rather than
validating the expression. These bootstrap-only directives are not general
language syntax. A full lexer still needs cursor functions and token
context in InsiLang.
