#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C NODE_NO_WARNINGS=1
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
root=$(cd -- "$here/../.." && pwd -P)
work=$(mktemp -d "${TMPDIR:-/tmp}/insi-upgrade.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
case $# in
    1) compiler=("$1"); runner='';;
    2) compiler=("$1" "$2"); runner=$1;;
    *) exit 2;;
esac
run() {
    if [[ -n $runner ]]; then "$runner" "$1"; else "$1"; fi
}
for test in websocket-upgrade websocket-upgrade-no-policy websocket-upgrade-guards websocket-upgrade-bounds; do
    cat "$root/stdlib/native/io.insi" "$root/stdlib/web/"{views,request,websocket-handshake,websocket-upgrade}.insi "$here/$test.insi" | "${compiler[@]}" > "$work/$test"
    chmod 700 "$work/$test"
done
printf 'GET /chat?room=1 HTTP/1.1\r\nHost: server.example.com\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nOrigin: https://example.com\r\nSec-WebSocket-Protocol: chat\r\nSec-WebSocket-Version: 13\r\n\r\n' | run "$work/websocket-upgrade" | cmp - <(printf '%s' 's3pPLMBiTxaQ9kYGzzhZRbK+xOo=')
printf 'GET /chat?room=1 HTTP/1.1\r\nHost: server.example.com\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nOrigin: https://example.com\r\nSec-WebSocket-Protocol: chat\r\nSec-WebSocket-Version: 13\r\n\r\n' | run "$work/websocket-upgrade-bounds" | cmp - <(printf '%029d' 0 | tr 0 Z)
printf 'GET / HTTP/1.1\r\nHost: wrong\r\n\r\n' | run "$work/websocket-upgrade-guards" | cmp - <(printf '%029d' 0 | tr 0 Z)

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
gzip -dc "$here/websocket-upgrade-oracle-fixtures.tsv.gz" > "$work/cases"
batches=0 accepted=0 rejected=0
while IFS=$'\t' read -r target cases status input output diagnostic extra; do
    [[ -z $extra && ( $target == websocket-upgrade || $target == websocket-upgrade-no-policy ) && $cases == 1 && ( $status == 0 || $status == 2 ) ]]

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
[[ $batches == 479 && $accepted == 59 && $rejected == 420 ]]
printf '%s\n' "PASS: $accepted exact opening accept values and $rejected fail-closed request refusals."

# Independent immutable response-prefix framing; the opening request oracle
# above remains unchanged. Inert transcripts include every relevant prefix,
# signed arguments, bounded raw input, and expected metadata/status records.
for test in response-frame-driver response-frame-raw response-frame-guards; do
    {
        cat "$root/stdlib/native/io.insi"
        if [[ $test == response-frame-driver ]]; then cat "$root/stdlib/native/binary.insi"; fi
        cat "$root/stdlib/web/"{views,response-frame}.insi "$here/$test.insi"
    } | "${compiler[@]}" > "$work/$test"
    chmod 700 "$work/$test"
done
printf 'HTTP/1.1 200 OK\r\nContent-Length: 3\r\n\r\nabcnext' | run "$work/response-frame-guards" | cmp - <(printf A)
transcripts=0 observations=0
while IFS='|' read -r index kind count input output extra; do
    [[ -z $extra && $index == "$((transcripts+1))" && $count =~ ^[1-9][0-9]{0,3}$ ]]
    case "$kind" in
        D) test=response-frame-driver;;
        R) test=response-frame-raw;;
        *) exit 1;;
    esac
    decode_field "$input" > "$work/input"
    decode_field "$output" > "$work/expected-out"
    [[ $(wc -l < "$work/expected-out") -eq $count ]]
    rc=0
    run "$work/$test" < "$work/input" > "$work/actual-out" 2> "$work/actual-err" || rc=$?
    if [[ $rc != 0 || -s $work/actual-err ]] || ! cmp -s "$work/expected-out" "$work/actual-out"; then
        printf '%s\n' "Response-frame fixture $index ($kind) failed: status $rc." >&2
        exit 1
    fi
    transcripts=$((transcripts+1))
    observations=$((observations+count))
