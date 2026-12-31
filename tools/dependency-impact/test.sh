#!/usr/bin/env bash
# Only trusted workers and synthetic inputs, native or WASI.
set -euo pipefail
export LC_ALL=C NODE_NO_WARNINGS=1
umask 077
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
case $# in
    1) compiler=("$1"); runner=;;
    2) compiler=("$1" "$2"); runner=$1;;
    *) printf '%s\n' 'usage: test.sh NATIVE_COMPILER | test.sh WASI_RUNNER WASI_COMPILER' >&2; exit 2;;
esac
cat "$root/stdlib/native/io.insi" "$root/stdlib/package/impact.insi" "$root/tools/dependency-impact/impact.insi" | "${compiler[@]}" > "$work/impact"
[[ $(grep -xc 'fn main(n)' "$root/compiler/modules/graph.insi") == 1 ]]
sed 's/^fn main(n)$/fn graph_plan(n)/' "$root/compiler/modules/graph.insi" > "$work/helpers"
cat "$root/stdlib/native/io.insi" "$work/helpers" "$root/tools/dependencies/graph.insi" | "${compiler[@]}" > "$work/graph"
cat "$root/stdlib/native/io.insi" "$root/stdlib/package/impact.insi" "$root/tools/dependency-impact/api-test.insi" | "${compiler[@]}" > "$work/api"
chmod 700 "$work/impact" "$work/graph" "$work/api"
if [[ -n $runner ]]; then
    python3 -I "$root/tools/dependency-impact/test-impact.py" "$runner" "$work/impact" "$work/graph" "$work/api"
else
    python3 -I "$root/tools/dependency-impact/test-impact.py" "$work/impact" "$work/graph" "$work/api"
fi
