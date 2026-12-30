# Run source-defined functions on Linux x86-64

Parse the source once, then run one or more invocation records, each with its own
framing. The evaluator accepts named functions, bounded loops, immutable integer
arrays, byte views, local `let` bindings, checked signed arithmetic, and bounded text
results. It does not know the model, function names, or argument values before it
reads the source and input.

The older [dot, lexer and scoring starter](../README.md) is unchanged.
This is an executable subset, not a full compiler or a self-hosted build.
Only Linux x86-64 was tested. The [frozen machine-code review](bootstrap-review.md)
describes the earlier, pinned evaluator; it is not the map of today's bytes.

## Try it

From the repository root on Linux x86-64 with GNU coreutils:

```sh
(
    set -eu
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    seed=$(mktemp ./.insilang-source.XXXXXXXX)
    trap 'rm -f -- "$seed"' 0
    tr 'a-f' 'A-F' < bootstrap/evaluator/linux-x86_64.hex | basenc --base16 --decode > "$seed"
    printf '%s  %s\n' '62a4291ea7968ea28c39c035b0aa02d1a18127126abc132722eeb96257dcecb7' "$seed" | sha256sum --check --status
    chmod 700 "$seed"
    { cat bootstrap/evaluator/ramp.insi; printf '%s\n' '%%' 'ramp(10, 4)'; } | "$seed"
    { cat bootstrap/evaluator/ramp.insi; printf '%s\n' '%%' 'ramp(-8, 3)'; } | "$seed"
    { cat bootstrap/evaluator/quadratic.insi; printf '%s\n' '%%' 'quadratic(3, -4)'; } | "$seed"
    model=bootstrap/evaluator/weighted_total.insi
    { cat "$model"; printf '%s\n' '%%' 'weighted_total([1, 8, -12], [18, 3, 0])'; } | "$seed"
    { cat "$model"; printf '%s\n' '%%' 'weighted_total([1, 8, -12], [-4, 4, 1])'; } | "$seed"
    classifier=bootstrap/evaluator/classify.insi
    { cat "$classifier"; printf '%s\n' '%%' 'classify([1, 8, -12], [18, 3, 0])'; } | "$seed"
    { cat "$classifier"; printf '%s\n' '%%' 'classify([1, 8, -12], [-4, 4, 1])'; } | "$seed"
    { cat "$classifier"
      printf '%s\n' '%%' 'classify([1, 8, -12], [18, 3, 0])' 'classify([1, 8, -12], [-4, 4, 1])' 'weighted_total([1, 8, -12], [6, 4, 1])'
    } | "$seed"
    { cat bootstrap/evaluator/identifiers.insi
      printf '%s\n' '%%' 'identifier_end("sum_2+=7", 0)' 'identifier_end("9abc!", 1)' 'byte_count(hex"00FF")'
    } | "$seed"
    { cat "$classifier"
      printf '%s\n' '%%' 'classify_text([1, 8, -12], [18, 3, 0])' 'classify_text([1, 8, -12], [-4, 4, 1])' 'weighted_total([1, 8, -12], [6, 4, 1])'
    } | "$seed"
    { cat bootstrap/evaluator/fixed_point.insi
      printf '%s\n' '%%' 'score_hundredths([125,-50],[160,30])' 'score_hundredths([125,-50],[30,160])'
    } | "$seed"
    { cat bootstrap/evaluator/dense_row.insi
      printf '%s\n' '%%' 'dense_row_hundredths([125,-50,-100,75],[160,30],0)' 'dense_row_hundredths([125,-50,-100,75],[160,30],1)'
    } | "$seed"
    { cat bootstrap/evaluator/adjusted_score.insi
      printf '%s\n' '%%' 'adjusted_score([125,-50],[160,30],20)' 'adjusted_score([125,-50],[30,160],20)'
    } | "$seed"
    if { cat "$model"
         printf '%s\n' '%%' 'weighted_total([1, 8, -12], [18, 3, 0])' 'weighted_total([1], [2, 3])'
       } | "$seed"; then
        exit 1
    else
        test "$?" -eq 2
    fi
)
```

