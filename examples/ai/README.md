# Run a small AI workload

Build these examples with a [modular compiler](../../compiler/targets/README.md).
Start at the repository root on Linux x86-64. On native Linux ARM64, set
`seed=insic-arm64`. Follow the [Windows](../../compiler/targets/windows.md) or [Apple
Silicon](../../compiler/targets/apple.md) guide for host-specific steps; keep the
source order shown here.

```sh
set -euo pipefail
seed=insic-linux-x64
work=$(mktemp -d)
tr a-f A-F < "compiler/seeds/$seed.hex" | basenc --base16 --decode > "$work/$seed"
grep -F "  $seed" compiler/seeds/SHA256SUMS | (cd "$work" && sha256sum --check)
chmod 700 "$work/$seed"
ic="$work/$seed"
```

## Two-layer INT8 network

The [network](network.insi) reads two 2 × 2 weight matrices followed
by 1–256 pairs of signed feature bytes. Each matrix occupies four
bytes in row order. The first layer has zero biases, followed by
ReLU and a second layer with biases [1, 0]. It returns the winning
class on each line. The example weights implement exclusive OR on
the four binary input pairs. They are hand-selected.

```sh
cat stdlib/native/io.insi stdlib/ai/tensor.insi examples/ai/network.insi | "$ic" > "$work/network"
chmod 700 "$work/network"
printf '\001\377\377\001\000\000\002\002\000\000\000\001\001\000\001\001' | "$work/network"
```

Expect **0, 1, 1, 0** on separate lines. The example reuses four
64-bit scratch slots across all the inputs.

## Single-head causal attention

The [causal example](causal.insi) accepts precomputed query, key and
value matrices. The first four unsigned bytes contain the token count
minus one, the query/key width minus one, the value width minus one
and a positive integer score divisor. The three matrices follow in
Q, K, V order. Each has one row per token. Weights and values use
signed INT8. The header plus all rows must fit in 65,536 bytes.

In this example, Q and K are both [[1, 0], [0, 1], [−1, 0]]. The
value rows are [[1, 2], [3, −2], [−3, 127]]. The divisor is one.
Each output row uses only the values available through that position.

```sh
cat stdlib/native/io.insi stdlib/math/decay.insi stdlib/ai/tensor.insi stdlib/ai/attention.insi examples/ai/causal.insi | "$ic" > "$work/causal"
chmod 700 "$work/causal"
printf '\002\001\001\001\001\000\000\001\377\000\001\000\000\001\377\000\001\002\003\376\375\177' | "$work/causal"
```

Divide each field by 1,000,000,000 to read the result in value units.

```text
1000000000,2000000000
2462117158,-924234316
-1171506882,84176205616
```

The first row equals the first value exactly. Later rows blend two and
three value vectors. The [attention guide](../../stdlib/ai/README.md)
covers the scaling, rounding and memory costs.

## Train a classifier

The [online classifier](learn.insi) trains from labeled input and then
predicts six additional rows in the same invocation. Read the
[record layout](../../stdlib/ai/learning.md) to supply different data.

```sh
cat stdlib/native/io.insi stdlib/ai/learning.insi examples/ai/learn.insi | "$ic" > "$work/learn"
chmod 700 "$work/learn"
{
    printf '\003\003\003\003\006'
    printf '\000z!!\001!z!\002!!z'
    printf '%s' 'x#%u01#x%0u1#%x01u'
} | "$work/learn"
```

Expect **0, 0, 1, 1, 2, 2** on separate lines. These are small
synthetic examples for checking behavior. They provide no estimate
of accuracy on production data.
