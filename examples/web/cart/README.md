# Offline cart journal and reconciliation

This example replays a synthetic cart session from one JSON document,
checks each quantity against a small fixed catalog and reconciles the
result with an expected total. It returns deterministic JSON using exact
integer cents, with no floating-point arithmetic or external storage.
It does not listen on a socket, create an order, reserve inventory,
process payment, authenticate users or represent actual currency prices.

## Run locally

Set `INSIC` to a verified native compiler from the repository, then run
from the repository root:

```sh
set -euo pipefail
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cat stdlib/native/{io,utf8,utf8_text}.insi \
    stdlib/json/{parse,query}.insi examples/web/cart/cart.insi |
    "$INSIC" > "$work/cart"
chmod 700 "$work/cart"
"$work/cart" < examples/web/cart/session.json
```

The fixture returns exactly:

```json
{"operation_count":4,"quantity":6,"total_cents":124631,"items":[{"id":101,"quantity":3,"unit_cents":125,"line_cents":375},{"id":202,"quantity":2,"unit_cents":400,"line_cents":800},{"id":303,"quantity":1,"unit_cents":123456,"line_cents":123456}]}
```

## Input contract and arithmetic

An object contains exactly `operations` (an ordered array) and
`expected_total_cents` (a nonnegative plain integer). Each operation
contains exactly `id` and `delta` as plain signed integers. Positive
values add units and negative values remove units. A delta of zero is
invalid. The initial quantity for each item is zero, and each operation
must leave that quantity in its allowed stock interval, even if a later
operation would restore it. Operations can repeat the same item.

| Synthetic ID | Unit price (cents) | Maximum quantity |
| --- | ---: | ---: |
| 101 | 125 | 30 |
| 202 | 400 | 100 |
| 303 | 123456 | 1000 |
| 404 | 999999999 | 10000 |

Values are chosen for small fixtures and arithmetic extrema, not market
prices. The maximum absolute allowed delta is 10,000. Valid quantity
arithmetic is therefore bounded before multiplying; the maximum line
cost is 9,999,999,990,000 cents, the maximum total is 10,000,123,489,750
cents and the maximum total quantity is 11,130. All fit signed 64-bit
integers by construction. There are no tax, rounding, discount, shipping
or payment rules. The expected total must match the computed value before
any output is written. Unknown or duplicate keys, unknown IDs, noninteger
values, invalid quantities, excess resources and mismatches fail with a
nonzero status, a diagnostic and no result.

Success produces one compact newline-terminated JSON object. It includes
operation count, final unit quantity, total cents and ascending-ID items
with positive quantity. Each item includes its original synthetic ID,
quantity, unit cents and exact line cents. Empty or fully removed carts
reconcile against zero and produce an empty array. Reordering valid
operations that yield the same final state changes no result.

The local example accepts at most 16,384 input bytes and 128 operations,
uses a 2,048-slot JSON parser scratch region and four slots for current
quantities. There is no persistent session store or heap-managed cart
state. The complete result has at most four item rows. The runtime still
reserves its standard portable memory areas. These are example program
bounds, not a production workload/safety guarantee.

## Verify

The same pure InsiLang source is exercised by both toolchain targets:

```sh
bash examples/web/cart/test.sh "$INSIC"
bash examples/web/cart/test.sh "$WASI_RUNNER" "$INSIC_WASM"
```

The inert [journal fixtures](fixtures/journal.cases) retain the independent
integer oracle’s 19 successful cases (including the documented session) and
29 rejected inputs. Each row records its case kind and base64 input and
expected output bytes. The existing Bash adapter compiles the InsiLang
program, replays the data, checks exact stdout and diagnostics, and confirms
the checked-in session and documented output. It needs no Python interpreter.
Tests cover exact JSON output, stock and total extrema, deterministic ordering, repeated
operations, cancellation to empty, input and operation limits, randomized
valid journals, and refusal without partial output. No live data,
networking, external payment, or deployment is used.
