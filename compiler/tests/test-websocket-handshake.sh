#!/usr/bin/env bash
# Local protocol conformance; no socket, TLS or network connection.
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
run() {
    if [[ -n $runner ]]; then "$runner" "$1"; else "$1"; fi
}
source="$root/stdlib/web/websocket-handshake.insi"
for test in websocket-handshake websocket-handshake-guards; do
    cat "$source" "$here/$test.insi" | "${compiler[@]}" > "$work/$test"
    chmod 700 "$work/$test"
done
printf '%s' 'dGhlIHNhbXBsZSBub25jZQ==' | run "$work/websocket-handshake" | cmp - <(printf '%s' 's3pPLMBiTxaQ9kYGzzhZRbK+xOo=')
run "$work/websocket-handshake-guards" </dev/null | cmp - <(printf '%s' 'As3pPLMBiTxaQ9kYGzzhZRbK+xOo=Z')
printf '%s' 'x' | run "$work/websocket-handshake-guards" | cmp - <(printf '%s' 'A')
for bad in '' 'dGhlIHNhbXBsZSBub25jZR==' 'dGhlIHNhbXBsZSBub25jZQ=A' 'dGhlIHNhbXBsZSBub25jZQ='; do
    status=0
    printf '%s' "$bad" | run "$work/websocket-handshake" > "$work/out" 2> "$work/error" || status=$?
    test "$status" = 2
    test ! -s "$work/out"
done
printf '%s\n' 'PASS: WebSocket RFC example, caller guards and no malformed output.'

# Inert gzip-compressed TSV: target, cases, exit status, base64 input,
# stdout and stderr. '-' represents empty bytes. Expected results come
# from independent local RFC conformance models, not driver output.
decode_flag=--decode
if ! printf '%s' 'QQ==' | base64 "$decode_flag" >/dev/null 2>&1; then
    decode_flag=-D
fi
decode_field() {
    if [[ $1 != - ]]; then printf '%s' "$1" | base64 "$decode_flag"; fi
}
gzip -dc "$here/websocket-handshake-oracle-fixtures.tsv.gz" > "$work/cases"
batches=0 accepted=0 rejected=0
while IFS=$'\t' read -r target cases status input output diagnostic extra; do
    [[ -z $extra && $target == websocket-handshake && $cases == 1 && ( $status == 0 || $status == 2 ) ]]

    decode_field "$input" > "$work/input"
    decode_field "$output" > "$work/expected-out"
    decode_field "$diagnostic" > "$work/expected-err"
    rc=0
    run "$work/$target" < "$work/input" > "$work/actual-out" 2> "$work/actual-err" || rc=$?
    if [[ $rc != "$status" ]] || ! cmp -s "$work/expected-out" "$work/actual-out" || ! cmp -s "$work/expected-err" "$work/actual-err"; then
        printf '%s\n' "Fixture $((batches+1)) ($target) failed: expected status $status, got $rc." >&2
        exit 1
    fi
    batches=$((batches+1))

    if [[ $status == 0 ]]; then accepted=$((accepted+1)); else rejected=$((rejected+1)); fi
done < "$work/cases"
[[ $batches == 584 && $accepted == 262 && $rejected == 322 ]]
printf '%s\n' "PASS: $accepted exact SHA-1/Base64 responses and $rejected malformed canonical-key refusals."
