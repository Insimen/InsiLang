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
cat "$root/stdlib/native/"{io,binary}.insi "$root/stdlib/compute/"{cooperative,cooperative-group}.insi "$here/cooperative-group-driver.insi" | "${compiler[@]}" > "$work/driver"
cat "$root/stdlib/native/io.insi" "$root/stdlib/compute/"{cooperative,cooperative-results,cooperative-group}.insi "$here/cooperative-group-guards.insi" | "${compiler[@]}" > "$work/guards"
cat "$root/stdlib/native/io.insi" "$root/stdlib/compute/"{cooperative,cooperative-results,cooperative-group}.insi "$here/cooperative-group-cancel-guards.insi" | "${compiler[@]}" > "$work/cancel-guards"
chmod 700 "$work/driver" "$work/guards" "$work/cancel-guards"
if [[ -n $runner ]]; then
    "$runner" "$work/guards" </dev/null | cmp - <(printf A)
    "$runner" "$work/cancel-guards" </dev/null | cmp - <(printf A)
    bash "$here/test-cooperative.sh" --replay "$here/cooperative-fixtures/cooperative-group.cases" 21145 26 scheduler/group "$runner" "$work/driver"
    bash "$here/test-cooperative.sh" --replay "$here/cooperative-fixtures/cooperative-group-cancel.cases" 3455 25 scheduler/group-cancel "$runner" "$work/driver"
else
    "$work/guards" </dev/null | cmp - <(printf A)
    "$work/cancel-guards" </dev/null | cmp - <(printf A)
    bash "$here/test-cooperative.sh" --replay "$here/cooperative-fixtures/cooperative-group.cases" 21145 26 scheduler/group "$work/driver"
    bash "$here/test-cooperative.sh" --replay "$here/cooperative-fixtures/cooperative-group-cancel.cases" 3455 25 scheduler/group-cancel "$work/driver"
fi
