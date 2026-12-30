# Execute reviewable scalar bytecode in InsiLang

Call `run_vm(program, input)` in [scalar.insi](scalar.insi) to run a byte program
against a separate integer. The InsiLang VM validates the whole program, bounds
execution, and returns one checked signed integer. It never branches on fixture names.
Run it in the existing [vector-cache evaluator](../vector-cache/README.md) without
changing the seed or file launcher. Put the call after the `%%` source divider.

```insi
run_vm(hex"0205011e0000", 400)
```

It returns **2030**: multiply 400 by 5, add 30, then return. The same bytes
run with −400 return **−1970**. The [direct InsiLang functions](reference.insi)
provide independent source references for the affine, conditional and
countdown examples.

## Reviewed instruction format

These four operations are the experimental **scalar VM v0** compatibility
boundary. The [optional stored packet and cross-VM golden gate](v0/README.md)
identify v0 without changing this raw invocation format.

A program is 1–32 instructions, two bytes each: opcode followed by operand.
Instruction indices are zero-based. The accumulator starts with the supplied
signed 32-bit input; each arithmetic result must still fit that range.

| Opcode | Instruction | Operand and effect |
| --- | --- | --- |
| `00` | `RETURN` | Must be zero. Return the accumulator and stop. |
| `01` | `ADD` | Signed i8 (−128 through 127). Add to the accumulator. |
| `02` | `MUL` | Signed i8. Multiply the accumulator. |
| `03` | `JNZ` | Unsigned absolute instruction index within this program. Jump there when the accumulator is nonzero; otherwise advance. |

Before it reads an instruction, the verifier checks that the immutable byte
view contains 2 to 64 bytes in complete pairs. It then validates all rows
against that fixed instruction count. The last row must be `RETURN 00`.
Earlier returns are allowed, but unknown opcodes, bad return operands and
out-of-range jumps are rejected even when unreachable. The runner also
rejects incorrect view types and byte views over its 64-byte limit.
A failure has no result.

The immutable transition state fits in one signed 64-bit value. Its high
part is the instruction index; its low 32 bits encode the signed
accumulator with a 2³¹ bias. Checked arithmetic occurs before packing.
Once the machine reaches return, the remaining fold iterations leave its
state unchanged.
The implementation allows up to **48 non-return transitions** per
invocation, counting arithmetic and taken or untaken jumps, with a
separate seed-level budget of 8,192 work units across the entire input
frame; several high-work inputs can exhaust the outer budget even when each
would finish alone. For `01ff03000000` (subtract one; jump to zero while nonzero;
return), input 24 uses all 48 transitions and returns zero; input 25 fails
instead of running longer. All views stay under the unchanged seed
bounds: at most 64 program bytes, 4,096 total framed bytes, and 12 KiB
fixed writable scratch plus the process stack. These are not RSS or
wall-clock limits.

The verifier has one top-level guard per helper in this seed dialect.
The shape check is positive only for 1–32 complete rows. At instruction
level, each quotient in the error sum is nonnegative. Factors of 256
suppress checks that do not apply because opcode and operand bytes are
at most 255. The checked row count is nonzero before any division.
For a jump, `1 + value * value` fits in signed 64 bits and its integer
reciprocal is 1 only when the accumulator is zero. The example API is `run_vm`; the helpers are not VM entry points.

## Reproduce the checks

From the repository root on Linux x86-64 with GNU coreutils:

```sh
(
    set -eu
    umask 077
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    work=$(mktemp -d ./.insi-scalar-vm.XXXXXXXX)
    trap 'rm -rf -- "$work"' 0
    tr a-f A-F < bootstrap/vector-cache/linux-x86_64.hex \
        | basenc --base16 --decode > "$work/seed"
    printf '%s  %s\n' d2d4ba495bd1a0643750cd09a2e582a8f1cec1347d32e5e1f69037c8e2eb3bd5 \
        "$work/seed" | sha256sum --check --status
    chmod 700 "$work/seed"
    {
        cat bootstrap/bytecode/scalar.insi &&
            printf '%s\n' '%%' && cat bootstrap/bytecode/cases.txt
    } | "$work/seed" > "$work/vm"
    {
        cat bootstrap/bytecode/reference.insi &&
            printf '%s\n' '%%' 'affine(-400)' 'affine(400)' 'choose(0)' 'choose(-9)'
    } | "$work/seed" > "$work/reference"
    printf '%s\n' -1970 2030 7 -18 > "$work/expected"
    cmp -- "$work/expected" "$work/vm"
    cmp -- "$work/reference" "$work/vm"
    cat "$work/vm"

    {
        cat bootstrap/bytecode/scalar.insi &&
            printf '%s\n' '%%' 'run_vm(hex"01ff03000000", 24)'
    } | "$work/seed" > "$work/bound"
    {
        cat bootstrap/bytecode/reference.insi && printf '%s\n' '%%' 'countdown(24)'
    } | "$work/seed" > "$work/bound-reference"
    cmp -- "$work/bound-reference" "$work/bound"
    test "$(cat "$work/bound")" = 0

    reject() {
        code=$1 number=$2 message=$3 rc=0
        {
            cat bootstrap/bytecode/scalar.insi &&
                printf '%s\n' '%%' 'run_vm(hex"0000", 1)' "run_vm(hex\"$code\", $number)"
        } | "$work/seed" > "$work/output" 2> "$work/error" || rc=$?
        test "$rc" -eq 2 && test ! -s "$work/output"
        grep -Fx "Invocation record 2: $message" "$work/error"
    }
    shape='VM program must contain 2 to 64 bytes in whole instructions.'
    reject '' 0 "$shape"
    reject 00 0 "$shape"
    reject 000000 0 "$shape"
    reject 01ff03000000 25 'VM fuel exhausted before return.'
    reject 01010000 2147483647 'VM value is outside the signed 32-bit range.'
    reject 03020000 0 'Invalid VM opcode, operand, return, or jump target.'
    reject 000004000000 1 'Invalid VM opcode, operand, return, or jump target.'
)
```

The ordinary file command from the [launcher guide](../launcher/README.md)
can also use these exact model and input files. Copy them to separate
local filenames in one working directory, then run
`insi run scalar.insi cases.txt scores.txt`. It publishes no output file
if a later instruction or invocation fails, and does not replace an
existing file. No bytecode program has host file or network access.

## What this does not yet do

This is an independently reviewable first evaluator component: a new
instruction format and interpreter that run on the existing native
bootstrap. It is not that bootstrap's opaque internal bytecode.
The [affine compiler](affine.md) and [conditional compiler](branch.md)
lower narrow source grammars into this bytecode. There is no general expression stack, division
opcode, calls, strings or vector values. The [native scalar VM component](../native-vm/README.md)
is a separately generated implementation of these same four operations,
not an automatic translation of this file. A real evaluator
rebuild still needs a parser and lowering path into a complete reviewed
representation, generation of the evaluator itself, two clean
byte-identical builds, and behavioral parity with the existing tool.
