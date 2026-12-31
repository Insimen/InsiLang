#!/usr/bin/env bash
# Offline release identity verification. Never signs or executes artifacts.
set -euo pipefail
export LC_ALL=C
umask 077
die() { printf 'signed release: %s\n' "$*" >&2; exit 2; }
usage() {
    printf '%s\n' 'Usage: signed-manifest.sh manifest --commit COMMIT --bundle PLAIN_DIR' \
        '       signed-manifest.sh verify --commit COMMIT --bundle SIGNED_DIR --key TRUSTED_ED25519_PUBLIC_PEM --out NEW_DIR' \
        'Linux, Bash, GNU coreutils and OpenSSL 3.x. Offline. No signing or installation.'
}
mode=${1:-}
case $mode in --help|-h) usage; exit 0;; manifest|verify) shift;; *) usage >&2; exit 2;; esac
commit= bundle= key= out=
while (($#)); do
    (($#>=2)) && [[ -n $2 ]] || die 'missing option value'
    case $1 in
        --commit) [[ -z $commit ]] || die 'duplicate commit'; commit=$2;;
        --bundle) [[ -z $bundle ]] || die 'duplicate bundle'; bundle=$2;;
        --key) [[ -z $key ]] || die 'duplicate key'; key=$2;;
        --out) [[ -z $out ]] || die 'duplicate output'; out=$2;;
        *) die "unknown option: $1";;
    esac
    shift 2
done
single_line_path() {
    [[ $1 != *$'\n'* && $1 != *$'\r'* ]] || die 'CR/LF in path is not supported'
}
# Bash command substitution strips trailing LF. NUL-delimited reads retain
# the complete realpath result, including bytes which must cause refusal.
exact_realpath() {
    local option=$1 original=$2
    IFS= read -r -d '' resolved < <(realpath "$option" -z -- "$original") || die 'cannot resolve path'
    single_line_path "$resolved"
}
for supplied in "$bundle" "$key" "$out"; do single_line_path "$supplied"; done
[[ $commit =~ ^[0-9a-f]{40}$ && -n $bundle ]] || die 'expected exact lowercase 40-hex commit and bundle directory'
[[ $(uname -s) == Linux ]] || die 'Linux host required'
if [[ $mode == verify ]]; then
    [[ -n $key && -n $out ]] || die 'trusted public key and new output required'
else
    [[ -z $key && -z $out ]] || die 'manifest mode requires neither key nor output'
