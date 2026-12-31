# Dependency change impact

The [impact module](impact.insi) computes the direct and transitive reverse
dependency closure of a specified set of changed modules against one fixed
package graph. It validates the compiler's canonical stable topological order
before returning a result. It is a conservative inventory of affected
modules, not proof that a rebuild can safely reuse an artifact.

## API

`dependency_impact_mask(dependencies: [int], order: [int], changed)`
returns an integer bitmap containing changed modules and all their transitive
dependents. Input arrays are immutable and not retained. No heap, vector,
scratch slot or output-buffer allocation is performed by the module.

- There must be 1–16 modules. The array index is the manifest index,
  beginning at zero. The last manifest index is the application entry.
- Each dependency mask uses bit `2^i` for a direct dependency on module
  index `i`. Masks must not contain negative or out-of-range bits, self
  edges or any dependency upon the app.
- `order` must contain exactly one index per module in the canonical
  package planner order: repeatedly choose the first ready manifest index,
  withholding the entry until the last step. Noncanonical orders, cycles,
  duplicates and missing indices are rejected.
- `changed` is a bitmap over the admitted module count; zero denotes no
  changes. Negative or out-of-range bitmaps fail.

For example, the manifest order `app_data`, `base`, `app` has direct masks
`[2, 0, 1]` and build order `[1, 0, 2]`. Changing `base` (mask 2) affects
all three modules (mask 7); changing only `app` (mask 4) affects only the
entry. Changing no module still validates the whole graph.

```insi
fn main(n)
    let affected = dependency_impact_mask([2, 0, 1], [1, 0, 2], 2)
    write_lf(write_int(0, affected))
```

The example prints `7`. Iterate the validated input order and test
`impact_contains(affected, impact_bit(index))` for the stable affected list.
The helpers assume valid nonnegative bitmaps and indices from the checked
graph; the public validation boundary is `dependency_impact_mask`.

Work is bounded by 16 modules, a scan of at most 16 manifest slots per
selection, and 16-bit bitmap operations. State uses two packed sixteen-bit
masks in a signed 64-bit integer. No dependency graph or source path is
created or read by this function.

Use the [read-only graph snapshot worker](../../tools/dependency-impact/README.md)
to produce affected module names in order. It consumes explicit records and
does not discover files, compare source hashes or access a build cache.

If the package graph, manifest, compiler, flags, dependencies or platform
change, a complete new build decision is necessary. This fixed-graph closure
alone cannot guarantee correctness of incremental compilation, especially
for removed/renamed modules or changes in global compiler inputs.
