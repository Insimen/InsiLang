#!/usr/bin/env bash
# Synthetic artifacts and ephemeral QA keys only. No real release signing.
set -euo pipefail
export LC_ALL=C
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
verifier=$here/signed-manifest.sh
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
commit=0123456789abcdef0123456789abcdef01234567
other=1123456789abcdef0123456789abcdef01234567
mkdir plain
artifacts=(insic-arm64 insic-ios.o insic-linux-x64 insic-macos.o insic.exe insic.wasm libinsi.so)
for file in "${artifacts[@]}"; do printf 'QA fixture, NOT an executable release: %s\000\377\n' "$file" > "plain/$file"; done
(cd plain; sha256sum -- "${artifacts[@]}" > SHA256SUMS)
openssl genpkey -algorithm ED25519 -out qa-private.pem
openssl pkey -in qa-private.pem -pubout -out qa-public.pem
openssl genpkey -algorithm ED25519 -out other-private.pem
openssl pkey -in other-private.pem -pubout -out other-public.pem
openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out non-ed-private.pem
openssl pkey -in non-ed-private.pem -pubout -out non-ed-public.pem
cp -R plain signed
"$verifier" manifest --commit "$commit" --bundle plain > signed/RELEASE-MANIFEST
sign() {
    openssl pkeyutl -sign -inkey qa-private.pem -rawin -in "$1/RELEASE-MANIFEST" -out "$1/RELEASE-MANIFEST.sig"
}
sign signed
verify() { "$verifier" verify --commit "$commit" --bundle "$1" --key "${2:-qa-public.pem}" --out "${3:-verified}"; }
verify signed
for file in "${artifacts[@]}" SHA256SUMS RELEASE-MANIFEST RELEASE-MANIFEST.sig; do
    cmp signed/"$file" verified/"$file"
    [[ $(stat -c '%a:%h' "verified/$file") == 600:1 ]]
done
[[ $(stat -c '%a' verified) == 700 ]]
# Modifying the original afterward cannot mutate output.
printf changed >> signed/insic.exe
cmp plain/insic.exe verified/insic.exe
cp plain/insic.exe signed/insic.exe
cp -R signed signed-copy
verify signed-copy qa-public.pem verified-copy
diff -r verified verified-copy
# Rejections must not publish or damage output.
rejects=0
reject() {
    local rc=0
    "$@" > refused.stdout 2> refused.stderr || rc=$?
    [[ $rc == 2 && ! -s refused.stdout && -s refused.stderr && ! -e refused && ! -L refused ]]
    rejects=$((rejects+1))
}
reject verify signed other-public.pem refused
reject verify signed non-ed-public.pem refused
cat qa-public.pem other-public.pem > ambiguous-public.pem
reject verify signed ambiguous-public.pem refused
reject "$verifier" verify --commit "$other" --bundle signed --key qa-public.pem --out refused
reject "$verifier" verify --commit "$commit" --bundle signed --key qa-public.pem --commit "$commit" --out refused
# Tampering with either payload or detached signature.
copy() { rm -rf bad; cp -R signed bad; }
copy; printf 'X' >> bad/insic.wasm; reject verify bad qa-public.pem refused
copy; printf 'X' | dd of=bad/insic.wasm bs=1 seek=0 conv=notrunc status=none; reject verify bad qa-public.pem refused
copy; printf 'X' | dd of=bad/RELEASE-MANIFEST.sig bs=1 seek=0 conv=notrunc status=none; reject verify bad qa-public.pem refused
copy; truncate -s 63 bad/RELEASE-MANIFEST.sig; reject verify bad qa-public.pem refused
copy; printf 'X' >> bad/RELEASE-MANIFEST.sig; reject verify bad qa-public.pem refused
copy; printf 'X' >> bad/RELEASE-MANIFEST; reject verify bad qa-public.pem refused
copy; printf 'extra\n' >> bad/SHA256SUMS; reject verify bad qa-public.pem refused
# Even a valid signature over a noncanonical manifest cannot authorize
# alternate paths, duplicate/omitted entries, alternative numeric forms,
# trailing bytes, extra records or other commit/profile identifiers.
for mutation in absolute traversal duplicate missing wrong-size leading-zero wrong-hash wrong-profile wrong-version crlf nul extra no-final-lf; do
    copy
    case $mutation in
        absolute) sed -i 's/ insic.exe$/ \/tmp\/insic.exe/' bad/RELEASE-MANIFEST;;
        traversal) sed -i 's/ insic.exe$/ ..\/insic.exe/' bad/RELEASE-MANIFEST;;
        duplicate) sed -i '$p' bad/RELEASE-MANIFEST;;
        missing) sed -i '$d' bad/RELEASE-MANIFEST;;
        wrong-size) sed -i 's/ [0-9]* insic.exe$/ 1 insic.exe/' bad/RELEASE-MANIFEST;;
        leading-zero) sed -i -E 's/ ([0-9]+) insic.exe$/ 0\1 insic.exe/' bad/RELEASE-MANIFEST;;
        wrong-hash) sed -i -E 's/^artifact [0-9a-f]{64}( [0-9]+ insic.exe)$/artifact 0000000000000000000000000000000000000000000000000000000000000000\1/' bad/RELEASE-MANIFEST;;
        wrong-profile) sed -i 's/profile portable/profile server/' bad/RELEASE-MANIFEST;;
        wrong-version) sed -i '1s/1$/2/' bad/RELEASE-MANIFEST;;
        crlf) sed -i 's/$/\r/' bad/RELEASE-MANIFEST;;
        nul) printf '\000' >> bad/RELEASE-MANIFEST;;
        extra) printf 'artifact injected\n' >> bad/RELEASE-MANIFEST;;
        no-final-lf) truncate -s -1 bad/RELEASE-MANIFEST;;
    esac
    sign bad
    reject verify bad qa-public.pem refused
