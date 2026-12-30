# Compile a source expression into scalar bytecode

[affine.insi](affine.insi) parses a source byte view and emits canonical
instructions for the [InsiLang scalar VM](README.md). Change the expression
to change the actual instruction operands. The compiled program can then
run with different values of x without compiling it again.

An invocation record following the usual source divider:

```insi
compile_affine("x*5+30")
```

The result is `[2,5,1,30,0,0]`, or `02 05 01 1e 00 00` in hex:
`MUL 5`, `ADD 30`, `RETURN 0`. Changing the source to `x*-3-7` emits
`02 fd 01 f9 00 00`, representing the two signed operands in two's
complement. Executing each program with the same value, 400, gives
**2030** and **−1207**, respectively.

## Supported source

Use the exact compact form `x*factor+bias` or `x*factor-bias`, with no
spaces. The lowercase x is the sole input name. A factor can start
with a minus; the separator supplies the bias sign. Both magnitudes
use one to three ASCII digits. The resulting operands must each be
in the signed 8-bit range, −128 through 127. Leading zeros and negative
zero are accepted and serialize to the same canonical operands.
Unknown tokens, missing digits, oversized operands and trailing bytes
are rejected. This is a small real grammar, not the complete InsiLang
expression grammar.

The compiler's decimal scan carries its cursor and magnitude, then
checks the consumed span before packing the signed operand. The result
is always six integers between 0 and 255, in VM byte order. The format
never substitutes or embeds the runtime input value. The VM separately
validates all instructions and checks that its signed 32-bit values
and intermediate results fit before publishing a result. A case
that would fit only after an overflowing multiply is rejected.

## Reproduce the stock file workflow

Run this from the repository root on Linux x86-64 with GNU coreutils and
awk. It compiles two real expression records and runs each resulting
program with two independent inputs. The only adapter converts each
output byte to two hex digits for the VM invocation format. It does not
parse the expression, add or multiply input values, or interpret opcodes.

```sh
(
    set -eu
    umask 077
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    pkg="$PWD/bootstrap/bytecode"
    work=$(mktemp -d ./.insi-affine-vm.XXXXXXXX)
    trap 'rm -rf -- "$work"' 0
    tr a-f A-F < bootstrap/launcher/linux-x86_64.hex \
        | basenc --base16 --decode > "$work/insi"
    if ! printf '%s  %s\n' 866e489b3cc1a2267dac5221e3360e2e27f5be413e930d2a72fad99bf3c222a8 \
        "$work/insi" | sha256sum --check --status; then
        printf '%s\n' 'InsiLang launcher checksum failed. Use the launcher file from this same Git revision.' >&2
        exit 2
    fi
    chmod 700 "$work/insi"
    cp -- "$pkg/affine.insi" "$pkg/affine-cases.txt" "$pkg/scalar.insi" "$work/"
    cd "$work"

    ./insi run affine.insi affine-cases.txt bytecode.txt
    awk '
        /^\[[0-9,]+\]$/ {
            count = split(substr($0, 2, length($0) - 2), bytes, ",")
            if (count != 6) exit 2
            for (item = 1; item <= 6; item++) {
                if (bytes[item] !~ /^[0-9]+$/ || length(bytes[item]) > 3 || bytes[item] + 0 > 255)
                    exit 2
                printf "%02x", bytes[item]
            }
            printf "\n"
            next
        }
        { exit 2 }
    ' bytecode.txt > encoded.txt
    printf '%s\n' 0205011e0000 02fd01f90000 > expected-bytes.txt
    cmp -- encoded.txt expected-bytes.txt
    while read -r code; do
        printf 'run_vm(hex"%s", 400)\nrun_vm(hex"%s", -400)\n' "$code" "$code"
    done < encoded.txt > inputs.txt

    ./insi run scalar.insi inputs.txt scores.txt
    printf '%s\n' 2030 -1970 -1207 1193 > expected.txt
    cmp -- expected.txt scores.txt
    cat scores.txt

    printf '%s\n' 'compile_affine("x*5+30")' 'compile_affine("x*129+0")' > bad-formula.txt
    rc=0
    ./insi run affine.insi bad-formula.txt bad-bytecode.txt 2> compile.err || rc=$?
    test "$rc" -eq 2 && test ! -e bad-bytecode.txt
    grep -F 'Invocation record 2: Expected one to three digits forming a signed byte.' compile.err

    printf '%s\n' 'run_vm(hex"0205011e0000", 400)' \
        'run_vm(hex"0205011e0000", 2147483647)' > bad-input.txt
    rc=0
    ./insi run scalar.insi bad-input.txt bad-scores.txt 2> vm.err || rc=$?
    test "$rc" -eq 2 && test ! -e bad-scores.txt
    grep -F 'Invocation record 2: VM value is outside the signed 32-bit range.' vm.err
)
```

Both commands retain the stock file launcher's refusal to overwrite
a destination. They use the existing immutable seed, input/data limits,
and bounded file and evaluation behavior. A late source failure never
publishes an earlier bytecode record. A late VM failure never publishes
earlier scores. A compiler frame still shares the existing 8,192-work
budget and 64-vector-lane output budget; do not assume every record
count will fit.

This closes a small source → bytecode → VM path written in InsiLang.
It does not compile branches, general expressions or the evaluator itself.
A broader parser and representation, complete lowering and evaluation,
and two independently reproducible full evaluator builds with behavioral
parity are separate work.
