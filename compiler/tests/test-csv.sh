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
for test in csv-read csv-write csv-guards; do
    cat "$root/stdlib/native/io.insi" "$root/stdlib/native/csv.insi" "$here/$test.insi" | "${compiler[@]}" > "$work/$test"
    chmod 700 "$work/$test"
done
if [ "$#" -eq 1 ]; then
    printf 'xx"a,b",c\n\0' | "$work/csv-guards" | cmp - <(printf 'ZZa,bZZZZZZZ')
else
    printf 'xx"a,b",c\n\0' | "$1" "$work/csv-guards" | cmp - <(printf 'ZZa,bZZZZZZZ')
fi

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
gzip -dc "$here/csv-oracle-fixtures.tsv.gz" > "$work/cases"
checked=0 good=0 bad=0 encoded=0 bad_encoded=0
while IFS=$'\t' read -r target status input output diagnostic extra; do
    [[ -z $extra && ( $target == csv-read || $target == csv-write ) && ( $status == 0 || $status == 2 ) ]]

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

    case "$target:$status" in
        csv-read:0) good=$((good+1));;
        csv-read:2) bad=$((bad+1));;
        csv-write:0) encoded=$((encoded+1));;
        csv-write:2) bad_encoded=$((bad_encoded+1));;
    esac
done < "$work/cases"
[[ $checked == 125 && $good == 49 && $bad == 36 && $encoded == 36 && $bad_encoded == 4 ]]
printf '%s\n' "PASS: $good exact CSV table reads, $bad syntax/limit refusals, $encoded exact field writes, $bad_encoded write refusals."
