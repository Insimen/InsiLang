#!/usr/bin/env bash
# Synthetic report QA; no network or user package data.
set -euo pipefail
export LC_ALL=C NODE_NO_WARNINGS=1
umask 077
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
[[ $# -le 1 ]] || { printf '%s\n' 'usage: test.sh [WASI_RUNNER]' >&2; exit 2; }
python3 -I "$root/tools/dependencies/test-report.py" "$root/tools/dependencies/insi-deps"
if [[ $# == 0 ]]; then exit 0; fi
work=$(mktemp -d); trap 'rm -rf -- "$work"' EXIT
runner=$1
name=insic.wasm
if [[ $(uname -sm) == 'Darwin arm64' ]]; then
    /usr/bin/xxd -r -p "$root/compiler/seeds/$name.hex" > "$work/$name"
    actual=$(/usr/bin/shasum -a 256 < "$work/$name")
else
    tr a-f A-F < "$root/compiler/seeds/$name.hex" | basenc --base16 --decode > "$work/$name"
    actual=$(sha256sum < "$work/$name")
fi
expected=$(awk -v name="$name" '$2 == name {print $1}' "$root/compiler/seeds/SHA256SUMS")
[[ $expected =~ ^[a-f0-9]{64}$ && $actual == "$expected  -" ]]
printf '%s\n' "$name: OK"
[[ $(grep -xc 'fn main(n)' "$root/compiler/modules/graph.insi") == 1 ]]
sed 's/^fn main(n)$/fn graph_plan(n)/' "$root/compiler/modules/graph.insi" > "$work/helpers"
cat "$root/stdlib/native/io.insi" "$root/compiler/modules/package.insi" | "$runner" "$work/$name" > "$work/plan-reader"
for tool in role graph; do
    cat "$root/stdlib/native/io.insi" "$work/helpers" "$root/tools/dependencies/$tool.insi" | "$runner" "$work/$name" > "$work/$tool"
done
cat "$root/stdlib/native/"{io,utf8,utf8_text,web}.insi "$root/tools/dependencies/report.insi" | "$runner" "$work/$name" > "$work/render"
fixture="$root/tools/dependencies/workers-conformance.tsv"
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
    case $tool in plan-reader|role|graph|render) ;; *) exit 2;; esac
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
[[ $valid == 7 && $refused == 10 && $count == 17 ]]
printf 'PASS: %s exact successful worker calls, %s precise worker refusals.\n' "$valid" "$refused"
printf "%s\n" "PASS: WASI manifest, role, real graph planner, text/JSON renderer and internal-record refusal."
