#!/usr/bin/env bash
# Acyclic immutable nominal fields and payloads; same contract on native and WASI.
set -euo pipefail
export LC_ALL=C
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
case $# in
    1) compile=("$1"); runner='';;
    2) compile=("$1" "$2"); runner=$1;;
    *) exit 2;;
esac
run() {
    chmod 700 "$1"
    if [[ -z $runner ]]; then "$1"; else "$runner" "$1"; fi
}
"${compile[@]}" < "$here/nested-nominal.insi" > "$work/check"
run "$work/check" </dev/null | cmp - <(printf A)
# A chain uses the complete 60-kind table, in declaration order.
{
    printf 'struct S0\n    value: int\n'
    expr='S0(65)'; projection='.value'
    for ((i=1;i<28;i++)); do
        printf 'struct S%d\n    value: S%d\n' "$i" "$((i-1))"
        expr="S$i($expr)"; projection=".value$projection"
    done
    printf 'enum E0\n    value(S27)\n    none\n'
    for ((i=1;i<32;i++)); do printf 'enum E%d\n    value(E%d)\n    none\n' "$i" "$((i-1))"; done
    # Each expression is kept within the compiler's independent expression depth bound.
    printf 'fn main(n)\n    let base = %s\n' "$expr"
    printf '    let a = E0.value(base)\n'
    printf '    let b = '
    for ((i=15;i>=1;i--)); do printf 'E%d.value(' "$i"; done
    printf 'a'; for ((i=1;i<=15;i++)); do printf ')'; done; printf '\n'
    printf '    let c = '
    for ((i=31;i>=16;i--)); do printf 'E%d.value(' "$i"; done
    printf 'b'; for ((i=16;i<=31;i++)); do printf ')'; done; printf '\n'
    printf '    let sent = send(0,c'
    for ((i=0;i<32;i++)); do printf '.value'; done
    printf '%s)\n    1\n' "$projection"
} > "$work/deep.insi"
"${compile[@]}" < "$work/deep.insi" > "$work/deep"
run "$work/deep" </dev/null | cmp - <(printf A)
reject() {
    local code=$1 source=$2 rc=0
    printf '%b' "$source" | "${compile[@]}" > "$work/rejected" 2> "$work/error" || rc=$?
    test "$rc" -eq 2
    test ! -s "$work/rejected"
    grep -Eq "^Insi E$code at byte [0-9]+:" "$work/error"
}
s='struct Point\n    x: int\nenum R\n    ok(Point)\n    none\nstruct Box\n    val: R\n'
reject 16 'struct Cycle\n    child: Cycle\nfn main(n)\n    n\n'
reject 16 'enum Cycle\n    child(Cycle)\nfn main(n)\n    n\n'
reject 16 'struct A\n    child: B\nenum B\n    next(A)\nfn main(n)\n    n\n'
reject 16 'enum A\n    child(B)\nstruct B\n    next: A\nfn main(n)\n    n\n'
reject 16 'struct A\n    child: [byte]\nfn main(n)\n    n\n'
reject 16 'enum A\n    child([int])\nfn main(n)\n    n\n'
reject 16 "${s}fn main(n)\n    int(Box(R.ok(Point(42))).val.ok)\n"
reject 8 "${s}fn main(n)\n    let b = Box(1)\n    n\n"
reject 16 "${s}fn main(n)\n    int(R.ok(1))\n"
reject 16 "${s}fn main(n)\n    at(Box(R.ok(Point(1))).val.ok,0)\n"
reject 8 "${s}fn main(n)\n    put(0,Box(R.ok(Point(1))).val.ok)\n"
reject 16 "${s}fn main(n)\n    Box(R.ok(Point(1))).val.ok + 1\n"
reject 16 "${s}fn main(n)\n    int(Box(R.ok(Point(1))).val.ok == Point(1))\n"
reject 16 "${s}struct Other\n    x: int\nfn main(n)\n    let a = R.ok(Other(1))\n    n\n"  # payload requires its exact type
# Wrong inner tag must trap before queued output is emitted.
printf '%b' "${s}fn main(n)\n    let sent = send(0,65)\n    Box(R.none).val.ok.x\n" > "$work/trap.insi"
"${compile[@]}" < "$work/trap.insi" > "$work/trap"
rc=0
run "$work/trap" </dev/null > "$work/output" 2> "$work/error" || rc=$?
test "$rc" -eq 2
test ! -s "$work/output"
printf '%s\n' 'PASS: immutable nested nominal fields and payloads, all 60 types, scoped matches, acyclic declarations and checked projection.'
