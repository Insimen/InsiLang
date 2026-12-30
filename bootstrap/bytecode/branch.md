# Compile a conditional into scalar bytecode

These two InsiLang source files recognize and lower a small conditional
grammar: [the parser](branch-parse.insi) validates the source and
[the lowerer](branch-lower.insi) emits instructions for the unchanged
[scalar VM](README.md). Here is one [actual source snippet](branch_plain.insi):

```insi
if x != 0
    x*2
else
    x
```

Pass x separately when running the emitted program. This source gives
0 for x = 0 and 8 for x = 4. In the [edited snippet](branch_adjusted.insi),
only the zero case changes, to `x+4`. It now gives 4 for x = 0, and
still gives 8 for x = 4.

The exact grammar is an `if x != 0` line, one four-space-indented arm,
an `else` line and one four-space-indented arm. Each arm is `x` or
one compact operation on x: `x+d`, `x-d`, or `x*d`, where d is one
ASCII digit from 0 through 9. The final LF is optional. Other
comparisons, multiple operations, extra whitespace and nested
conditionals are not accepted.

## How the branch is resolved

`parse_branch(source)` returns two immutable integer descriptors in
source order: nonzero arm, then zero arm. Zero is the identity arm.
Otherwise a descriptor is `opcode + 4 * operand_byte`; opcode 1 is
addition, opcode 2 is multiplication, and subtraction uses the signed
i8 addition operand. Each descriptor is checked again by
`lower_branch(arms)`.

The first VM instruction is `JNZ`. Its zero fallthrough contains the
zero arm, then `RETURN`. Its target is the start of the nonzero arm,
which also ends with `RETURN`. The target is **2 plus the zero arm's
arithmetic instruction count**, not an embedded address. Changing
`x` to `x+4` in the zero arm changes the emitted target from 2 to 3
and lengthens the bytecode from 8 to 10 bytes. Both arms returning
the identity instead produce 6 bytes. The conditional uses the real
input accumulator, with no emulated unconditional jump.

| Source | Packed arms | Emitted program |
| --- | --- | --- |
| Original | `[10,0]` | `03 02 00 00 02 02 00 00` |
| Zero arm changed | `[10,17]` | `03 03 01 04 00 00 02 02 00 00` |

The two InsiLang stages stay within the existing 256 compiled-instruction
limit; the combined prototype did not. The documented host steps below
only move typed decimal arrays and serialize bytes to hex. The host does
not parse the branch, choose an arm, calculate the target or score inputs.

## Reproduce the stock file workflow

From the repository root on Linux x86-64 with GNU coreutils and awk:

```sh
(
    set -eu
    umask 077
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    pkg="$PWD/bootstrap/bytecode"
    work=$(mktemp -d ./.insi-branch-vm.XXXXXXXX)
    trap 'rm -rf -- "$work"' 0
    tr a-f A-F < bootstrap/launcher/linux-x86_64.hex \
        | basenc --base16 --decode > "$work/insi"
    if ! printf '%s  %s\n' 866e489b3cc1a2267dac5221e3360e2e27f5be413e930d2a72fad99bf3c222a8 \
        "$work/insi" | sha256sum --check --status; then
        printf '%s\n' 'InsiLang launcher checksum failed. Use the launcher file from this same Git revision.' >&2
        exit 2
    fi
    chmod 700 "$work/insi"
    cp -- "$pkg/branch-parse.insi" "$pkg/branch-lower.insi" "$pkg/scalar.insi" "$work/"
    cd "$work"

    source_record() {
        printf 'parse_branch(hex"%s")\n' "$(od -An -v -tx1 "$1" | tr -d '[:space:]')"
    }
    {
        source_record "$pkg/branch_plain.insi"
        source_record "$pkg/branch_adjusted.insi"
    } > source.txt
    ./insi run branch-parse.insi source.txt arms.txt
    printf '%s\n' '[10,0]' '[10,17]' > expected-arms.txt
    cmp -- expected-arms.txt arms.txt
    awk '
        /^\[[0-9]+,[0-9]+\]$/ { printf "lower_branch(%s)\n", $0; next }
        { exit 2 }
    ' arms.txt > lowering.txt

    ./insi run branch-lower.insi lowering.txt bytecode.txt
    awk '
        /^\[[0-9,]+\]$/ {
            count = split(substr($0, 2, length($0) - 2), bytes, ",")
            if (count != 6 && count != 8 && count != 10) exit 2
            for (item = 1; item <= count; item++) {
                if (bytes[item] !~ /^[0-9]+$/ || length(bytes[item]) > 3 || bytes[item] + 0 > 255)
                    exit 2
                printf "%02x", bytes[item]
            }
            printf "\n"
            next
        }
        { exit 2 }
    ' bytecode.txt > encoded.txt
    printf '%s\n' 0302000002020000 03030104000002020000 > expected-bytes.txt
    cmp -- expected-bytes.txt encoded.txt

    while IFS= read -r program; do
        printf 'run_vm(hex"%s", 0)\nrun_vm(hex"%s", 4)\n' "$program" "$program"
    done < encoded.txt > inputs.txt
    ./insi run scalar.insi inputs.txt scores.txt
    printf '%s\n' 0 8 4 8 > expected.txt
    cmp -- expected.txt scores.txt
    cat scores.txt

    reject() {
        model=$1 records=$2 artifact=$3 rc=0
        ./insi run "$model" "$records" "$artifact" 2> error.txt || rc=$?
        test "$rc" -eq 2 && test ! -e "$artifact"
        grep -F 'Invocation record 2:' error.txt
    }
    {
        head -n 1 source.txt
        printf '%s\n' 'parse_branch("if x")'
    } > bad-source.txt
    printf '%s\n' 'lower_branch([10,0])' 'lower_branch([0,1023])' > bad-arms.txt
    printf '%s\n' 'run_vm(hex"0302000002020000", 4)' \
        'run_vm(hex"0302000002020000", 2147483647)' > bad-input.txt
    reject branch-parse.insi bad-source.txt bad-arms.out
    reject branch-lower.insi bad-arms.txt bad-bytecode.out
    reject scalar.insi bad-input.txt bad-scores.out
)
```

Each stage keeps the existing framing, fuel, and file bounds. The
launcher does not publish a stage's result file if a later record in
that stage fails, and does not overwrite existing output. The VM still
checks all instructions and signed 32-bit arithmetic independently.

This is a checked conditional compiler slice, not general InsiLang
control flow. It does not implement nested branches, arbitrary
comparisons, function calls, higher-level types or an evaluator
rebuild. Further self-hosting work needs a common representation for
larger source, generation of the evaluator itself, and repeatable
clean builds with behavioral parity.
