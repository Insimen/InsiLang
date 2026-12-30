#!/usr/bin/env bash
# Runs entirely in unique, private temporary directories; never publishes.
set -euo pipefail
export LC_ALL=C
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
area=$(mktemp -d)
trap 'rm -rf -- "$area"' EXIT
mkdir -- "$area/build one" "$area/build two"
# Forward --require-wasi, if present. Never accept a caller-owned output path.
args=()
if [[ $# == 1 && $1 == --require-wasi ]]; then args+=(--require-wasi)
elif (($#)); then printf 'usage: bash tools/release/test.sh [--require-wasi]\n' >&2; exit 2
fi
for attempt in one two; do
    TMPDIR="$area/build $attempt" bash "$here/check.sh" "${args[@]}" --out "$area/$attempt"
done
test "$(find "$area/one" -maxdepth 1 -type f | wc -l)" -eq 8
diff --recursive --brief -- "$area/one" "$area/two"
(cd "$area/one" && sha256sum --check --strict --status SHA256SUMS)
expect_fail() {
    if "$@" > "$area/rejected.stdout" 2> "$area/rejected.stderr"; then
        printf 'expected nonzero exit\n' >&2; return 1
    fi
}
printf '%s\n' preserved > "$area/one/user-file"
expect_fail bash "$here/check.sh" --out "$area/one"
grep -Fxq 'preserved' "$area/one/user-file"
expect_fail bash "$here/check.sh" --unknown
expect_fail bash "$here/check.sh" --out
expect_fail env INSI_WASI_RUNNER="$area/absent" bash "$here/check.sh" --require-wasi --out "$area/missing"
test ! -e "$area/missing"
printf '%s\n' 'PASS: independent bundles are byte-identical; existing output, invalid input and missing required runtime are rejected.'
