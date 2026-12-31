#!/usr/bin/env bash
# Direct Linux x86-64 bounded fan-in test; compiler must be verified.
set -euo pipefail
export LC_ALL=C
umask 077
[[ $# == 1 ]] || { echo 'usage: test-fanin.sh VERIFIED_SERVER_COMPILER' >&2; exit 2; }
ic=$1
case $ic in /*) ;; *) ic=$PWD/$ic;; esac
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
root=$(cd -- "$here/../../.." && pwd -P)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
for test in sequential boundary stress cancel-live cancel-close invalid; do
    cat "$root/stdlib/compute/channel.insi" "$root/stdlib/compute/fanin.insi" "$here/fanin-$test.insi" | "$ic" > "$work/$test"
    chmod 700 "$work/$test"
done
timeout 10 "$work/sequential" </dev/null | cmp - <(printf A)
timeout 10 "$work/boundary" </dev/null | cmp - <(printf A)
for i in $(seq 1 8); do
    for test in stress cancel-live cancel-close; do
        timeout 20 "$work/$test" </dev/null | cmp - <(printf A)
    done
done
for n in $(seq 1 18); do
    status=0
    head -c "$n" /dev/zero | timeout 10 "$work/invalid" > "$work/out" 2> "$work/error" || status=$?
    test "$status" = 2
    test ! -s "$work/out"
done
# Extent check and all lane header preflight must precede any mutation.
# The second initialization has a deliberately nonzero last lane header.
dd if=/dev/zero of="$work/original" bs=4096 count=1 status=none
for test in extent dirty; do
    cp "$work/original" "$work/copy"
    if [[ $test == extent ]]; then
        printf 'fn main(n)\n    let mapped=mapf(0,1)\n    fanin_init(1005,3,1)\n' > "$work/map.insi"
    else
        printf '\001' | dd of="$work/copy" bs=1 seek=68 conv=notrunc status=none
        printf 'fn main(n)\n    let mapped=mapf(0,1)\n    fanin_init(1,3,1)\n' > "$work/map.insi"
    fi
    cp "$work/copy" "$work/expected"
    cat "$root/stdlib/compute/channel.insi" "$root/stdlib/compute/fanin.insi" "$work/map.insi" | "$ic" > "$work/map"
    chmod 700 "$work/map"; status=0
    timeout 10 "$work/map" 3<>"$work/copy" </dev/null > "$work/out" 2> "$work/error" || status=$?
    test "$status" = 2
    test ! -s "$work/out"
    cmp "$work/copy" "$work/expected"
done
printf '%s\n' 'PASS: fan-in fairness, per-producer FIFO, bounded backpressure, cooperative cancellation, close races, refusal and mapped header integrity.'
