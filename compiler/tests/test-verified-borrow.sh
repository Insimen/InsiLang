#!/usr/bin/env bash
# A verified borrow permits only exact nonescaping selected-vector observations.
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

# Independent multi-selection fixture corpus: replay exact source and
# expected result; this adapter only transports and compares bytes.
if printf '' | base64 -d >/dev/null 2>&1; then decode=-d; else decode=-D; fi
rows=0
accepted=0
refused=0
while IFS='|' read -r ordinal label code source expected; do
    rows=$((rows+1))
    [[ $ordinal == "$rows" && -n $label && -n $source ]]
    printf '%s' "$source" | base64 "$decode" > "$work/fixture.insi"
    test -s "$work/fixture.insi"
    rc=0
    "${compile[@]}" < "$work/fixture.insi" > "$work/fixture" 2> "$work/fixture-error" || rc=$?
    case "$code" in
        0)
            [[ $rc == 0 && -s "$work/fixture" && ! -s "$work/fixture-error" && $expected != - ]] ||
                { printf 'Borrow fixture %s failed compile: %s\n' "$ordinal" "$label" >&2; cat "$work/fixture-error" >&2; exit 1; }
            printf '%s' "$expected" | base64 "$decode" > "$work/fixture-expected"
            rc=0
            run "$work/fixture" </dev/null > "$work/fixture-actual" 2> "$work/fixture-runtime-error" || rc=$?
            [[ $rc == 0 && ! -s "$work/fixture-runtime-error" ]] &&
                cmp -s "$work/fixture-actual" "$work/fixture-expected" ||
                { printf 'Borrow fixture %s failed runtime: %s\n' "$ordinal" "$label" >&2; exit 1; }
            accepted=$((accepted+1))
            ;;
        16|23)
            [[ $rc == 2 && ! -s "$work/fixture" && $expected == - ]] &&
                grep -Eq "^Insi E$code at byte [0-9]+:" "$work/fixture-error" ||
                { printf 'Borrow fixture %s failed refusal: %s\n' "$ordinal" "$label" >&2; cat "$work/fixture-error" >&2; exit 1; }
            refused=$((refused+1))
            ;;
        *) printf 'Unknown fixture contract: %s\n' "$ordinal" >&2; exit 1;;
    esac
done < "$here/multi-borrow-fixtures.cases"
[[ $rows == 528 && $accepted == 259 && $refused == 269 ]]
printf '%s\n' 'PASS: 255 nonempty selected masks, ordinary alias refusals, scoped/nested/branch parity; 259 admitted and 269 refused.'

# Boolean typed predicates use the same checked read-only borrow contract.
"${compile[@]}" < "$here/borrow-bool.insi" > "$work/borrow-bool"
run "$work/borrow-bool" </dev/null | cmp - <(printf A)
rows=0
accepted=0
refused=0
while IFS='|' read -r ordinal label code source expected; do
    rows=$((rows+1))
    [[ $ordinal == "$rows" && -n $label && -n $source ]]
    printf '%s' "$source" | base64 "$decode" > "$work/fixture.insi"
    rc=0
    "${compile[@]}" < "$work/fixture.insi" > "$work/fixture" 2> "$work/fixture-error" || rc=$?
    case "$code" in
        0)
            [[ $rc == 0 && -s "$work/fixture" && ! -s "$work/fixture-error" && $expected != - ]]
            printf '%s' "$expected" | base64 "$decode" > "$work/fixture-expected"
            run "$work/fixture" </dev/null > "$work/fixture-actual" 2> "$work/fixture-runtime-error"
            [[ ! -s "$work/fixture-runtime-error" ]]
            cmp "$work/fixture-actual" "$work/fixture-expected"
            accepted=$((accepted+1))
            ;;
        16|23)
            [[ $rc == 2 && ! -s "$work/fixture" && $expected == - ]]
            grep -Eq "^Insi E$code at byte [0-9]+:" "$work/fixture-error"
            refused=$((refused+1))
            ;;
        *) exit 1;;
    esac
