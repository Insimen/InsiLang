# Return a whole matrix-vector result

Multiply a small matrix by a vector and return every result in one call.

```insi
matvec([125,-50,-50,125,30,10], [160,30])
```

Expected result: **`[185,-42,51]`**. One invocation returns all three
row scores, in order. The input has two features, so
[the InsiLang source](dense_vector.insi) interprets the six flattened
weights as three rows of two. It refuses a nonrectangular shape.
For each row it multiplies corresponding pairs, sums the checked signed
products, and divides by 100 with truncation toward zero. These are
fixed-point scores, not floating-point inference. The separate
`dense_vector(weights, input, columns)` entry checks an explicit
column count when a caller has one.

## Run it

From the repository root, use Linux x86-64 and GNU coreutils:

```sh
(
    set -eu
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    pkg=bootstrap/vector
    tmp=$(mktemp ./.insi-vector.XXXXXXXX)
    trap 'rm -f -- "$tmp"' 0
    tr 'a-f' 'A-F' < "$pkg/linux-x86_64.hex" | basenc --base16 --decode > "$tmp"
    printf '%s  %s\n' 'f3540ffa51063bba3c3407ddce8109b982c782796d14034b598e1fb4833b9b2d' "$tmp" |
        sha256sum --check --status
    chmod 700 "$tmp"
    { cat "$pkg/dense_vector.insi"
      printf '%s\n' '%%' 'matvec([125,-50,-50,125,30,10],[160,30])'; } | "$tmp"
)
```

Changing only the input to `[30,160]` produces `[-42,185,25]`. No host
loop assembles the rows. The
[previous scalar row evaluator](../evaluator/dense_row.md) remains
available. For ordinary file use, the [Linux launcher](../launcher/README.md)
now accepts this source directly. The standalone command above remains
available for a pinned comparison.

## Write a vector function

```insi
fn offsets(value) -> [int]
    for lane in 0..3
        value + lane
```

Call `offsets(-4)` in one data record to get `[-4,-3,-2]`. The block
runs the expression once per index; the end of the range is exclusive.
Unlike a scalar fold, this loop does not use `with` or an accumulator.
Integer helpers and immutable bindings are available as before.
A vector output is only an invocation result, not a nested value or
something another function can call in an expression.

The frame still has a 4,096-byte input cap, at most 32 invocation records,
and 8,192 work units shared across the batch. The vector range must
satisfy `0 <= start < end <= 32`. There may be at most 64 returned
integer lanes across all records, and at most 1,408 output bytes in
vector mode. The runner reuses the 512-byte result buffer and a
32-byte length table within its existing 12 KiB fixed writable scratch
plus the process stack.

Each vector is one line of bracketed signed decimal values. A vector
batch cannot include integer or text results. All outputs are deferred
until every invocation succeeds; a bad later input, range or arithmetic
failure emits no earlier results. An operating-system write failure
during the final flush may still produce partial output. This branch
uses only existing standard I/O and exit, adds no filesystem or network
capability, and is not a host sandbox. Speed and memory improvements were
not measured. Other platforms, general matrix multiplication, and
training are not covered.

See [validation.md](validation.md) for the signed reference runs, exact
arena limits, and rejection cases.
