#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
root=$(cd -- "$here/../.." && pwd -P)
work=$(mktemp -d "${TMPDIR:-/tmp}/insi-cooperative-results.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
case $# in
    1) compiler=("$1"); runner=;;
    2) compiler=("$1" "$2"); runner=$1;;
    *) exit 2;;
esac
for test in cooperative-results-driver cooperative-results-guards; do
    cat "$root/stdlib/native/"{io,binary}.insi "$root/stdlib/compute/"{cooperative,cooperative-results}.insi "$here/$test.insi" | "${compiler[@]}" > "$work/$test"
    chmod 700 "$work/$test"
done
run() {
    if [[ -n $runner ]]; then "$runner" "$1"; else "$1"; fi
}
run "$work/cooperative-results-guards" </dev/null | cmp - <(printf A)
if [[ -z $runner ]]; then
    python3 "$here/test-cooperative-results-oracle.py" "$work/cooperative-results-driver"
elif [[ ${INSI_TEST_WASI_BATCH:-0} == 1 ]] && command -v node >/dev/null 2>&1; then
    python3 "$here/test-cooperative-results-oracle.py" --in-process-wasi "$runner" "$work/cooperative-results-driver"
else
    python3 "$here/test-cooperative-results-oracle.py" "$runner" "$work/cooperative-results-driver"
fi
