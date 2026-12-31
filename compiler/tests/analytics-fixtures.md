# Numeric analytics regression fixtures

The six `*-fixtures.records` files contain deterministic synthetic numeric
inputs and independently calculated expected output bytes. They contain
data only; executable tests remain the InsiLang `.insi` programs beside
the fixtures.

Every line has three tab-separated ASCII fields: the guest program name,
the base64 encoding of a gzip member holding stdin, and the base64 encoding
of a gzip member holding expected stdout. Gzip members have a fixed zero
timestamp. Compression preserves the original padded little-endian binary
vectors and avoids storing tens of megabytes of zeros. The expected output
is the original tab-separated numeric report, including status, destination
slots and guard values. Each line represents one fresh process invocation.

The fixed corpus is derived from the independent deterministic reference
models at revision `63d86a1382d64d44b636b56e15df61883b90308f`.
It preserves every original invocation, input byte and expected output byte:

| Test | Invocations | Exact output rows | Valid/refusal coverage |
| --- | ---: | ---: | --- |
| quantile | 194 | 4,644 | 4,624 admitted; 20 refused |
| weighted-quantile | 678 | 10,156 | 9,628 admitted; 528 refused |
| topk | 178 | 4,270 | 4,258 admitted; 12 refused |
| ratio | 36 | 3,401 | 3,349 admitted; 52 refused |
| stream-stats | 53 | 2,354 | 53 command streams with state, fractions and guards |
| threshold | 122 | 633 | 95 admitted, 23 refused, 3 maximum inputs, 512 exhaustive byte summaries |

The existing edge/guard tests in `topk-edges.insi`,
`stream-stats-edges.insi` and `threshold-guards.insi` remain separate and
unchanged. A comparison fails on nonzero guest exit, unexpected stderr,
unequal stdout, or a missing/extra batch or output row.

Run `test-<name>.sh NATIVE_COMPILER` or
`test-<name>.sh WASI_RUNNER WASI_COMPILER`. The existing shell launchers are
temporary host adapters using standard `base64`, `gzip`, `cmp` and
`wc` utilities. They do not compute the expected answers. The numeric
tests and libraries themselves are written in InsiLang; no Python
interpreter or Python source file is required for this regression replay.
