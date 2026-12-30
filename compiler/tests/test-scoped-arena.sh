#!/usr/bin/env bash
# Portable nonescaping scoped arenas; repeated vector construction and bounds.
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
"${compile[@]}" < "$here/scoped-arena.insi" > "$work/check"
run "$work/check" </dev/null | cmp - <(printf A)
# Same workload without reclamation allocates over 8 MiB logically and must
# hit the bounded portable arena instead of returning partial output.
sed 's/ scoped$//' "$here/scoped-arena.insi" > "$work/unscoped.insi"
"${compile[@]}" < "$work/unscoped.insi" > "$work/unscoped"
rc=0
run "$work/unscoped" </dev/null > "$work/out" 2> "$work/error" || rc=$?
test "$rc" -eq 2
test ! -s "$work/out"
reject() {
    local code=$1 source=$2 rc=0
    printf '%b' "$source" | "${compile[@]}" > "$work/rejected" 2> "$work/error" || rc=$?
    test "$rc" -eq 2
    test ! -s "$work/rejected"
    grep -Eq "^Insi E$code at byte [0-9]+:" "$work/error"
}
reject 16 'fn a(n) -> [int] scoped\n    [n]\nfn main(n)\n    n\n'
reject 16 'fn a(n) -> [byte] scoped\n    bytes(0,n)\nfn main(n)\n    n\n'
reject 16 'struct Point\n    x: int\nfn a(n) -> Point scoped\n    Point(n)\nfn main(n)\n    n\n'
reject 16 'enum E\n    ok(int)\n    err\nfn a(n) -> E scoped\n    E.err\nfn main(n)\n    n\n'
reject 16 'fn a(n) -> int scoped\n    int([n])\nfn main(n)\n    n\n'
reject 8 'fn a(n) -> int scoped\n    put(0,[n])\nfn main(n)\n    n\n'
reject 8 'fn a(n) -> int scoped\n    send(0,[n])\nfn main(n)\n    n\n'
reject 16 'struct Point\n    x: int\nfn a(n) -> int scoped\n    let p = Point(n)\n    p\nfn main(n)\n    n\n'
reject 16 'fn a(n) -> int scoped\n    let v = future(n)\n    v\nfn future(n) -> [int]\n    [n]\nfn main(n)\n    n\n'
bound() {
    printf 'fn a(n) -> int scoped\n'
    for ((i=0;i<$1;i++)); do printf '    let a%d = 0\n' "$i"; done
    printf '    n\nfn main(n)\n    let s = send(0,a(65))\n    1\n'
}
bound 14 > "$work/limit.insi"
"${compile[@]}" < "$work/limit.insi" > "$work/limit"
run "$work/limit" </dev/null | cmp - <(printf A)
reject 12 "$(bound 15)"
printf '%s\n' 'PASS: scoped scalar/boolean/plain enum lifetime, recursion, over 8 MiB logical allocation reuse, caller preservation and rejected escapes.'
