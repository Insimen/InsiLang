#!/usr/bin/env bash
# Native or WASI synthetic QA; no network or external service.
set -euo pipefail
export LC_ALL=C NODE_NO_WARNINGS=1
umask 077
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd -P)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
case $# in
    1) compiler=("$1"); runner=;;
    2) compiler=("$1" "$2"); runner=$1;;
    *) exit 2;;
esac
cat "$root/stdlib/native/io.insi" "$root/stdlib/native/utf8.insi" "$root/stdlib/native/utf8_text.insi" \
    "$root/stdlib/json/parse.insi" "$root/stdlib/json/query.insi" "$root/examples/web/cart/cart.insi" |
    "${compiler[@]}" > "$work/cart"
chmod 700 "$work/cart"
app="$root/examples/web/cart"
if base64 -d </dev/null >/dev/null 2>&1; then decoder=-d; else decoder=-D; fi
command=("$work/cart")
if [[ -n $runner ]]; then command=("$runner" "$work/cart"); fi
accepted=0 refused=0 session=0
while IFS='|' read -r kind input expected extra; do
    [[ -z $extra ]] || exit 2
    printf '%s' "$input" | base64 "$decoder" > "$work/input"
    printf '%s' "$expected" | base64 "$decoder" > "$work/expected"
    status=0
    "${command[@]}" < "$work/input" > "$work/output" 2> "$work/stderr" || status=$?
    case "$kind" in
        ok|session)
            [[ $status -eq 0 && ! -s $work/stderr ]]
            cmp "$work/output" "$work/expected"
            accepted=$((accepted + 1))
            if [[ $kind == session ]]; then
                cmp "$work/input" "$app/session.json"
                grep -Fqx "$(cat "$work/expected")" "$app/README.md"
                session=$((session + 1))
            fi;;
        reject)
            [[ $status -eq 2 && ! -s $work/output && -s $work/stderr && ! -s $work/expected ]]
            refused=$((refused + 1));;
        *) exit 2;;
    esac
done < "$app/fixtures/journal.cases"
[[ $accepted -eq 19 && $refused -eq 29 && $session -eq 1 ]]
printf '%s\n' 'PASS: offline cart exact reconciled totals, sorted rows, 128-operation and 16 KiB bounds, stock extrema, independent journal oracle, refusal without output.'
