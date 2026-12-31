#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
root=$(cd -- "$here/../.." && pwd -P)
work=$(mktemp -d "${TMPDIR:-/tmp}/insi-utc.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
case $# in
    1) compiler=("$1"); runner=;;
    2) compiler=("$1" "$2"); runner=$1;;
    *) exit 2;;
esac
cat "$root/stdlib/native/"{io,binary,calendar,utc}.insi "$here/utc-oracle-driver.insi" | "${compiler[@]}" > "$work/utc"
chmod 700 "$work/utc"
run() {
    if [[ -n $runner ]]; then "$runner" "$work/utc"; else "$work/utc"; fi
}
printf '%s' 'T1969-12-31T23:59:59Z' | run | cmp - <(printf '%s\n' -1 '1969,12,31,23,59,59' '1969-12-31T23:59:59Z' '1969-12-31T23:59:59Z')
if [[ -z $runner ]]; then
    python3 "$here/test-utc-oracle.py" "$work/utc"
elif [[ ${INSI_TEST_WASI_BATCH:-0} == 1 ]] && command -v node >/dev/null 2>&1; then
    python3 "$here/test-utc-oracle.py" --in-process-wasi "$runner" "$work/utc"
else
    python3 "$here/test-utc-oracle.py" "$runner" "$work/utc"
fi
