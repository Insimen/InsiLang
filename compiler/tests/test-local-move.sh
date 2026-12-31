#!/usr/bin/env bash
# Ownership is restricted to unaliased fresh local integer vectors.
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
reject 23 'fn main(n)\n    let a=[1]\n    let b=at((a),0)\n    let c=move a\n    at(c,0)\n'
reject 23 'fn f(v: [int])\n    0\nfn main(n)\n    let a=[1]\n    let b=at(a,f(a))\n    let c=move a\n    at(c,0)\n'
reject 23 'fn main(n)\n    let a=[1]\n    let b=len((a))\n    let c=move a\n    at(c,0)\n'
reject 23 'fn main(n)\n    let a=[1]\n    let observed=len(a)\n    let b=a\n    let c=move a\n    at(c,0)\n'
reject 23 'fn main(n)\n    let a=[1]\n    let b=move a\n    len(a)\n'
reject 23 'fn maker(n) -> [int]\n    [n]\nfn main(n)\n    let a=maker(n)\n    let b=move a\n    at(b,0)\n'
reject 23 'fn f(v: [int])\n    let a=move v\n    at(a,0)\nfn main(n)\n    n\n'
reject 23 'fn main(n)\n    let a=([1])\n    let b=move a\n    at(b,0)\n'
reject 23 'fn main(n)\n    let a=n\n    let b=move a\n    n\n'
reject 23 'fn main(n)\n    let b=move missing\n    n\n'
# Each terminal alternative may independently consume a fresh vector.
for case in branches nested matches scoped-branches observe; do
    "${compile[@]}" < "$here/local-move-$case.insi" > "$work/$case"
    run "$work/$case" </dev/null | cmp - <(printf A)
done
# Exercise the compiler's stack snapshot at nested branch depth and at the
# maximum visible-local index (eight parameters plus fifteen locals).
{
    printf 'fn deep(n)\n    let a=[65]\n'
    width=4
    for ((i=0; i<20; i++)); do
        printf '%*sif n==%s\n' "$width" '' "$i"
        printf '%*slet b=move a\n%*sat(b,0)\n' "$((width+4))" '' "$((width+4))" ''
        printf '%*selse\n' "$width" ''
        width=$((width+4))
    done
    printf '%*slet b=move a\n%*sat(b,0)\n' "$width" '' "$width" ''
    printf 'fn wide(a,b,c,d,e,f,g,h)\n'
    for ((i=0; i<13; i++)); do printf '    let l%s=0\n' "$i"; done
    printf '    let vector=[65]\n    if a\n        let moved=move vector\n        at(moved,0)\n    else\n        let moved=move vector\n        at(moved,0)\n'
    printf 'fn main(n)\n    if deep(0)==65 && deep(19)==65 && deep(25)==65 && wide(0,0,0,0,0,0,0,0)==65 && wide(1,0,0,0,0,0,0,0)==65\n        let a=send(0,65)\n        1\n    else\n        fail "branch capacity"\n'
} > "$work/deep.insi"
"${compile[@]}" < "$work/deep.insi" > "$work/deep"
run "$work/deep" </dev/null | cmp - <(printf A)
# Exercise the full enum case count and ensure each terminal case can
# independently own the same vector; a failed case must not affect siblings.
{
    printf 'enum Wide\n'
    for ((i=0; i<30; i++)); do printf '    v%s\n' "$i"; done
    printf 'fn pick(n: Wide)\n    let a=[65]\n    match n\n'
    for ((i=0; i<30; i++)); do
        printf '        case v%s\n            let b=move a\n            at(b,0)\n' "$i"
    done
    printf 'fn main(n)\n    if pick(Wide.v0)==65 && pick(Wide.v29)==65\n        let sent=send(0,65)\n        1\n    else\n        fail "match capacity"\n'
} > "$work/match-wide.insi"
"${compile[@]}" < "$work/match-wide.insi" > "$work/match-wide"
run "$work/match-wide" </dev/null | cmp - <(printf A)
# The condition and scrutinee are evaluated before ownership is snapshotted.
reject 23 'fn f(v: [int])\n    1\nfn main(n)\n    let a=[1]\n    if f(a)\n        let b=move a\n        at(b,0)\n    else\n        0\n'
reject 23 'fn main(n)\n    let a=[1]\n    if n\n        let b=move a\n        at(a,0)\n    else\n        0\n'
reject 23 'fn main(n)\n    let a=[1]\n    if n\n        let b=a\n        let c=move a\n        at(c,0)\n    else\n        0\n'
reject 23 'fn main(n)\n    let a=[1]\n    let b=move a\n    if n\n        at(b,0)\n    else\n        let c=move a\n        at(c,0)\n'
reject 23 'enum E\n    ok\n    bad\nfn main(n)\n    let a=[1]\n    match E.ok\n        case ok\n            let b=move a\n            at(a,0)\n        case bad\n            0\n'
reject 23 'enum E\n    ok\n    bad\nfn f(v: [int]) -> E\n    E.ok\nfn main(n)\n    let a=[1]\n    match f(a)\n        case ok\n            let b=move a\n            at(b,0)\n        case bad\n            0\n'
reject 23 'fn main(n)\n    let a=[1]\n    let b=move a\n    if n\n        at(a,0)\n    else\n        at(b,0)\n'
reject 23 'fn f(v: [int],n)\n    n\nfn main(n)\n    let a=[1]\n    let b=move a\n    f(a,n)\n'
reject 23 'fn main(n)\n    let a=[1]\n    let b=move a\n    for i in 0..2 with s=0\n        s+at(a,0)\n'
reject 23 'enum E\n    ok\nfn main(n)\n    let a=[1]\n    let b=move a\n    match E.ok\n        case ok\n            at(a,0)\n'
reject 16 'fn f(v: [int]) -> [int] scoped v\n    let a=[1]\n    let b=move a\n    b\nfn main(n)\n    n\n'
reject 16 'fn f(v: [int],n) -> [int] scoped v\n    let a=[1]\n    if n\n        let b=move a\n        b\n    else\n        v\nfn main(n)\n    n\n'
reject 2 'fn main(n)\n    let a=[1]\n    let b=move a+1\n    n\n'
printf '%s\n' 'PASS: affine local and terminal-branch vector moves, consumed bindings, alias rejection, bounded scope reclamation, caller provenance and contextual identifiers.'
