#!/usr/bin/env bash
# Ownership is restricted to never-read fresh local integer vectors.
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
"${compile[@]}" < "$here/local-move.insi" > "$work/check"
run "$work/check" </dev/null | cmp - <(printf A)
reject() {
    local code=$1 source=$2 rc=0
    printf '%b' "$source" | "${compile[@]}" > "$work/rejected" 2> "$work/error" || rc=$?
    test "$rc" -eq 2
    test ! -s "$work/rejected"
    grep -Eq "^Insi E$code at byte [0-9]+:" "$work/error"
}
reject 23 'fn main(n)\n    let a=[1]\n    let b=move a\n    at(a,0)\n'
reject 23 'fn main(n)\n    let a=[1]\n    let b=move a\n    let c=move a\n    at(c,0)\n'
reject 23 'fn main(n)\n    let a=[1]\n    let b=a\n    let c=move a\n    at(c,0)\n'
reject 23 'fn main(n)\n    let a=[1]\n    let b=a\n    let c=move b\n    at(c,0)\n'
reject 23 'fn main(n)\n    let a=[1]\n    let b=at(a,0)\n    let c=move a\n    at(c,0)\n'
reject 23 'fn maker(n) -> [int]\n    [n]\nfn main(n)\n    let a=maker(n)\n    let b=move a\n    at(b,0)\n'
reject 23 'fn f(v: [int])\n    let a=move v\n    at(a,0)\nfn main(n)\n    n\n'
reject 23 'fn main(n)\n    let a=([1])\n    let b=move a\n    at(b,0)\n'
reject 23 'fn main(n)\n    let a=n\n    let b=move a\n    n\n'
reject 23 'fn main(n)\n    let b=move missing\n    n\n'
reject 23 'fn main(n)\n    let a=[1]\n    if n\n        let b=move a\n        at(b,0)\n    else\n        0\n'
reject 23 'fn main(n)\n    let a=[1]\n    let b=move a\n    if n\n        at(a,0)\n    else\n        at(b,0)\n'
reject 23 'fn f(v: [int],n)\n    n\nfn main(n)\n    let a=[1]\n    let b=move a\n    f(a,n)\n'
reject 23 'fn main(n)\n    let a=[1]\n    let b=move a\n    for i in 0..2 with s=0\n        s+at(a,0)\n'
reject 23 'enum E\n    ok\nfn main(n)\n    let a=[1]\n    let b=move a\n    match E.ok\n        case ok\n            at(a,0)\n'
reject 16 'fn f(v: [int]) -> [int] scoped v\n    let a=[1]\n    let b=move a\n    b\nfn main(n)\n    n\n'
reject 2 'fn main(n)\n    let a=[1]\n    let b=move a+1\n    n\n'
printf '%s\n' 'PASS: affine local vector moves, consumed bindings, alias rejection, bounded scope reclamation, caller provenance and contextual identifiers.'
