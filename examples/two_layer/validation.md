# Verify the two-layer example

Run from the repository root on Linux x86-64 using GNU coreutils.
The exact existing vector runner is decoded and digest-checked; this
does not build a new runtime. Temporary files are removed on exit.

```sh
(
    set -eu
    export LC_ALL=C
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    pkg=examples/two_layer
    source="$pkg/two_layer.insi"
    qa=$(mktemp -d ./.insi-two-layer-qa.XXXXXXXX)
    trap 'rm -f -- "$qa/seed" "$qa/out" "$qa/err"; rmdir -- "$qa"' 0
    tr 'a-f' 'A-F' < bootstrap/vector/linux-x86_64.hex | basenc --base16 --decode > "$qa/seed"
    printf '%s  %s\n' 'f3540ffa51063bba3c3407ddce8109b982c782796d14034b598e1fb4833b9b2d' "$qa/seed" |
        sha256sum --check --status
    chmod 700 "$qa/seed"

    invoke() {
        { cat "$source"; printf '%s\n' '%%' "$@"; } | "$qa/seed"
    }
    reject() {
        expected=$1
        shift
        code=0
        invoke "$@" > "$qa/out" 2> "$qa/err" || code=$?
        test "$code" -eq 2
        test ! -s "$qa/out"
        printf '%s\n' "$expected" | diff -u - "$qa/err"
    }

    { cat "$source"; printf '%s\n' '%%'; cat "$pkg/invocations.txt"; } |
        "$qa/seed" > "$qa/out"
    printf '%s\n' '[140,20]' '[40,40]' '[120,-60]' '[0,0]' | diff -u - "$qa/out"

    original='two_layer([2,100,-100,50,50,100,100,-50,100],[100,20])'
    changed='two_layer([2,100,-100,50,50,100,100,-100,0],[100,20])'
    invoke "$original" "$changed" > "$qa/out"
    printf '%s\n' '[140,20]' '[140,-80]' | diff -u - "$qa/out"

    invoke 'two_layer([1,100,-51],[99])' 'two_layer([1,-51,100],[99])' \
        'two_layer([1,50,50],[99])' 'two_layer([1,4096,-4096],[4096])' > "$qa/out"
    printf '%s\n' '[-50]' '[0]' '[24]' '[-6871941]' | diff -u - "$qa/out"

    reject 'Invocation record 2: Hidden width must be positive.' \
        "$original" 'two_layer([0,100,100],[1])'
    reject 'Invocation record 2: Model needs a complete output row after the hidden weights.' \
        "$original" 'two_layer([2,100,-100,50],[100,20])'
    reject 'Invocation record 2: Output weights must form complete rows of hidden width.' \
        "$original" 'two_layer([2,100,-100,50,50,100,100,-50],[100,20])'

    model=1
    input=100
    expected=1500
    n=0
    while test "$n" -lt 31; do
        model="$model,100"
        if test "$n" -lt 14; then input="$input,100"; fi
        if test "$n" -lt 15; then expected="$expected,1500"; fi
        n=$((n + 1))
    done
    heavy="two_layer([$model],[$input])"
    invoke "$heavy" > "$qa/out"
    printf '%s\n' "[$expected]" | diff -u - "$qa/out"
    reject 'Invocation record 2: Execution exceeds 8192 work units.' "$heavy" "$heavy"
    printf '%s\n' 'Two-layer fixed-point reference and rejection checks passed.'
)
```

For the first example, the hidden sums before dividing are
`100 × 100 − 100 × 20 = 8000` and
`50 × 100 + 50 × 20 = 6000`. After scale and activation, the second
layer sees `[80,60]`. Its output sums are
`100 × 80 + 100 × 60 = 14000` and
`−50 × 80 + 100 × 60 = 2000`, giving `[140,20]`.
With the same model, the second and third inputs activate a different
hidden unit and produce different outputs. A later shape or budget
failure prints no earlier scores.

Native testing also exercised all 681 legal matrix shapes with up to
32 model entries, plus an independent staged integer reference for
235 batches with varied signed weights and inputs. The tests check
correctness and bounded behavior, not speed, process RAM, or accuracy
on a trained model.
