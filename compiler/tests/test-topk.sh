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
cat "$root/stdlib/native/"{io,binary}.insi "$root/stdlib/analytics/topk.insi" "$here/topk.insi" | "${compiler[@]}" > "$work/test"
chmod 700 "$work/test"

# Fixed independent reference data: named program and gzip/base64-encoded
# input bytes and exact expected stdout, one isolated invocation per row.
# base64, gzip, cmp and wc only transport/compare bytes; the guest is InsiLang.
if printf '' | base64 -d >/dev/null 2>&1; then decode=-d; else decode=-D; fi
batches=0
rows=0
while IFS=$'\t' read -r program payload expected; do
    batches=$((batches+1))
    if [[ $program != test ]]; then
        printf 'Invalid fixture target at batch %s\n' "$batches" >&2
        exit 2
    fi
    printf '%s' "$payload" | base64 "$decode" | gzip -dc > "$work/input"
    printf '%s' "$expected" | base64 "$decode" | gzip -dc > "$work/expected"
    if [[ -n $runner ]]; then
        "$runner" "$work/$program" < "$work/input" > "$work/actual" 2> "$work/stderr"
    else
        "$work/$program" < "$work/input" > "$work/actual" 2> "$work/stderr"
    fi
    if [[ -s "$work/stderr" ]] || ! cmp -s "$work/actual" "$work/expected"; then
        printf 'Fixture comparison failed at batch %s\n' "$batches" >&2
        exit 1
    fi
    lines=$(wc -l < "$work/expected")
    rows=$((rows+lines))
done < "$here/topk-fixtures.records"
[[ $batches -eq 178 && $rows -eq 4270 ]]
printf '%s\n' 'PASS: 4270 exact rank cases (4258 admitted, 12 refused), all 256 output slots and adjacent guards checked'
cat "$root/stdlib/native/io.insi" "$root/stdlib/analytics/topk.insi" "$here/topk-edges.insi" | "${compiler[@]}" > "$work/edges"
chmod 700 "$work/edges"
if [[ -n $runner ]]; then
    "$runner" "$work/edges" </dev/null | cmp - <(printf A)
else
    "$work/edges" </dev/null | cmp - <(printf A)
fi
printf 'PASS: first/last scratch reservations, empty range and invalid reservations\n'
