#!/usr/bin/env bash
# Direct Linux x86-64 server test. The compiler and runtime are InsiLang.
set -euo pipefail
export LC_ALL=C
umask 077
[[ $# == 1 || $# == 2 ]] || { echo 'usage: test-atomic-words.sh SERVER_COMPILER [PORTABLE_COMPILER]' >&2; exit 2; }
ic=$1
case $ic in /*) ;; *) ic=$PWD/$ic;; esac
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
"$ic" < "$here/atomic-words.insi" > "$work/atomic"
chmod 700 "$work/atomic"
for i in $(seq 1 12); do
    timeout 10 "$work/atomic" </dev/null | cmp - <(printf A)
done
# Refused operands cannot change the mapped first word or publish stdout.
dd if=/dev/zero of="$work/original" bs=4096 count=1 status=none
printf '\322\004\000\000' | dd of="$work/original" conv=notrunc status=none
check_invalid() {
    local expr=$1 status=0
    printf 'fn main(n)\n    let mapped=mapf(0,1)\n    %s\n' "$expr" | "$ic" > "$work/reject"
    chmod 700 "$work/reject"
    cp "$work/original" "$work/fixture"
    timeout 10 "$work/reject" 3<>"$work/fixture" </dev/null > "$work/out" 2> "$work/error" || status=$?
    test "$status" = 2
    test ! -s "$work/out"
    cmp "$work/fixture" "$work/original"
}
for expr in 'aload(-1)' 'aload(1024)' 'aload(9223372036854775807)' \
    'astore(-1,1)' 'astore(1024,1)' 'astore(0,2147483648)' 'astore(0,-2147483649)' 'axchg(-1,1)' 'axchg(1024,1)' 'axchg(0,2147483648)' 'axchg(0,-2147483649)' \
    'acas(0,2147483648,0)' 'acas(0,-2147483649,0)' 'acas(0,1234,2147483648)' \
    'acas(0,1234,-2147483649)' 'acas(0,0,2147483648)' 'acas(1024,0,1)'; do
    check_invalid "$expr"
done
for expr in 'aload(0)' 'astore(0,1)' 'axchg(0,1)' 'acas(0,0,1)'; do
    printf 'fn main(n)\n    %s\n' "$expr" | "$ic" > "$work/reject"
    chmod 700 "$work/reject"; status=0
    timeout 10 "$work/reject" </dev/null > "$work/out" 2> "$work/error" || status=$?
    test "$status" = 2
    test ! -s "$work/out"
done
if [[ $# == 2 ]]; then
    portable=$2
    case $portable in /*) ;; *) portable=$PWD/$portable;; esac
    for expr in 'aload(0)' 'astore(0,1)' 'axchg(0,1)' 'acas(0,0,1)'; do
        status=0
        printf 'fn main(n)\n    %s\n' "$expr" | "$portable" > "$work/rejected" 2> "$work/error" || status=$?
        test "$status" = 2
        test ! -s "$work/rejected"
        grep -Eq '^Insi E[0-9]+ at byte [0-9]+:' "$work/error"
    done
fi
printf '%s\n' 'PASS: checked signed i32 atomic operations, 12 real concurrent runs, mapping immutability on rejection, unavailable portable capability.'
