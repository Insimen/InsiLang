# Calculate grouped arithmetic in one InsiLang invocation

[The source](grouped.insi) recognizes parentheses and evaluates the
group before the outside operation:

```insi
calculate_grouped("(2+3)*4")
```

Result: **20**. `calculate_grouped("2*(3+4)")` gives **14**, and
`calculate_grouped("(2+3)*(4+5)")` gives **45**. Like the earlier
[ungrouped expression evaluator](expression.md), the lexer and parser
both run inside InsiLang. A shell never provides tokens or calculates
the result.

## What it accepts

```text
expression = term or term operator term
term       = decimal or "(" decimal operator decimal ")"
decimal    = one to three ASCII digits, interpreted in base ten
operator   = "+" or "*"
```

This is one or two terms, with at most one nonnested group per term.
A group contains exactly two decimal literals. Valid input is 1–19
bytes. The largest result is `(999*999)*(999*999)` = **996005996001**.
It rejects missing delimiters, nested groups, whitespace, signs,
and chains at one level. For example, `(2+3*4)`, `(2)`,
`((2+3)*4)`, and `2*3+4` are not accepted here. Use the
[ungrouped evaluator](expression.md) for `2*3+4`, which yields **10**.

The source lexer scans a maximal run and returns its exclusive byte
end and decimal value. The parser reads operators and the closing
parenthesis at the recorded offsets, then requires complete input
consumption. All offsets are checked by the evaluator when reading
the byte view. There is no host token transport or runtime change.

## Run from separate files

On Linux x86-64, [unpack the repository's development CLI](../launcher/README.md#unpack-and-try-it)
first. From the repository root:

```sh
(
    set -eu
    work=$(mktemp -d ./.insi-grouped.XXXXXXXX)
    cp -- bootstrap/vector-cache/grouped.insi "$work/grouped.insi"
    printf '%s\n' 'calculate_grouped("(2+3)*4")' 'calculate_grouped("2*(3+4)")' \
        'calculate_grouped("(2+3)*(4+5)")' 'calculate_grouped("(2*3)")' > "$work/inputs.txt"
    (cd "$work" && ../insi run grouped.insi inputs.txt results.txt)
    printf '%s\n' 20 14 45 6 | cmp - "$work/results.txt"
    cat -- "$work/results.txt"

    printf '%s\n' 'calculate_grouped("(2+3)*4")' \
        'calculate_grouped("((2+3)*4)")' > "$work/bad.txt"
    if (cd "$work" && ../insi run grouped.insi bad.txt withheld.txt); then
        exit 1
    else
        test "$?" -eq 2
    fi
    test ! -e "$work/withheld.txt"
)
```

This uses ordinary `run`. The result is a scalar, so vector-only
`stream` is not applicable. The exact results above do not need
floating point. This is a bounded source-authored parser, not
a general expression parser, a self-hosted compiler, or an evaluator
built from source.
