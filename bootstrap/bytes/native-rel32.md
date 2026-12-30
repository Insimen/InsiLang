# Link variable-size native blocks with rel32

[The InsiLang linker](native-rel32.insi) resolves native branch labels from
an ordered byte layout, without assuming any alignment. Its sample builds
a 431-byte Linux x86-64 program, with 255 bytes of native text. The program
reads exactly one signed little-endian i32 from stdin and returns one
signed little-endian i64. The two [source expressions](native-rel32-model.txt)
define numerator functions for nonnegative and negative input,
respectively. The native program divides by 100, truncating toward zero.
With the checked-in expressions, −400, 0 and 400 return **−12, 0 and 20**.

A layout holds 1–12 pairs of bytes: named block and size (1–48 native
bytes). The linker rejects duplicate labels anywhere in the layout,
unresolved labels, malformed layouts, and displacement fields outside
their origin block. A fixup names (origin label, target label, byte after
the field within the origin block), independent of the branch opcode's
size or alignment. InsiLang computes the prefix length for each label
and subtracts the instruction's next byte address:

> displacement = start(target) − start(origin) − field_end_in_origin

The emitter returns the signed value as an eight-byte word; the build
takes its low four bytes in little-endian order. The total text is at
most 576 bytes, so any accepted distance fits signed rel32 without
truncation (a conservative bound is −576 through 572). The example
uses an explicit [block template table](native-rel32-blocks.txt);
the launcher below frames records and copies literal bytes, but never
calculates a signed displacement. Fields marked with an at-sign are
relocations; the other template fields are literal hex or named score
operands. The operands reuse the [affine source compiler](native-affine.md);
its per-coefficient range remains −999 to 999.

In the original layout, the jump for a negative input ends at text byte
35 and reaches label N at byte 237: **+202**, beyond rel8. That
handler jumps **−197** back to shared normalization. The read loop uses
a backward branch and handles fragmented input. Reordering the same
blocks changes N's jump to **+137** and leaves the result unchanged.
Changing the coefficient expressions changes the actual native result.

## Build and run the verified local artifacts

Run from the repository root on Linux x86-64 with GNU coreutils, awk and
readelf. The script uses clean scratch directories and executes only
the sample bytes after checking the pinned digests.

