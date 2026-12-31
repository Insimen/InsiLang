#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
root=$(cd -- "$here/../.." && pwd -P)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
case $# in
    1) compiler=("$1");;
    2) compiler=("$1" "$2");;
    *) exit 2;;
esac
for test in csv-read csv-write csv-guards; do
    cat "$root/stdlib/native/io.insi" "$root/stdlib/native/csv.insi" "$here/$test.insi" | "${compiler[@]}" > "$work/$test"
    chmod 700 "$work/$test"
done
if [ "$#" -eq 1 ]; then
    printf 'xx"a,b",c\n\0' | "$work/csv-guards" | cmp - <(printf 'ZZa,bZZZZZZZ')
    python3 "$here/test-csv-oracle.py" "$work/csv-read" "$work/csv-write"
else
    printf 'xx"a,b",c\n\0' | "$1" "$work/csv-guards" | cmp - <(printf 'ZZa,bZZZZZZZ')
    python3 "$here/test-csv-oracle.py" "$1" "$work/csv-read" "$work/csv-write"
fi
