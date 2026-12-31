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
cat "$root/stdlib/native/"{io,binary}.insi "$root/stdlib/compute/"{cooperative,cooperative-group}.insi "$here/cooperative-group-driver.insi" | "${compiler[@]}" > "$work/driver"
cat "$root/stdlib/native/io.insi" "$root/stdlib/compute/"{cooperative,cooperative-results,cooperative-group}.insi "$here/cooperative-group-guards.insi" | "${compiler[@]}" > "$work/guards"
chmod 700 "$work/driver" "$work/guards"
"${runner[@]}" "$work/guards" </dev/null | cmp - <(printf A)
batch=()
if (( ${#runner[@]} )) && [[ ${INSI_TEST_WASI_BATCH:-0} == 1 ]] && command -v node >/dev/null 2>&1; then
    batch=(--in-process-wasi)
fi
python3 "$here/test-cooperative-group-oracle.py" "${batch[@]}" "${runner[@]}" "$work/driver"
