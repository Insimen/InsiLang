#!/usr/bin/env bash
# Run the boolean type conformance suite with a native Linux or WASI compiler.
set -euo pipefail
export LC_ALL=C
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
case $# in
    1) compile=("$1"); runner=();;
    2) compile=("$1" "$2"); runner=("$1");;
    *) printf '%s\n' 'usage: test-bool.sh COMPILER | test-bool.sh WASI_RUNNER COMPILER' >&2; exit 2;;
esac
"${compile[@]}" < "$here/bool.insi" > "$work/check"
chmod 700 "$work/check"
if [[ $# == 1 ]]; then
    "$work/check" < /dev/null | cmp - <(printf 'OK\n')
else
    "${runner[@]}" "$work/check" < /dev/null | cmp - <(printf 'OK\n')
fi
reject() {
    local code=$1 source=$2 rc=0
    printf '%b' "$source" | "${compile[@]}" > "$work/rejected" 2> "$work/error" || rc=$?
    test "$rc" -eq 2
    test ! -s "$work/rejected"
    grep -Eq "^Insi E$code at byte [0-9]+:" "$work/error"
}
reject 16 'fn main(n)\n    int(true + 1)\n'
reject 16 'fn main(n)\n    int(true * false)\n'
reject 16 'fn main(n)\n    int(true == 1)\n'
reject 16 'fn main(n)\n    int(false < true)\n'
reject 16 'fn f(n) -> bool\n    1\nfn main(n)\n    n\n'
reject 16 'fn f(n) -> int\n    true\nfn main(n)\n    n\n'
reject 8 'fn f(n: bool) -> bool\n    n\nfn main(n)\n    int(f(1))\n'
reject 8 'fn f(n: int)\n    n\nfn main(n)\n    f(true)\n'
reject 8 'fn main(n)\n    put(0,true)\n'
reject 16 'fn main(n)\n    len([true,false])\n'
reject 16 'fn main(n)\n    int(bool("abc"))\n'
reject 4 'fn main(n)\n    int(bool())\n'
reject 1 'fn main(n)\n    int(bool(1,2))\n'
reject 16 'fn main(n)\n    int(f(n))\nfn f(n) -> bool\n    bool(n)\n'
reject 4 'fn main(n)\n    let true = 1\n    n\n'
reject 4 'fn false(n)\n    n\nfn main(n)\n    n\n'
reject 5 'fn bool(n)\n    n\nfn main(n)\n    n\n'
reject 5 'fn int(n)\n    n\nfn main(n)\n    n\n'
reject 8 'fn main(n: bool)\n    int(n)\n'
reject 8 'fn main(n) -> bool\n    true\n'
printf '%s\n' 'PASS: boolean runtime, short-circuit behavior, and 20 typed rejection cases.'