done < "$here/bool-borrow-fixtures.cases"
[[ $rows == 34 && $accepted == 14 && $refused == 20 ]]
printf '%s\n' 'PASS: checked Boolean borrow predicates, selected ordinals/masks, scoped temporary reclamation, 14 admitted and 20 refused.'
# A read-only Boolean contract is still not a scoped server capability.
bool_scope_source='fn f(v: [int]) -> bool borrow\n    bool(len(v)==1)\nfn g(v: [int]) -> bool borrow scoped\n    f(v)\nfn main(n)\n    let a=[65]\n    let flag=g(a)\n    let b=move a\n    if flag\n        let sent=send(0,at(b,0))\n        1\n    else\n        fail "predicate"\n'
if [[ ${INSI_BORROW_SERVER:-0} == 1 ]]; then
    reject 16 "$bool_scope_source"
else
    printf '%b' "$bool_scope_source" | "${compile[@]}" > "$work/bool-scope"
    run "$work/bool-scope" </dev/null | cmp - <(printf A)
fi

# Nominal scalar enum tags preserve verified read-only vector borrows.
"${compile[@]}" < "$here/borrow-enum.insi" > "$work/borrow-enum"
run "$work/borrow-enum" </dev/null | cmp - <(printf A)
reject 16 'enum E\n    yes\n    no\nfn f(v: [int]) -> E borrow\n    len(v)\nfn main(n)\n    n\n'
reject 16 'enum E\n    yes\n    no\nenum F\n    yes\n    no\nfn f(v: [int]) -> E borrow from v\n    F.yes\nfn main(n)\n    n\n'
reject 16 'enum E\n    yes\n    value(int)\nfn f(v: [int]) -> E borrow\n    E.yes\nfn main(n)\n    n\n'
reject 16 'enum E\n    yes\n    value(int)\nfn f(n,v: [int]) -> E borrow from v scoped\n    E.yes\nfn main(n)\n    n\n'
reject 16 'struct R\n    value: int\nfn f(v: [int]) -> R borrow\n    R(1)\nfn main(n)\n    n\n'
reject 16 'fn f(v: [int]) -> [byte] borrow\n    "x"\nfn main(n)\n    n\n'
reject 16 'fn f(v: [int]) -> [int] borrow\n    [1]\nfn main(n)\n    n\n'
reject 16 'enum E\n    yes\n    no\nfn f(v: [byte]) -> E borrow\n    E.yes\nfn main(n)\n    n\n'
reject 16 'enum E\n    yes\n    no\nfn f(v: [int]) -> E borrow from v,v\n    E.yes\nfn main(n)\n    n\n'
reject 23 'enum E\n    yes\n    no\nfn f(v: [int]) -> E borrow\n    let a=v\n    E.yes\nfn main(n)\n    n\n'
reject 23 'enum E\n    yes\n    no\nfn f(v: [int]) -> E borrow from v scoped\n    let a=move v\n    E.yes\nfn main(n)\n    n\n'
reject 23 'enum E\n    yes\n    no\nfn f(v: [int]) -> E borrow\n    let a=len((v))\n    E.yes\nfn main(n)\n    n\n'
reject 23 'enum E\n    yes\n    no\nfn f(v: [int]) -> E borrow\n    f(v)\nfn main(n)\n    n\n'
reject 23 'enum E\n    yes\n    no\nfn f(v: [int]) -> E borrow\n    g(v)\nfn g(v: [int]) -> E borrow\n    E.yes\nfn main(n)\n    n\n'
reject 23 'enum E\n    yes\n    no\nfn f(v: [int]) -> E borrow\n    E.yes\nfn main(n)\n    let a=[65]\n    let b=move a\n    let x=f(a)\n    1\n'
reject 23 'enum E\n    yes\n    no\nfn f(v: [int],w: [int]) -> E borrow from v\n    E.yes\nfn main(n)\n    let a=[65]\n    let x=f(a,a)\n    let b=move a\n    1\n'
reject 23 'enum E\n    yes\n    no\nfn f(v: [int],w: [int]) -> E borrow from w\n    E.yes\nfn main(n)\n    let a=[65]\n    let x=f(a,a)\n    let b=move a\n    1\n'
reject 23 'enum E\n    yes\n    no\nfn f(v: [int],flag: bool) -> E borrow\n    if flag\n        E.yes\n    else\n        let a=v\n        E.no\nfn main(n)\n    n\n'
printf '%s\n' 'PASS: nominal scalar enum borrow tags and 18 guarded type/ownership refusals.'
