#!/usr/bin/env bash
# Caller-owned borrowed results; every success path must have a proven origin.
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
"${compile[@]}" < "$here/borrowed-arena.insi" > "$work/check"
run "$work/check" </dev/null | cmp - <(printf A)
"${compile[@]}" < "$here/borrowed-byte-slice.insi" > "$work/byte-slice"
run "$work/byte-slice" </dev/null | cmp - <(printf A)
"${compile[@]}" < "$here/borrowed-byte-slice-bounds.insi" > "$work/slice-bounds"
printf '\001\004' | run "$work/slice-bounds" | cmp - <(printf Aabc)
printf '\004\001' | run "$work/slice-bounds" | cmp - <(printf A)
for input in '\000\001' '\001\000' '\005\001' '\003\003'; do
    rc=0
    printf '%b' "$input" | run "$work/slice-bounds" > "$work/rejected" 2> "$work/error" || rc=$?
    test "$rc" -eq 2
    test ! -s "$work/rejected"
done
reject() {
    local code=$1 source=$2 rc=0
    printf '%b' "$source" | "${compile[@]}" > "$work/rejected" 2> "$work/error" || rc=$?
    test "$rc" -eq 2
    test ! -s "$work/rejected"
    grep -Eq "^Insi E$code at byte [0-9]+:" "$work/error"
}
reject 16 'fn a(v: [int]) -> [int] scoped v\n    [65]\nfn main(n)\n    n\n'
reject 16 'fn a(v: [int], w: [int]) -> [int] scoped v\n    w\nfn main(n)\n    n\n'
reject 16 'fn a(v: [int]) -> [int] scoped missing\n    v\nfn main(n)\n    n\n'
reject 16 'fn a(n) -> [int] scoped n\n    [n]\nfn main(n)\n    n\n'
reject 16 'fn a(n) -> int scoped n\n    n\nfn main(n)\n    n\n'
reject 16 'fn a(v: [int]) -> [int] scoped v\n    for i in 0..2\n        i\nfn main(n)\n    n\n'
reject 16 'fn a(v: [int], w: [int], n) -> [int] scoped v\n    if n\n        v\n    else\n        w\nfn main(n)\n    n\n'
reject 16 'fn a(v: [int]) -> [int] scoped v\n    v + 1\nfn main(n)\n    n\n'
reject 16 'fn helper(v: [int]) -> [int]\n    v\nfn a(v: [int]) -> [int] scoped v\n    helper(v)\nfn main(n)\n    n\n'
reject 16 'enum R\n    ok(int)\n    err(int)\nfn a(r: R, n) -> R scoped r\n    let v = try R.err(n)\n    r\nfn main(n)\n    n\n'
reject 16 'enum R\n    ok(int)\n    err(int)\nfn a(r: R, w: R) -> R scoped r\n    match r\n        case ok(v)\n            r\n        case err(e)\n            w\nfn main(n)\n    n\n'
reject 5 'fn a(v: [int]) -> [int] scoped v\n    let v = [1]\n    v\nfn main(n)\n    n\n'
# Only the provenance of the first, reference-valued argument can flow
# through slice. Scalar operands, other roots, grouping and fresh views
# never establish a caller-origin proof.
reject 16 'fn a(v: [byte],w: [byte]) -> [byte] scoped v\n    slice(w,0,len(v))\nfn main(n)\n    n\n'
reject 16 'fn a(v: [byte]) -> [byte] scoped v\n    slice("fresh",0,1)\nfn main(n)\n    n\n'
reject 16 'fn a(v: [byte],n) -> [byte] scoped v\n    slice(bytes(0,n),0,1)\nfn main(n)\n    n\n'
reject 16 'fn a(v: [byte]) -> [byte] scoped v\n    slice((v),0,1)\nfn main(n)\n    n\n'
reject 16 'fn helper(v: [byte]) -> [byte]\n    v\nfn a(v: [byte]) -> [byte] scoped v\n    slice(helper(v),0,1)\nfn main(n)\n    n\n'
reject 16 'fn a(v: [byte],w: [byte]) -> [byte] scoped v\n    slice(slice(w,0,1),0,1)\nfn main(n)\n    n\n'
reject 16 'fn a(v: [int]) -> [byte] scoped v\n    slice(v,0,1)\nfn main(n)\n    n\n'
reject 16 'fn a(v: [byte],w: [byte],n) -> [byte] scoped v\n    if n\n        slice(v,0,1)\n    else\n        slice(w,0,1)\nfn main(n)\n    n\n'
printf '%s\n' 'PASS: caller-owned borrowed results, declared origin and all return paths checked, repeated allocation reuse, and rejected escapes.'
