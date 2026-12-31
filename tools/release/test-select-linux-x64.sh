#!/usr/bin/env bash
# Synthetic operator rollback drill. Does not use a live install, service, or repo.
set -euo pipefail
export LC_ALL=C
umask 077
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
commit=$(git -C "$root" rev-parse --verify HEAD)
area=$(mktemp -d)
trap 'rm -rf -- "$area"' EXIT
export TMPDIR=$area/tmp HOME=$area/home XDG_CONFIG_HOME=$area/xdg GIT_CONFIG_NOSYSTEM=1
mkdir -- "$TMPDIR" "$HOME" "$XDG_CONFIG_HOME"
cd -- "$area"
for lane in a b; do
    git clone -q --no-hardlinks --no-checkout -- "$root" "source $lane"
    git -C "source $lane" -c advice.detachedHead=false checkout -q --detach "$commit"
done
git_qa() { git -C "$1" -c user.name='InsiLang QA' -c user.email=qa@example.invalid -c commit.gpgsign=false "${@:2}"; }
# Compatible change: B includes a source comment while keeping the v23 executable and API exact.
printf '\n// Staged checkout acceptance fixture.\n' >> "source b/examples/selfhost/hello.insi"
git_qa 'source b' commit -qam 'QA candidate B: compatible source revision'
for lane in a b; do
    ref=$(git -C "source $lane" rev-parse HEAD)
    bash "source $lane/tools/release/install-linux-x64.sh" --commit "$ref" --prefix "$area/install $lane"
    [[ -z $(git -C "source $lane" status --porcelain) ]]
    (cd -- "install $lane" && sha256sum --strict --check SHA256SUMS)
    "install $lane/bin/insi-build" --out "$area/app $lane" "install $lane/share/insilang/hello.insi"
    "$area/app $lane" </dev/null | cmp -s - <(printf 'Hello, InsiLang!\n')
done
a=$area/install\ a b=$area/install\ b
cmp -- "$a/bin/insic" "$b/bin/insic"
cmp -- 'app a' 'app b'
digest() { local h; h=$(sha256sum < "$1"); printf '%s' "${h%% *}"; }
pa=$(digest "$a/SHA256SUMS")
pb=$(digest "$b/SHA256SUMS")
[[ $pa != "$pb" ]]
sel=$root/tools/release/select-linux-x64.sh
state=$area/release\ selection
run() { bash "$sel" "$@"; }
at() { run current --state "$state"; }
reject() {
    local expected=$1 rc=0; shift
    "$@" > rejected.out 2> rejected.err || rc=$?
    [[ $rc == 2 && ! -s rejected.out ]]
    grep -Fq -- "$expected" rejected.err
}
reject 'expected a real existing directory' at
reject 'does not match the pinned digest' run init --state "$state" --prefix "$a" --manifest-sha256 "$pb"
[[ ! -e $state ]]
reject 'state and installation directories must be separate' run init --state "$a/nested-state" --prefix "$a" --manifest-sha256 "$pa"
run init --state "$state" --prefix "$a" --manifest-sha256 "$pa"
[[ $(at) == "$a" ]]
cp -- "$state/selection" record-a
printf '%s\n' sentinel > "$state/operator-notes.txt"
reject 'state already exists' run init --state "$state" --prefix "$b" --manifest-sha256 "$pb"
reject 'already selected' run activate --state "$state" --prefix "$a" --manifest-sha256 "$pa"
reject 'no prior selection' run rollback --state "$state"
reject 'does not match the pinned digest' run activate --state "$state" --prefix "$b" --manifest-sha256 "$pa"
cmp -- record-a "$state/selection"
mkdir -- "$state/.change-lock"
reject 'already locked' run activate --state "$state" --prefix "$b" --manifest-sha256 "$pb"
rmdir -- "$state/.change-lock"
cmp -- record-a "$state/selection"
# The bound is the exact current pinned compiler's length, not a relaxed
# unbounded read. One additional byte refuses before manifest verification.
cp -a -- "$b" 'oversize compiler'
printf X >> 'oversize compiler/bin/insic'
reject 'file exceeds the selection contract' run activate --state "$state" --prefix "$area/oversize compiler" --manifest-sha256 "$pb"
cmp -- record-a "$state/selection"
cp -a -- "$b" 'modified package'
printf '\n// Mutated after the manifest was recorded.\n' >> 'modified package/share/insilang/hello.insi'
reject 'installed package checksum mismatch' run activate --state "$state" --prefix "$area/modified package" --manifest-sha256 "$pb"

