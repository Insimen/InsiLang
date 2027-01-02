#!/usr/bin/env bash
# Replay inert reference fixtures against compiled InsiLang tests. No
# package execution, network, Python interpreter or generated test code.
set -euo pipefail
export LC_ALL=C NODE_NO_WARNINGS=1
umask 077
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
case $# in
    1) compiler=("$1"); runner=;;
    2) compiler=("$1" "$2"); runner=$1;;
    *) printf '%s\n' 'usage: test.sh NATIVE_COMPILER | test.sh WASI_RUNNER WASI_COMPILER' >&2; exit 2;;
esac
# GNU and BSD/macOS base64 use different decode flags.
if base64 -d </dev/null >/dev/null 2>&1; then
    decoder=(base64 -d)
else
    decoder=(base64 -D)
fi
replay() {
    local suite=$1 program=$2 label=$3 expected_rows=$4 expected_raw=$5 expected_refused=$6
    local kind count input expected extra line=0 rows=0 raw=0 refused=0 status=0
    local command=("$program")
    if [[ -n $runner ]]; then command=("$runner" "$program"); fi
    while IFS='|' read -r kind count input expected extra; do
        line=$((line + 1))
        [[ -z $extra ]] || return 2
        case "$kind:$count" in
            rows:[1-9]|rows:[1-9][0-9]|raw:1|cases:1|reject:1) ;;
            *) printf '%s\n' "$suite: malformed fixture row $line" >&2; return 2;;
        esac
        printf '%s' "$input" | "${decoder[@]}" > "$work/input"
        printf '%s' "$expected" | "${decoder[@]}" > "$work/expected"
        status=0
        "${command[@]}" < "$work/input" > "$work/actual" 2> "$work/stderr" || status=$?
        if [[ $kind == reject ]]; then
            # The strict selector/plan fixtures record exact refusal stderr;
            # legacy fixtures keep their original empty-stdout contract.
            if [[ $suite == select-unique || $suite == select-intersection || $suite == selection-plan || $suite == graph-select || $suite == graph-domains || $suite == graph-resolve || $suite == graph-drift ]]; then
                if [[ $status != 2 || -s $work/actual ]] || ! cmp -s "$work/stderr" "$work/expected"; then
                    printf '%s\n' "$suite: invalid fixture $line failed exact refusal check (status $status)" >&2
                    return 1
                fi
            else
                if [[ $status -eq 0 || $status -ge 126 || -s $work/actual || -s $work/expected ]]; then
                    printf '%s\n' "$suite: invalid fixture $line failed refusal check (status $status)" >&2
                    return 1
                fi
            fi
            if [[ $suite == lock-diff ]] && { [[ $status -ne 2 ]] || ! cmp -s "$work/stderr" <(printf '%s\n' 'Invalid package lock receipt.'); }; then
                printf '%s\n' "$suite: invalid fixture $line has unexpected refusal status or diagnostic" >&2
                return 1
            fi
            refused=$((refused + 1))
        else
            if [[ $status -ne 0 || ( ( $suite == select-unique || $suite == select-intersection || $suite == selection-plan || $suite == graph-select || $suite == graph-domains || $suite == graph-resolve || $suite == graph-drift ) && -s $work/stderr ) ]] || ! cmp -s "$work/actual" "$work/expected"; then
                printf '%s\n' "$suite: fixture $line does not match reference bytes (status $status)" >&2
                return 1
            fi
            if [[ $suite == lock-diff && -s $work/stderr ]]; then
                printf '%s\n' "$suite: successful fixture $line emitted unexpected stderr" >&2
                return 1
            fi
            if [[ $kind == raw ]]; then raw=$((raw + count)); else rows=$((rows + count)); fi
        fi
    done < "$root/stdlib/package/fixtures/$suite.cases"
    if [[ $rows -ne $expected_rows || $raw -ne $expected_raw || $refused -ne $expected_refused ]]; then
        printf '%s\n' "$suite: incomplete reference fixture coverage ($rows/$raw/$refused)" >&2
        return 1
    fi
    printf '%s: %s oracle cases, %s raw cases, %s invalid calls passed.\n' "$label" "$rows" "$raw" "$refused"
}
cat "$root/stdlib/native/io.insi" "$root/stdlib/package/semver.insi" "$root/stdlib/package/semver-test.insi" | "${compiler[@]}" > "$work/check"
chmod 700 "$work/check"
replay semver "$work/check" 'Semantic versions' 1833 8 5

