#!/usr/bin/env bash
# Bounded enum payloads and checked variant projection, native/WASI.
set -euo pipefail
export LC_ALL=C
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
case $# in
    1) compile=("$1"); runner='';;
    2) compile=("$1" "$2"); runner=$1;;
    *) printf '%s\n' 'usage: test-payload.sh COMPILER | test-payload.sh WASI_RUNNER COMPILER' >&2; exit 2;;
esac
run() {
    chmod 700 "$1"
    if [[ -z $runner ]]; then "$1"; else "$runner" "$1"; fi
}
"${compile[@]}" < "$here/payload.insi" > "$work/check"
run "$work/check" </dev/null | cmp - <(printf A)
{
    for ((i=0;i<31;i++)); do printf 'enum E%d\n    zero\n    one\n' "$i"; done
    printf 'enum E31\n'
    for ((i=0;i<29;i++)); do printf '    v%d\n' "$i"; done
    printf '%b' '    last(E30)\nfn extract(a: E31) -> E30\n    match a\n'
    for ((i=0;i<29;i++)); do printf '        case v%d\n            E30.zero\n' "$i"; done
    printf '%b' '        case last(value)\n            value\nfn main(n)\n    let a = E31.last(E30.one)\n    let b = E31.v28\n    if bool(int(a) == 29) && bool(int(b) == 28) && a.last == E30.one && extract(a) == E30.one && extract(b) == E30.zero\n        let sent = send(0,65)\n        1\n    else\n        fail "payload bounds"\n'
} > "$work/bounds.insi"
"${compile[@]}" < "$work/bounds.insi" > "$work/bounds"
run "$work/bounds" </dev/null | cmp - <(printf A)
reject() {
    local code=$1 source=$2 rc=0
    printf '%b' "$source" | "${compile[@]}" > "$work/rejected" 2> "$work/error" || rc=$?
    test "$rc" -eq 2
    test ! -s "$work/rejected"
    grep -Eq "^Insi E$code at byte [0-9]+:" "$work/error"
}
e='enum R\n    ok(int)\n    err(int)\n    pending\n'
reject 1 "${e}fn main(n)\n    int(R.ok)\n"
reject 16 "${e}fn main(n)\n    int(R.ok(true))\n"
reject 1 "${e}fn main(n)\n    int(R.ok(1,2))\n"
reject 1 "${e}fn main(n)\n    int(R.pending(1))\n"
reject 4 "${e}fn main(n)\n    int(R.ok())\n"
reject 6 "${e}fn main(n)\n    int(R.missing(1))\n"
reject 6 "${e}fn main(n)\n    R.ok(1).missing\n"
reject 16 "${e}fn main(n)\n    R.ok(1).pending\n"
reject 16 "${e}fn main(n)\n    int(R.ok(1) == R.ok(1))\n"
reject 16 "${e}fn main(n)\n    int(R.pending != R.pending)\n"
reject 16 "${e}fn main(n)\n    int(bool(R.ok(1)))\n"
reject 16 "${e}fn main(n)\n    R.ok(1) + 1\n"
reject 16 "${e}fn main(n)\n    at(R.ok(1),0)\n"
reject 16 "${e}fn main(n)\n    len(R.ok(1))\n"
reject 8 "${e}fn main(n)\n    put(0,R.ok(1))\n"
reject 8 "${e}fn main(n)\n    send(0,R.ok(1))\n"
reject 16 "${e}fn main(n)\n    let a = [R.ok(1)]\n    0\n"
reject 16 "${e}fn main(n)\n    if R.ok(1)\n        1\n    else\n        0\n"
reject 8 "${e}struct Box\n    value: R\nfn main(n)\n    let x = Box(1)\n    n\n"
reject 16 "${e}enum Nest\n    inner(R)\nfn main(n)\n    int(Nest.inner(1))\n"
reject 16 'enum Recur\n    next(Recur)\nfn main(n)\n    n\n'
reject 16 'enum Bad\n    v([byte])\nfn main(n)\n    n\n'
reject 16 'enum Bad\n    v(text)\nfn main(n)\n    n\n'
reject 16 'struct P\n    x: int\nenum R\n    ok(P)\nfn main(n)\n    int(R.ok(P(1)).ok)\n'
reject 5 'enum R\n    ok(int)\n    ok(bool)\nfn main(n)\n    n\n'
reject 8 "${e}fn f(r: R)\n    r.ok\nfn main(n)\n    f(1)\n"
reject 16 "${e}fn f(n) -> R\n    n\nfn main(n)\n    n\n"
reject 8 "${e}enum S\n    ok(int)\nfn f(r: R)\n    r.ok\nfn main(n)\n    f(S.ok(1))\n"
# Inactive variant projection must trap before stdout is drained.
printf '%b' "${e}fn main(n)\n    let sent = send(0,65)\n    R.err(7).ok\n" > "$work/wrong.insi"
"${compile[@]}" < "$work/wrong.insi" > "$work/wrong"
rc=0
run "$work/wrong" </dev/null > "$work/overflow" 2> "$work/error" || rc=$?
test "$rc" -eq 2
test ! -s "$work/overflow"
# All payload-bearing enum values use the bounded record arena.
{
    printf '%b' "${e}fn main(n)\n    let sent = send(0,65)\n"
    for ((i=0;i<6;i++)); do printf '    let n%d = for i in 0..65536 with sum = 0\n        sum + int(R.ok(i))\n' "$i"; done
    printf '    1\n'
} > "$work/exhaust.insi"
"${compile[@]}" < "$work/exhaust.insi" > "$work/exhaust"
rc=0
run "$work/exhaust" </dev/null > "$work/overflow" 2> "$work/error" || rc=$?
test "$rc" -eq 2
test ! -s "$work/overflow"
printf '%s\n' 'PASS: typed enum payloads, full variant bounds, 28 static rejects, inactive projection and portable allocation exhaustion fail closed.'
