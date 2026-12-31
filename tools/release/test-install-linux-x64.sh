#!/usr/bin/env bash
# Offline release-candidate installation tests; requires a clean candidate commit.
set -euo pipefail
export LC_ALL=C
umask 077
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
commit=$(git -C "$root" rev-parse --verify HEAD)
area=$(mktemp -d)
trap 'rm -rf -- "$area"' EXIT
export TMPDIR=$area/tmp
mkdir -- "$TMPDIR" "$area/home" "$area/xdg"
export HOME=$area/home XDG_CONFIG_HOME=$area/xdg GIT_CONFIG_NOSYSTEM=1
installer=tools/release/install-linux-x64.sh
reject() {
    local token=$1 rc=0; shift
    "$@" > "$area/rejected.out" 2> "$area/rejected.err" || rc=$?
    [[ $rc == 2 && ! -s $area/rejected.out ]]
    grep -Fq -- "$token" "$area/rejected.err"
}
run_install() { bash "$1/$installer" --commit "$commit" --prefix "$2"; }
cd -- "$area"
for job in a b; do
    git clone --no-hardlinks --no-checkout -q -- "$root" "$area/source $job"
    git -C "$area/source $job" -c advice.detachedHead=false checkout -q --detach "$commit"
    [[ -z $(git -C "$area/source $job" status --porcelain) ]]
    run_install "$area/source $job" "$area/install $job"
    (
        cd -- "$area/install $job"
        grep -Fx "source-commit=$commit" RELEASE
        grep -Fx 'contract=linux-x86_64-portable-v27' RELEASE
        sha256sum --check --strict SHA256SUMS
        [[ $(find . -type f | wc -l) == 6 ]]
        [[ $(bin/insi-build --version) == 'InsiLang linux-x86_64-portable-v27' ]]
        bin/insi-build --out "$area/hello $job" share/insilang/hello.insi
    )
    "$area/hello $job" </dev/null | cmp -s - <(printf 'Hello, InsiLang!\n')
done
diff --recursive --brief -- "$area/install a" "$area/install b"
cmp -- "$area/hello a" "$area/hello b"
mv -- "$area/install a" "$area/relocated"
build=$area/relocated/bin/insi-build
sample=$area/relocated/share/insilang/hello.insi
"$build" --out "$area/relocated output" "$sample"
cmp -- "$area/relocated output" "$area/hello b"
printf '%s\n' 'PASS: two independent clean checkouts, byte-identical six-file installs and built executables; relocation passes.'

a="$area/source a"
s=$a/$installer
reject 'full 40-character commit' bash "$s" --commit main --prefix "$area/refused"
wrong=0000000000000000000000000000000000000000
[[ $wrong != "$commit" ]]
reject 'HEAD does not match' bash "$s" --commit "$wrong" --prefix "$area/refused"
reject 'requires one pinned commit' bash "$s" --commit "$commit" --commit "$commit" --prefix "$area/refused"
reject 'below an existing parent' run_install "$a" "$area/missing/leaf"
reject 'omit the trailing slash' run_install "$a" "$area/refused/"
printf '%s\n' untouched > "$area/existing-file"
mkdir -- "$area/existing-directory"
ln -s -- "$area/missing-target" "$area/dangling"
for dst in existing-file existing-directory dangling; do
    reject 'install destination already exists' run_install "$a" "$area/$dst"
done
grep -Fx untouched "$area/existing-file"
[[ -d $area/existing-directory && -L $area/dangling ]]
mkdir -- "$area/fake-host"
printf '%s\n' '#!/usr/bin/env bash' 'if [[ $1 == -s ]]; then printf Linux; else printf aarch64; fi' > "$area/fake-host/uname"
chmod 700 "$area/fake-host/uname"
reject 'only Linux x86-64' env PATH="$area/fake-host:$PATH" bash "$s" --commit "$commit" --prefix "$area/refused"
[[ ! -e $area/refused ]]
printf '%s\n' 'mismatched worktree file' > "$a/compiler/core.insi"
printf "%s\n" "invalid worktree packer" > "$a/compiler/build-source"
printf "%s\n" "invalid worktree packer implementation" > "$a/compiler/server/build-source"
run_install "$a" "$area/dirty core"
diff --recursive --brief -- "$area/dirty core" "$area/install b"
printf '\n# modified locally\n' >> "$s"
reject 'installer differs from the pinned checkout' run_install "$a" "$area/refused"
git -C "$a" restore -- "$installer" compiler/core.insi compiler/build-source compiler/server/build-source
printf '%s\n' 'not a compiler checksum' > "$a/compiler/seeds/SHA256SUMS"
git -C "$a" -c user.name='InsiLang QA' -c user.email=qa@example.invalid -c commit.gpgsign=false commit -qam 'QA: intentionally invalid candidate manifest'
wrong=$(git -C "$a" rev-parse HEAD)
reject 'exactly one canonical Linux seed checksum' bash "$s" --commit "$wrong" --prefix "$area/refused"
[[ ! -e $area/refused ]]
git -C "$a" checkout -q --detach "$commit"
printf 00 > "$a/compiler/seeds/insic-linux-x64.hex"
git -C "$a" -c user.name='InsiLang QA' -c user.email=qa@example.invalid -c commit.gpgsign=false commit -qam 'QA: seed bytes do not match the pinned candidate'
wrong=$(git -C "$a" rev-parse HEAD)
reject 'does not match the canonical seed digest' bash "$s" --commit "$wrong" --prefix "$area/refused"
[[ ! -e $area/refused ]]

printf '%s\n' 'fn main(n)' '    definitely_unknown(n)' > "$area/rejected.insi"
printf '%070000d\n' 0 > "$area/oversize.insi"
reject 'compilation failed' "$build" --out "$area/refused-build" "$area/rejected.insi"
reject 'compilation failed' "$build" --out "$area/refused-build" "$area/oversize.insi"
reject 'output already exists' "$build" --out "$area/existing-file" "$sample"
reject 'output already exists' "$build" --out "$area/dangling" "$sample"
reject 'source must be' "$build" --out "$area/refused-build" "$area/missing.insi"
grep -Fx untouched "$area/existing-file"
[[ -L $area/dangling && ! -e $area/refused-build ]]
src="$area/source b"
run_install "$src" "$area/race" > "$area/race-a.log" 2>&1 & first=$!
run_install "$src" "$area/race" > "$area/race-b.log" 2>&1 & second=$!
ra=0; rb=0
wait "$first" || ra=$?
wait "$second" || rb=$?
[[ $ra/$rb == 0/2 || $ra/$rb == 2/0 ]]
diff --recursive --brief -- "$area/race" "$area/install b"
[[ -z $(find "$area" \( -name '.insi-install.*' -o -name '.insi-build.*' \) -print) ]]
printf '%s\n' 'PASS: pin, host, checksum, no-clobber and compiler refusal gates; only one concurrent install wins; no staging remnants.'
