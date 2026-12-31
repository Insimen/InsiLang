# Offline inventory reconciliation

Reconcile an opening stock balance, ordinary inventory receipts and sales,
and an observed closing count for each item. The tool reports expected
closing units, observed units and signed variance. It also keeps shortages
and overages separate so a surplus in one item does not hide a deficit in
another. It is a bounded, local reporting example for one inventory period,
not a stock management system: it does not write a database, reserve or
sell stock, send network requests or perform any external transaction.

## Compile and run

Use trusted, verified portable compilers for Linux x64 and WASI Preview 1
as described in the [compiler guide](../../compiler/targets/README.md).
The [source composer](source) concatenates the existing pure InsiLang
JSON parser/query, integer map, ordered set, UTF-8 and output libraries,
then the application's validation and report modules. These shared libraries
are flat source modules; this example uses the documented direct composition
workflow rather than copying them into a namespaced package. No package lock
or general production certification is implied by the composition script.
Use a trusted checkout and fresh output paths.

```sh
set -euo pipefail
test ! -e inventory-reconcile && test ! -L inventory-reconcile
tools/inventory-reconcile/source | "$INSIC" > inventory-reconcile
chmod 700 inventory-reconcile
./inventory-reconcile < tools/inventory-reconcile/sample.json
```

For WASI, with a verified WASI compiler and an existing compatible runner:

```sh
test ! -e inventory-reconcile.wasm && test ! -L inventory-reconcile.wasm
tools/inventory-reconcile/source | "$WASI_RUNNER" "$INSIC_WASM" > inventory-reconcile.wasm
"$WASI_RUNNER" inventory-reconcile.wasm < tools/inventory-reconcile/sample.json
```

Both return the [exact same JSON report](expected.json). The synthetic sample
has three item IDs and gives:

| SKU ID | Opening | Received | Sold | Expected | Counted | Variance |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 101 | 10 | 5 | 3 | 12 | 11 | −1 |
| 205 | 0 | 4 | 4 | 0 | 0 | 0 |
| 301 | 8 | 0 | 3 | 5 | 7 | +2 |
| Total | 18 | 9 | 10 | 17 | 18 | +1 |

Although the net variance is +1 unit, the report separately identifies one
shortage unit and two overage units, across one shortage SKU and one overage
SKU. One SKU reconciles exactly. This is a unit-count reconciliation, not a
financial inventory valuation or a calculation of losses in currency.

## Input contract

One UTF-8 JSON object with exactly `version` and `records` fields:

```json
{"version":"inventory-reconcile-v1","records":[{"sku":101,"event":"OPEN","units":10},{"sku":101,"event":"RECEIVE","units":5},{"sku":101,"event":"SALE","units":3},{"sku":101,"event":"CLOSE","units":11}]}
```

- `sku`: positive integer identifier, 1 through 2,147,483,647. Supply stable
  numeric item IDs; map textual SKUs to IDs outside this tool.
- `event`: exactly `OPEN`, `RECEIVE`, `SALE` or `CLOSE` as a JSON string.
- `units`: integer from 0 through 1,000,000. Receipts and sales must be
  strictly positive; an opening or closing count may be zero.
- Each item requires exactly one `OPEN`, then zero or more receipts/sales,
  then exactly one `CLOSE`. Events for different items may be interleaved,
  but each item's sequence matters. A sale may not exceed its current
  expected stock. No negative balances, returns, backorders or adjustment
  events are supported by this simplified contract.
- At most 256 distinct items, 1,024 event records and 61,440 input bytes.
  A header with an empty record array is valid. The JSON parser reserves
  8,192 scalar scratch slots for the parsed document. Malformed JSON,
  duplicate required keys, noninteger quantities, unknown fields and
  excessive parse metadata are refused rather than guessed.
- The input supplies exactly one opening/closing period and no warehouses,
  date ranges or transaction identifiers. Multiple receipts and sales are
  accumulated as supplied. The caller must deduplicate external movements
  and ensure the opening balance and observed count refer to the same
  item/period; this tool does not detect duplicate external transaction IDs.

