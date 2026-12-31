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
cat "$root/stdlib/native/"{io,binary}.insi "$root/stdlib/analytics/topk.insi" "$here/topk.insi" | "${compiler[@]}" > "$work/test"
chmod 700 "$work/test"
python3 "$here/test-topk-oracle.py" "${runner[@]}" "$work/test"
cat "$root/stdlib/native/io.insi" "$root/stdlib/analytics/topk.insi" "$here/topk-edges.insi" | "${compiler[@]}" > "$work/edges"
chmod 700 "$work/edges"
"${runner[@]}" "$work/edges" </dev/null | cmp - <(printf A)
printf 'PASS: first/last scratch reservations, empty range and invalid reservations\n'
