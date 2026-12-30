# Score with packed 16-bit weights

Use [`score_packed_i16`](packed_i16.insi) instead of
[`score_hundredths`](fixed_point.insi) when the weights already arrive
as bytes. Each signed weight occupies two bytes, low byte first.
For example, `7d00ceff` stores `[125,-50]`, meaning `[1.25,-0.50]`.

The function requires 1–32 integer features and exactly two weight bytes
per feature. Weights and features use the same −4,096 to 4,096 range as
the decimal example. The fold decodes one weight at a time, accumulates
checked integer products, and divides the final total by 100, truncating
toward zero. It does not quantize or build an expanded weight array.
The evaluator's existing input and work limits still apply.

## Try it

From the repository root on Linux x86-64 with GNU coreutils, paste this
block into a terminal. It uses the existing evaluator, not a new runtime.

```sh
(
    set -eu
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    qa=$(mktemp -d ./.insilang-packed-i16.XXXXXXXX)
    seed="$qa/seed"
    trap 'rm -f -- "$seed" "$qa/out" "$qa/err"; rmdir -- "$qa"' 0
    tr 'a-f' 'A-F' < bootstrap/evaluator/linux-x86_64.hex | basenc --base16 --decode > "$seed"
    printf '%s  %s\n' '62a4291ea7968ea28c39c035b0aa02d1a18127126abc132722eeb96257dcecb7' "$seed" | sha256sum --check --status
    chmod 700 "$seed"
    source=bootstrap/evaluator/packed_i16.insi

    { cat "$source"
      printf '%s\n' '%%' \
          'score_packed_i16(hex"7d00ceff",[160,30])' \
          'score_packed_i16(hex"7d00ceff",[30,160])' \
          'score_packed_i16(hex"6400",[99])' \
          'score_packed_i16(hex"6400",[100])' \
          'score_packed_i16(hex"001000f0",[1,1])'
    } | "$seed"

    if { cat "$source"
         printf '%s\n' '%%' 'score_packed_i16(hex"6400",[100])' \
             'score_packed_i16(hex"640001",[100,1])'
       } | "$seed" > "$qa/out" 2> "$qa/err"; then
        exit 1
    else
        test "$?" -eq 2
    fi
    test ! -s "$qa/out"
    test "$(cat "$qa/err")" = 'Invocation record 2: Packed weight byte count must be twice the feature count.'
)
```

The first batch prints `185`, `-42`, `99`, `100`, and `0`, one value per
line. The second batch fails on its odd byte count and emits no scores,
including the first record's result.

## What gets smaller

Six raw weights take 12 bytes. The sample decimal token
`[137,-83,49,206,-174,91]` takes 24 bytes, but the corresponding
`hex"8900adff3100ce0052ff5b00"` token takes 29 bytes. The current text
frame sends the token again in every call. This example demonstrates
exact scoring from a packed byte view, not smaller files, lower process
memory, or faster execution.
