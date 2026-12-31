# Exact signed integer quantiles and median

[quantile.insi](quantile.insi) selects an exact order statistic from an
existing bounded integer vector. It does not sort or modify the source,
interpolate values, or convert them to floating point. Use it for local
measurements, scores, and other signed integer observations.

## Calls

`quantile_ints(source,start,end,numerator,denominator,upper,out)`

- `source`: an integer vector of at most 256 signed64 values.
- `start,end`: a nonempty half-open range, with
  `0 <= start < end <= len(source)`.
- `numerator,denominator`: exact fraction from 0 through 1,
  with `1 <= denominator <= 65,536` and
  `0 <= numerator <= denominator`.
- `upper`: 0 selects the lower discrete rank, 1 selects the upper
  discrete rank.
- `out`: one caller-owned scalar scratch slot, from 0 through 65,535.

Let m be the number of values in the range. The exact zero-based rank
position is `(m-1)*numerator/denominator`. Mode 0 takes its floor,
and mode 1 takes its ceiling. The result is the value at that rank
in the ascending order of the range. Equal values occupy separate
positions. Both modes select the minimum for fraction 0, and maximum
for fraction 1. These are discrete quantiles, not the nearest-rank
percentile convention or a linearly interpolated quantile.

`quantile_median(source,start,end,upper,out)` uses fraction 1/2.
For odd-sized ranges both modes select the middle value; for even
ranges mode 0 selects the lower middle and mode 1 selects the upper
middle. It deliberately does not average two values. An application
needing the median interval can call both modes.

Both functions return 1 on success, writing the selected integer to
`out`, or -1 for invalid arguments, leaving the output unchanged.
An empty range is refused. The original source and other scratch
reservations remain unchanged.

Include `native/io.insi` and `analytics/quantile.insi` before your
application:

```insi
fn main(n)
    let readings=[8,-5,4,2]
    let lower=quantile_median(readings,0,4,0,0)
    let upper=quantile_median(readings,0,4,1,1)
    if lower+upper!=2
        fail "Median refused."
    else
        write_lf(write_int(write_byte(write_int(0,get(0)),44),get(1)))
```

The sorted order is -5, 2, 4, 8; the program prints `2,4`.

## Exact search and bounds

The rank multiplication is no greater than
`255 * 65,536 = 16,711,680`; the rounded rank is between 0 and m-1.
Selection first finds the range minimum and maximum. It then
binary-searches the inclusive signed64 value interval for the least
value whose cumulative count exceeds the zero-based rank. Counting
values less than or equal to a candidate handles duplicates exactly.
The least value satisfying that predicate is an actual observation.

For signed endpoints l≤h, split each using truncating integer
division by two. The sum of the two quotients lies within signed64.
The sum of the signed remainders lies in -2 through 2.
The midpoint is the quotient sum plus the floor of half the
remainder sum, so it is exactly floor((l+h)/2) without forming
the overflowing sum l+h or difference h-l. The final adjustment
is within signed64 because this midpoint lies between the endpoints.
For l<h, midpoint<h, so midpoint+1 is also representable. Every
step removes at least half the candidate interval rounded down.

The full signed64 domain contains 2^64 ordered values, requiring
at most 64 narrowing steps and one terminal base case. Each
step counts at most 256 observations. The initial extrema scans
are also bounded by the range length. The module uses one
caller-owned output slot, no retained observation copies, no
auxiliary vector, and at most 65 recursive search levels with
bounded scalar state. These are algorithm/scratch bounds, not
measurements of total process memory or elapsed time.

## Verification

Run `bash compiler/tests/test-quantile.sh /path/to/insic-linux-x64`
or `bash compiler/tests/test-quantile.sh /path/to/wasi-run /path/to/insic.wasm`.
The independent oracle uses exact rational rank positions and
sorted synthetic values. It includes short exhaustive vectors
over signed64 extrema and zero, both rank modes, lower/upper
medians, maximum observed length, partial ranges, duplicate
values, close extrema, invalid inputs, and scratch edge guards.
