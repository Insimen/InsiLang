# Local package dependencies

Inspect the direct module graph and stable build order of an explicit InsiLang
package without building or executing its program:

```sh
tools/dependencies/insi-deps examples/modules/package/insi.package
tools/dependencies/insi-deps --json examples/modules/package/insi.package
```

The default `--text` output is for people:

```text
Target: linux-x64
Entry: app.insi
Direct package dependencies (manifest order):
  number (number.insi): (none)
  app (app.insi): number
Build order:
  1. number (number.insi)
  2. app (app.insi)
```

Use `--json` for other developer tools. The same example produces this object
(the actual output is one line followed by a newline):

```json
{
  "format": 1,
  "scope": "direct-package-dependencies",
  "target": "linux-x64",
  "entry": "app.insi",
  "modules": [
    {"name": "number", "path": "number.insi", "dependsOn": []},
    {"name": "app", "path": "app.insi", "dependsOn": ["number"]}
  ],
  "order": ["number", "app"]
}
```

Module records appear in manifest order. `dependsOn` lists only each module's
explicit direct `use` dependencies, also in manifest order, not a transitive
closure or the textual order of the use directives. The `order` array applies
the compiler's existing stable topological planner: choose the first ready
module in manifest order; always emit the application entry last.
The entry is the relative path to the file declaring `module app`.
No absolute paths, timestamps, machine-specific file names or temporary
directory names appear on successful output. Moving an unchanged package
does not change its report.

## Scope and admission

This is a graph outline, not a complete compile or a type check. The actual
manifest parser and module graph planner are used, including the existing
checks for missing, duplicate, self and application imports, duplicate module
names and cycles. Each file must contain exactly one module, beginning with
its module declaration after optional blank/comment lines; only the entry may
declare `app`. The role check and graph scan do not validate function bodies,
generic specialization, declaration visibility or type correctness. A graph
can be valid while a build fails. For verified semantic and target compilation,
use [the existing package build command](../../compiler/modules/README.md#local-package-and-optional-lock).
This report neither reads nor writes package locks or caches.

The supported hosts are Linux x86-64 (Bash and GNU coreutils) and native
Apple Silicon macOS 13 or newer with the installed Xcode command-line
tools and system utilities. On macOS, the launcher verifies the
repository's `insic-macos.o` seed against its SHA-256 manifest, links it
using the already installed macOS SDK and `xcrun ld`, and links the same
four trusted InsiLang worker objects in its private temporary directory.
No GNU coreutils installation, package manager, global toolchain
selection or external download is required on macOS. Installed system
utilities provide SHA-256, exact path resolution and bounded direct
process execution. The Apple terminal
entry uses the [existing experimental Darwin runtime](../../compiler/targets/apple.md#terminal-entry-on-macos).
The manifest may select any target admitted by the checkout's package
parser. This graph-only tool does not enumerate targets or require the selected target's compiler,
linker or runtime. The launcher verifies the checkout's native
compiler seed and builds only trusted worker programs: the existing manifest
parser, an explicit file-role check backed by the graph lexer, the graph
reporter using the existing graph planner, and the report renderer.
The package files are scanned as data, not compiled into executable programs.
No code or scripts from package contents are executed. There is no network,
registry, dependency downloading, filesystem discovery or implicit package
search.

The launcher reads one bounded snapshot of the manifest and each source
explicitly listed there. Paths use the existing manifest grammar (relative
ASCII paths ending in `.insi`, at most 192 bytes); absolute paths, parent
traversal, symbolic-link components, newline path aliases and missing files
are refused. The macOS host recognizes only the verified system `/tmp` and
`/var` aliases to their `/private` counterparts; ordinary package symlinks
are still refused. The manifest is limited to 16 KiB; the report admits at most
16 modules, names up to 48 ASCII characters and a combined 64 KiB source
bundle, including separators inserted at file boundaries, just as the
graph planner does. All successful outputs are deterministic for the same
snapshots. Snapshotting is per file, not an atomic multi-file transaction;
use a trusted, stable local checkout.

Exit 0 means a report was produced; malformed manifests, inadmissible file
roles, invalid graphs, oversized inputs and other refusals return exit 2
with diagnostics on standard error and no partial report on standard output.
Graph diagnostics retain their `MOD` code and byte offset in the combined
manifest-order source bundle. For full original-source diagnostics, run
the normal build. The report command does not edit source files, manifests,
locks, caches or package directories. Only private temporary files are
created and removed.

## Direct verification

```sh
bash tools/dependencies/test.sh
bash tools/dependencies/test.sh /path/to/trusted/wasi-runner
```

Run the native test on Linux x86-64 or Apple Silicon macOS. It replays
31 exact successes and 30 refusals from independently verified synthetic
reference data for 20 deterministic DAGs (including the maximum module
count), five target examples, exact text and JSON, CRLF and missing final
newlines, relocation, manifest/file/graph rejection and package immutability.
The optional WASI suite verifies the checkout's WASI compiler seed and
compiles the same pure InsiLang workers; it tests exact report output
and malformed internal record rejection.

The worker conformance table (`workers-conformance.tsv`) contains inert records: ordinal, trusted worker name,
expected exit status and base64-encoded input, stdout and stderr (a dash
denotes zero bytes). The prior independent reference checked every case on
WASI before freezing the exact result. The existing
Bash adapter replays every case and compares the exit status and both byte
streams. The previous case generator is not executed by this replay.

The host conformance table (`report-conformance.tsv`) also stores inert
relative package snapshots and the expected command result. The existing
Bash host adapter restores each synthetic package, performs the actual
CLI call and compares its exact standard output, status and diagnostic
token. It uses an actual directory copy to verify relocation and compares
all paths, directories, symlinks and file bytes before and after every
call. The physical and system-alias path checks run on macOS when
applicable. No package is fetched or executed, and no Python runtime is
required by the replay. The independent case generator remains separate
from the public source.
