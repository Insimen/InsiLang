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
- Preserve attached identifier bracket groups such as `Result[T,E]`,
  `types.Result[int,bool]` or `Box[models.Pair[ int , bool ]]` byte for
  byte. The bounded lexical recognizer accepts balanced groups of up to
  512 bytes and two bracket levels containing only names, dots, commas
  and spaces; ordinary vector literals still follow the punctuation rules
  above. This is preservation of spelling, not a generic syntax validator.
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

### Pure argument-driven worker

The Linux x64 wrapper uses the [InsiLang worker](../../compiler/tools/format-worker.insi).
Its argv interface also works on WASI with a host that supplies actual
Preview 1 arguments. It accepts exactly one mode argument (besides argv[0])
and reads bounded source bytes only from stdin; it does not open a path.

- `--stdout`: emits the formatted source.
- `--check`: emits one binary byte, `0x00` if unchanged or `0x01` if formatting
  differs, with process status 0. This is a result byte, not process status 1.
- Invalid modes or lexical refusals exit 2 without stdout.

To assemble this worker, compile the existing pure region projector
`compiler/tools/project-wasm.insi`, run it on `compiler/tools/format.insi`
to omit the standalone entry, then concatenate that projected core with
`compiler/tools/format-worker.insi` and compile the resulting bounded unit.
The projector is used here independently of the output target. Direct
compilation of the original formatter still provides its stdin-only
entry, including on Linux ARM64.

The worker uses the shared lexical implementation and two check-mode
bits in the existing bounded cursor. Check mode compares candidate bytes
directly against input and emits only the result byte; it neither copies
the formatted output nor touches distant public scratch slots. Small
WASI inputs stay within one committed page in both modes.

A worker is not a compiler verifier. The existing Linux wrapper still
compiles both the original program and the canonical preview, rejects any
difference in executable bytes, and independently verifies the check
result before translating it to the public CLI's exit 0 or 1. It never
executes the supplied program. The package verifier retains its
whole-package compile comparison and stdin-only formatting path.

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
The native x64 formatter test also checks both worker modes. The actual
Preview 1 host regression independently checks the WASI worker and
observes committed memory.
No GitHub runner or network transport is required.

## Check and preview package modules

For ordinary namespaced source files listed in a package manifest, use
`insi-format-package` on a Linux x86-64 host. This supports the package's
selected `linux-x64` or `wasi` target, including the whole-process
namespace and dependency-order verification of the existing
[package build](../../compiler/modules/README.md).

```sh
tools/format/insi-format-package --check project/insi.package
tools/format/insi-format-package --stdout project/insi.package lib/number.insi > number.formatted.insi
# Optionally verify the original snapshot against its existing lock.
tools/format/insi-format-package --check --locked project/insi.lock project/insi.package
```

`--check` considers every source declared by the manifest, reporting changed
relative paths to stderr in manifest order. Exit 0 means unchanged; exit 1
means formatting differs; exit 2 means the input could not be verified.
No stdout is emitted in check mode. `--stdout` selects **one exact relative
source path listed in the manifest**. It formats only that source, compares
complete package outputs with the other sources unchanged, and emits the
selected formatted source only after successful verification. Use a distinct
output path; shell redirection to the input can truncate it before this
command runs. Neither mode edits the manifest, source files or lock.

The wrapper snapshots the manifest and its admitted sources once into a
private temporary package tree. It uses the existing pure InsiLang package
parser to obtain the file list and the existing pure formatter for the
source changes. It refuses source paths outside the admitted list and
symlink traversal. Limits are the package parser's 16 KiB manifest, at
most 64 source files, and 64 KiB combined source. Each formatted file must
also be an exact fixed point on a second formatting pass. The package
build driver validates the original and formatted private package trees
with the manifest's target and compares their **entire generated binaries**
byte for byte. Nothing generated by the build is run. The temporary
snapshots and artifacts are removed on exit. An optional `--locked` lock
must match the original snapshot, not the formatted one. Replacing a
source with its formatted output changes its byte digest and requires the
normal separately authorized lock regeneration workflow; this command
never rewrites a lock.

If formatting changes code generation or produces invalid module syntax,
the operation refuses. Compiler errors retain their existing mapped source
positions and are labeled `original` or `formatted` with package-relative
paths. Ordinary generic argument groups retain their exact spelling, so
comma-sensitive generic declarations and calls, including already-supported
qualified nominal instances, can pass package verification without changing
the lowerer. This does not add generic syntax to the language: malformed or
unsupported generic forms and candidates whose exact generated output
differs are still refused. The command does not rewrite a package manifest
or change package ordering, use
a package cache, infer dependencies, promise equivalent output for other
compiler revisions or profiles, or validate arbitrary fragments without a
complete package. Snapshots are a bounded local verification of the read
bytes, not an atomic multi-file source-control checkout. Run it from a
trusted checkout with locally stable inputs.

Native/WASI package-output verification and direct pure formatter module
fixtures are tested separately:

```sh
bash tools/format/test-package.sh
bash compiler/tools/test-format "$INSIC"
bash compiler/tools/test-format "$WASI_RUNNER" "$INSIC_WASM"
```

The first uses ordinary nested modules, reverse dependency order,
CRLF/comments, exact native/WASI binary equality, fixed-point checks,
selected-source previews, locked snapshots, existing error locations,
ordinary generic and qualified nested argument groups, and strict malformed,
unlisted, oversized and unsupported-package refusals.