Verified numeric output: `16`, `-5`, `22`, `42`, `16`, `1`, `0`, then
`1`, `0`, and `26` from the three-record batch, then `5`, `4`, and `2`
from the [ASCII identifier tool](identifiers.insi), then `prioritize`,
`standard queue`, and `26` in the mixed-result batch, and finally `185`
and `-42` from the [fixed-point example](fixed_point.md), then `185`
and `-137` from the [two-row example](dense_row.md), and `205` and `-22`
from the [two-stage score](two_stage.md). Each result has its own line.
The [weighted-sum source](weighted_total.insi)
produces two scores from different inputs. The [classifier](classify.insi)
returns `1` for a score above 25, `0` otherwise. Its `classify_text`
entry returns the corresponding human-readable label from InsiLang. It rejects unequal
array lengths and scores outside −16,777,216 to 16,777,216 before
assigning a label. The final batch fails on its second record. It writes no scores and
reports `Invocation record 2: Weights and features must have the same length.`
on stderr. The classifier uses supplied weights for exact integer inference, not
training. The identifier tool returns the end-exclusive byte offset
of an ASCII name at the supplied start, or rejects an invalid start.
It walks the bounded remainder even after finding a separator and does
not decode Unicode.

## Executable syntax

- A declaration takes one to three arguments, for example
  `fn name(a, b, c)`. Arguments are signed integers by default. In either
  of the first two positions, write `values: [int]` for an immutable
  integer array or `text: [byte]` for an immutable byte view. The optional
  third argument is always a signed integer. Function results are signed
  integers unless declared `-> text`. Identifiers use
  ASCII letters or underscores, with digits allowed after the first byte.
- A function may start with up to three consecutive scalar
  `let name = expression` bindings. Initializers run once in source
  order before the body and can read only parameters and earlier local
  bindings. Local names are immutable, belong to that call, and cannot
  be reused or shadow parameters or loop variables. A local cannot bind
  an array or byte view. There are no `let` declarations inside branches
  or loop bodies in this seed.
- A function body is one expression, one `for` fold, or one `if`
  with a mandatory `else`. A guard compares two signed integer expressions
  using `==`, `!=`, `<`, `<=`, `>`, or `>=`. Indent `let`, the body and
  `else` four spaces, and the loop body or branch contents eight spaces.
  A numeric function's branch is a scalar expression or
  `fail "message"`. Both branches must be valid source; only the
  selected branch executes.
- A `-> text` function returns one source literal or uses the same
  guard with text literals and optional `fail` branches. A text result
  may contain 0–96 printable ASCII bytes: no escapes, interpolation or
  embedded line breaks. `""` produces an empty output line. Text
  functions may use scalar locals and guards, but they cannot be called
  inside an expression. Text literals are not general values.
- Arithmetic uses signed decimal literals, parameters, earlier function
  calls, parentheses, and checked `+`, `-`, `*`, and `/`. Multiplication
  and division share a precedence level above addition and subtraction;
  operators on the same level evaluate left to right. Signed division
  truncates toward zero. Zero divisors and `-9223372036854775808 / -1`
  are errors. Minus on a literal is supported; general unary operators
  are not.
- `len(view)` returns the number of lanes or bytes. `at(view, index)`
  reads a zero-based integer lane or an unsigned byte (`0` to `255`);
  it rejects a negative or out-of-range index before reading. View
  arguments come from the data frame or a caller's argument of the same
  type. Forwarding a view does not copy it. Earlier declared functions
  called `len` or `at` take precedence over the built-ins.
- A fold `for index in start..limit with total = initial` evaluates its
  bounds once. The range is half-open, requires
  `0 <= start <= limit <= 256`, and returns the initial value when empty.
  Only the body sees the index and the carried value.
- A line containing `%%` ends the source. The data frame contains one
  invocation of a declared function per nonblank line. The previous
  single-record input still works. Records may select different declared
  functions. Supply decimal integers, comma-separated integer arrays,
  or byte views matching the parameters, not expressions. Write a byte
  view as `"ASCII text"` or `hex"00FF"` for raw bytes. Quotes take
  printable ASCII with no escapes; use hex for a quotation mark,
  line break, NUL, or any byte above `0x7F`. Hex accepts uppercase or
  lowercase digits, exactly two per byte and with no separators. `""`
  and `hex""` are valid empty views. Spaces, blank lines, LF and CRLF
  are accepted between records. Tabs and comments are not.

