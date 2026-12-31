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

## Verify

Use the pinned local compiler as described in the [compiler
guide](../../compiler/README.md). The independent synthetic oracle checks
canonical precedence and randomized versions, field values, invalid forms,
long numeric identifiers, metadata equality and raw byte boundaries. The
constraint suite adds all comparator forms, contradictory and conjunction
ranges, strict bounds, invalid syntax and validation after early mismatches.

```sh
bash stdlib/package/test.sh "$ic"
bash stdlib/package/test.sh "$wasi_runner" "$wasi_compiler"
```
