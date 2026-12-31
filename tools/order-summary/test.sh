#!/usr/bin/env bash
# Offline conformance, locked reproducibility and exact synthetic outputs.
set -euo pipefail
export LC_ALL=C
umask 077
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
root=$(cd -- "$here/../.." && pwd -P)
build=$root/compiler/modules/build
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

# Reuse the existing host-only adapter; actual fixture decoding and
# byte comparisons run in the shared InsiLang worker.
source "$root/tools/csv-report/test.sh"
prepare_report_checker
cd "$work"
"$build" --package "$here/insi.package" --locked "$here/insi.lock" -o native
"$build" --package "$here/wasi.package" --locked "$here/wasi.lock" -o wasi
"$build" --package "$here/insi.package" --write-lock -o native.lock
"$build" --package "$here/wasi.package" --write-lock -o wasi.lock
cmp native.lock "$here/insi.lock"; cmp wasi.lock "$here/wasi.lock"
mkdir moved
cp "$here/"{models,summary,format,app}.insi "$here/"{insi,wasi}.{package,lock} moved/
"$build" --package moved/insi.package --locked moved/insi.lock -o moved-native
"$build" --package moved/wasi.package --locked moved/wasi.lock -o moved-wasi
cmp native moved-native; cmp wasi moved-wasi
./native < "$here/sample.tsv" | cmp - "$here/expected.tsv"
cat > runner <<'RUNNER'
#!/usr/bin/env bash
exec node --no-warnings -e '
const {WASI}=require("node:wasi"),fs=require("node:fs");
(async()=>{const w=new WASI({version:"preview1",returnOnExit:true});
const m=await WebAssembly.compile(fs.readFileSync(process.argv[1]));
const i=await WebAssembly.instantiate(m,{wasi_snapshot_preview1:w.wasiImport});
process.exitCode=w.start(i);})().catch(e=>{console.error(e);process.exitCode=1;});' "$1"
RUNNER
chmod 700 runner
./runner wasi < "$here/sample.tsv" | cmp - "$here/expected.tsv"
verify_report_fixtures 33 48 "$work/native"
verify_report_fixtures 33 48 "$work/runner" "$work/wasi"
test "$(wc -c < native)" -le 12288
test "$(wc -c < wasi)" -le 12288
# A nominal Line cannot stand in for Totals in the public Report.
cat > bad.insi <<'INSI'
module app
use models
fn main(n)
    let x=models.Report.ok(models.Line(0,1,1,1,1,1))
    n
INSI
for target in linux-x64 wasi; do
    rc=0
    "$build" --target "$target" -o wrong "$here/models.insi" bad.insi >stdout 2>stderr || rc=$?
    test "$rc" -eq 2; test ! -e wrong; test ! -s stdout
    grep -Fq 'compiler error E16' stderr
done
printf '\n// changed input\n' >> moved/models.insi
for package in insi wasi; do
    rc=0
    "$build" --package "moved/$package.package" --locked "moved/$package.lock" -o rejected >stdout 2>stderr || rc=$?
    test "$rc" -eq 2; test ! -e rejected; test ! -s stdout
    grep -Fq 'lock does not match' stderr
done
printf 'PASS: locked native/WASI builds, relocation, exact synthetic reports, typed rejection and lock refusal.\n'
