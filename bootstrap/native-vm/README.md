# Generate the native scalar VM component

Build a **576-byte Linux x86-64 executable** for the four operations in the [reviewed
scalar VM](../bytecode/README.md). The existing binary emitter runs the [InsiLang
encoders](encode.insi), [instruction layout](listing.txt), and [rel32
fixups](layout.insi) to build it. The generated program neither copies a prebuilt VM
nor loads the emitter at runtime.

The format is one signed little-endian i32 input, then 2–64 program
bytes, then EOF. Each program instruction is two bytes. On success
the component writes exactly one signed little-endian i64 result.
Invalid programs, arithmetic overflow or exhausted VM fuel stop
with status 2 and no result. This small binary protocol has no text
diagnostics or multi-record mode. Values outside i32 are not
representable in its input frame.

## Reviewed dispatch

The validator scans **every** instruction before execution. It rejects
unknown opcodes, nonzero RETURN operands, out-of-range JNZ targets,
odd or oversized programs, and programs that do not end in RETURN.
Inputs are not executed as machine instructions. The dispatch uses the
same four definitions as the InsiLang implementation:

| Opcode | Effect |
| --- | --- |
| 0 | Return the accumulator; operand must be zero. |
| 1 | Checked signed i32 addition with a signed i8 operand. |
| 2 | Checked signed i32 multiplication with a signed i8 operand. |
| 3 | When the accumulator is nonzero, jump to the unsigned absolute instruction index; otherwise advance. |

The immutable buffered program is read on each step. After full
validation, the only possible cursor transitions are to a checked
absolute target or to the next instruction before the final return.
The accumulator stays in EBX, the instruction index in ECX, and
the remaining fuel in EBP. RETURN is checked before charging another
transition. A 24-count loop can use all 48 transitions and return;
the 25-count loop fails. The two signed arithmetic paths reject
the hardware overflow flag before reaching the output block.

The [listing](listing.txt) uses declared byte lengths plus typed
calls such as `reg([72,131],[5,4],80)` and symbolic branch targets.
InsiLang constructs prefixes, opcodes, ModR/M and SIB fields,
immediates, signed displacements and the final branch encodings.
Field groups represent the instruction, not chunks copied from an
existing executable. The shell orders the supplied records, counts
widths and transports the emitted bytes. It does not validate or
execute the VM, calculate a native branch displacement, or choose
an x86 operand encoding.

The byte linker allows 1–16 unique byte labels with 1–96 native
bytes per block (at most 1,536 text bytes). The build verifies the
whole layout once, then each fixup checks its two referenced labels
and field bounds against those same immutable layout bytes. This
keeps each invocation under the unchanged emitter work limit. For
an independent review, the important blocks are:

| Blocks | Role |
| --- | --- |
| E, R, H | Entry, bounded stdin reads with an extra-byte sentinel, frame and last-opcode checks. |
| V, J, N | Validate all instructions, check jump targets, then initialize evaluation. |
| X, M, B, S | Charge fuel, dispatch checked arithmetic or a VM jump, and advance the cursor. |
| O, W, F, Z | Form the result only after valid return, robust stdout writes, failure, and exit. |

## Build and test on Linux x86-64

Run from the repository root with GNU coreutils, awk and readelf.
Each build uses its own scratch directory and the exact pinned
binary-output seed. Execute only the reviewed output with its expected SHA-256. For the
[scalar VM v0 compatibility gate](../bytecode/v0/README.md), set
`INSI_NATIVE_VM_OUT` to a new path on this filesystem before running the
recipe. The checked baseline will be linked there without replacement.

