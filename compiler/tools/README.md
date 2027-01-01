# Remove unused functions before a release build

Run [trim.insi](trim.insi) before compiling a portable command or handler if you want
to omit unused functions. It follows static calls from `main`, including recursion and
forward calls, and keeps retained functions in source order. It handles line comments,
quoted literals, and hash collisions. The build adds no loader, function table, or
runtime memory cost.

Run in Bash from the repository root with a [verified Linux compiler](../seeds/README.md)
at `$ic`. Check the complete program first so that compiler errors in
unused functions still surface.

```sh
set -euo pipefail
work=$(mktemp -d)
cat stdlib/native/io.insi compiler/tools/trim.insi | "$ic" > "$work/trim"
chmod 700 "$work/trim"
cat stdlib/bytes.insi stdlib/native/{decimal,io}.insi stdlib/config/settings.insi \
    examples/config/service.insi > "$work/app.insi"
"$ic" < "$work/app.insi" > "$work/full"
"$work/trim" < "$work/app.insi" > "$work/small.insi"
"$ic" < "$work/small.insi" > "$work/small"
chmod 700 "$work/full" "$work/small"
"$work/small" < examples/config/service.conf
"$work/full" < examples/config/service.conf | cmp - <("$work/small" < examples/config/service.conf)
wc -c "$work/full" "$work/small"
```

With the portable Linux x64 seed the tool uses 6,170 bytes on disk.
The service drops from 9,914 to 7,594 bytes. The [HTTP API](../../examples/web/README.md)
drops from 19,745 to 18,672 bytes before linking the socket adapter.
For a local HTTP service, run this step on the concatenated application
source, compile it, then run the [listener linker](../web/linux.insi).

Use complete [portable programs](../native.md) up to 65,536 bytes with
at most 256 declarations. Use a column-zero `fn` followed by a space,
with calls and opening parentheses on the same line. The tool relies
on the compiler to check syntax and types. Keep the unmodified sources
for programs with externally invoked functions or positional linker
stubs, including the GPU adapters. This pass removes entire unreachable
functions. It preserves expressions inside reachable functions.

## Pack source modules

[pack.insi](pack.insi) removes blank and comment-only lines from each
source module, preserving indentation, quoted text and trailing comments.
It adds a final LF if the last retained line has no terminator. Run the
packer on each input separately and concatenate the output in declaration
order. Every input and the concatenated result must each fit the portable
65,536-byte limit. Line numbers in diagnostics refer to the packed source.

All three [server compiler builds](../server/README.md) use
`compiler/server/build-source TARGET VERIFIED_HOST_COMPILER`. It builds
the InsiLang [compact packer](compact.insi) and [internal identifier shortener](shorten.insi)
locally, packs each module separately in declaration order, checks the per-module and default combined 65,536-byte bounds, and emits
the completed source only if all checks pass. It accepts `linux-x64`,
`arm64`, and `windows-x64` target source selections. Use only a verified
host compiler from your trusted checkout. The compact packer removes only adjacent word/safe-punctuation spacing
in addition to blank/comment-only lines. It preserves indentation, quoted
bytes, inline comments, word separation, ambiguous punctuation, minus,
slash and dot boundaries. The original `pack.insi` behavior is unchanged.
Packing preserves declarations and requires no runtime support in the
resulting executable. Tests compare complete host and generated target
binaries against the original packer whenever its output fits.
The shortener is exclusive to trusted compiler bootstrap modules. It maps 439
selected internal identifier spellings to distinct aliases. The 97 fixed
two-character entries use `Q0` through `QY`, `Qa` through `Qz`, and
`Z0` through `ZZ`. The remaining entries retain `Q` followed by two uppercase
base36 digits of their dictionary index.
It rejects raw input identifiers in these exact two- and three-character
namespaces and also the historical `QZ` prefix; the old four-character spellings are not
accepted as raw input. All other word tokens, quoted bytes and comments are
preserved. This reservation is internal to source assembly, not program
syntax or the portable compiler's ordinary identifier namespace. It rejects overlong words and unterminated
literals without output. The ordinary packer and compact packer remain
unchanged for general callers. Compiler sources are not edited. Tests compare
complete host and generated target bytes before and after shortening.
Use `compiler/server/build-cross TARGET VERIFIED_HOST_COMPILER` for a runnable
wide native-host generator from the verified frozen bootstrap.
An explicit `--wide` option increases only the aggregate limit to 1 MiB;
compile that output with the [native stage-zero cross-compiler](../server/README.md),
not a portable seed.
The final wide-server source sizes are 79,153 bytes for Linux x64, 62,002
bytes for ARM64 and 78,178 bytes for Windows x64 at this revision; these
change as source evolves. The packed portable compiler sources remain below
65,536 bytes on all seven targets, without changing the admitted source
limit for user programs.

For explicit module names, direct imports and private functions, use the
[bounded namespace resolver](../modules/README.md) on the bundled sources
before compiling or trimming. No module tables ship in the generated app.

## Format and check source

The [verified formatter](../../tools/format/README.md) normalizes
readable source whitespace while preserving comments, literals and
indentation. It compiles the original and result and requires identical
complete binaries before publishing any formatted text. Use its check
mode in local development; existing files are never overwritten.