cat "$root/stdlib/native/io.insi" "$root/stdlib/package/lock-diff.insi" "$root/stdlib/package/lock-diff-test.insi" | "${compiler[@]}" > "$work/lock-diff-check"
chmod 700 "$work/lock-diff-check"
replay lock-diff "$work/lock-diff-check" 'Package lock receipt differences' 182 0 78

cat "$root/stdlib/native/io.insi" "$root/stdlib/package/semver.insi" "$root/stdlib/package/constraint.insi" "$root/stdlib/package/constraint-test.insi" | "${compiler[@]}" > "$work/constraint-check"
chmod 700 "$work/constraint-check"
replay constraint "$work/constraint-check" 'Version constraints' 3510 9 7

cat "$root/stdlib/native/io.insi" "$root/stdlib/package/semver.insi" "$root/stdlib/package/constraint.insi" "$root/stdlib/package/select.insi" "$root/stdlib/package/select-test.insi" | "${compiler[@]}" > "$work/select-check"
chmod 700 "$work/select-check"
replay select "$work/select-check" 'Version selection' 159 0 24


cat "$root/stdlib/native/io.insi" "$root/stdlib/package/semver.insi" "$root/stdlib/package/constraint.insi" "$root/stdlib/package/select.insi" "$root/stdlib/package/select-unique.insi" "$root/stdlib/package/select-unique-test.insi" | "${compiler[@]}" > "$work/select-unique-check"
chmod 700 "$work/select-unique-check"
replay select-unique "$work/select-unique-check" 'Unique version keys' 53 0 49

cat "$root/stdlib/native/io.insi" "$root/stdlib/package/semver.insi" "$root/stdlib/package/constraint.insi" "$root/stdlib/package/select-intersection.insi" "$root/stdlib/package/select-intersection-test.insi" | "${compiler[@]}" > "$work/select-intersection-check"
chmod 700 "$work/select-intersection-check"
replay select-intersection "$work/select-intersection-check" 'Version intersections' 138 0 37

cat "$root/stdlib/native/io.insi" "$root/stdlib/native/binary.insi" "$root/stdlib/package/semver.insi" "$root/stdlib/package/constraint.insi" "$root/stdlib/package/impact.insi" "$root/stdlib/package/selection-plan.insi" "$root/stdlib/package/selection-plan-test.insi" | "${compiler[@]}" > "$work/selection-plan-check"
chmod 700 "$work/selection-plan-check"
replay selection-plan "$work/selection-plan-check" 'Package selection plans' 157 0 41

cat "$root/stdlib/native/io.insi" "$root/stdlib/native/binary.insi" "$root/stdlib/package/semver.insi" "$root/stdlib/package/constraint.insi" "$root/stdlib/package/impact.insi" "$root/stdlib/package/selection-plan.insi" "$root/stdlib/package/graph-select.insi" "$root/stdlib/package/graph-select-test.insi" | "${compiler[@]}" > "$work/graph-select-check"
chmod 700 "$work/graph-select-check"
replay graph-select "$work/graph-select-check" 'Graph candidate selection' 14 0 12

cat "$root/stdlib/native/io.insi" "$root/stdlib/native/binary.insi" "$root/stdlib/package/semver.insi" "$root/stdlib/package/constraint.insi" "$root/stdlib/package/impact.insi" "$root/stdlib/package/selection-plan.insi" "$root/stdlib/package/graph-select.insi" "$root/stdlib/package/graph-domains.insi" "$root/stdlib/package/graph-domains-test.insi" | "${compiler[@]}" > "$work/graph-domains-check"
chmod 700 "$work/graph-domains-check"
replay graph-domains "$work/graph-domains-check" 'Graph candidate domain diagnostics' 125 0 26


