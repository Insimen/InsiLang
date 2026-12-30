# Score with fixed-point integers

The [InsiLang example](fixed_point.insi) takes signed weights and features
measured in hundredths. For example, `125` means `1.25` and `-50` means
`-0.50`. It adds the integer products first, then divides the final sum by
`100` once. The result is in hundredths, truncated toward zero. This is a
coding convention using checked integers, not a new numeric type, a
training process, a quantizer, or floating-point arithmetic.

Use the [Linux evaluator recipe](README.md#try-it) or the
[repeatable checks](validation.md). After the `%%` separator, try these
data records with the same source:

```text
score_hundredths([125,-50],[160,30])
score_hundredths([125,-50],[30,160])
classify_hundredths([100],[99])
classify_hundredths([100],[100])
```

| Input | Integer operation | Result |
| --- | --- | --- |
| First score | `(125 × 160 − 50 × 30) / 100` | `185` (1.85) |
| Second score | `(125 × 30 − 50 × 160) / 100` | `-42` (−0.42) |
| At 99 hundredths | `99 < 100` | `below threshold` |
| At 100 hundredths | `100 >= 100` | `at or above threshold` |

The negative score starts at −0.425 and moves toward zero when reduced to
hundredths. The threshold is applied to the resulting integer, not to a
higher-precision value. There is no implicit rounding to nearest.

Check lengths before scoring. The current input contract allows 1–32
lanes per view, each from −4,096 to 4,096. The evaluator checks signed
overflow and division by zero; one failed batch row leaves stdout empty.
