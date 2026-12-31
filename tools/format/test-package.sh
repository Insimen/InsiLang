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
# Ordinary two-argument generics and nested qualified scalar instances keep
# their existing attached-bracket spelling while other tokens are formatted.
mkdir generic generic-clean
cp "$root/examples/modules/generics/"{types,app}.insi generic/
printf 'format 1\ntarget linux-x64\nsource types.insi\nentry app.insi\n' > generic/insi.package
cp generic/insi.package generic-clean/insi.package
expect 1 "$fmt" --check generic/insi.package
for path in types.insi app.insi; do "$fmt" --stdout generic/insi.package "$path" > "generic-clean/$path"; done
grep -F 'Result[T,E]' generic-clean/types.insi
grep -F 'types.Result[bool,int]' generic-clean/app.insi
expect 0 "$fmt" --check generic-clean/insi.package
"$build" --package generic/insi.package -o generic.bin
"$build" --package generic-clean/insi.package -o generic-clean.bin
cmp generic.bin generic-clean.bin
# Refuse invalid original syntax; preserving a bracket spelling is never
# grounds to admit an unsupported generic declaration or change semantics.
cp -R generic generic-invalid
sed -i 's/Result\[T,E\]/Result[T, E]/' generic-invalid/types.insi
expect 2 "$fmt" --check generic-invalid/insi.package
grep -F 'original: types.insi:' stderr
expect 2 "$fmt" --stdout generic-invalid/insi.package types.insi
# Already supported qualified nominal argument paths, including the inner
# scalar specialization's accepted spaces, are preserved without reflow.
mkdir qualified qualified-clean
cat > qualified/models.insi <<'INSI'
module models
export struct Pair[T,E]
    first: T
    second: E
INSI
cat > qualified/app.insi <<'INSI'
module app
use models
enum Option[T]
    some(T)
    none
specialize Option[models.Pair[int,bool]]
fn identity[T](v:T) -> T
    v
specialize identity[models.Pair[int,bool]]
fn main(n)
    let p=identity[models.Pair[ int , bool ]](models.Pair[int,bool](65,true))
    let box=Option[models.Pair[int,bool]].some(p)
    let sent=send(0,box.some.first)
    1
INSI
printf 'format 1\ntarget linux-x64\nsource models.insi\nentry app.insi\n' > qualified/insi.package
cp qualified/insi.package qualified-clean/insi.package
expect 1 "$fmt" --check qualified/insi.package
for path in models.insi app.insi; do "$fmt" --stdout qualified/insi.package "$path" > "qualified-clean/$path"; done
grep -F 'identity[models.Pair[ int , bool ]]' qualified-clean/app.insi
expect 0 "$fmt" --check qualified-clean/insi.package
"$build" --package qualified/insi.package -o qualified.bin
"$build" --package qualified-clean/insi.package -o qualified-clean.bin
cmp qualified.bin qualified-clean.bin
# No new nested generic syntax is admitted by preserving existing delimiters.
cp -R qualified qualified-invalid
sed -i 's/specialize Option\[models.Pair\[int,bool\]\]/specialize Option[models.Pair[models.Pair[int,bool],bool]]/' qualified-invalid/app.insi
expect 2 "$fmt" --check qualified-invalid/insi.package
grep -F 'original: app.insi:' stderr
# Two independent WASI comparisons for generic and qualified packages.
for kind in generic qualified; do
    for dir in "$kind" "$kind-clean"; do sed 's/target linux-x64/target wasi/' "$dir/insi.package" > "$dir/wasi.package"; done
    expect 1 "$fmt" --check "$kind/wasi.package"
    expect 0 "$fmt" --check "$kind-clean/wasi.package"
    "$fmt" --stdout "$kind/wasi.package" app.insi | cmp - "$kind-clean/app.insi"
    "$build" --package "$kind/wasi.package" -o "$kind.wasm"
    "$build" --package "$kind-clean/wasi.package" -o "$kind-clean.wasm"
    cmp "$kind.wasm" "$kind-clean.wasm"
done
# Exact source bounds before building any untrusted package.
mkdir huge
printf 'format 1\ntarget linux-x64\nentry app.insi\n' > huge/insi.package
head -c 65537 /dev/zero > huge/app.insi
expect 2 "$fmt" --check huge/insi.package
(cd original; sha256sum -c --quiet ../original.sha)
sha256sum -c --quiet lock.sha
printf '%s\n' 'PASS: package formatting native/WASI exact binaries, dependency order, idempotence, single-file preview, lock/source preservation, mapped diagnostics, generic/qualified argument spacing and strict refusals.'
