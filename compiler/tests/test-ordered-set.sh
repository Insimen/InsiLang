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


# Optional independent dense bitset, compiled separately from ordered set.
cat "$root/stdlib/native/io.insi" "$root/stdlib/collections/bitset.insi" "$root/compiler/tests/bitset-suite.insi" | "${compiler[@]}" > "$work/bitset-suite"
cat "$root/stdlib/collections/bitset.insi" "$root/compiler/tests/bitset-errors.insi" | "${compiler[@]}" > "$work/bitset-errors"
cat "$root/stdlib/native/io.insi" "$root/stdlib/native/binary.insi" "$root/stdlib/collections/bitset.insi" "$root/compiler/tests/bitset-fixture.insi" | "${compiler[@]}" > "$work/bitset-fixture"
chmod 700 "$work/bitset-suite" "$work/bitset-errors" "$work/bitset-fixture"
run "$work/bitset-suite" </dev/null | cmp - <(printf 'Bitset checks passed\n')
for case in {A..W}; do
    case $case in
        A|B|C|D) expected='Invalid bitset domain.';;
        E|F|G|H|I|J) expected='Invalid bitset region.';;
        K|L|O|P) expected='Invalid bitset size.';;
        M|N) expected='Invalid bitset word.';;
        Q|R|S|T) expected='Bitset key outside domain.';;
        U) expected='Invalid bitset mutation.';;
        V|W) expected='Invalid bitset bit.';;
    esac
    rc=0
    printf '%s' "$case" | run "$work/bitset-errors" > "$work/out" 2> "$work/err" || rc=$?
    [[ $rc == 2 && ! -s $work/out ]]
    printf '%s\n' "$expected" | cmp - "$work/err"
done
if base64 -d </dev/null >/dev/null 2>&1; then decoder=(base64 -d); else decoder=(base64 -D); fi
streams=0
operations=0
while IFS='|' read -r count input expected extra; do
    [[ -z $extra && $count =~ ^(0|[1-9][0-9]{0,3})$ && $count -le 4096 ]]
    printf '%s' "$input" | "${decoder[@]}" > "$work/bitset-input"
    printf '%s' "$expected" | "${decoder[@]}" > "$work/bitset-expected"
    [[ $(wc -c < "$work/bitset-input") -eq $((4+5*count)) && $(wc -c < "$work/bitset-expected") -eq $((4+count)) ]]
    run "$work/bitset-fixture" < "$work/bitset-input" > "$work/bitset-actual" 2> "$work/err"
    [[ ! -s $work/err ]]
    cmp "$work/bitset-expected" "$work/bitset-actual"
    streams=$((streams+1)); operations=$((operations+count))
done < "$root/compiler/tests/fixtures/bitset.cases"
[[ $streams == 7 && $operations == 9509 ]]
printf '%s\n' 'PASS: dense bitset 4096 direct-reference updates, exact 65536-slot capacity, signed boundaries/canaries, 7 independent streams with 9509 operations and 23 exact refusals.'
