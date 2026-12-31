#!/usr/bin/env bash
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
cat "$root/stdlib/native/io.insi" "$root/stdlib/native/utf8.insi" "$root/stdlib/web/views.insi" "$root/stdlib/web/form.insi" "$here/form-oracle-driver.insi" | "${compiler[@]}" > "$work/form"
chmod 700 "$work/form"
if [[ -n $runner ]]; then
    python3 -I "$here/test-form-oracle.py" "$runner" "$work/form"
else
    python3 -I "$here/test-form-oracle.py" "$work/form"
fi
