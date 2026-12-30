# Examples and expected results

Start with [hello, signed totals, or web encoding](selfhost/README.md) to try the
[self-hosting compiler](../compiler/README.md). All three examples have run on Linux
x86-64.

## Find an example

| Task | Example |
| --- | --- |
| Build a web page or API | [HTTP API](web/README.md), [handbook](web/pages/README.md), [icons](web/icons/README.md) |
| Work with data | [JSON sales report](general/README.md), [key-value storage](db/README.md), [service analytics](compute/README.md) |
| Run an HTTPS service | [Transactional document service](service/README.md) |
| Run or train a CPU model | [Small AI workloads](ai/README.md), [INT8 reranking](ai/reranker/README.md), [BPE tokenizer](llm/tokenizer/README.md) |

## Starter fixtures

On Linux x86-64, the starter ran the rows marked **ran on the starter**.
The other rows document expected results for a future implementation.
All inputs are synthetic.

| File | Expected result |
| --- | --- |
| [`first_steps.insi`](first_steps.insi) | `11` as `f32`: `1 × 3 + 2 × 4` (**ran on the starter**) |
| [`seed_signed_dot.insi`](seed_signed_dot.insi) | `-23`: signed values with changed input (**ran on the starter**) |
| [`branch_score.insi`](branch_score.insi) | `"pass"`: 11 is greater than 10 (**ran on the starter**) |
| [`branch_score_fallback.insi`](branch_score_fallback.insi) | `"try again"`: changed input gives 9, which is not greater than 10 (**ran on the starter**) |
| [`linear_score.insi`](linear_score.insi) | `"pass"`: dot = 0.75; subtract 0.125 to get 0.625 |
| [`matrix_scores.insi`](matrix_scores.insi) | `"class A"`: the row scores are 0.75 and −0.75 |
| [`cancellation.insi`](cancellation.insi) | `1.0`: the large terms cancel and the middle term is retained |
| [`negative/shape_mismatch.insi`](negative/shape_mismatch.insi) | Reject before execution: vector lengths 2 and 1 do not match |
| [`negative/inexact_integer_lane.insi`](negative/inexact_integer_lane.insi) | Reject before execution: `16777217` cannot be stored exactly as `f32` |
| [`negative/wrong_indentation.insi`](negative/wrong_indentation.insi) | Reject: an indented block starts with two spaces instead of four |
| [`negative/inexact_comparison_literal.insi`](negative/inexact_comparison_literal.insi) | Reject: the comparison literal `16777217` cannot be represented exactly as `f32` |

For a runnable model-style example, see the [support queue scorer](support_queue/README.md)
and its Linux x86-64 measurements.
