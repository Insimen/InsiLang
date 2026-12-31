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
for worker in request diagnostic; do
    if [[ $worker == request ]]; then module=lsp-frame; else module=lsp-position; fi
    cat "${common[@]}" "$root/stdlib/editor/$module.insi" "$root/tools/editor/protocol.insi" "$root/tools/editor/$worker.insi" | "${compiler[@]}" > "$work/$worker"
    chmod 700 "$work/$worker"
done
if [[ -n $runner ]]; then
    python3 -I "$root/tools/editor/test-lifecycle.py" "$2" "$work/request" "$work/diagnostic" "$runner"
else
    python3 -I "$root/tools/editor/test-lifecycle.py" "$1" "$work/request" "$work/diagnostic"
fi
