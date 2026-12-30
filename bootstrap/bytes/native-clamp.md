# Resolve branch labels and build a native clamp

[The InsiLang linker slice](native-clamp.insi) resolves each branch
against an [ordered list of byte labels](native-clamp-layout.txt).
The result is a 392-byte Linux x86-64 program. It reads one signed
little-endian i32, clamps it to two supplied limits, and writes a
signed little-endian i64. For limits −20 and 30, its results for −64,
4 and 64 are **−20, 4 and 30**.

Each [body block](native-clamp-blocks.txt) occupies eight native bytes.
A relocatable branch has its opcode in byte six and its signed
displacement in byte seven (zero-based). The link input names the
origin and target by their label bytes, not by numeric offsets.
InsiLang finds both positions from the supplied order and computes
`8 * (target_slot - origin_slot - 1)`, relative to the end of the
actual instruction. It rejects missing or repeated referenced labels
and out-of-range distances instead of truncating them. The rel8 field
can encode −128 through 127; eight-byte alignment limits this layout's
largest positive displacement to 120.

## Run the repeatable build

From the repository root on Linux x86-64 with GNU coreutils and
`readelf`, run the bounded example. The directories are new and
temporary. Execute only the known local artifacts after verifying
their hashes.

```sh
(
    set -eu
    umask 077
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    pkg="$PWD/bootstrap/bytes"
    first=$(mktemp -d ./.insi-label-a.XXXXXXXX)
    second=$(mktemp -d ./.insi-label-b.XXXXXXXX)
    trap 'rm -rf -- "$first" "$second"' 0
    seed_hash=d2716b2e8394d7857a763152f4f8bf71a25f92595384bc5de8039f6291bcff8a
    base_hash=83fd91916ae9baf9d2be9cc10679e497e06a5d7cbdca58719c2908a6e890edf8
    moved_hash=762b4835f8700f5ae0c16efcc01d7e8e875c342f533d39e46d4c9fa49344de39
    limits_hash=3a1a9523cfc712aa5d486934f1a78a88016aef7d6c33ca14cc17407930f253ea

    check() {
        printf '%s  %s\n' "$1" "$2" | sha256sum --check --status
    }
    build() (
        target=$1 order=$2 lower=$3 upper=$4
        case "$order" in ''|*[!A-Za-z]*) exit 2;; esac
        case "$lower:$upper" in *[!0-9:-]*) exit 2;; esac
        tr 'a-f' 'A-F' < "$pkg/linux-x86_64.hex" | basenc --base16 --decode > "$target/seed"
        check "$seed_hash" "$target/seed"
        chmod 700 "$target/seed"
        encoded=$(printf '%s' "$order" | od -An -v -tx1 | tr -d '[:space:]')
        awk -v order="$order" '{
            key = $1
            if (defined[key]++) bad = 1
            sub(/^[^ ]+ /, "")
            block[key] = $0
        } END {
            if (bad) exit 2
            for (i = 1; i <= length(order); i++) {
                key = substr(order, i, 1)
                if (!(key in block) || used[key]++) exit 2
                print block[key]
            }
            for (key in block) if (!(key in used)) exit 2
        }' "$pkg/native-clamp-blocks.txt" > "$target/rows.raw"
        sed -e "s/LAYOUT/hex\"$encoded\"/" -e "s/LOW/$lower/" -e "s/HIGH/$upper/" \
            < "$target/rows.raw" > "$target/rows"
        split -l 4 -d -- "$target/rows" "$target/part-"
        : > "$target/text.bin"
        for part in "$target"/part-*; do
            {
                cat "$pkg/native-clamp.insi" &&
                    printf '%s\n' '%%' && cat "$part"
            } | "$target/seed" > "$target/words" || exit 2
            test "$(wc -c < "$target/words")" -eq "$((8 * $(wc -l < "$part")))"
            cat "$target/words" >> "$target/text.bin"
        done
        bytes=$(wc -c < "$target/text.bin")
        test "$bytes" -eq 216
        {
            cat "$pkg/native-affine-header.insi" &&
                printf '%s\n' '%%' &&
                sed "s/TEXT_WORDS/$((bytes / 8))/" "$pkg/native-affine-header.txt"
        } | "$target/seed" > "$target/header.bin" || exit 2
        test "$(wc -c < "$target/header.bin")" -eq 176
        cat "$target/header.bin" "$target/text.bin" > "$target/clamp"
    )
    result() {
        printf '%b' "$2" | "$1" | od -An -td8 | tr -d '[:space:]'
    }

    layout=$(cat "$pkg/native-clamp-layout.txt")
    build "$first" "$layout" -20 30
    build "$second" "$layout" -20 30
    cmp -- "$first/clamp" "$second/clamp"
    check "$base_hash" "$first/clamp"
    test "$(wc -c < "$first/clamp")" -eq 392
    readelf -hW -lW "$first/clamp"
    chmod 700 "$first/clamp"
    test "$(result "$first/clamp" '\300\377\377\377')" = -20
    test "$(result "$first/clamp" '\004\000\000\000')" = 4
    test "$(result "$first/clamp" '\100\000\000\000')" = 30

    moved=ABCDEFGHIJKLMNOPQRSTUVWabcd
    mkdir "$second/moved" "$second/limits"
    build "$second/moved" "$moved" -20 30
    check "$moved_hash" "$second/moved/clamp"
    chmod 700 "$second/moved/clamp"
    test "$(result "$second/moved/clamp" '\300\377\377\377')" = -20
    test "$(result "$second/moved/clamp" '\100\000\000\000')" = 30

    build "$second/limits" "$moved" -8 7
    check "$limits_hash" "$second/limits/clamp"
    chmod 700 "$second/limits/clamp"
    test "$(result "$second/limits/clamp" '\300\377\377\377')" = -8
    test "$(result "$second/limits/clamp" '\100\000\000\000')" = 7

    rc=0
    {
        cat "$pkg/native-clamp.insi"
        printf '%s\n' '%%' 'word(1)' 'branch_word(hex"41", [65,66], 0)'
    } | "$first/seed" > "$first/unresolved" 2> "$first/error" || rc=$?
    test "$rc" -eq 2 && test ! -s "$first/unresolved"
    grep -Fx 'Invocation record 2: Each branch label must be a byte and occur exactly once.' "$first/error"
)
```

The shell orders word records and transports the same label bytes to
each emitter run. It does not calculate a branch displacement. Moving
the low and high handlers to after the output code changes their
actual jumps back to the earlier output block; both paths still give
the same result. Changing the two limit values changes both emitted
compare/move operands and the native behavior. A separate test edits only
the InsiLang upper-limit emission and changes the native upper result
from 30 to 31 with the same input layout and model values. The header reuses the
[reviewed source from the affine step](native-affine.md).

## Boundaries and next step

The unchanged byte emitter accepts up to 64 label bytes. Every
relocation checks its two referenced labels; the example's build
also verifies that its ordered table contains every supplied block
exactly once. Small groups of output words are emitted independently
without increasing fuel or output caps. This is a fixed-word rel8
linker slice, not an arbitrary x86 assembler. It does not implement
variable-sized instructions, rel32, external symbols, or an evaluator
rebuild. The reviewed native scaffold uses only stdin, stdout and
exit; I/O can still block, and output is not transactional on an OS
write failure.

For a reproducible evaluator rebuild, the next missing pieces are a
reviewed source representation for variable-size instructions and
larger relocations, a source-owned parser and evaluator in that form,
and independent clean rebuilds with exact bytes and behavioral parity.
