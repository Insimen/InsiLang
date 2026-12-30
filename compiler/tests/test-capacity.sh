#!/usr/bin/env bash
# Exercise the complete bounded symbol table, including a single hash bucket.
set -euo pipefail
export LC_ALL=C
umask 077
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
case $# in
    1) compile=("$1"); runner='';;
    2) compile=("$1" "$2"); runner=$1;;
    *) printf '%s\n' 'usage: test-capacity.sh COMPILER | test-capacity.sh WASI_RUNNER COMPILER' >&2; exit 2;;
esac
run() {
    chmod 700 "$1"
    if [[ -z $runner ]]; then "$1"; else "$runner" "$1"; fi
}
name_for() {
    local i=$1 b
    printf f
    # az and bY contribute the same value to the compiler's 33x hash.
    for ((b=0;b<9;b++)); do
        if (( (i >> b) & 1 )); then printf az; else printf bY; fi
    done
}
for ((i=0;i<511;i++)); do names[i]=$(name_for "$i"); done
{
    printf 'fn main(n)\n    if %s(0) == 511\n        let a = send(0,65)\n        1\n    else\n        fail "collision chain"\n' "${names[510]}"
    printf 'fn %s(n)\n    n + 1\n' "${names[0]}"
    for ((i=1;i<511;i++)); do
        printf 'fn %s(n)\n    %s(n) + 1\n' "${names[i]}" "${names[i-1]}"
    done
} > "$work/source.insi"
"${compile[@]}" < "$work/source.insi" > "$work/collision"
run "$work/collision" < /dev/null | cmp - <(printf A)
reject() {
    local code=$1 source=$2 rc=0
    "${compile[@]}" < "$source" > "$work/rejected" 2> "$work/error" || rc=$?
    test "$rc" -eq 2
    test ! -s "$work/rejected"
    grep -Eq "^Insi E$code at byte [0-9]+:" "$work/error"
}
cp "$work/source.insi" "$work/over.insi"
printf 'fn extra(n)\n    n\n' >> "$work/over.insi"
reject 7 "$work/over.insi"
# Exercise the final symbol records with distinct nominal type metadata.
{
    for ((i=0;i<32;i++)); do printf 'enum E%d\n    x\n    y\n' "$i"; done
    for ((i=0;i<28;i++)); do printf 'struct S%d\n    value: E31\n' "$i"; done
    for ((i=0;i<450;i++)); do printf 'fn g%d(n)\n    n\n' "$i"; done
    printf 'fn typed(v: S27) -> S27\n    v\n'
    printf 'fn main(n)\n    if typed(S27(E31.y)).value == E31.y\n        let a = send(0,65)\n        1\n    else\n        fail "enum metadata"\n'
} > "$work/typed.insi"
"${compile[@]}" < "$work/typed.insi" > "$work/typed"
run "$work/typed" < /dev/null | cmp - <(printf A)
sed 's/typed(S27(E31.y))/typed(S26(E31.y))/' "$work/typed.insi" > "$work/mixed.insi"
reject 8 "$work/mixed.insi"
printf '%s\n' 'PASS: 512 declarations, colliding forward and backward calls, typed final slots, overflow and mismatch rejection.'
