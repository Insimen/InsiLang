# Semantic versions

Compare published package versions without a registry or a dependency resolver.
[semver.insi](semver.insi) uses immutable byte views; it allocates no integer
vectors, scratch slots, output buffer or heap objects. Include this single
module before your own entry point.

```insi
fn main(n)
    let first = "1.3.0-rc.2"
    let second = "1.3.0"
    let order = semver_compare(first, second)
    write_lf(write_int(0, order))
```

Include `native/io.insi` only if you use those output routines. The example
prints `-1`: the release candidate precedes the stable release.

## Accepted form

The library implements Semantic Versioning 2.0.0 precedence for a bounded
subset. A version must be 5–128 ASCII bytes and contain exactly three unsigned
decimal core components, each between 0 and 2,147,483,647 inclusive. Core
components cannot contain leading zeroes except for zero itself. An optional
prerelease list follows `-` and an optional build list follows `+`. Identifiers
are nonempty dot-separated ASCII letters, digits or hyphens. Numeric prerelease
identifiers cannot contain leading zeroes; build identifiers can. There are no
whitespace, Unicode, prefix `v`, missing components or range expressions.
Numeric prerelease identifiers are compared as decimal magnitudes up to the
overall size limit, without converting them to a machine integer.

- Stable versions outrank prereleases with the same core.
- Numeric prerelease identifiers sort numerically and before nonnumeric ones.
- Nonnumeric identifiers sort by case-sensitive ASCII bytes.
- A shorter equal-prefix prerelease list sorts first.
- Build metadata is validated, then ignored for precedence.

## API

| Function | Result |
| --- | --- |
| `semver_valid(source)` | 1 for an admitted version, otherwise 0. |
| `semver_part(source, field)` | Validates and returns core field 0 (major), 1 (minor), or 2 (patch). Invalid input or field fails. |
| `semver_compare(left, right)` | Validates both versions, returns -1, 0, or 1. Invalid input fails even if an early comparison could determine order. |

Equality of precedence does not imply byte identity: `1.0.0+one` and
`1.0.0+two` compare equal. Use original byte identity for an exact artifact
key or lock. The version module does not implement range solving, package origin,
resolution, fetching, installation or execution. Calls take linear time in the
bounded input length and bounded stack space, with no retained state.

## Offline constraints

Include [constraint.insi](constraint.insi) after `semver.insi` to test one
candidate against a conjunction of at most four comparators. Each comparator is
one admitted semantic version with optional prefix `=`, `>`, `>=`, `<` or
`<=`. No operator means equality of precedence. Adjacent comparators must be
separated by exactly one ASCII space, with no spaces inside a comparator or at
the ends. The total constraint is 5–523 bytes, with each comparator at most
130 bytes. There is no empty match-all constraint.

```insi
fn main(n)
    let accepted = semver_satisfies("1.5.0", ">=1.2.3 <2.0.0")
    write_lf(write_int(0, accepted))
```

This prints `1`. All comparators must match. Contradictory but syntactically
valid ranges (such as `>1.2.3 <=1.2.3`) match no candidate. These constraints
compare SemVer precedence directly: prereleases are eligible if their
precedence satisfies every comparator, not subject to separate implicit
exclusion. Build metadata is validated and ignored; exact precedence is not
artifact identity. This is intentionally **not** npm/Cargo range syntax:
wildcards, caret, tilde, disjunction, hyphen ranges, commas and implicit
prerelease filtering are unsupported.

| Function | Result |
| --- | --- |
| `semver_constraint_valid(source)` | 1 for a syntactically admitted constraint, otherwise 0. |
| `semver_satisfies(candidate, source)` | 1 if the valid version satisfies every comparator, otherwise 0. Invalid version or constraint fails, even after an earlier nonmatching comparator. |

Both functions use immutable views, no heap objects, vectors, scratch slots or
output operations. Work is bounded by the constraint and version lengths and
four comparators. Matching does not fetch, select, install or run packages.

## Select from explicit candidates

Include [select.insi](select.insi) after `semver.insi` and
`constraint.insi`. Given a finite list of admitted versions, select the
greatest precedence satisfying the valid constraint. When several candidates
have equal precedence, the **first** listed candidate wins. Exact original
bytes, including build metadata, are returned unchanged; metadata is not a
tie-breaker. Candidate order is therefore part of the deterministic input.

