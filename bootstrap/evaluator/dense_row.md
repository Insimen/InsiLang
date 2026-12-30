# Run a fixed-point dense row

[This InsiLang source](dense_row.insi) computes one output of a small
dense layer. Send row-major weights, an input vector, and a zero-based
row index. The input length is the number of columns. The number of
rows is the weight count divided by the column count, with an exact
shape check before any lane is read.

Here the weights encode a 2×2 matrix
`[[1.25, -0.50], [-1.00, 0.75]]`. In the input frame, all weights and
features are signed integers in hundredths. Use the
[evaluator guide](README.md#try-it) to run these records after `%%`
with the same source:

```text
input_columns([160,30])
matrix_rows([125,-50,-100,75],[160,30])
dense_row_hundredths([125,-50,-100,75],[160,30],0)
dense_row_hundredths([125,-50,-100,75],[160,30],1)
dense_row_hundredths([125,-50,-100,75],[30,160],0)
dense_row_hundredths([125,-50,-100,75],[30,160],1)
```

The first two results are `2` columns and `2` rows. Each row result
is the signed dot product divided by `100` once, truncating toward zero:

| Features | Row 0 | Row 1 |
| --- | ---: | ---: |
| `[160, 30]` | `185` (1.85) | `-137` (−1.37) |
| `[30, 160]` | `-42` (−0.42) | `90` (0.90) |

For example, the second weight row with `[160, 30]` yields
`(-100 × 160 + 75 × 30) / 100 = -137` after truncation. Send another
invocation to compute another row; results are scalar, not a returned
vector. Both read-only arrays can contain 1–32 lanes each. A ragged
shape or a row outside the matrix fails the batch before any result is
written. See the [repeatable version](validation.md) for both kinds of
rejection.

This is a small fixed-point, row-wise computation on supplied weights.
It does not implement a general matrix type, floating point, bias,
activation functions, or training.
