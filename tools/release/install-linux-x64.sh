#!/usr/bin/env bash
# The contract installs only from a user-pinned, already trusted local Git checkout.
set -euo pipefail
export LC_ALL=C
umask 077

contract=linux-x86_64-portable-v32
seed_name=insic-linux-x64
pinned_digest=18cb774392cf30bd384aefbe1b8bf9a41a09da7ef9496a87cd237bd40357fb88
script_path=tools/release/install-linux-x64.sh
usage() {
    printf '%s\n' 'Usage: bash tools/release/install-linux-x64.sh --commit COMMIT --prefix NEW_DIRECTORY' \
        'Portable InsiLang on Linux x86-64. Pin the full commit from trusted GitHub, not a branch name.'
}
die() { printf 'InsiLang install: %s\n' "$*" >&2; exit 2; }
expected=''
prefix=''
while (($#)); do
    case $1 in
        --help|-h) usage; exit 0 ;;
        --commit) [[ $# -ge 2 && -n $2 && -z $expected ]] || die '--commit requires one pinned commit'
                  expected=$2; shift 2 ;;
        --prefix) [[ $# -ge 2 && -n $2 && -z $prefix ]] || die '--prefix requires one new path'
                  prefix=$2; shift 2 ;;
        *) usage >&2; die "unknown option: $1" ;;
    esac
done
[[ $expected =~ ^[a-f0-9]{40}$ ]] || die 'use the full 40-character commit from a trusted source'
[[ -n $prefix ]] || die '--prefix is required'
for tool in git uname basename dirname mktemp mkdir chmod cat cmp cp mv rm tr basenc sha256sum; do
    command -v -- "$tool" >/dev/null || die "required command not found: $tool"
done
[[ $(uname -s)-$(uname -m) == Linux-x86_64 ]] || die 'only Linux x86-64 is covered by this install contract'
parent=$(dirname -- "$prefix"); leaf=$(basename -- "$prefix")
[[ -d $parent && $leaf != . && $leaf != .. && $leaf != / ]] || die 'expected a new directory below an existing parent'
[[ $prefix != */ ]] || die 'omit the trailing slash from --prefix'
parent=$(cd -- "$parent" && pwd -P)
prefix=$parent/$leaf
[[ ! -e $prefix && ! -L $prefix ]] || die 'install destination already exists'
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
# Object reads only. Disable replacement objects and all Git network transports,
# including any promisor remote used by an incomplete/partial clone.
export GIT_NO_REPLACE_OBJECTS=1 GIT_NO_LAZY_FETCH=1 GIT_ALLOW_PROTOCOL=
g() { git -C "$root" --no-pager "$@"; }
head=$(g rev-parse --verify HEAD 2>/dev/null) || die 'run this script from a local Git checkout'
[[ $head == "$expected" ]] || die 'checkout HEAD does not match the pinned commit'

work=''
stage=''
cleanup() {
    [[ -z $work ]] || rm -rf -- "$work"
    [[ -z $stage ]] || rm -rf -- "$stage"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
work=$(mktemp -d) || die 'could not create a private work directory'
# Read explicit regular files from the pinned commit, never the worktree or
# the caller's Git index. The invocation script itself must already be trusted.
blob() {
    local p=$1 out=$2 entry
    entry=$(g ls-tree "$expected" -- "$p") || die "cannot look up pinned file: $p"
    case $entry in 100644\ blob\ *|100755\ blob\ *) ;; *) die "pinned regular file missing: $p" ;; esac
    g cat-file blob "$expected:$p" > "$out" || die "cannot read pinned file offline: $p"
}
blob "$script_path" "$work/install.sh"
cmp -s -- "${BASH_SOURCE[0]}" "$work/install.sh" || die 'installer differs from the pinned checkout'
blob compiler/seeds/SHA256SUMS "$work/SHA256SUMS.upstream"
matches=0
while read -r digest name extra; do
    if [[ $name == "$seed_name" ]]; then
        [[ -z $extra && $digest == "$pinned_digest" ]] || die 'candidate seed differs from the contract digest'
        matches=$((matches + 1))
    fi
done < "$work/SHA256SUMS.upstream"
[[ $matches == 1 ]] || die 'expected exactly one canonical Linux seed checksum'
check_digest() {
    local digest
    digest=$(sha256sum < "$1")
    [[ ${digest%% *} == "$pinned_digest" ]] || die 'Linux compiler does not match the canonical seed digest'
}
blob "compiler/seeds/$seed_name.hex" "$work/seed.hex"
tr a-f A-F < "$work/seed.hex" | basenc --base16 --decode > "$work/seed" || die 'invalid seed encoding'
check_digest "$work/seed"
chmod 700 "$work/seed"

# Assemble only from immutable pinned objects, including the packer recipe.
for file in compiler/build-source compiler/server/build-source compiler/tools/{compact,shorten}.insi compiler/core.insi compiler/targets/{x64,elf-x64,linux-x64}.insi; do
    mkdir -p "$work/snapshot/$(dirname "$file")"
    blob "$file" "$work/snapshot/$file"
done
chmod 700 "$work/snapshot/compiler/"{build-source,server/build-source}
"$work/snapshot/compiler/build-source" "$seed_name" "$work/seed" > "$work/portable.insi" || die 'could not assemble pinned portable compiler'
"$work/seed" < "$work/portable.insi" > "$work/first" || die 'could not rebuild the portable compiler'
check_digest "$work/first"
chmod 700 "$work/first"
"$work/first" < "$work/portable.insi" > "$work/second" || die 'could not self-rebuild the portable compiler'
cmp -s -- "$work/first" "$work/second" || die 'self-rebuild changed the compiler bytes'
blob compiler/tests/language.insi "$work/language.insi"
"$work/first" < "$work/language.insi" > "$work/language" || die 'could not compile the language smoke fixture'
chmod 700 "$work/language"
"$work/language" < /dev/null > "$work/language.out" || die 'native language smoke fixture failed'
printf 'OK\n' | cmp -s - "$work/language.out" || die 'native language smoke output changed'

stage=$(mktemp -d -- "$parent/.insi-install.XXXXXXXX") || die 'cannot stage the install beside the destination'
mkdir -- "$stage/bin" "$stage/share"
mkdir -- "$stage/share/insilang"
cp -- "$work/first" "$stage/bin/insic"
blob tools/release/insi-build "$stage/bin/insi-build"
blob stdlib/native/io.insi "$stage/share/insilang/io.insi"
blob examples/selfhost/hello.insi "$stage/share/insilang/hello.insi"
chmod 700 "$stage/bin/insic" "$stage/bin/insi-build"
"$stage/bin/insi-build" --out "$work/hello" "$stage/share/insilang/hello.insi" || die 'installed build command failed'
"$work/hello" < /dev/null > "$work/hello.out" || die 'installed hello program failed'
printf 'Hello, InsiLang!\n' | cmp -s - "$work/hello.out" || die 'installed hello output changed'
printf 'format=1\ncontract=%s\nsource-commit=%s\nhost=linux-x86_64\nprofile=portable\ncompiler-sha256=%s\n' \
    "$contract" "$expected" "$pinned_digest" > "$stage/RELEASE"
(
    cd -- "$stage"
    sha256sum -- RELEASE bin/insi-build bin/insic share/insilang/hello.insi share/insilang/io.insi > SHA256SUMS
    sha256sum --check --strict --status SHA256SUMS
) || die 'could not verify staged package contents'
mv -Tn -- "$stage" "$prefix" || die 'could not finish the install'
[[ ! -e $stage ]] || die 'install destination appeared during installation; not overwritten'
stage=''
printf 'Installed %s\nCompiler: %s/bin/insic\nBuild: %s/bin/insi-build\n' "$contract" "$prefix" "$prefix"