cat "$root/stdlib/native/io.insi" "$root/stdlib/native/binary.insi" "$root/stdlib/package/semver.insi" "$root/stdlib/package/constraint.insi" "$root/stdlib/package/impact.insi" "$root/stdlib/package/selection-plan.insi" "$root/stdlib/package/graph-select.insi" "$root/stdlib/package/graph-domains.insi" "$root/stdlib/package/graph-resolve.insi" "$root/stdlib/package/graph-resolve-test.insi" | "${compiler[@]}" > "$work/graph-resolve-check"
chmod 700 "$work/graph-resolve-check"
replay graph-resolve "$work/graph-resolve-check" 'Fixed graph exact key resolution' 16 0 27

cat "$root/stdlib/native/io.insi" "$root/stdlib/native/binary.insi" "$root/stdlib/package/semver.insi" "$root/stdlib/package/constraint.insi" "$root/stdlib/package/impact.insi" "$root/stdlib/package/selection-plan.insi" "$root/stdlib/package/graph-select.insi" "$root/stdlib/package/graph-domains.insi" "$root/stdlib/package/graph-resolve.insi" "$root/stdlib/package/graph-drift.insi" "$root/stdlib/package/graph-drift-test.insi" | "${compiler[@]}" > "$work/graph-drift-check"
chmod 700 "$work/graph-drift-check"
replay graph-drift "$work/graph-drift-check" 'Canonical exact selection drift' 54 0 40

# Advisory exact-key/digest receipt. Keep the existing replay suites
# unchanged; the two compact last-byte cases reconstruct the zero prefix.
cat "$root/stdlib/native/io.insi" "$root/stdlib/native/binary.insi" "$root/stdlib/package/semver.insi" "$root/stdlib/package/constraint.insi" "$root/stdlib/package/impact.insi" "$root/stdlib/package/selection-plan.insi" "$root/stdlib/package/graph-select.insi" "$root/stdlib/package/graph-domains.insi" "$root/stdlib/package/graph-resolve.insi" "$root/stdlib/package/graph-receipt.insi" "$root/stdlib/package/graph-receipt-test.insi" | "${compiler[@]}" > "$work/graph-receipt-check"
chmod 700 "$work/graph-receipt-check"
command=("$work/graph-receipt-check")
if [[ -n $runner ]]; then command=("$runner" "$work/graph-receipt-check"); fi
cases=0 last=0 refused=0
while IFS='|' read -r kind count input expected extra; do
    [[ -z $extra && $count == 1 ]]
    printf '%s' "$input" | "${decoder[@]}" > "$work/input"
    printf '%s' "$expected" | "${decoder[@]}" > "$work/expected"
    status=0
    "${command[@]}" < "$work/input" > "$work/actual" 2> "$work/stderr" || status=$?
    case "$kind" in
        reject)
            [[ $status == 2 && ! -s $work/actual ]]
            cmp "$work/expected" "$work/stderr"
            refused=$((refused+1))
            ;;
        cases)
            [[ $status == 0 && ! -s $work/stderr ]]
            cmp "$work/expected" "$work/actual"
            cases=$((cases+1))
            ;;
        last)
            [[ $status == 0 && ! -s $work/stderr ]]
            size=$(wc -c < "$work/expected")
            [[ $size -ge 1 && $size -le 3105 ]]
            { head -c "$((1048576-size))" /dev/zero; cat "$work/expected"; } > "$work/full-expected"
            cmp "$work/full-expected" "$work/actual"
            last=$((last+1))
            ;;
        *) exit 2;;
    esac
done < "$root/stdlib/package/fixtures/graph-receipt.cases"
[[ $cases == 38 && $last == 2 && $refused == 55 ]]
printf '%s\n' "Advisory exact selection receipt: $cases oracle cases, $last last-byte cases, $refused invalid calls passed."

