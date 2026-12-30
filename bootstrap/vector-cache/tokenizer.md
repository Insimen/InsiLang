# Tokenize an InsiLang source slice

[The InsiLang lexer](tokenize.insi) reads a short byte view as data. It
groups runs into tokens and returns their boundaries; it does not execute
or parse the input as a program. The existing vector runtime supplies
only the byte view, checked arithmetic, a fold, and the result buffer.

From the repository root on Linux x86-64 with GNU coreutils:

```sh
(
    set -eu
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    src=bootstrap/vector-cache/tokenize.insi
    tmp=$(mktemp -d ./.insi-token-qa.XXXXXXXX)
    trap 'rm -rf -- "$tmp"' 0
    seed=$tmp/seed
    tr 'a-f' 'A-F' < bootstrap/vector-cache/linux-x86_64.hex |
        basenc --base16 --decode > "$seed"
    printf '%s  %s\n' 'd2d4ba495bd1a0643750cd09a2e582a8f1cec1347d32e5e1f69037c8e2eb3bd5' "$seed" |
        sha256sum --check --status
    chmod 700 "$seed"
    run() {
        { cat "$src"; printf '%s\n' '%%' "$@"; } | "$seed"
    }

    first=$(run 'tokenize("let total_2 = 17")')
    second=$(run 'tokenize("b9[3]")')
    test "$first" = '[0,1026,1158,3456,2497]'
    test "$second" = '[0,1025,3136,2144,3200]'
    printf '%s\n' "$first" "$second"

    if run 'tokenize("x")' 'tokenize("12@")' > "$tmp/out" 2> "$tmp/err"; then
        exit 1
    else
        test "$?" -eq 2
    fi
    test ! -s "$tmp/out"
    grep -Fx 'Invocation record 2: Unsupported source byte.' "$tmp/err"
)
```

Each record yields five integers. Ignore leading zeros, which are padding.
For a nonzero value `n`, decode:

- Kind: `n / 1024` rounded down. `1` is an identifier, `2` is a decimal
  integer token, and `3` is one punctuation byte.
- Start: `(n / 32)` rounded down, then take the remainder modulo 32.
- End: start plus `1 + (n modulo 32)`.

These are zero-based byte offsets, with the end excluded. In the first
example, `let` is an identifier at `[0,3)`, `total_2` at `[4,11)`,
`=` a punctuation token at `[12,13)`, and `17` a decimal integer
token at `[14,16)`. Input order is preserved.

## Scope

- At most 16 input bytes and five tokens per invocation. Empty input
  returns five zeros. Longer input, a sixth token, or a byte outside the
  supported ASCII set fails; the pinned evaluator writes no token results
  if a later row fails. Its input-frame, shared 8,192-work and 64-lane
  result limits still apply. Use one record at a time for longer snippets
  so records do not compete for the same work budget.
- Names start with an ASCII letter or underscore and may continue with
  digits. Decimal tokens are maximal digit runs; they are not converted
  to numbers. `9abc` is two tokens, not a validated expression. Signs
  are separate punctuation.
- Supported punctuation: `(`, `)`, `*`, `+`, `,`, `-`, `.`, `/`,
  `<`, `=`, `>`, `[`, `]`. Each occupies one span. Whitespace is ASCII
  space, tab, LF, or CR, with no indentation tokens. Use a `hex"..."`
  byte view to supply newlines or tabs in a data record.
- UTF-8 beyond ASCII, strings, comments and compound operators are not
  recognized. Delimiter pairing, layout, precedence, and full program
  validity are not checked. A next parser step would consume the
  decoded spans and validate one small expression grammar.

The fold processes the input once. The two low bits hold the current
continuation mode: none, identifier, or decimal. The rest holds up to
five base-4096 span codes, each with a kind, start, and length minus
one. Before appending a sixth code, the fold rejects an existing span
word at or above `4096^4`. The packed word uses fewer than 63 bits.
The vector loop reads out those spans in input order. No new runtime
code, host capabilities, or heap storage is introduced. This is a
bounded lexer, not a replacement for the evaluator's native parser
or a self-hosted compiler.
