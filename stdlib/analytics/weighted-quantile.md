# Exact weighted discrete quantiles

[weighted-quantile.insi](weighted-quantile.insi) selects a weighted order
statistic from two integer vectors. Each observation has a nonnegative
integer multiplicity. The result is exactly the value at the selected
rank of the conceptual repeated observations, without allocating those
repetitions, sorting the source, or using floating-point arithmetic.

## Calls

`weighted_quantile_ints(values,weights,start,end,numerator,denominator,upper,out)`

- `values`: integer vector of at most 256 signed64 readings.
- `weights`: same-length integer vector.
- `start,end`: nonempty half-open window, with
  `0 <= start < end <= len(values)`.
- Each examined weight must be from 0 through 65,535.
  A zero weight contributes no observation. Weights outside
  the selected window are not examined.
- `numerator,denominator`: exact fraction from 0 to 1, with
  `1 <= denominator <= 65,536` and
  `0 <= numerator <= denominator`.
- `upper`: 0 selects the lower rank; 1 selects the upper rank.
- `out`: one caller-owned scalar scratch slot, from 0 through 65,535.

Let W be the positive sum of the examined weights. The zero-based
rank position is `(W-1)*numerator/denominator`. Mode 0 selects its
floor; mode 1 selects its ceiling. Fraction 0 selects the smallest
positive-weight reading; fraction 1 selects the largest.
Equal readings contribute the sum of their weights. The result is
an observed value, not an interpolated estimate or a nearest-rank
percentile.

`weighted_quantile_median(values,weights,start,end,upper,out)` uses
fraction 1/2. For odd W, both modes select the middle repeated
reading; for even W, they give the lower and upper middle readings.
They deliberately do not average these values.

Success returns 1 and writes the exact selected signed integer.
The following refusals leave the output unchanged:

- -1: invalid range, lengths, fraction, mode or scratch reservation.
- -2: an examined weight outside 0 through 65,535.
- -3: no positive total weight in the examined range.

Include `native/io.insi` and `analytics/weighted-quantile.insi` before
the application:

```insi
fn main(n)
    let values=[9,-4,2]
    let weights=[2,1,1]
    let lower=weighted_quantile_median(values,weights,0,3,0,0)
    let upper=weighted_quantile_median(values,weights,0,3,1,1)
    if lower+upper!=2
        fail "Weighted median refused."
    else
        write_lf(write_int(write_byte(write_int(0,get(0)),44),get(1)))
```

The conceptual sorted observations are -4, 2, 9, 9. The program
prints `2,9`.

## Exact arithmetic and bounded memory

Weight validation accumulates at most `256 * 65,535 = 16,776,960`,
below 2^24. Every cumulative comparison sum has the same bound.
The rank position product `(W-1)*numerator` is strictly below
2^40, because the fraction denominator and numerator are at most
2^16. The rounded rank is between 0 and W-1. All these computations
fit signed64.

The search first obtains the smallest and largest examined values.
It then binary-searches their inclusive signed64 interval for the
least integer whose cumulative weight exceeds the rank. The search
may include zero-weight endpoints; a zero-weight value cannot
create a new cumulative crossing. Thus the returned value must have
positive multiplicity. Repeated values are counted exactly.

The midpoint is obtained by splitting each endpoint into its
truncating quotient and signed remainder on division by two.
The sum of the quotients is representable, and the remainder sum
is between -2 and 2. Add the floor of half that remainder sum.
This computes the exact floor midpoint without adding the full
endpoints or subtracting them. When low<high the midpoint is
strictly less than high, so midpoint+1 is representable too.
The full signed64 interval has at most 2^64 candidates; the search
therefore needs at most 64 narrowing scans and one terminal call.

Validation and the extrema scans inspect at most 256 pairs each.
The algorithm retains no copies of input values or expanded
weights; it uses one caller-owned output slot and bounded scalar
call state, with at most 65 search levels. This describes the
algorithm's storage bound, not total host process memory or
measured speed. The caller must reserve scratch disjoint from
other live scratch users.

## Verification

Run `bash compiler/tests/test-weighted-quantile.sh /path/to/insic-linux-x64`
or `bash compiler/tests/test-weighted-quantile.sh /path/to/wasi-run /path/to/insic.wasm`.
The independent synthetic reference uses exact rational rank positions
and sorted cumulative weights, including exhaustive short inputs with
extreme values and zero weights, both rank modes and medians, maximum
length and weight, random weighted windows, differing vector lengths,
refused weights, zero totals, and boundary scratch guards.
