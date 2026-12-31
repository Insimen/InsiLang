# CLI file-label identity

The module [file_labels.insi](file_labels.insi) uses bounded process argument
readers available in Linux x86-64 and WASI Preview 1. It is opt-in, rather
than included by the portable native-library glob, because the argument
primitives are not available on every target.

`cli_file_label_slot(argument, table)` resolves one argument to the
ordinal of a matching logical label in a trusted application-provisioned
table. Argument indices are zero-based, and index zero is deliberately
rejected. The table is a byte view: either empty or a series of labels
each terminated by LF, sorted in strictly increasing raw byte order.
There are at most 32 labels of 1–192 bytes each, and no more than 6,176
bytes total.

Each slash-separated component must begin with an ASCII letter, digit or
underscore. Remaining bytes may also be hyphens or periods. Empty,
dot-leading, absolute, trailing-slash, NUL-containing, non-ASCII and
backslash-containing identities are not admitted. Comparison is exact,
case-sensitive, and without normalization or decoding. The complete
table is validated even if the argument matches the first label.

| Result | Meaning |
| --- | --- |
| 1–32 | Matching one-based ordinal |
| 0 | Valid argument not in the valid table |
| -1 | Missing argument, zero/negative index, or invalid label |
| -2 | Valid argument but malformed, oversized, unsorted or duplicate table |

The argument label is validated before the table. Oversized process
argument data beyond the compiler's own ABI limits can terminate a program
with status 2 before the helper returns.

Example:

    let slot = cli_file_label_slot(1, "data/input.insi\ndata/output.insi\n")

When argument 1 is data/output.insi this returns 2. The caller must check
that a positive ordinal was returned and separately select a trusted
resource. Neither argument bytes nor an ordinal is a filesystem capability.
This module does not open, stat, read, write, create or execute paths.
It does not convert a label to a native descriptor or WASI preopen handle.
Do not construct the trusted table from untrusted request bytes.

On Linux x86-64 the existing [named inherited-file module](../server/capability_file.md)
can be used only with a trusted read-only regular-file descriptor already
supplied by its host. WASI path opening remains unavailable until real host
preopen rights, file-type admission and confinement are verified.
Lexical labels are not filesystem canonicalization and do not establish
OS path confinement.

The resolver allocates no scratch slots or arrays. It scans at most 193
bytes per label, compares adjacent identities, validates every label and
compares the bounded argument without copying bytes or invoking host
filesystem calls.

## Regression corpus

The pure [test driver](../../compiler/tests/cli-file-labels.insi) reads a
selector byte (argument index plus one), then the synthetic table from
stdin; it emits one byte equal to the returned slot plus two.
The inert [fixture table](../../compiler/tests/cli-file-labels.tsv.gz)
stores arguments and exact expected output independently computed from
the documented grammar and limits. Its tab-separated fields are argument
index, argument count excluding program identity, comma-separated
Base64 arguments, Base64 table, expected exit status, Base64 stdout.
A dash denotes an empty byte sequence. Provide a conventional program
identity at argument zero on both targets. Cases cover full-table
validation, exact-match results, UTF-8 rejection, argument bounds, the
6,176-byte maximum, capacity overflow, malformed and duplicate tables.

The existing direct native compiler gate replays all 205 rows through both
actual targets, compares output bytes and status, and preserves the original
CLI argument ABI and locked-package checks.
