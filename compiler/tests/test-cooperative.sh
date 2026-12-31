#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
root=$(cd -- "$here/../.." && pwd -P)
work=$(mktemp -d "${TMPDIR:-/tmp}/insi-cooperative.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
case $# in
    1) compiler=("$1"); runner=;;
    2) compiler=("$1" "$2"); runner=$1;;
    *) exit 2;;
esac
for test in cooperative-oracle-driver cooperative-guards; do
    cat "$root/stdlib/native/"{io,binary}.insi "$root/stdlib/compute/cooperative.insi" "$here/$test.insi" | "${compiler[@]}" > "$work/$test"
    chmod 700 "$work/$test"
done
run() {
    if [[ -n $runner ]]; then "$runner" "$1"; else "$1"; fi
}
run "$work/cooperative-guards" </dev/null | cmp - <(printf A)
if [[ -z $runner ]]; then
    python3 "$here/test-cooperative-oracle.py" "$work/cooperative-oracle-driver"
elif [[ ${INSI_TEST_WASI_BATCH:-0} == 1 ]] && command -v node >/dev/null 2>&1; then
    python3 "$here/test-cooperative-oracle.py" --in-process-wasi "$runner" "$work/cooperative-oracle-driver"
else
    python3 "$here/test-cooperative-oracle.py" "$runner" "$work/cooperative-oracle-driver"
fi
