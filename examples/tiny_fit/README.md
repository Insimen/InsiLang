# Fit a tiny model in InsiLang

[slope.insi](slope.insi) learns one coefficient from training pairs instead of loading
weights. It fits least squares with one feature and no intercept. The coefficient uses
hundredths: `slope100 = truncate(100 * sum(x*y) / sum(x*x))`. Predict with
`truncate(slope100 * x / 100)`. Signed division truncates toward zero.

## Synthetic reference

| Training features | Training targets | Fitted slope × 100 | Unseen input | Prediction | Reference |
| --- | --- | ---: | ---: | ---: | ---: |
| `[-2,2,4]` | `[-3,3,6]` | 150 | 6 | 9 | 9 |
| `[-2,2,4]` | `[-5,5,10]` | 250 | 6 | 15 | 15 |
| `[1,2,3]` | `[2,3,4]` | 142 | 4 | 5 | 6 |

The first two examples keep the training features and holdout input the same;
changing the training targets changes the fitted coefficient and prediction.
In the third example the unquantized slope is `20/14`. The unseen reference target
is 6, while the integer prediction is 5. Reference targets are never passed to
the evaluator. These examples are functional checks, not an accuracy benchmark.

## Reproduce on Linux x86-64

Run from the repository root with GNU coreutils. This materializes and checks the
same [generic evaluator](../../bootstrap/evaluator/README.md) used by
`176b562b83c29fa1fc958837a10c911a8b1f970a`. The example runs locally on synthetic
data only. A wall deadline is not a production sandbox.

```sh
(
    set -eu
    export LC_ALL=C
    umask 077
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    seed_hex=bootstrap/evaluator/linux-x86_64.hex
    model=examples/tiny_fit/slope.insi
    qa=$(mktemp -d "${TMPDIR:-/tmp}/insilang_tiny_fit.XXXXXXXX")
    trap 'rm -f -- "$qa/seed" "$qa/frame" "$qa/out" "$qa/err"; rmdir -- "$qa"' 0
    tr 'a-f' 'A-F' < "$seed_hex" | basenc --base16 --decode > "$qa/seed"
    printf '%s  %s\n' '62a4291ea7968ea28c39c035b0aa02d1a18127126abc132722eeb96257dcecb7' "$qa/seed" |
        sha256sum --check --status
    chmod 700 "$qa/seed"

    frame() {
        { cat "$model"; printf '%s\n' '%%' "$@"; } > "$qa/frame"
        test "$(wc -c < "$qa/frame")" -le 4096
    }
    invoke() {
        timeout --signal=TERM --kill-after=.2s 2s "$qa/seed" \
            < "$qa/frame" > "$qa/out" 2> "$qa/err"
    }
    frame 'fit_slope100([-2,2,4],[-3,3,6])' \
          'fit_slope100([-2,2,4],[-5,5,10])' \
          'predict_holdout([-2,2,4],[-3,3,6],6)' \
          'predict_holdout([-2,2,4],[-5,5,10],6)' \
          'predict_holdout([-2,2,4],[-3,3,6],-6)' \
          'predict_holdout([-2,2,4],[-5,5,10],-6)' \
          'fit_slope100([1,2,3],[2,3,4])' \
          'predict_holdout([1,2,3],[2,3,4],4)' \
          'predict_fitted(150,8)' \
          'fit_slope100([-2,2,4],[3,-3,-6])'
    invoke
    test ! -s "$qa/err"
    printf '%s\n' 150 250 9 15 -9 -15 142 5 12 -150 | cmp -s - "$qa/out"
    cat "$qa/out"

    reject() {
        expected=$1
        shift
        frame "$@"
        rc=0
        invoke || rc=$?
        test "$rc" -eq 2
        test ! -s "$qa/out"
        grep -Fxq -- "$expected" "$qa/err"
    }
    reject 'Invocation record 1: Training features and targets must have the same length.' \
        'fit_slope100([1,2],[3])'
    reject 'Invocation record 1: At least one training feature must be nonzero.' \
        'fit_slope100([0,0],[1,2])'
    reject 'Invocation record 1: Holdout feature must be in the signed lane range.' \
        'predict_holdout([1,2],[2,4],4097)'
    reject 'Invocation record 1: Holdout feature must be in the signed lane range.' \
        'predict_holdout([1,2],[2,4],-4097)'
    reject 'Invocation record 2: Training features and targets must have the same length.' \
        'fit_slope100([1,2],[2,4])' 'fit_slope100([1,2],[3])'
    printf '%s\n' '10 expected outputs and 5 rejections verified.'
)
```

## Limits

Each training array holds 1–32 integers in the inclusive signed lane range
−4,096 to 4,096. The arrays must have equal length and at least one feature
must be nonzero. The sum of absolute pair products is at most
`32 * 4096 * 4096`; multiplying that by 100 still fits in signed 64-bit.
For integer features, `sum(abs(x)) <= sum(x*x)`, so the fitted slope in
hundredths has magnitude at most 409,600. Its product with an in-range
holdout feature also fits.
The seed checks arithmetic and rejects malformed inputs. Fitting and prediction
run entirely in InsiLang; there is no automatic training job, persistence,
general-purpose AI runtime, or claim that the toy model generalizes.
