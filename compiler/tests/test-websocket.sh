#!/usr/bin/env bash
# Structural and message conformance: native host or explicit WASI runner.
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
sources=("$root/stdlib/native/io.insi" "$root/stdlib/native/utf8.insi" "$root/stdlib/web/websocket.insi")
cat "${sources[@]}" "$here/websocket-frames.insi" | "${compiler[@]}" > "$work/frame"
chmod 700 "$work/frame"
printf '\201\202\001\002\003\004\111\153\001\001\342\211\001\041\200\002\202\254\201\001\342\200\001\101\210\005\003\350\342\202\254\210\002\003\355\210\003\003\350\300\210\001\000\210\000\002\001\377\200\001\377' | run "$work/frame" | cmp - <(printf A)
for expr in 'ws_payload_byte(data,0,ws_frame(data,0,65536,0),-1)' \
    'ws_payload_byte(data,0,ws_frame(data,0,65536,0),1)' \
    'ws_payload_byte(data,0,99999999,0)' 'ws_payload_byte(data,0,0,0)'; do
    printf 'fn main(n)\n    let data=bytes(0,n)\n    %s\n' "$expr" > "$work/reject.insi"
    cat "${sources[@]}" "$work/reject.insi" | "${compiler[@]}" > "$work/reject"
    chmod 700 "$work/reject"; status=0
    printf '\202\001A' | run "$work/reject" > "$work/out" 2> "$work/error" || status=$?
    test "$status" = 2
    test ! -s "$work/out"
done
printf '%s\n' 'PASS: bounded WebSocket framing, fragmented UTF-8, control interleave, close reasons, invalid metadata and payload indices.'
cat "${sources[@]}" "$here/websocket-oracle-driver.insi" | "${compiler[@]}" > "$work/oracle"
chmod 700 "$work/oracle"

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
gzip -dc "$here/websocket-oracle-fixtures.tsv.gz" > "$work/cases"
batches=0 checked=0
while IFS=$'\t' read -r target cases status input output diagnostic extra; do
    [[ -z $extra && $target == oracle && $status == 0 && $cases =~ ^[1-9][0-9]{0,2}$ ]]
    ((cases <= 128))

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

    [[ $(wc -l < "$work/expected-out") -eq $cases ]]
    checked=$((checked+cases))
done < "$work/cases"
[[ $batches == 36 && $checked == 2833 ]]
printf '%s\n' "PASS: $checked deterministic independent frame cases."
