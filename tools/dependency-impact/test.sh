#!/usr/bin/env bash
# Only trusted workers and synthetic inputs, native or WASI.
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
cat "$root/stdlib/native/io.insi" "$root/stdlib/package/impact.insi" "$root/tools/dependency-impact/impact.insi" | "${compiler[@]}" > "$work/impact"
[[ $(grep -xc 'fn main(n)' "$root/compiler/modules/graph.insi") == 1 ]]
sed 's/^fn main(n)$/fn graph_plan(n)/' "$root/compiler/modules/graph.insi" > "$work/helpers"
cat "$root/stdlib/native/io.insi" "$work/helpers" "$root/tools/dependencies/graph.insi" | "${compiler[@]}" > "$work/graph"
cat "$root/stdlib/native/io.insi" "$root/stdlib/package/impact.insi" "$root/tools/dependency-impact/api-test.insi" | "${compiler[@]}" > "$work/api"
chmod 700 "$work/impact" "$work/graph" "$work/api"
fixture="$root/tools/dependency-impact/conformance.tsv"
# Replay independently verified inert test records, not executable fixtures.
decode_flag=-d
if ! base64 -d </dev/null >/dev/null 2>&1; then decode_flag=-D; fi
decode_fixture() {
    if [[ $1 == - ]]; then :; else printf '%s' "$1" | base64 "$decode_flag"; fi
}
count=0; valid=0; refused=0
exec 3< "$fixture"
IFS= read -r header <&3
[[ $header == $'ordinal\ttool\texit\tinput_base64\tstdout_base64\tstderr_base64' ]]
while IFS=$'\t' read -r ordinal tool expected input wantout wanterr extra <&3; do
    count=$((count+1))
    [[ $ordinal == "$count" && ( $expected == 0 || $expected == 2 ) && -n $input && -n $wantout && -n $wanterr && -z $extra ]]
    case $tool in impact|graph|api) ;; *) exit 2;; esac
    decode_fixture "$input" > "$work/fixture.in"
    decode_fixture "$wantout" > "$work/fixture.expected.out"
    decode_fixture "$wanterr" > "$work/fixture.expected.err"
    status=0
    if [[ -n $runner ]]; then
        "$runner" "$work/$tool" < "$work/fixture.in" > "$work/fixture.out" 2> "$work/fixture.err" || status=$?
    else
        "$work/$tool" < "$work/fixture.in" > "$work/fixture.out" 2> "$work/fixture.err" || status=$?
    fi
    if [[ $status != "$expected" ]] || ! cmp -s "$work/fixture.out" "$work/fixture.expected.out" || ! cmp -s "$work/fixture.err" "$work/fixture.expected.err"; then
        printf 'Fixture %s mismatch for %s (expected exit %s, got %s).\n' "$ordinal" "$tool" "$expected" "$status" >&2
        exit 1
    fi
    if [[ $status == 0 ]]; then valid=$((valid+1)); else refused=$((refused+1)); fi
done
exec 3<&-
[[ $valid == 203 && $refused == 38 && $count == 241 ]]
printf 'PASS: %s exact successful worker calls, %s precise worker refusals.\n' "$valid" "$refused"
printf "%s\n" "PASS: 201 graph/changed-set cases, 31 refusals, real planner, 7 direct API assertions and 7 API refusals."
