# Reusable InsiLang source prototypes

**These full prototypes do not run yet.** The [source
evaluator](../evaluator/README.md) runs a smaller [integer
classifier](../evaluator/classify.insi) with immutable arrays, local bindings, signed
comparisons, and a source-defined cutoff for numeric or static text labels. The
narrower [ASCII identifier tool](../evaluator/identifiers.insi) uses packed, read-only
byte views. It finds the same end offset but still reads the bounded remainder after
the first separator.

- [Weighted scorer](weighted_score.insi): `sum_products` folds across the
  weight vector, `exact_score` checks the result, and `classify` applies a
  separately supplied cutoff. The code is independent of any ticket
  feature schema or built-in model name.
- [Identifier scanner](identifier_scan.insi): `identifier_end` starts at a
  supplied byte offset, uses reusable ASCII name predicates, and returns
  the first byte after the identifier. It reads no byte after the first
  separator. It is not a complete tokenizer.

## Proposed minimum contract

Keep English keywords, four-space indentation, and no braces, semicolons,
or `end` markers. Source is immutable, separately validated and separated
from argument data. Do not treat input values as source.

- `fn name(a, b)` defines a pure function with a final result. Local
  `let` declarations are immutable. Only earlier functions are callable;
  recursion, captures, and dynamic function names are not supported.
- `for i in first..limit with state = initial` is a bounded expression.
  Evaluate its range once. The range is half-open, moves forward by one,
  and must satisfy `0 <= first <= limit <= 256` before the body runs.
  The body result becomes the next iteration's state, of the same type
  as `initial`. An empty range returns `initial`. State is not visible
  outside the loop.
- `len` and `at` operate on read-only argument views. Numeric views
  hold 1–32 signed integers in the existing lane range −4,096 to 4,096.
  Byte views hold up to 256 octets, and `at` reads an octet as an integer
  from 0 to 255. Reject out-of-range indices before reading. Ordinary array
  literals in the numeric language still have their existing type rules.
- Arithmetic is checked `i64`; conditions must be Boolean. `fail` stops
  evaluation with a diagnostic; do not return partial results. If a scorer
  accepts a cutoff, its value must be in −16,777,216 to 16,777,216.
  These source modules keep the existing exact dot result limits.
- Target limits: 4,096 bytes total for source and framed arguments, eight
  function declarations, eight nested calls, 2,048 decoded instructions,
  96 live operands, and 8,192 work units shared across all calls.
  Charge for each executed instruction and each loop entry; reject
  exhaustion. All of these are requirements for a future implementation,
  not measured RAM limits.

The first handoff can take one validated source module and one invocation.
Choose the entry by exact name from a small allowlist, with typed arguments
in a separate data frame. The scorer takes two integer views and an optional
cutoff depending on entry; the scanner takes a byte view and a start offset.
Names in the data frame select existing declarations and are never parsed
as expressions. There are no ambient file, network, process, or native
capabilities.

## Reference cases

These are expected outcomes for a future function evaluator, not results
from running either module.

| Entry | Input | Expected |
| --- | --- | --- |
| `exact_score` | Weights `[1, 8, -12]`, features `[18, 3, 0]` | `42` |
| `exact_score` | Weights `[1, 8, -12]`, features `[-4, 4, 1]` | `16` |
| `classify` | Same weights, features `[5, 4, 1]`, cutoff `25` | `"standard queue"` |
| `exact_score` | Weights `[4096, 4096]`, features `[4096, -4096]` | `0` |
| `exact_score` | Weights `[4096, 1]`, features `[4096, 1]` | Result range error |
| `exact_score` | Weights `[1, 2]`, features `[1]` | Shape error |
| `identifier_end` | Bytes of `sum_2+=7`, start `0` | `5` |
| `identifier_end` | Bytes of `9abc!`, start `1` | `4` |
| `identifier_end` | Bytes of `9abc!`, start `0` | Identifier-start error |
| `identifier_end` | Empty byte input, start `0` | Start-offset error |

## What blocks execution

The original starter still decodes fixed arithmetic and classifier forms.
The generic evaluator now supports read-only integer views, `len`, `at`,
bounded loops, up to three immutable scalar bindings per function, and a signed
guard with optional failure. The complete scorer here additionally
needs nested branches. The evaluator now supports a third scalar
argument, though this exact module still uses the unreleased branch syntax. The exact
scanner prototype still needs nested branches inside a loop and Boolean
values. The executable alternative above uses at most 64 decoded bytes.

Extend the generic path rather than add special cases for either module.
Keep source and argument validation separate and retain hard memory and
execution limits.
