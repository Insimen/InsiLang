#!/usr/bin/env bash
# Deterministic complete direct native/WASI builds plus synthetic oracle.
set -euo pipefail
export LC_ALL=C NODE_NO_WARNINGS=1
umask 077
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
root=$(cd -- "$here/../.." && pwd -P)
[[ $# == 1 || $# == 3 ]] || { printf '%s\n' 'usage: test.sh VERIFIED_NATIVE_COMPILER [WASI_RUNNER VERIFIED_WASI_COMPILER]' >&2; exit 2; }
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

# Frozen synthetic reference data. No fixture is evaluated as code.
checker=
decode_argv=0
decode_fixture() {
    local value=$1 ordinal=$2 piece segment=whole
    # Portable input is bounded to 64 KiB. Forward large canonical fields
    # on complete Base64 groups; only the final segment may carry padding.
    while (( ${#value} > 32768 )); do
        piece=${value:0:32768}
        if [[ $decode_argv == 1 ]]; then
            printf '%s' "$piece" | "$checker" decode "$ordinal" more || return
        else
            [[ $piece != *=* ]] || return 2
            printf '%s' "$piece" | "${decoder[@]}" || return
        fi
        value=${value:32768}
        segment=last
        # A trailing single dash is only valid as an entire empty field.
        [[ $value != - ]] || return 2
    done
    if [[ $decode_argv == 1 ]]; then
        printf '%s' "$value" | "$checker" decode "$ordinal" "$segment"
    else
        printf '%s' "$value" | "${decoder[@]}"
    fi
}
compare_stream() {
    local ordinal=$1 expected_status=$2 actual_status=$3 stream=$4 expected_file=$5 actual_file=$6
    local expected_size actual_size offset=0 block=0
    expected_size=$(wc -c < "$expected_file") || return 2
    actual_size=$(wc -c < "$actual_file") || return 2
    # The worker validates complete lengths and exit status on every
    # invocation. Host-only chunk framing preserves binary data unchanged.
    # Even an empty stream has one checked frame.
    while :; do
        {
            dd if="$expected_file" bs=32760 skip="$block" count=1 status=none || return 2
            dd if="$actual_file" bs=32760 skip="$block" count=1 status=none || return 2
        } | "$checker" compare "$ordinal" "$expected_status" "$actual_status" \
            "$expected_size" "$actual_size" "$offset" "$stream" || return
        (( offset+32760 >= expected_size )) && break
        offset=$((offset+32760))
        block=$((block+1))
    done
}
verify_fixtures() {
    local ordinal expected input wantout wanterr extra status header count=0 valid=0 refused=0
    exec 3< "$here/conformance.tsv"
    IFS= read -r header <&3
    [[ $header == $'ordinal\texit\tinput_base64\tstdout_base64\tstderr_base64' ]]
    while IFS=$'\t' read -r ordinal expected input wantout wanterr extra <&3; do
        count=$((count+1))
        [[ $ordinal == "$count" && ( $expected == 0 || $expected == 2 ) && -n $input && -n $wantout && -n $wanterr && -z $extra ]]
        decode_fixture "$input" "$ordinal" > "$work/fixture.in"
        decode_fixture "$wantout" "$ordinal" > "$work/fixture.expected.out"
        decode_fixture "$wanterr" "$ordinal" > "$work/fixture.expected.err"
        status=0
        "$@" < "$work/fixture.in" > "$work/fixture.out" 2> "$work/fixture.err" || status=$?
        local mismatch=0
        if [[ -n $checker ]]; then
            compare_stream "$ordinal" "$expected" "$status" out "$work/fixture.expected.out" "$work/fixture.out" &&
                compare_stream "$ordinal" "$expected" "$status" err "$work/fixture.expected.err" "$work/fixture.err" || mismatch=1
        else
            if [[ $status != "$expected" ]] || ! cmp -s "$work/fixture.out" "$work/fixture.expected.out" || ! cmp -s "$work/fixture.err" "$work/fixture.expected.err"; then
                mismatch=1
            fi
        fi
        if [[ $mismatch != 0 ]]; then
            printf 'Fixture %s mismatch for %s (expected exit %s, got %s).\n' "$ordinal" "$1" "$expected" "$status" >&2
            return 1
        fi
        if [[ $status == 0 ]]; then valid=$((valid+1)); else refused=$((refused+1)); fi
    done
    exec 3<&-
    [[ $valid == 33 && $refused == 40 && $count == 73 ]]
    printf 'PASS: %s exact reports and %s precise refusals on %s.\n' "$valid" "$refused" "$1"
}

# The portable argv worker runs on Linux x86-64. Its child report may be
# native or WASI; an existing WASI runner need not forward CLI arguments.
# Other native targets retain the original stdin-only decoder/check path.
cat "$root/stdlib/native/"{io,base64}.insi "$root/tools/conformance/decode-field.insi" > "$work/common.insi"
cat "$work/common.insi" "$here/decode-fixture.insi" > "$work/decode.insi"
if [[ $(uname -sm) == 'Linux x86_64' ]]; then
    cat "$work/common.insi" "$root/tools/conformance/report-check.insi" > "$work/check.insi"
    "$1" < "$work/check.insi" > "$work/check"
    chmod 700 "$work/check"
    checker=$work/check
    decode_argv=1
else
    "$1" < "$work/decode.insi" > "$work/decode-native"
    chmod 700 "$work/decode-native"
    decoder=("$work/decode-native")
fi
"$here/source" > "$work/app.insi"
"$1" < "$work/app.insi" > "$work/native"
"$1" < "$work/app.insi" > "$work/native-again"
cmp "$work/native" "$work/native-again"
chmod 700 "$work/native"
"$work/native" < "$here/sample.csv" | cmp - "$here/expected.json"
verify_fixtures "$work/native"
if [[ $# == 3 ]]; then
    # Preserve existing coverage of the stdin-only decoder compiled and
    # invoked in WASI, while checking actual output with the native worker
    # whenever its argv capability is available.
    "$2" "$3" < "$work/decode.insi" > "$work/decode.wasm"
    decoder=("$2" "$work/decode.wasm")
    decode_argv=0
    "$2" "$3" < "$work/app.insi" > "$work/app.wasm"
    "$2" "$3" < "$work/app.insi" > "$work/app-again.wasm"
    cmp "$work/app.wasm" "$work/app-again.wasm"
    "$2" "$work/app.wasm" < "$here/sample.csv" | cmp - "$here/expected.json"
    verify_fixtures "$2" "$work/app.wasm"
    printf '%s\n' 'PASS: deterministic complete native/WASI compiler output and exact sample output.'
else
    printf '%s\n' 'PASS: deterministic complete native compiler output and exact sample output.'
fi
