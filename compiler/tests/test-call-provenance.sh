#!/usr/bin/env bash
# Scoped calls transfer only the proven callee origin.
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
"${compile[@]}" < "$here/call-provenance.insi" > "$work/check"
run "$work/check" </dev/null | cmp - <(printf A)
reject() {
    local code=$1 source=$2 rc=0
    printf '%b' "$source" | "${compile[@]}" > "$work/rejected" 2> "$work/error" || rc=$?
    test "$rc" -eq 2
    test ! -s "$work/rejected"
    grep -Eq "^Insi E$code at byte [0-9]+:" "$work/error"
}
reject 16 'struct P\n    x: int\nfn pick(a: P, b: P) -> P scoped b\n    b\nfn f(p: P,q: P) -> P scoped p\n    pick(p,q)\nfn main(n)\n    n\n'
reject 16 'struct P\n    x: int\nfn first(a: P, b: P) -> P scoped a\n    a\nfn f(p: P,q: P) -> P scoped p\n    first(q,p)\nfn main(n)\n    n\n'
reject 16 'struct P\n    x: int\nfn pick(a: P, b: P) -> P scoped b\n    b\nfn f(p: P) -> P scoped p\n    pick(p,P(1))\nfn main(n)\n    n\n'
reject 16 'struct P\n    x: int\nfn first(a: P, b: P) -> P scoped a\n    a\nfn pick(a: P, b: P) -> P scoped b\n    b\nfn f(p: P,q: P) -> P scoped p\n    first(pick(p,q),p)\nfn main(n)\n    n\n'
reject 16 'struct P\n    x: int\nfn first(a: P, b: P) -> P scoped a\n    a\nfn pick(a: P, b: P) -> P scoped b\n    b\nfn f(p: P,q: P) -> P scoped p\n    pick(first(p,q),first(q,p))\nfn main(n)\n    n\n'
reject 16 'struct P\n    x: int\nfn pick(a: P, b: P) -> P scoped b\n    b\nfn f(p: P) -> P scoped p\n    pick(p,(p))\nfn main(n)\n    n\n'
reject 16 'struct P\n    x: int\nfn pick(a: P, b: P) -> P scoped b\n    b\nfn f(p: P) -> P scoped p\n    let a=pick(p,P(1))\n    a\nfn main(n)\n    n\n'
reject 16 'struct P\n    x: int\nfn other(p: P) -> P\n    p\nfn f(p: P) -> P scoped p\n    other(p)\nfn main(n)\n    n\n'
reject 16 'struct P\n    x: int\nfn f(p: P,n) -> P scoped p\n    if n\n        f(P(n),n-1)\n    else\n        p\nfn main(n)\n    n\n'
reject 16 'struct P\n    x: int\nstruct B\n    p: P\nfn wrap(p: P) -> B\n    B(p)\nfn f(p: P) -> P scoped p\n    wrap(p).p\nfn main(n)\n    n\n'
reject 16 'struct P\n    x: int\nenum R\n    a(P)\n    b(P)\nfn box(p: P) -> R\n    R.a(p)\nfn f(p: P) -> P scoped p\n    match box(p)\n        case a(x)\n            x\n        case b(y)\n            y\nfn main(n)\n    n\n'
reject 16 'struct P\n    x: int\nfn pick(a: P, b: P) -> P scoped b\n    b\nfn f(p: P,q: P) -> P scoped p\n    if 1\n        let a=pick(q,p)\n        a\n    else\n        let b=pick(p,q)\n        b\nfn main(n)\n    n\n'
reject 8 'struct P\n    x: int\nfn pick(a: P, b: P) -> P scoped b\n    b\nfn f(p: P) -> P scoped p\n    pick(1,p)\nfn main(n)\n    n\n'
reject 16 'struct P\n    x: int\nfn f(p: P) -> P scoped p\n    later(p)\nfn later(p: P) -> P scoped p\n    p\nfn main(n)\n    n\n'
reject 16 'struct P\n    x: int\nenum E\n    member(P)\nfn f(p: P) -> E scoped p\n    E.member(p)\nfn main(n)\n    n\n'
reject 16 'struct P\n    x: int\nstruct Q\n    y: int\nfn pick(a: P) -> P scoped a\n    a\nfn f(p: P) -> Q scoped p\n    pick(p)\nfn main(n)\n    n\n'
reject 16 'struct P\n    x: int\nfn pick(a: P) -> P scoped a\n    a\nfn f(p: P) -> [int] scoped p\n    [pick(p).x]\nfn main(n)\n    n\n'
printf '%s\n' 'PASS: selected callee origin, nested and recursive scoped calls, eighth parameter, checked projection/match, and rejected escapes.'
