# Run the InsiLang starter

Run short expressions with the **4,596-byte Linux x86-64 starter**. Decode it from
[plain hexadecimal](linux-x86_64.hex); no assembler, compiler, interpreter, or
third-party runtime is needed. It reads source on standard input and prints a number,
a selected string, byte classifications, or byte spans. It is not a general compiler.
For user-defined functions, immutable arrays, bounded loops, and equality guards, use
the separate [source evaluator](evaluator/README.md).

Run this from the repository root on Linux x86-64 with GNU coreutils:

```sh
(
    set -eu
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    seed=$(mktemp ./.insilang-seed.XXXXXXXX)
    trap 'rm -f -- "$seed"' 0
    tr 'a-f' 'A-F' < bootstrap/linux-x86_64.hex | basenc --base16 --decode > "$seed"
    printf '%s  %s\n' '795f574fa4b49f3ef74d505b420d99538700b4d0d355c347d2233adb12d6ffdc' "$seed" | sha256sum --check --status
    chmod 700 "$seed"
    "$seed" < examples/first_steps.insi
    "$seed" < examples/seed_signed_dot.insi
    "$seed" < examples/branch_score.insi
    "$seed" < examples/branch_score_fallback.insi
    { cat bootstrap/lexer/identifier_bytes.insi; printf '%s\n' '%%'; printf 'sum_2+=7'; } | "$seed"
    { cat bootstrap/lexer/decimal_bytes.insi; printf '%s\n' '%%'; printf 'a9 2'; } | "$seed"
    { cat bootstrap/lexer/identifier_spans.insi; printf '%s\n' '%%'; printf 'sum_2+=7'; } | "$seed"
    { cat bootstrap/lexer/decimal_spans.insi; printf '%s\n' '%%'; printf 'sum_2+=7'; } | "$seed"
    { cat examples/support_queue/batch_model.insi
      printf '%s\n' '%%' '[18, 3, 0]' '[-4, 4, 1]' '[5, 4, 1]'
    } | "$seed"
    { cat examples/support_queue/batch_model.insi; printf '%s\n' '%%' '[6, 4, 1]'; } | "$seed"
)
```

Verified outputs, in order: `11`, `-23`, `pass`, `try again`,
`SSSSD..D`, `.DWD`, `0:5`, `4:5`, `7:8`, followed by four model decisions:
`prioritize`, `standard queue`, `standard queue`, and `prioritize`. The
same model file serves both frames.

## What runs

- A single expression `dot([integers], [integers])`, or one `let` binding
  of that dot result followed by `if name > integer` and `else`.
  The condition must refer to the declared name. Identifiers are
  case-sensitive ASCII names of 1–48 bytes. Letters and underscores can
  start a name; digits can follow. `let`, `if`, `else`, `true`, `false`,
  `dot`, `at`, and `matvec` are reserved.
- Start at column zero. Inside a line use ASCII spaces; within the
  conditional, put one quoted text literal in each arm, indented exactly
  four spaces, with `else` aligned to `if`. Blank lines between statements
  and trailing blank lines are allowed. LF and CRLF are supported. Each
  text result can contain up to 256 printable ASCII bytes without escapes.
- A program has at most 4,096 input bytes. Both vectors are nonempty,
  equal-length, and have at most 32 lanes. Lane values are integers in
  −4,096 to 4,096. The comparison threshold and the exact dot result
  must be in −16,777,216 to 16,777,216. Products and sums are exact
  integers in this domain, and all accepted results are exactly
  representable in float32.
- The starter validates both arms even if only one text result is
  selected. Reject malformed input, shape or range violations, unknown
  names, and unsupported syntax without returning a partial result.
  For invalid source, print an English diagnostic to standard error
  and exit with status 2.

For a bounded model batch, replace the second literal vector with `input`
in the named dot-result form. The two text arms are parsed once. Finish
the source with a newline, then send a line containing `%%`, followed by
one to 32 feature vectors, one per line. Each record must have exactly the
same lane count as the weights. The same integer and dot-result bounds
apply. The starter validates every record before emitting one label per
row in order; any failure produces no partial decisions. This is a
bootstrap-only input primitive, not a general host input API. See
[the scoring example](../examples/support_queue/README.md).

The [bootstrap lexer primitive](lexer/README.md) accepts InsiLang
`byteclass` rules followed by a separately framed raw byte payload. An
optional `spans` directive groups selected labels into byte ranges. These
are bootstrap-only features, not part of the arithmetic or conditional
grammar. Comments,
additional statements, nesting, decimal float literals, other operators,
and more than one binding are not supported by this starter. These limits
do not replace the [language specification](../docs/language-first.md).

The hand-encoded ELF has a two-page read/execute mapping, a separate read/write mapping, a
non-executable stack, no linked libraries, and the same 12 KiB zero-backed
scratch segment as the first starter. That is not a process memory
measurement. Its only system calls read stdin, write stdout or stderr,
and exit. No generated executable is checked in.

## Validation

2,169 direct checks passed on Linux x86-64: 1,138 earlier starter
regressions; 510 prior scoring checks; and 521 new batch checks,
including fixed and randomized model inputs, framing, and no partial
output on late invalid rows. The [batch benchmark](../examples/support_queue/batch_benchmark.md)
measures equal record counts separately from correctness testing.
