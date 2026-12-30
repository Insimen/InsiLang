#!/usr/bin/env bash
# Run nominal enum conformance suite with a native Linux or WASI compiler.
set -euo pipefail
export LC_ALL=C
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
runner=''
case $# in
    1) compile=("$1");;
    2) compile=("$1" "$2"); runner=$1;;
    *) printf '%s\n' 'usage: test-enum.sh COMPILER | test-enum.sh WASI_RUNNER COMPILER' >&2; exit 2;;
esac
run() {
    chmod 700 "$1"
    if [[ -z $runner ]]; then "$1"; else "$runner" "$1"; fi
}
"${compile[@]}" < "$here/enum.insi" > "$work/check"
run "$work/check" < /dev/null | cmp - <(printf 'OK\n')
# Maximum enum count, final variant, and all eight signature fields.
{
    printf 'enum T0\n'
    for ((i=0;i<30;i++)); do printf '    v%d\n' "$i"; done
    for ((i=1;i<16;i++)); do printf 'enum T%d\n    first\n    second\n' "$i"; done
    cat <<'INSI'
fn sum(a: T0, b: T15, c: int, d: bool, e: [byte], f: [int], g: T9, h: T15)
    int(a) + int(b) + c + int(d) + at(e, 0) + at(f, 0) + int(g) + int(h)

fn main(n)
    let value = sum(T0.v29, T15.second, 5, true, "A", [7], T9.second, T15.first)
    if value == 109
        let a = send(0,79)
        let b = send(1,75)
        let lf = send(2,10)
        3
    else
        fail "Signature field was corrupted."
INSI
} > "$work/bounds.insi"
"${compile[@]}" < "$work/bounds.insi" > "$work/bounds"
run "$work/bounds" < /dev/null | cmp - <(printf 'OK\n')

e='enum Color\n    red\n    blue\nenum State\n    off\n    on\n'
reject() {
    local code=$1 source=$2 rc=0
    printf '%b' "$source" | "${compile[@]}" > "$work/rejected" 2> "$work/error" || rc=$?
    test "$rc" -eq 2
    test ! -s "$work/rejected"
    grep -Eq "^Insi E$code at byte [0-9]+:" "$work/error"
}
reject 16 "${e}fn main(n)\n    int(Color.red == State.off)\n"
reject 16 "${e}fn main(n)\n    int(Color.red != State.on)\n"
reject 16 "${e}fn main(n)\n    int(Color.red + Color.blue)\n"
reject 16 "${e}fn main(n)\n    int(Color.red < Color.blue)\n"
reject 16 "${e}fn main(n)\n    int(Color.red && Color.blue)\n"
reject 16 "${e}fn main(n)\n    if Color.red\n        1\n    else\n        0\n"
reject 16 "${e}fn main(n)\n    int(bool(Color.red))\n"
reject 16 "${e}fn f(n) -> Color\n    n\nfn main(n)\n    n\n"
reject 16 "${e}fn f(n) -> Color\n    State.off\nfn main(n)\n    n\n"
reject 8 "${e}fn f(x: Color)\n    int(x)\nfn main(n)\n    f(State.off)\n"
reject 8 "${e}fn f(x: Color)\n    int(x)\nfn main(n)\n    f(0)\n"
reject 8 "${e}fn main(n)\n    put(0,Color.red)\n"
reject 16 "${e}fn main(n)\n    len([Color.red])\n"
reject 6 "${e}fn main(n)\n    int(Color.orange)\n"
reject 6 'fn main(n)\n    int(Bad.red)\n'
reject 16 'fn main(n: Bad)\n    n\n'
reject 5 'enum Foo\n    a\nenum Foo\n    b\nfn main(n)\n    n\n'
reject 5 'enum Foo\n    a\n    a\nfn main(n)\n    n\n'
reject 3 'enum Foo\nfn main(n)\n    n\n'
reject 3 'enum Foo\n  a\nfn main(n)\n    n\n'
reject 5 'enum bool\n    a\nfn main(n)\n    n\n'
reject 4 'enum Foo\n    true\nfn main(n)\n    n\n'
reject 5 'enum Foo\n    a\nfn Foo(n)\n    n\nfn main(n)\n    n\n'
reject 5 'fn Foo(n)\n    n\nenum Foo\n    a\nfn main(n)\n    n\n'
reject 16 "${e}fn main(n)\n    int(f(n))\nfn f(n) -> Color\n    Color.red\n"
reject 19 "$(printf 'enum Foo\n'; for i in $(seq 0 30); do printf '    m%d\n' "$i"; done; printf 'fn main(n)\n    n\n')"
reject 19 "$(for i in $(seq 0 16); do printf 'enum T%d\n    one\n' "$i"; done; printf 'fn main(n)\n    n\n')"
reject 8 "${e}fn main(n: Color)\n    int(n)\n"
reject 8 "${e}fn main(n) -> Color\n    Color.red\n"
printf '%s\n' 'PASS: nominal enum runtime, maximum enum/signature bounds, and 29 typed rejection cases.'