# Advisory incremental planning: independent inert corpus plus real local
# graph-worker records and lock receipts, without executing package code.
cat "$root/stdlib/native/io.insi" "$root/stdlib/native/binary.insi" "$root/stdlib/package/lock-diff.insi" "$root/stdlib/package/impact.insi" "$root/stdlib/package/build-plan.insi" "$root/stdlib/package/build-plan-test.insi" | "${compiler[@]}" > "$work/build-plan-check"
chmod 700 "$work/build-plan-check"
command=("$work/build-plan-check")
if [[ -n $runner ]]; then command=("$runner" "$work/build-plan-check"); fi
cases=0 refused=0
while IFS='|' read -r kind count input expected extra; do
    [[ -z $extra && $count == 1 ]]
    printf '%s' "$input" | "${decoder[@]}" > "$work/input"
    printf '%s' "$expected" | "${decoder[@]}" > "$work/expected"
    status=0
    "${command[@]}" < "$work/input" > "$work/actual" 2> "$work/stderr" || status=$?
    case "$kind" in
        reject)
            [[ $status == 2 && ! -s $work/actual ]]
            cmp "$work/stderr" "$work/expected"
            refused=$((refused+1))
            ;;
        cases)
            [[ $status == 0 && ! -s $work/stderr ]]
            cmp "$work/actual" "$work/expected"
            cases=$((cases+1))
            ;;
        *) exit 2;;
    esac
done < "$root/stdlib/package/fixtures/build-plan.cases"
[[ $cases == 110 && $refused == 55 ]]
# Real builder dry lock receipts, two synthetic local snapshots. The
# graph worker is exactly the existing planner plus its report adapter.
cp -R "$root/examples/modules/package" "$work/build-plan-old"
cp -R "$work/build-plan-old" "$work/build-plan-new"
sed 's/+ 42/+ 43/' "$work/build-plan-old/number.insi" > "$work/build-plan-new/number.insi"
"$root/compiler/modules/build" --package "$work/build-plan-old/insi.package" --write-lock -o "$work/build-plan-old.lock"
"$root/compiler/modules/build" --package "$work/build-plan-new/insi.package" --write-lock -o "$work/build-plan-new.lock"
sed 's/^fn main(n)$/fn graph_plan(n)/' "$root/compiler/modules/graph.insi" > "$work/build-plan-graph-helpers"
cat "$root/stdlib/native/io.insi" "$work/build-plan-graph-helpers" "$root/tools/dependencies/graph.insi" | "${compiler[@]}" > "$work/build-plan-graph"
chmod 700 "$work/build-plan-graph"
graph=("$work/build-plan-graph")
if [[ -n $runner ]]; then graph=("$runner" "$work/build-plan-graph"); fi
for snapshot in old new; do
    cat "$work/build-plan-$snapshot/number.insi" "$work/build-plan-$snapshot/app.insi" | "${graph[@]}" > "$work/build-plan-$snapshot.graph"
    cmp "$work/build-plan-$snapshot.graph" <(printf '2\n0\n1\nnumber 0\napp 1\n')
done
build_plan_frame() {
    local file size
    for file in "$@"; do
        size=$(wc -c < "$file")
        printf '%b%b' "\\$(printf '%03o' "$((size%256))")" "\\$(printf '%03o' "$((size/256))")"
    done
    cat "$@"
}
build_plan_frame "$work/build-plan-old.lock" "$work/build-plan-old.lock" "$work/build-plan-old.graph" "$work/build-plan-old.graph" | "${command[@]}" > "$work/actual" 2> "$work/stderr"
[[ ! -s $work/stderr ]]
cmp "$work/actual" <(printf '0\n')
build_plan_frame "$work/build-plan-old.lock" "$work/build-plan-new.lock" "$work/build-plan-old.graph" "$work/build-plan-new.graph" | "${command[@]}" > "$work/actual" 2> "$work/stderr"
[[ ! -s $work/stderr ]]
cmp "$work/actual" <(printf '3\nnumber\napp\n')
printf '%s\n' "Advisory build plan: $cases independent reference cases, $refused exact refusals and two real builder/graph-worker snapshot comparisons passed."
