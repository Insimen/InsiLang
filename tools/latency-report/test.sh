#!/usr/bin/env bash
# CAUTION: test artifacts are isolated; does not install or publish anything.
set -euo pipefail
export LC_ALL=C
umask 077
root=$(cd -- "$(dirname -- "$0")/../.." && pwd -P)
pkg=$root/tools/latency-report
build=$root/compiler/modules/build
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd -- "$work"

"$build" --package "$pkg/insi.package" --locked "$pkg/insi.lock" -o latency-report
"$build" --package "$pkg/wasi.package" --locked "$pkg/wasi.lock" -o latency.wasm
cp -R -- "$pkg" clone
"$build" --package clone/insi.package --locked clone/insi.lock -o moved-linux
"$build" --package clone/wasi.package --locked clone/wasi.lock -o moved-wasi
cmp latency-report moved-linux
cmp latency.wasm moved-wasi
# Gate artifact size to catch accidental runtime growth or extra embedding.
(( $(wc -c < latency-report) < 12288 && $(wc -c < latency.wasm) < 12288 ))
node=(
    node --no-warnings -e '
    const { WASI }=require("node:wasi"), fs=require("node:fs");
    (async()=>{
      const w=new WASI({version:"preview1",returnOnExit:true});
      const m=await WebAssembly.compile(fs.readFileSync(process.argv[1]));
      const i=await WebAssembly.instantiate(m,{wasi_snapshot_preview1:w.wasiImport});
      process.exitCode=w.start(i);
    })().catch(e=>{console.error(e);process.exitCode=1;});' latency.wasm
)
both() {
    ./latency-report < "$1" | cmp - "$2"
    "${node[@]}" < "$1" | cmp - "$2"
}
reject_one() {
    local expected=$1; shift
    local rc=0
    "$@" < input > actual 2>err || rc=$?
    [[ $rc == 2 && ! -s actual ]]
    printf '%s\n' "$expected" | cmp - err
}
reject() {
    reject_one "$1" ./latency-report
    reject_one "$1" "${node[@]}"
}
both "$pkg/sample.tsv" "$pkg/expected.tsv"
sed 's/$/\r/' "$pkg/sample.tsv" > input
both input "$pkg/expected.tsv"
head -c -1 "$pkg/sample.tsv" > input
both input "$pkg/expected.tsv"
printf '%s' latency-v1 > input
head -n 2 "$pkg/expected.tsv" > empty
both input empty
printf 'latency-v1\n/bounds\t599\t60000\n/empty\t200\t0\n' > input
{ cat empty; printf '/bounds\t1\t1\t10000\t60000\t60000\t60000\t60000\t60000\n/empty\t1\t0\t0\t0\t0\t0\t0\t0\n'; } > gold
both input gold

# All 2,048 records are in one route; values deliberately straddle byte buckets.
{ printf 'latency-v1\n'; for ((i=2047;i>=0;i--)); do printf '/wide\t%03d\t%d\n' "$((i%2*300+200))" "$i"; done; } > input
{ cat empty; printf '/wide\t2048\t1024\t5000\t1023\t1023\t1945\t2027\t2047\n'; } > gold
both input gold
printf '/wide\t200\t1\n' >> input
reject 'LATENCY-E20 line 2050'
# Descending labels verify first-seen output order at the route limit.
{ printf 'latency-v1\n'; for ((i=31;i>=0;i--)); do printf '/r%d\t200\t%d\n' "$i" "$i"; done; } > input
{ cat empty; for ((i=31;i>=0;i--)); do printf '/r%d\t1\t0\t0\t%d\t%d\t%d\t%d\t%d\n' "$i" "$i" "$i" "$i" "$i" "$i"; done; } > gold
both input gold
printf '/extra\t200\t1\n' >> input
reject 'LATENCY-E21 line 34'

# At the byte limit, use syntactically and semantically valid data, not a prefix.
long=$(head -c 47 /dev/zero | tr '\0' a)
{ printf 'latency-v1\n'; for ((i=0;i<555;i++)); do printf '/%s\t200\t60000\n' "$long"; done; printf '/z\t200\t0000\n'; } > input
[[ $(wc -c < input) == 32768 ]]
{ cat empty; printf '/%s\t555\t0\t0\t60000\t60000\t60000\t60000\t60000\n/z\t1\t0\t0\t0\t0\t0\t0\t0\n' "$long"; } > gold
both input gold
printf '\n' >> input
reject 'LATENCY-E2 line 0'
reject_input() {
    printf '%b' "$2" > input
    reject "$1"
}
reject_input 'LATENCY-E1 line 1' ''
reject_input 'LATENCY-E1 line 1' 'latency-v2\n'
reject_input 'LATENCY-E1 line 1' 'latency-v1\r'
reject_input 'LATENCY-E10 line 3' 'latency-v1\n/ok\t200\t5\n/invalid,200,5\n'
reject_input 'LATENCY-E10 line 2' 'latency-v1\n/a\t200\t4\t\n'
reject_input 'LATENCY-E10 line 2' 'latency-v1\n\n'
reject_input 'LATENCY-E11 line 2' 'latency-v1\n/bad?query\t200\t4\n'
reject_input 'LATENCY-E11 line 2' 'latency-v1\n/bad\000route\t200\t4\n'
reject_input 'LATENCY-E11 line 2' "latency-v1\n/${long}z\t200\t4\n"
reject_input 'LATENCY-E12 line 2' 'latency-v1\n/a\t199\t4\n'
reject_input 'LATENCY-E12 line 2' 'latency-v1\n/a\t600\t4\n'
reject_input 'LATENCY-E12 line 2' 'latency-v1\n/a\t2x0\t4\n'
reject_input 'LATENCY-E13 line 2' 'latency-v1\n/a\t200\t60001\n'
reject_input 'LATENCY-E13 line 2' 'latency-v1\n/a\t200\t-1\n'
reject_input 'LATENCY-E13 line 2' 'latency-v1\n/a\t200\t\n'
reject_input 'LATENCY-E13 line 2' 'latency-v1\n/a\t200\t6\r'
printf '// changed sample source\n' >> clone/tsv.insi
rc=0
"$build" --package clone/insi.package --locked clone/insi.lock -o rejected > actual 2>err || rc=$?
[[ $rc == 2 && ! -s actual && ! -e rejected ]]
grep -F 'lock does not match' err
printf '%s\n' 'Latency report: both targets, admission bounds, errors, and reproducible builds passed.'
