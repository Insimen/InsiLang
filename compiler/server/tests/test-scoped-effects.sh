#!/usr/bin/env bash
# A scoped body cannot call a server extension or an unverified user function.
set -euo pipefail
export LC_ALL=C
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
compile=$1
host=${2:-}
run() {
    if [[ -n $host ]]; then
        if [[ $(uname -s) == Darwin ]]; then
            { printf m; cat "$1"; } | "$host" > "$work/native.o"
            sdk=$(xcrun --sdk macosx --show-sdk-path)
            version=$(xcrun --sdk macosx --show-sdk-version)
            xcrun ld -arch arm64 -platform_version macos 13.0 "$version" -syslibroot "$sdk" -e _start "$work/native.o" -lSystem -o "$work/native"
        else
            { printf l; cat "$1"; } | "$host" > "$work/native"
        fi
        chmod 700 "$work/native"
        "$work/native"
    else
        chmod 700 "$1"
        "$1"
    fi
}
"$compile" < "$here/scoped-effects.insi" > "$work/check"
run "$work/check" </dev/null | cmp - <(printf A)
sed -E 's/ scoped( [a-zA-Z_][a-zA-Z0-9_]*)?$//' "$here/scoped-effects.insi" > "$work/exhaust.insi"
"$compile" < "$work/exhaust.insi" > "$work/exhaust"
rc=0
run "$work/exhaust" </dev/null > "$work/exhaust.out" 2> "$work/exhaust.err" || rc=$?
test "$rc" -eq 2
test ! -s "$work/exhaust.out"
# Ordinary unscoped server data paths remain available.
printf '%s\n' 'fn main(n)' '    let m=arena(64)' '    let a=poke(0,65)' '    let s=send(0,raw(0))' '    1' | "$compile" > "$work/unscoped"
run "$work/unscoped" </dev/null | cmp - <(printf A)
reject() {
    local source=$1 rc=0
    printf '%b' "$source" | "$compile" > "$work/rejected" 2> "$work/error" || rc=$?
    test "$rc" -eq 2
    test ! -s "$work/rejected"
    grep -Eq '^Insi E16 at byte [0-9]+:' "$work/error"
}
for call in 'arena(n)' 'mapf(n,0)' 'raw(n)' 'poke(0,n)' 'dump(4,0,n)' 'gpumat(0,0,0,1,1,1)'
do
    reject "fn f(n) -> int scoped\n    $call\nfn main(n)\n    n\n"
done
if [[ -z $host ]]; then
    reject 'fn f(n) -> int scoped\n    launch(n,n)\nfn main(n)\n    n\n'
fi
reject 'fn effect(n)\n    arena(n)\nfn bridge(n)\n    effect(n)\nfn f(n) -> int scoped\n    bridge(n)\nfn main(n)\n    n\n'
reject 'fn innocent(n)\n    n\nfn f(n) -> int scoped\n    innocent(n)\nfn main(n)\n    n\n'
reject 'fn f(n) -> int scoped\n    later(n)\nfn later(n) -> int scoped\n    n\nfn main(n)\n    n\n'
reject 'fn f(v: [int]) -> [int] scoped v\n    [1]\nfn main(n)\n    n\n'
reject 'fn safe(n) -> int scoped\n    n\nfn bad(n)\n    arena(n)\nfn f(n) -> int scoped\n    safe(bad(n))\nfn main(n)\n    n\n'
reject 'fn f(n) -> int scoped\n    if n\n        n\n    else\n        raw(n)\nfn main(n)\n    n\n'
printf '%s\n' 'PASS: scoped server arena reuse, caller preservation, recursion, isolated extensions and transitive call checks.'
