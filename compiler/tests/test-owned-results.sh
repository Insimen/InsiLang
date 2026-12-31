#!/usr/bin/env bash
# Focused checks for directly returned, unaliased owned integer vectors.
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
"${compile[@]}" < "$here/owned-results.insi" > "$work/check"
chmod 700 "$work/check"
if [[ -z $runner ]]; then "$work/check"; else "$runner" "$work/check"; fi </dev/null | cmp - <(printf A)
reject() {
    local code=$1 source=$2 rc=0
    printf '%b' "$source" | "${compile[@]}" > "$work/rejected" 2> "$work/error" || rc=$?
    test "$rc" -eq 2
    test ! -s "$work/rejected"
    grep -Eq "^Insi E$code at byte [0-9]+:" "$work/error"
}
reject 23 'fn f(v: [int]) -> [int] owned\n    v\nfn main(n)\n    n\n'
reject 23 'fn f(n) -> [int] owned\n    let a=[1]\n    let b=a\n    a\nfn main(n)\n    n\n'
reject 23 'fn f(n) -> [int] owned\n    let a=[1]\n    let b=a\n    b\nfn main(n)\n    n\n'
reject 23 'fn f(n) -> [int] owned\n    ([1])\nfn main(n)\n    n\n'
reject 23 'fn f(n) -> [int] owned\n    let a=[1]\n    (a)\nfn main(n)\n    n\n'
reject 23 'fn f(n) -> [int]\n    [1]\nfn g(n) -> [int] owned\n    f(n)\nfn main(n)\n    n\n'
reject 23 'fn f(n) -> [int] owned\n    [1]\nfn g(n) -> [int] owned\n    (f(n))\nfn main(n)\n    n\n'
reject 23 'fn f(n) -> [int] owned\n    if n\n        [1]\n    else\n        f(n)\nfn main(n)\n    n\n'
reject 23 'fn f(n) -> [int] owned\n    let a=f(n)\n    let b=move a\n    b\nfn main(n)\n    n\n'
reject 23 'fn f(n) -> [int] owned\n    g(n)\nfn g(n) -> [int] owned\n    [1]\nfn main(n)\n    n\n'
reject 16 'fn f(n) -> int owned\n    n\nfn main(n)\n    n\n'
reject 2 'fn f(v: [int]) -> [int] owned scoped v\n    v\nfn main(n)\n    n\n'
reject 23 'fn f(v: [int]) -> [int] scoped v\n    v\nfn g(n) -> [int] owned\n    let a=[1]\n    f(a)\nfn main(n)\n    n\n'
reject 16 'fn f(n) -> [int] owned\n    [1]\nfn g(v: [int]) -> [int] scoped v\n    f(1)\nfn main(n)\n    n\n'
reject 23 'fn f(n) -> [int] owned\n    [1]\nfn main(n)\n    let a=(f(n))\n    let b=move a\n    at(b,0)\n'
reject 23 'fn f(n) -> [int] owned\n    [1]\nfn main(n)\n    let a=f(n)\n    let b=move a\n    at(a,0)\n'
reject 23 'fn f(v: [int])\n    0\nfn g(n) -> [int] owned\n    let a=[1]\n    let used=f(a)\n    a\nfn main(n)\n    n\n'
reject 23 'enum E\n    yes\n    no\nfn f(v: [int],e: E) -> [int] owned\n    match e\n        case yes\n            [1]\n        case no\n            v\nfn main(n)\n    n\n'
reject 16 'fn f(n) -> [int] owned\n    for i in 0..2 with s=0\n        s+i\nfn main(n)\n    n\n'
# The owned proof is not the scoped capability. Extended server profiles
# must deny this call; portable scoped bodies may call ordinary functions.
scope_source='fn owned(n) -> [int] owned\n    [n]\nfn inspect(n) -> int scoped\n    let a=owned(n)\n    let b=move a\n    at(b,0)\nfn main(n)\n    let sent=send(0,inspect(65))\n    1\n'
if [[ ${INSI_OWNED_SERVER:-0} == 1 ]]; then
    reject 16 "$scope_source"
else
    printf '%b' "$scope_source" | "${compile[@]}" > "$work/scope"
    chmod 700 "$work/scope"
    if [[ -z $runner ]]; then "$work/scope"; else "$runner" "$work/scope"; fi </dev/null | cmp - <(printf A)
fi
printf '%s\n' 'PASS: explicit owned integer-vector results, all terminal alternatives, verified direct calls, alias and borrowed-origin refusal.'
