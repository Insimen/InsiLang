#!/usr/bin/env bash
# Terminal exhaustive nominal enum matching and bounded branch dispatch.
set -euo pipefail
export LC_ALL=C
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
case $# in
    1) compile=("$1"); runner='';;
    2) compile=("$1" "$2"); runner=$1;;
    *) printf '%s\n' 'usage: test-match.sh COMPILER | WASI_RUNNER COMPILER' >&2; exit 2;;
esac
run() {
    chmod 700 "$1"
    if [[ -z $runner ]]; then "$1"; else "$runner" "$1"; fi
}
"${compile[@]}" < "$here/match.insi" > "$work/check"
run "$work/check" </dev/null | cmp - <(printf A)
{
    printf 'enum Many\n'
    for ((i=0;i<30;i++)); do printf '    v%d\n' "$i"; done
    printf 'fn select(x: Many)\n    match x\n'
    for ((i=29;i>=0;i--)); do printf '        case v%d\n            %d\n' "$i" "$((i+65))"; done
    printf 'fn main(n)\n    let a = send(0,select(Many.v0))\n    let b = send(1,select(Many.v29))\n    2\n'
} > "$work/bounds.insi"
"${compile[@]}" < "$work/bounds.insi" > "$work/bounds"
run "$work/bounds" </dev/null | cmp - <(printf 'A^')
reject() {
    local code=$1 source=$2 rc=0
    printf '%b' "$source" | "${compile[@]}" > "$work/rejected" 2> "$work/error" || rc=$?
    test "$rc" -eq 2
    test ! -s "$work/rejected"
    grep -Eq "^Insi E$code at byte [0-9]+:" "$work/error"
}
e='enum R\n    ok(int)\n    err(int)\n'
a="${e}fn main(n)\n    let r = R.ok(n)\n    match r\n"
reject 22 "${a}        case ok\n            r.ok\n"
reject 22 "${a}        case ok\n            1\n        case ok\n            0\n"
reject 22 "${a}        case ok\n            1\n        case err\n            0\n        case ok\n            3\n"
reject 22 "${a}        case unknown\n            1\n        case err\n            0\n"
reject 22 "${a}        default\n            0\n        case err\n            1\n"
reject 16 "${e}fn main(n)\n    match n\n        case ok\n            1\n        case err\n            2\n"
reject 16 "${a}        case ok\n            true\n        case err\n            0\n"
reject 16 "${a}        case ok\n            r\n        case err\n            0\n"
reject 6 "${a}        case ok\n            let local = 1\n            local\n        case err\n            local\n"
reject 5 "${a}        case ok(n)\n            n\n        case err\n            0\n"
reject 6 "${a}        case ok(value)\n            value\n        case err\n            value\n"
reject 16 "${a}        case ok(value)\n            bool(value)\n        case err\n            0\n"
reject 1 "${a}        case ok(x,y)\n            1\n        case err\n            0\n"
reject 4 "${a}        case ok()\n            1\n        case err\n            0\n"
reject 16 'enum State\n    yes\nfn main(n)\n    match State.yes\n        case yes(value)\n            value\n'
reject 16 'enum R\n    ok(int)\n    pending\nfn main(n)\n    match R.pending\n        case pending(value)\n            value\n        case ok\n            0\n'
# Hidden scrutinee and optional payload each count against the local limit.
local_fixture() {
    local count=$1 pattern=$2
    printf '%b' 'enum R\n    ok(int)\n    err\nfn check(r: R)\n'
    for ((i=0;i<count;i++)); do printf '    let a%d = 0\n' "$i"; done
    printf '    match r\n        case ok%s\n            65\n        case err\n            0\nfn main(n)\n    let sent = send(0,check(R.ok(1)))\n    1\n' "$pattern"
}
local_fixture 13 '(value)' > "$work/local-bound.insi"
"${compile[@]}" < "$work/local-bound.insi" > "$work/local-bound"
run "$work/local-bound" </dev/null | cmp - <(printf A)
# Do not overwrite an already executed Mach-O: macOS can cache its
# previous code signature by file identity and kill a later execution.
local_fixture 14 '' > "$work/local-nullary-bound.insi"
"${compile[@]}" < "$work/local-nullary-bound.insi" > "$work/local-nullary-bound"
run "$work/local-nullary-bound" </dev/null | cmp - <(printf A)
reject 12 "$(local_fixture 14 '(value)')"
# A case selecting the wrong active payload still traps without flushing stdout.
printf '%b' "${e}fn main(n)\n    let r = R.err(3)\n    let s = send(0,65)\n    match r\n        case ok\n            r.ok\n        case err\n            r.ok\n" > "$work/wrong.insi"
"${compile[@]}" < "$work/wrong.insi" > "$work/wrong"
rc=0
run "$work/wrong" </dev/null > "$work/stdout" 2> "$work/error" || rc=$?
test "$rc" -eq 2
test ! -s "$work/stdout"
printf '%s\n' 'PASS: exhaustive enum matching, 30 branches, once evaluation, typed returns, scoped payload binding and checked payload traps.'
