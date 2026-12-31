# Local dependency impact worker

Given the graph planner's records and a list of changed modules, print
the changed names and their transitive dependents in the planner's stable
dependency order. This tool scans explicit input records as data. It does not
execute package code, open paths from data, fetch dependencies, edit a
manifest or publish a build.

The worker is pure InsiLang. The [reusable closure API](../../stdlib/package/impact.md)
is independent of I/O. Build the worker locally with a trusted pinned
compiler, as described in the [compiler guide](../../compiler/README.md).

```sh
work=$(mktemp -d)
cat stdlib/native/io.insi stdlib/package/impact.insi \
    tools/dependency-impact/impact.insi | "$ic" > "$work/impact"
chmod 700 "$work/impact"
printf '1\nbase\n3\n1\n0\n2\ndata 2\nbase 0\napp 1\n' | "$work/impact"
```

Output:

```text
base
data
app
```

## Explicit records

The input consists of LF-terminated records, no trailing bytes:

1. Changed module count (decimal 0–16), followed by that many changed module
   names, one per line, in any order.
2. The existing graph worker's record stream: module count (1–16), that
   many zero-based order indexes, then that many manifest-order records
   `name dependencyMask`. The final name must be `app`.

Names follow the existing ASCII module identifier grammar (letters or
underscore at the start, then letters, digits or underscore), length 1–48.
Changed names must exist and be distinct; module names are also unique.
Canonical decimal integers have no leading zeros except zero, and masks
and order are checked by the reusable API. The whole input is capped at
2,048 bytes. Malformed records, unknown or duplicate names, noncanonical
order, cycles, missing/extra records and invalid edges fail without output.
Zero changed names is valid and produces no output after validation.

The second portion is the internal output of
[the existing graph worker](../dependencies/graph.insi), not the public
JSON output of `insi-deps`. The following builds the existing worker and
generates graph records from an explicit synthetic source bundle:

```sh
sed 's/^fn main(n)$/fn graph_plan(n)/' compiler/modules/graph.insi > "$work/helpers"
cat stdlib/native/io.insi "$work/helpers" tools/dependencies/graph.insi \
    | "$ic" > "$work/graph"
chmod 700 "$work/graph"
printf 'module data\nuse base\nmodule base\nmodule app\nuse data\n' \
    | "$work/graph" > "$work/graph.records"
{ printf '1\nbase\n'; cat "$work/graph.records"; } | "$work/impact"
```

This outputs the same three names as the first example. Use a stable,
trusted source snapshot; the impact worker itself neither discovers nor reads
package files. Changes that alter the graph, compiler, manifest or build
configuration require separate invalidation decisions. This is not a
separate-compilation guarantee or a replacement for the normal build.

## Verification

```sh
bash tools/dependency-impact/test.sh "$ic"
bash tools/dependency-impact/test.sh "$wasi_runner" "$wasi_compiler"
```

The synthetic suite uses an independent set-closure and stable topological
oracle, actual graph worker records, maximum-size graphs and identifier
lengths, varied changed subsets, malformed records, and positive/negative
direct API tests. The test replays frozen independently verified reference cases.

The conformance table contains inert records: ordinal, trusted worker name,
expected exit status and base64-encoded input, stdout and stderr (a dash
denotes zero bytes). The prior independent reference checked every case on
the supported backend(s) before freezing the exact result. The existing
Bash adapter replays every case and compares the exit status and both byte
streams. The previous case generator is not executed by this replay.
