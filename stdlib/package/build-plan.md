# Offline advisory incremental build plan

Include `lock-diff.insi`, `impact.insi` and `build-plan.insi`. The pure
`package_build_plan(old, newer, old_graph, new_graph)` checks two immutable
canonical format-1 lock receipts (up to 8,192 bytes each) and two canonical
graph-worker record streams (up to 2,048 bytes each). Neither path names
nor source content are opened or executed.

Graphs use the existing internal dependency report: LF-terminated module
count (1–16), canonical zero-based dependency order, then manifest-order
`name dependencyMask` rows. Names are unique ASCII identifiers, 1–48
bytes, with only the last named app. Masks/order use the existing validated
impact contract. Every row and lock receipt must be valid before a decision.
Graph counts must match their corresponding lock source counts. The caller
must derive both graph and receipt from each same trusted source snapshot
and bind module indexes to lock source indexes; this function cannot verify
that binding, authenticity, or filesystem contents.

Return -1 for a conservative full rebuild on any metadata, source path,
count, ordering, graph name or edge change. Zero means both records and
graphs have identical valid canonical bytes. A positive result is the
source digest-change mask expanded through transitive reverse dependencies,
in manifest-index bits, bounded to 65535. No cache access or authorization
to reuse artifacts; the existing locked whole-package build remains the
authority, including for -1. Not separate native object compilation.

The API uses bounded immutable views and short integer vectors (up to 16
order and 16 dependency entries per closure invocation). Repeated scans
are bounded by 16 rows and the 2,048-byte graph limit; canonical lock
validation uses bounded duplicate checks. No direct scratch writes, file
access, allocation proportional to unbounded input, output or retained
state. The standalone worker `build-plan-test.insi` accepts four LE-u16
lengths, then exactly old lock, new lock, old graph, new graph, total at
most 20,488 bytes. It prints a signed mask line and, for positive masks,
affected names one per line in manifest order. Refusal emits no stdout.

The synthetic fixtures use independent topological/set-closure expectations.
The adapter also exercises actual graph-worker records and actual builder
receipts from a synthetic local package snapshot; neither changes the
current build/cache policy nor executes the analyzed package. All original
lock and impact regression tests remain in place.
