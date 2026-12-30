#!/usr/bin/env bash
# Direct native Linux x64 server: fill the relocated fixup table exactly.
set -euo pipefail
umask 077
[[ $# == 1 && -f $1 && -x $1 ]] || { echo 'usage: test-fixup-bound.sh SERVER_COMPILER' >&2; exit 2; }
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
# 41,100 slots, 6900 through 47999, following all nominal metadata.
make_source() {
    local calls=$1 i j k groups rest count
    for ((i=0;i<32;i++)); do printf 'enum E%d\n    x\n    y\n' "$i"; done
    for ((i=0;i<28;i++)); do printf 'struct S%d\n    value: E31\n' "$i"; done
    i=0
    while ((calls > 0)); do
        printf 'fn f%d(n)\n    ' "$i"
        count=$((calls < 256 ? calls : 256))
        rest=$count; groups=0
        while ((rest > 0)); do
            ((groups == 0)) || printf ' + '
            printf '(later(n)'
            k=$((rest < 16 ? rest : 16))
            for ((j=1;j<k;j++)); do printf ' + later(n)'; done
            printf ')'
            rest=$((rest-k)); groups=$((groups+1))
        done
        printf '\n'
        calls=$((calls-count)); i=$((i+1))
    done
    printf 'fn later(n)\n    n\nfn main(n)\n    if S27(E31.y).value == E31.y\n        let a = send(0,65)\n        1\n    else\n        fail "metadata"\n'
}
make_source 41100 > "$work/bound.insi"
"$1" < "$work/bound.insi" > "$work/bound"
chmod 700 "$work/bound"
"$work/bound" </dev/null | cmp - <(printf A)
make_source 41101 > "$work/source.insi"
status=0
"$1" < "$work/source.insi" > "$work/rejected" 2> "$work/error" || status=$?
test "$status" -eq 2
test ! -s "$work/rejected"
grep -E '^Insi E20 at byte [0-9]+: too many call fixups$' "$work/error"
printf '%s\n' 'PASS: 41,100 fixups coexist with full nominal metadata; the next fixup withholds output.'
