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

# Frozen synthetic reference data. No fixture is evaluated as code.
decode_flag=-d
if ! base64 -d </dev/null >/dev/null 2>&1; then decode_flag=-D; fi
decode_fixture() {
    if [[ $1 == - ]]; then :; else printf '%s' "$1" | base64 "$decode_flag"; fi
}
verify_fixtures() {
    local ordinal expected input wantout wanterr extra status header count=0 valid=0 refused=0
    exec 3< "$here/conformance.tsv"
    IFS= read -r header <&3
    [[ $header == $'ordinal\texit\tinput_base64\tstdout_base64\tstderr_base64' ]]
    while IFS=$'\t' read -r ordinal expected input wantout wanterr extra <&3; do
        count=$((count+1))
        [[ $ordinal == "$count" && ( $expected == 0 || $expected == 2 ) && -n $input && -n $wantout && -n $wanterr && -z $extra ]]
        decode_fixture "$input" > "$work/fixture.in"
        decode_fixture "$wantout" > "$work/fixture.expected.out"
        decode_fixture "$wanterr" > "$work/fixture.expected.err"
        status=0
        "$@" < "$work/fixture.in" > "$work/fixture.out" 2> "$work/fixture.err" || status=$?
        if [[ $status != "$expected" ]] || ! cmp -s "$work/fixture.out" "$work/fixture.expected.out" || ! cmp -s "$work/fixture.err" "$work/fixture.expected.err"; then
            printf 'Fixture %s mismatch for %s (expected exit %s, got %s).\n' "$ordinal" "$1" "$expected" "$status" >&2
            return 1
        fi
        if [[ $status == 0 ]]; then valid=$((valid+1)); else refused=$((refused+1)); fi
    done
    exec 3<&-
    [[ $valid == 33 && $refused == 48 && $count == 81 ]]
    printf 'PASS: %s exact reports and %s precise refusals on %s.\n' "$valid" "$refused" "$1"
}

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
verify_fixtures "$work/native"
verify_fixtures "$work/runner" "$work/wasi"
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
