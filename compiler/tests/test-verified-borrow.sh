#!/usr/bin/env bash
# A verified borrow permits only exact nonescaping first-vector observations.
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
"${compile[@]}" < "$here/verified-borrow.insi" > "$work/check"
run "$work/check" </dev/null | cmp - <(printf A)
reject() {
    local code=$1 source=$2 rc=0
    printf '%b' "$source" | "${compile[@]}" > "$work/rejected" 2> "$work/error" || rc=$?
    test "$rc" -eq 2
    test ! -s "$work/rejected"
    grep -Eq "^Insi E$code at byte [0-9]+:" "$work/error"
}
reject 23 'fn f(v: [int]) -> int borrow\n    let a=v\n    len(a)\nfn main(n)\n    n\n'
reject 23 'fn f(v: [int]) -> int borrow\n    let a=move v\n    len(a)\nfn main(n)\n    n\n'
reject 23 'fn f(v: [int]) -> int borrow\n    len((v))\nfn main(n)\n    n\n'
reject 23 'fn f(v: [int]) -> int borrow\n    at(v,len((v)))\nfn main(n)\n    n\n'
reject 23 'fn g(v: [int])\n    len(v)\nfn f(v: [int]) -> int borrow\n    g(v)\nfn main(n)\n    n\n'
reject 23 'fn f(v: [int]) -> int borrow\n    if len(v)\n        len(v)\n    else\n        f(v)\nfn main(n)\n    n\n'
reject 23 'fn f(v: [int]) -> int borrow\n    g(v)\nfn g(v: [int]) -> int borrow\n    len(v)\nfn main(n)\n    n\n'
reject 16 'fn f(v: [int]) -> [int] borrow\n    v\nfn main(n)\n    n\n'
reject 16 'fn f(v) -> int borrow\n    v\nfn main(n)\n    n\n'
# Scoped read-only composition replaces only the previous syntax refusal.
"${compile[@]}" < "$here/borrow-scoped.insi" > "$work/scoped-borrow"
run "$work/scoped-borrow" </dev/null | cmp - <(printf A)
reject 2 'fn f(v: [int]) -> int borrow scoped v\n    len(v)\nfn main(n)\n    n\n'
reject 2 'fn f(v: [int]) -> int borrow scoped scoped\n    len(v)\nfn main(n)\n    n\n'
reject 16 'fn f(v: [int]) -> int scoped borrow\n    len(v)\nfn main(n)\n    n\n'
reject 16 'fn f(v: [byte]) -> int borrow scoped\n    len(v)\nfn main(n)\n    n\n'
reject 16 'fn f(v: [int]) -> [int] borrow scoped\n    v\nfn main(n)\n    n\n'
reject 23 'fn f(v: [int]) -> int borrow scoped\n    let a=v\n    len(a)\nfn main(n)\n    n\n'
reject 23 'fn f(v: [int]) -> int borrow scoped\n    let a=move v\n    len(a)\nfn main(n)\n    n\n'
reject 23 'fn f(v: [int]) -> int borrow scoped\n    len((v))\nfn main(n)\n    n\n'
reject 23 'fn f(v: [int]) -> int borrow scoped\n    if len(v)\n        len(v)\n    else\n        f(v)\nfn main(n)\n    n\n'
reject 23 'fn f(v: [int]) -> int borrow scoped\n    g(v)\nfn g(v: [int]) -> int borrow scoped\n    len(v)\nfn main(n)\n    n\n'
reject 23 'fn f(v: [int],w: [int]) -> int borrow scoped\n    len(v)\nfn main(n)\n    let a=[1]\n    let x=f(a,a)\n    let b=move a\n    at(b,0)\n'
reject 23 'enum E\n    yes\n    no\nfn f(v: [int],e: E) -> int borrow scoped\n    match e\n        case yes\n            len(v)\n        case no\n            let a=v\n            len(a)\nfn main(n)\n    n\n'
# Named parameter selection preserves the exact ownership contract at all
# eight argument positions, including the contextual name scoped.
"${compile[@]}" < "$here/named-borrow.insi" > "$work/named-borrow"
run "$work/named-borrow" </dev/null | cmp - <(printf A)
reject 16 'fn f(n,v: [int]) -> int borrow from missing\n    n\nfn main(n)\n    n\n'
reject 16 'fn f(n,v: [int]) -> int borrow from n\n    n\nfn main(n)\n    n\n'
reject 16 'fn f(n,v: [byte]) -> int borrow from v\n    len(v)\nfn main(n)\n    n\n'
reject 16 'fn f(n,v: [int]) -> [int] borrow from v\n    v\nfn main(n)\n    n\n'
reject 4 'fn f(n,v: [int]) -> int borrow from\n    len(v)\nfn main(n)\n    n\n'
reject 2 'fn f(n,v: [int]) -> int borrow from v from v\n    len(v)\nfn main(n)\n    n\n'
reject 23 'fn f(n,v: [int]) -> int borrow from v\n    let a=v\n    len(a)\nfn main(n)\n    n\n'
reject 23 'fn f(n,v: [int]) -> int borrow from v\n    let a=move v\n    at(a,0)\nfn main(n)\n    n\n'
reject 23 'fn f(n,v: [int]) -> int borrow from v\n    len((v))\nfn main(n)\n    n\n'
reject 23 'fn f(n,v: [int]) -> int borrow from v\n    f(n,v)\nfn main(n)\n    n\n'
reject 23 'fn f(n,v: [int]) -> int borrow from v\n    g(n,v)\nfn g(n,v: [int]) -> int borrow from v\n    len(v)\nfn main(n)\n    n\n'
reject 23 'fn f(n,v: [int]) -> int borrow from v\n    len(v)\nfn main(n)\n    let a=[1]\n    let x=f(n,(a))\n    let b=move a\n    at(b,0)\n'
reject 23 'fn f(w: [int],v: [int]) -> int borrow from v\n    len(v)\nfn main(n)\n    let a=[1]\n    let x=f(a,a)\n    let b=move a\n    at(b,0)\n'
reject 23 'fn f(v: [int],w: [int]) -> int borrow from v\n    len(v)\nfn main(n)\n    let a=[1]\n    let x=f(a,a)\n    let b=move a\n    at(b,0)\n'
reject 23 'fn g(v: [int])\n    len(v)\nfn f(n,v: [int]) -> int borrow from v\n    g(v)\nfn main(n)\n    n\n'
reject 23 'enum E\n    yes\n    no\nfn f(e:E,v:[int]) -> int borrow from v scoped\n    match e\n        case yes\n            len(v)\n        case no\n            let a=v\n            len(a)\nfn main(n)\n    n\n'
# The former contextual origin name remains legal on a reference result.
printf '%b' 'fn f(borrow: [int]) -> [int] scoped borrow\n    borrow\nfn main(n)\n    let a=[65]\n    let b=f(a)\n    let sent=send(0,at(b,0))\n    1\n' | "${compile[@]}" > "$work/origin-name"
run "$work/origin-name" </dev/null | cmp - <(printf A)
reject 23 'fn f(v: [int]) -> int borrow\n    len(v)\nfn main(n)\n    let a=[1]\n    let x=f((a))\n    let b=move a\n    at(b,0)\n'
reject 23 'fn f(v: [int],other: [int]) -> int borrow\n    len(other)\nfn main(n)\n    let a=[1]\n    let x=f(a,a)\n    let b=move a\n    at(b,0)\n'
reject 23 'fn f(v: [int],n) -> int borrow\n    len(v)\nfn g(v: [int])\n    len(v)\nfn main(n)\n    let a=[1]\n    let x=f(a,g(a))\n    let b=move a\n    at(b,0)\n'
reject 23 'fn f(v: [int]) -> int borrow\n    len(v)\nfn main(n)\n    let a=[1]\n    let b=move a\n    f(a)\n'
reject 23 'fn f(v: [int]) -> int borrow\n    len(v)\nfn g(v: [int]) -> [int] owned\n    f(v)\nfn main(n)\n    n\n'
reject 23 'enum E\n    yes\n    no\nfn f(v: [int],e: E) -> int borrow\n    match e\n        case yes\n            len(v)\n        case no\n            let a=v\n            len(a)\nfn main(n)\n    n\n'
reject 16 'struct Box\n    item: [int]\nfn f(v: [int]) -> int borrow\n    let a=Box(v)\n    len(a.item)\nfn main(n)\n    n\n'
reject 23 'fn f(v: [int]) -> int borrow\n    put(0,v)\nfn main(n)\n    n\n'
# A read-only contract is not a scoped capability. The portable targets
# permit general calls in scoped bodies; the server explicitly does not.
scope_source='fn f(v: [int]) -> int borrow\n    len(v)\nfn g(n) -> int scoped\n    let a=[65]\n    let count=f(a)\n    let b=move a\n    at(b,0)\nfn main(n)\n    let sent=send(0,g(n))\n    1\n'
if [[ ${INSI_BORROW_SERVER:-0} == 1 ]]; then
    reject 16 "$scope_source"
    reject 16 'fn f(n,v: [int]) -> int borrow from v\n    len(v)\nfn g(n) -> int scoped\n    let a=[1]\n    f(n,a)\nfn main(n)\n    n\n'
    reject 16 'fn g(n) -> int\n    n\nfn f(v: [int]) -> int borrow scoped\n    g(len(v))\nfn main(n)\n    n\n'
else
    printf '%b' "$scope_source" | "${compile[@]}" > "$work/scope"
    run "$work/scope" </dev/null | cmp - <(printf A)
fi
printf '%s\n' 'PASS: verified selected-vector read-only borrows, nested checked calls, moves after observation, and escape rejection.'
