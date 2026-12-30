# A small two-layer model

Run a two-layer integer model using the weights and input shown below.

```insi
two_layer([2, 100,-100,50,50, 100,100,-50,100], [100,20])
```

Result: **`[140,20]`**. Try the same model with `[-20,100]` to get
`[40,40]`. The weights are hand-chosen for this example, not learned.

The first number in the model is the hidden width. Here it is `2`.
The next four numbers are the two hidden weight rows; the last four
are the two output weight rows. The input length supplies the first
layer's column count, and the remaining weights must form complete
output rows of hidden width. The input and both matrices are data,
not constants in [the program](two_layer.insi).

For `[100,20]` the first layer computes `[80,60]` in hundredths.
The activation, ReLU, replaces any negative hidden value with zero.
The second layer then returns `[140,20]`. Each layer checks signed
integer arithmetic and divides its sum by 100, truncating toward zero.
The output layer is linear and can return a negative score, such as
`-60` for the third [sample record](invocations.txt).

## Run the four examples

From the repository root on Linux x86-64 with GNU coreutils:

```sh
(
    set -eu
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    pkg=examples/two_layer
    seed=$(mktemp ./.insi-two-layer.XXXXXXXX)
    trap 'rm -f -- "$seed"' 0
    tr 'a-f' 'A-F' < bootstrap/vector/linux-x86_64.hex | basenc --base16 --decode > "$seed"
    printf '%s  %s\n' 'f3540ffa51063bba3c3407ddce8109b982c782796d14034b598e1fb4833b9b2d' "$seed" |
        sha256sum --check --status
    chmod 700 "$seed"
    { cat "$pkg/two_layer.insi"; printf '%s\n' '%%'; cat "$pkg/invocations.txt"; } | "$seed"
)
```

The four result lines are `[140,20]`, `[40,40]`, `[120,-60]`,
and `[0,0]`. For reproducible signed rounding, model changes,
shape rejection and work limits, see [validation.md](validation.md).

## What fits

If the input has `D` features, the hidden layer has width `H`,
and the output has `R` rows, the model needs exactly
`1 + H × (D + R)` integer entries, at most 32. All three dimensions
must be positive. Each weight and input is between −4,096 and 4,096.

The existing experimental [vector runner](../../bootstrap/vector/README.md)
returns the whole output in one invocation. It cannot pass a returned
vector into another function. Instead, this program recomputes each
hidden activation for each output row inside InsiLang. There is no
intermediate hidden array or host loop, but the extra work matters
as the output grows. It evaluates `H × R` hidden dot products instead
of `H`. A larger synthetic shape ran once; repeating it in the same
batch hit the shared 8,192-work limit and produced no output.

No runtime code or bootstrap changes are needed. The example is small
two-layer fixed-point inference, without bias, training, arbitrary
layer composition, or a general tensor runtime. It does not establish
a speed or memory advantage. The [Linux file launcher](../../bootstrap/launcher/README.md)
can run this source. For regular file use it also supports the
[cached variant](../../bootstrap/vector-cache/README.md).
