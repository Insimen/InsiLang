# Reuse a small computed vector

Compute an integer vector once, then read it more than once in one invocation. This
cache is experimental. Use the [Linux launcher](../launcher/README.md) for regular
file input; it embeds these same evaluator bytes. Use the standalone runner only to
isolate the experiment or compare results.

```insi
fn offsets(base) -> [int]
    let values = for i in 0..4
        base + i * i
    for j in 0..len(values)
        at(values, j)
```

Call `offsets(-3)` to get `[-3,-2,1,6]`. This is a generic integer
view, not an operation built only for a particular model.

## Use it for two layers

[The cached source](two_layer.insi) uses the same
`two_layer(model, input)` call, weights, fixed-point scaling, and
ReLU as the [uncached example](../../examples/two_layer/README.md).
It now computes each hidden activation once before scoring the output
rows. The view does not add a host loop or a trained model.

From the repository root on Linux x86-64 with GNU coreutils:

```sh
(
    set -eu
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    pkg=bootstrap/vector-cache
    seed=$(mktemp ./.insi-cache-seed.XXXXXXXX)
    trap 'rm -f -- "$seed"' 0
    tr 'a-f' 'A-F' < "$pkg/linux-x86_64.hex" | basenc --base16 --decode > "$seed"
    printf '%s  %s\n' 'd2d4ba495bd1a0643750cd09a2e582a8f1cec1347d32e5e1f69037c8e2eb3bd5' "$seed" |
        sha256sum --check --status
    chmod 700 "$seed"
    { cat "$pkg/two_layer.insi"; printf '%s\n' '%%'
      cat examples/two_layer/invocations.txt; } | "$seed"
)
```

The four results remain `[140,20]`, `[40,40]`, `[120,-60]`,
and `[0,0]`. On the same 15-input, one-hidden, 16-output synthetic
model, the uncached source finishes one record but exhausts shared
fuel on a second identical record. The cached program finishes four
identical records with the same 8,192-work budget. Four records also
fill the existing 64-lane result cap, so a fifth is still rejected.
This is an observed work-budget comparison, not a measurement of
elapsed time or process RAM.

## Scope and limits

- One declaration per source: `let name = for index in start..end`.
  It follows any scalar bindings and precedes the returned vector's
  loop inside an invocation-level `-> [int]` function.
- The range must satisfy `0 <= start < end <= 16`. The temporary
  result holds signed 64-bit integers. It is immutable after the
  initializer finishes, and then usable with `len`, `at`, or an
  explicitly typed integer-view helper argument.
- The initializer cannot read its own view. Another function cannot
  find it by name or capture it. The owner can pass it as a read-only
  integer view while the invocation is active. It is not a scalar,
  byte view, returnable object, or value that survives to the next
  record. The view length is cleared after each record.
- The length and 16 lanes occupy 136 bytes of unused space inside
  the same 12 KiB fixed writable arena. The cache metadata also fits in
  that arena, and call depth and native stack frame bounds are unchanged. The total frame still has 4,096 input bytes,
  at most 32 records, at most 32 result lanes per invocation, and at
  most 64 result lanes per batch. Mixed vector and scalar/text batches
  or a late error still produce no earlier results. The runner adds
  no host I/O or network capability. This is not a sandbox.

[Validation](validation.md) compares two separately pinned runners
when verifying the work-budget difference. The one-run setup above
needs only this experimental seed. Normal file use needs only the
launcher. General vector composition and a released runtime remain
separate work.