```sh
(
    set -eu
    umask 077
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    pkg="$PWD/bootstrap/native-vm"
    bytes="$PWD/bootstrap/bytes"
    first=$(mktemp -d ./.insi-native-vm-a.XXXXXXXX)
    second=$(mktemp -d ./.insi-native-vm-b.XXXXXXXX)
    trap 'rm -rf -- "$first" "$second"' 0
    seed_hash=d2716b2e8394d7857a763152f4f8bf71a25f92595384bc5de8039f6291bcff8a
    baseline_hash=c4f10a13ce52f32742e694bef0a908ccb5b9619834064fdb411985803e72d537
    moved_hash=d9ac0c03933b136b0dbd08d61a285dd5977e7343897b20c673e91e7cfd4b817e
    mutation_hash=9158a13096a30b7b50f35b7c8ad808efc2168303aef077d45540d53b7518a8d2

    check() {
        printf '%s  %s\n' "$1" "$2" | sha256sum --check --status
    }

    emit() {
        {
            cat "$1" && printf '%s\n' '%%'
            shift
            printf '%s\n' "$@"
        } | "$target/seed"
    }

    build() (
        target=$1 order=$2 encoder=$3
        case "$order" in *[!A-Z]*|''|[!E]*) exit 2;; esac
        tr a-f A-F < "$bytes/linux-x86_64.hex" | basenc --base16 --decode > "$target/seed"
        check "$seed_hash" "$target/seed"
        chmod 700 "$target/seed"
        awk -v order="$order" -v indexfile="$target/index" '
            NF != 3 { bad = 1; next }
            {
                key = $1; width = $2
                if (key !~ /^[A-Z]$/ || width !~ /^[2-7]$/) bad = 1
                if ($3 ~ /^@[0-9]+:[A-Z]$/) {
                    split(substr($3, 2), field, ":")
                    if (field[1] > 16 || width != (field[1] ? 6 : 5)) bad = 1
                } else if ($3 !~ /^(reg|memory|move|system|fuel)\(/) bad = 1
                size[key] += width
                lines[key] = lines[key] sprintf("%s %d %s %d\n", key, width, $3, size[key])
            }
            END {
                if (bad || length(order) > 16) exit 2
                for (i = 1; i <= length(order); i++) {
                    key = substr(order, i, 1)
                    if (!(key in size) || used[key]++ || size[key] < 1 || size[key] > 96) exit 2
                    printf "%s %02x\n", key, size[key] > indexfile
                    printf "%s", lines[key]
                }
                for (key in size) if (!(key in used)) exit 2
            }
        ' "$pkg/listing.txt" > "$target/rows"

        layout=
        while read -r symbol length; do
            label=$(printf '%s' "$symbol" | od -An -v -tx1 | tr -d '[:space:]')
            layout="$layout$label$length"
        done < "$target/index"
        view="hex\"$layout\""
        emit "$pkg/layout.insi" "image_size($view)" > "$target/size"
        test "$(wc -c < "$target/size")" -eq 8
        test "$(od -An -tu8 "$target/size" | tr -d '[:space:]')" -eq 576

        : > "$target/text"
        while read -r origin width row end; do
            case "$row" in
                @*)
                    fields=${row#@}
                    kind=${fields%:*}
                    target_label=${fields#*:}
                    site=$(printf '%d' "'$origin")
                    dest=$(printf '%d' "'$target_label")
                    emit "$pkg/layout.insi" "rel32($view, [$site,$dest,$end])" > "$target/delta"
                    test "$(wc -c < "$target/delta")" -eq 8
                    displacement=$(od -An -td8 "$target/delta" | tr -d '[:space:]')
                    row="branch($kind,$displacement)";;
            esac
            emit "$encoder" "$row" > "$target/word"
            test "$(wc -c < "$target/word")" -eq 8
            head -c "$width" "$target/word" >> "$target/text"
        done < "$target/rows"
        test "$(wc -c < "$target/text")" -eq 400
        {
            cat "$bytes/native-affine-header.insi" &&
                printf '%s\n' '%%' &&
                sed 's/TEXT_WORDS/1/' "$bytes/native-affine-header.txt"
        } | "$target/seed" > "$target/header"
        test "$(wc -c < "$target/header")" -eq 176
        {
            head -c 96 "$target/header"
            cat "$target/size" "$target/size"
            tail -c 64 "$target/header"
            cat "$target/text"
        } > "$target/vm"
    )

    value() {
        printf '%b' "$2" | "$1" | od -An -td8 | tr -d '[:space:]'
    }
    refuse() {
        rc=0
        printf '%b' "$2" | "$1" > "$first/rejected" || rc=$?
        test "$rc" -eq 2 && test ! -s "$first/rejected"
    }

    order=$(cat "$pkg/order.txt")
    build "$first" "$order" "$pkg/encode.insi"
    build "$second" "$order" "$pkg/encode.insi"
    cmp -- "$first/vm" "$second/vm"
    check "$baseline_hash" "$first/vm"
    readelf -hW -lW "$first/vm"
    chmod 700 "$first/vm"
    test "$(value "$first/vm" '\220\001\000\000\002\005\001\036\000\000')" = 2030
    test "$(value "$first/vm" '\160\376\377\377\002\005\001\036\000\000')" = -1970
    test "$(value "$first/vm" '\000\000\000\000\003\003\001\004\000\000\002\002\000\000')" = 4
    test "$(value "$first/vm" '\004\000\000\000\003\003\001\004\000\000\002\002\000\000')" = 8
    test "$(value "$first/vm" '\030\000\000\000\001\377\003\000\000\000')" = 0
    refuse "$first/vm" '\031\000\000\000\001\377\003\000\000\000'
    refuse "$first/vm" '\377\377\377\177\001\001\000\000'
    refuse "$first/vm" '\004\000\000\000\000\000\004\000\000\000'
    refuse "$first/vm" '\004\000\000\000\003\377\000\000'
    refuse "$first/vm" '\004\000\000\000\000'

    mkdir "$second/moved" "$second/edited"
    build "$second/moved" EZXMWOSVJNFHRB "$pkg/encode.insi"
    check "$moved_hash" "$second/moved/vm"
    chmod 700 "$second/moved/vm"
    test "$(value "$second/moved/vm" '\220\001\000\000\002\005\001\036\000\000')" = 2030
    test "$(value "$second/moved/vm" '\030\000\000\000\001\377\003\000\000\000')" = 0

    sed 's/256 \* 48/256 * 47/' "$pkg/encode.insi" > "$second/edited/encoder.insi"
    build "$second/edited" "$order" "$second/edited/encoder.insi"
    check "$mutation_hash" "$second/edited/vm"
    chmod 700 "$second/edited/vm"
    test "$(value "$second/edited/vm" '\027\000\000\000\001\377\003\000\000\000')" = 0
    refuse "$second/edited/vm" '\030\000\000\000\001\377\003\000\000\000'

    if test -n "${INSI_NATIVE_VM_OUT:-}"; then
        ln -T -- "$first/vm" "$INSI_NATIVE_VM_OUT"
    fi
)
```

The reordered build changes real relative branch bytes without
changing VM semantics. The last build changes the InsiLang fuel
emitter, not the native machine listing or input. It demonstrates
a one-byte change to the generated limit with the expected new
failure boundary.

## Limits and remaining work

The component's native text is 400 bytes. It reserves 80 stack bytes
and uses at most 69 for input or eight for output. Its single file
mapping is read/execute, with a non-executable stack and no loader.
The emitted code only calls read, write and exit. These facts do not
measure RSS or establish a sandbox or wall deadline. Host stdio can
block, and OS output failure can interrupt a final write. The
trusted generation recipe is for this reviewed listing, not a
general assembler to run on untrusted native templates.

This is a native implementation of a real VM component generated
from reviewable InsiLang encoders and a typed symbolic listing. It is
not automatic translation of the entire InsiLang evaluator: the full
source parser, richer types and call frames, atomic batch and
diagnostic protocol, complete generation path, and parity of a
reproducible full evaluator build remain open. The normal launcher,
reviewable VM and all prebuilt seeds are unchanged.
