#!/usr/bin/env bash
# Synthetic report QA; no network or user package data.
set -euo pipefail
export LC_ALL=C NODE_NO_WARNINGS=1
umask 077
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
[[ $# -le 1 ]] || { printf '%s\n' 'usage: test.sh [WASI_RUNNER]' >&2; exit 2; }
python3 -I "$root/tools/dependencies/test-report.py" "$root/tools/dependencies/insi-deps"
if [[ $# == 0 ]]; then exit 0; fi
work=$(mktemp -d); trap 'rm -rf -- "$work"' EXIT
runner=$1
name=insic.wasm
if [[ $(uname -sm) == 'Darwin arm64' ]]; then
    /usr/bin/xxd -r -p "$root/compiler/seeds/$name.hex" > "$work/$name"
    actual=$(/usr/bin/shasum -a 256 < "$work/$name")
else
    tr a-f A-F < "$root/compiler/seeds/$name.hex" | basenc --base16 --decode > "$work/$name"
    actual=$(sha256sum < "$work/$name")
fi
expected=$(awk -v name="$name" '$2 == name {print $1}' "$root/compiler/seeds/SHA256SUMS")
[[ $expected =~ ^[a-f0-9]{64}$ && $actual == "$expected  -" ]]
printf '%s\n' "$name: OK"
[[ $(grep -xc 'fn main(n)' "$root/compiler/modules/graph.insi") == 1 ]]
sed 's/^fn main(n)$/fn graph_plan(n)/' "$root/compiler/modules/graph.insi" > "$work/helpers"
cat "$root/stdlib/native/io.insi" "$root/compiler/modules/package.insi" | "$runner" "$work/$name" > "$work/plan-reader"
for tool in role graph; do
    cat "$root/stdlib/native/io.insi" "$work/helpers" "$root/tools/dependencies/$tool.insi" | "$runner" "$work/$name" > "$work/$tool"
done
cat "$root/stdlib/native/"{io,utf8,utf8_text,web}.insi "$root/tools/dependencies/report.insi" | "$runner" "$work/$name" > "$work/render"
python3 -I "$root/tools/dependencies/test-workers.py" "$runner" "$work"