There is no mutation, array or byte-view result, source array or byte
literal, nested block, Boolean value, Unicode decoding, text variable,
text concatenation, or dynamically formed text result in this seed.
Comparisons are supported only in the condition of an `if`. The complete
[weighted classification and identifier prototypes](../prototypes/README.md)
do not yet run.

## Locate a mistake

Source parsing errors report the one-based line where the parser
stopped. LF and CRLF both count as one line; blank source lines count.
The [deliberate typo](diagnostic_typo.insi) in the validation guide returns:

```text
Source line 3: Unknown name or forward function call.
```

After the source divider, errors report the one-based invocation record.
Blank data lines are skipped, and a malformed row counts as the record
being read. A failure called from a helper is reported against the
active invocation, not a guessed source column. The prefix contains
only a fixed label and number: it does not echo code, argument values
or file paths. Explicit source-authored `fail` messages keep their
existing wording. Input errors before parsing, such as a read failure
or oversized frame, have no location.

## Bounds and validation

| Resource | Hard bound |
| --- | ---: |
| Source plus entire data frame | 4,096 bytes |
| Invocation records | 1–32 |
| Identifier | 48 bytes |
| Functions / call depth | 8 / 8 |
| Arguments per function | 1–3; optional third is scalar |
| Consecutive immutable scalar bindings per function | 0–3 |
| Nested expression parsing | 32 |
| Private instructions / live operands | 256 / 96 |
| Iterations per loop | 256 |
| Work units shared by all records | 8,192 |
| Read-only views per record | 2, of either type |
| Integer lanes per array / lane range | 1–32 / −4,096 to 4,096 |
| Bytes per view / byte range | 0–64 / 0–255 |
| Text result | 0–96 printable ASCII bytes without escapes |
| Explicit failure message | 1–96 printable ASCII bytes without escapes |

Each record is validated before its evaluation. All records reuse the
same compiled source and one fuel budget. A unit is charged per executed
private instruction, loop entry, guard comparison, and chosen text return.
Only earlier numeric functions can be called, so recursion and forward
calls are rejected.

The evaluator buffers one tagged integer or source text slice per
record, then writes one line per result in order only after the whole
frame succeeds. If any record fails validation
or evaluation, the process exits with status 2 and diagnostic stderr,
with no results on stdout. An OS write failure during the final flush is
not a transactional stdout guarantee. Internal instructions cannot be
supplied through stdin.

The ELF is **8,147 bytes**, with separate read/execute and 12 KiB
zero-backed read/write mappings and a non-executable stack. Integer and byte views
reuse the same two slots totaling **528 bytes** inside that mapping,
with separate kind tags. Bytes are packed, not widened into lanes. Name metadata for the new
scalar position uses 128 bytes of existing scratch space. Metadata for
the extra two bindings uses 512 bytes inside the same scratch mapping.
Their temporary integer values fit in two extra words in each bounded
native call frame.
Buffered result descriptors use up to **512 bytes inside the same
mapping**. Text references the original bounded source buffer; it is not
copied into per-result string storage. These are not RSS measurements.
The direct machine code calls only read on stdin, write on stdout or
stderr, and exit. The committed bootstrap is the hexadecimal listing;
there is no separate reconstruction source or generated executable in
the repository. These are evaluator budgets, not an OS sandbox. Fuel
cannot prevent the host from blocking on standard input or output. The
seed is intended for local development, not production use with untrusted input.

**9,162 checks passed** on Linux x86-64: all 8,620 prior cases and
542 line, record, and no-echo checks. The [repeatable checks](validation.md)
cover 89 cases, including a real source typo and a later invalid record
that suppresses every earlier output.

## One measured workload

The previous batch milestone (historical revision fd40fd7)
measured the same 1,024 classified records in both modes on one Linux
x86-64 Cloud machine, using that milestone's exact seed. Five alternating elapsed-time
runs, including process launch, source decoding and I/O:

| Records per process | Processes | Median wall time | Observed range |
| ---: | ---: | ---: | ---: |
| 1 | 1,024 | 2.565 s | 2.086–3.287 s |
| 32 | 32 | 0.070 s | 0.038–0.103 s |

All labels matched the same integer reference. The feature rows used
weights `[1, 8, -12]` and features
`[(17*i)%41-20, (7*i)%31-15, (3*i)%17-8]` for `i` from 0 to 1,023.
This compares launch patterns, not math kernel speed, steady-state RAM,
or performance on other machines or languages.