```insi
fn main(n)
    let candidates = bytes(0, n)
    let chosen = semver_selected(candidates, ">=1.0.0 <2.0.0")
    write_lf(write_bytes(0, chosen))
```

For this example, pipe the following versions to the compiled program:

```sh
printf '1.2.0\n1.5.0+first\n1.5.0+second\n2.0.0\n' | "$program"
```

The example prints `1.5.0+first`.

The list is an immutable byte view containing zero to 32 nonempty
LF-terminated version rows, each 5–128 bytes, for a maximum of 4,128 bytes.
An empty list (zero bytes) is valid. There are no blank rows, CRLF, leading
or trailing spaces, or unterminated final rows. Duplicate versions are
allowed. The constraint follows the grammar above and is validated even
when the list is empty. Every candidate is validated, including nonmatching
rows and rows following an already found maximum.

| Function | Result |
| --- | --- |
| `semver_select_offset(list, constraint)` | Zero-based byte offset of the selected row, or -1 when none matches. Invalid input fails. |
| `semver_selected(list, constraint)` | Borrowed view of exact selected version bytes (without LF), or an empty view if none matches. Invalid input fails. |

A result view refers to the original input. Keep that input for as long as
the result is used. These functions retain no state and allocate no heap
objects, arrays, scratch slots or output buffers. Selection visits each
candidate once, with bounded validation and precedence comparisons. They do
not solve cross-package dependency constraints, discover releases, fetch or
install anything. Use an independent artifact digest or exact identity
policy when constructing a package lock; precedence alone is not identity.

## Compare offline package lock receipts

Include `lock-diff.insi` to compare two canonical format-1 receipts emitted by
the existing package builder. This is an optional planning utility; it does
not modify or replace the whole-package cache or the locked build checks.

`package_lock_diff(old, newer)` accepts two borrowed byte views. It validates
both completely (including late rows) before returning:

- `0`: both valid receipts have exactly identical bytes.
- `1..65535`: changed source digest bits in manifest order, bit zero for the
  first source, with all metadata and ordered source paths unchanged.
- `-1`: request a full rebuild because target, trusted build inputs, manifest
  digest, source paths, source count or source ordering differ.
- Invalid input fails with `Invalid package lock receipt.`; malformed
  receipts never produce a rebuild decision or an unchanged result.

Each receipt is limited to 8,192 bytes, at most sixteen unique portable
relative source paths (6–192 bytes, ending in `.insi`), and canonical
LF-terminated ordered metadata for one of the five supported package
targets. Every digest is exactly 64 lowercase ASCII hexadecimal bytes.
The implementation allocates no scratch or heap storage; duplicate checks
rescan the bounded list. Unknown or new receipt formats fail until explicitly
supported.

This compares recorded values, not underlying file contents or signatures.
It does not authenticate a receipt or authorize reuse. A caller considering
incremental work must independently validate current snapshots and derive
old/new module dependency graphs. If graph identity differs, request a full
rebuild. Otherwise, a nonzero source mask may seed the existing
[dependency impact planner](impact.md); never use this result alone to skip
the package builder’s existing locked verification.


## Select across independent constraints

Include `select-intersection.insi` after `semver.insi` and
`constraint.insi`. A candidate must satisfy every row of an immutable
LF-terminated list of one to eight existing bounded constraints (5–523 bytes
each, at most 4,192 bytes including LF). The candidate list retains the same
32-row and 4,128-byte limits of the previous selectors.

`semver_select_intersection_offset(list, clauses)` returns the zero-based
offset of the greatest matching exact version key, or -1 for no match.
`semver_selected_intersection(list, clauses)` returns the corresponding
borrowed view, or an empty view when no match exists. Distinct exact byte keys
at the greatest matching precedence are refused; identical repetitions keep
the first row. A later strictly greater match resolves an earlier lower tie.

All constraints are validated first, including when no candidates exist.
Every candidate is validated, even after a contradiction or lower match;
malformed input is refused, not reported as no match. The API uses immutable
views and bounded stack, no heap allocation or retained state. It is a
building block for explicit offline dependency planning, not a dependency
solver, registry, artifact authorization, installation or execution layer.
Exact version keys still require independent artifact digests.

## Validate a selected dependency plan

