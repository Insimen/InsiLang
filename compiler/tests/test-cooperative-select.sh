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
{
    cat "$root/stdlib/native/"{io,binary}.insi "$root/stdlib/compute/"{cooperative,cooperative-results,cooperative-select}.insi
    sed '/^fn main(n)/,$d' "$here/cooperative-results-driver.insi"
    cat "$here/cooperative-select-driver.insi"
} | "${compiler[@]}" > "$work/driver"
cat "$root/stdlib/native/io.insi" "$root/stdlib/compute/"{cooperative,cooperative-results,cooperative-select}.insi "$here/cooperative-select-guards.insi" | "${compiler[@]}" > "$work/guards"
chmod 700 "$work/driver" "$work/guards"
if [[ -n $runner ]]; then
    "$runner" "$work/guards" </dev/null | cmp - <(printf A)
    bash "$here/test-cooperative.sh" --replay "$here/cooperative-fixtures/cooperative-select.cases" 22277 26 scheduler/mailbox/selector "$runner" "$work/driver"
else
    "$work/guards" </dev/null | cmp - <(printf A)
    bash "$here/test-cooperative.sh" --replay "$here/cooperative-fixtures/cooperative-select.cases" 22277 26 scheduler/mailbox/selector "$work/driver"
fi
# Optional mixed selector in a separate module/marker. Keep the ordinary
# selector's dependency list and corpus above unchanged.
{
    cat "$root/stdlib/native/"{io,binary}.insi "$root/stdlib/compute/"{cooperative,cooperative-results,cooperative-select,cooperative-channel,cooperative-mixed-select}.insi
    sed '/^fn main(n)/,$d' "$here/cooperative-results-driver.insi"
    sed '/^fn main(n)/,$d' "$here/cooperative-channel-driver.insi"
    cat "$here/cooperative-mixed-select-driver.insi"
} | "${compiler[@]}" > "$work/mixed-driver"
cat "$root/stdlib/native/io.insi" "$root/stdlib/compute/"{cooperative,cooperative-results,cooperative-select,cooperative-channel,cooperative-mixed-select}.insi "$here/cooperative-mixed-select-guards.insi" | "${compiler[@]}" > "$work/mixed-guards"
chmod 700 "$work/mixed-driver" "$work/mixed-guards"
if [[ -n $runner ]]; then
    "$runner" "$work/mixed-guards" </dev/null | cmp - <(printf A)
    bash "$here/test-cooperative.sh" --replay "$here/cooperative-fixtures/cooperative-mixed-select.cases" 2291 4 mixed-readiness "$runner" "$work/mixed-driver"
else
    "$work/mixed-guards" </dev/null | cmp - <(printf A)
    bash "$here/test-cooperative.sh" --replay "$here/cooperative-fixtures/cooperative-mixed-select.cases" 2291 4 mixed-readiness "$work/mixed-driver"
fi
