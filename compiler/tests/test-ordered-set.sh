#!/usr/bin/env bash
# Independent pure ordered set conformance for native and explicit WASI host.
set -euo pipefail
export LC_ALL=C
umask 077
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
case $# in
    1) compiler=("$1"); runner=;;
    2) compiler=("$1" "$2"); runner=$1;;
    *) printf '%s\n' 'usage: test-ordered-set.sh VERIFIED_NATIVE_COMPILER' '       test-ordered-set.sh WASI_RUNNER VERIFIED_WASI_COMPILER' >&2; exit 2;;
esac
run() {
    if [[ -n $runner ]]; then "$runner" "$1"; else "$1"; fi
}
cat "$root/stdlib/native/io.insi" "$root/stdlib/collections/ordered_set.insi" "$root/compiler/tests/ordered-set-suite.insi" | "${compiler[@]}" > "$work/suite"
cat "$root/stdlib/collections/ordered_set.insi" "$root/compiler/tests/ordered-set-errors.insi" | "${compiler[@]}" > "$work/errors"
chmod 700 "$work/suite" "$work/errors"
run "$work/suite" < /dev/null | cmp - <(printf 'Ordered set checks passed\n')
for case in A B C D E F G H I; do
    rc=0; printf '%s' "$case" | run "$work/errors" > "$work/out" 2> "$work/err" || rc=$?
    [[ $rc == 2 && ! -s $work/out && -s $work/err ]]
done
printf '%s\n' 'PASS: ordered integer set signed extrema, 4096 mixed reference updates, full 65534-key capacity, maximal shifts, adjacent storage, rank/index ordering and nine invalid contract refusals.'
