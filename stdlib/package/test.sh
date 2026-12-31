#!/usr/bin/env bash
# Synthetic local verification. No package execution or network.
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
cat "$root/stdlib/native/io.insi" "$root/stdlib/package/semver.insi" "$root/stdlib/package/semver-test.insi" | "${compiler[@]}" > "$work/check"
chmod 700 "$work/check"
if [[ -n $runner ]]; then
    python3 -I "$root/stdlib/package/test-semver.py" "$runner" "$work/check"
else
    python3 -I "$root/stdlib/package/test-semver.py" "$work/check"
fi

cat "$root/stdlib/native/io.insi" "$root/stdlib/package/semver.insi" "$root/stdlib/package/constraint.insi" "$root/stdlib/package/constraint-test.insi" | "${compiler[@]}" > "$work/constraint-check"
chmod 700 "$work/constraint-check"
if [[ -n $runner ]]; then
    python3 -I "$root/stdlib/package/test-constraint.py" "$runner" "$work/constraint-check"
else
    python3 -I "$root/stdlib/package/test-constraint.py" "$work/constraint-check"
fi

cat "$root/stdlib/native/io.insi" "$root/stdlib/package/semver.insi" "$root/stdlib/package/constraint.insi" "$root/stdlib/package/select.insi" "$root/stdlib/package/select-test.insi" | "${compiler[@]}" > "$work/select-check"
chmod 700 "$work/select-check"
if [[ -n $runner ]]; then
    python3 -I "$root/stdlib/package/test-select.py" "$runner" "$work/select-check"
else
    python3 -I "$root/stdlib/package/test-select.py" "$work/select-check"
fi
