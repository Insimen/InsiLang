#!/usr/bin/env bash
# Direct native/WASI deterministic compilation and independent synthetic QA.
set -euo pipefail
export LC_ALL=C NODE_NO_WARNINGS=1
umask 077
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
root=$(cd -- "$here/../.." && pwd -P)
[[ $# == 1 || $# == 3 ]] || { printf '%s\n' 'usage: test.sh VERIFIED_NATIVE_COMPILER [WASI_RUNNER VERIFIED_WASI_COMPILER]' >&2; exit 2; }
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

# Reuse the existing host-only adapter; actual fixture decoding and
# byte comparisons run in the shared InsiLang worker.
source "$root/tools/csv-report/test.sh"
prepare_report_checker "$1"
"$here/source" > "$work/app.insi"
"$1" < "$work/app.insi" > "$work/native"
"$1" < "$work/app.insi" > "$work/native-again"
cmp "$work/native" "$work/native-again"
chmod 700 "$work/native"
"$work/native" < "$here/sample.json" | cmp - "$here/expected.json"
verify_report_fixtures 46 38 "$work/native"
if [[ $# == 3 ]]; then
    "$2" "$3" < "$work/app.insi" > "$work/app.wasm"
    "$2" "$3" < "$work/app.insi" > "$work/app-again.wasm"
    cmp "$work/app.wasm" "$work/app-again.wasm"
    "$2" "$work/app.wasm" < "$here/sample.json" | cmp - "$here/expected.json"
    verify_report_fixtures 46 38 "$2" "$work/app.wasm"
    printf '%s\n' 'PASS: deterministic complete native/WASI compiler output and exact sample catalog response.'
else
    printf '%s\n' 'PASS: deterministic complete native compiler output and exact sample catalog response.'
fi
