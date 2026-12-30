# Scientific functions at decimal scale 10⁹

[scientific.insi](scientific.insi) requires [decay.insi](decay.insi) first. Both arguments
and results are signed 64-bit integers. Divide an encoded value by
1,000,000,000 to interpret it. One unit in the last place represents
0.000000001. For example, `sqrt_q9(2000000000)` returns `1414213562`,
representing 1.414213562.

| Call | Meaning | Accepted encoded input |
| --- | --- | --- |
| `exp_neg_q9(x)` | e raised to −x | 0 through 9,223,372,036,854,775,807 |
| `exp_q9(x)` | e raised to x | Signed minimum through 22,945,006,538 |
| `log_q9(x)` | Natural logarithm | Positive |
| `sqrt_q9(x)` | Nearest square root | Nonnegative |
| `sin_q9(x)` | Sine in radians | All |
| `cos_q9(x)` | Cosine in radians | All |

Invalid inputs fail before publishing output. The helpers use bounded
scalar arithmetic, no scratch slots and no temporary arrays. The
compiler emits every function. Omit this module when it is unused.

## Numerical behavior

- For decaying weights such as softmax terms, subtract each score from
  the maximum before calling `exp_neg_q9`. Scale the difference to
  nanounits and ensure it fits a signed integer. A zero difference
  returns exactly 1,000,000,000. Differences from 21,416,413,018
  upward round to zero. Small probabilities can therefore disappear.
- The decay calculation reduces by integer powers of two and uses
  a degree-12 Taylor polynomial on a subinterval of [−ln 2, 0].
  Its recurrence retains one guard digit. Rounding the ln 2 constant
  contributes at most 0.221 output units after scaling. The intermediate
  rounding and series truncation contribute less than 0.11 units
  together. The last rounding adds at most half a unit.
- Positive exponentials use a 19th-degree series with 18 fractional
  digits and a correction for the low digits of ln 2. Scaling by a
  power of two magnifies absolute error at the top of the range.
  Compare large outputs with a tolerance appropriate to their magnitude.
- Logarithms use binary normalization, then the first eleven odd
  powers in the series for twice the inverse hyperbolic tangent.
  Sine and cosine use quadrant reduction with a split π/2 constant
  and a sine polynomial through degree 19. Argument rounding matters
  at large angles. The input represents an exact number of nanoradians.
- Square root uses integer Newton iteration followed by an exact
  remainder comparison. It rounds to the nearest nanounit over the
  full domain. The other functions are approximations. Reference
  checks measure selected cases and do not establish correct rounding
  for every input.

For a positive exponential, natural logarithm or sine, the encoded
argument `1000000000` represents 1. The respective results are
`2718281828`, `0` and `841470985`. Converting an unscaled integer
by multiplying it by 1,000,000,000 requires a checked, representable
product.

## Reproduce the checks

Use the verified [Linux compiler](../../compiler/README.md#reproduce-the-compiler)
in the same terminal at the repository root.

```sh
cat stdlib/math/decay.insi stdlib/math/scientific.insi compiler/tests/scientific.insi | "$work/insic" > "$work/scientific"
chmod 700 "$work/scientific"
"$work/scientific" < /dev/null
```

Expect `OK`. The [test](../../compiler/tests/scientific.insi) checks
reference values, both sides of the decay cutoff and square-root
rounding near 1. It also sweeps 256 arguments, checking the unit circle
within 1.5 nanounits and the logarithm of an exponential within one
nanounit. A separate case exercises the minimum signed angle and the
largest supported positive exponential argument.

For rejection checks, supply one, two, three or four input bytes.
These exercise negative decay, positive exponential overflow, the
logarithm of zero and a negative square root, respectively. Each must
return status 2 without stdout on Linux.
