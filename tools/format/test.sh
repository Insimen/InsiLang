#!/usr/bin/env bash
# Direct wrapper conformance. Runs only the verified formatter and compiler.
set -euo pipefail
export LC_ALL=C
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
fmt=$root/tools/format/insi-format
cat > "$work/source.insi" <<'INSI'
 // arbitrary comment indentation: "unterminated
fn choose (n : int) -> int
    if n==0
        -2
    else
        3
fn main( n )
    let data  =  [ 65 , 66 ]
    let text="a==b //  keep  "  // leave this  exactly
    let total = for i in 0..2 with s=0
        s+at(data,i)
    let out=copy8( 0, text )
    let sent=send(out,total -65)
    out+1
INSI
# Use CRLF and no final newline in the unformatted snapshot.
sed 's/$/\r/' "$work/source.insi" > "$work/crlf.insi"
head -c "$(($(wc -c < "$work/crlf.insi") - 2))" "$work/crlf.insi" > "$work/raw.insi"
cp "$work/raw.insi" "$work/unmodified"
cat > "$work/expected" <<'INSI'
 // arbitrary comment indentation: "unterminated
fn choose (n: int) -> int
    if n == 0
        -2
    else
        3
fn main(n)
    let data = [65, 66]
    let text = "a==b //  keep  " // leave this  exactly
    let total = for i in 0..2 with s = 0
        s + at(data, i)
    let out = copy8(0, text)
    let sent = send(out, total -65)
    out + 1
INSI
status=0
"$fmt" --check "$work/raw.insi" > "$work/check" 2> "$work/diagnostic" || status=$?
test "$status" = 1
test ! -s "$work/check"
grep -Fx 'insi-format: source needs formatting' "$work/diagnostic"
"$fmt" --stdout "$work/raw.insi" > "$work/formatted"
cmp "$work/formatted" "$work/expected"
cmp "$work/raw.insi" "$work/unmodified"
"$fmt" --check "$work/formatted" > "$work/check"
test ! -s "$work/check"
"$fmt" --stdout "$work/formatted" | cmp - "$work/formatted"
# Invalid source/grammar, indentation, binary input, and portable input bound.
reject() {
    local status=0
    "$fmt" --stdout "$1" > "$work/out" 2> "$work/err" || status=$?
    test "$status" = 2
    test ! -s "$work/out"
    status=0
    "$fmt" --check "$1" > "$work/out" 2> "$work/err" || status=$?
    test "$status" = 2
    test ! -s "$work/out"
}
for expr in '1 / / 2' 'n = = 1' '"x' 'unknown(n)' '1 . . 2'; do
    printf 'fn main(n)\n    %s\n' "$expr" > "$work/invalid"
    reject "$work/invalid"
done
printf 'fn main(n)\n  1\n' > "$work/invalid"
reject "$work/invalid"
printf 'fn main(n)\n\t1\n' > "$work/invalid"
reject "$work/invalid"
printf 'fn main(n)\n    1\000\n' > "$work/invalid"
reject "$work/invalid"
head -c 65537 /dev/zero > "$work/invalid"
reject "$work/invalid"
# A valid original exactly at the source bound may expand past it.
printf 'fn main(n)\n    0\n//' > "$work/full"
head -c "$((65536 - $(wc -c < "$work/full")))" /dev/zero | tr '\000' x >> "$work/full"
test "$(wc -c < "$work/full")" = 65536
reject "$work/full"
reject "$work/missing"
printf '%s\n' 'PASS: verified CLI check/stdout, CRLF, idempotence, exact output, input preservation and refusal.'