Include `selection-plan.insi` after `semver.insi`, `constraint.insi`
and `impact.insi`. The API
`package_selection_conflicts(versions, dependencies, order, clauses)`
checks an explicit, already-selected version for each package against
every direct dependency constraint. It validates the complete canonical
graph using the existing graph validator: one to sixteen manifest indices,
final application entry, no self edges, cycles or dependency on the app.
The stable order is the same first-ready manifest order as the package
dependency planner.

- `versions`: immutable LF-terminated exact version bytes, one per manifest
  index, at most 2,064 bytes, with no empty/extra rows.
- `dependencies` and `order`: immutable integer views with one value per
  manifest index. Each dependency mask follows the existing graph contract.
- `clauses`: immutable LF-terminated constraints, exactly one per set
  dependency edge in source-index then dependency-index order. At most
  64 edges and 33,536 bytes including LF. An edgeless graph requires
  an empty list. Each row uses the existing bounded semver grammar.

Returns zero if every dependency constraint is satisfied, or a 16-bit
bitmap of dependent package indices with one or more unsatisfied direct
constraints. A malformed graph retains its existing diagnostic, and a
malformed version/constraint list fails with
`Invalid package selection plan.` The result is only returned after
checking every graph edge and validating every selected version, even
after a conflict. The caller must preserve the manifest/constraint
ordering; this positional plan cannot authenticate the source of a
constraint or a version key.

The API scans at most 16 by 16 index pairs and 64 edge rows, carrying
only bounded scalar cursor, edge count and conflict mask. It performs
no scratch/output writes, retained allocation, file, registry or network
operation, version selection, installation, execution or backtracking.
It does not verify a resolved artifact/digest or authorize a package
lock. This is a validation boundary for a future deterministic offline
multi-package resolver. The fixture driver checks zero-length vector
counts before allocation because the current runtime cannot construct
empty integer vectors; other graph boundaries run through the validator.

## Verify

Use the pinned local compiler as described in the [compiler
guide](../../compiler/README.md). The independent synthetic reference fixtures cover
canonical precedence and randomized versions, field values, invalid forms,
long numeric identifiers, metadata equality and raw byte boundaries. The
constraint suite adds all comparator forms, contradictory and conjunction
ranges, strict bounds, invalid syntax and validation after early mismatches.
The finite-list suite checks maximum selection, deterministic ties, retained
metadata, exact byte offsets, bounded inputs and fail-closed invalid rows.

Every test program is InsiLang source. The [fixture files](fixtures/)
contain only inputs and expected output bytes calculated independently from the
implementation. Each line has four pipe-separated fields: case kind, count,
base64 input, and base64 expected output (empty for refusal). Base64 preserves
NUL, non-ASCII and malformed byte sequences without representing any executable
foreign-language source. The Bash adapter decodes the data, runs the compiled
InsiLang program, compares stdout byte-for-byte, and checks refusal and coverage
counts. It requires neither a Python interpreter nor a network.

The corpus retains all 1,833 version rows, 8 raw version cases and 5 rejected
version calls; 3,510 constraint rows, 9 raw constraint cases and 7 rejected
constraint calls; and 159 selection cases plus 24 invalid selection calls.
It is a fixed reproducible regression corpus, not a randomized generator.

```sh
bash stdlib/package/test.sh "$ic"
bash stdlib/package/test.sh "$wasi_runner" "$wasi_compiler"
```

## Select a unique version key

For lock planning, explicit selection may need to reject ambiguous version
keys rather than use manifest-relative ordering to break precedence ties.
Include [select-unique.insi](select-unique.insi) after semver.insi,
constraint.insi and select.insi. The original first-wins selector remains
unchanged.

| Function | Result |
| --- | --- |
| `semver_select_unique_offset(list, constraint)` | Offset of the unique greatest matching version key, or -1 if none matches. Refuses distinct exact keys at equal greatest matching precedence, or invalid input. |
| `semver_selected_unique(list, constraint)` | Borrowed original version bytes without LF, or an empty view if none matches. Same refusal contract. |

For example, candidates 1.5.0+one and 1.5.0+two with a matching constraint
have equal precedence but different original bytes. The unique selector
refuses them instead of silently choosing by list order. Two identical
rows are the same exact version key; the first offset is returned. Lower
ambiguous ties do not matter when a strictly greater unique matching
version exists. Every candidate and constraint is still validated, even
after finding an ambiguous maximum, and the final result is not published
until the whole list is checked.

