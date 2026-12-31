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
if [[ -n $runner ]]; then
    python3 -I "$root/examples/web/cart/test.py" "$runner" "$work/cart"
else
    python3 -I "$root/examples/web/cart/test.py" "$work/cart"
fi
