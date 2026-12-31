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
for test in cooperative-timer-driver cooperative-timer-guards; do
    cat "$root/stdlib/native/"{io,binary}.insi "$root/stdlib/compute/"{cooperative,cooperative-timer}.insi "$here/$test.insi" | "${compiler[@]}" > "$work/$test"
    chmod 700 "$work/$test"
done
if [[ -n $runner ]]; then
    "$runner" "$work/cooperative-timer-guards" </dev/null | cmp - <(printf A)
    if [[ ${INSI_TEST_WASI_BATCH:-0} == 1 ]] && command -v node >/dev/null 2>&1; then
        python3 "$here/test-cooperative-timer-oracle.py" --in-process-wasi "$runner" "$work/cooperative-timer-driver"
    else
        python3 "$here/test-cooperative-timer-oracle.py" "$runner" "$work/cooperative-timer-driver"
    fi
else
    "$work/cooperative-timer-guards" </dev/null | cmp - <(printf A)
    python3 "$here/test-cooperative-timer-oracle.py" "$work/cooperative-timer-driver"
fi
