# Support queue scoring

The steps below use the older starter built for this example. Use the [terminal
workflow](terminal.md) to pass a separate input file to the general evaluator and save
its text labels.

This runnable example ranks a synthetic support request using three
numbers. The policy is a transparent linear score, like the scoring step
of a simple linear model. The weights are **chosen by hand**, not trained
or calibrated. There is no customer data or connection to a ticket system.

| Feature, in vector order | Meaning | Weight |
| --- | --- | ---: |
| Minutes relative to target | Minutes over the response target; negative means still within target | 1 |
| Blocked tasks | Number of tasks the issue blocks | 8 |
| Workaround | 1 when a workaround is available, otherwise 0 | −12 |

InsiLang computes the weighted sum with `dot`. A score strictly greater
than 25 produces `prioritize`; all other scores give `standard queue`.

| Source to run | Features | Exact score | Output |
| --- | --- | ---: | --- |
| [Priority case](priority.insi) | `[18, 3, 0]` | 42 | `prioritize` |
| [Standard case](standard.insi) | `[-4, 4, 1]` | 16 | `standard queue` |
| [Threshold case](threshold.insi) | `[5, 4, 1]` | 25 | `standard queue` |

For example, the standard case computes `(-4 × 1) + (4 × 8) + (1 × -12) = 16`.
Change the **first** vector to test another request; keep the second vector
fixed unless you intentionally change the policy.

Materialize the [unchanged Linux x86-64 starter](../../bootstrap/README.md),
then pass any of the three source files to it on stdin. The existing
starter supports this integer dot and threshold, not floating-point
models or a training framework. See the [measured runtime and memory](benchmark.md).

## One unchanged model, independent inputs

[Batch model](batch_model.insi) keeps the weights and cutoff in one source
file. Its first line is `let priority_score = dot([1, 8, -12], input)`. Here
`input` is a bootstrap-only reference to the next feature vector, not
general I/O syntax. The runtime parses the model once per fresh process.

Follow the [starter instructions](../../bootstrap/README.md) to send the
model source, a separate `%%` delimiter line, and one to 32 independent
integer feature vectors, one per line. For example:

```text
[18, 3, 0]
[-4, 4, 1]
[5, 4, 1]
[6, 4, 1]
```

One run prints `prioritize`, `standard queue`, `standard queue`, and
`prioritize`, in that order. The source and weights are unchanged. The
third row is exactly at 25; the last row scores 26. All rows are checked
before any result is printed. See the [equal-record batch benchmark](batch_benchmark.md).
