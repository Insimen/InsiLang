#!/usr/bin/env bash
# Direct native/WASI deterministic compilation and independent synthetic QA.
set -euo pipefail
export LC_ALL=C NODE_NO_WARNINGS=1
umask 077
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
[[ $# == 1 || $# == 3 ]] || { printf '%s\n' 'usage: test.sh VERIFIED_NATIVE_COMPILER [WASI_RUNNER VERIFIED_WASI_COMPILER]' >&2; exit 2; }
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

# Frozen synthetic reference data. No fixture is evaluated as code.
decode_flag=-d
if ! base64 -d </dev/null >/dev/null 2>&1; then decode_flag=-D; fi
decode_fixture() {
    if [[ $1 == - ]]; then :; else printf '%s' "$1" | base64 "$decode_flag"; fi
}
verify_fixtures() {
    local ordinal expected input wantout wanterr extra status header count=0 valid=0 refused=0
    exec 3< "$here/conformance.tsv"
    IFS= read -r header <&3
    [[ $header == $'ordinal\texit\tinput_base64\tstdout_base64\tstderr_base64' ]]
    while IFS=$'\t' read -r ordinal expected input wantout wanterr extra <&3; do
        count=$((count+1))
        [[ $ordinal == "$count" && ( $expected == 0 || $expected == 2 ) && -n $input && -n $wantout && -n $wanterr && -z $extra ]]
        decode_fixture "$input" > "$work/fixture.in"
        decode_fixture "$wantout" > "$work/fixture.expected.out"
        decode_fixture "$wanterr" > "$work/fixture.expected.err"
        status=0
        "$@" < "$work/fixture.in" > "$work/fixture.out" 2> "$work/fixture.err" || status=$?
        if [[ $status != "$expected" ]] || ! cmp -s "$work/fixture.out" "$work/fixture.expected.out" || ! cmp -s "$work/fixture.err" "$work/fixture.expected.err"; then
            printf 'Fixture %s mismatch for %s (expected exit %s, got %s).\n' "$ordinal" "$1" "$expected" "$status" >&2
            return 1
        fi
        if [[ $status == 0 ]]; then valid=$((valid+1)); else refused=$((refused+1)); fi
    done
    exec 3<&-
    [[ $valid == 46 && $refused == 38 && $count == 84 ]]
    printf 'PASS: %s exact reports and %s precise refusals on %s.\n' "$valid" "$refused" "$1"
}

"$here/source" > "$work/app.insi"
"$1" < "$work/app.insi" > "$work/native"
"$1" < "$work/app.insi" > "$work/native-again"
cmp "$work/native" "$work/native-again"
chmod 700 "$work/native"
"$work/native" < "$here/sample.json" | cmp - "$here/expected.json"
verify_fixtures "$work/native"
if [[ $# == 3 ]]; then
    "$2" "$3" < "$work/app.insi" > "$work/app.wasm"
    "$2" "$3" < "$work/app.insi" > "$work/app-again.wasm"
    cmp "$work/app.wasm" "$work/app-again.wasm"
    "$2" "$work/app.wasm" < "$here/sample.json" | cmp - "$here/expected.json"
    verify_fixtures "$2" "$work/app.wasm"
    printf '%s\n' 'PASS: deterministic complete native/WASI compiler output and exact sample catalog response.'
else
    printf '%s\n' 'PASS: deterministic complete native compiler output and exact sample catalog response.'
fi
