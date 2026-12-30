# Verify the raw packed model

Run from the repository root on Linux x86-64 with GNU coreutils.
The two seeds are digest-pinned prebuilt bootstraps, not rebuilt in
this recipe. Everything written by these commands goes into a new
temporary directory; the sources and sample data are not modified.

```sh
(
    set -eu
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    pkg=bootstrap/packed-model
    src=bootstrap/evaluator/packed_i16.insi
    decimal_src=bootstrap/evaluator/fixed_point.insi
    model="$pkg/weights.i16le"
    features="$pkg/features.txt"
    qa=$(mktemp -d ./.insi-model-qa.XXXXXXXX)
    trap 'rm -f -- "$qa/seed" "$qa/reference" "$qa/want" "$qa/packed.frame" "$qa/old.frame" "$qa/raw" "$qa/decimal" "$qa/hex" "$qa/err"; rmdir -- "$qa"' 0

    unpack() {
        tr 'a-f' 'A-F' < "$1" | basenc --base16 --decode > "$2"
        printf '%s  %s\n' "$3" "$2" | sha256sum --check --status
        chmod 700 "$2"
    }
    unpack "$pkg/linux-x86_64.hex" "$qa/seed" 8f32c2feecb91b150baed062589c5dcc2db15b93032fa715fbf583986648d231
    unpack bootstrap/evaluator/linux-x86_64.hex "$qa/reference" 62a4291ea7968ea28c39c035b0aa02d1a18127126abc132722eeb96257dcecb7

    test "$(wc -c < "$model")" -eq 12
    test "$(wc -c < "$pkg/weights-decimal.txt")" -eq 24
    printf '%s\n' '59' '10' '740' '0' > "$qa/want"

    { cat "$src"; printf '%s\n' '%%' 'i16le-v1 12'; cat "$model"
      printf '\n'; cat "$features"; } > "$qa/packed.frame"
    "$qa/seed" < "$qa/packed.frame" > "$qa/raw"
    cmp -- "$qa/want" "$qa/raw"

    model_hex=$(basenc --base16 -w0 < "$model" | tr 'A-F' 'a-f')
    { cat "$src"; printf '%s\n' '%%'
      sed "s/^score_packed_i16(/score_packed_i16(hex\"$model_hex\",/" "$features"; } > "$qa/old.frame"
    "$qa/reference" < "$qa/old.frame" > "$qa/hex"
    cmp -- "$qa/raw" "$qa/hex"
    test "$(wc -c < "$qa/packed.frame")" -eq 1346
    test "$(wc -c < "$qa/old.frame")" -eq 1441

    model_decimal=$(cat "$pkg/weights-decimal.txt")
    { cat "$decimal_src"; printf '%s\n' '%%'
      sed "s/^score_packed_i16(/score_hundredths($model_decimal,/" "$features"; } |
        "$qa/reference" > "$qa/decimal"
    cmp -- "$qa/raw" "$qa/decimal"

    status=0
    { cat "$qa/packed.frame"; printf '%s\n' 'score_packed_i16([1,2])'; } |
        "$qa/seed" > "$qa/raw" 2> "$qa/err" || status=$?
    test "$status" -eq 2
    test ! -s "$qa/raw"
    printf '%s\n' 'Invocation record 5: Feature count must match the stored weight count.' |
        diff -u - "$qa/err"

    for kind in wrong_version odd truncated; do
        header='i16le-v1 12'
        case "$kind" in
            wrong_version) header='i16le-v2 12';;
            odd) header='i16le-v1 11';;
        esac
        status=0
        { cat "$src"; printf '%s\n' '%%' "$header"
          if test "$kind" = truncated; then head -c 11 "$model"; else cat "$model"; fi
          printf '\n'; cat "$features"; } |
            "$qa/seed" > "$qa/raw" 2> "$qa/err" || status=$?
        test "$status" -eq 2
        test ! -s "$qa/raw"
        printf '%s\n' 'Use i16le-v1 with an even length from 2 to 64 and exactly that many raw model bytes.' |
            diff -u - "$qa/err"
    done
    printf '%s\n' 'Raw model size, score parity and rejection checks passed.'
)
```

The valid cases test the identical four rows through the new raw
model runner, the original repeated-hex scoring path, and the
original decimal weighted sum. The invalid cases verify that the
runner rejects a late shape mismatch, an unsupported frame version,
an odd size, and a truncated payload without printing any earlier
scores.

One model payload is loaded into the existing first read-only view;
separate feature lists fill the second view. The bounds are enforced
before any result is emitted. The payload length is part of the
input frame, not inferred from the model bytes. The weight format is
deliberately only one vector; no extra dimensions, scaling metadata,
floats, training, or public production support are implied.
