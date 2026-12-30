#!/usr/bin/env bash
# Single evaluation, typed error propagation, scoped continuation and bounds.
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
"${compile[@]}" < "$here/try-result.insi" > "$work/check"
run "$work/check" </dev/null | cmp - <(printf A)
reject() {
    local code=$1 source=$2 rc=0
    printf '%b' "$source" | "${compile[@]}" > "$work/rejected" 2> "$work/error" || rc=$?
    test "$rc" -eq 2
    test ! -s "$work/rejected"
    grep -Eq "^Insi E$code at byte [0-9]+:" "$work/error"
}
e='enum R\n    ok(int)\n    err(int)\n'
reject 16 'fn main(n)\n    let x = try n\n    x\n'
reject 16 "${e}fn main(n)\n    let x = try R.ok(n)\n    x\n"
reject 16 "${e}enum Other\n    ok(int)\n    err(int)\nfn a(n) -> Other\n    let x = try R.ok(n)\n    Other.ok(x)\nfn main(n)\n    n\n"
reject 16 'enum R\n    ok(int)\n    err\nfn a(n) -> R\n    let x = try R.ok(n)\n    R.ok(x)\nfn main(n)\n    n\n'
reject 16 'enum R\n    ok\n    err(int)\nfn a(n) -> R\n    let x = try R.err(n)\n    R.err(n)\nfn main(n)\n    n\n'
reject 16 'enum R\n    ok(int)\n    err(int)\n    extra\nfn a(n) -> R\n    let x = try R.ok(n)\n    R.ok(x)\nfn main(n)\n    n\n'
reject 16 'enum R\n    good(int)\n    bad(int)\nfn a(n) -> R\n    let x = try R.good(n)\n    R.good(x)\nfn main(n)\n    n\n'
reject 16 "${e}fn a(n) -> R\n    let x = try R.ok(n)\n    R.ok(true)\nfn main(n)\n    n\n"
reject 5 "${e}fn a(n) -> R\n    let n = try R.ok(n)\n    R.ok(n)\nfn main(n)\n    n\n"
reject 6 "${e}fn a(n) -> R\n    if n\n        let x = try R.ok(n)\n        R.ok(x)\n    else\n        R.ok(x)\nfn main(n)\n    n\n"
bound() {
    printf '%b' "${e}fn a(n) -> R\n"
    for ((i=0;i<$1;i++)); do printf '    let a%d = 0\n' "$i"; done
    printf '%b' '    let x = try R.ok(n)\n    R.ok(x)\nfn main(n)\n    let r = a(65)\n    let s = send(0,r.ok)\n    1\n'
}
bound 13 > "$work/limit.insi"
"${compile[@]}" < "$work/limit.insi" > "$work/limit"
run "$work/limit" </dev/null | cmp - <(printf A)
reject 12 "$(bound 14)"
printf '%s\n' 'PASS: recoverable typed Result propagation, exact-once evaluation, error short-circuit, scalar/nominal payloads, legacy identifiers, scopes and bounds.'
