# Scale, then adjust a score

The [InsiLang source](adjusted_score.insi) takes fixed-point weights and
features plus a signed offset. It names three intermediate values:

```insi
let raw = checked_sum(weights, features)
let scaled = raw / 100
let adjusted = scaled + offset
```

The first stage validates the input shape and computes the dot product
in hundredths squared, then scales it back to hundredths. The second
stage adds a caller-supplied offset in those same units. The offset is
not learned, and no floating-point arithmetic or training is involved.

Use the [evaluator recipe](README.md#try-it). With this source, put
these records after `%%`:

```text
adjusted_score([125,-50],[160,30],20)
adjusted_score([125,-50],[30,160],20)
adjusted_score([125,-50],[160,30],-85)
adjusted_label([125,-50],[160,30],-85)
adjusted_label([125,-50],[160,30],-86)
```

| Change | Result |
| --- | --- |
| Features `[160,30]`, offset `20` | `205` (2.05) |
| Features `[30,160]`, same offset | `-22` (−0.22) |
| Original features, offset `-85` | `100` (1.00) |
| Label at exactly `100` | `at or above threshold` |
| Offset one hundredth lower | `below threshold` |

Division truncates toward zero before the offset is added. Each `let`
evaluates once, in source order. Names are immutable and visible to
later initializers and the final body, but not to another function.
The [validation guide](validation.md) demonstrates shape and overflow
errors and rejects a duplicate name, a forward/self reference, and a
fourth consecutive binding.
