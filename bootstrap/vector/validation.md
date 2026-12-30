# Verify whole-vector output

From the repository root on Linux x86-64, run this synthetic validation.
It uses the unchanged scalar-row evaluator as one independent reference.
Both executables are decoded with pinned digests from their tracked hex
listings, which does not rebuild the evaluators from source.

```sh
(
    set -eu
    export LC_ALL=C
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    pkg=bootstrap/vector
    src="$pkg/dense_vector.insi"
    qa=$(mktemp -d ./.insi-vector-qa.XXXXXXXX)
    trap 'rm -f -- "$qa/seed" "$qa/original" "$qa/out" "$qa/err" "$qa/generic.insi"; rmdir -- "$qa"' 0

    unpack() {
        tr 'a-f' 'A-F' < "$1" | basenc --base16 --decode > "$2"
        printf '%s  %s\n' "$3" "$2" | sha256sum --check --status
        chmod 700 "$2"
    }
    unpack "$pkg/linux-x86_64.hex" "$qa/seed" f3540ffa51063bba3c3407ddce8109b982c782796d14034b598e1fb4833b9b2d
    unpack bootstrap/evaluator/linux-x86_64.hex "$qa/original" 62a4291ea7968ea28c39c035b0aa02d1a18127126abc132722eeb96257dcecb7

    { cat "$src"; printf '%s\n' '%%'; cat "$pkg/vectors.txt"; } | "$qa/seed" > "$qa/out"
    printf '%s\n' '[185,-42,51]' '[-42,185,25]' '[-50,125,10]' |
        diff -u - "$qa/out"

    { cat bootstrap/evaluator/dense_row.insi
      printf '%s\n' '%%' \
          'dense_row_hundredths([125,-50,-50,125,30,10],[160,30],0)' \
          'dense_row_hundredths([125,-50,-50,125,30,10],[160,30],1)' \
          'dense_row_hundredths([125,-50,-50,125,30,10],[160,30],2)'; } |
        "$qa/original" > "$qa/out"
    printf '%s\n' '185' '-42' '51' | diff -u - "$qa/out"

    expect_rejection() {
        message=$1
        program=$2
        shift 2
        status=0
        { cat "$program"; printf '%s\n' '%%' "$@"; } |
            "$qa/seed" > "$qa/out" 2> "$qa/err" || status=$?
        test "$status" -eq 2
        test ! -s "$qa/out"
        printf '%s\n' "$message" | diff -u - "$qa/err"
    }

    expect_rejection 'Invocation record 2: Flattened weight count must be a multiple of the column count.' \
        "$src" 'matvec([1,2,3,4],[10,20])' 'matvec([1,2,3],[10,20])'
    expect_rejection 'Invocation record 1: Column count must match the feature count.' \
        "$src" 'dense_vector([1,2],[10,20],1)'

    cat > "$qa/generic.insi" <<'END_INSI'
fn range(start, end) -> [int]
    for lane in start..end
        lane * 2

fn constant_pair(value) -> [int]
    for lane in 0..2
        value

fn plain(n)
    n
END_INSI
    { cat "$qa/generic.insi"; printf '%s\n' '%%' 'range(1,4)'; } | "$qa/seed" > "$qa/out"
    printf '%s\n' '[2,4,6]' | diff -u - "$qa/out"
    expect_rejection 'Invocation record 2: Vector results cannot be mixed with integer or text results.' \
        "$qa/generic.insi" 'range(0,2)' 'plain(8)'
    expect_rejection 'Invocation record 3: Vector batch exceeds 64 integer lanes.' \
        "$qa/generic.insi" 'range(0,32)' 'range(0,32)' 'range(0,1)'
    expect_rejection 'Invocation record 1: Vector range requires 0 <= start < end <= 32.' \
        "$qa/generic.insi" 'range(1,1)'

    { cat "$qa/generic.insi"; printf '%s\n' '%%'; n=0
      while test "$n" -lt 32; do
          printf '%s\n' 'constant_pair(-9223372036854775808)'
          n=$((n + 1))
      done; } | "$qa/seed" > "$qa/out"
    test "$(wc -c < "$qa/out")" -eq 1408
    test "$(wc -l < "$qa/out")" -eq 32
    printf '%s\n' 'Whole vectors, prior row parity, and batch rejection checks passed.'
)
```

The example checks three different feature inputs, exact previous
scalar parity, an unrelated range expression, wrong shape and declared
columns, mixed result types, a late lane-budget violation, an empty
range, and the worst-case 1,408-byte vector batch. The latter uses 32
vectors of two signed 64-bit minimum values. A vector owns one opening
bracket, one closing bracket and a newline. With 64 lanes and 32
records, no result needs more than 20 characters per integer plus its
commas and brackets.

Native synthetic testing also covered all rectangular shapes within
32 total weights, signed randomized inputs, overflow in a later lane,
a later record failing after earlier success, the 4 KiB boundary,
and the shared work cap. The evaluator buffers vectors in the existing
result arena until validation finishes. No value from a failed batch is
written to stdout. These are bounded run and byte-count checks, not a
comparison of model throughput or process memory.
