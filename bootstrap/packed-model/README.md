# Score with one stored int16 model

Load one raw weight file on Linux x86-64 and reuse its read-only view across the
batch. The runner leaves scoring to the [InsiLang
model](../evaluator/packed_i16.insi): decode signed little-endian weights, sum the
products, then divide by 100, truncating toward zero.

[weights.i16le](weights.i16le) is a **12-byte synthetic model** with six
weights. The exact same weights in
[decimal notation](weights-decimal.txt) take **24 bytes**, counting the
brackets and commas and no trailing newline. Four rows in one batch
produce `59`, `10`, `740` and `0`. For the same source and four rows,
the complete raw frame is 1,346 bytes rather than 1,441 bytes with an
inline hex weight token repeated on each row. These are stored or framed
byte counts, not measurements of RAM, throughput, or installed size.

## Run the example

From the repository root, use Linux x86-64 and GNU coreutils:

```sh
(
    set -eu
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    pkg=bootstrap/packed-model
    qa=$(mktemp -d ./.insi-model.XXXXXXXX)
    trap 'rm -f -- "$qa/seed"; rmdir -- "$qa"' 0
    tr 'a-f' 'A-F' < "$pkg/linux-x86_64.hex" | basenc --base16 --decode > "$qa/seed"
    printf '%s  %s\n' '8f32c2feecb91b150baed062589c5dcc2db15b93032fa715fbf583986648d231' "$qa/seed" | sha256sum --check --status
    chmod 700 "$qa/seed"

    model="$pkg/weights.i16le"
    bytes=$(wc -c < "$model")
    test "$bytes" -ge 2
    test "$bytes" -le 64
    test "$((bytes % 2))" -eq 0
    {
        cat bootstrap/evaluator/packed_i16.insi
        printf '%s\n' '%%' "i16le-v1 $bytes"
        cat "$model"
        printf '\n'
        cat "$pkg/features.txt"
    } | "$qa/seed"
)
```

## The exact frame

1. Send an InsiLang function source ending in a newline, followed by a
   line containing only `%%`.
2. Send the ASCII header `i16le-v1 N` followed by one LF. `N` is the
   canonical decimal byte count of the raw model, even and between
   2 and 64. The model file itself contains only signed little-endian
   16-bit lanes, with no text or header. Use a stable file and derive
   `N` from its actual size.
3. Send exactly `N` raw bytes, then one additional LF. The payload may
   contain any byte, including LF or NUL. The count, not a search within
   the payload, determines its boundary.
4. Send one call per data row, such as
   `score_packed_i16([12,-9,100,3,7,-8])`. Choose a source-defined
   integer function declared with exactly two parameters, first
   `[byte]`, then `[int]`. Supply **only** the feature list. The runner
   injects the existing model as the first argument. The list must
   contain exactly one feature for each stored weight.

The separate runner retains the 4,096-byte total frame, 1–32 record
maximum, shared 8,192 work units and 12 KiB fixed writable scratch plus
process stack. Some batches hit the work bound before 32 rows. The
six-weight example was tested at 25 rows; its 26th row exceeds that
bound. One-lane synthetic data reached the 32-record cap. Each feature
must be within −4,096 to 4,096; the included Insi source also rejects
weights outside that range. The runner buffers all results until the
whole batch succeeds: a late invalid row emits no scores. A final
output-stream write can still fail.

The runner uses only standard I/O and process exit. It opens no model
or output files itself and gives InsiLang no new host permissions.
The shell explicitly reads the named sample files. This is not
`insi run`, a new sandbox, a model trainer, or a general inference
runtime. No process-memory improvement or platform beyond Linux x86-64
was measured. The [normal evaluator](../evaluator/README.md),
[experimental byte emitter](../bytes/README.md) and
[file launcher](../launcher/README.md) do not consume this separate
binary model frame.

See [validation.md](validation.md) for exact decimal parity, byte counts,
and rejection checks.
