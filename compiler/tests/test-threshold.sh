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
for test in threshold-byte threshold-int threshold-max threshold-byte-all threshold-guards; do
    cat "$root/stdlib/native/"{io,binary}.insi "$root/stdlib/analytics/threshold.insi" "$here/$test.insi" | "${compiler[@]}" > "$work/$test"
    chmod 700 "$work/$test"
done

if [[ -n $runner ]]; then
    printf abc | "$runner" "$work/threshold-guards" | cmp - <(printf A)
else
    printf abc | "$work/threshold-guards" | cmp - <(printf A)
fi

# Fixed independent reference data: named program and gzip/base64-encoded
# input bytes and exact expected stdout, one isolated invocation per row.
# base64, gzip, cmp and wc only transport/compare bytes; the guest is InsiLang.
if printf '' | base64 -d >/dev/null 2>&1; then decode=-d; else decode=-D; fi
batches=0
rows=0
while IFS=$'\t' read -r program payload expected; do
    batches=$((batches+1))
    case $program in
        threshold-byte|threshold-int|threshold-max|threshold-byte-all) ;;
        *) printf 'Invalid threshold fixture target at batch %s\n' "$batches" >&2; exit 2 ;;
    esac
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
done < "$here/threshold-fixtures.records"
[[ $batches -eq 122 && $rows -eq 633 ]]
printf '%s\n' 'PASS: 95 exact ranged summaries, 23 explicit refusals with unchanged results; 3 maximum inputs and 512 exhaustive byte-threshold summaries.'
