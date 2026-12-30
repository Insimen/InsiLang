# Calculate an expression in one InsiLang invocation

[The source](expression.insi) handles one to three unsigned decimal
operands, one to three digits each, joined by `+` or `*`.
Multiplication has precedence. No spaces, signs or parentheses are
accepted in this slice.

```insi
calculate("2+3*4")
```

Result: **14**. `calculate("2*3+4")` gives **10**,
`calculate("4*5")` gives **20**, and `calculate("7")` gives **7**.

## Try the file command

On Linux x86-64, [unpack the development launcher](../launcher/README.md#unpack-and-try-it)
first. From the repository root:

```sh
(
    set -eu
    work=$(mktemp -d ./.insi-expression.XXXXXXXX)
    cp -- bootstrap/vector-cache/expression.insi "$work/expression.insi"
    printf '%s\n' 'calculate("7")' 'calculate("4*5")' \
        'calculate("2+3*4")' 'calculate("2*3+4")' > "$work/inputs.txt"
    (cd "$work" && ../insi run expression.insi inputs.txt results.txt)
    printf '%s\n' 7 20 14 10 | cmp - "$work/results.txt"
    cat -- "$work/results.txt"

    printf '%s\n' 'calculate("7")' 'calculate("2+3*4+5")' > "$work/bad.txt"
    if (cd "$work" && ../insi run expression.insi bad.txt withheld.txt); then
        exit 1
    else
        test "$?" -eq 2
    fi
    test ! -e "$work/withheld.txt"
)
```

This uses ordinary `run`, not the vector-only `stream` command.
The shell supplies invocation records only. There is no separate lexer
process, token file, or host-side evaluation.

## What happens in the source

The lexer finds each maximal decimal span and returns its exclusive
byte end. The caller already knows the start. The parser reads that
span's value, checks the next operator byte, and advances to the
next span. It adds completed products to a running sum and rejects
anything left after the third operand. Its lexer token, cursor and
accumulator values are bounded signed integers.

The previous [standalone lexer](tokenizer.md) and
[two-stage arithmetic example](arithmetic.md) are unchanged. They
remain useful for inspecting a full token vector. This combined path
deliberately lexes only the arithmetic slice it accepts. It is not a
full parser, a self-hosted compiler, or a source-to-binary rebuild.
