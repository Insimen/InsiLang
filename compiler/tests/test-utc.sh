#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C NODE_NO_WARNINGS=1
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

# Inert gzip-compressed TSV: target, exit status, base64 input, stdout, stderr.
# '-' represents empty bytes. Expected outputs come from the independent
# reference model; each compiled InsiLang driver must match every byte.
decode_flag=--decode
if ! printf '%s' 'QQ==' | base64 "$decode_flag" >/dev/null 2>&1; then
    decode_flag=-D
fi
decode_field() {
    if [[ $1 != - ]]; then printf '%s' "$1" | base64 "$decode_flag"; fi
}
gzip -dc "$here/utc-oracle-fixtures.tsv.gz" > "$work/cases"
checked=0
while IFS=$'\t' read -r target status input output diagnostic extra; do
    [[ -z $extra && $target == utc && ( $status == 0 || $status == 2 ) ]]

    decode_field "$input" > "$work/input"
    decode_field "$output" > "$work/expected-out"
    decode_field "$diagnostic" > "$work/expected-err"
    rc=0
    if [[ -n $runner ]]; then
        "$runner" "$work/$target" < "$work/input" > "$work/actual-out" 2> "$work/actual-err" || rc=$?
    else
        "$work/$target" < "$work/input" > "$work/actual-out" 2> "$work/actual-err" || rc=$?
    fi
    if [[ $rc != "$status" ]] || ! cmp -s "$work/expected-out" "$work/actual-out" || ! cmp -s "$work/expected-err" "$work/actual-err"; then
        printf '%s\n' "Fixture $((checked+1)) ($target) failed: expected status $status, got $rc." >&2
        exit 1
    fi
    checked=$((checked+1))
done < "$work/cases"
[[ $checked == 800 ]]
printf '%s\n' "PASS: $checked independent UTC conversion, strict text, signed arithmetic and writer guard cases."
