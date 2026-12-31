#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C NODE_NO_WARNINGS=1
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
if [[ -n $runner ]]; then
    bash "$here/test-cooperative.sh" --replay "$here/cooperative-fixtures/cooperative-results.cases" 32546 32 scheduler/result "$runner" "$work/cooperative-results-driver"
else
    bash "$here/test-cooperative.sh" --replay "$here/cooperative-fixtures/cooperative-results.cases" 32546 32 scheduler/result "$work/cooperative-results-driver"
fi