`expected = opening + received − sold`, and
`variance = counted − expected`. Every item is emitted in ascending numeric
SKU order; total shortage units sum the magnitude of negative variances,
and total overage units sum positive variances. Changing the interleaving
of otherwise identical per-item event sequences does not change the report.

Successful output is one compact JSON object and LF, with `version`,
`items`, and `totals` fields. Items contain `sku`, `opening`, `received`,
`sold`, `expected`, `counted`, and `variance`. Totals additionally contain
`skus`, `matched_skus`, `shortage_skus`, `overage_skus`, `shortage_units`,
and `overage_units`. Variance is a report result, not a failing status.
The process exits zero even when a valid observed count differs from the
expected count.

No stdout report is emitted until the entire input passes validation.
Application refusals exit 2 and write `INVENTORY-RECON-E<code> record <n>`
to stderr, with one-based data-record numbers or zero for input-wide or
final reconciliation refusals. The separate portable runtime input limit
can refuse a larger transport before an application diagnostic is created.

| Code | Meaning |
| ---: | --- |
| 1 | Invalid JSON, parse bound, version or top-level schema (record 0) |
| 2 | Input exceeds 61,440 bytes (record 0) |
| 3 | More than 1,024 records (record 1,025) |
| 4 | Record is not an object with exactly three fields |
| 5 | Invalid or missing SKU identifier |
| 6 | Invalid or missing event |
| 7 | Invalid or missing units, including a zero receipt/sale |
| 8 | Repeated opening record |
| 9 | Receipt, sale or closing before opening |
| 10 | Receipt, sale or closing after closing |
| 11 | Sale exceeds expected stock |
| 12 | More than 256 distinct item IDs |
| 13 | Missing closing count for at least one item (record 0) |
| 14 | Internal collection-state refusal |

## Bounded implementation

`reconcile.insi` uses a JSON node iterator instead of rescanning the record
array by index. It maps each admitted numeric SKU to a five-word record and
maintains a compact ordered set of all item IDs. `report.insi` walks the
ordered set and accumulates totals only after complete admission. The live
storage layout reserves 8,192 JSON words, 1,028 map words, 258 ordered set
words, 1,280 item words and nine report-total words, for 10,767 scalar
scratch words (86,136 bytes). The portable runtime's normal workspace,
input/output, executable and stack are separate. This is an explicit
scratch reservation, not a process RSS measurement.

Because at most 1,024 movements each contain at most 1,000,000 units,
all accumulated opening, receipt, sale and counted quantities are at most
1,024,000,000. Expected stock cannot be negative in the admitted domain.
Both signed variance and separately summed shortage/overage magnitudes fit
signed 64-bit arithmetic by construction. The example does not claim
arbitrary-value accounting, enterprise stock correctness, data persistence,
transaction isolation, concurrent operation, fraud detection or production
readiness.

## Verify

```sh
bash tools/inventory-reconcile/test.sh "$INSIC" "$WASI_RUNNER" "$INSIC_WASM"
```

For native-only verification, run the same command with only `"$INSIC"`.

The tests replay independently verified frozen synthetic reference data
from `conformance.tsv` and compare complete deterministic native and WASI builds,
exact JSON output for the sample, 26 reference reports and 29 precise
refusals on both targets. The reference includes empty and signed-variance
reports, equivalent item interleaving, exact byte boundary, invalid event
sequences, maximal totals, and the full 256-SKU / 1,024-record synthetic
workload (50,657 input bytes). No production or customer records are used.

The conformance table contains only inert records: ordinal, expected exit
status, and base64-encoded input, stdout and stderr (a dash denotes zero
bytes). Each record was checked against the previous independent reference
model on native and WASI before freezing its exact bytes. The existing Bash adapter compares the exact byte and status results for
every case without a Python runtime. The previous independent case
generator is not executed by this replay.
