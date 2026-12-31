# Format portable InsiLang source

The formatter is written in [InsiLang](../../compiler/tools/format.insi).
The repository command provides a conservative, deterministic format and
style check for a **complete portable program** on Linux x86-64 or ARM64.
It uses Bash and GNU coreutils, the same host tools as the repository's
native build commands. It does not download anything or execute the
program being formatted.

From a trusted checkout:

```sh
tools/format/insi-format --check app.insi
tools/format/insi-format --stdout app.insi > app.formatted.insi
```

Use a different path for the output. The command never modifies a source
file and does not provide an in-place option. Shell redirection to the
input file would truncate it before the command starts.

`--check` writes nothing to standard output and exits 0 if no changes
are needed, 1 if formatting differs, or 2 if the input cannot be verified.
`--stdout` writes the complete formatted program only after verification;
it exits 2 and emits nothing on a refusal.

## Rules and guarantees

- Preserve every line, normalize CRLF to LF, and add a final LF to a
  nonempty input. Keep leading code indentation exactly, requiring groups
  of four spaces rather than tabs.
- Clear space-only blank lines and trailing spaces outside comments and
  text literals. Collapse existing internal whitespace to one space.
- Add a space after a comma or colon, remove a space before them or a
  closing parenthesis/bracket, and remove a space after an opening
  parenthesis/bracket. Add spaces around isolated recognized assignment,
  arithmetic, comparison, logical and return-arrow tokens.
- Preserve complete quoted-literal bytes and comment payloads, including
  `//` inside literals, quotes inside comments, non-ASCII comment bytes,
  tabs within comments and comment trailing spaces. Keep comment-only
  indentation, and use one separating space for inline comments.
- Preserve ambiguous adjacent operator groups, the adjacency of a bare
  minus and its operand, and dots/ranges. This is deliberately not a
  full syntax rewriter; it does not choose whether to add or remove a
  space before a call's opening parenthesis.
- Refuse unexpected source bytes, invalid text literals, groups of
  overlong tokens and malformed indentation rather than guessing.

Both the original and result must fit the 65,536-byte portable source
limit. The command snapshots the input once, checks the repository's
native compiler seed against its SHA-256 manifest, compiles the original
program, builds and runs the formatter, then compiles the result. It
requires the complete generated binaries to be byte-for-byte identical
with that compiler before emitting the result, including in check mode.
Compilation failures or differing binaries produce a refusal. The
formatter's output is bounded and does not require an allocation
proportional to a syntax tree.

This initial command is scoped to complete, direct portable programs
with a `main(n)` and all needed declarations included. It does not
format a package manifest or individually verify module fragments, and
does not assert equivalence under other compiler revisions or profiles.
The pure formatter can be built for WASI, but the verified shell wrapper
is currently Linux-native only.

## Direct tests

```sh
bash compiler/tools/test-format /path/to/verified-compiler
bash compiler/tools/test-format /path/to/wasi-runner /path/to/verified-compiler.wasm
bash tools/format/test.sh
```

The first two test the byte-level formatter, idempotence, portable input
and output limits, fail-closed refusals, and complete compiled-binary
equivalence across language-feature fixtures. The last checks the
Linux wrapper's check/stdout behavior, validation and source preservation.
No GitHub runner or network transport is required.
