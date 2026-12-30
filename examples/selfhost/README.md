# Native programs

[Rebuild the compiler](../../compiler/README.md#reproduce-the-compiler), then stay in
the same terminal at the repository root. Start with [hello.insi](hello.insi),
[sum.insi](sum.insi) for integer input, or [web.insi](web.insi) for UTF-8 encoding.

```sh
cat stdlib/native/io.insi examples/selfhost/hello.insi | "$work/insic" > "$work/hello"
cat stdlib/native/io.insi examples/selfhost/sum.insi | "$work/insic" > "$work/sum"
cat stdlib/native/*.insi examples/selfhost/web.insi | "$work/insic" > "$work/web"
chmod 700 "$work/hello" "$work/sum" "$work/web"
"$work/hello" < /dev/null
"$work/sum" < examples/selfhost/numbers.txt
printf '%s' 'Coffee & <café> "A"' | "$work/web" > "$work/web.txt"
cmp "$work/web.txt" examples/selfhost/web.txt
cat "$work/web.txt"
```

Expect `Hello, InsiLang!`, then `42` and [three lines](web.txt)
containing HTML text, a quoted JSON string and an encoded URL component.
See [the web library](../../stdlib/native/web.md) for how to use each
output safely. The program reads stdin to EOF and writes to stdout.

## Sum signed decimal lines

For the full 65,536-byte input range and CRLF support, use
[the decimal library](../../stdlib/native/decimal.md). The smaller
example below implements its own parser to demonstrate the language.

Compile [the native output library](../../stdlib/native/io.insi)
followed by [sum.insi](sum.insi) as one source unit with the Linux
x86-64 self-hosting compiler. Feed the program one file on standard input.
It accepts 1–64 bytes containing one or more signed 64-bit decimal
integers, one per line. Use ASCII digits with an optional leading
minus. Leading zeros are allowed. Separate lines with LF and optionally
end the last line with LF. Spaces, empty lines and plus signs are invalid.

| Input | Expected result |
| --- | --- |
| [Five readings](numbers.txt) | `42` followed by LF |
| [Negative total](negative.txt) | `-9` followed by LF |
| [Signed minimum without final LF](minimum.txt) | `-9223372036854775808` followed by LF |
| [Lone minus on the second line](invalid.txt) | Reject with no output |
| [Maximum plus one](overflow.txt) | Reject with no output |

The parser accumulates nonpositive values, leaving `1` available to
signal a bad digit. The formatter also works with nonpositive values so
it can print the signed minimum without negating it. Each integer and
each running total must fit the signed range. The program writes output
only after the last successful addition. The input limit bounds the
recursive calls, and a complete output needs at most 21 bytes.
