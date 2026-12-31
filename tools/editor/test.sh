#!/usr/bin/env bash
# Verify synthetic worker lifecycle under native or WASI, plus native stdio.
set -euo pipefail
export LC_ALL=C NODE_NO_WARNINGS=1
umask 077
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
case $# in
    1) compiler=("$1"); runner=;;
    2) compiler=("$1" "$2"); runner=$1;;
    *) exit 2;;
esac
common=("$root/stdlib/native/io.insi" "$root/stdlib/native/utf8.insi" "$root/stdlib/native/utf8_text.insi" "$root/stdlib/native/web.insi" "$root/stdlib/web/views.insi" "$root/stdlib/json/parse.insi" "$root/stdlib/json/query.insi")
for worker in request diagnostic symbols; do
    case $worker in
        request) modules=("$root/stdlib/editor/lsp-frame.insi");;
        diagnostic) modules=("$root/stdlib/editor/lsp-position.insi");;
        symbols) modules=();;
    esac
    if [[ $worker == symbols ]]; then
        cat "${common[@]}" "$root/tools/editor/protocol.insi" "$root/tools/editor/$worker.insi"
    else
        cat "${common[@]}" "${modules[@]}" "$root/tools/editor/protocol.insi" "$root/tools/editor/$worker.insi"
    fi | "${compiler[@]}" > "$work/$worker"
    chmod 700 "$work/$worker"
done
if [[ -n $runner ]]; then
    python3 -I "$root/tools/editor/test-lifecycle.py" "$2" "$work/request" "$work/diagnostic" "$work/symbols" "$runner"
else
    python3 -I "$root/tools/editor/test-lifecycle.py" "$1" "$work/request" "$work/diagnostic" "$work/symbols"
fi
