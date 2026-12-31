#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
root=$(cd -- "$here/../.." && pwd -P)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
case $# in
    1) compiler=("$1"); runner=();;
    2) compiler=("$1" "$2"); runner=("$1");;
    *) exit 2;;
esac
for test in websocket-upgrade websocket-upgrade-no-policy websocket-upgrade-guards websocket-upgrade-bounds; do
    cat "$root/stdlib/native/io.insi" "$root/stdlib/web/"{views,request,websocket-handshake,websocket-upgrade}.insi "$here/$test.insi" | "${compiler[@]}" > "$work/$test"
    chmod 700 "$work/$test"
done
printf 'GET /chat?room=1 HTTP/1.1\r\nHost: server.example.com\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nOrigin: https://example.com\r\nSec-WebSocket-Protocol: chat\r\nSec-WebSocket-Version: 13\r\n\r\n' | "${runner[@]}" "$work/websocket-upgrade" | cmp - <(printf '%s' 's3pPLMBiTxaQ9kYGzzhZRbK+xOo=')
printf 'GET /chat?room=1 HTTP/1.1\r\nHost: server.example.com\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nOrigin: https://example.com\r\nSec-WebSocket-Protocol: chat\r\nSec-WebSocket-Version: 13\r\n\r\n' | "${runner[@]}" "$work/websocket-upgrade-bounds" | cmp - <(printf '%029d' 0 | tr 0 Z)
printf 'GET / HTTP/1.1\r\nHost: wrong\r\n\r\n' | "${runner[@]}" "$work/websocket-upgrade-guards" | cmp - <(printf '%029d' 0 | tr 0 Z)
batch=()
if (( ${#runner[@]} )) && [[ ${INSI_TEST_WASI_BATCH:-0} == 1 ]] && command -v node >/dev/null 2>&1; then
    batch=(--in-process-wasi)
fi
python3 "$here/test-websocket-upgrade-oracle.py" "${batch[@]}" "${runner[@]}" "$work/websocket-upgrade" "$work/websocket-upgrade-no-policy"
