# Correctly rounded decimal output

Combine [native/io.insi](../native/io.insi) and [precision.insi](precision.insi)
before your program. Both writers compute with integers and return the next
free byte offset. They write ASCII digits, a minus sign when needed and a
decimal point only when `places` is positive. A rounded zero has no sign.

| Call | Domain |
| --- | --- |
| `write_sqrt_decimal(index, value, places, base)` | Nonnegative signed 64-bit integer |
| `write_quotient_decimal(index, numerator, denominator, places, base)` | Any signed 64-bit numerator and a positive signed 64-bit denominator |

Choose **0 through 100 fractional digits**. Each writer rounds once to
the nearest representable value, breaking exact ties away from zero.
For example, −1/8 at two places becomes `-0.13`, and 1999/200 becomes
`10.00`. No trailing newline is added. The longest output is 121 bytes
including the sign, 19 integer digits, a point and 100 fractional digits.

Pass a scratch `base` from 0 through 65,472. Reserve the 64 slots
`base` through `base + 63` for the duration of a call. Their previous
contents need no initialization and may be overwritten. Calls can reuse
the same range. Neither writer allocates arrays. An invalid domain,
precision, workspace or output position fails before publication.

## Example

```insi
fn main(n)
    let root = write_sqrt_decimal(0, 2, 50, 0)
    let quotient = write_quotient_decimal(write_lf(root), 1, 7, 50, 0)
    write_lf(quotient)
```

The first two lines of the reference output below are the results.

## Precision bounds

The implementation uses three unsigned integers with 16 base-100,000,000
limbs each. Each holds 128 decimal digits. A scaled quotient needs at
most 119 digits. The root needs at most 110 digits, leaving space for
the intermediate remainder and trial products. Each multiply-add uses
a multiplier no larger than 180, so individual limb operations fit in
signed 64-bit arithmetic.

For a square root, bring down each pair of input digits, then one zero
pair per requested place. With partial root `r` and expanded remainder
`s`, binary search selects the largest digit `d` with
`d × (20r + d) ≤ s`. The stored remainder after subtraction is exact.
The final scaled radicand lies at or above the rounding midpoint squared
exactly when the integral remainder exceeds the truncated root. A tie
would require a fractional remainder of one quarter.

For a quotient, split the integer part while it is nonpositive so the
signed minimum stays representable. The next digit normally uses ten
times the remainder. If that product would overflow, ten modular
additions compute the same digit and remainder. Comparing the final
remainder to the denominator minus that remainder detects a half or
greater without doubling either operand.

## Reproduce the tests

From the repository root, continue in the [Linux compiler build
session](../../compiler/README.md). The [test program](../../compiler/tests/precision.insi)
uses the last legal workspace, checks a neighboring sentinel and reuses
the workspace for successive calls.

```sh
set -euo pipefail
cat stdlib/native/io.insi stdlib/math/precision.insi compiler/tests/precision.insi \
    | "$work/insic" > "$work/precision"
chmod 700 "$work/precision"
"$work/precision" < /dev/null
```

The third line is the square root of 9223372036854775807 to 100 places.
The fourth divides −9223372036854775808 by 9223372036854775807 to
100 places. The remaining cases exercise the signed minimum, ties,
carry into the integer part, rounding to zero, trailing zeros and
integer square roots.

```text
1.41421356237309504880168872420969807856967187537695
0.14285714285714285714285714285714285714285714285714
3037000499.9760496922867524030306285350730795785271253817314782911342440152850852320194067620703546226619852264
-1.0000000000000000001084202172485504434125002235952170462235399639011284185999479385828165557735815637
-9223372036854775808
-0.13
10.00
0.000
-0.1000000000
0.000
2
9
```

To test failures, feed the same program one, two, three or four bytes.
These cases select a negative radicand, a zero divisor, 101 fractional
places and a scratch base of 65,473, respectively. Each exits with
status 2 and empty stdout.
