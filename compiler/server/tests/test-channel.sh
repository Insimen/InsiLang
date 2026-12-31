#!/usr/bin/env bash
# Direct Linux x86-64 test for bounded worker channels.
set -euo pipefail
export LC_ALL=C
umask 077
[[ $# == 1 ]] || { echo 'usage: test-channel.sh VERIFIED_SERVER_COMPILER' >&2; exit 2; }
ic=$1
case $ic in /*) ;; *) ic=$PWD/$ic;; esac
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
root=$(cd -- "$here/../../.." && pwd -P)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
for test in sequential max stress cancel-race cancel-live invalid; do
    cat "$root/stdlib/compute/channel.insi" "$here/channel-$test.insi" | "$ic" > "$work/$test"
    chmod 700 "$work/$test"
done
for test in sequential max; do
    timeout 15 "$work/$test" </dev/null | cmp - <(printf A)
done
for i in $(seq 1 12); do
    for test in stress cancel-race cancel-live; do
        timeout 15 "$work/$test" </dev/null | cmp - <(printf A)
    done
done
for n in $(seq 1 10); do
    status=0
    head -c "$n" /dev/zero | timeout 10 "$work/invalid" > "$work/out" 2> "$work/error" || status=$?
    test "$status" = 2
    test ! -s "$work/out"
done
# Full extent is checked before a header is initialized. Keep its four
# lanes in-range, but deliberately put the last payload beyond the file.
printf 'fn main(n)\n    let mapped=mapf(0,1)\n    channel_init(1020,1)\n' > "$work/extent.insi"
cat "$root/stdlib/compute/channel.insi" "$work/extent.insi" | "$ic" > "$work/extent"
chmod 700 "$work/extent"
dd if=/dev/zero of="$work/original" bs=4096 count=1 status=none
cp "$work/original" "$work/copy"
status=0
timeout 10 "$work/extent" 3<>"$work/copy" </dev/null > "$work/out" 2> "$work/error" || status=$?
test "$status" = 2
test ! -s "$work/out"
cmp "$work/copy" "$work/original"
printf '%s\n' 'PASS: capacity limits, exact FIFO, backpressure, drain, live cancellation and close races, refusal and mapped region integrity.'
