#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C NODE_NO_WARNINGS=1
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
    bash "$here/test-cooperative.sh" --replay "$here/cooperative-fixtures/cooperative-timer.cases" 21294 26 scheduler/timer "$runner" "$work/cooperative-timer-driver"
else
    "$work/cooperative-timer-guards" </dev/null | cmp - <(printf A)
    bash "$here/test-cooperative.sh" --replay "$here/cooperative-fixtures/cooperative-timer.cases" 21294 26 scheduler/timer "$work/cooperative-timer-driver"
fi
