#!/usr/bin/env bash
# Native package wrapper: both target formats, locks, mapping and refusals.
set -euo pipefail
export LC_ALL=C
umask 077
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
fmt=$root/tools/format/insi-format-package
build=$root/compiler/modules/build
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd -- "$work"
mkdir -p original/lib clean/lib
printf 'module number\r\n// preserved é😀  \r\nexport fn answer(n)\r\n    n+42' > original/lib/number.insi
printf 'module beta\nuse number\nexport fn value(n)\n    number.answer(n)+1\n' > original/beta.insi
printf 'module app\nuse beta\nfn main(n)\n    let written=send(0,beta.value(n))\n    1\n' > original/app.insi
printf 'format 1\ntarget linux-x64\nsource beta.insi\nsource lib/number.insi\nentry app.insi\n' > original/insi.package
cp original/insi.package clean/insi.package
(cd original; sha256sum insi.package beta.insi lib/number.insi app.insi) > original.sha
expect() {
    local want=$1 rc=0; shift
    "$@" > stdout 2> stderr || rc=$?
    [[ $rc == "$want" && ! -s stdout ]]
}
expect 1 "$fmt" --check original/insi.package
cmp stderr <(printf 'insi-format-package: needs formatting: %s\n' beta.insi lib/number.insi app.insi)
"$build" --package original/insi.package --write-lock -o package.lock
sha256sum package.lock > lock.sha
expect 1 "$fmt" --check --locked package.lock original/insi.package
for path in beta.insi lib/number.insi app.insi; do
    "$fmt" --stdout --locked package.lock original/insi.package "$path" > "clean/$path"
    "$fmt" --stdout original/insi.package "$path" | cmp - "clean/$path"
done
printf 'module number\n// preserved é😀  \nexport fn answer(n)\n    n + 42\n' | cmp - clean/lib/number.insi
printf 'module beta\nuse number\nexport fn value(n)\n    number.answer(n) + 1\n' | cmp - clean/beta.insi
printf 'module app\nuse beta\nfn main(n)\n    let written = send(0, beta.value(n))\n    1\n' | cmp - clean/app.insi
expect 0 "$fmt" --check clean/insi.package
[[ ! -s stderr ]]
"$fmt" --stdout clean/insi.package lib/number.insi | cmp - clean/lib/number.insi
expect 2 "$fmt" --check --locked package.lock clean/insi.package
grep -F 'lock does not match' stderr
(cd original; sha256sum -c --quiet ../original.sha)
sha256sum -c --quiet lock.sha
# Compare independently built complete outputs across original/formatted packages.
"$build" --package original/insi.package -o original.bin
"$build" --package clean/insi.package -o clean.bin
cmp original.bin clean.bin
for dir in original clean; do sed 's/target linux-x64/target wasi/' "$dir/insi.package" > "$dir/wasi.package"; done
expect 1 "$fmt" --check original/wasi.package
expect 0 "$fmt" --check clean/wasi.package
"$fmt" --stdout original/wasi.package lib/number.insi | cmp - clean/lib/number.insi
"$build" --package original/wasi.package -o original.wasm
"$build" --package clean/wasi.package -o clean.wasm
cmp original.wasm clean.wasm
# Unknown source, invalid manifest and broken package produce no output.
expect 2 "$fmt" --stdout original/insi.package other.insi
expect 2 "$fmt" --stdout original/insi.package ../app.insi
printf 'format 1\ntarget linux-x64\nentry ../app.insi\n' > original/bad.package
expect 2 "$fmt" --check original/bad.package
printf 'format 1\ntarget linux-x64\nentry absent.insi\n' > original/bad.package
expect 2 "$fmt" --check original/bad.package
ln -s app.insi original/linked.insi
printf 'format 1\ntarget linux-x64\nentry linked.insi\n' > original/bad.package
expect 2 "$fmt" --check original/bad.package
cp -R original broken
printf 'module app\nuse beta\nfn main(n)\n    beta.missing(n)\n' > broken/app.insi
expect 2 "$fmt" --check broken/insi.package
grep -F 'original: app.insi:4:' stderr
# Valid generic syntax with no comma spacing must not be silently rewritten
# since the current generic lowerer rejects the formatter's added space.
mkdir generic
cp "$root/examples/modules/generics/"{types,app}.insi generic/
printf 'format 1\ntarget linux-x64\nsource types.insi\nentry app.insi\n' > generic/insi.package
"$build" --package generic/insi.package -o generic.bin
expect 2 "$fmt" --check generic/insi.package
grep -F 'formatted: types.insi:' stderr
expect 2 "$fmt" --stdout generic/insi.package types.insi
# Exact source bounds before building any untrusted package.
mkdir huge
printf 'format 1\ntarget linux-x64\nentry app.insi\n' > huge/insi.package
head -c 65537 /dev/zero > huge/app.insi
expect 2 "$fmt" --check huge/insi.package
(cd original; sha256sum -c --quiet ../original.sha)
sha256sum -c --quiet lock.sha
printf '%s\n' 'PASS: package formatting native/WASI exact binaries, dependency order, idempotence, single-file preview, lock/source preservation, mapped diagnostics and strict refusals.'
