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
key or lock. The module does not implement range solving, package origin,
resolution, fetching, installation or execution. Calls take linear time in the
bounded input length and bounded stack space, with no retained state.

## Verify

Use the pinned local compiler as described in the [compiler
guide](../../compiler/README.md). The independent synthetic oracle checks
canonical precedence and randomized versions, field values, invalid forms,
long numeric identifiers, metadata equality and raw byte boundaries.

```sh
bash stdlib/package/test.sh "$ic"
bash stdlib/package/test.sh "$wasi_runner" "$wasi_compiler"
```