fi
# Fixed order is the release check's LC_ALL=C filename order.
artifacts=(insic-arm64 insic-ios.o insic-linux-x64 insic-macos.o insic.exe insic.wasm libinsi.so)
names=("${artifacts[@]}" SHA256SUMS)
if [[ $mode == verify ]]; then names+=(RELEASE-MANIFEST RELEASE-MANIFEST.sig); fi
work=$(mktemp -d)
stage=
cleanup() {
    if [[ -n $stage ]]; then rm -rf -- "$stage"; fi
    rm -rf -- "$work"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
# Pin the actual input directory rather than re-traversing its pathname.
exact_realpath -s "$bundle"; path=$resolved
exact_realpath -e "$bundle"
[[ -d $path && $resolved == "$path" ]] || die 'bundle must name an existing directory without symlink traversal'
pushd -- "$path" >/dev/null
exec {bundle_fd}<.
popd >/dev/null
input=/proc/$$/fd/$bundle_fd
[[ -d $input ]] || die 'cannot pin input directory'
printf '%s\0' "${names[@]}" | sort -z > "$work/expected-files"
check_names() {
    # At most the expected count plus one names reach disk or sorting.
    # If head closes early, find may exit via SIGPIPE; fail closed.
    if ! find -H "$input" -mindepth 1 -maxdepth 1 -printf '%f\0' |
        head -z -n "$((${#names[@]}+1))" |
        sort -z > "$work/actual-files"; then
        die 'cannot enumerate exact bundle entries'
    fi
    cmp -s "$work/actual-files" "$work/expected-files" || die 'missing or unexpected bundle entry'
}
check_names
# Regular files only; refuse hardlinks, symlinks, devices, directories and
# FIFOs. GNU dd's nofollow/nonblock protects the open after metadata checks.
# Compare before/after metadata and use ONLY the captured bytes afterward.
snapshot() {
    local from=$1 to=$2 max=$3 meta before after size
    [[ ! -L $from && -f $from ]] || die "not a regular non-symlink file: $from"
    before=$(stat -c '%d:%i:%h:%s:%y:%z:%f' -- "$from") || die 'cannot stat input'
    meta=$(stat -c '%h:%s' -- "$from") || die 'cannot inspect input'
    [[ $meta =~ ^1:([0-9]{1,7})$ ]] || die "linked or oversized input: $from"
    size=${BASH_REMATCH[1]}
    (( size > 0 && size <= max )) || die "invalid input size: $from"
    dd if="$from" of="$to" iflag=nofollow,nonblock,count_bytes count="$((max+1))" status=none ||
        die 'cannot snapshot input'
    after=$(stat -c '%d:%i:%h:%s:%y:%z:%f' -- "$from") || die 'input disappeared during snapshot'
    [[ $before == "$after" && $(wc -c < "$to") == "$size" ]] || die 'input changed during snapshot'
}
if [[ $mode == verify ]]; then
    # Authenticate the exact bytes first; do not interpret an unverified
    # manifest. The supplied key is external, not a key from the bundle.
    exact_realpath -e "$key"
    # Keep the original file admission checks (no final symlink).
    snapshot "$key" "$work/public.pem" 4096
    openssl pkey -pubin -in "$work/public.pem" -outform DER -out "$work/public.der" 2>/dev/null ||
        die 'invalid trusted public key'
    # Ed25519 SPKI: fixed DER prefix, followed by exactly 32 public bytes.
    [[ $(wc -c < "$work/public.der") == 44 &&
       $(od -An -tx1 -v -N12 "$work/public.der" | tr -d ' \n') == 302a300506032b6570032100 ]] ||
        die 'trusted key must be Ed25519'
    openssl pkey -pubin -inform DER -in "$work/public.der" -pubout -out "$work/canonical-public.pem" 2>/dev/null ||
        die 'cannot canonicalize public key'
    cmp -s "$work/public.pem" "$work/canonical-public.pem" ||
        die 'expected a single canonical PEM public key'
    snapshot "$input/RELEASE-MANIFEST" "$work/manifest" 4096
    snapshot "$input/RELEASE-MANIFEST.sig" "$work/signature" 64
    [[ $(wc -c < "$work/signature") == 64 ]] || die 'invalid Ed25519 signature size'
    openssl pkeyutl -verify -pubin -keyform DER -inkey "$work/public.der" -rawin \
        -in "$work/manifest" -sigfile "$work/signature" >/dev/null 2>&1 ||
        die 'release manifest signature verification failed'
fi
mkdir "$work/bundle"
# Derive the entire canonical manifest from the exact requested commit,
# fixed artifact names, bounded snapshots, and hashes. Compare byte for
# byte instead of parsing any attacker-controlled filename or number.
printf 'INSILANG-RELEASE 1\ncommit %s\nprofile portable\n' "$commit" > "$work/canonical"
: > "$work/checksums"
for file in "${artifacts[@]}"; do
    snapshot "$input/$file" "$work/bundle/$file" 1048576
    hash=$(sha256sum < "$work/bundle/$file"); hash=${hash%% *}
    size=$(wc -c < "$work/bundle/$file")
    printf 'artifact %s %s %s\n' "$hash" "$size" "$file" >> "$work/canonical"
    printf '%s  %s\n' "$hash" "$file" >> "$work/checksums"
done
snapshot "$input/SHA256SUMS" "$work/bundle/SHA256SUMS" 4096
cmp -s "$work/checksums" "$work/bundle/SHA256SUMS" || die 'plain checksum manifest differs from exact artifacts'
check_names
if [[ $mode == manifest ]]; then
    cat "$work/canonical"
    exit 0
fi
cmp -s "$work/canonical" "$work/manifest" || die 'signed manifest differs from exact commit, profile or artifact bytes'
# Output is a verified private snapshot, not an assertion that untrusted
# original paths remain safe. Pin the caller's trusted output parent.
parent=$(dirname -- "$out"); base=$(basename -- "$out")
[[ $base != . && $base != .. && $base != / ]] || die 'invalid output name'
exact_realpath -e "$parent"; parent=$resolved
[[ -d $parent ]] || die 'output parent must be a directory'
pushd -- "$parent" >/dev/null
exec {out_fd}<.
popd >/dev/null
dest=/proc/$$/fd/$out_fd
owner=$(stat -Lc '%u' -- "$dest"); perms=$(stat -Lc '%a' -- "$dest")
[[ $owner == "$UID" && $perms =~ ^[0-7]{3,4}$ ]] || die 'output parent must be owned by caller'
(( (8#$perms & 022) == 0 )) || die 'output parent must not be group or world writable'
[[ ! -e $dest/$base && ! -L $dest/$base ]] || die 'output already exists'
stage=$(mktemp -d -- "$dest/.insi-signed.XXXXXXXX")
cp -- "$work/bundle/"* "$stage/"
cp -- "$work/manifest" "$stage/RELEASE-MANIFEST"
cp -- "$work/signature" "$stage/RELEASE-MANIFEST.sig"
chmod 600 -- "$stage/"*
# GNU mv no-clobber with same-filesystem directory publication; a racing
# name is not replaced. The private directory is complete before exposure.
mv -T --no-clobber -- "$stage" "$dest/$base" || die 'could not publish verified output'
[[ ! -e $stage ]] || die 'output appeared before publication; not overwritten'
stage=
printf 'PASS: verified Ed25519 signed portable release %s, seven exact artifacts; private snapshot %s\n' "$commit" "$out"
