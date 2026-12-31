#!/usr/bin/env bash
# Local protocol oracle; no socket, TLS, network connection or external tool.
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
if command -v python3 >/dev/null 2>&1; then
    if [[ -n $runner ]]; then
        batch=()
        if [[ ${INSI_TEST_WASI_BATCH:-0} == 1 ]] && command -v node >/dev/null 2>&1; then
            batch=(--in-process-wasi)
        fi
        python3 "$here/test-websocket-handshake-oracle.py" "${batch[@]}" "$runner" "$work/websocket-handshake"
    else
        python3 "$here/test-websocket-handshake-oracle.py" "$work/websocket-handshake"
    fi
else
    printf '%s\n' 'Independent WebSocket key oracle not run: python3 unavailable.'
fi