The ordinary 32-row, 4,128-byte list and four-comparator constraint bounds
remain unchanged. The selector stores only a bounded offset and one
ambiguity flag during its traversal; it allocates no vectors, heap or
scratch state. The result key is deterministic independently of candidate
order (the offset naturally describes the supplied list). A unique
version key does not prove artifact identity: a lock still requires an
independently verified artifact digest. The selector does not fetch,
resolve a package graph, install, or run any package.

## Select against a dependency graph

Include `graph-select.insi` after `semver.insi`, `constraint.insi`,
`impact.insi` and `selection-plan.insi`.
`package_graph_select_offset(candidates, dependencies, order, clauses, target)`
returns the byte offset of the unique greatest exact candidate key satisfying
all incoming direct constraints on the specified manifest index. Returns -1
for no match. `package_graph_selected` returns the borrowed exact key, or an
empty view when no candidate matches. A package with no incoming edges
has no constraint restriction. Distinct exact keys tied at the greatest
matching precedence fail; identical rows keep the first offset.

The graph and clause ordering use the selection-plan contract, including
the 16-module and 64-edge limits. The target must be a valid manifest index.
The candidates use the 32-row, 4,128-byte selector contract. Every clause,
including those for other targets, is validated even with an empty candidate
list. Every candidate is validated even after a match or ambiguous maximum.
Invalid plans and ambiguous exact keys fail rather than returning no match.

The selector uses only borrowed views, bounded scalar state and no scratch
or heap operations. It scans at most 32 candidates against the bounded graph.
This is an offline single-index selection primitive for an explicit graph,
not a version-dependent dependency graph solver: it cannot discover changing
edges, solve backtracking, fetch, authorize, install or run packages.

## Diagnose all candidate domains of a fixed graph

Include `graph-domains.insi` after `graph-select.insi` and its dependencies.
`package_graph_domain_diagnostics(catalog, widths, dependencies, order, clauses)`
checks every manifest index against its incoming direct constraints.
The immutable catalog concatenates one LF-terminated candidate list per
index, in manifest order. The immutable integer view `widths` specifies
each list's byte length including LF characters; zero denotes an empty
domain. Each domain is limited to 32 rows and 4,128 bytes. This aggregate
API also admits at most 128 rows and 16,512 bytes overall.
The canonical graph and edge clauses retain the 16-module, 64-edge and
33,536-byte clause limits.

The low 16 bits of the result identify domains with no matching version.
The next 16 bits identify domains with distinct exact keys tied for
greatest matching precedence. These masks are disjoint, and zero means
all domains have one unique greatest matching key. Identical repetitions
are one exact key; a higher matching key clears an earlier lower tie.
Unlike the strict single-index selector, this diagnostics API can report
multiple ambiguous domains together. It never chooses an ambiguous key.

Malformed graph/order retains the existing diagnostic. Invalid widths,
row counts, version syntax or edge clauses fail with
`Invalid package selection plan.` All domain rows and clauses validate
before diagnostics are returned, even when an earlier domain has no match
or an ambiguous key. The operation uses immutable views, bounded scalar
state and no scratch/output writes, retained allocation, file or network
access. Normal runtime resource checks still apply.

This utility diagnoses independently constrained domains of a fixed graph;
it is not a version-dependent graph resolver or backtracking solver.
It does not fetch, install or run packages, verify an artifact digest, or
authorize a lock. A zero mask cannot authorize a build. Use the existing
strict selector for exact keys and independently verify artifact identity.

## Resolve exact version-key offsets for a fixed graph

Include `graph-resolve.insi` after `graph-domains.insi` and its dependencies.
`package_graph_resolved_offsets(catalog, widths, dependencies, order, clauses)`
returns an owned integer vector, one absolute byte offset into the original
catalog for each manifest index. It uses the graph, width, aggregate row and
byte, and clause bounds of the diagnostics API. Each offset points at the
first byte of a unique greatest exact matching key. Identical duplicate
rows keep the first offset; a distinct tied greatest key or a domain with
no match fails. The failure on fully valid input is reported in manifest
order. All graph data, clauses and domain rows are validated before any
result is returned, including rows after an earlier unresolved domain.
The result occupies at most sixteen integer elements and cannot contain
partially resolved keys on failure. Retain the original catalog to use its
offsets, and independently verify each artifact's origin and digest.

