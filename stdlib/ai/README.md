# Small CPU models in InsiLang

Build signed INT8 dot products, matrices, neural layers, and attention with the
[modular compiler](../../compiler/targets/README.md). The [online
perceptron](learning.md) can train on labeled examples. Start with the [two-layer
classifier, causal attention, or training example](../../examples/ai/README.md).

For larger workloads on the [server targets](../../compiler/server/README.md), see [Transformer
training and BF16 inference](../llm/README.md), [Llama inference](../llm/llama.md)
and [GPU training and distributed updates](../llm/gpu-training.md).

The portable examples on this page use a single CPU thread. Model bytes
and examples share a **65,536-byte input** on the portable targets.
Quantization can change predictions. Check accuracy on real
held-out data before choosing a scale or deploying a model.

## Signed dot products

`dot8(left, right)` accepts two equal-length byte views. It reads the
bytes as signed values in −128 through 127 and returns the exact sum of
products. For example, the bytes `80 ff 02` represent [−128, −1, 2].
Their dot product with themselves is 16,389. Empty inputs give zero.
Length mismatch fails before output is published.

The [x64 compiler](../../compiler/targets/x64.insi) emits SSE2. The
[ARM64 compiler](../../compiler/targets/arm64.insi) emits Advanced SIMD.
Each handles 16 bytes per pass, widens before accumulation and reads
only the remaining bytes on the last partial pass. The maximum possible
absolute sum, 65,536 × 128² = 1,073,741,824, fits a signed 32-bit lane.
The result is sign-extended to 64 bits. Each native program gets one
shared routine on first use. Programs that omit the operation have no
such routine. [WASI](../../compiler/targets/wasm.insi) uses signed scalar
loads without an extra host import. See the [measured CPU comparison](../../compiler/benchmarks/README.md).

## Matrices and dense layers

Include [tensor.insi](tensor.insi). Input matrix offsets count bytes
from the beginning of stdin. Weights and input rows are contiguous
signed bytes, with no header or padding. A `base` or `source` is a
zero-based index in the **separate** 65,536-slot scratch area. Each slot
holds one signed 64-bit result. Read it with `get(index)`. Writers
return the first free slot after their output.

| Function | Shape and output |
| --- | --- |
| `matvec_i8(vector, weights, rows, base)` | Dot a byte view with each weight row. Row width equals the view length. |
| `matmul_i8(left, right, rows, width, columns, base)` | Multiply A by Bᵀ with A shaped rows × width and B shaped columns × width. Store rows × columns results in row order. |
| `linear_i8(vector, weights, biases, base)` | Add one bias per output row. The integer view of biases determines the row count. |
| `relu_i8(base, count, divisor)` | In place, clamp negatives to zero, divide by a positive scale, round half up and clip to 127. |
| `linear_slots_i8(source, width, weights, biases, base)` | Multiply scratch activations by signed weights, add the biases and write to a disjoint range. |
| `argmax_slots(base, count)` | Return the zero-based position of the highest score, preferring the first on ties. |

Row and column counts and activation lengths are 1–256. The common
width for byte rows can reach 65,536 if each full matrix fits the
input. Scratch-based layers take 1–256 input slots. They check 64-bit
arithmetic and can fail on overflow with large biases or activations.
Reuse two disjoint ranges for alternating layers. Pass bias vectors
from outside a batch loop to avoid repeated allocation.

## Softmax and attention

Combine [decay.insi](../math/decay.insi), [tensor.insi](tensor.insi)
and [attention.insi](attention.insi). One represents 1,000,000,000
units in the output. The caller supplies an integer `scale` from 1
through 2,147,483,647, meaning the number of score units per natural
logit unit. Incorporate quantization factors and attention temperature
in this divisor.

- `softmax_q9(base, count, scale)` consumes 1–256 signed 32-bit scores,
  subtracts the maximum, computes the [exponential decay](../math/scientific.md)
  and replaces the scores with normalized weights. It returns `base + count`.
  Cumulative rounding preserves the exact sum of 1,000,000,000.
  Equal scores can differ by one output unit. Use the original scores
  for tie-breaking. Very small weights can round to zero.
- `attention_i8(query, keys, values, count, width, scale, base)` takes a
  query byte view, offsets of the key and value rows, a visible token
  count and a value width. Each key has the query's length. Both count
  and value width are 1–256. The first `count` slots receive weights.
  The next `width` slots receive the weighted value vector at the same
  10⁹ scale. The return value is `base + count + width`.

A causal caller passes just the prefix through the current token. One
row needs **8 × (visible tokens + value width) bytes of scratch**, at
most 4 KiB. Reuse the same space for each query. This avoids storing
the full attention matrix. The computation still grows quadratically
with sequence length when processing every prefix. The total process
also uses code, stack, input and output memory.

## Verification

The [fixture generator](../../compiler/tests/ai-input.insi) fills the
entire input buffer. The [AI suite](../../compiler/tests/ai.insi)
compares unaligned views, partial blocks, empty input and all 65,536
bytes against a scalar reference. It also checks matrix layout,
clipping, signed output, stable normalization and a causal prefix.
The [workflow](../../.github/workflows/native.yml) runs the suites on
Windows x64, macOS ARM64 and Linux ARM64.
