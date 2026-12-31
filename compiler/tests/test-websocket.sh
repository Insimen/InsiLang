#!/usr/bin/env bash
# Structural and message conformance: native host or explicit WASI runner.
set -euo pipefail
export LC_ALL=C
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
if command -v python3 >/dev/null 2>&1; then
    cat "${sources[@]}" "$here/websocket-oracle-driver.insi" | "${compiler[@]}" > "$work/oracle"
    chmod 700 "$work/oracle"
    if [[ -n $runner ]]; then
        batch=()
        if [[ ${INSI_TEST_WASI_BATCH:-0} == 1 ]] && command -v node >/dev/null 2>&1; then
            batch=(--in-process-wasi)
        fi
        python3 "$here/test-websocket-oracle.py" "${batch[@]}" "$runner" "$work/oracle"
    else
        python3 "$here/test-websocket-oracle.py" "$work/oracle"
    fi
else
    printf '%s\n' 'Independent WebSocket oracle not run: python3 unavailable.'
fi