This is deterministic selection for the supplied fixed graph, not
version-dependent discovery, a backtracking solver, artifact validation
or lock authorization. It does not write a lock, modify a package,
access files or the network, or install or execute anything. Runtime
resource checks still apply.


## Diagnose proposed exact-key drift

Include `graph-drift.insi` after `graph-resolve.insi` and its dependencies.
`package_graph_selection_drift(catalog, widths, dependencies, order, clauses, proposed)`
returns a 16-bit advisory mask: bit i is set if the caller's proposed key
for manifest index i differs byte-for-byte from the uniquely resolved key.
Zero means exact key equality for this supplied fixed graph, not a
verified artifact, a receipt, or permission to reuse a package.

The proposed immutable bytes contain exactly one LF-terminated valid
version key per manifest index, at most 2,064 bytes total. Exact build
metadata is significant even where semantic-version precedence is equal.
The original graph/order, domain, aggregate and edge bounds apply.
After canonical graph validation, every proposed key is validated before
resolution. Invalid proposed rows fail with `Invalid package selection plan.`
Even if a proposal differs early, no result is returned until the existing
resolver has checked all domains and clauses and obtained unique matching
keys. No match or ambiguous greatest exact key retains its resolver refusal.
The result is a scalar mask; the underlying resolver allocates at most one
owned vector of sixteen offsets. No scratch/output mutation by the API,
registry, network, file, install, execution, digest validation or lock
authorization. This does not change the existing selection or graph API.

## Write an advisory exact-key and recorded-digest selection receipt

Include `graph-receipt.insi` after the fixed graph resolver and its
dependencies, with `native/io.insi` for the output writer.
`package_graph_write_selection_receipt(catalog, widths, dependencies,
order, clauses, digests, out)` selects the same unique greatest exact
key for each immutable supplied domain, retaining manifest order and
the existing graph, candidate and constraint bounds. It emits one
canonical row per manifest index: exact version bytes, TAB, recorded
64-byte lowercase hexadecimal digest, LF. This is an **advisory
selection receipt**, not the builder's format-1 lock, a signed manifest,
a computed content digest or authorization to reuse an artifact.

`digests` must contain exactly one 64-byte lowercase hexadecimal field
followed by LF for **every catalog row in catalog order**, including
unselected and repeated candidates. At most 128 rows, 8,320 bytes.
Identical exact keys repeated within one domain must carry identical
recorded digests; inconsistent bindings fail with
`Conflicting package artifact digests.`, even if not selected. Keys
in different domains may have different recorded digests. This is a
positional binding; the caller must independently establish which
artifact each supplied record describes and validate its actual
digest, origin, authorization and the current build snapshot.

Malformed graph/catalog/constraints retain the existing graph
diagnostics. Those are validated first, then every digest and repeated
binding, then deterministic selection in manifest order (unresolved
or ambiguous domains retain the existing resolver errors). Invalid
digest shape/count or output reservation fails with
`Invalid package selection receipt.`. A selected row retains exact
metadata bytes; the function never collapses byte-distinct greatest
ties. No output is written until all input validation, selection and
output capacity checks have succeeded.

`out` is a caller-owned exclusive byte offset within the portable 1 MiB
output buffer. Ensure that the exact receipt reservation is disjoint
from other caller output. The result is the next output offset. The
maximum receipt has 16 rows of at most 194 bytes: 3,104 bytes total.
Signed output bounds are checked before writing without overflowing
an addition. The function writes only the receipt's exact range; no
scratch words are used and the selected-offset vector has at most
16 integers. It performs bounded duplicate scans (at most 32 rows per
domain), no cryptographic computation, network, filesystem, package
discovery, backtracking, install, lock write or artifact execution.

## Advisory incremental build planning

[Build-plan](build-plan.md) joins two completely validated format-1 lock
receipts and two manifest-order graph snapshots. It returns unchanged,
full-rebuild, or the transitive affected module bitmap with no cache reuse
authorization. The caller must bind both records to the same trusted
snapshot per version; normal locked whole-package builds remain unchanged.
