#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C NODE_NO_WARNINGS=1
umask 077
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
[[ $# == 1 || $# == 3 ]] || { printf '%s\n' 'usage: test.sh VERIFIED_NATIVE_COMPILER [WASI_RUNNER VERIFIED_WASI_COMPILER]' >&2; exit 2; }
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
"$here/source" > "$work/app.insi"
"$1" < "$work/app.insi" > "$work/native"
"$1" < "$work/app.insi" > "$work/native-again"
cmp "$work/native" "$work/native-again"
chmod 700 "$work/native"
"$work/native" < "$here/sample.json" | cmp - "$here/expected.json"
if [[ $# == 3 ]]; then
    "$2" "$3" < "$work/app.insi" > "$work/app.wasm"
    "$2" "$3" < "$work/app.insi" > "$work/app-again.wasm"
    cmp "$work/app.wasm" "$work/app-again.wasm"
    "$2" "$work/app.wasm" < "$here/sample.json" | cmp - "$here/expected.json"
    python3 -I "$here/test-oracle.py" "$work/native" "$2" "$work/app.wasm"
    printf '%s\n' 'PASS: deterministic native/WASI compilation and exact sample.'
else
    python3 -I "$here/test-oracle.py" "$work/native"
    printf '%s\n' 'PASS: deterministic native compilation and exact sample.'
fi