# A coherent fixture manifest alone is insufficient. Wrong but valid source builds,
# then reaches the exact Hello smoke comparison (not just a bad-checksum branch).
cp -a -- "$b" 'wrong hello'
printf 'fn main(n)\n    write_lf(write_bytes(0, "Wrong output"))\n' > 'wrong hello/share/insilang/hello.insi'
resum() { (cd -- "$1" && sha256sum RELEASE bin/insi-build bin/insic share/insilang/hello.insi share/insilang/io.insi > SHA256SUMS); }
resum 'wrong hello'
bad=$(digest 'wrong hello/SHA256SUMS')
reject 'installed smoke output differs' run activate --state "$state" --prefix "$area/wrong hello" --manifest-sha256 "$bad"
[[ $(at) == "$a" ]]
cmp -- record-a "$state/selection"
cp -a -- "$b" 'wrong receipt'
sed -i 's/^format=1$/format=2/' 'wrong receipt/RELEASE'
resum 'wrong receipt'
bad=$(digest 'wrong receipt/SHA256SUMS')
reject 'unsupported install receipt' run activate --state "$state" --prefix "$area/wrong receipt" --manifest-sha256 "$bad"
cp -a -- "$b" 'missing file'
rm -- 'missing file/share/insilang/io.insi'
reject 'not a regular package file' run activate --state "$state" --prefix "$area/missing file" --manifest-sha256 "$pb"
cmp -- record-a "$state/selection"

run activate --state "$state" --prefix "$b" --manifest-sha256 "$pb"
[[ $(at) == "$b" ]]
cp -- "$state/selection" record-b
grep -Fx -- "previous=$a" "$state/selection"
grep -Fx -- "previous-manifest-sha256=$pa" "$state/selection"
mv -- "$a" 'temporarily absent a'
reject 'expected a real existing directory' run rollback --state "$state"
cmp -- record-b "$state/selection"
mv -- 'temporarily absent a' "$a"
mv -- "$b" 'temporarily absent b'
run rollback --state "$state"
[[ $(at) == "$a" ]]
cmp -- record-a "$state/selection"
mv -- 'temporarily absent b' "$b"
reject 'no prior selection' run rollback --state "$state"
cmp -- record-a "$state/selection"
grep -Fx sentinel "$state/operator-notes.txt"
for lane in a b; do
    (cd -- "install $lane" && sha256sum --strict --status --check SHA256SUMS)
done
[[ $(digest "$a/SHA256SUMS") == "$pa" && $(digest "$b/SHA256SUMS") == "$pb" ]]
mkdir malformed broken-link
printf 'too short\n' > malformed/selection
ln -s -- "$state/selection" broken-link/selection
reject 'invalid selection record' run current --state malformed
reject 'no regular selection record' run current --state broken-link
# Two actual initializers contend for one state path. Exactly one may publish.
race=$area/shared-race
run init --state "$race" --prefix "$a" --manifest-sha256 "$pa" > race-a.out 2>&1 & first=$!
run init --state "$race" --prefix "$b" --manifest-sha256 "$pb" > race-b.out 2>&1 & second=$!
ra=0 rb=0
wait "$first" || ra=$?
wait "$second" || rb=$?
[[ $ra/$rb == 0/2 || $ra/$rb == 2/0 ]]
if [[ $ra == 0 ]]; then winner=$a; else winner=$b; fi
[[ $(run current --state "$race") == "$winner" ]]
[[ -z $(git -C 'source a' status --porcelain) && -z $(git -C 'source b' status --porcelain) ]]
[[ -z $(find "$area" \( -name '.change-lock' -o -name '.insi-state.*' -o -name '.selection.*' \) -print) ]]
printf '%s\n' 'PASS: independently installed A and B, equal compiler and Hello bytes, different release receipts.' \
    'PASS: init A → verified activate B → verified rollback to A while B was unavailable; byte-exact restoration.' \
    'PASS: refused paths, receipts, digests and runtime mismatch left selection untouched; both prefixes and operator notes retained. Concurrent init had exactly one winner.'
