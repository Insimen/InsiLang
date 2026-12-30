# Evaluate a small arithmetic expression

[The parser](arithmetic.insi) takes source bytes and the actual token
vector from [the InsiLang lexer](tokenize.insi). It recognizes this small
grammar:

```text
expression = digits operator digits operator digits
digits     = one to three ASCII decimal digits
operator   = "+" or "*"
```

All five spans must cover the source without gaps or overlaps. The
parser checks each token's kind and bounds, then reads the corresponding
bytes. A caller cannot change the operation or the number by supplying
a forged token vector. Multiplication comes before addition, so
`2+3*4` yields `14`, and `2*3+4` yields `10`. Leading zeros are decimal,
not a different number base.

## Run the lexer and parser

From the repository root on Linux x86-64 with GNU coreutils:

```sh
(
    set -eu
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    pkg=bootstrap/vector-cache
    tmp=$(mktemp -d ./.insi-arithmetic-qa.XXXXXXXX)
    trap 'rm -rf -- "$tmp"' 0
    seed=$tmp/seed
    tr 'a-f' 'A-F' < "$pkg/linux-x86_64.hex" |
        basenc --base16 --decode > "$seed"
    printf '%s  %s\n' 'd2d4ba495bd1a0643750cd09a2e582a8f1cec1347d32e5e1f69037c8e2eb3bd5' "$seed" |
        sha256sum --check --status
    chmod 700 "$seed"

    record() {
        bytes=$(printf '%s' "$1" | od -An -v -tx1 | tr -d '[:space:]')
        tokens=$(
            { cat "$pkg/tokenize.insi"; printf '%s\n' '%%'; printf 'tokenize(hex"%s")\n' "$bytes"; } |
                "$seed"
        ) || return
        printf 'calculate(hex"%s", %s)\n' "$bytes" "$tokens"
    }
    parse() {
        { cat "$pkg/arithmetic.insi"; printf '%s\n' '%%' "$@"; } | "$seed"
    }

    first=$(record '2+3*4')
    second=$(record '2*3+4')
    largest=$(record '999*999*999')
    test "$(parse "$first")" = 14
    test "$(parse "$second")" = 10
    test "$(parse "$largest")" = 997002999
    parse "$first" "$second" "$largest"

    bad=$(record '2-3*4')
    if parse "$first" "$bad" > "$tmp/out" 2> "$tmp/err"; then
        exit 1
    else
        test "$?" -eq 2
    fi
    test ! -s "$tmp/out"
    grep -Fx 'Invocation record 2: Expected a contiguous single-byte + or * token.' "$tmp/err"
)
```

The shell only passes byte views and the lexer-produced vector between
two existing evaluator runs. It neither tokenizes nor calculates.
The [standard Linux file command](../launcher/README.md) can run
either stage with the corresponding invocation records as its input
file. A failed parser batch publishes no output file.

## Limits

This slice accepts three operands, two operators, and 5–11 source
bytes. It rejects signs, spaces, parentheses, other operators,
longer literals, and extra tokens. The lexer has its own 16-byte
limit. All arithmetic is checked signed integer arithmetic; the
largest possible result in this slice is 997,002,999. The evaluator still enforces its source/data, work, and buffered
output bounds. No host function or runtime change was added.

This is a source-defined recognizer and evaluator for one grammar,
not the full InsiLang parser or compiler. The next parser milestone
would accept one or two operands and then delimit a parenthesized
expression with an explicit depth bound.
