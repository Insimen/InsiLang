# Checked signed ratios and rounding

[ratio.insi](ratio.insi) adds exact integer rounding and bounded ratio
operations with explicit tie policies. It does not change the existing
[fixed-point helpers](../fixed.insi). Choose this module when the rounding
direction matters or an invalid argument must be reported without
terminating an application.

## Calls

Supply one caller-owned scalar scratch slot `out`, from 0 through
65,535. The module stores the exact rounded integer in that slot on
success. There is no temporary vector or additional scratch reservation.

| Call | Admitted values |
| --- | --- |
| `ratio_round(value,divisor,mode,out)` | Any signed64 numerator, positive signed64 divisor |
| `ratio_multiply(left,right,divisor,mode,out)` | Each factor from −2^31 through +2^31 inclusive; positive signed64 divisor |
| `ratio_rescale(value,from_scale,to_scale,mode,out)` | Value from −2^31 through +2^31 inclusive, both scales from 1 through 2^31 |

`ratio_multiply` rounds the exact rational value
`left*right/divisor`. `ratio_rescale` rounds
`value*to_scale/from_scale`. They perform one final rounding, not a
rounded intermediate followed by another rounding.

| Mode | Rounding policy |  2.5 | −2.5 | 3.5 | −3.5 |
| --- | --- | ---: | ---: | ---: | ---: |
| 0 | Toward zero | 2 | −2 | 3 | −3 |
| 1 | Floor | 2 | −3 | 3 | −4 |
| 2 | Ceiling | 3 | −2 | 4 | −3 |
| 3 | Nearest, ties away from zero | 3 | −3 | 4 | −4 |
| 4 | Nearest, ties to even | 2 | −2 | 4 | −4 |

Return 1 means success. Return -1 means invalid divisor/scale sign,
rounding mode or output reservation. Return -2 means that a multiplication
factor or rescale value/scale exceeds its explicit bound; invalid
arguments take priority. The output remains unchanged on either refusal.
A signed divisor is supported only when positive.

Include `native/io.insi`, `math/ratio.insi`, then the application:

```insi
fn main(n)
    let status=ratio_rescale(-125,100,10,4,0)
    if status!=1
        fail "Ratio refused."
    else
        write_lf(write_int(0,get(0)))
```

This prints `-12`, the nearest-even conversion of −1.25 to tenths.
Choose mode 3 to obtain −13. This is an integer representation at the
new scale, not a formatted decimal string.

## Exact arithmetic and bounds

For a signed64 numerator `v` and positive signed64 divisor `d`,
truncating integer division yields `q = v/d`. The product `q*d`
lies between `v` and zero, so both it and `r = v-q*d` are representable.
The remainder satisfies `|r|<d`; its magnitude is representable
even when `v = -2^63`. To determine a nearest tie, compare
`|r|` with `d-|r|`, avoiding an overflowing doubling of a large remainder.
For a nonzero remainder, `q` cannot be the signed64 minimum or maximum:
the divisor cannot be one, so moving the quotient one unit in either
rounding direction cannot overflow. When the remainder is zero,
the unchanged quotient is returned.

For multiplication, `|left|, |right| <= 2^31`, so the exact product
has magnitude at most 2^62. Rescale uses the same factor bound. The
bounded product fits a signed64 integer; the division and rounding use
the proven full-width routine. Inputs outside these bounds are refused
even if the mathematical result might happen to fit. This is not a
general arbitrary-precision multiply/divide API.

No floating-point arithmetic or implicit overflow fallback is used.
The integer slot stores no fractional remainder or scale metadata.
Caller scratch ownership remains an application responsibility.

## Verification

Run `bash compiler/tests/test-ratio.sh /path/to/insic-linux-x64` or
`bash compiler/tests/test-ratio.sh /path/to/wasi-run /path/to/insic.wasm`.
The synthetic independent rational oracle covers signed64 extrema,
bounded products and positive scale extrema, all five modes, positive
and negative ties, non-ties, invalid arguments, first/last scratch
reservations and unchanged result and guard slots on refusal.
