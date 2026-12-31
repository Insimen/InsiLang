# Bounded threshold summaries

Use [threshold.insi](threshold.insi) to count and sum values that are
greater than a threshold, or greater than or equal to it. The functions
operate on a caller-supplied half-open range of an existing byte or integer
view. They are suitable for simple analytics such as counting readings
above a limit or totaling quantities at or above an absolute threshold.

## API

Reserve two consecutive scalar slots starting at `base`, from 0 through
65,534. These are the only scratch slots used by this module.

| Call | Admitted input and threshold |
| --- | --- |
| `threshold_bytes(source,start,end,cut,inclusive,base)` | Byte view of up to 65,536 bytes; cut 0–255 |
| `threshold_ints(source,start,end,cut,inclusive,base)` | Integer vector of up to 256 values; the examined values and cut are signed 32-bit integers |

Both take `0 <= start <= end <= len(source)`. Mode `inclusive=0` selects
values strictly greater than `cut`; `inclusive=1` selects values greater
than or equal to it. No other mode is admitted. The result is:

- `get(base)`: selected count.
- `get(base+1)`: exact selected sum, including negative values in the
  signed integer case.

Return status 1 means success. Status -1 means invalid bounds, mode,
threshold or scratch reservation. Status -2 means an out-of-domain
integer value was found within the examined range. Values outside the
range are not examined. Neither result slot is modified on refusal.
An empty half-open range returns count and sum zero; the current
portable vector runtime itself uses nonempty integer vectors.

For a byte view, include `native/io.insi` and this module before your
application:

```insi
fn main(n)
    let source = bytes(0,n)
    let status = threshold_bytes(source,0,n,128,1,0)
    if status!=1
        fail "Threshold summary refused."
    else
        write_lf(write_int(write_byte(write_int(0,get(0)),9),get(1)))
```

For the bytes 0, 128, 129 and 255, it prints count 3 and sum 512 separated
by a tab. A signed integer example is
`threshold_ints([-3,-2,5],0,3,-4,1,0)`, which produces count 3
and sum 0.

## Arithmetic and resource bounds

The library visits the selected range once and commits results only
after admission and range validation. It packs count and sum into
one scalar fold; there is no per-item scratch write, secondary vector,
histogram or dynamic allocation. The admitted integer threshold and mode
are normalized once to `minimum = cut + 1 - inclusive` before the fold.
Every examined value then uses the single equivalent comparison
`value >= minimum`. The largest normalized minimum is 256 for bytes
and 2,147,483,648 for signed32 values; both fit signed64. No examined
integer domain check is skipped, not even when no value can match.

The maximum byte sum is `255 * 65,536 = 16,711,680`. Using 17 bits for
count and the remaining bits for sum keeps the packed fold below
2^41. For signed32 values, the fold biases each selected value by
2^31 and uses nine count bits. The maximum packed value is
`256 * (1 + 512 * 4,294,967,295)`, below 2^49. After validation, remove
the bias by subtracting `count * 2^31`; both positive and negative
totals fit signed 64-bit integers. A negative intermediate state marks
an out-of-domain examined value and prevents a partial result.

These are explicit input and arithmetic limits, not an unrestricted
signed64 aggregate or a claim about peak process memory. The API reports
only selected count and sum; it does not produce a distribution,
percentile, or floating-point estimate.

## Verification

Run `bash compiler/tests/test-threshold.sh /path/to/insic-linux-x64`
or `bash compiler/tests/test-threshold.sh /path/to/wasi-run /path/to/insic.wasm`.
The fixed, independently calculated fixtures are replayed without Python.
The tests cover strict and inclusive ties, zero/negative sums, exact
signed32 extrema, out-of-domain values, half-open ranges, maximum byte
and integer inputs, all 256 byte threshold values in both modes,
and unchanged result slots and adjacent scratch guards after refusal.
