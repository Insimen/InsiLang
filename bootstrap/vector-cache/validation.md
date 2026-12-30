# Verify the cache and compare work budgets

Run from the repository root on Linux x86-64. Both experimental seeds
are pinned by exact SHA-256. They are decoded into temporary files
for comparison; this does not reconstruct either from source.
The example runs synthetic data only, with the same checks and
8,192-work budget on both runners.

```sh
(
    set -eu
    export LC_ALL=C
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    pkg=bootstrap/vector-cache
    qa=$(mktemp -d ./.insi-cache-qa.XXXXXXXX)
    trap 'rm -f -- "$qa/new" "$qa/old" "$qa/new.out" "$qa/old.out" "$qa/err" "$qa/generic.insi"; rmdir -- "$qa"' 0

    unpack() {
        tr 'a-f' 'A-F' < "$1" | basenc --base16 --decode > "$2"
        printf '%s  %s\n' "$3" "$2" | sha256sum --check --status
        chmod 700 "$2"
    }
    unpack "$pkg/linux-x86_64.hex" "$qa/new" d2d4ba495bd1a0643750cd09a2e582a8f1cec1347d32e5e1f69037c8e2eb3bd5
    unpack bootstrap/vector/linux-x86_64.hex "$qa/old" f3540ffa51063bba3c3407ddce8109b982c782796d14034b598e1fb4833b9b2d

    before=examples/two_layer/two_layer.insi
    after="$pkg/two_layer.insi"
    sample=examples/two_layer/invocations.txt
    { cat "$before"; printf '%s\n' '%%'; cat "$sample"; } | "$qa/old" > "$qa/old.out"
    { cat "$after"; printf '%s\n' '%%'; cat "$sample"; } | "$qa/new" > "$qa/new.out"
    cmp -- "$qa/old.out" "$qa/new.out"
    printf '%s\n' '[140,20]' '[40,40]' '[120,-60]' '[0,0]' | diff -u - "$qa/new.out"

    invoke() {
        program=$1
        runner=$2
        shift 2
        { cat "$program"; printf '%s\n' '%%' "$@"; } | "$runner"
    }
    reject() {
        message=$1
        shift
        code=0
        invoke "$@" > "$qa/new.out" 2> "$qa/err" || code=$?
        test "$code" -eq 2
        test ! -s "$qa/new.out"
        printf '%s\n' "$message" | diff -u - "$qa/err"
    }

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
    invoke "$before" "$qa/old" "$heavy" > "$qa/old.out"
    printf '%s\n' "[$expected]" | diff -u - "$qa/old.out"
    reject 'Invocation record 2: Execution exceeds 8192 work units.' \
        "$before" "$qa/old" "$heavy" "$heavy"
    reject 'Invocation record 2: Execution exceeds 8192 work units.' \
        "$before" "$qa/new" "$heavy" "$heavy"
    invoke "$after" "$qa/new" "$heavy" "$heavy" "$heavy" "$heavy" > "$qa/new.out"
    printf '%s\n' "[$expected]" "[$expected]" "[$expected]" "[$expected]" |
        diff -u - "$qa/new.out"
    reject 'Invocation record 5: Vector batch exceeds 64 integer lanes.' \
        "$after" "$qa/new" "$heavy" "$heavy" "$heavy" "$heavy" "$heavy"

    cat > "$qa/generic.insi" <<'END_INSI'
fn offsets(base, size) -> [int]
    let values = for i in 0..size
        base + i * i
    for j in 0..len(values)
        at(values, j)
END_INSI
    invoke "$qa/generic.insi" "$qa/new" 'offsets(-3,4)' 'offsets(7,1)' > "$qa/new.out"
    printf '%s\n' '[-3,-2,1,6]' '[7]' | diff -u - "$qa/new.out"
    reject 'Invocation record 2: Cached view range requires 0 <= start < end <= 16.' \
        "$qa/generic.insi" "$qa/new" 'offsets(-3,4)' 'offsets(7,17)'
    printf '%s\n' 'Matching scores, scoped cache, and equal work budget verified.'
)
```

The comparison verifies the original scores, then a larger case that
exhausts uncached fuel. Running the unchanged uncached source on the
new runner still reaches the same limit. The changed InsiLang program,
not a different fuel limit, enables the four-record batch. The work
budget and capacity test does not measure process memory or elapsed
time. The final test shows an unrelated cached view and verifies that
an invalid later cache range emits no earlier results.

Native comparisons also exercised every legal two-layer shape in the
32-entry input model and varied signed weights/features against an
independent staged reference. Scope tests covered no read during its
own initializer, no cross-function capture, no scalar/byte conversion,
and no reading stale elements after a smaller cache in the next
record.
