#!/usr/bin/env bash
# Transitional host functions for the shared InsiLang report worker.
# Sourcing this existing gate defines functions only; direct invocation
# runs the original CSV native/WASI tests below.
# Frozen synthetic reference data. No fixture is evaluated as code.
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
verify_report_fixtures() {
    local expected_valid=$1 expected_refused=$2
    [[ $expected_valid =~ ^(0|[1-9][0-9]{0,5})$ && $expected_refused =~ ^(0|[1-9][0-9]{0,5})$ ]] || return 2
    shift 2
    local ordinal expected input wantout wanterr extra status header count=0 valid=0 refused=0
    exec 3< "$here/conformance.tsv" || return 2
    IFS= read -r header <&3 || { exec 3<&-; return 2; }
    [[ $header == $'ordinal\texit\tinput_base64\tstdout_base64\tstderr_base64' ]] || { exec 3<&-; return 2; }
    while IFS=$'\t' read -r ordinal expected input wantout wanterr extra <&3; do
        count=$((count+1))
        [[ $ordinal == "$count" && ( $expected == 0 || $expected == 2 ) && -n $input && -n $wantout && -n $wanterr && -z $extra ]] || { exec 3<&-; return 2; }
        decode_fixture "$input" "$ordinal" > "$work/fixture.in" || { exec 3<&-; return 2; }
        decode_fixture "$wantout" "$ordinal" > "$work/fixture.expected.out" || { exec 3<&-; return 2; }
        decode_fixture "$wanterr" "$ordinal" > "$work/fixture.expected.err" || { exec 3<&-; return 2; }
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
            exec 3<&-
            return 1
        fi
        if [[ $status == 0 ]]; then valid=$((valid+1)); else refused=$((refused+1)); fi
    done
    exec 3<&-
    [[ $valid == "$expected_valid" && $refused == "$expected_refused" && $count == "$((expected_valid+expected_refused))" ]] || return 2
    printf 'PASS: %s exact reports and %s precise refusals on %s.\n' "$valid" "$refused" "$1"
}

# Host-only setup for every report gate. A supplied compiler has the same
# verification requirement as before. The locked order-summary gate uses
# the repository's independently verified Linux x86-64 seed.
prepare_report_checker() {
    local compiler=${1:-} name=insic-linux-x64
    checker=
    decode_argv=0
    if [[ -z $compiler ]]; then
        [[ $(uname -sm) == 'Linux x86_64' ]] || return 2
        compiler=$work/report-seed/$name
        mkdir "$work/report-seed" || return 2
        tr a-f A-F < "$root/compiler/seeds/$name.hex" | basenc --base16 --decode > "$compiler" || return 2
        awk -v n="$name" '$2 == n { print; hits++ } END { if (hits != 1) exit 1 }' \
            "$root/compiler/seeds/SHA256SUMS" > "$work/report-seed/manifest" || return 2
        (cd -- "$work/report-seed" && sha256sum --check --status manifest) || return 2
        chmod 700 "$compiler" || return 2
    fi
    cat "$root/stdlib/native/"{io,base64}.insi "$root/tools/conformance/decode-field.insi" > "$work/report-common.insi" || return 2
    cat "$work/report-common.insi" "$root/tools/csv-report/decode-fixture.insi" > "$work/report-decode.insi" || return 2
    if [[ $(uname -sm) == 'Linux x86_64' ]]; then
        cat "$work/report-common.insi" "$root/tools/conformance/report-check.insi" > "$work/report-check.insi" || return 2
        "$compiler" < "$work/report-check.insi" > "$work/report-check" || return 2
        [[ -s $work/report-check ]] || return 2
        chmod 700 "$work/report-check" || return 2
        checker=$work/report-check
        decode_argv=1
    else
        "$compiler" < "$work/report-decode.insi" > "$work/report-decode-native" || return 2
        [[ -s $work/report-decode-native ]] || return 2
        chmod 700 "$work/report-decode-native" || return 2
        decoder=("$work/report-decode-native")
    fi
}
prepare_report_wasi_decoder() {
    # CSV previously tested its stdin-only decoder in actual WASI; keep
    # that coverage even when the native argv worker checks both outputs.
    "$1" "$2" < "$work/report-decode.insi" > "$work/report-decode.wasm" || return 2
    [[ -s $work/report-decode.wasm ]] || return 2
    decoder=("$1" "$work/report-decode.wasm")
    decode_argv=0
}

if [[ ${BASH_SOURCE[0]} != "$0" ]]; then
    return
fi
set -euo pipefail
export LC_ALL=C NODE_NO_WARNINGS=1
umask 077
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
root=$(cd -- "$here/../.." && pwd -P)
[[ $# == 1 || $# == 3 ]] || { printf '%s\n' 'usage: test.sh VERIFIED_NATIVE_COMPILER [WASI_RUNNER VERIFIED_WASI_COMPILER]' >&2; exit 2; }
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

prepare_report_checker "$1"
"$here/source" > "$work/app.insi"
"$1" < "$work/app.insi" > "$work/native"
"$1" < "$work/app.insi" > "$work/native-again"
cmp "$work/native" "$work/native-again"
chmod 700 "$work/native"
"$work/native" < "$here/sample.csv" | cmp - "$here/expected.json"
verify_report_fixtures 33 40 "$work/native"
if [[ $# == 3 ]]; then
    prepare_report_wasi_decoder "$2" "$3"
    "$2" "$3" < "$work/app.insi" > "$work/app.wasm"
    "$2" "$3" < "$work/app.insi" > "$work/app-again.wasm"
    cmp "$work/app.wasm" "$work/app-again.wasm"
    "$2" "$work/app.wasm" < "$here/sample.csv" | cmp - "$here/expected.json"
    verify_report_fixtures 33 40 "$2" "$work/app.wasm"
    printf '%s\n' 'PASS: deterministic complete native/WASI compiler output and exact sample output.'
else
    printf '%s\n' 'PASS: deterministic complete native compiler output and exact sample output.'
fi
