#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
root=$(cd -- "$here/../.." && pwd -P)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
case $# in
    1) compiler=("$1"); runner=;;
    2) compiler=("$1" "$2"); runner=$1;;
    *) exit 2;;
esac
cat "$root/stdlib/native/"{io,binary}.insi "$root/stdlib/analytics/stream-stats.insi" "$here/stream-stats.insi" | "${compiler[@]}" > "$work/test"
chmod 700 "$work/test"
if [[ -n $runner ]]; then
    python3 "$here/test-stream-stats-oracle.py" "$runner" "$work/test"
else
    python3 "$here/test-stream-stats-oracle.py" "$work/test"
fi
cat "$root/stdlib/native/io.insi" "$root/stdlib/analytics/stream-stats.insi" "$here/stream-stats-edges.insi" | "${compiler[@]}" > "$work/edges"
chmod 700 "$work/edges"
if [[ -n $runner ]]; then
    "$runner" "$work/edges" </dev/null | cmp - <(printf A)
else
    "$work/edges" </dev/null | cmp - <(printf A)
fi
printf 'PASS: final scratch reservation and structurally invalid state refusal\n'
