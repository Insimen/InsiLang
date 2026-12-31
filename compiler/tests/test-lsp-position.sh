#!/usr/bin/env bash
# Test the pure editor position mapper with a verified native/WASI compiler.
set -euo pipefail
export LC_ALL=C
umask 077
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
case $# in
    1) compiler=("$1"); runner=;;
    2) compiler=("$1" "$2"); runner=$1;;
    *) exit 2;;
esac
run() {
    if [[ -n $runner ]]; then "$runner" "$work/position"; else "$work/position"; fi
}
cat "$root/stdlib/native/io.insi" "$root/stdlib/native/utf8.insi" \
    "$root/stdlib/editor/lsp-position.insi" "$root/compiler/tests/lsp-position.insi" \
    | "${compiler[@]}" > "$work/position"
chmod 700 "$work/position"
invalid_tail() { printf '%s\n' -1 -1 -1 -1 -1 -1 -1 -1; }
check() { printf '%b' "$1" | run | cmp - <(printf '%b\n' "$2"; invalid_tail); }
# ASCII, BMP, astral Unicode, CRLF, lone CR, lone LF and trailing empty line.
# Every returned location is mapped back, including all scalar boundaries.
check 'A\303\251\360\237\230\200\r\nB\344\270\255\rC\n' \
    '0:0,0:0\n1:0,1:1\n2:-1,-1:-1\n3:0,2:3\n4:-1,-1:-1\n5:-1,-1:-1\n6:-1,-1:-1\n7:0,4:7\n8:-1,-1:-1\n9:1,0:9\n10:1,1:10\n11:-1,-1:-1\n12:-1,-1:-1\n13:1,2:13\n14:2,0:14\n15:2,1:15\n16:3,0:16'
check '' '0:0,0:0'
check '\r\r\n\n' '0:0,0:0\n1:1,0:1\n2:-1,-1:-1\n3:2,0:3\n4:3,0:4'
# Same combining/tab/NUL fixture: column 3 is a real boundary at byte 4.
printf 'a\314\201\t\000' | run | cmp - <(printf '%s\n' '0:0,0:0' '1:0,1:1' '2:-1,-1:-1' '3:0,2:3' '4:0,3:4' '5:0,4:5' 4 -1 -1 -1 -1 -1 -1 -1)
# Invalid lead, incomplete scalar, overlong encoding, surrogate, out-of-range.
# Whole-document validation includes malformed bytes after a requested offset.
for bad in '\377' 'A\342\202' 'A\300\200' 'A\355\240\200' 'A\364\220\200\200'; do
    printf '%b' "$bad" > "$work/bad"
    size=$(wc -c < "$work/bad")
    run < "$work/bad" | cmp - <(for ((i=0; i<=size; i++)); do printf '%d:-1,-1:-1\n' "$i"; done; invalid_tail)
done
# Maximum portable document, including line and column 65536 beyond u16.
head -c 65536 /dev/zero | tr '\0' x | run | cmp - <(printf '%s\n' '0:0,0:0' '65536:0,65536:65536' 3 5 -1 -1 -1 -1 -1 -1)
head -c 65536 /dev/zero | tr '\0' '\n' | run | cmp - <(printf '%s\n' '0:0,0:0' '65536:65536,0:65536'; invalid_tail)
printf '%s\n' 'PASS: UTF-16 editor line/column mapping, boundary round trips, CR/LF/CRLF, Unicode, strict invalid positions and maximal 65536-byte documents.'
