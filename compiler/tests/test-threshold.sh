#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
root=$(cd -- "$here/../.." && pwd -P)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
case $# in
    1) compiler=("$1"); runner=();;
    2) compiler=("$1" "$2"); runner=("$1");;
    *) exit 2;;
esac
for test in threshold-byte threshold-int threshold-max threshold-byte-all threshold-guards; do
    cat "$root/stdlib/native/"{io,binary}.insi "$root/stdlib/analytics/threshold.insi" "$here/$test.insi" | "${compiler[@]}" > "$work/$test"
    chmod 700 "$work/$test"
done
printf abc | "${runner[@]}" "$work/threshold-guards" | cmp - <(printf A)
python3 "$here/test-threshold-oracle.py" "${runner[@]}" "$work/threshold-byte" "$work/threshold-int" "$work/threshold-max" "$work/threshold-byte-all"
