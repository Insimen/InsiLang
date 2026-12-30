#!/usr/bin/env bash
# Native and WASI nominal scalar-field record conformance.
set -euo pipefail
export LC_ALL=C
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
case $# in
    1) compile=("$1"); runner='';;
    2) compile=("$1" "$2"); runner=$1;;
    *) printf '%s\n' 'usage: test-struct.sh COMPILER | test-struct.sh WASI_RUNNER COMPILER' >&2; exit 2;;
esac
run() {
    chmod 700 "$1"
    if [[ -z $runner ]]; then "$1"; else "$runner" "$1"; fi
}
"${compile[@]}" < "$here/struct.insi" > "$work/check"
run "$work/check" </dev/null | cmp - <(printf A)
# Exercise the complete kind table, 8-field signature packing, last field, and two independent records.
{
    for ((i=0;i<32;i++)); do printf 'enum E%d\n    zero\n    one\n' "$i"; done
    for ((i=0;i<27;i++)); do printf 'struct S%d\n    value: int\n' "$i"; done
    printf '%b' 'struct S27\n    a: E0\n    b: E31\n    c: int\n    d: bool\n    e: E9\n    f: E6\n    g: int\n    h: E31\nfn pass(p: S27) -> S27\n    p\nfn signature(a: S27, b: E31, c: S27, d: bool, e: [byte], f: [int], g: E31, h: S27)\n    a.c + int(b) + c.g + int(d) + at(e,0) + at(f,0) + int(g) + h.g\nfn main(n)\n    let p = pass(S27(E0.one,E31.one,62,true,E9.one,E6.zero,2,E31.one))\n    let q = S27(E0.zero,E31.zero,0,false,E9.zero,E6.one,9,E31.zero)\n    let actual = signature(p,E31.one,p,true,"A",[3],E31.one,q)\n    if p.d && p.h == E31.one && q.h == E31.zero && p.a == E0.one && p.e == E9.one && bool(actual == 144)\n        let a = send(0,p.c + p.g + int(p.h))\n        1\n    else\n        fail "record signature"\n'
} > "$work/maximum.insi"
"${compile[@]}" < "$work/maximum.insi" > "$work/maximum"
run "$work/maximum" </dev/null | cmp - <(printf A)
reject() {
    local code=$1 source=$2 rc=0
    printf '%b' "$source" | "${compile[@]}" > "$work/rejected" 2> "$work/error" || rc=$?
    test "$rc" -eq 2
    test ! -s "$work/rejected"
    grep -Eq "^Insi E$code at byte [0-9]+:" "$work/error"
}
s='struct Pair\n    x: int\n    y: bool\n'
e='enum E\n    x\n    y\n'
reject 8 "${s}fn main(n)\n    let p = Pair(1,2)\n    0\n"
reject 8 "${s}fn main(n)\n    let p = Pair(1)\n    0\n"
reject 8 "${s}fn main(n)\n    let p = Pair(1,true,3)\n    0\n"
reject 4 "${s}fn main(n)\n    let p = Pair()\n    0\n"
reject 6 "${s}fn main(n)\n    let p = Pair(1,true)\n    p.z\n"
reject 16 "${s}fn main(n)\n    let p = Pair(1,true)\n    p.x.x\n"
reject 16 "${s}fn main(n)\n    int(Pair(1,true))\n"
reject 16 "${s}fn main(n)\n    int(bool(Pair(1,true)))\n"
reject 16 "${s}fn main(n)\n    Pair(1,true) + 1\n"
reject 16 "${s}fn main(n)\n    int(Pair(1,true) == Pair(1,true))\n"
reject 16 "${s}fn main(n)\n    at(Pair(1,true),0)\n"
reject 16 "${s}fn main(n)\n    len(Pair(1,true))\n"
reject 8 "${s}fn main(n)\n    put(0,Pair(1,true))\n"
reject 8 "${s}fn main(n)\n    get(Pair(1,true))\n"
reject 16 "${s}fn main(n)\n    let v = [Pair(1,true)]\n    0\n"
reject 16 "${s}fn main(n)\n    if Pair(1,true)\n        1\n    else\n        0\n"
reject 16 "${s}fn f(n) -> Pair\n    n\nfn main(n)\n    0\n"
reject 8 "${s}fn f(p: Pair)\n    p.x\nfn main(n)\n    f(0)\n"
reject 8 "${s}struct Other\n    x: int\n    y: bool\nfn f(p: Pair)\n    p.x\nfn main(n)\n    f(Other(1,true))\n"
reject 16 "${e}struct Pair\n    x: E\nfn main(n)\n    let p = Pair(E.x)\n    int(p.x == 0)\n"
reject 5 "${s}struct Pair\n    k: int\nfn main(n)\n    n\n"
reject 5 "${s}enum Pair\n    x\nfn main(n)\n    n\n"
reject 5 "${e}struct E\n    x: int\nfn main(n)\n    n\n"
reject 5 "${s}fn Pair(n)\n    n\nfn main(n)\n    n\n"
reject 5 "fn Pair(n)\n    n\n${s}fn main(n)\n    n\n"
reject 5 "struct Pair\n    x: int\n    x: bool\nfn main(n)\n    n\n"
reject 3 "struct Empty\nfn main(n)\n    n\n"
reject 1 "struct Pair\n    x int\nfn main(n)\n    n\n"
reject 16 "struct Pair\n    x: [int]\nfn main(n)\n    n\n"
reject 16 "struct Pair\n    x: Pair\nfn main(n)\n    n\n"
reject 16 "struct Pair\n    x: text\nfn main(n)\n    n\n"
reject 8 "${s}struct Other\n    x: Pair\nfn main(n)\n    let x = Other(1)\n    n\n"
reject 16 "fn f(p: Pair)\n    n\n${s}fn main(n)\n    n\n"
reject 8 "${s}fn main(n) -> Pair\n    Pair(1,true)\n"
reject 8 "${s}fn main(n)\n    send(0,Pair(1,true))\n"
reject 5 "fn f(n)\n    Pair(n,true)\n${s}fn main(n)\n    n\n"
fields='struct TooWide\n'
for ((i=0;i<9;i++)); do fields+="    f$i: int\\n"; done
reject 21 "${fields}fn main(n)\n    n\n"
many=''
for ((i=0;i<29;i++)); do many+="struct S$i\\n    x: int\\n"; done
reject 21 "${many}fn main(n)\n    n\n"
# Last kind 63 shares the low five bits of enum kind 31 (E27).
sed 's/signature(p,E31.one,p,true,"A",\[3\],E31.one,q)/signature(E27.one,E31.one,p,true,"A",[3],E31.one,q)/' "$work/maximum.insi" > "$work/wrong-kind.insi"
rc=0
"${compile[@]}" < "$work/wrong-kind.insi" > "$work/rejected" 2> "$work/error" || rc=$?
test "$rc" -eq 2
test ! -s "$work/rejected"
grep -Eq '^Insi E8 at byte [0-9]+:' "$work/error"

# The portable arena is bounded; exhaustion must withhold already buffered output.
cat > "$work/exhaust.insi" <<'INSI'
struct Wide
    a: int
    b: int
    c: int
    d: int
    e: int
    f: int
    g: int
    h: int
fn main(n)
    let sent = send(0,65)
    let x = for i in 0..65536 with sum = 0
        sum + Wide(i,1,2,3,4,5,6,7).a
    let y = for i in 0..65536 with sum = 0
        sum + Wide(i,1,2,3,4,5,6,7).a
    1 + 0 * x + 0 * y
INSI
"${compile[@]}" < "$work/exhaust.insi" > "$work/exhaust"
rc=0
run "$work/exhaust" </dev/null > "$work/overflow" 2> "$work/error" || rc=$?
test "$rc" -eq 2
test ! -s "$work/overflow"
printf '%s\n' 'PASS: portable struct allocation exhaustion withholds output.'
printf '%s\n' 'PASS: nominal scalar-field structs, full kind/signature bounds, alias stability, and 39 typed/limit rejection cases.'