```sh
(
    set -eu
    umask 077
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    pkg="$PWD/bootstrap/bytes"
    first=$(mktemp -d ./.insi-rel32-a.XXXXXXXX)
    second=$(mktemp -d ./.insi-rel32-b.XXXXXXXX)
    trap 'rm -rf -- "$first" "$second"' 0
    seed_hash=d2716b2e8394d7857a763152f4f8bf71a25f92595384bc5de8039f6291bcff8a
    base_hash=b138c40cb4b630f465fc8d5ba7d63eb9781350827db00ef4c68c6280c3908d02
    moved_hash=9ccc9c1f5b3348700c4c218660a2a858dee8ea4c699023b509a251d11efcd7b2
    changed_hash=976e48086dde7a92a7a34b49d519b986b84e25ac58dccb208e698380e24bf69d

    check() {
        printf '%s  %s\n' "$1" "$2" | sha256sum --check --status
    }
    hexadecimal() { od -An -v -tx1 | tr -d '[:space:]'; }
    decode() { tr 'a-f' 'A-F' | basenc --base16 --decode; }

    emit() {
        {
            cat "$pkg/$1" && printf '%s\n' '%%'
            shift
            printf '%s\n' "$@"
        } | "$target/seed"
    }

    build() (
        target=$1 order=$2 nonnegative=$3 negative=$4
        case "$order" in *[!A-Z]*|''|[!E]*) exit 2;; esac
        decode < "$pkg/linux-x86_64.hex" > "$target/seed"
        check "$seed_hash" "$target/seed"
        chmod 700 "$target/seed"
        awk -v order="$order" -v indexfile="$target/index" '
            NF < 2 { bad = 1 }
            {
                key = $1
                if (key !~ /^[A-Z]$/ || ++defined[key] != 1) bad = 1
                for (i = 2; i <= NF; i++) {
                    if ($i ~ /^[@][A-Z]$/ || $i ~ /^[+-][ma]$/) size[key] += 4
                    else if ($i ~ /^[0-9a-f]+$/ && length($i) % 2 == 0)
                        size[key] += length($i) / 2
                    else bad = 1
                    field[key] = field[key] sprintf("%s %s %d\n", key, $i, size[key])
                }
                if (size[key] < 1 || size[key] > 48) bad = 1
            }
            END {
                if (bad || length(order) > 12) exit 2
                for (i = 1; i <= length(order); i++) {
                    key = substr(order, i, 1)
                    if (!(key in defined) || used[key]++) exit 2
                    printf "%s %02x\n", key, size[key] > indexfile
                    printf "%s", field[key]
                }
                for (key in defined) if (!(key in used)) exit 2
            }
        ' "$pkg/native-rel32-blocks.txt" > "$target/fields"

        layout=
        while read -r symbol length; do
            layout="$layout$(printf '%s' "$symbol" | hexadecimal)$length"
        done < "$target/index"
        view="hex\"$layout\""
        emit native-rel32.insi "image_size($view)" > "$target/size"
        test "$(wc -c < "$target/size")" -eq 8

        for role in positive negative; do
            case "$role" in
                positive) model=$(printf '%s' "$nonnegative" | hexadecimal);;
                negative) model=$(printf '%s' "$negative" | hexadecimal);;
            esac
            emit native-affine-text.insi "multiplier_word(hex\"$model\")" \
                "bias_word(hex\"$model\")" > "$target/$role"
            test "$(wc -c < "$target/$role")" -eq 16
        done

        : > "$target/text"
        while read -r origin token end; do
            case "$token" in
                @*)
                    site=$(printf '%d' "'$origin")
                    dest=$(printf '%d' "'${token#@}")
                    emit native-rel32.insi "rel32($view, [$site,$dest,$end])" > "$target/field"
                    test "$(wc -c < "$target/field")" -eq 8
                    head -c 4 "$target/field";;
                +m) dd bs=1 skip=4 count=4 status=none < "$target/positive";;
                +a) dd bs=1 skip=12 count=4 status=none < "$target/positive";;
                -m) dd bs=1 skip=4 count=4 status=none < "$target/negative";;
                -a) dd bs=1 skip=12 count=4 status=none < "$target/negative";;
                *)  printf '%s' "$token" | decode;;
            esac >> "$target/text"
        done < "$target/fields"
        test "$(wc -c < "$target/text")" -eq 255
        test "$(od -An -tu8 "$target/size" | tr -d '[:space:]')" -eq 431

        {
            cat "$pkg/native-affine-header.insi" &&
                printf '%s\n' '%%' &&
                sed 's/TEXT_WORDS/1/' "$pkg/native-affine-header.txt"
        } | "$target/seed" > "$target/header"
        test "$(wc -c < "$target/header")" -eq 176
        {
            head -c 96 "$target/header"
            cat "$target/size" "$target/size"
            tail -c 64 "$target/header"
            cat "$target/text"
        } > "$target/score"
    )

    score() {
        printf '%b' "$2" | "$1" | od -An -td8 | tr -d '[:space:]'
    }

    order=$(cat "$pkg/native-rel32-layout.txt")
    positive=$(sed -n '1p' "$pkg/native-rel32-model.txt")
    negative=$(sed -n '2p' "$pkg/native-rel32-model.txt")
    build "$first" "$order" "$positive" "$negative"
    build "$second" "$order" "$positive" "$negative"
    cmp -- "$first/score" "$second/score"
    check "$base_hash" "$first/score"
    readelf -hW -lW "$first/score"
    chmod 700 "$first/score"
    test "$(score "$first/score" '\160\376\377\377')" = -12
    test "$(score "$first/score" '\220\001\000\000')" = 20
    test "$(score "$first/score" '\000\000\000\000')" = 0

    moved=ENRUDPFSCWT
    mkdir "$second/moved" "$second/changed"
    build "$second/moved" "$moved" "$positive" "$negative"
    check "$moved_hash" "$second/moved/score"
    chmod 700 "$second/moved/score"
    test "$(score "$second/moved/score" '\160\376\377\377')" = -12
    test "$(score "$second/moved/score" '\220\001\000\000')" = 20

    build "$second/changed" "$moved" 'x*-7+109' 'x*4+42'
    check "$changed_hash" "$second/changed/score"
    chmod 700 "$second/changed/score"
    test "$(score "$second/changed/score" '\160\376\377\377')" = -15
    test "$(score "$second/changed/score" '\220\001\000\000')" = -26

    rc=0
    printf '\001\002\003' | "$first/score" > "$first/short" || rc=$?
    test "$rc" -eq 2 && test ! -s "$first/short"
    rc=0
    printf '\001\002\003\004\005' | "$first/score" > "$first/long" || rc=$?
    test "$rc" -eq 2 && test ! -s "$first/long"

    rc=0
    target=$first emit native-rel32.insi \
        'image_size(hex"41084205")' 'rel32(hex"41084205", [65,90,4])' \
        > "$first/unresolved" 2> "$first/error" || rc=$?
    test "$rc" -eq 2 && test ! -s "$first/unresolved"
    grep -Fx 'Invocation record 2: Each branch label must be a byte and occur exactly once.' "$first/error"
)
```

## Scope and next step

The binary has one read/execute file mapping and a non-executable stack,
no dynamic loader, and only read, write and exit syscalls. Its scratch
stack reservation is 16 bytes, not an RSS measurement. External I/O may
block, and the final output is not transactional if the OS fails during
a partial write. The linker validates a small explicit format, not
arbitrary native instructions, template correctness, external symbols
or a general assembler. The fixed sample uses label starts, not
arbitrary target addends. The expected digests verify these known local
artifacts; they do not establish trust in changed templates.

The machine-code seed, earlier [affine compiler](native-affine.md), and
[rel8 clamp](native-clamp.md) remain unchanged. This proves deterministic
layout and fixups for the sample native programs. It does not rebuild
the InsiLang evaluator. A reviewed source parser and VM representation,
compilation of that representation, two clean evaluator rebuilds, and
behavioral parity with the frozen evaluator are still missing.
