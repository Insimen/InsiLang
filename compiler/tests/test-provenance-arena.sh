#!/usr/bin/env bash
# Immutable provenance; aliases and projections may preserve the caller-owned origin.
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
"${compile[@]}" < "$here/provenance-arena.insi" > "$work/check"
run "$work/check" </dev/null | cmp - <(printf A)
reject() {
    local code=$1 source=$2 rc=0
    printf '%b' "$source" | "${compile[@]}" > "$work/rejected" 2> "$work/error" || rc=$?
    test "$rc" -eq 2
    test ! -s "$work/rejected"
    grep -Eq "^Insi E$code at byte [0-9]+:" "$work/error"
}
reject 16 'fn a(v: [int], w: [int]) -> [int] scoped v\n    if 1\n        let x = v\n        x\n    else\n        let y = w\n        y\nfn main(n)\n    n\n'
reject 16 'fn a(v: [int]) -> [int] scoped v\n    let x = [1]\n    let y = x\n    y\nfn main(n)\n    n\n'
reject 16 'struct P\n    x: int\nstruct B\n    p: P\nfn a(b: B, p: P) -> P scoped b\n    let x = B(p)\n    x.p\nfn main(n)\n    n\n'
reject 16 'struct P\n    x: int\nstruct B\n    p: P\nfn a(b: B) -> B scoped b\n    b.p\nfn main(n)\n    n\n'
reject 16 'struct P\n    x: int\nenum R\n    ok(P)\nfn a(R: R) -> R scoped R\n    R.ok(P(1))\nfn main(n)\n    n\n'
reject 16 'struct P\n    x: int\nenum R\n    a(P)\n    b(P)\nfn f(r: R) -> P scoped r\n    match R.a(P(1))\n        case a(x)\n            x\n        case b(y)\n            y\nfn main(n)\n    n\n'
reject 16 'struct P\n    x: int\nenum R\n    a(P)\n    b(P)\nfn f(r: R, s: R) -> P scoped r\n    match s\n        case a(x)\n            x\n        case b(y)\n            y\nfn main(n)\n    n\n'
reject 16 'fn helper(v: [int]) -> [int]\n    v\nfn a(v: [int]) -> [int] scoped v\n    let x = helper(v)\n    x\nfn main(n)\n    n\n'
reject 16 'struct P\n    x: int\nfn a(p: P) -> P scoped p\n    let x = p.x\n    x\nfn main(n)\n    n\n'
reject 16 'fn a(v: [int]) -> [int] scoped v\n    let x = v\n    (x)\nfn main(n)\n    n\n'
reject 16 'fn a(v: [int]) -> [int] scoped v\n    let x = v\n    for i in 0..2\n        1\nfn main(n)\n    n\n'
printf '%s\n' 'PASS: caller-owned alias chains, immutable projections, match payloads, branch slot reuse, and rejected provenance escapes.'