done < "$here/response-frame-fixtures.cases"
[[ $transcripts == 151 && $observations == 965 ]]
printf '%s\n' "PASS: $observations exact response-prefix observations in $transcripts transcripts."

# Additive strict chunked framing: replay the earlier fixed/EOF corpus
# against the extended API and the new independent chunked conformance data.
# The old opening and fixed response checks above remain unchanged.
for test in chunk-frame-driver chunk-frame-raw chunk-frame-guards; do
    {
        cat "$root/stdlib/native/io.insi"
        if [[ $test == chunk-frame-driver ]]; then cat "$root/stdlib/native/binary.insi"; fi
        cat "$root/stdlib/web/"{views,response-frame,response-chunked-frame}.insi "$here/$test.insi"
    } | "${compiler[@]}" > "$work/$test"
    chmod 700 "$work/$test"
done
printf 'HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n3\r\nabc\r\n0\r\n\r\nnext' | run "$work/chunk-frame-guards" | cmp - <(printf A)
transcripts=0 observations=0
while IFS='|' read -r index kind count input output extra; do
    [[ -z $extra && $index == "$((transcripts+1))" && $count =~ ^[1-9][0-9]{0,3}$ ]]
    case "$kind" in
        D) test=chunk-frame-driver;;
        R) test=chunk-frame-raw;;
        *) exit 1;;
    esac
    decode_field "$input" > "$work/input"
    decode_field "$output" > "$work/expected-out"
    [[ $(wc -l < "$work/expected-out") -eq $count ]]
    rc=0
    run "$work/$test" < "$work/input" > "$work/actual-out" 2> "$work/actual-err" || rc=$?
    if [[ $rc != 0 || -s $work/actual-err ]] || ! cmp -s "$work/expected-out" "$work/actual-out"; then
        printf '%s\n' "Chunk-frame fixture $index ($kind) failed: status $rc." >&2
        exit 1
    fi
    transcripts=$((transcripts+1))
    observations=$((observations+count))
done < "$here/chunk-frame-fixtures.cases"
[[ $transcripts == 381 && $observations == 4747 ]]
printf '%s\n' "PASS: $observations exact extended response-prefix observations in $transcripts transcripts."

# Explicit final API responses: an additive status-aware, fixed-length
# parser independent of the earlier GET/EOF and chunked contracts.
for test in api-response-frame-driver api-response-frame-raw api-response-frame-guards; do
    {
        cat "$root/stdlib/native/io.insi"
        if [[ $test == api-response-frame-driver ]]; then cat "$root/stdlib/native/binary.insi"; fi
        cat "$root/stdlib/web/"{views,response-frame,api-response-frame}.insi "$here/$test.insi"
    } | "${compiler[@]}" > "$work/$test"
    chmod 700 "$work/$test"
done
printf 'HTTP/1.1 404 Missing\r\nContent-Length: 3\r\n\r\nabcnext' | run "$work/api-response-frame-guards" | cmp - <(printf A)
transcripts=0 observations=0
while IFS='|' read -r index kind count input output extra; do
    [[ -z $extra && $index == "$((transcripts+1))" && $count =~ ^[1-9][0-9]{0,3}$ ]]
    case "$kind" in
        D) test=api-response-frame-driver;;
        R) test=api-response-frame-raw;;
        *) exit 1;;
    esac
    decode_field "$input" > "$work/input"
    decode_field "$output" > "$work/expected-out"
    [[ $(wc -l < "$work/expected-out") -eq $count ]]
    rc=0
    run "$work/$test" < "$work/input" > "$work/actual-out" 2> "$work/actual-err" || rc=$?
    if [[ $rc != 0 || -s $work/actual-err ]] || ! cmp -s "$work/expected-out" "$work/actual-out"; then
        printf '%s\n' "API response frame fixture $index ($kind) failed: status $rc." >&2
        exit 1
    fi
    transcripts=$((transcripts+1))
    observations=$((observations+count))
done < "$here/api-response-frame-fixtures.cases"
[[ $transcripts == 100 && $observations == 342 ]]
printf '%s\n' "PASS: $observations exact API final response observations in $transcripts transcripts."