done
# Strict directory and file identity; never follow arbitrary path material
# from a manifest or copy through a symlink.
copy; rm bad/insic.exe; reject verify bad qa-public.pem refused
copy; mv bad/insic.exe bad/extra; reject verify bad qa-public.pem refused
copy; mkdir bad/unexpected; reject verify bad qa-public.pem refused
copy; touch bad/.hidden; reject verify bad qa-public.pem refused
copy; rm bad/insic.exe; ln -s ../plain/insic.exe bad/insic.exe; reject verify bad qa-public.pem refused
copy; rm bad/insic.exe; ln plain/insic.exe bad/insic.exe; reject verify bad qa-public.pem refused; rm bad/insic.exe
copy; rm bad/insic.exe; mkfifo bad/insic.exe; reject verify bad qa-public.pem refused
copy; rm bad/RELEASE-MANIFEST; ln -s ../signed/RELEASE-MANIFEST bad/RELEASE-MANIFEST; reject verify bad qa-public.pem refused
copy; truncate -s 1048577 bad/insic.exe; reject verify bad qa-public.pem refused
copy; : > bad/insic.exe; reject verify bad qa-public.pem refused
ln -s signed link-bundle; reject verify link-bundle qa-public.pem refused
# Paths ending in LF must never be silently redirected to their sibling.
# Also reject CR/LF in the resolved target of a safe-looking symlink.
cp -R signed $'signed\n'
reject verify $'signed\n' qa-public.pem refused
cp qa-public.pem $'qa-public.pem\n'
reject verify signed $'qa-public.pem\n' refused
reject verify $'signed\r' qa-public.pem refused
rc=0; verify signed qa-public.pem $'newline-output\n' > refused.stdout 2> refused.stderr || rc=$?
[[ $rc == 2 && ! -s refused.stdout && ! -e newline-output && ! -e $'newline-output\n' ]]
mkdir parent $'parent\n'
ln -s $'parent\n' parent-link
rc=0; verify signed qa-public.pem parent-link/out > refused.stdout 2> refused.stderr || rc=$?
[[ $rc == 2 && ! -s refused.stdout && ! -e parent/out && ! -e $'parent\n/out' ]]
cp qa-public.pem $'parent\n/key.pem'
reject verify signed parent-link/key.pem refused
# The number of directory entries captured/sorted is bounded even for
# an excessive untrusted directory. Refusal must still return status 2.
copy
for ((i=0; i<512; i++)); do touch "bad/extra-$i"; done
reject verify bad qa-public.pem refused

# Manifest generation itself refuses modified plain inputs and extra names.
cp -R plain bad-plain
printf changed >> bad-plain/insic.exe
reject "$verifier" manifest --commit "$commit" --bundle bad-plain
rm -rf bad-plain; cp -R plain bad-plain; touch bad-plain/RELEASE-MANIFEST
reject "$verifier" manifest --commit "$commit" --bundle bad-plain
# Never replace preexisting destination (file, directory or dangling link).
printf preserved > existing
rc=0; verify signed qa-public.pem existing > refused.stdout 2> refused.stderr || rc=$?
[[ $rc == 2 && $(cat existing) == preserved && ! -s refused.stdout ]]
rc=0; verify signed qa-public.pem verified > refused.stdout 2> refused.stderr || rc=$?
[[ $rc == 2 && ! -s refused.stdout ]]; diff -r verified verified-copy
ln -s absent dangling
rc=0; verify signed qa-public.pem dangling > refused.stdout 2> refused.stderr || rc=$?
[[ $rc == 2 && $(readlink dangling) == absent && ! -e absent && ! -s refused.stdout ]]
mkdir -m 777 unsafe-parent
chmod 777 unsafe-parent
rc=0; verify signed qa-public.pem unsafe-parent/out > refused.stdout 2> refused.stderr || rc=$?
[[ $rc == 2 && ! -e unsafe-parent/out && ! -s refused.stdout ]]
# Both concurrent publishers verify, but only one installs the new name.
verify signed qa-public.pem racing > racing-a.out 2>racing-a.err & a=$!
verify signed qa-public.pem racing > racing-b.out 2>racing-b.err & b=$!
ra=0; rb=0
wait "$a" || ra=$?
wait "$b" || rb=$?
[[ $((ra+rb)) == 2 && ( $ra == 0 || $rb == 0 ) ]]
diff -r verified racing
# Deterministic directory replacement after pinning. A modified QA-only
# wrapper pauses at the chosen boundary; the production verifier is untouched.
sed '/^input=\/proc\//a\touch pinned-ready; for ((i=0; i<1000; i++)); do [[ -f pinned-go ]] \&\& break; sleep .01; done; [[ -f pinned-go ]] || exit 3' "$verifier" > qa-pinned
chmod 700 qa-pinned
cp -R signed original
./qa-pinned verify --commit "$commit" --bundle original --key qa-public.pem --out pinned > pinned.out 2>pinned.err & pid=$!
for ((i=0; i<1000; i++)); do [[ -f pinned-ready ]] && break; sleep .01; done
[[ -f pinned-ready ]]
mv original moved-original
cp -R signed original
printf bad >> original/insic.exe
touch pinned-go
wait "$pid"
diff -r verified pinned
[[ -z $(find . -name '.insi-signed.*' -print -quit) ]]
printf 'PASS: signed release canonical manifest, exact bytes, private snapshots, %s adversarial refusals, six no-overwrite/parent/path refusals and concurrent publication.\n' "$rejects"
