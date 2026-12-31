#!/usr/bin/env bash
# Direct native/WASI deterministic compilation and independent synthetic QA.
set -euo pipefail
export LC_ALL=C NODE_NO_WARNINGS=1
umask 077
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
[[ $# == 3 ]] || { printf '%s\n' 'usage: test.sh VERIFIED_NATIVE_COMPILER WASI_RUNNER VERIFIED_WASI_COMPILER' >&2; exit 2; }
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
"$here/source" > "$work/app.insi"
"$1" < "$work/app.insi" > "$work/native"
"$1" < "$work/app.insi" > "$work/native-again"
cmp "$work/native" "$work/native-again"
"$2" "$3" < "$work/app.insi" > "$work/app.wasm"
"$2" "$3" < "$work/app.insi" > "$work/app-again.wasm"
cmp "$work/app.wasm" "$work/app-again.wasm"
chmod 700 "$work/native"
"$work/native" < "$here/sample.json" | cmp - "$here/expected.json"
"$2" "$work/app.wasm" < "$here/sample.json" | cmp - "$here/expected.json"
python3 -I "$here/test-oracle.py" "$work/native" "$2" "$work/app.wasm"
printf '%s\n' 'PASS: deterministic complete native/WASI compiler output and sample catalog response.'
