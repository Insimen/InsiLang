# Offline order summary v1

Reconcile a batch of requested items with an available-stock snapshot,
using exact integer prices in minor currency units. The report counts
requested, fillable and backordered units and calculates the corresponding
ordered and fillable values. It is an offline planning tool: it does not
reserve stock, update an inventory system, or send any data over a network.

## Build and run

From a trusted InsiLang checkout on x86-64 GNU/Linux:

```sh
compiler/modules/build --package tools/order-summary/insi.package --locked tools/order-summary/insi.lock -o order-summary
./order-summary < tools/order-summary/sample.tsv
```

Sample output (tab-separated):

```text
order-summary-v1
rows    requested_units    filled_units    backorder_units    ordered_minor    fillable_minor
3       12                 5               7                  1288250          503550
```

The example has three distinct SKUs. Five of the twelve requested units can
be filled at the supplied prices. There is no rounding or currency
conversion; the caller supplies prices in the same currency and minor-unit
convention.

For WASI Preview 1, use the same source package with its WASI lock:

```sh
compiler/modules/build --package tools/order-summary/wasi.package --locked tools/order-summary/wasi.lock -o order-summary.wasm
```

Run the module with a compatible WASI host. Neither build downloads
dependencies. The SHA-256 package locks pin the precise source and build
tool inputs, not just their names.

## Input and report contract

Input is ASCII TSV, beginning with the line `inventory-v1`. Each subsequent
line has exactly four fields and no additional header:

```text
SKU    requested_quantity    available_quantity    unit_price_minor
```

- SKU: 1–32 characters from `A–Z`, `0–9`, underscore and hyphen. Each SKU
  must appear once; preaggregate multiple requests for a single SKU before
  passing them to this tool.
- Requested quantity: 1–1,000; available quantity: 0–1,000,000.
- Unit price: 0–1,000,000,000 minor units.
- Numeric fields use 1–10 decimal digits, with optional leading zeroes but
  without signs, separators, spaces or fractional values.
- At most 128 item rows and 32,768 input bytes. LF and CRLF are accepted,
  including an optional missing final newline. A header-only input is valid;
  blank item records and trailing extra fields are not.

For each row, filled quantity is the smaller of requested and available
quantity. Backorder quantity is requested minus filled. The two monetary
columns are the sum of requested or filled quantity multiplied by the
integer unit price. The maximum possible ordered value is
128,000,000,000,000 minor units, within the signed integer range.

Successful output has the exact version line and columns shown in
[expected.tsv](expected.tsv), followed by one totals row and LF. The
process exits 0. Malformed input produces no report on stdout; it exits 2
and emits `INVENTORY-E<code> line <number>` to stderr.

| Code | Meaning |
| --- | --- |
| 1 | Missing or unsupported input version |
| 2 | Input exceeds the byte limit (line 0) |
| 10 | Item has other than four fields |
| 11 | Invalid SKU |
| 12 | Invalid requested quantity |
| 13 | Invalid available quantity |
| 14 | Invalid unit price |
| 15 | Repeated SKU |
| 20 | More than 128 item rows |

Line numbers start at one; the input version occupies line one. The
runtime transport limit is separate and can reject much larger inputs
before application code can produce an application diagnostic.

## Implementation

[models.insi](models.insi) supplies public nominal record types for a line,
totals and failure, together with the typed `Report` enum.
[summary.insi](summary.insi) validates each record using the private composed
`Option[Result[models.Line,models.Failure]]` type. A missing next line is
distinct from an invalid line. Exhaustive matches keep parse errors and
validated data separate. Typed totals are produced only after every record
has been accepted. The duplicate check uses at most 256 scratch slots for
SKU spans into immutable input; it does not store copies of the SKU strings.
The row traversal is bounded by the admission limit.

[app.insi](app.insi) renders the public outcome, using
[format.insi](format.insi) for integer formatting. Application logic is
entirely InsiLang, with no external runtime dependency beyond the target
execution environment. The implementation uses the current immutable
nominal-value arena; the scratch count is not a claim about total or peak
memory.

## Verification

Run `bash tools/order-summary/test.sh` on x86-64 GNU/Linux with Node.js
(WASI Preview 1). The test harness replays independently verified frozen
integer reference data from `conformance.tsv` over 33 deterministic valid
batches and 48 explicit refusals per target.
It checks the exact report and diagnostic bytes on both targets, input and
row bounds, duplicates, arithmetic maxima, nominal type rejection, locked
build reproduction after relocation, and refusal after a source changes.
Each executable is limited to 12 KiB by this test. No Android, Apple,
Windows, browser, network-service or production-inventory compatibility is
claimed.

The conformance table contains only inert records: ordinal, expected exit
status, and base64-encoded input, stdout and stderr (a dash denotes zero
bytes). Each record was checked against the previous independent reference
model on native and WASI before freezing its exact bytes. The existing Bash adapter compares the exact byte and status results for
every case without a Python runtime. The previous independent case
generator is not executed by this replay.
